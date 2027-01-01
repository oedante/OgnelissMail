// lib/services/security/smime_service.dart
// S/MIME (подпись и шифрование писем, совместимо с Outlook):
// свой сертификат ящика (.p12/.pfx), сертификаты собеседников, настройки.
//
// Свой сертификат: файл .pfx и пароль — в защищённом хранилище телефона
// (как пароли ящиков); разобранный ключ держится в памяти до перезапуска.
// Сертификаты собеседников (открытые) запоминаются из проверенных подписей
// их писем — по ним письмо им можно зашифровать.
// Криптография — lib/services/security/cms/ (CMS, PKCS#12, RSA),
// письма — smime_mime.dart.

import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../core/security/secure_storage_service.dart';
import '../../data/models/account_model.dart' show AccountModel;
import '../../data/providers/shared_prefs_provider.dart';
import 'cms/cert_path.dart';
import 'cms/cms.dart';
import 'mail_classification.dart' show MailLabel;
import 'cms/pkcs12.dart';
import 'eas_policy_store.dart' show EasPolicyStore;
import 'managed_config.dart' show ManagedPolicy;
import 'cms/x509.dart';
import 'smime_mime.dart';

export 'cms/cms.dart' show CmsException, CmsSignature;
export 'cms/pkcs12.dart' show SmimeIdentity, Pkcs12Exception;
export 'cms/x509.dart' show SmimeCert;
export 'smime_mime.dart' show SmimeOpenResult, SmimeTrust;

final smimeServiceProvider = Provider<SmimeService>(
    (ref) => SmimeService(ref.watch(secureStorageProvider), ref.watch(sharedPrefsProvider)));

/// Тяжёлые операции (RSA, разбор .pfx) — в отдельном изоляте.
Future<R> _heavy<R>(R Function() f) async {
  if (kIsWeb) return f();
  try {
    return await Isolate.run(f);
  } on UnsupportedError {
    return f();
  }
}

class SmimeService {
  final SecureStorageService _storage;
  final SharedPreferences _prefs;
  final http.Client? _client;
  SmimeService(this._storage, this._prefs, {this._client});

  final Map<String, SmimeIdentity> _identities = {};

  static String _pfxKey(String accountId) => 'smime_pfx_$accountId';
  static String _passKey(String accountId) => 'smime_pfx_pass_$accountId';

  // ─────────────────────────── свой сертификат ───────────────────────────

  /// Проверить и сохранить .pfx для ящика. Ошибка — Pkcs12Exception
  /// (code: password, nokey, unsupported, format).
  Future<SmimeCert> importPkcs12(String accountId, Uint8List pfx, String password) async {
    final id = await _heavy(() => Pkcs12.parse(pfx, password));
    await _storage.write(_pfxKey(accountId), base64.encode(pfx));
    await _storage.write(_passKey(accountId), password);
    _identities[accountId] = id;
    AppLogger.info('S/MIME: сертификат ящика загружен, действует '
        'до ${id.certificate.notAfter?.toIso8601String().substring(0, 10)}');
    return id.certificate;
  }

  /// Свой ключ и сертификат ящика (null — не загружен).
  Future<SmimeIdentity?> identity(String accountId) async {
    final cached = _identities[accountId];
    if (cached != null) return cached;
    final b64 = await _storage.read(_pfxKey(accountId));
    if (b64 == null) return null;
    final pass = await _storage.read(_passKey(accountId)) ?? '';
    try {
      final pfx = base64.decode(b64);
      final id = await _heavy(() => Pkcs12.parse(pfx, pass));
      _identities[accountId] = id;
      return id;
    } catch (e) {
      AppLogger.warning('S/MIME: сохранённый сертификат не читается — $e');
      return null;
    }
  }

  Future<SmimeCert?> certificate(String accountId) async => (await identity(accountId))?.certificate;

  Future<void> removeIdentity(String accountId) async {
    await _storage.delete(_pfxKey(accountId));
    await _storage.delete(_passKey(accountId));
    _identities.remove(accountId);
    // Настройки уходят вместе с сертификатом: переключателей без него не
    // видно, а требование подписи останавливало бы каждое письмо ящика.
    await _prefs.remove('smime_sign_$accountId');
    await _prefs.remove('smime_encrypt_$accountId');
  }

  // ─────────────────────────── требования организации ───────────────────────────

  /// Чего организация требует от писем ящика: ключи MDM `require_smime_*`
  /// и политика его сервера Exchange. Читается из настроек, а не из
  /// провайдеров: одинаково в приложении, фоне и окне письма.
  ({bool sign, bool encrypt}) demandOf(AccountModel a) {
    final p = ManagedPolicy.fromPrefs(_prefs);
    final mdm = (p.requireSmimeSign || p.requireSmimeEncrypt) && p.governs(a.email, work: a.isMsExchange || a.isWork);
    // Общий ящик и архив ходят на сервер основным — политика у него.
    final eas = EasPolicyStore(_prefs).of(a.parentAccountId ?? a.id);
    return (
      sign: (mdm && p.requireSmimeSign) || (eas?.signMail ?? false),
      encrypt: (mdm && p.requireSmimeEncrypt) || (eas?.encryptMail ?? false),
    );
  }

  /// Метка письма с учётом требований организации: что выбрал человек или
  /// настройки — плюс обязательное. Последняя проверка перед отправкой: письмо,
  /// поставленное в очередь до появления требования, тоже не уйдёт открытым.
  String enforce(AccountModel a, String sensitivity) {
    final d = demandOf(a);
    if (!d.sign && !d.encrypt) return sensitivity;
    final l = MailLabel.decode(sensitivity);
    return l.withSmime(sign: l.smimeSign || d.sign, encrypt: l.smimeEncrypt || d.encrypt).encode();
  }

  /// Почему письмо [recipients] сейчас нельзя отправить так, как требует
  /// организация (needKey — нет действующего сертификата ящика,
  /// peerRequired — сертификатов адресатов); null — можно или не требует.
  Future<CmsException?> unmet(AccountModel a, Iterable<String> recipients) async {
    final d = demandOf(a);
    if (!d.sign && !d.encrypt) return null;
    if (!(await defaults(a.id)).ready) return const CmsException('needKey', 'certificate required by policy');
    final missing = d.encrypt ? missingPeers(a, recipients) : const <String>[];
    return missing.isEmpty ? null : CmsException('peerRequired', missing.join(', '));
  }

  // ─────────────────────────── настройки ящика ───────────────────────────

  bool signByDefault(String accountId) => _prefs.getBool('smime_sign_$accountId') ?? false;
  bool encryptByDefault(String accountId) => _prefs.getBool('smime_encrypt_$accountId') ?? false;
  Future<void> setSignByDefault(String accountId, bool v) => _prefs.setBool('smime_sign_$accountId', v);
  Future<void> setEncryptByDefault(String accountId, bool v) => _prefs.setBool('smime_encrypt_$accountId', v);

  /// Защита писем ящика по его настройкам — одна для редактора и всех
  /// остальных отправок ([sensitivityFor]).
  ///
  /// [ready] — свой сертификат есть и действует. Подпись остаётся
  /// требованием и без него: письмо тогда не уходит молча без подписи, а
  /// останавливается с понятной причиной ([protect]). Шифрование — «если
  /// возможно»: без действующего сертификата выключается.
  Future<({bool ready, bool sign, bool encrypt})> defaults(String accountId) async {
    final sign = signByDefault(accountId), encrypt = encryptByDefault(accountId);
    bool ready;
    try {
      ready = (await certificate(accountId))?.isValidAt(DateTime.now()) ?? false;
    } catch (e) {
      // Хранилище сейчас не читается (экран заблокирован): защита не
      // снимается, отправка попробует ещё раз из очереди.
      AppLogger.warning('S/MIME: сертификат сейчас не прочитан — $e');
      ready = true;
    }
    return (ready: ready, sign: sign, encrypt: encrypt && ready);
  }

  /// Метка письма («sensitivity») по настройкам ящика — для писем, у которых
  /// нет выбора человека: быстрый ответ, автоответ, поручение, ответ на
  /// приглашение. Шифруется, когда известны сертификаты всех получателей.
  Future<String> sensitivityFor(AccountModel a, Iterable<String> recipients) async {
    if (!signByDefault(a.id) && !encryptByDefault(a.id)) return const MailLabel().encode();
    final d = await defaults(a.id);
    return const MailLabel().withSmime(sign: d.sign, encrypt: d.encrypt && missingPeers(a, recipients).isEmpty).encode();
  }

  // ─────────────────────────── сертификаты собеседников ───────────────────────────

  // Доверие — как в SSH: удостоверяющий центр не проверяется, поэтому первый
  // сертификат запоминается, а замену ключа подтверждает человек. Записи —
  // свои у каждого ящика (сертификат из личной почты не шифрует рабочую) и
  // удаляются с ним вместе с остальными его настройками.
  //
  // Организация задала свои удостоверяющие центры (MDM `smime_ca_pem`) — у её
  // ящиков решают они: годен только сертификат от них и не отозванный, зато
  // замену ключа подтверждать не нужно.

  static String _peerKey(String accountId, String email) => 'smime_peer_$accountId|${email.trim().toLowerCase()}';

  /// Новый ключ собеседника, который человек ещё не принял.
  static String _nextKey(String accountId, String email) => 'smime_next_$accountId|${email.trim().toLowerCase()}';

  /// Раньше запись была общей для всех ящиков. Читается, пока у ящика нет
  /// своей: иначе письма перестали бы шифроваться молча.
  static String _sharedKey(String email) => 'smime_peer_${email.trim().toLowerCase()}';

  /// Промежуточные центры сертификата собеседника — из его письма.
  static String _chainKey(String accountId, String email) => 'smime_chain_$accountId|${email.trim().toLowerCase()}';

  SmimeCert? _read(String key) {
    final b64 = _prefs.getString(key);
    if (b64 == null) return null;
    try {
      return SmimeCert.parse(base64.decode(b64));
    } catch (_) {
      return null;
    }
  }

  SmimeCert? _known(String accountId, String email) => _read(_peerKey(accountId, email)) ?? _read(_sharedKey(email));

  /// Запомнить сертификат отправителя [from] из проверенной подписи его
  /// письма. Чужой адрес в сертификате ничего не меняет, а новый ключ вместо
  /// известного ждёт согласия ([changedPeer], [acceptPeer]).
  ///
  /// [others] — остальные сертификаты из подписи: промежуточные центры и
  /// отдельный сертификат для шифрования, если подписывают другим.
  Future<void> rememberPeer(AccountModel a, SmimeCert cert,
      {required String from, List<SmimeCert> others = const []}) async {
    final org = _org(a);
    if (org != null) return _rememberIssued(a, org, [cert, ...others], from);
    final accountId = a.id;
    if (!cert.hasEmail(from) || !cert.isValidAt(DateTime.now())) return;
    final known = _known(accountId, from);
    final value = base64.encode(cert.der);
    if (known == null || known.sameKey(cert)) {
      // Старое письмо с прежним сроком не заменяет продлённый сертификат.
      final until = known?.notAfter, next = cert.notAfter;
      if (until != null && next != null && next.isBefore(until)) return;
      await _prefs.setString(_peerKey(accountId, from), value);
      await _saveChain(accountId, from, others);
      return;
    }
    // Прежний ключ собеседника из старого письма — не новость.
    final was = known.notBefore, b = cert.notBefore;
    if (known.isValidAt(DateTime.now()) && was != null && b != null && b.isBefore(was)) return;
    AppLogger.info('S/MIME: у собеседника другой ключ — ждём согласия, шифруем прежним');
    await _prefs.setString(_nextKey(accountId, from), value);
  }

  Future<void> _saveChain(String accountId, String email, List<SmimeCert> others) {
    final list = others.where(CertPath.isAuthority).take(5);
    return _prefs.setStringList(_chainKey(accountId, email), [for (final c in list) base64.encode(c.der)]);
  }

  List<SmimeCert> _chain(String accountId, String email) {
    try {
      return [
        for (final b in _prefs.getStringList(_chainKey(accountId, email)) ?? const <String>[])
          SmimeCert.parse(base64.decode(b)),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Новый сертификат [email], отличный от принятого; null — менять нечего.
  SmimeCert? changedPeer(AccountModel a, String email) {
    if (_org(a) != null) return null;
    final next = _read(_nextKey(a.id, email));
    return next != null && next.isValidAt(DateTime.now()) ? next : null;
  }

  /// Человек принял новый сертификат [cert] собеседника.
  Future<void> acceptPeer(String accountId, String email, SmimeCert cert) async {
    await _prefs.setString(_peerKey(accountId, email), base64.encode(cert.der));
    await _prefs.remove(_nextKey(accountId, email));
  }

  SmimeCert? peer(AccountModel a, String email) {
    final c = _known(a.id, email);
    if (c == null || !c.isValidAt(DateTime.now())) return null;
    final org = _org(a);
    return org == null || _issued(a, org, email, c) != null ? c : null;
  }

  /// Адреса, для которых нет сертификата (зашифровать им нельзя).
  List<String> missingPeers(AccountModel a, Iterable<String> emails) =>
      [for (final e in emails) if (peer(a, e) == null) e];

  // ─────────────────────────── центры организации ───────────────────────────

  ({String pem, List<SmimeCert> list})? _anchors;

  /// Удостоверяющие центры, которым организация доверяет сертификаты писем
  /// ящика; null — не задала (проверки нет). Пустой список — задала, но
  /// прочитать не удалось: не доверяем никому, а не всем.
  List<SmimeCert>? _org(AccountModel a) {
    final p = ManagedPolicy.fromPrefs(_prefs);
    final pem = p.smimeCaPem;
    if (pem == null || !p.governs(a.email, work: a.isMsExchange || a.isWork)) return null;
    final cached = _anchors;
    if (cached != null && cached.pem == pem) return cached.list;
    final list = SmimeCert.listFromPem(pem);
    _anchors = (pem: pem, list: list);
    return list;
  }

  /// Цепочка известного сертификата [c] до центра организации; null — выдан
  /// не им или отозван.
  List<SmimeCert>? _issued(AccountModel a, List<SmimeCert> org, String email, SmimeCert c) {
    final path = _pathOf(c, org, _chain(a.id, email), DateTime.now(), CertUse.encrypt);
    return path == null || _revoked(a.id, path) ? null : path;
  }

  /// Проверка подписей считается один раз: список адресатов перечитывается
  /// на каждое изменение письма.
  final Map<String, List<SmimeCert>?> _paths = {};

  List<SmimeCert>? _pathOf(
      SmimeCert c, List<SmimeCert> org, List<SmimeCert> extra, DateTime at, CertUse use) {
    final key = '${[c, ...org, ...extra].map((x) => x.thumbprint).join()}|${use.name}|${at.toUtc().toIso8601String().substring(0, 10)}';
    if (!_paths.containsKey(key)) {
      if (_paths.length > 300) _paths.clear();
      _paths[key] = CertPath.find(c, anchors: org, extra: extra, at: at, use: use);
    }
    return _paths[key];
  }

  /// Запомнить сертификат [from], выданный центром организации: из [certs]
  /// (подписавший — первым) годится тот, которым можно шифровать.
  Future<void> _rememberIssued(AccountModel a, List<SmimeCert> org, List<SmimeCert> certs, String from) async {
    final now = DateTime.now();
    SmimeCert? best;
    for (final c in certs.take(8)) {
      if (!c.hasEmail(from)) continue;
      final path = _pathOf(c, org, certs, now, CertUse.encrypt);
      if (path == null || _revoked(a.id, path)) continue;
      if (best == null || (c != certs.first && best != certs.first && _later(c, best))) best = c;
    }
    if (best == null) return;
    final known = _known(a.id, from);
    // Письмо с прежним, ещё годным сертификатом нынешний не заменяет.
    if (known != null &&
        known.thumbprint != best.thumbprint &&
        known.isValidAt(now) &&
        _issued(a, org, from, known) != null &&
        !_later(best, known)) {
      return;
    }
    await _prefs.setString(_peerKey(a.id, from), base64.encode(best.der));
    await _prefs.remove(_nextKey(a.id, from));
    await _saveChain(a.id, from, certs);
  }

  static bool _later(SmimeCert a, SmimeCert b) {
    final x = a.notBefore, y = b.notBefore;
    return x != null && (y == null || x.isAfter(y));
  }

  // Отзыв. Ответ списка о сертификате хранится до следующего выпуска списка,
  // но не дольше суток; «отозван» — пока список не скажет другое.

  static String _revKey(String accountId, SmimeCert c) => 'smime_rev_$accountId|${c.thumbprint}';

  ({bool revoked, bool fresh})? _revocation(String accountId, SmimeCert c) {
    final v = _prefs.getString(_revKey(accountId, c))?.split('|');
    final until = v == null || v.length != 2 ? null : DateTime.tryParse(v[1]);
    return until == null ? null : (revoked: v![0] == 'r', fresh: until.isAfter(DateTime.now()));
  }

  bool _revoked(String accountId, List<SmimeCert> path) =>
      path.any((c) => _revocation(accountId, c)?.revoked ?? false);

  static const _maxCrl = 16 * 1024 * 1024;
  final Map<Uri, ({DateTime at, Future<Uint8List?> der})> _lists = {};
  final Map<Uri, DateTime> _unavailable = {};

  /// Узнать о [path] у списков центров, если прежний ответ устарел. Адрес
  /// списка берётся только из сертификата, который уже проверен по цепочке.
  /// false — про какой-то сертификат узнать не удалось.
  Future<bool> _refresh(String accountId, List<SmimeCert> path) async {
    var known = true;
    for (var i = 0; i + 1 < path.length; i++) {
      final c = path[i];
      if (_revocation(accountId, c)?.fresh ?? false) continue;
      var answered = false;
      for (final url in CertPath.crlUrls(c).take(3)) {
        final failed = _unavailable[url];
        if (failed != null && DateTime.now().difference(failed) < const Duration(minutes: 10)) continue;
        // Список в памяти — недолго: новый выпуск не пропустим.
        var list = _lists[url];
        if (list == null || DateTime.now().difference(list.at) > const Duration(minutes: 10)) {
          _lists[url] = list = (at: DateTime.now(), der: _download(url));
        }
        final der = await list.der;
        final now = DateTime.now();
        final issuer = path[i + 1];
        final r = der == null ? null : await _heavy(() => Crl.check(der, c, issuer, url, now));
        if (r == null || r.state == CrlState.unusable) {
          _unavailable[url] = now;
          _lists.remove(url);
          continue;
        }
        final day = now.add(const Duration(days: 1));
        final until = r.until!.isBefore(day) ? r.until! : day;
        await _prefs.setString(
            _revKey(accountId, c), '${r.state == CrlState.revoked ? 'r' : 'g'}|${until.toUtc().toIso8601String()}');
        if (r.state == CrlState.revoked) AppLogger.warning('S/MIME: сертификат собеседника отозван');
        answered = true;
        break;
      }
      known = known && answered;
    }
    return known;
  }

  Future<Uint8List?> _download(Uri url) async {
    final client = _client ?? http.Client();
    try {
      return await () async {
        final r = await client.send(http.Request('GET', url));
        if (r.statusCode != 200) return null;
        final out = BytesBuilder(copy: false);
        await for (final part in r.stream) {
          out.add(part);
          if (out.length > _maxCrl) return null;
        }
        return out.takeBytes();
      }()
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      AppLogger.debug('S/MIME: список отозванных не загружен — ${e.runtimeType}');
      return null;
    } finally {
      if (_client == null) client.close();
    }
  }

  /// Что центры организации говорят о подписи; null — не заданы. [wait] —
  /// дождаться списка отозванных, иначе он загружается к следующему разу.
  Future<SmimeTrust?> _judge(AccountModel a, CmsSignature s, {required bool wait}) async {
    final org = _org(a);
    if (org == null) return null;
    final now = DateTime.now(), signed = s.signingTime;
    final at = signed != null && signed.isBefore(now) ? signed : now;
    final path = _pathOf(s.signer!, org, s.certificates, at, CertUse.sign);
    if (path == null) return SmimeTrust.untrusted;
    final ask = _refresh(a.id, path);
    final bool known;
    if (wait) {
      known = await ask;
    } else {
      unawaited(ask);
      known = path.take(path.length - 1).every((c) => _revocation(a.id, c)?.fresh ?? false);
    }
    if (_revoked(a.id, path)) return SmimeTrust.revoked;
    return known ? SmimeTrust.trusted : SmimeTrust.unknown;
  }

  // ─────────────────────────── письма ───────────────────────────

  /// Подписать и (или) зашифровать готовое письмо [mime] (RFC 822).
  /// Шифруется для [recipients] и для себя.
  Future<Uint8List> protect(
    AccountModel account,
    Uint8List mime, {
    required bool sign,
    required bool encrypt,
    List<String> recipients = const [],
    bool encryptRequired = false,
  }) async {
    final accountId = account.id;
    final id = await identity(accountId);
    if (id == null) throw const CmsException('needKey', 'no certificate for this mailbox');
    if (!id.certificate.isValidAt(DateTime.now())) {
      throw const CmsException('needKey', 'certificate for this mailbox has expired');
    }
    final peers = <SmimeCert>[];
    if (encrypt) {
      // Сертификат могли отозвать после последнего письма адресата. Список
      // недоступен — шифруем: письмо не станет открытым, а нет связи с
      // сервером списка — не повод останавливать почту.
      final org = _org(account);
      if (org != null) {
        final paths = [
          for (final r in recipients)
            if (_known(accountId, r) case final c?) ?_issued(account, org, r, c),
        ];
        await Future.wait([for (final p in paths) _refresh(accountId, p)])
            .timeout(const Duration(seconds: 20), onTimeout: () => const []);
      }
      final missing = <String>[];
      for (final r in recipients) {
        final c = peer(account, r);
        if (c == null) {
          missing.add(r);
        } else {
          peers.add(c);
        }
      }
      if (missing.isNotEmpty) throw CmsException(encryptRequired ? 'peerRequired' : 'noPeer', missing.join(', '));
      peers.add(id.certificate);
    }
    return _heavy(() => SmimeMime.transformMessage(mime, (entity) {
          var e = entity;
          if (sign) e = SmimeMime.signEntity(e, id);
          if (encrypt) e = SmimeMime.encryptEntity(e, peers);
          return e;
        }));
  }

  /// Обработчик MIME для отправки по метке письма ([sensitivity], см.
  /// MailLabel): подписать и (или) зашифровать для [recipients]. null —
  /// S/MIME для письма не выбран и организация его не требует.
  Future<Uint8List> Function(Uint8List mime)? senderFor(
      AccountModel account, String sensitivity, Iterable<String> recipients) {
    final l = MailLabel.decode(enforce(account, sensitivity));
    if (!l.smime) return null;
    final list = [for (final r in recipients) if (r.trim().isNotEmpty) r.trim()];
    final must = demandOf(account).encrypt;
    return (mime) => protect(account, mime,
        sign: l.smimeSign, encrypt: l.smimeEncrypt, recipients: list, encryptRequired: must);
  }

  /// Открыть S/MIME-письмо или smime.p7m: расшифровать своим ключом,
  /// проверить подпись; сертификат подписавшего запоминается, если письмо —
  /// от него ([from] — адрес отправителя). [account] null — ящик неизвестен:
  /// письмо только показывается. [waitRevocation] — дождаться списка
  /// отозванных сертификатов, когда их проверяет организация.
  Future<SmimeOpenResult> open(AccountModel? account, Uint8List data,
      {bool p7m = false, String? from, bool waitRevocation = false}) async {
    final id = account == null ? null : await identity(account.id);
    final r = await _heavy(() => p7m ? SmimeMime.openCms(data, identity: id) : SmimeMime.open(data, identity: id));
    final s = r.signature;
    if (account == null || s == null || !s.valid || s.signer == null) return r;
    SmimeTrust? trust;
    try {
      trust = await _judge(account, s, wait: waitRevocation);
      if (from != null) {
        await rememberPeer(account, s.signer!,
            from: from, others: [for (final c in s.certificates) if (c.thumbprint != s.signer!.thumbprint) c]);
      }
    } catch (e) {
      AppLogger.debug('S/MIME: сертификат подписавшего не разобран — ${e.runtimeType}');
      if (_org(account) != null) trust ??= SmimeTrust.untrusted;
    }
    return r.withTrust(trust);
  }
}

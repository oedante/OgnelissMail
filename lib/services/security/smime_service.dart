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

import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../core/security/secure_storage_service.dart';
import '../../data/models/account_model.dart' show AccountModel;
import '../../data/providers/shared_prefs_provider.dart';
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
export 'smime_mime.dart' show SmimeOpenResult;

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
  SmimeService(this._storage, this._prefs);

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
    final missing = d.encrypt ? missingPeers(a.id, recipients) : const <String>[];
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
  Future<String> sensitivityFor(String accountId, Iterable<String> recipients) async {
    if (!signByDefault(accountId) && !encryptByDefault(accountId)) return const MailLabel().encode();
    final d = await defaults(accountId);
    return const MailLabel().withSmime(sign: d.sign, encrypt: d.encrypt && missingPeers(accountId, recipients).isEmpty).encode();
  }

  // ─────────────────────────── сертификаты собеседников ───────────────────────────

  // Доверие — как в SSH: удостоверяющий центр не проверяется, поэтому первый
  // сертификат запоминается, а замену ключа подтверждает человек. Записи —
  // свои у каждого ящика (сертификат из личной почты не шифрует рабочую) и
  // удаляются с ним вместе с остальными его настройками.

  static String _peerKey(String accountId, String email) => 'smime_peer_$accountId|${email.trim().toLowerCase()}';

  /// Новый ключ собеседника, который человек ещё не принял.
  static String _nextKey(String accountId, String email) => 'smime_next_$accountId|${email.trim().toLowerCase()}';

  /// Раньше запись была общей для всех ящиков. Читается, пока у ящика нет
  /// своей: иначе письма перестали бы шифроваться молча.
  static String _sharedKey(String email) => 'smime_peer_${email.trim().toLowerCase()}';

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
  Future<void> rememberPeer(String accountId, SmimeCert cert, {required String from}) async {
    if (!cert.hasEmail(from) || !cert.isValidAt(DateTime.now())) return;
    final known = _known(accountId, from);
    final value = base64.encode(cert.der);
    if (known == null || known.sameKey(cert)) {
      // Старое письмо с прежним сроком не заменяет продлённый сертификат.
      final until = known?.notAfter, next = cert.notAfter;
      if (until != null && next != null && next.isBefore(until)) return;
      await _prefs.setString(_peerKey(accountId, from), value);
      return;
    }
    // Прежний ключ собеседника из старого письма — не новость.
    final a = known.notBefore, b = cert.notBefore;
    if (known.isValidAt(DateTime.now()) && a != null && b != null && b.isBefore(a)) return;
    AppLogger.info('S/MIME: у собеседника другой ключ — ждём согласия, шифруем прежним');
    await _prefs.setString(_nextKey(accountId, from), value);
  }

  /// Новый сертификат [email], отличный от принятого; null — менять нечего.
  SmimeCert? changedPeer(String accountId, String email) {
    final next = _read(_nextKey(accountId, email));
    return next != null && next.isValidAt(DateTime.now()) ? next : null;
  }

  /// Человек принял новый сертификат [cert] собеседника.
  Future<void> acceptPeer(String accountId, String email, SmimeCert cert) async {
    await _prefs.setString(_peerKey(accountId, email), base64.encode(cert.der));
    await _prefs.remove(_nextKey(accountId, email));
  }

  SmimeCert? peer(String accountId, String email) {
    final c = _known(accountId, email);
    return c != null && c.isValidAt(DateTime.now()) ? c : null;
  }

  /// Адреса, для которых нет сертификата (зашифровать им нельзя).
  List<String> missingPeers(String accountId, Iterable<String> emails) =>
      [for (final e in emails) if (peer(accountId, e) == null) e];

  // ─────────────────────────── письма ───────────────────────────

  /// Подписать и (или) зашифровать готовое письмо [mime] (RFC 822).
  /// Шифруется для [recipients] и для себя.
  Future<Uint8List> protect(
    String accountId,
    Uint8List mime, {
    required bool sign,
    required bool encrypt,
    List<String> recipients = const [],
    bool encryptRequired = false,
  }) async {
    final id = await identity(accountId);
    if (id == null) throw const CmsException('needKey', 'no certificate for this mailbox');
    if (!id.certificate.isValidAt(DateTime.now())) {
      throw const CmsException('needKey', 'certificate for this mailbox has expired');
    }
    final peers = <SmimeCert>[];
    if (encrypt) {
      final missing = <String>[];
      for (final r in recipients) {
        final c = peer(accountId, r);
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
    return (mime) => protect(account.id, mime,
        sign: l.smimeSign, encrypt: l.smimeEncrypt, recipients: list, encryptRequired: must);
  }

  /// Открыть S/MIME-письмо или smime.p7m: расшифровать своим ключом,
  /// проверить подпись; сертификат подписавшего запоминается, если письмо —
  /// от него ([from] — адрес отправителя).
  Future<SmimeOpenResult> open(String accountId, Uint8List data, {bool p7m = false, String? from}) async {
    final id = await identity(accountId);
    final r = await _heavy(() => p7m ? SmimeMime.openCms(data, identity: id) : SmimeMime.open(data, identity: id));
    final s = r.signature;
    if (s != null && s.valid && s.signer != null && from != null) {
      try {
        await rememberPeer(accountId, s.signer!, from: from);
      } catch (_) {}
    }
    return r;
  }
}

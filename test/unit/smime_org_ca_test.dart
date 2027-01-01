// S/MIME и удостоверяющие центры организации (MDM `smime_ca_pem`): цепочка,
// список отозванных и что из этого следует для писем рабочего ящика.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/security/cms/cert_path.dart';
import 'package:ogneliss/services/security/cms/pkcs12.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:ogneliss/services/security/managed_feedback.dart';
import 'package:ogneliss/services/security/smime_mime.dart';
import 'package:ogneliss/services/security/smime_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _peer = 'peer@corp.test';
Uint8List _f(String name) => File('test/fixtures/smime/ca/$name').readAsBytesSync();
SmimeCert _cert(String name) => SmimeCert.parse(_f('$name.der'));
final _pem = File('test/fixtures/smime/ca/root.pem').readAsStringSync();
final _root = SmimeCert.fromPem(_pem);
final _at = DateTime.utc(2027, 1, 2);

AccountModel _box(String email) => AccountModel(
    id: email, type: AccountType.imap, email: email, displayName: '', username: email, createdAt: DateTime(2027));
final _work = _box('me@corp.test'), _home = _box('me@home.test');

Uint8List _signed(String name) {
  final id = Pkcs12.parse(_f('$name.p12'), 'secret');
  return SmimeMime.transformMessage(
      Uint8List.fromList(latin1.encode('From: $_peer\r\nTo: me@corp.test\r\nSubject: t\r\nMIME-Version: 1.0\r\n'
          'Content-Type: text/plain\r\n\r\nhello\r\n')),
      (e) => SmimeMime.signEntity(e, id));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('цепочка', () {
    List<SmimeCert>? path(String leaf,
            {List<String> extra = const ['sub'], List<SmimeCert>? anchors, DateTime? at, CertUse? use}) =>
        CertPath.find(_cert(leaf),
            anchors: anchors ?? [_root], extra: [for (final e in extra) _cert(e)], at: at ?? _at, use: use);

    test('через промежуточный центр — до корня', () {
      expect(path('peer')!.map((c) => c.commonName), ['Peer', 'Corp Mail CA', 'Corp Root']);
      expect(path('peer', extra: const []), isNull);
      // Промежуточный назвала сама организация.
      expect(path('peer', extra: const [], anchors: [_cert('sub')]), hasLength(2));
    });

    test('чужой центр с тем же именем не подходит', () {
      expect(path('stranger', extra: const ['sub', 'fake_root']), isNull);
      expect(path('peer', anchors: [_cert('fake_root')]), isNull);
    });

    test('сертификат человека — не центр', () {
      expect(path('by_peer', extra: const ['peer', 'sub']), isNull);
      expect(path('by_peer', extra: const [], anchors: [_cert('peer')]), isNull);
    });

    for (final (leaf, extra, why) in [
      ('web', ['sub'], 'не для почты'),
      ('critical', ['sub'], 'неизвестное критическое расширение'),
      ('by_constrained', ['constrained'], 'ограничение имён'),
      ('by_deep', ['deep', 'sub'], 'длиннее разрешённого (pathLen)'),
      ('by_weak', ['weak'], 'ключ центра 1024 бита'),
      ('expired', ['sub'], 'срок истёк'),
    ]) {
      test('не принимается: $why', () => expect(path(leaf, extra: extra), isNull));
    }

    test('истёкший годился на дату подписи', () {
      expect(path('expired', at: DateTime.utc(2026, 3)), isNotNull);
    });

    test('назначение ключа', () {
      expect(path('sign_only', use: CertUse.sign), isNotNull);
      expect(path('sign_only', use: CertUse.encrypt), isNull);
      expect(path('enc_only', use: CertUse.encrypt), isNotNull);
      expect(path('enc_only', use: CertUse.sign), isNull);
    });
  });

  group('список отозванных', () {
    final url = Uri.parse('http://pki.corp.test/sub.crl');
    CrlState ask(String list, {String cert = 'peer'}) =>
        Crl.check(_f('$list.crl'), _cert(cert), _cert('sub'), url, _at).state;

    test('адрес — из сертификата', () => expect(CertPath.crlUrls(_cert('peer')), [url]));
    test('есть в списке — отозван', () {
      expect(ask('sub'), CrlState.good);
      expect(ask('sub', cert: 'revoked'), CrlState.revoked);
      expect(ask('sub_part'), CrlState.good);
    });
    for (final l in ['sub_old', 'sub_forged', 'sub_delta', 'sub_other_part', 'sub_cas', 'sub_reasons', 'root']) {
      test('$l — ответа нет', () => expect(ask(l), CrlState.unusable));
    }
    test('не список', () {
      expect(Crl.check(Uint8List.fromList([1, 2, 3]), _cert('peer'), _cert('sub'), url, _at).state, CrlState.unusable);
    });
  });

  group('письма рабочего ящика', () {
    late SharedPreferences prefs;
    late SmimeService s;
    late Map<String, String> site;
    late List<String> asked;

    SmimeService service() => SmimeService(SecureStorageService(), prefs, client: MockClient((r) async {
          asked.add('${r.url}');
          final f = site['${r.url}'];
          return f == null ? http.Response('', 404) : http.Response.bytes(_f('$f.crl'), 200);
        }));

    Future<void> policy(String pem, [Map<String, Object?> extra = const {}]) => prefs.setString(
        ManagedPolicy.prefKey, jsonEncode({'allowed_domains': 'corp.test', 'smime_ca_pem': pem, ...extra}));

    Future<SmimeTrust?> read(String who, {AccountModel? box}) async =>
        (await s.open(box ?? _work, _signed(who), from: _peer, waitRevocation: true)).trust;

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      asked = [];
      site = {'http://pki.corp.test/sub.crl': 'sub', 'http://pki.corp.test/root.crl': 'root'};
      s = service();
      await policy(_pem);
    });

    test('свой центр: подпись принята, сертификат годен для шифрования', () async {
      expect(await read('peer'), SmimeTrust.trusted);
      expect(s.peer(_work, _peer)!.sameKey(_cert('peer')), isTrue);
      expect(asked, hasLength(2));
      // Следующее письмо — ответ уже известен, в том числе после перезапуска.
      s = service();
      expect(await read('peer'), SmimeTrust.trusted);
      expect(asked, hasLength(2));
    });

    test('чужой центр: предупреждение, сертификат не запомнен, его адрес не запрошен', () async {
      expect(await read('stranger'), SmimeTrust.untrusted);
      expect(s.missingPeers(_work, [_peer]), [_peer]);
      expect(asked, isEmpty);
    });

    test('новый сертификат от своего центра принимается без вопроса, прежний не возвращается', () async {
      await read('peer');
      await read('peer_new');
      expect(s.changedPeer(_work, _peer), isNull);
      expect(s.peer(_work, _peer)!.sameKey(_cert('peer_new')), isTrue);
      await read('peer');
      expect(s.peer(_work, _peer)!.sameKey(_cert('peer_new')), isTrue);
    });

    test('подписывает одним сертификатом, шифровать — другим', () async {
      expect(await read('sign_only'), SmimeTrust.trusted);
      expect(s.peer(_work, _peer)!.sameKey(_cert('enc_only')), isTrue);
    });

    test('отозван', () async {
      expect(await read('revoked'), SmimeTrust.revoked);
      expect(s.peer(_work, _peer), isNull);
    });

    test('отозван промежуточный центр', () async {
      site['http://pki.corp.test/root.crl'] = 'root_sub_revoked';
      expect(await read('peer'), SmimeTrust.revoked);
      expect(s.peer(_work, _peer), isNull);
    });

    test('список недоступен — так и сказано, шифровать можно', () async {
      site.clear();
      expect(await read('peer'), SmimeTrust.unknown);
      expect(s.peer(_work, _peer), isNotNull);
      // И не спрашиваем заново на каждом письме.
      final n = asked.length;
      await read('peer');
      expect(asked, hasLength(n));
    });

    test('отозвали после письма — перед отправкой это видно', () async {
      site['http://pki.corp.test/sub.crl'] = 'sub_clean';
      expect(await read('revoked'), SmimeTrust.trusted);
      await s.importPkcs12(_work.id, File('test/fixtures/smime/aes.p12').readAsBytesSync(), 'secret');
      final mime = _signed('peer');
      Future<Uint8List> send() => s.protect(_work, mime, sign: false, encrypt: true, recipients: [_peer]);
      expect(latin1.decode(await send()), contains('enveloped-data'));
      // Прошли сутки, список обновился.
      site['http://pki.corp.test/sub.crl'] = 'sub';
      for (final k in prefs.getKeys().where((k) => k.startsWith('smime_rev_')).toList()) {
        await prefs.setString(k, 'g|2026-01-01T00:00:00Z');
      }
      s = service();
      expect(s.missingPeers(_work, [_peer]), isEmpty);
      await expectLater(send(), throwsA(isA<CmsException>().having((e) => e.code, 'code', 'noPeer')));
      expect(s.missingPeers(_work, [_peer]), [_peer]);
    });

    test('личный ящик центры организации не затрагивают', () async {
      expect(await read('stranger', box: _home), isNull);
      expect(s.peer(_home, _peer), isNotNull);
      expect(asked, isEmpty);
    });

    test('сертификат, принятый до правила, чужого центра — больше не годен', () async {
      await prefs.remove(ManagedPolicy.prefKey);
      await read('stranger');
      expect(s.peer(_work, _peer), isNotNull);
      await policy(_pem);
      expect(s.peer(_work, _peer), isNull);
      await read('peer');
      expect(s.peer(_work, _peer)!.sameKey(_cert('peer')), isTrue);
    });

    test('сертификаты организации не читаются — не доверяем никому', () async {
      await policy('-----BEGIN CERTIFICATE-----\nAAAA\n-----END CERTIFICATE-----');
      expect(await read('peer'), SmimeTrust.untrusted);
      expect(s.peer(_work, _peer), isNull);
    });
  });

  test('ключ переживает копию в настройках; отчёт консоли', () {
    final p = ManagedPolicy.fromMap({'smime_ca_pem': _pem});
    expect(ManagedPolicy.fromMap(jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>), p);
    FeedbackState of(String pem) {
      final raw = {'smime_ca_pem': pem};
      return managedFeedback(raw, ManagedPolicy.fromMap(raw), pinSet: false, accountAdded: false)
          .firstWhere((s) => s.key == 'smime_ca_pem');
    }

    expect(of(_pem).severity, FeedbackSeverity.info);
    expect(of('bad').severity, FeedbackSeverity.error);
    final person = '-----BEGIN CERTIFICATE-----\n${base64.encode(_f('peer.der'))}\n-----END CERTIFICATE-----';
    expect(of('$_pem\n$person').severity, FeedbackSeverity.error);
  });
}

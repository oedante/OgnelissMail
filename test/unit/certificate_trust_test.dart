// Доверие сертификату по отпечатку для одного хоста.

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/core/network/native_android_http_client.dart';
import 'package:ogneliss/core/network/certificate_pinning_bridge.dart';
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Cert implements X509Certificate {
  final List<int> bytes;
  _Cert(this.bytes);
  @override
  Uint8List get der => Uint8List.fromList(bytes);
  @override
  String get pem => '';
  @override
  Uint8List get sha1 => Uint8List(20);
  @override
  String get subject => '/CN=*.example.com';
  @override
  String get issuer => '/CN=Corp Issuing CA';
  @override
  DateTime get startValidity => DateTime(2026, 1, 1);
  @override
  DateTime get endValidity => DateTime(2027, 1, 1);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CertificatePinningService svc;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    svc = CertificatePinningService(await SharedPreferences.getInstance());
  });

  test('недоверенный сертификат отклоняется и запоминается', () {
    final started = DateTime.now().subtract(const Duration(seconds: 1));
    expect(svc.evaluate(_Cert([1, 2, 3]), 'mail.example.com', 443), isFalse);
    final r = svc.lastRejected(since: started)!;
    expect(r.host, 'mail.example.com');
    expect(r.issuer, contains('Corp Issuing CA'));
    expect(r.fingerprintHex.split(':').length, 32);
  });

  test('после «доверять» принимается только этот сертификат и только на этом хосте', () async {
    svc.evaluate(_Cert([1, 2, 3]), 'mail.example.com', 443);
    await svc.trustCertificate(svc.lastRejected()!);
    expect(svc.evaluate(_Cert([1, 2, 3]), 'mail.example.com', 443), isTrue);
    expect(svc.evaluate(_Cert([1, 2, 3]), 'MAIL.example.com', 443), isTrue);
    // Подмена сертификата — отказ.
    expect(svc.evaluate(_Cert([9, 9, 9]), 'mail.example.com', 443), isFalse);
    // Другой хост того же домена — отказ.
    expect(svc.evaluate(_Cert([1, 2, 3]), 'evil.example.com', 443), isFalse);
  });

  test('несовпадение с правилом администратора: доверять не предлагаем, его правило не перекрыть', () async {
    await svc.addRule(PinRule(
      domain: 'example.com',
      sha256Fingerprints: [CertificatePinningService.fingerprintOf(_Cert([7, 7, 7]))],
    ));
    expect(svc.evaluate(_Cert([1, 2, 3]), 'mail.example.com', 443), isFalse);
    final r = svc.lastRejected(hosts: ['mail.example.com'])!;
    expect(r.pinMismatch, isTrue);
    // Даже если правило пользователя появится, правило домена продолжает действовать.
    await svc.trustCertificate(r);
    expect(svc.evaluate(_Cert([1, 2, 3]), 'mail.example.com', 443), isFalse);
  });

  test('отказы других хостов не подменяют причину входа', () {
    svc.evaluate(_Cert([1]), 'autodiscover.example.com', 443);
    expect(svc.lastRejected(hosts: ['mail.example.com']), isNull);
  });

  test('доверенный домен: запоминается первый сертификат каждого сервера, другой — вопрос', () async {
    await svc.ensureTrustedCaDomain('corp.example');
    expect(svc.evaluate(_Cert([5]), 'mail.corp.example', 443), isTrue);
    expect(svc.evaluate(_Cert([5]), 'MAIL.corp.example', 993), isTrue);
    expect(svc.evaluate(_Cert([6]), 'mail.corp.example', 443), isFalse);
    expect(svc.evaluate(_Cert([6]), 'dav.corp.example', 443), isTrue, reason: 'у другого сервера — свой');
    expect(svc.evaluate(_Cert([5]), 'mail.other.example', 443), isFalse);

    // Запомнено и после перезапуска.
    final next = CertificatePinningService(await SharedPreferences.getInstance());
    expect(next.evaluate(_Cert([6]), 'mail.corp.example', 443), isFalse);
    // Не «подмена», а вопрос: сервер мог сменить сертификат.
    final r = next.lastRejected(hosts: ['mail.corp.example'])!;
    expect(r.pinMismatch, isFalse);
    await next.trustCertificate(r);
    expect(next.evaluate(_Cert([6]), 'mail.corp.example', 443), isTrue);

    // Домен убрали и добавили снова — с чистого листа.
    await svc.removeTrustedCaDomain('corp.example');
    expect(svc.evaluate(_Cert([5]), 'mail.corp.example', 443), isFalse);
    await svc.ensureTrustedCaDomain('corp.example');
    expect(svc.evaluate(_Cert([7]), 'mail.corp.example', 443), isTrue);
  });

  test('доверенный домен и сетевой стек Android: любой сертификат не принимается', () async {
    await svc.ensureTrustedCaDomain('corp.example');
    bool seen(List<int> der) => svc.evaluateDer(der: der, subject: 's', issuer: 'i',
        validFrom: DateTime(2026), validTo: DateTime(2027), host: 'mail.corp.example', port: 443);
    var t = svc.nativeTrustFor('mail.corp.example');
    expect((t.acceptAny, t.fingerprints.length), (false, 0));
    expect(seen([5]), isTrue);
    t = svc.nativeTrustFor('mail.corp.example');
    expect(t.acceptAny, isFalse);
    expect(t.fingerprints, [CertificatePinningService.fingerprintOf(_Cert([5]))]);
    expect(seen([6]), isFalse);
  });

  test('сетевой стек Android: новый сервер доверенного домена — один повтор, сменившийся сертификат — отказ', () async {
    await svc.ensureTrustedCaDomain('corp.example');
    CertificatePinningBridge.instance = svc;
    addTearDown(() => CertificatePinningBridge.instance = null);
    const channel = MethodChannel('ogneliss/native_http');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    var cert = _Cert([5]);
    final sent = <Map>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      final a = call.arguments as Map;
      sent.add(a);
      if (a['acceptAny'] == true ||
          (a['trustedSha256'] as List).contains(CertificatePinningService.fingerprintOf(cert))) {
        return {'status': 200, 'body': Uint8List(0), 'headers': <String, String>{}};
      }
      throw PlatformException(code: 'CERT', details: {
        'der': cert.der, 'subject': 's', 'issuer': 'i', 'notBefore': 0, 'notAfter': 0,
      });
    });
    final client = NativeAndroidHttpClient(MockClient((_) async => http.Response('dart', 200)));
    Future<http.Response> ask() => client.post(Uri.parse('https://mail.corp.example/x'), body: 'тело');

    expect((await ask()).statusCode, 200);
    expect(sent, hasLength(2));
    expect(sent.last['body'], sent.first['body']);
    expect(sent.any((a) => a['acceptAny'] == true), isFalse);

    sent.clear();
    expect((await ask()).statusCode, 200);
    expect(sent, hasLength(1), reason: 'дальше — сразу');

    sent.clear();
    cert = _Cert([6]);
    await expectLater(ask(), throwsA(isA<http.ClientException>()));
    expect(sent, hasLength(1));
  });

  test('сетевой стек Android получает отпечатки доверенного хоста', () async {
    expect(svc.nativeTrustFor('mail.example.com').fingerprints, isEmpty);
    expect(svc.evaluateDer(der: [1, 2, 3], subject: 's', issuer: 'i',
        validFrom: DateTime(2026), validTo: DateTime(2027),
        host: 'mail.example.com', port: 443), isFalse);
    final r = svc.lastRejected(hosts: ['mail.example.com'])!;
    await svc.trustCertificate(r);
    final t = svc.nativeTrustFor('MAIL.example.com');
    expect(t.fingerprints, contains(r.fingerprint));
    expect(t.acceptAny, isFalse);
    expect(svc.nativeTrustFor('evil.example.com').fingerprints, isEmpty);
  });
}

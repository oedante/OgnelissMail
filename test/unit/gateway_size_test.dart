// test/unit/gateway_size_test.dart
// 1.7.2+114: письмо с вложениями, которое не пропустил шлюз перед Exchange
// (журнал владельца 25.10.2026: 403 со страницей шлюза на SendMail с фото,
// письмо без вложений через минуту ушло). Большой SendMail + 403 от шлюза —
// отдельная ошибка GatewaySizeRejected и без паузы на хост; разбор ошибок
// размера для отправки и очереди; текст для человека.
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';

const _email = 'user@example.com';
const _server = 'gw-size.example.com';
const _device = 'TESTDEVICE0114';

AccountConfig _cfg() => const AccountConfig(
      email: _email,
      password: 'secret',
      exchangeServer: _server,
      deviceId: _device,
      forceTransport: MailTransportKind.eas,
    );

String _session() => jsonEncode({
      'v': 1,
      'server': _server,
      'device': _device,
      'url': 'https://$_server/Microsoft-Server-ActiveSync',
      'host': _server,
      'proto': '14.1',
      'b64': false,
      'versions': ['14.1'],
      'cmds': ['Sync', 'FolderSync', 'Ping', 'SendMail'],
      'key': '1234567890',
      'at': DateTime.now().millisecondsSinceEpoch,
    });

const _gatewayPage = '<html><body>Forbidden Forbidden Datetime: 25/Oct/2026:07:41:47 +0000 IP: 192.0.2.1</body></html>';

void main() {
  setUp(() {
    EasEngine.saveSession = (_, _) {};
    EasEngine.loadSession = (email) => email == _email ? _session() : null;
  });

  tearDown(() {
    EasEngine.loadSession = null;
    EasEngine.saveSession = null;
  });

  test('письмо с фото, 403 от шлюза — GatewaySizeRejected, хост не на паузе', () async {
    var sendBody = 0;
    final eng = EasEngine(httpClient: MockClient((req) async {
      if (req.url.toString().contains('SendMail')) {
        sendBody = req.bodyBytes.length;
        return http.Response(_gatewayPage, 403, headers: {'content-type': 'text/html'});
      }
      return http.Response('', 200);
    }));
    expect((await eng.connect(_cfg())).success, isTrue);
    final message = OutgoingMessage(
      to: const [MailAddress('colleague@example.com')],
      subject: 'Фото',
      bodyHtml: '<p>Фото во вложении</p>',
      attachments: [
        MailAttachment(id: 'p', name: 'IMG_0001.jpg', contentType: 'image/jpeg', bytes: Uint8List(400 * 1024)),
      ],
    );
    Object? error;
    try {
      await eng.send(message);
    } catch (e) {
      error = e;
    }
    expect(error, isA<GatewaySizeRejected>());
    expect((error as GatewaySizeRejected).bytes, greaterThan(400 * 1024), reason: 'размер письма (MIME, base64)');
    expect(sendBody, greaterThanOrEqualTo(EasEngine.bigBodyBytes));
  });

  // 2.7.12: встреча из письма с файлами (ActiveSync 16) — тот же шлюз
  // отвечает 403 на большой Sync/Add. Раньше на экране было «Ошибка: Bad
  // state: EAS Sync/Add (Calendar): нет ответа (HTTP 403)»; теперь —
  // GatewaySizeRejected(event: true), и экран спрашивает «Создать без файлов?».
  test('встреча с файлами, 403 от шлюза — GatewaySizeRejected(event), не «нет ответа»', () async {
    EasEngine.loadSession = (email) {
      if (email != _email) return null;
      final m = jsonDecode(_session()) as Map<String, dynamic>;
      return jsonEncode({...m, 'proto': '16.1', 'versions': ['16.1']});
    };
    final eng = EasEngine(httpClient: MockClient((req) async {
      if (req.url.toString().contains('Cmd=Sync')) {
        return http.Response(_gatewayPage, 403, headers: {'content-type': 'text/html'});
      }
      return http.Response('', 200);
    }));
    expect((await eng.connect(_cfg())).success, isTrue);
    eng.restorePimSyncKey('cal', '5');
    Object? error;
    try {
      await eng.upsertPim('cal',
          dataClass: 'Calendar',
          fields: const {'Subject': 'Планёрка', 'StartTime': '20261204T070000Z', 'EndTime': '20261204T080000Z'},
          attachments: [(name: 'plan.pdf', contentType: 'application/pdf', bytes: Uint8List(400 * 1024))]);
    } catch (e) {
      error = e;
    }
    expect(error, isA<GatewaySizeRejected>());
    expect((error as GatewaySizeRejected).event, isTrue);
    expect(error.bytes, 400 * 1024);
    expect(error.toString(), contains('встречу с файлами'));
  });

  // Журнал 18.11.2026 (vivo, 2.5.3): после смены сети (VPN) шлюз отвечал
  // 403 на всё, письмо 1 КБ не ушло пять раз. Небольшой SendMail + 403 от
  // шлюза — GatewayBlocked: письмо остаётся в очереди и повторяется.
  // Просьба владельца 27.12.2026: пауза «15 минут после 403» убрана — отказ
  // одному запросу приложение принимало за блокировку всего ящика.
  test('403 от шлюза — отказ одному запросу: следующие команды уходят сразу', () async {
    var refuse = true;
    var posts = 0;
    final eng = EasEngine(httpClient: MockClient((req) async {
      if (req.method == 'POST') posts++;
      if (refuse && req.url.toString().contains('SendMail')) {
        return http.Response(_gatewayPage, 403, headers: {'content-type': 'text/html'});
      }
      return http.Response('', 200);
    }));
    expect((await eng.connect(_cfg())).success, isTrue);
    const msg = OutgoingMessage(to: [MailAddress('colleague@example.com')], subject: 'Test2', bodyHtml: '<p>Тест</p>');
    Object? error;
    try {
      await eng.send(msg);
    } catch (e) {
      error = e;
    }
    expect(error, isA<GatewayBlocked>());
    expect((error as GatewayBlocked).host, _server);
    expect(error.toString(), contains('шлюз организации'));
    expect(OfflineSendService.tooLargeOf(error), isNull, reason: 'не отказ по размеру');
    // Другая команда того же движка — запрос уходит.
    final before = posts;
    await eng.searchGal('Ив');
    expect(posts, greaterThan(before));
    // И новый движок подключается, не дожидаясь никакой паузы.
    refuse = false;
    final fresh = EasEngine(httpClient: MockClient((req) async => http.Response('', 200)));
    expect((await fresh.connect(_cfg())).success, isTrue);
    await eng.send(msg);
    expect(AppLocalizations(const Locale('ru')).tr('offlineErrGateway'), contains('повторит отправку само'));
  });

  test('страница 403 самого Exchange (IIS) — не шлюз', () async {
    expect(EasEngine.isExchangeAnswer({'server': 'Microsoft-IIS/10.0'}), isTrue);
    expect(EasEngine.isExchangeAnswer({'server': 'nginx', 'x-feserver': 'MBX01'}), isTrue);
    expect(EasEngine.isExchangeAnswer({'server': 'nginx'}), isFalse);
    expect(EasEngine.isExchangeAnswer(const {}), isFalse);
  });

  // Вход: команду отклонили — причина сразу, без «повторите через 15 минут»;
  // вторая попытка тем же адресом снова идёт к серверу.
  test('вход: Provision отклонён шлюзом — ошибка 403, повтор не ждёт', () async {
    EasEngine.loadSession = (_) => null;
    var posts = 0;
    http.Client gateway() => MockClient((req) async {
          if (req.method == 'OPTIONS') {
            return http.Response('', 200, headers: {'ms-asprotocolversions': '14.1,16.1'});
          }
          posts++;
          return http.Response(_gatewayPage, 403, headers: {'content-type': 'text/html'});
        });
    for (var i = 1; i <= 2; i++) {
      final r = await EasEngine(httpClient: gateway()).connect(_cfg());
      expect(r.success, isFalse);
      expect(r.error, 'EAS 403: шлюз организации отклонил команду ActiveSync');
      expect(posts, i, reason: 'каждая попытка — настоящий запрос');
    }
  });

  test('ошибки размера: шлюз, лимит сервера, прочее', () {
    final g = OfflineSendService.tooLargeOf(const GatewaySizeRejected(5 * 1048576));
    expect(g, isNotNull);
    expect(g!.gateway, isTrue);
    expect(g.sizeBytes, 5 * 1048576);

    final s = OfflineSendService.tooLargeOf(Exception('Message size exceeds 25 MB'));
    expect(s?.gateway, isFalse);
    expect(s?.limitBytes, 25 * 1048576);

    // Обычный отказ и текст самой ошибки шлюза лимитом не считаются.
    expect(OfflineSendService.tooLargeOf(Exception('EAS SendMail: HTTP 403 (письмо не отправлено)')), isNull);
    expect(OfflineSendService.tooLargeOf(Exception(const GatewaySizeRejected(5 * 1048576).toString())), isNull);
  });

  test('текст для человека: размер письма и что сделать', () {
    final ru = AppLocalizations(const Locale('ru'));
    final gateway = OfflineSendService.tooLargeText(
        ru, const MessageTooLargeException(sizeBytes: 5 * 1048576 + 300 * 1024, gateway: true));
    expect(gateway, contains('5,3 МБ'));
    expect(gateway, contains('Сжать'));
    final server = OfflineSendService.tooLargeText(ru, const MessageTooLargeException(limitBytes: 10 * 1048576));
    expect(server, contains('10,0 МБ'));
    final en = OfflineSendService.tooLargeText(
        AppLocalizations(const Locale('en')), const MessageTooLargeException(sizeBytes: 3 * 1048576, gateway: true));
    expect(en, contains('3.0 MB'));
  });
}

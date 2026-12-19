// Шлюз перед Exchange отвечает 502/504 посреди загрузки папки (2.7.23,
// журнал пользователя 17.12.2026: при загрузке большой папки — каждые
// 30–40 с, остальные команды тут же проходили). Раньше загрузка папки на этом
// обрывалась до следующего обновления; теперь та же порция повторяется один
// раз через паузу. 500 и 503 («сервер занят», он просит подождать) — без
// повтора.

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';

const _cfg = AccountConfig(
  email: 'oleg@corp.example',
  password: 'secret',
  exchangeServer: 'mail.corp.example',
  deviceId: 'TESTDEVICE0001',
  forceTransport: MailTransportKind.eas,
);

http.Response _wbxml(WbxmlElement root) => http.Response.bytes(
    WbxmlEncoder().encode(WbxmlDocument(root: root)), 200,
    headers: {'content-type': 'application/vnd.ms-sync.wbxml'});

WbxmlElement _provision() {
  final root = WbxmlElement(name: 'Provision', namespace: 'Provision');
  root.addChild('Status', namespace: 'Provision', text: '1');
  final p = root.addChild('Policies', namespace: 'Provision').addChild('Policy', namespace: 'Provision');
  p.addChild('PolicyType', namespace: 'Provision', text: 'MS-EAS-Provisioning-WBXML');
  p.addChild('Status', namespace: 'Provision', text: '2');
  return root;
}

/// Порция: одно новое письмо, дальше есть ещё.
WbxmlElement _sync() {
  final root = WbxmlElement(name: 'Sync', namespace: 'AirSync');
  final col = root.addChild('Collections', namespace: 'AirSync').addChild('Collection', namespace: 'AirSync');
  col.addChild('SyncKey', namespace: 'AirSync', text: 'k2');
  col.addChild('CollectionId', namespace: 'AirSync', text: '4');
  col.addChild('Status', namespace: 'AirSync', text: '1');
  col.addChild('MoreAvailable', namespace: 'AirSync');
  final add = col.addChild('Commands', namespace: 'AirSync').addChild('Add', namespace: 'AirSync');
  add.addChild('ServerId', namespace: 'AirSync', text: '4:1');
  final app = add.addChild('ApplicationData', namespace: 'AirSync');
  app.addChild('From', namespace: 'Email', text: '"Анна" <anna@corp.example>');
  app.addChild('To', namespace: 'Email', text: 'oleg@corp.example');
  app.addChild('Subject', namespace: 'Email', text: 'Приказ');
  app.addChild('DateReceived', namespace: 'Email', text: '2026-12-17T03:27:00.000Z');
  app.addChild('Read', namespace: 'Email', text: '0');
  return root;
}

void main() {
  setUp(() {
    EasEngine.loadSession = null;
    EasEngine.saveSession = null;
    EasEngine.gatewayRetryDelay = const Duration(milliseconds: 10);
  });

  tearDown(() => EasEngine.gatewayRetryDelay = const Duration(seconds: 3));

  /// Движок, у которого первые Sync отвечают [codes], дальше — порцией.
  Future<(EasEngine, List<String>)> engineWith(List<int> codes) async {
    final keys = <String>[];
    var n = 0;
    final eng = EasEngine(
      httpClient: MockClient((req) async {
        if (req.method == 'OPTIONS') {
          return http.Response('', 200, headers: {
            'ms-asprotocolversions': '14.1,16.1',
            'ms-asprotocolcommands': 'Sync,FolderSync,Provision,ItemOperations',
          });
        }
        final cmd = req.url.queryParameters['Cmd'];
        if (cmd == 'Provision') return _wbxml(_provision());
        if (cmd == 'Sync') {
          final doc = WbxmlDecoder().decode(req.bodyBytes);
          keys.add(doc.root.findChild('Collections')!.findChild('Collection')!.childText('SyncKey')!);
          if (n < codes.length) return http.Response('<html>Bad Gateway</html>', codes[n++]);
          return _wbxml(_sync());
        }
        return http.Response('', 500);
      }),
    );
    expect((await eng.connect(_cfg)).success, isTrue);
    return (eng, keys);
  }

  for (final code in [502, 504]) {
    test('Sync → $code — та же порция ещё раз, письмо получено', () async {
      final (eng, keys) = await engineWith([code]);
      final r = await eng.syncFolder('4', since: const SyncState('k1'));
      expect(keys, ['k1', 'k1'], reason: 'повтор с тем же ключом');
      expect(r.added.single.subject, 'Приказ');
      expect(r.newState?.token, 'k2');
      expect(r.moreAvailable, isTrue);
    });
  }

  test('502 и на повторе — ответа нет, ключ прежний; повтор один', () async {
    final (eng, keys) = await engineWith([502, 502]);
    final r = await eng.syncFolder('4', since: const SyncState('k1'));
    expect(keys, ['k1', 'k1']);
    expect(r.newState, isNull);
    expect(eng.lastStatus, 502);
  });

  for (final code in [500, 503]) {
    test('Sync → $code — без повтора', () async {
      final (eng, keys) = await engineWith([code]);
      final r = await eng.syncFolder('4', since: const SyncState('k1'));
      expect(keys, ['k1']);
      expect(r.newState, isNull);
    });
  }
}

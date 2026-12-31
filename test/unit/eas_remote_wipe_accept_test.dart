// Команда удалённого стирания (Provision): приложение принимает её до
// подтверждения серверу. Не приняло — серверу не подтверждаем: он повторит.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';

const _cfg = AccountConfig(
  email: 'user@example.com',
  accountKey: 'acc1',
  password: 'secret',
  exchangeServer: 'mail.example.com',
  deviceId: 'TESTDEVICE0001',
  forceTransport: MailTransportKind.eas,
);

Uint8List _wipe(String tag) {
  final root = WbxmlElement(name: 'Provision', namespace: 'Provision');
  root.addChild('Status', namespace: 'Provision', text: '1');
  root.addChild(tag, namespace: 'Provision');
  return WbxmlEncoder().encode(WbxmlDocument(root: root));
}

void main() {
  late List<String> steps;

  EasEngine engine(String tag) => EasEngine(
        httpClient: MockClient((req) async {
          if (req.method == 'OPTIONS') {
            return http.Response('', 200, headers: {
              'ms-asprotocolversions': '14.1,16.1',
              'ms-asprotocolcommands': 'Sync,FolderSync,Provision',
            });
          }
          final doc = WbxmlDecoder().decode(req.bodyBytes);
          final ack = doc.root.findChild(tag) != null;
          steps.add(ack ? 'подтверждение' : 'запрос');
          return http.Response.bytes(_wipe(tag), 200, headers: {'content-type': 'application/vnd.ms-sync.wbxml'});
        }),
      );

  setUp(() {
    steps = [];
    EasEngine.loadSession = null;
    EasEngine.saveSession = null;
    EasEngine.remoteWipeHandler = (c) => steps.add('стирание ${c.kind.name} ${c.accountKey}');
  });
  tearDown(() {
    EasEngine.acceptRemoteWipe = null;
    EasEngine.remoteWipeHandler = null;
  });

  for (final (tag, kind) in [('RemoteWipe', 'device'), ('AccountOnlyRemoteWipe', 'account')]) {
    test('$tag: принять → подтвердить → стереть; подключение не удалось', () async {
      EasEngine.acceptRemoteWipe = (c) async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        steps.add('принято');
        return true;
      };
      final r = await engine(tag).connect(_cfg);
      expect(steps, ['запрос', 'принято', 'подтверждение', 'стирание $kind acc1']);
      expect(r.success, isFalse);
      expect(r.error, EasEngine.wipeRequestedError);
    });
  }

  test('не приняло — без подтверждения и стирания, следующая попытка принимает', () async {
    var ok = false;
    EasEngine.acceptRemoteWipe = (_) async => ok ? true : throw StateError('нет места');
    final e = engine('AccountOnlyRemoteWipe');
    final r = await e.connect(_cfg);
    expect(r.success, isFalse);
    expect(steps, ['запрос']);
    ok = true;
    await e.connect(_cfg);
    expect(steps, ['запрос', 'запрос', 'подтверждение', 'стирание account acc1']);
  });
}

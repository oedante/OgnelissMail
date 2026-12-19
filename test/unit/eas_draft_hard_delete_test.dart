// Черновики в «Удалённых» (замечание владельца 19.12.2026: «при написании
// письма в корзине мог появляться черновик или несколько черновиков»).
// Во время правки новая версия черновика выгружается на сервер каждые
// 30 секунд, а прежняя удаляется. У ящика ActiveSync удаление всегда шло
// с DeletesAsMoves=1 — сервер переносил каждую прежнюю версию в
// «Удалённые». Теперь безвозвратное удаление (hard) уходит с
// DeletesAsMoves=0, обычное — как раньше, в «Удалённые».

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';

const _cfg = AccountConfig(
  email: 'user@corp.example',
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

WbxmlElement _syncOk(String key) {
  final root = WbxmlElement(name: 'Sync', namespace: 'AirSync');
  final col = root.addChild('Collections', namespace: 'AirSync').addChild('Collection', namespace: 'AirSync');
  col.addChild('SyncKey', namespace: 'AirSync', text: key);
  col.addChild('CollectionId', namespace: 'AirSync', text: 'drafts');
  col.addChild('Status', namespace: 'AirSync', text: '1');
  return root;
}

void main() {
  setUp(() {
    EasEngine.loadSession = null;
    EasEngine.saveSession = null;
  });

  test('безвозвратное удаление — DeletesAsMoves=0, обычное — DeletesAsMoves=1', () async {
    final sent = <({String? moves, String? serverId})>[];
    var n = 1;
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
          final doc = WbxmlDecoder().decode(Uint8List.fromList(req.bodyBytes));
          final c = doc.root.findChild('Collections')!.findChild('Collection')!;
          sent.add((
            moves: c.childText('DeletesAsMoves'),
            serverId: c.findChild('Commands')?.findChild('Delete')?.childText('ServerId'),
          ));
          return _wbxml(_syncOk('k${++n}'));
        }
        return http.Response('', 500);
      }),
    );
    expect((await eng.connect(_cfg)).success, isTrue);
    eng.restoreMailSyncKey('drafts', 'k1');

    // Прежняя версия черновика — безвозвратно.
    await eng.delete(const MessageRef(id: 'd1', folderId: 'drafts', serverId: 'd1'), hard: true);
    // Письмо, удалённое человеком, — в «Удалённые», как раньше.
    await eng.delete(const MessageRef(id: 'd2', folderId: 'drafts', serverId: 'd2'));

    expect(sent, [
      (moves: '0', serverId: 'd1'),
      (moves: '1', serverId: 'd2'),
    ]);
  });
}

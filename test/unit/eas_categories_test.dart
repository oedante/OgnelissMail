// Категории Outlook у писем по ActiveSync (29.11.2026, замечание владельца:
// «категории из Outlook письмам не ставятся и в ленте не видны»). Раньше
// Email:Categories не читались ни у новых писем, ни в изменениях.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';

const _cfg = AccountConfig(
  email: 'oleg@corp.example',
  password: 'secret',
  exchangeServer: 'mail.corp.example',
  deviceId: 'TESTDEVICE0002',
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

/// Sync: новое письмо a1 с двумя категориями; у m1 категории сняты; у m2 —
/// только «прочитано» (категории не трогаются).
WbxmlElement _sync() {
  final root = WbxmlElement(name: 'Sync', namespace: 'AirSync');
  final col = root.addChild('Collections', namespace: 'AirSync').addChild('Collection', namespace: 'AirSync');
  col.addChild('SyncKey', namespace: 'AirSync', text: 'k2');
  col.addChild('CollectionId', namespace: 'AirSync', text: 'inbox');
  col.addChild('Status', namespace: 'AirSync', text: '1');
  final cmds = col.addChild('Commands', namespace: 'AirSync');
  final add = cmds.addChild('Add', namespace: 'AirSync');
  add.addChild('ServerId', namespace: 'AirSync', text: 'a1');
  final app = add.addChild('ApplicationData', namespace: 'AirSync');
  app.addChild('From', namespace: 'Email', text: '"Ганиев Р." <ganiev@corp.example>');
  app.addChild('Subject', namespace: 'Email', text: 'Статусы договоров');
  app.addChild('DateReceived', namespace: 'Email', text: '2026-11-29T05:00:00.000Z');
  app.addChild('Read', namespace: 'Email', text: '0');
  final cats = app.addChild('Categories', namespace: 'Email');
  cats.addChild('Category', namespace: 'Email', text: 'Заведующие складом');
  cats.addChild('Category', namespace: 'Email', text: 'Красная категория');
  final ch = cmds.addChild('Change', namespace: 'AirSync');
  ch.addChild('ServerId', namespace: 'AirSync', text: 'm1');
  ch.addChild('ApplicationData', namespace: 'AirSync').addChild('Categories', namespace: 'Email');
  final ch2 = cmds.addChild('Change', namespace: 'AirSync');
  ch2.addChild('ServerId', namespace: 'AirSync', text: 'm2');
  ch2.addChild('ApplicationData', namespace: 'AirSync').addChild('Read', namespace: 'Email', text: '1');
  return root;
}

void main() {
  setUp(() {
    EasEngine.loadSession = null;
    EasEngine.saveSession = null;
  });

  test('категории нового письма и снятые в Outlook — с сервера; «прочитано» их не трогает', () async {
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
        if (cmd == 'Sync') return _wbxml(_sync());
        return http.Response('', 500);
      }),
    );
    expect((await eng.connect(_cfg)).success, isTrue);
    final r = await eng.syncFolder('inbox', since: const SyncState('k1'));
    expect(r.added.single.categories, ['Заведующие складом', 'Красная категория']);
    final byId = {for (final c in r.flagChanges) c.id: c};
    expect(byId['m1']!.categories, isEmpty, reason: 'сняты все');
    expect(byId['m2']!.categories, isNull, reason: 'не менялись');
    expect(byId['m2']!.read, isTrue);
  });

  test('разбор: элемента нет — null, пустой — пустой список', () {
    final app = WbxmlElement(name: 'ApplicationData', namespace: 'AirSync');
    expect(EasEngine.debugCategoriesOf(app), isNull);
    app.addChild('Categories', namespace: 'Email');
    expect(EasEngine.debugCategoriesOf(app), isEmpty);
  });
}

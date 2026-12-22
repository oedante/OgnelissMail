// Поиск на сервере порциями (22.12.2026, просьба владельца: «снять эти
// ограничения и догружать при прокрутке»): Exchange (EWS) — смещение в
// IndexedPageItemView, ActiveSync — диапазон Range; результаты сервер строит
// заново только для первой порции.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';
import 'package:ogneliss/services/mail/ews/ews_xml_builder.dart';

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

/// Ответ Search: [n] найденных писем.
WbxmlElement _found(int from, int n) {
  final root = WbxmlElement(name: 'Search', namespace: 'Search');
  root.addChild('Status', namespace: 'Search', text: '1');
  final store = root.addChild('Response', namespace: 'Search').addChild('Store', namespace: 'Search');
  store.addChild('Status', namespace: 'Search', text: '1');
  for (var i = from; i < from + n; i++) {
    final r = store.addChild('Result', namespace: 'Search');
    r.addChild('LongId', namespace: 'Search', text: 'long-$i');
    r.addChild('CollectionId', namespace: 'AirSync', text: 'inbox');
    final p = r.addChild('Properties', namespace: 'Search');
    p.addChild('Subject', namespace: 'Email', text: 'Отчёт $i');
    p.addChild('From', namespace: 'Email', text: 'boss@corp.example');
    p.addChild('DateReceived', namespace: 'Email', text: '2026-12-01T08:00:00.000Z');
  }
  return root;
}

void main() {
  setUp(() {
    EasEngine.loadSession = null;
    EasEngine.saveSession = null;
  });

  test('EWS: следующая порция — со смещением', () {
    expect(EwsXmlBuilder.buildSearchItems(query: 'x'), contains('Offset="0"'));
    final xml = EwsXmlBuilder.buildSearchItems(query: 'x', maxResults: 50, offset: 100);
    expect(xml, contains('MaxEntriesReturned="50" Offset="100"'));
  });

  test('ActiveSync: порции диапазоном, RebuildResults — только в первой', () async {
    final asked = <({String range, bool rebuild})>[];
    final eng = EasEngine(
      httpClient: MockClient((req) async {
        if (req.method == 'OPTIONS') {
          return http.Response('', 200, headers: {
            'ms-asprotocolversions': '14.1,16.1',
            'ms-asprotocolcommands': 'Sync,FolderSync,Provision,Search',
          });
        }
        final cmd = req.url.queryParameters['Cmd'];
        if (cmd == 'Provision') return _wbxml(_provision());
        if (cmd == 'Search') {
          final doc = WbxmlDecoder().decode(Uint8List.fromList(req.bodyBytes));
          final opts = doc.root.findChild('Store')!.findChild('Options')!;
          final range = opts.childText('Range')!;
          asked.add((range: range, rebuild: opts.findChild('RebuildResults') != null));
          final from = int.parse(range.split('-').first);
          return _wbxml(_found(from, from == 0 ? 50 : 20));
        }
        return http.Response('', 500);
      }),
    );
    expect((await eng.connect(_cfg)).success, isTrue);
    final first = await eng.searchMailbox('отчёт', limit: 50);
    final next = await eng.searchMailbox('отчёт', limit: 50, offset: 50);
    expect(first, hasLength(50));
    expect(next, hasLength(20));
    expect(next.first.subject, 'Отчёт 50');
    expect(asked, [(range: '0-49', rebuild: true), (range: '50-99', rebuild: false)]);
  });
}

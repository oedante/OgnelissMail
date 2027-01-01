// U12 (ТЗ 30.12.2026, ревью 7): удаляется только та версия события, контакта
// и задачи, которую видел человек. Коллега успел изменить запись — она
// остаётся, а следующая синхронизация покажет новую версию.

import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/services/mail/account_services.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/calendar_event_model.dart';
import 'package:ogneliss/data/models/contact_model.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_merge.dart';
import 'package:ogneliss/services/mail/dav/dav_store.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _acc = AccountModel(
  id: 'w1',
  type: AccountType.imap,
  email: 'ivanov@corp.example',
  displayName: 'Иванов',
  username: 'ivanov',
  imapServer: 'imap.corp.example',
  createdAt: DateTime(2026),
);

/// Сервер с одним ресурсом: проверяет If-Match, как велит RFC 9110.
class _Server {
  _Server(this.etag, {this.headerEtag, this.body = 'X', this.modified});

  /// Содержимое записи и дата её изменения (Last-Modified).
  final String body;
  final String? modified;

  /// Метка текущей версии; null — ресурса нет.
  String? etag;

  /// Как метка записана в заголовке ответа, если не так, как в списке.
  String? headerEtag;
  final log = <String>[];

  http.Response answer(http.Request r) {
    final cond = r.headers['If-Match'];
    final since = r.headers['If-Unmodified-Since'];
    log.add('${r.method}${cond == null ? '' : ' $cond'}${since == null ? '' : ' до $since'}');
    if (etag == null) return http.Response('', 404);
    final shown = headerEtag ?? etag!;
    if (r.method == 'GET') {
      return http.Response.bytes(utf8.encode(body), 200,
          headers: {if (shown.isNotEmpty) 'etag': shown, 'last-modified': ?modified});
    }
    if (r.method == 'DELETE') {
      if (cond != null && (cond != shown || shown.startsWith('W/'))) return http.Response('', 412);
      etag = null;
      return http.Response('', 204);
    }
    return http.Response('', 500);
  }

  Future<void> run(Future<void> Function() f) => http.runWithClient(f, () => MockClient((r) async => answer(r)));
}

void main() {
  // Метка — как после выгрузки: записана в базе.
  Future<void> seen(String? etag) async {
    await DavStore.forget('w1');
    await AppDatabase.current!.delete(AppDatabase.current!.syncCursors).go();
    await DavStore.saveCursor('w1', DavStore.calendarScope, 'x');
    final e = {'h': 'https://dav.corp.example/x/1', 'e': etag};
    SharedPreferences.setMockInitialValues({
      'dav_res_w1': jsonEncode({'u1': {...e, 'w': true}}),
      'dav_card_w1': jsonEncode({'petrov@corp.example': e}),
      'dav_todo_w1': jsonEncode({'u1': e}),
    });
  }

  setUp(() async {
    AccountServices.reset();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
    await DavDiscovery.put(_acc, (cal: 'https://dav.corp.example/cal/', card: 'https://dav.corp.example/card/'));
  });

  final dav = DavPimService();
  final deletes = <String, Future<void> Function()>{
    'событие': () => dav.deleteEvent(_acc, 'Basic x', 'dav_w1_u1'),
    'контакт': () => dav.deleteContact(_acc, 'Basic x', 'dav_w1_petrov@corp.example'),
    'задача': () => dav.deleteTask(_acc, 'Basic x', 'davt_w1_u1'),
  };

  for (final MapEntry(key: name, value: delete) in deletes.entries) {
    test('$name: версия та же — удалено одним запросом', () async {
      await seen('"1"');
      final s = _Server('"1"');
      await s.run(delete);
      expect(s.etag, isNull);
      expect(s.log, ['DELETE "1"']);
    });

    test('$name: изменено на сервере — не удалено, ошибка понятна', () async {
      await seen('"1"');
      final s = _Server('"2"');
      await s.run(() => expectLater(delete(), throwsA(isA<DavChanged>())));
      expect(s.etag, '"2"', reason: 'чужая правка цела');
    });

    // Ревью 01.01.2027 (DATA-01): неизвестную версию удалять нельзя.
    test('$name: метки нет, на сервере есть — не удалено, выгрузка заново', () async {
      await seen(null);
      final s = _Server('"5"');
      await s.run(() => expectLater(delete(), throwsA(isA<DavChanged>())));
      expect(s.log, ['GET']);
      expect(await DavStore.cursor('w1', DavStore.calendarScope), isNull);
      // Выгрузка принесла метку — повторное удаление проходит.
      await seen('"5"');
      await s.run(delete);
      expect(s.etag, isNull);
    });

    test('$name: меток нет и на сервере — удаляется прочитанная версия', () async {
      await seen(null);
      final s = _Server('"5"', headerEtag: '', modified: 'Fri, 01 Jan 2027 08:00:00 GMT');
      await s.run(delete);
      expect(s.log, ['GET', 'DELETE до Fri, 01 Jan 2027 08:00:00 GMT']);
    });
  }

  test('уже удалено на сервере — не ошибка', () async {
    await seen('"1"');
    await _Server(null).run(deletes['событие']!);
  });

  group('метки нет — запись сверяется по содержимому', () {
    String card(String phone) => 'BEGIN:VCARD\r\nVERSION:3.0\r\nFN:Пётр\r\nEMAIL:petrov@corp.example\r\nTEL;TYPE=WORK:$phone\r\nEND:VCARD\r\n';
    Future<void> put() => DavStore.put('w1', DavKind.contact, 'petrov@corp.example', (
          href: 'https://dav.corp.example/x/1',
          etag: null,
          writable: true,
          print: fieldPrint(DavPimService.contactFields(const ContactModel(
              id: 'x', accountId: 'w1', email: 'petrov@corp.example', displayName: 'Пётр', phoneWork: '100'))),
        ));

    test('та же — удалена с меткой сервера', () async {
      await put();
      final s = _Server('"5"', body: card('100'));
      await s.run(deletes['контакт']!);
      expect(s.log, ['GET', 'DELETE "5"']);
    });

    test('коллега сменил телефон — не удалена', () async {
      await put();
      final s = _Server('"5"', body: card('200'));
      await s.run(() => expectLater(deletes['контакт']!(), throwsA(isA<DavChanged>())));
      expect(s.etag, '"5"');
    });
  });

  test('сервер отказал по версии, а метки в ответе нет — не удалено', () async {
    await seen('"1"');
    final s = _Server('"2"', headerEtag: '');
    await s.run(() => expectLater(deletes['событие']!(), throwsA(isA<DavChanged>())));
    expect(s.log, ['DELETE "1"', 'GET']);
  });

  // Сервер не вернул метку на запись (RFC 4791, 5.3.4).
  group('создано без метки в ответе', () {
    final e = CalendarEventModel(
        id: 'new', accountId: 'w1', title: 'Планёрка', startTime: DateTime.utc(2027, 1, 4, 9), endTime: DateTime.utc(2027, 1, 4, 10), createdAt: DateTime.utc(2027));
    Future<(String id, List<String> log)> create({String Function(String ics)? stored}) async {
      final log = <String>[];
      var body = '';
      late String id;
      await http.runWithClient(() async {
        id = (await dav.createEvent(_acc, 'Basic x', e))!;
        try {
          await dav.deleteEvent(_acc, 'Basic x', id);
        } on DavChanged {
          log.add('изменено');
        }
      }, () => MockClient((r) async {
            if (r.method == 'PROPFIND') {
              return http.Response('''<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
<d:response><d:href>/cal/main/</d:href><d:propstat><d:prop><d:displayname>Main</d:displayname>
<d:resourcetype><d:collection/><c:calendar/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>
</d:multistatus>''', 207);
            }
            log.add('${r.method}${r.headers['If-Match'] == null ? '' : ' ${r.headers['If-Match']}'}');
            if (r.method == 'PUT') {
              body = stored?.call(r.body) ?? r.body;
              return http.Response('', 201);
            }
            if (r.method == 'GET') return http.Response.bytes(utf8.encode(body), 200, headers: {'etag': '"7"'});
            return http.Response('', 204);
          }));
      return (id, log);
    }

    test('метка дочитана — удаление с условием', () async {
      expect((await create()).$2, ['PUT', 'GET', 'DELETE "7"']);
    });

    test('за это время изменил другой — его правка цела', () async {
      final r = await create(stored: (ics) => ics.replaceAll('Планёрка', 'Совещание'));
      expect(r.$2, ['PUT', 'GET', 'GET', 'изменено']);
    });
  });

  test('слабая метка: версия сверяется чтением', () async {
    await seen('W/"1"');
    final same = _Server('W/"1"');
    await same.run(deletes['событие']!);
    expect(same.log, ['GET', 'DELETE']);
    await seen('W/"1"');
    final changed = _Server('W/"2"');
    await changed.run(() => expectLater(deletes['событие']!(), throwsA(isA<DavChanged>())));
    expect(changed.etag, isNotNull);
  });

  test('метка в списке без кавычек или записана иначе — та же версия удаляется', () async {
    await seen('1');
    final quoted = _Server('"1"');
    await quoted.run(deletes['событие']!);
    expect(quoted.etag, isNull);
    await seen('"1"');
    final bare = _Server('"1"', headerEtag: '1');
    await bare.run(deletes['событие']!);
    expect(bare.etag, isNull);
  });

  test('после отказа календарь выгружается заново, а не пропускается по метке', () async {
    await seen('"1"');
    await _Server('"2"').run(() => expectLater(deletes['событие']!(), throwsA(isA<DavChanged>())));
    expect(await DavStore.cursor('w1', DavStore.calendarScope), isNull);
  });

  test('карточка не прочиталась — новая не создаётся; удалена на сервере — создаётся', () async {
    const c = ContactModel(
        id: 'dav_w1_petrov@corp.example', accountId: 'w1', email: 'petrov@corp.example', displayName: 'Пётр');
    await seen('"1"');
    final asked = <String>[];
    Future<void> save(int getStatus) => http.runWithClient(() async => dav.saveContact(_acc, 'Basic x', c),
        () => MockClient((r) async {
              asked.add(r.method);
              return http.Response('', r.method == 'GET' ? getStatus : r.method == 'PUT' ? 201 : 404);
            }));
    await expectLater(save(503), throwsException);
    expect(asked, ['GET']);
    await save(404);
    expect(asked, contains('PUT'));
  });
}

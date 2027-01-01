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
import 'package:ogneliss/data/models/contact_model.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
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
  _Server(this.etag, {this.headerEtag});

  /// Метка текущей версии; null — ресурса нет.
  String? etag;

  /// Как метка записана в заголовке ответа, если не так, как в списке.
  String? headerEtag;
  final log = <String>[];

  http.Response answer(http.Request r) {
    final cond = r.headers['If-Match'];
    log.add('${r.method}${cond == null ? '' : ' $cond'}');
    if (etag == null) return http.Response('', 404);
    final shown = headerEtag ?? etag!;
    if (r.method == 'GET') return http.Response('X', 200, headers: {'etag': shown});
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

    test('$name: метки нет — удаляется без условия', () async {
      await seen(null);
      final s = _Server('"5"');
      await s.run(delete);
      expect(s.log, ['DELETE']);
    });
  }

  test('уже удалено на сервере — не ошибка', () async {
    await seen('"1"');
    await _Server(null).run(deletes['событие']!);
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

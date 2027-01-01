// A2 (ТЗ 6.1, U06, U11, U16): службы — по ящику, а не по адресу; календарь
// и контакты ищутся независимо; старые записи переносятся в базу один раз.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart' show ServiceState;
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/account_services.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:ogneliss/services/mail/dav/dav_store.dart';
import 'package:ogneliss/services/net/system_dns.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _principal = '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:"><d:response><d:href>/</d:href>'
    '<d:propstat><d:prop><d:current-user-principal><d:href>/p/</d:href></d:current-user-principal></d:prop>'
    '<d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>';

AccountModel _acc(String id, {String imap = 'imap.corp.example', String user = 'ivanov'}) => AccountModel(
      id: id,
      type: AccountType.imap,
      email: 'ivanov@corp.example',
      displayName: 'Иванов',
      username: user,
      imapServer: imap,
      createdAt: DateTime(2026),
    );

Future<List<List<DnsRecord>?>> _noDns(List<DnsQuestion> q) async => List.filled(q.length, const <DnsRecord>[]);

const _cal = 'https://imap.corp.example/.well-known/caldav';
const _card = 'https://imap.corp.example/.well-known/carddav';

/// Сервер организации: отвечает только по [up]; остальное на нём — сбой сети,
/// сайт домена — 404.
class _Net {
  _Net(this.up);
  Set<String> up;
  final asked = <String>[];

  late final client = MockClient((r) async {
    asked.add('${r.url}');
    if (r.url.host != 'imap.corp.example') return http.Response('', 404);
    if (r.url.path != '/p/' && !up.any((u) => '${r.url}' == u)) throw const SocketException('нет пути');
    return r.headers['Authorization'] == null ? http.Response('', 401) : http.Response(_principal, 207);
  });

  Future<void> ensure(AccountModel a) =>
      DavDiscovery.ensure(a, null, () async => 'Basic eA==', dns: _noDns, client: client);
}

void main() {
  late AppDatabase db;

  /// Приложение закрыли и открыли: память пуста, база — та же.
  void restart() => AccountServices.reset();

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
    restart();
  });
  tearDown(() async {
    AppDatabase.current = null;
    await db.close();
  });

  group('U06', () {
    test('календарь доступен сразу, контакты — после VPN, без ожидания недели', () async {
      final a = _acc('a'), net = _Net({_cal});
      await net.ensure(a);
      expect(DavDiscovery.calendarFor(a), _cal);
      expect(DavDiscovery.contactsFor(a), isNull);
      expect(AccountServices.state('a', MailService.contacts), ServiceState.unreachable);

      net
        ..up = {_cal, _card}
        ..asked.clear();
      await net.ensure(a);
      expect(net.asked, isEmpty, reason: 'срок ещё не подошёл');

      await AccountServices.retryNow(accountId: 'a');
      await net.ensure(a);
      expect(DavDiscovery.contactsFor(a), _card);
      expect(net.asked.where((u) => u.endsWith('/caldav')), isEmpty, reason: 'найденное не ищется заново');

      restart();
      await AccountServices.load();
      expect(DavDiscovery.calendarFor(a), _cal);
      expect(DavDiscovery.contactsFor(a), _card);
    });

    test('смена сети: повтор только для «не дозвонились» и не чаще раза в 5 минут', () async {
      final a = _acc('a'), net = _Net({});
      await net.ensure(a);
      await AccountServices.retryNow(onlyUnreachable: true);
      expect(AccountServices.due(a, MailService.calendar), isFalse, reason: 'проверено только что');

      final old = DateTime.now().subtract(const Duration(minutes: 6));
      for (final b in await db.select(db.serviceBindings).get()) {
        await db.update(db.serviceBindings).replace(b.copyWith(
            checkedAt: Value(old), state: b.service == 'contacts' ? ServiceState.unknown.name : b.state));
      }
      restart();
      await AccountServices.retryNow(onlyUnreachable: true);
      expect(AccountServices.due(a, MailService.calendar), isTrue);
      expect(AccountServices.due(a, MailService.contacts), isFalse);
    });

    test('служба не найдена, хотя серверы ответили, — через неделю', () async {
      final a = _acc('a');
      await DavDiscovery.ensure(a, null, () async => 'Basic eA==',
          dns: _noDns, client: MockClient((r) async => http.Response('', 404)));
      final b = (await db.select(db.serviceBindings).get()).first;
      expect(b.state, ServiceState.unknown.name);
      expect(b.retryAt!.difference(DateTime.now()).inDays, greaterThanOrEqualTo(6));
    });

    test('недоступный сервер проверяется всё реже', () async {
      final a = _acc('a');
      final waits = <int>[];
      for (var i = 0; i < 6; i++) {
        await AccountServices.found(a, MailService.calendar, ServiceState.unreachable);
        waits.add(AccountServices.of(a, MailService.calendar)!.retryAt!.difference(DateTime.now()).inMinutes + 1);
      }
      expect(waits, [5, 15, 60, 360, 1440, 1440]);
    });

    test('два ящика с одним адресом: службы и удаление — раздельно', () async {
      final a = _acc('a'), b = _acc('b');
      await DavDiscovery.put(a, (cal: 'https://a.example/', card: null));
      await DavDiscovery.put(b, (cal: 'https://b.example/', card: null));
      await DavStore.put('a', DavKind.event, 'u', (href: 'https://a.example/c/1', etag: '"1"', writable: true, print: null));
      await DavStore.put('b', DavKind.event, 'u', (href: 'https://b.example/c/1', etag: '"2"', writable: true, print: null));
      expect(DavDiscovery.calendarFor(a), 'https://a.example/');
      await DavPimService.forgetAccount('b');
      restart();
      await AccountServices.load();
      expect(DavDiscovery.calendarFor(a), 'https://a.example/');
      expect(DavDiscovery.calendarFor(b), isNull);
      expect((await DavStore.get('a', DavKind.event, 'u'))?.etag, '"1"');
      expect(await DavStore.load('b', DavKind.event), isEmpty);
    });

    test('сменили сервер ящика — прежний адрес и записи не действуют', () async {
      await DavDiscovery.put(_acc('a'), (cal: 'https://old.corp.example/', card: null));
      await DavStore.put('a', DavKind.event, 'u', (href: 'https://old.corp.example/c/1', etag: '"1"', writable: true, print: null));
      final moved = _acc('a', imap: 'mail.new.example');
      expect(DavDiscovery.calendarFor(moved), isNull);
      await DavDiscovery.ensure(moved, null, () async => 'Basic eA==',
          dns: _noDns, client: MockClient((r) async => http.Response('', 404)));
      expect(await DavStore.load('a', DavKind.event), isEmpty);
    });
  });

  test('отказ в доступе: пауза переживает перезапуск, найденный адрес остаётся', () async {
    final a = _acc('a');
    await DavDiscovery.put(a, (cal: _cal, card: _card));
    await AccountServices.note('a', MailService.contacts, pause: const Duration(hours: 6));
    restart();
    await AccountServices.load();
    expect(DavPimService.accessDenied('a'), (calendar: false, contacts: true));
    expect(DavDiscovery.contactsFor(a), _card);
    await AccountServices.retryNow(accountId: 'a');
    expect(DavPimService.accessDenied('a').contacts, isFalse);
  });

  group('U16: перенос из настроек', () {
    final old = {
      'u1': {'h': 'https://dav.corp.example/c/1.ics', 'e': '"1"', 'w': false},
      'u2': {'h': 'https://dav.corp.example/c/2.ics', 'e': null},
      'сломано': {'e': '"3"'},
    };

    test('адреса служб: найденное переносится, «не нашлось» — ищется заново', () async {
      SharedPreferences.setMockInitialValues({
        'dav_found_a': jsonEncode({'email': 'ivanov@corp.example', 'cal': _cal, 'card': null, 'at': '2026-12-31T00:00:00'}),
      });
      await AccountServices.load();
      final a = _acc('a');
      expect(DavDiscovery.calendarFor(a), _cal);
      expect(AccountServices.due(a, MailService.contacts), isTrue);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
      restart();
      await AccountServices.load();
      expect(DavDiscovery.calendarFor(a), _cal);
    });

    test('записи: счётчики и версии те же, второй раз не переносятся', () async {
      SharedPreferences.setMockInitialValues({'dav_res_a': jsonEncode(old)});
      final got = await DavStore.load('a', DavKind.event);
      expect(got.keys, unorderedEquals(['u1', 'u2']));
      expect(got['u1'], (href: 'https://dav.corp.example/c/1.ics', etag: '"1"', writable: false, print: null));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('dav_res_a'), isNull);

      // Фоновый изолят со старой копией настроек не воскрешает удалённое.
      await DavStore.remove('a', DavKind.event, 'u1');
      await prefs.setString('dav_res_a', jsonEncode(old));
      expect((await DavStore.load('a', DavKind.event)).keys, ['u2']);
    });

    test('база недоступна — настройки целы, ответ — ошибка, а не «записей нет»', () async {
      SharedPreferences.setMockInitialValues({'dav_res_a': jsonEncode(old)});
      AppDatabase.current = null;
      await expectLater(DavStore.load('a', DavKind.event), throwsStateError);
      expect((await SharedPreferences.getInstance()).getString('dav_res_a'), isNotNull);
      AppDatabase.current = db;
      expect(await DavStore.load('a', DavKind.event), hasLength(2));
    });
  });

  group('U11: метка изменений', () {
    final a = _acc('a');
    var tag = 'v1';
    var reports = 0;
    const ics = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:u1\r\nSUMMARY:Встреча\r\n'
        'DTSTART:{day}T100000Z\r\nDTEND:{day}T110000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    String multi(String href, String prop) =>
        '<?xml version="1.0"?><d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" '
        'xmlns:cs="http://calendarserver.org/ns/"><d:response><d:href>$href</d:href><d:propstat><d:prop>$prop'
        '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>';
    final server = MockClient((r) async {
      if (r.method == 'REPORT') {
        reports++;
        final now = DateTime.now();
        final day = '${now.year}${'${now.month}'.padLeft(2, '0')}${'${now.day}'.padLeft(2, '0')}';
        return http.Response.bytes(
            utf8.encode(multi('/c/1.ics',
                '<d:getetag>"1"</d:getetag><c:calendar-data>${ics.replaceAll('{day}', day)}</c:calendar-data>')),
            207);
      }
      if (r.url.path == '/c/' && r.headers['Depth'] == '0') {
        return http.Response(multi('/c/', '<cs:getctag>$tag</cs:getctag>'), 207);
      }
      return http.Response(
          multi('/c/',
              '<d:current-user-principal><d:href>/p/</d:href></d:current-user-principal>'
              '<c:calendar-home-set><d:href>/home/</d:href></c:calendar-home-set>'
              '<d:resourcetype><d:collection/><c:calendar/></d:resourcetype><d:displayname>Main</d:displayname>'),
          207);
    });

    test('пока события не записаны, выгрузка повторяется', () async {
      await DavDiscovery.put(a, (cal: 'https://imap.corp.example/', card: null));
      Future<({List events, bool ok, Commit commit})> fetch() => http.runWithClient(() async {
            final r = await DavPimService().fetchEventsResult(a, 'Basic x', allowSkip: true);
            return (events: r.events, ok: r.ok, commit: r.commit);
          }, () => server);

      final first = await fetch();
      expect(first.events, hasLength(1));
      // Приложение закрыли до записи событий: метки нет — снова полная выгрузка.
      expect((await fetch()).events, hasLength(1));
      expect(reports, 2);
      // Записали — метка запомнена, без изменений выгрузки нет.
      await first.commit();
      expect((await fetch()).ok, isFalse);
      expect(reports, 2);
      tag = 'v2';
      expect((await fetch()).events, hasLength(1));
    });
  });
}

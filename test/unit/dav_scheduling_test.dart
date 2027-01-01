// B1 (ТЗ 7.2, I07): приглашения и занятость на сервере календаря (CalDAV)
// рабочей почты — встреча, которую перенесли, обновляется, организатор
// получает один ответ, занятость отдаёт сервер.

import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/calendar_event_model.dart';
import 'package:ogneliss/data/models/free_busy_view.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:ogneliss/services/mail/dav/dav_store.dart';
import 'package:ogneliss/services/mail/dav/ical_parser.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _acc(String id, String email) => AccountModel(
    id: id,
    type: AccountType.imap,
    email: email,
    displayName: '',
    username: email,
    imapServer: 'imap.${email.split('@').last}',
    createdAt: DateTime(2027));

final _me = _acc('w1', 'me@corp.example');

String _ev(
        {int seq = 0,
        String start = '20270112T070000Z',
        String end = '20270112T080000Z',
        String title = 'Совещание',
        String extra = '',
        String organizer = 'ORGANIZER;CN=Босс'}) =>
    'BEGIN:VEVENT\r\nUID:u1\r\nSEQUENCE:$seq\r\nDTSTART:$start\r\nDTEND:$end\r\nSUMMARY:$title\r\n'
    '$organizer:mailto:boss@corp.example\r\n'
    'ATTENDEE;PARTSTAT=NEEDS-ACTION;RSVP=TRUE:mailto:me@corp.example\r\n'
    'ATTENDEE;PARTSTAT=ACCEPTED:mailto:other@corp.example\r\n${extra}END:VEVENT\r\n';

String _cal(String events, {String? method}) =>
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\n${method == null ? '' : 'METHOD:$method\r\n'}${events}END:VCALENDAR\r\n';

const _alarm = 'BEGIN:VALARM\r\nACTION:DISPLAY\r\nTRIGGER:-PT7M\r\nEND:VALARM\r\n';

String _merge(String stored, String invite, [String st = 'ACCEPTED']) =>
    ICalITip.merge(stored, invite, email: 'me@corp.example', partstat: st);

int _count(String s, String what) => what.allMatches(s).length;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('ответ на приглашение в сохранённом событии', () {
    test('то же приглашение — меняется только наш ответ', () {
      final out = _merge(_cal(_ev(extra: _alarm)), _cal(_ev(title: 'Другое'), method: 'REQUEST'));
      expect(out, allOf(contains('SUMMARY:Совещание'), contains('PARTSTAT=ACCEPTED:mailto:me@'), contains('TRIGGER:-PT7M')));
      expect(out, contains('PARTSTAT=ACCEPTED:mailto:other@'));
      expect(_count(out, 'BEGIN:VEVENT'), 1);
      expect(out, isNot(contains('METHOD')));
    });

    test('встречу перенесли — новое время, своё напоминание цело, чужое не пришло', () {
      final out = _merge(
          _cal(_ev(extra: _alarm)),
          _cal(_ev(seq: 1, start: '20270113T090000Z', end: '20270113T100000Z', extra: _alarm.replaceAll('7M', '99M')),
              method: 'REQUEST'),
          'TENTATIVE');
      expect(ICalParser.parse(out).single.start!.toUtc(), DateTime.utc(2027, 1, 13, 9));
      expect(out, contains('PARTSTAT=TENTATIVE:mailto:me@'));
      expect(out, allOf(contains('TRIGGER:-PT7M'), isNot(contains('99M'))));
    });

    test('открыли старое письмо — время не откатывается', () {
      final out = _merge(_cal(_ev(seq: 2, start: '20270113T090000Z', end: '20270113T100000Z')), _cal(_ev(seq: 1)));
      expect(ICalParser.parse(out).single.start!.toUtc(), DateTime.utc(2027, 1, 13, 9));
    });

    test('перенесли одно вхождение — серия прежняя, её ответ тоже', () {
      final series = _cal(_ev(extra: 'RRULE:FREQ=DAILY;COUNT=5\r\n'));
      final out = _merge(
          series,
          _cal(_ev(seq: 1, start: '20270114T120000Z', end: '20270114T130000Z', extra: 'RECURRENCE-ID:20270114T070000Z\r\n')),
          'DECLINED');
      final evs = ICalParser.parse(out);
      expect(evs, hasLength(2));
      expect(evs.first.rrule, isNotNull);
      expect(evs.first.start!.toUtc(), DateTime.utc(2027, 1, 12, 7));
      expect(evs.last.start!.toUtc(), DateTime.utc(2027, 1, 14, 12));
      expect(_count(out, 'PARTSTAT=NEEDS-ACTION'), 1);
      expect(_count(out, 'PARTSTAT=DECLINED'), 1);
      // Ответ на то же вхождение ещё раз — второго такого не появляется.
      expect(ICalParser.parse(_merge(out, _cal(_ev(seq: 1, extra: 'RECURRENCE-ID:20270114T070000Z\r\n')))), hasLength(2));
    });

    test('серию перенесли — исключения старых дней уходят; не перенесли — остаются', () {
      const ex = 'RECURRENCE-ID:20270114T070000Z\r\n';
      final stored = _cal('${_ev(extra: 'RRULE:FREQ=DAILY;COUNT=5\r\n')}${_ev(extra: ex)}');
      final moved = _cal(_ev(seq: 1, start: '20270112T100000Z', end: '20270112T110000Z', extra: 'RRULE:FREQ=DAILY;COUNT=5\r\n'));
      expect(ICalParser.parse(_merge(stored, moved)), hasLength(1));
      final renamed = _cal(_ev(seq: 1, title: 'Новое', extra: 'RRULE:FREQ=DAILY;COUNT=5\r\n'));
      expect(ICalParser.parse(_merge(stored, renamed)), hasLength(2));
    });

    test('часовой пояс нового времени добавляется один раз', () {
      const zone = 'BEGIN:VTIMEZONE\r\nTZID:Europe/Moscow\r\nEND:VTIMEZONE\r\n';
      final inv = _cal('$zone${_ev(seq: 1).replaceFirst('DTSTART:20270112T070000Z', 'DTSTART;TZID=Europe/Moscow:20270112T120000')}');
      final once = _merge(_cal(_ev()), inv);
      expect(_count(once, 'BEGIN:VTIMEZONE'), 1);
      expect(once.indexOf('BEGIN:VTIMEZONE'), lessThan(once.indexOf('BEGIN:VEVENT')));
      expect(_count(_merge(once, inv), 'BEGIN:VTIMEZONE'), 1);
    });

    test('сервер сообщил организатору сам — по отметке', () {
      String org(String p) => _cal(_ev(organizer: 'ORGANIZER$p'));
      expect(ICalITip.organizerTold(org(';SCHEDULE-STATUS=1.1')), isTrue);
      expect(ICalITip.organizerTold(org(';SCHEDULE-STATUS="2.0;Success"')), isTrue);
      expect(ICalITip.organizerTold(org(';SCHEDULE-STATUS=5.1')), isFalse);
      expect(ICalITip.organizerTold(org('')), isFalse);
      // Отметка прошлой отправки нового ответа не касается.
      expect(ICalITip.organizerTold(_merge(org(';SCHEDULE-STATUS="1.2;Delivered"'), _cal(_ev()))), isFalse);
    });
  });

  group('сервер', () {
    final dav = DavPimService();
    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
      await DavPimService.forgetAccount('w1');
      await DavDiscovery.put(_me, (cal: 'https://dav.corp.example/cal/', card: null));
    });
    tearDown(() => AppDatabase.current?.close());

    const ns = 'xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"';
    Future<({bool saved, bool told})> answer(String mark, {bool auto = false, bool known = false}) async {
      var body = _cal(_ev());
      await DavStore.put('w1', DavKind.event, 'u1',
          (href: 'https://dav.corp.example/cal/1.ics', etag: '"1"', writable: true, print: null));
      return http.runWithClient(
          () => dav.applyInvite(_me, 'Basic x', _cal(_ev(), method: 'REQUEST'), 'ACCEPTED'),
          () => MockClient((r) async {
                if (r.method == 'OPTIONS') {
                  expect(r.url.toString(), 'https://dav.corp.example/cal/');
                  return http.Response('', 200, headers: {'dav': '1, 2${auto ? ', calendar-auto-schedule' : ''}'});
                }
                if (r.method == 'PROPFIND') {
                  return http.Response.bytes(
                      utf8.encode('<d:multistatus $ns><d:response><d:href>/</d:href><d:propstat><d:prop>'
                          '<c:schedule-outbox-URL><d:href>/outbox/</d:href></c:schedule-outbox-URL>'
                          '</d:prop></d:propstat></d:response></d:multistatus>'),
                      207);
                }
                if (r.method == 'POST') {
                  final who = RegExp('ATTENDEE:mailto:(.*)').firstMatch(r.body)![1]!.trim();
                  return http.Response.bytes(
                      utf8.encode('<c:schedule-response $ns><c:response><c:recipient>mailto:$who</c:recipient>'
                          '<c:request-status>${known ? '2.0;Success' : '3.7;Invalid'}</c:request-status>'
                          '<c:calendar-data>${_cal('BEGIN:VFREEBUSY\r\nEND:VFREEBUSY\r\n')}</c:calendar-data>'
                          '</c:response></c:schedule-response>'),
                      200);
                }
                if (r.method == 'PUT') {
                  body = utf8.decode(r.bodyBytes).replaceFirst('ORGANIZER', 'ORGANIZER$mark');
                  return http.Response('', 204, headers: {'etag': '"2"'});
                }
                return http.Response.bytes(utf8.encode(body), 200, headers: {'etag': '"1"'});
              }));
    }

    test('ответ ушёл от сервера — письмо не нужно; отметки нет или отказ — нужно', () async {
      expect(await answer(';SCHEDULE-STATUS="1.1;Sent"'), (saved: true, told: true));
      expect(await answer(''), (saved: true, told: false));
      expect(await answer(';SCHEDULE-STATUS=5.3'), (saved: true, told: false));
    });

    test('SOGo: отметки нет, но сервер рассылает сам и знает организатора — письмо было бы вторым', () async {
      expect((await answer('', auto: true, known: true)).told, isTrue);
      expect((await answer('', auto: true)).told, isFalse, reason: 'чужой организатор — письмо нужно');
      expect((await answer(';SCHEDULE-STATUS=5.3', auto: true, known: true)).told, isFalse);
    });

    test('отказ на встречу с людьми виден сразу, без людей — остаётся на телефоне, как раньше', () async {
      Future<String?> create(int code, {bool people = true}) => http.runWithClient(
          () => dav.createEvent(
              _me,
              'Basic x',
              CalendarEventModel(
                  id: 'n',
                  accountId: 'w1',
                  title: 'x',
                  startTime: DateTime.utc(2027, 1, 12, 8),
                  endTime: DateTime.utc(2027, 1, 12, 9),
                  attendees: [if (people) const EventAttendee(email: 'room@corp.example')],
                  createdAt: DateTime.utc(2027))),
          () => MockClient((r) async => r.method == 'PUT'
              ? http.Response.bytes(utf8.encode('<e>{"reject":"Комната занята"}</e>'), code)
              : http.Response('', 404)));
      await expectLater(create(409),
          throwsA(isA<DavRefused>().having((e) => e.reason, 'причина', 'Комната занята')));
      expect(await create(409, people: false), isNull);
      expect(await create(201), isNotNull);
    });

    Future<(Map<String, String>, List<http.Request>)> busy({bool outbox = true}) async {
      final asked = <http.Request>[];
      http.Response x(String s, [int code = 207]) => http.Response.bytes(utf8.encode(s), code);
      final r = await http.runWithClient(
          () => dav.freeBusy(_me, 'Basic x', ['Boss@corp.example', 'out@x.ru'], DateTime.utc(2027, 1, 12, 8), DateTime.utc(2027, 1, 12, 12)),
          () => MockClient((r) async {
                asked.add(r);
                if (r.method == 'POST') {
                  final fb = _cal('BEGIN:VFREEBUSY\r\nFREEBUSY:20270112T083000Z/20270112T091000Z,20270112T100000Z/PT30M\r\n'
                      'FREEBUSY;FBTYPE=BUSY-TENTATIVE:20270112T110000Z/20270112T113000Z\r\nEND:VFREEBUSY\r\n');
                  return x('<c:schedule-response $ns><c:response><c:recipient><d:href>mailto:boss@corp.example</d:href></c:recipient>'
                      '<c:request-status>2.0;Success</c:request-status><c:calendar-data>$fb</c:calendar-data></c:response>'
                      '<c:response><c:recipient><d:href>mailto:out@x.ru</d:href></c:recipient>'
                      '<c:request-status>3.7;Invalid calendar user</c:request-status></c:response></c:schedule-response>', 200);
                }
                final prop = r.body.contains('schedule-outbox')
                    ? '${outbox ? '<c:schedule-outbox-URL><d:href>/outbox/</d:href></c:schedule-outbox-URL>' : ''}'
                        '<c:calendar-user-address-set><d:href>/p/</d:href><d:href>mailto:me@corp.example</d:href></c:calendar-user-address-set>'
                    : '<d:current-user-principal><d:href>/p/</d:href></d:current-user-principal>';
                return x('<d:multistatus $ns><d:response><d:href>/</d:href><d:propstat><d:prop>$prop</d:prop></d:propstat></d:response></d:multistatus>');
              }));
      return (r, asked);
    }

    test('занятость: по получасам, кого сервер не знает — отдельно', () async {
      final (map, asked) = await busy();
      expect(map, {'boss@corp.example': '02202010'});
      expect(asked.last.url.toString(), 'https://dav.corp.example/outbox/');
      expect(asked.last.body, allOf(contains('DTSTART:20270112T080000Z'), contains('ORGANIZER:mailto:me@corp.example')));
      final view = FreeBusyView.of(map, ['Boss@corp.example', 'out@x.ru'], startLocal: DateTime(2027, 1, 12, 8));
      expect(view.unknown, ['out@x.ru']);
      expect(view.busyWindows(), hasLength(3));
      expect((await busy()).$2, hasLength(1), reason: 'куда спрашивать, уже известно');
    });

    test('сервер занятость не отдаёт — кнопки больше нет; у личной почты её не было', () async {
      expect(MailEngineService.hasFreeBusy(_me), isTrue);
      expect((await busy(outbox: false)).$1, isEmpty);
      expect(MailEngineService.hasFreeBusy(_me), isFalse);
      for (final e in ['me@gmail.com', 'me@yandex.ru', 'me@mail.ru', 'me@icloud.com']) {
        expect(MailEngineService.hasFreeBusy(_acc('p', e)), isFalse, reason: e);
      }
    });
  });
}

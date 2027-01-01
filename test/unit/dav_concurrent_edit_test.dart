// Запись изменили и здесь, и на сервере (ревью 30.12.2026, пункт 7; U12):
// разные поля складываются, одно и то же поле события — вопрос человеку.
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
import 'package:ogneliss/data/models/task_model.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_store.dart';
import 'package:ogneliss/services/mail/dav/dav_merge.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:ogneliss/services/mail/dav/ical_parser.dart';
import 'package:ogneliss/services/mail/dav/vcard_parser.dart';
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

String _event({String title = 'Совещание', String place = 'Ромашка', int hour = 7, String? rrule, String extra = ''}) =>
    'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\nUID:u1\r\n'
    'DTSTART:20270112T${'$hour'.padLeft(2, '0')}0000Z\r\nDTEND:20270112T${'${hour + 1}'.padLeft(2, '0')}0000Z\r\n'
    '${rrule == null ? '' : 'RRULE:$rrule\r\n'}'
    'SUMMARY:$title\r\nLOCATION:$place\r\nDESCRIPTION:Повестка\r\nEND:VEVENT\r\n${extra}END:VCALENDAR\r\n';

CalendarEventModel _model(
        {String id = 'dav_w1_u1', String title = 'Совещание', String? place = 'Ромашка', int hour = 7, int day = 12,
        String? text = 'Повестка', RecurrenceType rec = RecurrenceType.none}) =>
    CalendarEventModel(
      id: id,
      accountId: 'w1',
      title: title,
      location: place,
      description: text,
      startTime: DateTime.utc(2027, 1, day, hour),
      endTime: DateTime.utc(2027, 1, day, hour + 1),
      recurrence: rec,
      createdAt: DateTime(2026),
    );

/// Сервер с одним ресурсом; [race] — что на нём окажется после первого чтения.
class _Server {
  _Server(this.body, this.etag, {this.race});
  String body;
  int etag;
  String? race;
  int puts = 0;

  Future<T> run<T>(Future<T> Function() f) => http.runWithClient(
      f,
      () => MockClient((r) async {
            if (r.method == 'GET') {
              final out = http.Response.bytes(utf8.encode(body), 200, headers: {'etag': '"$etag"'});
              if (race != null) {
                body = race!;
                race = null;
                etag++;
              }
              return out;
            }
            if (r.method == 'PUT') {
              if (r.headers['If-Match'] != '"$etag"') return http.Response('', 412);
              puts++;
              body = utf8.decode(r.bodyBytes);
              etag++;
              return http.Response('', 204, headers: {'etag': '"$etag"'});
            }
            return http.Response('', 404);
          }));

  VEvent get event => ICalParser.parse(body).firstWhere((e) => e.recurrenceId == null);
}

void main() {
  final dav = DavPimService();

  setUp(() async {
    AccountServices.reset();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
    await DavDiscovery.put(_acc, (cal: 'https://dav.corp.example/cal/', card: 'https://dav.corp.example/card/'));
    SharedPreferences.setMockInitialValues({
      'dav_res_w1': jsonEncode({
        'u1': {'h': 'https://dav.corp.example/cal/1.ics', 'e': '"1"', 'w': true},
      }),
    });
  });

  group('Событие', () {
    test('разные поля: моё название и чужое место — обе правки целы', () async {
      final s = _Server(_event(place: 'Лютик', hour: 9), 2);
      final saved = await s.run(() => dav.updateEvent(_acc, 'Basic x', _model(title: 'Планёрка'), seen: _model()));
      expect(s.event.summary, 'Планёрка');
      expect(s.event.location, 'Лютик');
      expect(s.event.start!.toUtc(), DateTime.utc(2027, 1, 12, 9));
      expect(saved.location, 'Лютик', reason: 'на телефоне — то же, что записано');
      expect(saved.startTime.toUtc(), DateTime.utc(2027, 1, 12, 9));
    });

    test('одно поле: ничего не записано, видна версия сервера', () async {
      final s = _Server(_event(place: 'Лютик', hour: 9), 2);
      late DavEventConflict c;
      await s.run(() async {
        try {
          await dav.updateEvent(_acc, 'Basic x', _model(title: 'Планёрка', hour: 11), seen: _model());
          fail('должен быть вопрос');
        } on DavEventConflict catch (e) {
          c = e;
        }
      });
      expect(s.puts, 0);
      expect(c.parts, {EventPart.time});
      expect(c.server.startTime.toUtc(), DateTime.utc(2027, 1, 12, 9));

      // «Моя правка»: время моё, название моё, место чужое.
      final body = s.body;
      await s.run(() => dav.updateEvent(_acc, 'Basic x', c.mine, seen: c.server));
      expect(s.event.start!.toUtc(), DateTime.utc(2027, 1, 12, 11));
      expect(s.event.location, 'Лютик');
      expect(s.event.summary, 'Планёрка');

      // «Как на сервере»: время чужое, название всё равно моё.
      final other = _Server(body, 2);
      await other.run(() => dav.updateEvent(_acc, 'Basic x', c.theirs, seen: c.server));
      expect(other.event.start!.toUtc(), DateTime.utc(2027, 1, 12, 9));
      expect(other.event.summary, 'Планёрка');
    });

    test('оба поставили одно и то же — без вопроса', () async {
      final s = _Server(_event(hour: 9), 2);
      await s.run(() => dav.updateEvent(_acc, 'Basic x', _model(hour: 9), seen: _model()));
      expect(s.puts, 1);
    });

    test('изменили между чтением и записью (412) — вопрос, а не молчаливая замена', () async {
      final s = _Server(_event(), 1, race: _event(title: 'Отменено?'));
      await s.run(() => expectLater(dav.updateEvent(_acc, 'Basic x', _model(title: 'Планёрка'), seen: _model()),
          throwsA(isA<DavEventConflict>())));
      expect(s.event.summary, 'Отменено?');
    });

    test('версия та же — вопроса нет, даже если поле прочиталось иначе', () async {
      final s = _Server(_event(title: 'Совещание  отдела'), 1);
      await s.run(() => dav.updateEvent(_acc, 'Basic x', _model(title: 'Планёрка'), seen: _model()));
      expect(s.event.summary, 'Планёрка');
    });

    test('вхождение серии: сравнивается с этим вхождением', () async {
      // Коллега перенёс вхождение 19 января на 9:00, я меняю его место.
      const moved = 'BEGIN:VEVENT\r\nUID:u1\r\nRECURRENCE-ID:20270119T070000Z\r\nDTSTART:20270119T090000Z\r\n'
          'DTEND:20270119T100000Z\r\nSUMMARY:Совещание\r\nLOCATION:Ромашка\r\nDESCRIPTION:Повестка\r\nEND:VEVENT\r\n';
      final s = _Server(_event(rrule: 'FREQ=WEEKLY', extra: moved), 2);
      const id = 'dav_w1_u1#20270119';
      await s.run(() => dav.updateEvent(
          _acc, 'Basic x', _model(id: id, day: 19, place: 'Лютик', rec: RecurrenceType.weekly),
          seen: _model(id: id, day: 19, rec: RecurrenceType.weekly)));
      final o = ICalParser.parse(s.body).singleWhere((e) => e.recurrenceId != null);
      expect(o.location, 'Лютик');
      expect(o.start!.toUtc(), DateTime.utc(2027, 1, 19, 9), reason: 'перенос коллеги цел');
      expect(s.event.location, 'Ромашка');
    });
  });

  group('Контакт и задача: чужая правка другого поля не пропадает', () {
    String card({String phone = '+7 1', String title = 'Инженер'}) =>
        'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:c1\r\nFN:Пётр Петров\r\nN:Петров;Пётр;;;\r\n'
        'EMAIL:petrov@corp.example\r\nTEL;TYPE=CELL:$phone\r\nTITLE:$title\r\nEND:VCARD\r\n';
    ContactModel contact({String phone = '+7 1', String title = 'Инженер'}) => ContactModel(
        id: 'dav_w1_petrov@corp.example',
        accountId: 'w1',
        email: 'petrov@corp.example',
        displayName: 'Пётр Петров',
        firstName: 'Пётр',
        lastName: 'Петров',
        phoneMobile: phone,
        jobTitle: title,
        source: ContactSource.personal);

    Future<VCardData> save(_Server s, ContactModel c) async {
      await s.run(() => dav.saveContact(_acc, 'Basic x', c));
      return VCardParser.parse(s.body).single;
    }

    test('контакт', () async {
      SharedPreferences.setMockInitialValues({
        'dav_card_w1': jsonEncode({
          'petrov@corp.example': {'h': 'https://dav.corp.example/card/1.vcf', 'e': '"1"'},
        }),
      });
      // Записали один раз — рядом с адресом остался отпечаток полей.
      final s = _Server(card(), 1);
      await save(s, contact());
      expect((await SharedPreferences.getInstance()).getString('dav_card_w1'), isNull, reason: 'перенесено в базу');
      final print = (await DavStore.get('w1', DavKind.contact, 'petrov@corp.example'))!.print!;
      expect(print, isNot(contains('Инженер')), reason: 'в базе — только отпечаток');

      // Коллега сменил должность, я — телефон.
      s
        ..body = card(title: 'Директор')
        ..etag = 7;
      var vc = await save(s, contact(phone: '+7 2'));
      expect(vc.phoneMobile, '+7 2');
      expect(vc.title, 'Директор');

      // Оба сменили должность — остаётся моя.
      s
        ..body = card(title: 'Директор')
        ..etag = 9;
      vc = await save(s, contact(phone: '+7 2', title: 'Советник'));
      expect(vc.title, 'Советник');
    });

    test('контакт из редактора: одно поле изменили оба — вопрос, остальное складывается', () async {
      await DavStore.put('w1', DavKind.contact, 'petrov@corp.example',
          (href: 'https://dav.corp.example/card/1.vcf', etag: '"1"', writable: true,
           print: fieldPrint(DavPimService.contactFields(contact()))));
      _Server changed() => _Server(card(title: 'Директор', phone: '+7 1'), 2);
      final mine = contact(title: 'Советник', phone: '+7 2');
      Future<String?> push(_Server s, OnConflict on) =>
          s.run(() => dav.saveContact(_acc, 'Basic x', mine, onConflict: on));

      final asked = changed();
      await expectLater(push(asked, OnConflict.ask),
          throwsA(isA<DavContactConflict>().having((e) => e.fields, 'поля', {8: 'Директор'})));
      expect(asked.puts, 0, reason: 'до ответа ничего не записано');

      // «Как на сервере»: должность чужая, мой телефон всё равно уходит.
      final theirs = changed();
      await push(theirs, OnConflict.theirs);
      var vc = VCardParser.parse(theirs.body).single;
      expect((vc.title, vc.phoneMobile), ('Директор', '+7 2'));

      await DavStore.put('w1', DavKind.contact, 'petrov@corp.example',
          (href: 'https://dav.corp.example/card/1.vcf', etag: '"1"', writable: true,
           print: fieldPrint(DavPimService.contactFields(contact()))));
      final own = changed();
      await push(own, OnConflict.mine);
      vc = VCardParser.parse(own.body).single;
      expect((vc.title, vc.phoneMobile), ('Советник', '+7 2'));
    });

    test('задача', () async {
      String todo({String title = 'Отчёт', String status = 'NEEDS-ACTION'}) =>
          'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VTODO\r\nUID:t1\r\nSUMMARY:$title\r\nSTATUS:$status\r\n'
          'PRIORITY:5\r\nEND:VTODO\r\nEND:VCALENDAR\r\n';
      TaskModel task({String title = 'Отчёт', DateTime? due}) =>
          TaskModel(id: 'davt_w1_t1', accountId: 'w1', title: title, dueDate: due, createdAt: DateTime(2026));
      SharedPreferences.setMockInitialValues({
        'dav_todo_w1': jsonEncode({
          't1': {'h': 'https://dav.corp.example/cal/t1.ics', 'e': '"1"'},
        }),
      });
      final s = _Server(todo(), 1);
      await s.run(() => dav.saveTask(_acc, 'Basic x', task()));
      s
        ..body = todo(status: 'COMPLETED')
        ..etag = 7;
      final due = DateTime(2027, 2, 3, 12);
      await s.run(() => dav.saveTask(_acc, 'Basic x', task(title: 'Отчёт за год', due: due)));
      final v = ICalTodoParser.parse(s.body).single;
      expect(v.summary, 'Отчёт за год');
      expect(v.due, due);
      expect(v.isDone, isTrue, reason: 'коллега отметил выполненной');
    });
  });
}

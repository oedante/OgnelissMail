// Проверки на настоящих серверах: стенд SOGo + Dovecot + Postfix
// (tool/stand/sogo, ТЗ 8.2). Без стенда (STAND_CA не задан) пропускаются.
//
// Запуск: tool/stand/sogo/up.sh && tool/stand/sogo/test.sh

import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart' show ImapNoRight, ServiceState;
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/calendar_event_model.dart';
import 'package:ogneliss/data/models/contact_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/models/task_model.dart';
import 'package:ogneliss/services/mail/account_services.dart';
import 'package:ogneliss/services/mail/dav/dav_credentials.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/mail/sieve/managesieve_client.dart';
import 'package:ogneliss/services/mail/sieve/sieve_rules.dart';
import 'package:ogneliss/services/mail/sieve/sieve_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _host = 'mail.corp.test';
final _ca = Platform.environment['STAND_CA'];
final _run = Random().nextInt(1 << 30).toRadixString(36);

AccountModel _acc(String u) => AccountModel(
    id: u,
    type: AccountType.imap,
    email: '$u@corp.test',
    displayName: 'Человек $u',
    username: '$u@corp.test',
    imapServer: _host,
    imapPort: 993,
    imapEncryption: EncryptionType.ssl,
    smtpServer: _host,
    smtpPort: 465,
    smtpEncryption: EncryptionType.ssl,
    createdAt: DateTime(2027),
    syncDays: 0);

final a = _acc('a'), b = _acc('b'), d = _acc('d');
String _auth(AccountModel x) => DavCredentials.basic(x.username, 'stand-${x.id}');

/// Команда IMAP другим клиентом: openssl, без кода приложения.
Future<String> _raw(AccountModel x, List<String> commands) async {
  final s = await SecureSocket.connect(_host, 993);
  final out = StringBuffer();
  final sub = s.listen((c) => out.write(String.fromCharCodes(c)));
  Future<void> ask(String tag, String cmd) async {
    s.write('$tag $cmd\r\n');
    for (var i = 0; i < 100 && !out.toString().contains('\n$tag ') && !out.toString().startsWith('$tag '); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  await ask('L', 'LOGIN ${x.email} stand-${x.id}');
  for (final (i, c) in commands.indexed) {
    await ask('T$i', c);
  }
  await sub.cancel();
  s.destroy();
  return '$out';
}

/// Запрос DAV другим клиентом.
Future<(int, String)> _http(String method, String path, AccountModel x, {String? body, String? type}) async {
  final c = HttpClient();
  final r = await c.openUrl(method, Uri.parse('https://$_host$path'));
  r.headers.set('authorization', _auth(x));
  if (type != null) r.headers.set('content-type', type);
  if (body != null) r.add(utf8.encode(body));
  final a = await r.close();
  final t = await utf8.decodeStream(a);
  c.close();
  return (a.statusCode, t);
}

Future<T> _until<T>(Future<T> Function() read, bool Function(T) ok) async {
  var v = await read();
  for (var i = 0; i < 25 && !ok(v); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 200));
    v = await read();
  }
  return v;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  if (_ca == null) {
    test('стенд не запущен', () {}, skip: 'tool/stand/sogo/up.sh');
    return;
  }

  late ImapService imap;
  final dav = DavPimService();

  setUpAll(() {
    HttpOverrides.global = null;
    SecurityContext.defaultContext.setTrustedCertificates(_ca!);
  });

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({for (final x in [a, b, d]) 'pwd_${x.id}': 'stand-${x.id}'});
    SharedPreferences.setMockInitialValues({});
    AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
    await AccountServices.load();
    for (final x in [a, b, d]) {
      await DavPimService.forgetAccount(x.id);
    }
    imap = ImapService(SecureStorageService());
  });
  tearDown(() async {
    imap.dispose();
    await AppDatabase.current?.close();
  });

  Future<void> bind(AccountModel x) =>
      DavDiscovery.ensure(x, null, () async => _auth(x), dns: (q) async => [for (final _ in q) const []]);

  Future<List<EmailModel>> box(AccountModel x, String folder, String subject) async =>
      [for (final m in await imap.getEmails(x, folderId: folder)) if (m.subject == subject) m];

  group('почта', () {
    test('папки: служебные узнаются, кириллица и вложенность', () async {
      final boxes = await imap.getFolders(a);
      expect({for (final f in boxes) f.type},
          containsAll([FolderType.inbox, FolderType.sent, FolderType.drafts, FolderType.trash, FolderType.junk]));
      final top = await imap.createFolder(a, 'Проекты $_run');
      expect(top, isNotNull);
      final sub = await imap.createFolder(a, 'Сметы & «акты»', parentPath: top);
      final after = await imap.getFolders(a);
      final child = after.firstWhere((f) => (f.serverPath ?? f.id) == sub);
      expect(child.displayName, 'Сметы & «акты»');
      expect(await imap.deleteFolder(a, path: sub!), isTrue);
      expect(await imap.deleteFolder(a, path: top!), isTrue);
    });

    test('I05: письмо с вложением и скрытой копией — по одному экземпляру, Bcc не раскрыт', () async {
      final subject = 'Договор $_run';
      final file = Uint8List.fromList(List.generate(70000, (i) => (i * 31) & 0xff));
      await imap.sendEmail(a,
          to: [const EmailAddress(email: 'b@corp.test')],
          bcc: [const EmailAddress(email: 'd@corp.test')],
          subject: subject,
          bodyHtml: '<p>Добрый день, <b>Борис</b></p>',
          attachments: [(name: 'смета №1.bin', contentType: 'application/octet-stream', bytes: file)],
          clientId: 'm${_run.padLeft(14, '0')}');
      final got = await _until(() => box(b, 'INBOX', subject), (l) => l.isNotEmpty);
      expect(got, hasLength(1));
      expect(await _until(() => box(d, 'INBOX', subject), (l) => l.isNotEmpty), hasLength(1));
      final uid = _uid(got.single);
      final raw = String.fromCharCodes((await imap.fetchRawMessage(b, folderId: 'INBOX', uid: uid))!);
      expect(raw.toLowerCase(), isNot(contains('d@corp.test')));
      final full = await imap.getEmailDetail(b, folderId: 'INBOX', uid: uid);
      final att = full!.attachments.single;
      expect(att.name, 'смета №1.bin');
      expect(await imap.sentHas(a, clientId: 'm${_run.padLeft(14, '0')}', from: a.email), isTrue);
      expect(await box(a, 'Sent', subject), hasLength(1));
    });

    test('чужой адрес отправителя сервер не принимает; делегату — разрешено', () async {
      Future<bool> from(AccountModel x) => imap.sendEmail(x,
          to: [const EmailAddress(email: 'b@corp.test')],
          from: const EmailAddress(email: 'g@corp.test', displayName: 'Общий'),
          subject: 'От общего ${x.id} $_run',
          bodyHtml: 'x');
      await expectLater(from(a), throwsA(anything));
      expect(await box(a, 'Sent', 'От общего a $_run'), isEmpty);
      await from(d);
      final got = await _until(() => box(b, 'INBOX', 'От общего d $_run'), (l) => l.isNotEmpty);
      expect(got.single.from.email, 'g@corp.test');
    });

    test('I04: флаги, перенос и удаление другим клиентом видны здесь; IDLE сообщает о новом', () async {
      final subjects = [for (var i = 0; i < 3; i++) 'Сверка $i $_run'];
      for (final x in subjects) {
        await imap.sendEmail(a, to: [const EmailAddress(email: 'd@corp.test')], subject: x, bodyHtml: 'x');
      }
      await _until(() async => [for (final x in subjects) ...await box(d, 'INBOX', x)], (l) => l.length == 3);
      final first = await imap.syncFolderDelta(d, folderId: 'INBOX');
      final uids = [for (final x in subjects) _uid(first.added.firstWhere((m) => m.subject == x))];
      await _raw(d, [
        'SELECT INBOX',
        'UID STORE ${uids[0]} +FLAGS (\\Seen \\Flagged)',
        'UID MOVE ${uids[1]} Trash',
        'UID STORE ${uids[2]} +FLAGS (\\Deleted)',
        'UID EXPUNGE ${uids[2]}',
      ]);
      final next = await imap.syncFolderDelta(d, folderId: 'INBOX', known: first.state);
      expect(next.flags[uids[0]], (read: true, flagged: true, marks: next.flags[uids[0]]!.marks));
      final gone = next.vanished ?? {for (final u in uids) if (!next.present.contains(u)) u};
      expect(gone, containsAll([uids[1], uids[2]]));
      expect(gone, isNot(contains(uids[0])));
      expect(await box(d, 'Trash', subjects[1]), hasLength(1));

      final events = <ImapPushEvent>[];
      final sub = imap.startIdle(d, 'INBOX').listen(events.add);
      await Future<void>.delayed(const Duration(milliseconds: 700));
      final before = events.length;
      await imap.sendEmail(a, to: [const EmailAddress(email: 'd@corp.test')], subject: 'IDLE $_run', bodyHtml: 'x');
      await _until(() async => events.length, (n) => n > before);
      expect(events.skip(before).map((e) => e.folderId), contains('INBOX'));
      await imap.stopIdle(d.id);
      await sub.cancel();
    });

    test('I04: 10 000 писем — загружаются все, по одному разу', () async {
      ImapFolderState? state;
      final uids = <int>{};
      var steps = 0, unread = 0;
      final time = Stopwatch()..start();
      for (; steps < 50; steps++) {
        final r = await imap.syncFolderDelta(d, folderId: 'Archive', known: state, initial: 500, backfill: 500);
        for (final m in {...r.added, ...r.backfilled}) {
          if (uids.add(_uid(m)) && !m.isRead) unread++;
        }
        state = r.state;
        if (r.complete) break;
      }
      expect(uids, hasLength(10000));
      expect(unread, 3333);
      final fresh = Stopwatch()..start();
      final again = await imap.syncFolderDelta(d, folderId: 'Archive', known: state);
      expect(again.added, isEmpty);
      // ignore: avoid_print
      print('10 000 писем: ${time.elapsed.inMilliseconds} мс, запросов ${steps + 1}; повтор ${fresh.elapsedMilliseconds} мс');
    }, timeout: const Timeout(Duration(minutes: 2)));

    test('I05: черновик — один, с новым текстом; STARTTLS на 143 и 587', () async {
      final x = a.copyWith(
          imapPort: 143, imapEncryption: EncryptionType.starttls, smtpPort: 587, smtpEncryption: EncryptionType.starttls);
      for (final text in ['первый', 'второй']) {
        await imap.saveDraft(x,
            to: [const EmailAddress(email: 'b@corp.test')],
            bcc: [const EmailAddress(email: 'd@corp.test')],
            subject: 'Черновик $_run',
            bodyHtml: '<p>$text</p>',
            messageId: '<$text-$_run@corp.test>'.replaceAll('первый', 'one').replaceAll('второй', 'two'));
      }
      await imap.deleteDraftByMessageId(x, '<one-$_run@corp.test>');
      final drafts = await box(x, 'Drafts', 'Черновик $_run');
      expect(drafts, hasLength(1));
      final full = await imap.getEmailDetail(x, folderId: 'Drafts', uid: _uid(drafts.single));
      expect(full!.bodyHtml, contains('второй'));
      expect([for (final r in full.bcc) r.email], ['d@corp.test']);
      await imap.sendEmail(x, to: [const EmailAddress(email: 'b@corp.test')], subject: '587 $_run', bodyHtml: 'x');
      expect(await _until(() => box(b, 'INBOX', '587 $_run'), (l) => l.isNotEmpty), hasLength(1));
    });

    test('I03: нет отправки — чтение и черновики работают', () async {
      final x = a.copyWith(smtpPort: 2599, smtpEncryption: EncryptionType.starttls);
      await expectLater(imap.checkSmtp(x), throwsA(anything));
      expect(await imap.getEmails(x, folderId: 'Sent'), isNotEmpty);
    });

    test('I10, RT08: общая папка — только то, что разрешил владелец', () async {
      final name = 'Отдел$_run';
      await imap.createFolder(a, name);
      final path = (await imap.getFolders(a)).firstWhere((f) => f.displayName == name);
      await imap.sendEmail(a, to: [const EmailAddress(email: 'a@corp.test')], subject: 'В отдел $_run', bodyHtml: 'x');
      final m = (await _until(() => box(a, 'INBOX', 'В отдел $_run'), (l) => l.isNotEmpty)).single;
      await imap.moveEmail(a, fromFolderId: 'INBOX', toFolderId: path.serverPath ?? path.id, uid: '${_uid(m)}');
      final wire = (await _raw(a, ['LIST "" "*"'])).split('\r\n').firstWhere((l) => l.contains(_run), orElse: () => '');
      final wireName = RegExp(r'"/" "?([^"]+)"?$').firstMatch(wire)!.group(1)!;
      expect(await _raw(a, ['SETACL "$wireName" b@corp.test lr']), contains('T0 OK'));
      final seen = await _until(
          () async => [for (final f in await imap.getFolders(b)) if (f.displayName.contains(name)) f], (l) => l.isNotEmpty);
      expect(seen, hasLength(1));
      final shared = seen.single.serverPath ?? seen.single.id;
      final letters = await imap.getEmails(b, folderId: shared);
      expect(letters.single.subject, 'В отдел $_run');
      final uid = '${_uid(letters.single)}';
      await expectLater(imap.deleteEmail(b, folderId: shared, uid: uid), throwsA(isA<ImapNoRight>()));
      await expectLater(imap.markAsRead(b, folderId: shared, uid: uid, isRead: true), throwsA(isA<ImapNoRight>()));
      expect(await box(b, 'Trash', 'В отдел $_run'), isEmpty);
      expect(await imap.getEmails(a, folderId: path.serverPath ?? path.id), hasLength(1));
    });
  });

  group('календарь и контакты', () {
    test('I01, RT01: находятся сами — по серверу почты', () async {
      await bind(a);
      expect(AccountServices.endpoint(a, MailService.calendar), startsWith('https://$_host/SOGo/dav'));
      expect(AccountServices.endpoint(a, MailService.contacts), startsWith('https://$_host/SOGo/dav'));
      expect(await dav.check(a, MailService.calendar, _auth(a)), ServiceState.available);
      expect(await dav.check(a, MailService.contacts, _auth(a)), ServiceState.available);
      expect(await dav.check(a, MailService.calendar, DavCredentials.basic(a.email, 'x')), isNot(ServiceState.available));
    });

    CalendarEventModel ev(String title, DateTime start,
            {String id = 'new', List<EventAttendee> who = const [], RecurrenceType rec = RecurrenceType.none}) =>
        CalendarEventModel(
            id: id, accountId: 'a', title: title, startTime: start, endTime: start.add(const Duration(hours: 1)),
            attendees: who, recurrence: rec, createdAt: DateTime.now(), reminders: const [EventReminder(minutesBefore: 15)]);

    Future<List<CalendarEventModel>> events(AccountModel x, String title) async =>
        [for (final e in await dav.fetchEvents(x, _auth(x))) if (e.title == title) e];

    final soon = DateTime.now().add(const Duration(days: 3)).copyWith(hour: 11, minute: 0, second: 0, millisecond: 0, microsecond: 0);

    test('событие: создать, изменить, удалить', () async {
      await bind(a);
      final id = await dav.createEvent(a, _auth(a), ev('План $_run', soon));
      expect(id, isNotNull);
      final e = (await events(a, 'План $_run')).single;
      expect(e.id, id);
      expect(e.startTime.toUtc(), soon.toUtc());
      expect(e.reminders.single.minutesBefore, 15);
      await dav.updateEvent(a, _auth(a), ev('План $_run', soon.add(const Duration(hours: 2)), id: id!), seen: e);
      expect((await events(a, 'План $_run')).single.startTime.toUtc(), soon.add(const Duration(hours: 2)).toUtc());
      await dav.deleteEvent(a, _auth(a), id);
      expect(await events(a, 'План $_run'), isEmpty);
    });

    test('I07: приглашение — одно письмо каждому, ответ доходит до организатора', () async {
      await bind(a);
      await bind(b);
      final title = 'Совещание $_run';
      await dav.createEvent(a, _auth(a), ev(title, soon, who: [const EventAttendee(email: 'b@corp.test')]));
      final inB = await _until(() => events(b, title), (l) => l.isNotEmpty);
      expect(inB, hasLength(1));
      final before = (await imap.getEmails(a, folderId: 'INBOX')).length;
      final uid = DavPimService.parseId('b', inB.single.id)!.uid;
      final invite = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nUID:$uid\r\n'
          'DTSTART:${_z(soon)}\r\nDTEND:${_z(soon.add(const Duration(hours: 1)))}\r\nSUMMARY:$title\r\n'
          'ORGANIZER:mailto:a@corp.test\r\nATTENDEE;PARTSTAT=NEEDS-ACTION:mailto:b@corp.test\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final r = await dav.applyInvite(b, _auth(b), invite, 'ACCEPTED');
      expect(r.saved, isTrue);
      expect((await events(b, title)), hasLength(1));
      final mine = await _until(() => events(a, title), (l) => l.single.attendees.any((x) => x.response == 1));
      expect(mine.single.attendees.firstWhere((x) => x.email == 'b@corp.test').response, 1);
      await Future<void>.delayed(const Duration(seconds: 1));
      final after = (await imap.getEmails(a, folderId: 'INBOX')).length;
      // SOGo пишет организатору сам: наше письмо было бы вторым.
      expect(after - before, 1);
      expect(r.told, isTrue);
    });

    test('I07: серия — одно вхождение перенесено, другое удалено, вторая программа видит то же', () async {
      await bind(a);
      final title = 'Планёрка $_run';
      final id = await dav.createEvent(a, _auth(a), ev(title, soon, rec: RecurrenceType.weekly));
      var all = await events(a, title);
      expect(all.length, greaterThan(4));
      all.sort((x, y) => x.startTime.compareTo(y.startTime));
      final second = all[1], third = all[2];
      await dav.updateEvent(a, _auth(a), second.copyWith(startTime: second.startTime.add(const Duration(hours: 1)), endTime: second.endTime.add(const Duration(hours: 1))),
          seen: second);
      await dav.deleteEvent(a, _auth(a), third.id);
      all = await events(a, title)..sort((x, y) => x.startTime.compareTo(y.startTime));
      final starts = [for (final e in all) e.startTime.toUtc()];
      expect(starts, contains(second.startTime.toUtc().add(const Duration(hours: 1))));
      expect(starts, isNot(contains(second.startTime.toUtc())));
      expect(starts, isNot(contains(third.startTime.toUtc())));
      final ics = await _http('GET', '/SOGo/dav/a@corp.test/Calendar/personal/${DavPimService.parseId('a', id!)!.uid}.ics', a);
      expect(ics.$2, allOf(contains('RRULE:FREQ=WEEKLY'), contains('RECURRENCE-ID'), contains('EXDATE')));
      await dav.deleteEvent(a, _auth(a), DavPimService.idPrefix('a') + DavPimService.parseId('a', id)!.uid);
      expect(await events(a, title), isEmpty);
    });

    test('I07: переговорная принимает сама, занятую — видно', () async {
      await bind(a);
      await bind(b);
      // Своё время у каждого прогона: комната одна.
      final at = soon.add(Duration(days: 2 + int.parse(_run, radix: 36) % 20, hours: int.parse(_run, radix: 36) ~/ 20 % 9 - 2));
      const room = EventAttendee(email: 'room@corp.test');
      await dav.createEvent(a, _auth(a), ev('Комната $_run', at, who: const [room]));
      final mine = await _until(() => events(a, 'Комната $_run'), (l) => l.single.attendees.any((x) => x.response == 1));
      expect(mine.single.attendees.single.response, 1);
      final busy = await dav.freeBusy(b, _auth(b), ['room@corp.test'], at.toUtc(), at.toUtc().add(const Duration(hours: 1)));
      expect(busy['room@corp.test'], '22');
      // Второй раз то же время: сервер отказывает, событие не теряется молча.
      await expectLater(dav.createEvent(b, _auth(b), ev('Вторая $_run', at, who: const [room])),
          throwsA(isA<DavRefused>().having((e) => e.status, 'код', 409).having((e) => e.reason, 'причина', contains('Комната'))));
      expect(await events(b, 'Вторая $_run'), isEmpty);
    });

    test('занятость коллеги', () async {
      await bind(a);
      await bind(b);
      final at = soon.add(const Duration(days: 1)).toUtc();
      await dav.createEvent(b, _auth(b), ev('Занят $_run', at.add(const Duration(hours: 1))));
      expect(DavPimService.mayFreeBusy(a), isTrue);
      final busy = await dav.freeBusy(a, _auth(a), ['b@corp.test', 'no@other.test'], at, at.add(const Duration(hours: 3)));
      expect(busy['b@corp.test'], '002200');
      expect(busy, isNot(contains('no@other.test')));
    });

    test('I08, RT07: контакт — кириллица, правка, удаление; коллега — из справочника', () async {
      await bind(a);
      final id = await dav.saveContact(
          a, _auth(a), ContactModel(id: 'new', accountId: 'a', email: 'petr$_run@out.test', displayName: 'Пётр Ёлкин', firstName: 'Пётр', lastName: 'Ёлкин', phoneMobile: '+79990000000'));
      expect(id, isNotNull);
      Future<List<ContactModel>> mine() async =>
          [for (final c in await dav.fetchContacts(a, _auth(a))) if (c.email == 'petr$_run@out.test') c];
      expect((await mine()).single.lastName, 'Ёлкин');
      // В личную книгу сотрудники организации не попадают.
      expect([for (final c in await dav.fetchContacts(a, _auth(a))) c.email], isNot(contains('b@corp.test')));
      await dav.saveContact(a, _auth(a), ContactModel(id: id!, accountId: 'a', email: 'petr$_run@out.test', displayName: 'Пётр Ёлкин', firstName: 'Пётр', lastName: 'Ёлкин', phoneMobile: '+78880000000'));
      expect((await mine()).single.phoneMobile, contains('888'));
      await dav.deleteContact(a, _auth(a), id);
      expect(await mine(), isEmpty);
      final found = await dav.searchDirectory(a, _auth(a), 'Борис');
      expect([for (final c in found) c.email], ['b@corp.test']);
      expect(await dav.searchDirectory(a, _auth(a), 'Несуществующий'), isEmpty);
    });

    test('I08: чужие поля и фото карточки остаются, правка с двух сторон не теряется', () async {
      await bind(a);
      final path = '/SOGo/dav/a@corp.test/Contacts/personal/x$_run.vcf';
      String card(String phone) => 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:x$_run\r\nFN:Ольга Икс\r\nN:Икс;Ольга;;;\r\n'
          'EMAIL:olga$_run@out.test\r\nTEL;TYPE=CELL:$phone\r\nX-CUSTOM:особое\r\nPHOTO;ENCODING=b;TYPE=JPEG:/9j/4AAQ\r\nEND:VCARD\r\n';
      expect((await _http('PUT', path, a, body: card('+71'), type: 'text/vcard; charset=utf-8')).$1, 201);
      final c = (await dav.fetchContacts(a, _auth(a))).singleWhere((c) => c.email == 'olga$_run@out.test');
      // На сервере тем временем телефон сменили.
      expect((await _http('PUT', path, a, body: card('+72'), type: 'text/vcard; charset=utf-8')).$1, 204);
      await dav.saveContact(a, _auth(a), ContactModel(id: c.id, accountId: 'a', email: c.email, displayName: c.displayName, firstName: 'Ольга', lastName: 'Игрек', phoneMobile: c.phoneMobile));
      final now = (await _http('GET', path, a)).$2;
      expect(now, allOf(contains('Игрек'), contains('X-CUSTOM:особое'), contains('PHOTO')));
      expect(now, contains('+72'), reason: 'телефон здесь не меняли — остаётся серверный');
    });

    test('I09, RT06: задача — создать, завершить, удалить', () async {
      await bind(a);
      final t = TaskModel(id: 'new', accountId: 'a', title: 'Отчёт $_run', createdAt: DateTime.now(), dueDate: soon);
      final id = await dav.saveTask(a, _auth(a), t);
      expect(id, isNotNull);
      Future<List<TaskModel>> mine() async =>
          [for (final x in (await dav.fetchTasks(a, _auth(a))).tasks) if (x.title == 'Отчёт $_run') x];
      expect((await mine()).single.isDone, isFalse);
      await dav.saveTask(a, _auth(a), TaskModel(id: id!, accountId: 'a', title: 'Отчёт $_run', createdAt: t.createdAt, dueDate: soon, status: TaskStatus.completed, completedAt: DateTime.now()));
      expect((await mine()).single.isDone, isTrue);
      await dav.deleteTask(a, _auth(a), id);
      expect(await mine(), isEmpty);
    });
  });

  test('I11, RT10: правило Sieve раскладывает письма, чужой скрипт цел', () async {
    final s = SieveService(SecureStorageService(), await SharedPreferences.getInstance());
    final st = await s.load(b);
    await s.saveRaw(b, st, '# правило из веб-почты\r\nif header :contains "Subject" "секрет" { keep; }\r\n', force: true);
    final now = await s.load(b);
    final folder = 'Счета$_run';
    await imap.createFolder(b, folder);
    final text = await s.saveRules(b, now, [
      SieveRule(name: 'Счета', field: SieveField.subject, value: 'Счёт', action: SieveAction.move, arg: folder),
    ]);
    expect(text, contains('правило из веб-почты'));
    await imap.sendEmail(a, to: [const EmailAddress(email: 'b@corp.test')], subject: 'Счёт $_run', bodyHtml: 'x');
    final path = (await imap.getFolders(b)).firstWhere((f) => f.displayName == folder);
    final got = await _until(() => box(b, path.serverPath ?? path.id, 'Счёт $_run'), (l) => l.isNotEmpty);
    expect(got, hasLength(1));
    expect(await box(b, 'INBOX', 'Счёт $_run'), isEmpty);
    // Скрипт изменили в веб-почте, пока правили здесь вручную: не затираем.
    final open = await s.load(b);
    await s.saveRaw(b, open, '${open.script}\r\n# ещё правка\r\n');
    await expectLater(s.saveRaw(b, open, '# своё\r\n'),
        throwsA(isA<SieveException>().having((e) => e.code, 'код', SieveService.changed)));
    await s.saveRules(b, await s.load(b), const []);
    expect((await s.load(b)).script, allOf(contains('правило из веб-почты'), contains('ещё правка')));
  });
}

int _uid(EmailModel m) => int.parse(m.id.split(':').last);

String _z(DateTime t) => '${t.toUtc().toIso8601String().replaceAll(RegExp(r'[-:]'), '').split('.').first}Z';

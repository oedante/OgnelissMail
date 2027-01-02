// Задача или встреча при письме (01.01.2027, letter_plan.dart): что считать
// датой в своём тексте, строка задачи в письме, что создаётся после отправки
// и что видит получатель.
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/minimized_compose.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/screens/outbox_screen.dart' show resumeOf;
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/assignments/assignment_service.dart';
import 'package:ogneliss/services/assignments/assignment_store.dart';
import 'package:ogneliss/services/mail/letter_plan.dart';
import 'package:ogneliss/services/calendar/quick_create_service.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/services/mail/transport/mail_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
  void clear() => state = const [];
}

class _Transport implements MailTransport {
  final sent = <({String html, List<({String name, String? contentType, Uint8List bytes})> files})>[];

  @override
  Future<bool> send(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    bool saveSentCopy = true,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    String? clientId,
    EmailAddress? from,
    bool requestDeliveryReport = false,
    bool requestReadReceipt = false,
  }) async {
    sent.add((html: bodyHtml, files: attachments));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Factory extends MailTransportFactory {
  _Factory(super.ref, this.transport);
  final MailTransport transport;
  @override
  MailTransport forAccount(AccountModel account) => transport;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  // Пятница, 1 января 2027, 10:00.
  final now = DateTime(2027, 1, 1, 10);
  LetterHint? hint(String s) => LetterPlan.hint(s, now: now);

  group('дата в своём тексте', () {
    test('«завтра» — и без времени', () {
      final h = hint('Завтра надо согласовать смету.')!;
      expect(h.start, DateTime(2027, 1, 2));
      expect(h.allDay, isTrue);
      expect(h.title, 'Согласовать смету');
    });

    test('день и время; последнее предложение с датой', () {
      final h = hint('Иван, 12.02.2027 будет проверка.\nДавайте созвонимся в понедельник в 15:00 по договору. Спасибо!')!;
      expect(h.start, DateTime(2027, 1, 4, 15));
      expect(h.end, DateTime(2027, 1, 4, 16));
      expect(h.allDay, isFalse);
      expect(h.title, 'Созвонимся по договору');
    });

    test('другие языки', () {
      expect(hint("Let's meet tomorrow at 3 pm")!.start, DateTime(2027, 1, 2, 15));
      expect(hint('We need to send the report on 15 January.')!.start, DateTime(2027, 1, 15));
      expect(hint('Wir sehen uns am Montag um 14:00')!.start, DateTime(2027, 1, 4, 14));
      expect(hint('Bitte morgen den Vertrag senden.')!.start, DateTime(2027, 1, 2));
      expect(hint('On se voit lundi à 15:00')!.start, DateTime(2027, 1, 4, 15));
      expect(hint('Ci vediamo domani alle 11:00')!.start, DateTime(2027, 1, 2, 11));
      expect(hint('Guten Morgen, Herr Weber'), isNull);
      expect(hint('Nos vemos por la mañana'), isNull);
    });

    test('срок: «до среды», «к пятнице»', () {
      final h = hint('Прошу подготовить отчёт до среды.')!;
      expect(h.start, DateTime(2027, 1, 6));
      expect(h.allDay, isTrue);
      expect(h.title, 'Подготовить отчёт');
      expect(hint('К пятнице нужен акт')!.start, DateTime(2027, 1, 8));
    });

    test('«сегодня» — только со временем, которое не прошло', () {
      expect(hint('Сегодня пришлю документы.'), isNull);
      expect(hint('Сегодня в 9:00 была планёрка.'), isNull);
      expect(hint('Сегодня в 18:00 созвон.')!.start, DateTime(2027, 1, 1, 18));
    });

    test('не предлагаем: прошлое, числа, обычный текст', () {
      for (final s in [
        'Добрый день! Направляю акт во вложении.',
        'В пятницу мы отправили вам договор.',
        'Договор от 12.03.2025 подписан.',
        'Версия 1.9.0, цена 15 000 руб., тел. 123-45-67.',
        'Нужно 3 комплекта на 5 человек.',
        'We sent it on Monday.',
        '',
      ]) {
        expect(hint(s), isNull, reason: s);
      }
    });

    test('длинное письмо — без заметной задержки', () {
      final text = List.filled(4000, 'Пункт 12 договора № 45 от 01.02.2020, сумма 15 000 руб.').join('\n');
      final w = Stopwatch()..start();
      LetterPlan.hint('$text\nЗавтра в 11:00 встреча.', now: now);
      expect(w.elapsedMilliseconds, lessThan(400));
    });
  });

  group('строка задачи в письме', () {
    const sig = '<div><br></div><div id="ogn-signature">С уважением</div>';
    test('перед подписью; повторная отправка её заменяет', () {
      final once = LetterPlan.withBlock('<p>Текст</p>$sig', '<p>Задача 1</p>');
      expect(once.indexOf('Задача 1'), lessThan(once.indexOf('ogn-signature')));
      final twice = LetterPlan.withBlock(once, '<p>Задача 2</p>');
      expect(twice, isNot(contains('Задача 1')));
      expect('ogn-plan'.allMatches(twice), hasLength(1));
      expect(LetterPlan.withBlock(twice, null), '<p>Текст</p>$sig');
      expect(LetterPlan.withBlock('<p>Без подписи</p>', '<p>З</p>'), endsWith('<p>З</p></div>'));
    });

    test('отметка — поручение получателям', () async {
      final l10n = await AppLocalizations.load('ru');
      final html = AssignmentService.letterBlock(
        l10n,
        id: 'ABCDEFGHJKMN',
        title: 'Согласовать <смету>',
        to: const [EmailAddress(email: 'Anna@corp.example'), EmailAddress(email: 'oleg@corp.example')],
        due: DateTime(2027, 1, 2, 15),
      );
      final m = AssignmentCodec.parseTask(html)!;
      expect(m.to, 'anna@corp.example');
      expect(m.co, ['oleg@corp.example']);
      expect(m.title, 'Согласовать <смету>');
      expect(m.due, DateTime(2027, 1, 2, 15));
      expect(html, contains('Согласовать &lt;смету&gt;'));
    });
  });

  test('запись и чтение — без потерь; испорченное — null', () {
    final p = LetterPlan(
      kind: PlanKind.event,
      title: 'Планёрка',
      start: DateTime(2027, 1, 4, 15),
      end: DateTime(2027, 1, 4, 16),
      location: 'Переговорная 2',
      people: const [EmailAddress(email: 'anna@corp.example', displayName: 'Анна')],
    );
    final back = LetterPlan.fromJson(jsonDecode(jsonEncode(p.toJson())))!;
    expect(back.toJson(), p.toJson());
    expect(back.people.single.displayName, 'Анна');
    for (final bad in [null, 1, {}, {'k': 'event'}, {'k': 'x', 'ti': 'a', 'st': 1}, {'k': 'task', 'ti': ' ', 'st': 1}]) {
      expect(LetterPlan.fromJson(bad), isNull);
    }
    // Свёрнутое письмо и письмо из «Исходящих» помнят о ней.
    final m = MinimizedLetter(
        draftId: 'd', accountId: 'a1', subject: '', to: '', kind: 'new', at: DateTime(2027), plan: p);
    expect(MinimizedLetter.fromJson(jsonDecode(jsonEncode(m.toJson())))!.plan!.toJson(), p.toJson());
  });

  test('весь день: приглашение и запрос — до полуночи следующего дня', () {
    final p = LetterPlan(
      kind: PlanKind.event,
      title: 'Выставка',
      start: DateTime(2027, 1, 31),
      end: DateTime(2027, 1, 31),
      allDay: true,
      people: const [EmailAddress(email: 'anna@corp.example')],
    );
    expect(p.request(accountId: 'a1')['en'], DateTime(2027, 2, 1).millisecondsSinceEpoch);
    final ics = utf8.decode(p.invite(organizer: 'me@corp.example', uid: 'u1')!.bytes);
    expect(ics, contains('METHOD:REQUEST'));
    expect(ics, contains('DTSTART;VALUE=DATE:20270131'));
    expect(ics, contains('DTEND;VALUE=DATE:20270201'));
    expect(p.copyWith(shared: false).invite(organizer: 'me@corp.example', uid: 'u1'), isNull);
    expect(p.isPast(DateTime(2027, 1, 31, 20)), isFalse);
    expect(p.isPast(DateTime(2027, 2, 1, 1)), isTrue);
  });

  group('после отправки', () {
    late AppDatabase db;
    late ProviderContainer c;
    late _Transport transport;
    final account = AccountModel(
      id: 'a1',
      type: AccountType.imap,
      email: 'me@corp.example',
      displayName: 'Me',
      username: 'me',
      createdAt: DateTime(2026),
    );
    const anna = EmailAddress(email: 'anna@corp.example', displayName: 'Анна');
    final at = DateTime.now().add(const Duration(days: 2));
    final start = DateTime(at.year, at.month, at.day, 15);

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: AccountType.imap.index, email: account.email, displayName: 'Me', username: 'me',
          createdAt: DateTime(2026)));
      transport = _Transport();
      late _Accounts accounts;
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [account])),
        mailTransportFactoryProvider.overrideWith((ref) => _Factory(ref, transport)),
      ]);
      c.read(accountsProvider);
      await accounts.loaded;
      accounts.put();
    });

    tearDown(() async {
      c.dispose();
      await db.close();
    });

    Future<String> queue(LetterPlan plan, {String html = '<p>Текст</p>', Duration window = Duration.zero}) =>
        c.read(offlineSendProvider).scheduleUndoSend(
              accountId: 'a1',
              fromEmail: account.email,
              to: const [anna],
              subject: 'Смета',
              bodyHtml: html,
              window: window,
              plan: plan,
            );

    Future<void> until(Future<bool> Function() done) async {
      for (var i = 0; i < 100 && !await done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    }

    test('встреча: создана у себя, приглашение — файлом (у ящика нет календаря)', () async {
      await queue(LetterPlan(
          kind: PlanKind.event, title: 'Созвон', start: start, end: start.add(const Duration(hours: 1)),
          people: const [anna]));
      await c.read(offlineSendProvider).processQueue('a1');
      await until(() async => (await db.select(db.calendarEvents).get()).isNotEmpty);
      final e = (await db.select(db.calendarEvents).get()).single;
      expect(e.title, 'Созвон');
      expect(e.startTime, start);
      final file = transport.sent.single.files.single;
      expect(file.name, 'invite.ics');
      expect(utf8.decode(file.bytes).replaceAll('\r\n ', ''), contains('anna@corp.example'));
    });

    test('своя задача — без приглашений и без строки в письме', () async {
      await queue(LetterPlan(kind: PlanKind.task, title: 'Проверить счёт', start: start, shared: false));
      await c.read(offlineSendProvider).processQueue('a1');
      await until(() async => (await db.select(db.tasks).get()).isNotEmpty);
      final t = (await db.select(db.tasks).get()).single;
      expect(t.title, 'Проверить счёт');
      expect(t.dueDate, start);
      expect(t.reminderAt, start);
      expect(transport.sent.single.files, isEmpty);
      expect(await db.select(db.assignments).get(), isEmpty);
    });

    // 02.01.2027: пока первая задача обновляла напоминания и виджеты, вторая
    // ложилась в очередь, и её никто не разбирал до открытия приложения.
    test('задачи подряд — созданы все, по одному разу, очередь пуста', () async {
      final quick = c.read(quickCreateProvider);
      Map<String, Object?> ask(int i) =>
          LetterPlan(kind: PlanKind.task, title: 'Задача $i', start: start, shared: false).request(accountId: 'a1');
      await Future.wait([for (var i = 0; i < 5; i++) quick.add(ask(i))]);
      final titles = [for (final t in await db.select(db.tasks).get()) t.title]..sort();
      expect(titles, ['Задача 0', 'Задача 1', 'Задача 2', 'Задача 3', 'Задача 4']);
      expect((await SharedPreferences.getInstance()).getString(QuickCreateService.queueKey), isNull);
    });

    test('создать не вышло — запрос остаётся в очереди и создаётся потом', () async {
      final quick = c.read(quickCreateProvider);
      final ask = LetterPlan(kind: PlanKind.task, title: 'Позже', start: start, shared: false).request(accountId: 'a1');
      final accounts = c.read(accountsProvider.notifier) as _Accounts;
      accounts.clear();
      expect(await quick.add(ask), 0);
      expect(await db.select(db.tasks).get(), isEmpty);
      accounts.put();
      expect(await quick.drain(), 1);
      expect((await db.select(db.tasks).get()).single.title, 'Позже');
    });

    test('задача получателям — поручение у обоих, копия письма его не задваивает', () async {
      final id = AssignmentCodec.newId();
      final plan = LetterPlan(
          kind: PlanKind.task, title: 'Согласовать смету', start: start, taskId: id, people: const [anna]);
      final html = LetterPlan.withBlock(
          '<p>Анна, добрый день!</p>',
          AssignmentService.letterBlock(await AppLocalizations.load('ru'),
              id: id, title: plan.title, to: plan.people, due: plan.start));
      await queue(plan, html: html);
      await c.read(offlineSendProvider).processQueue('a1');
      await until(() async => (await db.select(db.assignments).get()).isNotEmpty);
      final mine = (await AssignmentStore.all(db, {'a1': {account.email}})).single;
      expect(mine.row.title, 'Согласовать смету');
      expect(mine.outgoing, isTrue);
      expect(mine.assignee!.email, 'anna@corp.example');
      expect(await db.select(db.tasks).get(), isEmpty);

      // Копия из «Отправленных».
      Future<void> mail(AppDatabase d, String acc, String mid) => d.into(d.emails).insert(EmailsCompanion.insert(
            id: mid, accountId: acc, folderId: 'INBOX', fromEmail: account.email, subject: 'Смета',
            toRecipients: jsonEncode([{'email': anna.email, 'displayName': 'Анна'}]),
            bodyHtml: Value(transport.sent.single.html), receivedAt: DateTime.now()));
      await mail(db, 'a1', 'sent1');
      final since = DateTime.now().subtract(const Duration(days: 1));
      await AssignmentStore.scan(db, {'a1': {account.email}}, since: since);
      expect(await db.select(db.assignments).get(), hasLength(1));
      expect(await AssignmentStore.events(db, id), hasLength(1));

      // У получателя — то же поручение.
      final other = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(other.close);
      await other.into(other.accounts).insert(AccountsCompanion.insert(
          id: 'b1', type: 1, email: anna.email, displayName: 'Анна', username: 'anna', createdAt: DateTime(2026)));
      await mail(other, 'b1', 'in1');
      await AssignmentStore.scan(other, {'b1': {anna.email}}, since: since);
      final hers = (await AssignmentStore.all(other, {'b1': {anna.email}})).single;
      expect(hers.id, id);
      expect(hers.row.title, 'Согласовать смету');
      expect(hers.due, start);
      expect(hers.outgoing, isFalse);
    });

    test('отправку отменили — ничего не создано, письмо о ней помнит', () async {
      final id = await queue(
          LetterPlan(kind: PlanKind.event, title: 'Созвон', start: start, people: const [anna]),
          window: const Duration(hours: 1));
      final op = (await db.select(db.syncQueue).get()).single;
      expect(resumeOf(op, draftId: id).plan!.title, 'Созвон');
      expect(await c.read(offlineSendProvider).cancelToDraft(op), id);
      await c.read(offlineSendProvider).processQueue('a1');
      expect(transport.sent, isEmpty);
      expect(await db.select(db.calendarEvents).get(), isEmpty);
    });
  });
}

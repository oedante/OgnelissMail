// Поиск по отправителю и получателю (просьба пользователя 05.12.2026: «как
// в Outlook и почте Samsung — письма от конкретного адресата, а не все
// письма, в которых встречается адрес»).
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/mail/mail_search_query.dart';

void main() {
  group('Разбор запроса', () {
    test('ключи from:/to:/от:/кому:, кавычки, остальной текст', () {
      final q = MailSearchQuery.parse('from:ivanov кому:"Петров Пётр" отчёт за ноябрь');
      expect(q.from, ['ivanov']);
      expect(q.to, ['Петров Пётр']);
      expect(q.text, 'отчёт за ноябрь');
      expect(q.scoped, isTrue);
    });

    test('кнопка «От кого» — весь текст к отправителю', () {
      final q = MailSearchQuery.parse('Иванов Иван', field: MailSearchField.from);
      expect(q.from, ['Иванов Иван']);
      expect(q.text, isEmpty);
    });

    test('без ключей и кнопки — обычный поиск', () {
      final q = MailSearchQuery.parse('договор поставки');
      expect(q.scoped, isFalse);
      expect(q.text, 'договор поставки');
    });

    test('«to:» внутри слова — не ключ', () {
      final q = MailSearchQuery.parse('photo:2026');
      expect(q.scoped, isFalse);
      expect(q.text, 'photo:2026');
    });

    test('AQS для Exchange и запрос Gmail', () {
      final q = MailSearchQuery.parse('from:ivanov to:"Пётр П" отчёт');
      expect(q.toAqs(), 'from:"ivanov" to:"Пётр П" отчёт');
      expect(q.toGmailRaw(), 'from:ivanov {to:"Пётр П" cc:"Пётр П"} отчёт');
    });

    test('отбор: отправитель и получатели (адрес или имя, без регистра)', () {
      final q = MailSearchQuery.parse('from:ИВАНОВ to:petrov');
      expect(q.fromMatches('ivanov@corp.ru', 'Иванов Иван'), isTrue);
      expect(q.fromMatches('sidorov@corp.ru', 'Сидоров'), isFalse);
      final rec = MailSearchQuery.recipientsFromJson([
        jsonEncode([{'email': 'anna@corp.ru', 'displayName': 'Анна'}]),
        jsonEncode([{'email': 'Petrov@corp.ru', 'displayName': null}]),
      ]);
      expect(q.toMatches(rec), isTrue, reason: 'в копии');
    });
  });

  group('Поиск по контакту (карточка письма, «⋮», контакты)', () {
    const own = {'me@corp.ru', 'me@old.ru'};

    test('чужое письмо — «От кого» по отправителю', () {
      final c = searchContact('Ivanov@corp.ru', ['me@corp.ru'], own)!;
      expect(c.address, 'Ivanov@corp.ru');
      expect(c.field, MailSearchField.from);
      expect(searchContactQuery(c), 'from:Ivanov@corp.ru');
    });

    test('своё письмо — «Кому» по первому чужому получателю', () {
      final c = searchContact('ME@corp.ru', ['me@old.ru', 'petrov@corp.ru', 'anna@corp.ru'], own)!;
      expect(c.address, 'petrov@corp.ru');
      expect(c.field, MailSearchField.to);
      expect(searchContactQuery(c), 'to:petrov@corp.ru');
    });

    test('письмо себе — по отправителю; без адресов — null', () {
      expect(searchContact('me@corp.ru', ['me@old.ru'], own)!.field, MailSearchField.from);
      expect(searchContact(' ', const [], own), isNull);
    });

    test('запрос разбирается лентой обратно: один ключ, без текста', () {
      for (final c in [
        (address: 'ivanov@corp.ru', field: MailSearchField.from),
        (address: '/O=Corp Org/OU=Exchange/CN=Ivanov', field: MailSearchField.to),
      ]) {
        final q = MailSearchQuery.parse(searchContactQuery(c));
        expect(q.text, isEmpty);
        expect(c.field == MailSearchField.from ? q.from : q.to, [c.address]);
      }
    });
  });

  group('IMAP', () {
    test('FROM, TO или CC, TEXT', () {
      final v = imapScopedVariants(MailSearchQuery.parse('from:ivanov to:petrov report'), gmail: false);
      expect(v, ['FROM "ivanov" OR TO "petrov" CC "petrov" TEXT "report"']);
    });

    test('не латиница — литералы и CHARSET UTF-8', () {
      final v = imapScopedVariants(MailSearchQuery.parse('Иванов', field: MailSearchField.from), gmail: false);
      expect(v.first, startsWith('CHARSET UTF-8 FROM {12}\n'));
      expect(v.last, 'CHARSET UTF-8 FROM "Иванов"');
    });

    test('Gmail — X-GM-RAW', () {
      final v = imapScopedVariants(MailSearchQuery.parse('ivanov@x.ru', field: MailSearchField.from), gmail: true);
      expect(v, ['X-GM-RAW "from:ivanov@x.ru"']);
    });
  });

  group('Поиск в базе', () {
    late AppDatabase db;
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: AccountType.imap.index, email: 'me@corp.ru', displayName: 'Я',
          username: 'me@corp.ru', createdAt: DateTime(2026)));
      Future<void> mail(String id, String fromEmail, String fromName, String to, String subject, {String? body}) =>
          db.into(db.emails).insert(EmailsCompanion.insert(
              id: id, accountId: 'a1', folderId: 'INBOX', fromEmail: fromEmail, fromName: Value(fromName),
              toRecipients: jsonEncode([{'email': to, 'displayName': null}]),
              subject: subject, bodyPreview: Value(body), receivedAt: DateTime(2026, 12, int.parse(id.substring(1)))));
      await mail('m1', 'ivanov@corp.ru', 'Иванов Иван', 'me@corp.ru', 'Отчёт');
      // Адрес Иванова — только в тексте письма: «от кого» его не находит.
      await mail('m2', 'petrov@corp.ru', 'Петров', 'me@corp.ru', 'Пересылка', body: 'пишите ivanov@corp.ru');
      await mail('m3', 'me@corp.ru', 'Я', 'ivanov@corp.ru', 'Ответ');
    });
    tearDown(() => db.close());

    Future<List<String>> ids(String q, [MailSearchField f = MailSearchField.any]) async => [
          for (final e in await db.searchEmailsScoped(accountId: 'a1', query: MailSearchQuery.parse(q, field: f)))
            e.id,
        ];

    test('«От кого» — только письма, где он отправитель', () async {
      expect(await ids('ivanov@corp.ru', MailSearchField.from), ['m1']);
      expect(await ids('иванов', MailSearchField.from), ['m1'], reason: 'по имени, без регистра');
    });

    test('«Кому» — только письма ему', () async {
      expect(await ids('to:ivanov'), ['m3']);
    });

    // Ревью 2.11.1, п. 10: «_» и «%» убирались из образца LIKE, и письма от
    // ivan_petrov@… не находились. Отбор в базе берёт всё, что примет точная
    // проверка (fromMatches, toMatches), и лента поиска, и searchEmailsScoped.
    group('знаки LIKE и регистр', () {
      Future<void> mail(String id, String fromEmail, String? fromName, {List<(String, String?)> to = const [], List<(String, String?)> cc = const []}) {
        String json(List<(String, String?)> l) => jsonEncode([for (final (e, n) in l) {'email': e, 'displayName': n}]);
        return db.into(db.emails).insert(EmailsCompanion.insert(
            id: id, accountId: 'a1', folderId: 'INBOX', fromEmail: fromEmail, fromName: Value(fromName),
            toRecipients: json(to), ccJson: Value(cc.isEmpty ? null : json(cc)),
            subject: 'Тема', receivedAt: DateTime(2026, 11, int.parse(id.substring(1)))));
      }

      Future<void> expectFound(String q, MailSearchField f, List<String> want) async {
        expect(await ids(q, f), want, reason: 'searchEmailsScoped: $q');
        final p = await db.searchPage(
            accountId: 'a1', query: q, scoped: MailSearchQuery.parse(q, field: f), limit: 50);
        expect([for (final r in p.rows) r.id], want, reason: 'searchPage: $q');
      }

      test('отправитель с «_» и «%»; «_» — не «любой знак»', () async {
        await mail('n1', 'ivan_petrov@example.org', null);
        await mail('n2', 'ivanxpetrov@example.org', null);
        await mail('n3', 'a_b__c%d@example.org', 'Скидка 50%');
        await expectFound('ivan_petrov@example.org', MailSearchField.from, ['n1']);
        await expectFound('IVAN_PETROV', MailSearchField.from, ['n1']);
        await expectFound('ivanpetrov', MailSearchField.from, []);
        await expectFound('a_b__c%d', MailSearchField.from, ['n3']);
        await expectFound('СКИДКА 50%', MailSearchField.from, ['n3']);
        // Сам отбор в базе — без лишнего: «_» совпадает только с «_».
        final p = await db.searchPage(
            accountId: 'a1', query: '', scoped: MailSearchQuery.parse('from:n_p'), limit: 50);
        expect(p.scanned, 1);
      });

      test('получатели с «_» — в «Кому» и в «Копии»', () async {
        await mail('n4', 'x@example.org', null, to: [('Anna_Maria_K@example.org', null)]);
        await mail('n3', 'x@example.org', null, to: [('y@example.org', null)], cc: [('anna_maria_k@example.org', null)]);
        await mail('n2', 'x@example.org', null, to: [('annamariak@example.org', null)]);
        await expectFound('anna_maria_k@', MailSearchField.to, ['n4', 'n3']);
      });

      test('кириллица и турецкая İ в любом регистре, как в точной проверке', () async {
        await mail('n1', 'x@example.org', 'ООО «СтройИнвест» Иванов Иван');
        await mail('n2', 'y@example.org', 'ALİ YILMAZ');
        await mail('n3', 'z@example.org', null, to: [('q@example.org', 'иВАНОВ Пётр')]);
        await expectFound('стройинвест', MailSearchField.from, ['n1']);
        await expectFound('ИВАНОВ иван', MailSearchField.from, ['m1', 'n1']);
        await expectFound('ali', MailSearchField.from, ['n2']);
        await expectFound('Иванов пётр', MailSearchField.to, ['n3']);
      });

      test('имя получателя с кавычками, косой чертой и знаками образца', () async {
        await mail('n1', 'x@example.org', null, to: [('q@example.org', r'Иван "Ваня" [отдел*] A\B')]);
        for (final q in ['"Ваня"', r'a\b', '[отдел*]', r'[ОТДЕЛ*] a\B']) {
          await expectFound(q, MailSearchField.to, ['n1']);
        }
        await expectFound('[отдел?]', MailSearchField.to, []);
      });

      test('домен не латиницей — в любом виде записи', () async {
        await mail('n1', 'ivan@xn--80a1acny.xn--p1ai', null);
        await mail('n2', 'ivan@почта.рф', null);
        await mail('n3', 'x@example.org', null, to: [('petr@xn--80a1acny.xn--p1ai', null)]);
        await db.rebuildFts();
        await expectFound('почта.рф', MailSearchField.from, ['n2', 'n1']);
        await expectFound('Ivan@Почта.РФ', MailSearchField.from, ['n2', 'n1']);
        await expectFound('petr@почта.рф', MailSearchField.to, ['n3']);
        await expectFound('petr@почта.рф', MailSearchField.from, []);
        for (final index in [true, false]) {
          if (!index) await db.customStatement('DROP TABLE emails_fts');
          for (final q in ['почта.рф', 'ivan@почта.рф']) {
            final p = await db.searchPage(accountId: 'a1', query: q, limit: 50);
            expect([for (final r in p.rows) r.id], ['n2', 'n1'], reason: '$q, индекс: $index');
          }
        }
        // На сервер — как в письмах; остальное не меняется.
        final w = MailSearchQuery.parse('from:ivan@почта.рф to:Иванов отчёт.рф').onWire;
        expect([w.from, w.to, w.text], [['ivan@xn--80a1acny.xn--p1ai'], ['Иванов'], 'отчёт.рф']);
      });

      test('запасной поиск по тексту: «_» и «%» — обычные знаки', () async {
        await mail('n1', 'ivan_petrov@example.org', 'Скидка 50%');
        await mail('n2', 'ivanxpetrov@example.org', 'Скидка 50 руб');
        Future<List<String>> like(String q) async =>
            [for (final e in await db.searchEmails(accountId: 'a1', query: q)) e.id];
        expect(await like('ivan_petrov'), ['n1']);
        expect(await like('скидка 50%'), ['n1']);
        expect(await like('СКИДКА 50'), ['n2', 'n1']);
      });
    });
  });
}

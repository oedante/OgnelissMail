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
  });
}

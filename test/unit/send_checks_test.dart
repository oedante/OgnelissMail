// Вопросы перед отправкой письма (lib/features/compose/send_checks.dart).

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/features/compose/send_checks.dart';
import 'package:ogneliss/features/compose/widgets/send_check.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/paste_cleaner.dart';

void main() {
  final l10n = AppLocalizations(const Locale('ru'));
  final work = AccountModel(
      id: 'w', type: AccountType.exchange, email: 'i@corp.ru', displayName: '', username: 'i', createdAt: DateTime(2027));
  List<EmailAddress> addrs(Iterable<String> l) => [for (final e in l) EmailAddress(email: e)];

  List<SendCheckItem> people(
          {Iterable<String> to = const [],
          Iterable<String> cc = const [],
          Iterable<String> bcc = const [],
          Set<String> groups = const {},
          Iterable<String> spoken = const [],
          Map<String, int> sizes = const {},
          bool confirm = true}) =>
      recipientChecks(l10n,
          account: work, to: addrs(to), cc: addrs(cc), bcc: addrs(bcc), groups: groups, confirm: confirm, spoken: spoken, sizes: sizes);

  test('свои адресаты — вопросов нет', () {
    expect(people(to: ['a@corp.ru'], cc: ['b@msk.corp.ru']), isEmpty);
  });

  test('внешний адрес находится и в скрытой копии; настройка выключена — не спрашивать', () {
    final q = people(to: ['a@corp.ru'], bcc: ['x@other.ru']);
    expect(q.single.lines.single, contains('other.ru'));
    expect(people(to: ['a@corp.ru'], bcc: ['x@other.ru'], confirm: false), isEmpty);
  });

  test('адрес продиктован и не найден в контактах — виден до отправки', () {
    final q = people(to: ['a@corp.ru'], spoken: ['a@corp.ru']);
    expect(q.single.lines.single, allOf(contains('продиктован'), contains('a@corp.ru')));
    expect(people(to: ['a@corp.ru'], spoken: ['a@corp.ru'], confirm: false), isEmpty);
  });

  test('большой список — по всем полям вместе', () {
    final q = people(to: [for (var i = 0; i < 4; i++) 'a$i@corp.ru'], cc: [for (var i = 0; i < 4; i++) 'b$i@corp.ru']);
    expect(q.single.lines.single, contains('8'));
  });

  test('группа рассылки — и при выключенной проверке получателей', () {
    final q = people(to: ['All@corp.ru'], groups: {'all@corp.ru'}, confirm: false);
    expect(q.single.title, l10n.tr('groupSendTitle'));
  });

  test('сколько людей в группе — если известно', () {
    final q = people(to: ['All@corp.ru', 'dev@corp.ru'], groups: {'all@corp.ru', 'dev@corp.ru'}, sizes: {'all@corp.ru': 420});
    expect(q.single.lines.single, 'Письмо получат все участники: All@corp.ru (Участников: 420), dev@corp.ru.');
  });

  test('забытое вложение и тяжёлое письмо', () {
    List<SendCheckItem> body(String text, {String html = '', bool files = false}) =>
        contentChecks(l10n, bodyHtml: html, bodyText: text, hasAttachments: files);
    expect(body('Смета во вложении').single.offersAttach, isTrue);
    expect(body('Смета во вложении', files: true), isEmpty);
    expect(body('Привет', html: 'x' * (PasteCleaner.warnBodyBytes + 1)).single.title, l10n.tr('largeBodyTitle'));
  });
}

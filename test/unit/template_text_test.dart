// Шаблон в письме (28.12.2026, замечание владельца: шаблоны «дублируют друг
// друга и не учитывают получателей, приветствие и подписи»).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/features/compose/providers/templates_provider.dart';
import 'package:ogneliss/l10n/strings_store.dart';
import 'package:ogneliss/services/mail/template_text.dart';

final _me = AccountModel(
    id: 'a1',
    type: AccountType.imap,
    email: 'me@corp.example',
    displayName: 'Лесной Иван',
    username: 'me',
    createdAt: DateTime(2026));
const _anna = EmailAddress(email: 'anna@other.example', displayName: 'Ветрова Анна Сергеевна');

void main() {
  setUpAll(() {
    for (final f in Directory('assets/l10n').listSync().whereType<File>()) {
      StringsStore.put(f.path.split(RegExp(r'[/\\]')).last.replaceAll('.xml', ''), f.readAsStringSync());
    }
  });

  ({String greeting, String body}) fit(String text,
          {List<EmailAddress> to = const [_anna], bool hello = true, bool sign = true, String phone = ''}) =>
      TemplateText.fit(text,
          values: TemplateText.values(account: _me, to: to, lang: 'ru', phone: phone),
          hasGreeting: hello,
          hasSignature: sign);

  group('приветствие', () {
    test('в письме уже есть — не повторяется', () {
      for (final t in [
        'Здравствуйте!\n\nНаправляю отчёт.',
        'Добрый день, коллеги!\nНаправляю отчёт.',
        'Добрый день! Направляю отчёт.',
        'Добрый день, направляю отчёт.',
        'Уважаемые коллеги,\n\nнаправляю отчёт.',
        'Доброго времени суток.\nНаправляю отчёт.',
        'Здравствуйте, Анна Сергеевна!\nНаправляю отчёт.',
        '{время_суток}!\nНаправляю отчёт.',
        'Коллеги, направляю отчёт.',
      ]) {
        expect(fit(t).body, 'Направляю отчёт.', reason: t);
        expect(fit(t).greeting, '', reason: t);
      }
    });

    test('с полями получателя — отдаётся приветствию письма', () {
      for (final (t, g) in [
        ('Здравствуйте, {обращение}!\n\nНаправляю отчёт.', 'Здравствуйте, {обращение}!'),
        ('Добрый день, {имя_адресата}, направляю отчёт.', 'Добрый день, {имя_адресата},'),
        ('Уважаемая {обращение}!\nНаправляю отчёт.', 'Уважаемая {обращение}!'),
        ('{обращение}, направляю отчёт.', '{обращение},'),
        ('Dear {to_first_name},\nНаправляю отчёт.', 'Dear {to_first_name},'),
      ]) {
        expect(fit(t), (greeting: g, body: 'Направляю отчёт.'), reason: t);
      }
    });

    test('в письме приветствия нет — остаётся, с получателем', () {
      expect(fit('Здравствуйте, {обращение}!\n\nНаправляю отчёт.', hello: false).body,
          'Здравствуйте, Анна Сергеевна!\n\nНаправляю отчёт.');
      expect(fit('Здравствуйте, {обращение}!\nНаправляю отчёт.', hello: false, to: const []).body,
          'Здравствуйте!\nНаправляю отчёт.');
    });

    test('обычный текст — не приветствие', () {
      for (final t in [
        'Привет от коллег из отдела продаж.',
        'Добрый день направляю отчёт.',
        'Коллеги просили перенести встречу.',
        'Анна, посмотрите, пожалуйста.',
        'Направляю отчёт. Добрый день!',
        'Высокие показатели.',
        'Hiring plan attached.',
      ]) {
        expect(fit(t).body, t);
      }
      expect(fit('Здравствуйте!').body, 'Здравствуйте!', reason: 'кроме приветствия в шаблоне ничего нет');
    });
  });

  group('подпись', () {
    test('в письме уже есть — «С уважением…» не повторяется', () {
      for (final t in [
        'Направляю отчёт.\n\nС уважением,\nИван Лесной',
        'Направляю отчёт.\nС уважением, {имя}\n{телефон}',
        'Направляю отчёт. С уважением, Иван',
        'Направляю отчёт.\n\nС наилучшими пожеланиями,\nИван',
        'Направляю отчёт.\nBest regards,\nIvan',
      ]) {
        expect(fit(t).body, 'Направляю отчёт.', reason: t);
      }
    });

    test('подписи в письме нет — остаётся', () {
      expect(fit('Направляю отчёт.\n\nС уважением,\n{имя}', sign: false).body,
          'Направляю отчёт.\n\nС уважением,\nЛесной Иван');
    });

    test('обычный текст — не подпись', () {
      for (final t in ['Отношусь с уважением к вашему решению.', 'С уважением отношусь к вашему решению.']) {
        expect(fit(t).body, t);
      }
    });
  });

  group('поля', () {
    test('получатель, вы, телефон из настроек', () {
      expect(fit('Документы для {обращение} — от {имя}, {телефон}.', phone: '+7 000 000-00-00').body,
          'Документы для Анна Сергеевна — от Лесной Иван, +7 000 000-00-00.');
    });

    test('своё место для текста в скобках остаётся', () {
      expect(fit('Счёт на {сумма} за {месяц}.').body, 'Счёт на {сумма} за {месяц}.');
    });

    test('пустое поле — без лишних знаков и строк', () {
      expect(fit('Направляю отчёт.\n{телефон}\nЖду ответа.').body, 'Направляю отчёт.\nЖду ответа.');
      expect(fit('Уточните, {обращение}, сроки.', to: const []).body, 'Уточните, сроки.');
    });

    test('пустые строки шаблона остаются', () {
      expect(fit('Первое.\n\nВторое для {обращение}.').body, 'Первое.\n\nВторое для Анна Сергеевна.');
    });
  });

  test('рядом с текстом: фраза — через пробел, абзацы — с новой строки', () {
    expect(TemplateText.beside('Согласовано.', before: '', after: ''), 'Согласовано.');
    expect(TemplateText.beside('Согласовано.', before: 'Спасибо.', after: ''), ' Согласовано.');
    expect(TemplateText.beside('Согласовано.', before: 'Спасибо. ', after: 'Жду.'), 'Согласовано. ');
    expect(TemplateText.beside('Раз.\nДва.', before: 'Спасибо.', after: 'Жду.'), '\nРаз.\nДва.\n');
  });

  group('один список', () {
    String tr(String k) => StringsStore.get('ru', k) ?? k;
    final all = [for (final id in builtInTemplateIds) ReplyTemplate(title: '', body: '', builtIn: id)];
    const own = ReplyTemplate(title: 'Отчёт', body: 'Направляю отчёт.');

    test('новое письмо — без ответов; ответ — ответы раньше просьб', () {
      final fresh = templateGroups([...all, own], tr, reply: false);
      expect(fresh.map((g) => g.length), [1, requestTemplateIds.length]);
      expect(fresh.first.single.title, 'Отчёт');
      final reply = templateGroups([...all, own], tr, reply: true);
      expect(reply.map((g) => g.length), [1, replyTemplateIds.length, requestTemplateIds.length]);
      expect(reply[1].first.label, 'Принято к сведению, спасибо.');
    });

    test('готовые тексты не повторяют друг друга ни на одном языке', () {
      for (final lang in StringsStore.loaded) {
        String t(String k) => StringsStore.get(lang, k) ?? '';
        final texts = [for (final x in all) x.resolve(t).body];
        expect(texts.where((x) => x.trim().isEmpty), isEmpty, reason: lang);
        expect(templateGroups(all, t, reply: true).expand((g) => g).length, all.length, reason: lang);
      }
    });

    test('свой шаблон с тем же текстом, что готовый, — одна строка', () {
      const same = ReplyTemplate(title: 'Ок', body: 'согласовано');
      final g = templateGroups([...all, same], tr, reply: true).expand((g) => g).toList();
      expect(g.where((t) => t.body.toLowerCase().startsWith('согласовано')).map((t) => t.title), ['Ок']);
    });
  });
}

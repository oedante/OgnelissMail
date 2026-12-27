import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/greeting_helper.dart';
import 'package:ogneliss/services/mail/greeting_history.dart';

// Строки ru/en/de/fr загружает test/flutter_test_config.dart.
void main() {
  GreetingSet v(List<String> names, List<String> emails, {String lang = 'ru', Set<String> own = const {}}) =>
      GreetingHelper.variants(names: names, emails: emails, appLang: lang, ownDomains: own);

  group('варианты приветствия', () {
    test('ФИО — по имени-отчеству, короткое — без «Добрый день»', () {
      final s = v(['Кузнецов Максим Геннадьевич'], ['m.kuznetsov@example.com']);
      expect(s.full, 'Добрый день, Максим Геннадьевич,');
      expect(s.short, 'Максим Геннадьевич,');
      expect(s.hello, 'Добрый день!');
      expect(s.text(GreetingVariant.none), '');
    });

    test('несколько адресатов своей организации — «коллеги»', () {
      final s = v(['Иван Петров', ''], ['ivan@corp.example', 'maria@msk.corp.example'], own: {'corp.example'});
      expect(s.full, 'Добрый день, коллеги,');
      expect(s.short, 'Коллеги,');
    });

    test('есть адресат из другой организации — без «коллеги»', () {
      final s = v(['Иван Петров', 'Мария'], ['ivan@corp.example', 'maria@partner.example'], own: {'corp.example'});
      expect(s.full, 'Добрый день!');
      expect(s.short, '');
      // Короткого нет — вместо него полное.
      expect(s.text(GreetingVariant.short), 'Добрый день!');
    });

    test('свой ящик на общей почте — нескольким адресатам без «коллеги»', () {
      final s = v(['Иван', 'Мария'], ['ivan@gmail.com', 'maria@gmail.com'], own: {'gmail.com'});
      expect(s.full, 'Добрый день!');
    });

    test('домены неизвестны — «коллеги», как раньше', () {
      expect(v(['Иван Петров', ''], ['ivan@a.example', 'maria@b.example']).full, 'Добрый день, коллеги,');
    });

    test('только адрес и пустой список — без обращения', () {
      expect(v([''], ['a@b.ru']).full, 'Добрый день!');
      expect(v([], []).full, 'Добрый день!');
      expect(v([''], ['a@b.ru']).short, '');
    });

    test('язык приложения и язык имени', () {
      expect(v(['John Smith'], ['j@b.com'], lang: 'en').full, 'Hello John,');
      expect(v(['John Smith'], ['j@b.com'], lang: 'de').full, 'Guten Tag John,');
      expect(v(['John Smith'], ['j@b.com'], lang: 'fr').full, 'Bonjour John,');
      // Имя кириллицей при английском приложении — по-русски.
      final ru = v(['Петров Иван'], ['i@b.ru'], lang: 'en');
      expect(ru.lang, 'ru');
      expect(ru.full, 'Добрый день, Иван,');
      expect(v(['Иван', 'Мария'], ['i@c.example', 'm@c.example'], lang: 'en', own: {'c.example'}).short, 'Коллеги,');
    });

    test('выбор — без повторов, «без приветствия» последним', () {
      final s = v(['Иван', 'Мария'], ['i@x.example', 'm@y.example'], own: {'x.example'});
      final choices = s.choices.map((c) => c.$1).toList();
      expect(choices, [GreetingVariant.full, GreetingVariant.none]);
      final named = v(['Кузнецов Максим Геннадьевич'], ['m@corp.example']).choices.map((c) => c.$1).toList();
      expect(named, GreetingVariant.values);
    });

    test('образец для настроек', () {
      expect(GreetingHelper.sample('ru'), 'Добрый день, Имя Отчество,');
      expect(GreetingHelper.sample('en', withName: false), 'Hello,');
    });
  });

  // Просьба владельца 22.11.2026: во встроенных приветствиях — «Доброе
  // утро», «Добрый день», «Добрый вечер» по часам.
  group('время суток', () {
    GreetingSet at(int hour, List<String> names, List<String> emails, {String lang = 'ru'}) =>
        GreetingHelper.variants(
            names: names, emails: emails, appLang: lang, now: DateTime(2026, 11, 22, hour, 30));

    test('утро, день, вечер, ночь', () {
      final n = ['Семенов Дмитрий Сергеевич'];
      final e = ['d.semenov@example.com'];
      expect(at(8, n, e).full, 'Доброе утро, Дмитрий Сергеевич,');
      expect(at(13, n, e).full, 'Добрый день, Дмитрий Сергеевич,');
      expect(at(17, n, e).full, 'Добрый день, Дмитрий Сергеевич,');
      expect(at(18, n, e).full, 'Добрый вечер, Дмитрий Сергеевич,');
      expect(at(2, n, e).full, 'Добрый вечер, Дмитрий Сергеевич,');
      expect(at(20, const [], const []).hello, 'Добрый вечер!');
      expect(at(7, ['Петров Иван', 'Сидоров Пётр'], ['a@corp.example', 'b@corp.example']).full,
          'Доброе утро, коллеги,');
      // Короткое — без «добрый …».
      expect(at(20, n, e).short, 'Дмитрий Сергеевич,');
    });

    test('без времени — «Добрый день», как раньше', () {
      expect(v(['Семенов Дмитрий Сергеевич'], ['d@example.com']).full, 'Добрый день, Дмитрий Сергеевич,');
    });

    test('другие языки: «Guten Abend», «Bonsoir»; «Hello» от часа не зависит', () {
      expect(at(20, ['Hans Müller'], ['h@example.com'], lang: 'de').full, 'Guten Abend Hans,');
      expect(at(9, ['Hans Müller'], ['h@example.com'], lang: 'de').full, 'Guten Morgen Hans,');
      expect(at(20, ['Jean Dupont'], ['j@example.com'], lang: 'fr').full, 'Bonsoir Jean,');
      expect(at(20, ['John Smith'], ['j@example.com'], lang: 'en').full, 'Hello John,');
    });
  });

  group('имя для обращения', () {
    test('пояснение в скобках и «Фамилия Имя»', () {
      expect(GreetingHelper.addressOf(GreetingHelper.cleanName('Петров Иван (ОТК)')), 'Иван');
      expect(GreetingHelper.addressOf(GreetingHelper.cleanName('Smith, John')), 'John');
    });

    test('«Фамилия, Имя Отчество» из адресной книги', () {
      expect(GreetingHelper.addressOf(GreetingHelper.cleanName('Никитин, Юрий Николаевич')),
          'Юрий Николаевич');
    });

    test('язык приветствия по имени', () {
      expect(GreetingHelper.languageFor(['Петров Иван'], 'de'), 'ru');
      expect(GreetingHelper.languageFor(['John'], 'de'), 'de');
      expect(GreetingHelper.languageFor(['Петров Иван'], 'ru'), 'ru');
      expect(GreetingHelper.languageFor([], 'fr_FR'), 'fr');
    });
  });

  // Замечание владельца 14.11.2026: в письме поручения было «Семенов,
  // добрый день!» — одна фамилия. Разбор имени — PersonNameParts.
  group('обращение: имя и отчество в любом порядке, правила языков', () {
    String a(String n, [String lang = 'ru']) => GreetingHelper.addressOf(GreetingHelper.cleanName(n), lang: lang);

    test('русские ФИО', () {
      expect(a('Семенов Дмитрий'), 'Дмитрий');
      expect(a('Дмитрий Семенов'), 'Дмитрий');
      expect(a('Семенов Дмитрий Александрович'), 'Дмитрий Александрович');
      expect(a('Дмитрий Александрович Семенов'), 'Дмитрий Александрович');
      expect(a('Дмитрий Александрович'), 'Дмитрий Александрович');
      expect(a('Семенов, Дмитрий'), 'Дмитрий');
      expect(a('Семенов, Дмитрий Александрович'), 'Дмитрий Александрович');
      expect(a('Петкевич Анна Сергеевна'), 'Анна Сергеевна', reason: 'фамилия тоже на «-вич»');
      expect(a('Анна Сергеевна Петкевич'), 'Анна Сергеевна');
      expect(a('Анна Петкевич'), 'Анна');
      expect(a('Мусаев Эльдар Рашидович'), 'Эльдар Рашидович');
      expect(a('СИТНИКОВ ДМИТРИЙ'), 'Дмитрий');
    });

    test('два слова: имя по списку и по окончанию фамилии', () {
      expect(a('Хабибуллина Зульфия'), 'Зульфия');
      expect(a('Ковалёва Марина'), 'Марина');
      expect(a('Ким Ирина'), 'Ирина', reason: 'Ким — фамилия');
      expect(a('Ли Виктор'), 'Виктор');
      expect(a('Гогия Нино'), 'Нино');
      expect(a('Абвгд Ежзик'), 'Абвгд Ежзик', reason: 'не ясно, где имя, — полное имя, а не фамилия');
    });

    test('одно слово, пусто, организация', () {
      expect(a('Дмитрий'), 'Дмитрий');
      expect(a(''), '');
      expect(a('Служба поддержки'), '');
      expect(a('ООО «Ромашка»'), '');
    });

    test('латиница: имя первым, транслитерация русских имён', () {
      expect(a('John Smith', 'en'), 'John');
      expect(a('Smith, John', 'en'), 'John');
      expect(a('Semenov Dmitry', 'en'), 'Dmitry');
      expect(a('Dmitriy Semenov', 'en'), 'Dmitriy');
      expect(a('Petrov Alexander', 'de'), 'Alexander');
      expect(a('Ivanova Natalia', 'fr'), 'Natalia');
      expect(a('Kuznetsov Sergei', 'en'), 'Sergei');
      expect(a('Semenov Dmitry Aleksandrovich'), 'Dmitry Aleksandrovich');
      expect(a('Semenov Dmitry Aleksandrovich', 'de'), 'Dmitry');
    });

    test('порядок «фамилия — имя»: венгерский, вьетнамский', () {
      expect(a('Szabó Péter', 'hu'), 'Péter');
      expect(a('Nguyễn Văn An', 'en'), 'An');
      expect(a('Trần Bình', 'vi'), 'Bình');
    });

    test('японский, корейский, китайский', () {
      expect(a('山田 太郎', 'ja'), '山田', reason: 'фамилия + 様');
      expect(a('山田太郎', 'ja'), '山田太郎');
      expect(a('Dmitry Semenov', 'ja'), 'Dmitry');
      expect(a('홍 길동', 'ko'), '홍길동');
      expect(a('王 伟', 'zh'), '王伟');
    });

    test('приветствие целиком; язык письма задан — по нему, а не по имени', () {
      expect(v(['Семенов Дмитрий Александрович'], ['s@corp.example']).full, 'Добрый день, Дмитрий Александрович,');
      expect(v(['Семенов Дмитрий'], ['s@corp.example']).full, 'Добрый день, Дмитрий,');
      final en = GreetingHelper.variants(names: ['Семенов Дмитрий'], emails: ['s@corp.example'], appLang: 'en', lang: 'en');
      expect(en.full, 'Hello Дмитрий,');
    });
  });

  test('приветствие в тексте письма: выбранный шрифт остаётся', () {
    const rest = '<div><br></div><div>Текст</div>';
    const styled = '<div id="ogn-greeting" style="font-family: \'My Font\', Arial, sans-serif;">';
    expect(GreetingHelper.replaceHtml('$styledДобрый день!<br>27.12</div>$rest', 'Анна,'), '$styledАнна,</div>$rest');
    expect(GreetingHelper.replaceHtml('<div id="ogn-greeting">Добрый день!</div>$rest', 'Анна,'),
        '<div id="ogn-greeting">Анна,</div>$rest');
    expect(GreetingHelper.replaceHtml('$styledДобрый день!</div>$rest', ''), rest);
    expect(GreetingHelper.replaceHtml(rest, 'Анна,'), '<div id="ogn-greeting">Анна,</div>$rest');
    expect(GreetingHelper.replaceHtml(rest, ''), rest);
  });

  test('Message-ID из References — со скобками и без', () {
    expect(GreetingHistory.messageIds('<a@b.c> <d@e.f>'), {'a@b.c', '<a@b.c>', 'd@e.f', '<d@e.f>'});
    expect(GreetingHistory.messageIds(null), isEmpty);
    expect(GreetingHistory.messageIds('5:12'), isEmpty);
  });
}

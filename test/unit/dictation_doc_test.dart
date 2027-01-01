// Диктовка целиком (28.12.2026, замечания владельца): знаки препинания без
// слов «точка» и «запятая», деловой вид письма, тема, получатели, перевод и
// правка голосом. Фразы вымышленные.
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/speech/dictation_doc.dart';

DictationDoc doc({
  bool business = true,
  bool letter = true,
  bool open = true,
  String before = '',
  String greeting = '',
  String signature = '',
  String lang = 'ru',
  DictationStep step = DictationStep.text,
}) =>
    DictationDoc(
        lang: lang, business: business, letter: letter, subjectOpen: open, before: before, greeting: greeting, //
        signature: signature, step: step);

/// Готовый текст письма из фраз.
String said(List<String> phrases, {bool business = true, String greeting = '', String signature = '', String before = ''}) {
  final d = doc(business: business, greeting: greeting, signature: signature, before: before);
  for (final p in phrases) {
    expect(d.add(p), isEmpty, reason: '«$p» — текст, а не команда');
  }
  return d.finished;
}

void main() {
  group('знаки препинания сами', () {
    test('заглавная посреди фразы — новое предложение', () {
      expect(said(['Сергей Иванович прислал документы Мы их проверили Они в порядке'], business: false),
          'Сергей Иванович прислал документы. Мы их проверили. Они в порядке.');
      expect(said(['Прошу Вас направить акт Вам нужно подписать его до пятницы Ваш ответ очень важен'], business: false),
          'Прошу Вас направить акт. Вам нужно подписать его до пятницы. Ваш ответ очень важен.');
    });

    test('пауза — новое предложение или продолжение', () {
      expect(said(['я отправил договор', 'и жду ответа', 'в Казань поедем завтра']),
          'Я отправил договор и жду ответа. В Казань поедем завтра.');
      expect(said(['Прошу направить', 'акт сверки до пятницы']), 'Прошу направить акт сверки до пятницы.');
      expect(said(['встреча завтра', 'в Москве', 'в офисе на Тверской', 'начало в 10:00']),
          'Встреча завтра в Москве в офисе на Тверской. Начало в 10:00.');
      expect(said(['Отдел продаж подготовил отчёт', 'Отчёт во вложении']),
          'Отдел продаж подготовил отчёт. Отчёт во вложении.');
      expect(said(['предлагаю обсудить это в среду', 'если вам удобно']), 'Предлагаю обсудить это в среду, если вам удобно.');
      expect(said(['просил перезвонить сегодня до пяти', 'его номер 100-10-01']),
          'Просил перезвонить сегодня до пяти. Его номер 100-10-01.');
    });

    test('запятые', () {
      expect(said(['прошу сообщить когда будет готов акт который мы обсуждали вчера']),
          'Прошу сообщить, когда будет готов акт, который мы обсуждали вчера.');
      expect(said(['К сожалению мы не успеваем', 'Наверное перенесём на неделю']),
          'К сожалению, мы не успеваем. Наверное, перенесём на неделю.');
      expect(said(['Нам нужны документы чтобы закрыть месяц но бухгалтерия их не получила']),
          'Нам нужны документы, чтобы закрыть месяц, но бухгалтерия их не получила.');
      expect(said(['Если есть вопросы пишите мне']), 'Если есть вопросы, пишите мне.');
    });

    test('вопросы', () {
      expect(said(['Договор подписан', 'Когда вы оплатите счёт']), 'Договор подписан. Когда вы оплатите счёт?');
      expect(said(['где лежат документы', 'сколько стоит доставка в Тверь', 'будет ли скидка']),
          'Где лежат документы? Сколько стоит доставка в Тверь? Будет ли скидка?');
      expect(said(['не могли бы вы прислать прайс']), 'Не могли бы вы прислать прайс?');
      // Вопрос без вопросительного слова по тексту не узнать — его говорят.
      expect(said(['вы получили отчёт']), 'Вы получили отчёт.');
      expect(said(['вы получили отчёт вопросительный знак']), 'Вы получили отчёт?');
    });

    test('последнее предложение открыто, пока идёт запись', () {
      final d = doc()..add('смету посмотрел');
      expect(d.text, 'Смету посмотрел');
      d.add('замечаний нет точка');
      expect(d.text, 'Смету посмотрел. Замечаний нет.');
      expect(d.finished, d.text);
    });
  });

  group('деловой стиль', () {
    test('приветствие, абзацы и прощание — отдельными строками', () {
      expect(
          said(['Здравствуйте Антон', 'смету посмотрел замечаний нет', 'Прошу направить акт', 'Заранее спасибо', 'С уважением Иван']),
          'Здравствуйте, Антон!\n\nСмету посмотрел, замечаний нет. Прошу направить акт.\n\nЗаранее спасибо.\n\nС уважением,\nИван');
      expect(said(['Коллеги добрый день завтра в 10.30 состоится совещание']),
          'Коллеги, добрый день!\n\nЗавтра в 10.30 состоится совещание.');
      expect(said(['во-первых нужно согласовать бюджет', 'во-вторых назначить ответственных']),
          'Во-первых, нужно согласовать бюджет.\n\nВо-вторых, назначить ответственных.');
    });

    test('приветствие и подпись уже в письме — вторых не будет', () {
      const hello = 'Добрый вечер, Антон Петрович,';
      const bye = 'С уважением,\nИванов Иван';
      expect(said(['Здравствуйте Антон Отчёт готов', 'С уважением Иван'], greeting: hello, signature: bye), 'Отчёт готов.');
      // Обращение к другому человеку остаётся.
      expect(said(['Здравствуйте Мария Отчёт готов'], greeting: hello), 'Здравствуйте, Мария!\n\nОтчёт готов.');
    });

    test('грубое — нейтральным, в том числе закрытое звёздочками', () {
      expect(said(['Какого х** никто не ответил Мы сколько раз напоминали об этом']),
          'Почему никто не ответил? Мы неоднократно напоминали об этом.');
      expect(said(['Подрядчик ни хрена не привёз']), 'Подрядчик ничего не привёз.');
      expect(said(['это полная хрень', 'переделайте к утру']), 'Это полная ерунда. Переделайте к утру.');
    });

    test('выключили — как сказано, включили — снова деловой', () {
      final d = doc()..add('привет Саша скинь договор');
      expect(d.finished, 'Здравствуйте, Саша!\n\nНаправьте договор.');
      d.business = false;
      expect(d.finished, 'Привет, Саша! Скинь договор.');
      d.business = true;
      expect(d.finished, 'Здравствуйте, Саша!\n\nНаправьте договор.');
    });
  });

  group('тема, получатели, перевод', () {
    test('по шагам: кому, тема, текст', () {
      final d = doc(step: DictationStep.to);
      expect(d.add('Ветрову Антону').single, isA<SaidPeople>().having((c) => c.names, 'names', 'Ветрову Антону'));
      d.step = DictationStep.subject; // получатель нашёлся
      expect(d.add('договор поставки').single, isA<SaidSubject>().having((c) => c.text, 'text', 'Договор поставки'));
      expect(d.step, DictationStep.text);
      expect(d.add('высылаю договор'), isEmpty);
      expect(d.finished, 'Высылаю договор.');
    });

    test('сразу начали письмо — это текст, а не получатель и не тема', () {
      for (final step in [DictationStep.to, DictationStep.subject]) {
        final d = doc(step: step);
        expect(d.add('Здравствуйте прошу прислать счёт'), isEmpty);
        expect(d.step, DictationStep.text);
        expect(d.finished, 'Здравствуйте!\n\nПрошу прислать счёт.');
      }
    });

    test('«смету посмотрел» получателем не станет', () {
      final d = doc(step: DictationStep.to);
      expect(d.add('смету посмотрел'), isEmpty);
      expect(d.finished, 'Смету посмотрел.');
    });

    test('адрес, сказанный словами', () {
      final d = doc(step: DictationStep.to);
      expect(d.add('ivan точка petrov собака corp точка example').single,
          isA<SaidPeople>().having((c) => c.names, 'names', 'ivan.petrov@corp.example'));
    });

    test('названия шагов и «дальше»', () {
      final d = doc(step: DictationStep.to);
      expect(d.add('дальше'), isEmpty);
      expect(d.step, DictationStep.subject);
      expect(d.add('кому'), isEmpty);
      expect(d.step, DictationStep.to);
      expect(d.add('текст'), isEmpty);
      expect(d.step, DictationStep.text);
      expect(d.isEmpty, isTrue);
    });

    test('«тема …» посреди речи', () {
      String? subject(String phrase, {bool open = true}) =>
          doc(open: open).add(phrase).whereType<SaidSubject>().firstOrNull?.text;
      expect(subject('тема отчёт за декабрь'), 'Отчёт за декабрь');
      expect(subject('тема письма отчёт за декабрь', open: false), 'Отчёт за декабрь');
      expect(subject('Здравствуйте это пробное письмо тема проверка связи'), 'Проверка связи');
      // Тема уже есть или это рассказ о теме.
      expect(subject('тема отчёт за декабрь', open: false), isNull);
      expect(subject('тема закрыта'), isNull);
      expect(subject('тема совещания бюджет на год'), isNull);
    });

    test('всё одной фразой', () {
      final d = doc(step: DictationStep.to);
      final said = d.add('Кому Беловой Вере тема поставка насосов текст насосы придут в пятницу');
      expect((said[0] as SaidPeople).names, 'Беловой Вере');
      expect((said[1] as SaidSubject).text, 'Поставка насосов');
      expect(d.step, DictationStep.text);
      expect(d.finished, 'Насосы придут в пятницу.');
      expect(doc().add('напиши письмо Беловой Вере').single, isA<SaidPeople>());
      expect(doc().add('напиши письмо о поставке'), isEmpty);
      expect(doc().add('обсуждали договор тема закрыта'), isEmpty);
    });

    test('копия и перевод', () {
      final d = doc();
      expect(d.add('копия Петровой Анне').single, isA<SaidPeople>().having((c) => c.copy, 'copy', isTrue));
      expect(d.add('переведи на английский').single,
          isA<SaidTranslate>().having((c) => (c.lang, c.both), 'язык', ('en', false)));
      expect(d.add('переведи письмо на немецкий и оставь оба текста').single,
          isA<SaidTranslate>().having((c) => (c.lang, c.both), 'язык', ('de', true)));
      expect(d.add('закончи диктовку').single, isA<SaidStop>());
      expect(d.isEmpty, isTrue);
    });

    test('в быстром ответе темы и получателей нет — всё это текст', () {
      final d = doc(letter: false);
      expect(d.add('тема новая смета'), isEmpty);
      expect(d.add('переведи на английский'), isEmpty);
      expect(d.finished, contains('Тема новая смета'));
    });

    test('похожее на команду, но текст', () {
      for (final p in const [
        'переведи деньги на счёт организации', 'удали старые файлы из папки', 'замени батарейку на новую', //
        'копия договора у меня', 'кому отправить счёт', 'дальше мы обсудим бюджет', 'стоп кран сломан', //
        'кому нужны документы напишите мне', 'получатель груза не найден',
      ]) {
        final d = doc();
        expect(d.add(p), isEmpty, reason: p);
        expect(d.isEmpty, isFalse, reason: p);
      }
    });

    test('другие языки: слова «кому» и «тема» — не часть имени и темы', () {
      for (final (lang, to, subject) in [
        ('en', 'to Anna White', 'subject pump delivery'),
        ('de', 'an Anna White', 'Betreff pump delivery'),
        ('fr', 'à Anna White', 'objet pump delivery'),
      ]) {
        final d = DictationDoc(lang: lang, business: true, letter: true, subjectOpen: true, step: DictationStep.to);
        expect((d.add(to).single as SaidPeople).names, 'Anna White', reason: lang);
        expect((d.add(subject).single as SaidSubject).text, 'Pump delivery', reason: lang);
        expect(d.step, DictationStep.text);
        d.add(to);
        expect(d.finished, startsWith(to[0].toUpperCase()), reason: 'в тексте письма слово остаётся');
      }
    });

    test('английский: тема и перевод', () {
      final d = doc(lang: 'en');
      expect(d.add('subject monthly report').single, isA<SaidSubject>().having((c) => c.text, 'text', 'Monthly report'));
      expect(d.add('translate to German').single, isA<SaidTranslate>().having((c) => c.lang, 'lang', 'de'));
    });
  });

  group('правка голосом', () {
    test('удалить слово, предложение, фразу, всё', () {
      final d = doc()
        ..add('смета готова')
        ..add('Договор подписан')
        ..add('удали последнее предложение');
      expect(d.finished, 'Смета готова.');
      d.add('удали последнее слово');
      expect(d.text, 'Смета');
      d
        ..add('согласована')
        ..add('отмени');
      expect(d.text, 'Смета');
      d.add('удали всё');
      expect(d.text, '');
    });

    test('замена слова — и в уже сказанном', () {
      final d = doc()
        ..add('Смета готова')
        ..add('замени смета на калькуляция');
      expect(d.finished, 'Калькуляция готова.');
      d.add('вместо готова напиши согласована');
      expect(d.finished, 'Калькуляция согласована.');
    });
  });

  group('посреди письма', () {
    test('перед курсором начато предложение', () {
      final d = doc(before: 'Договор мы')..add('отправили вчера');
      expect(d.text, ' отправили вчера');
      expect((doc(before: 'Готово.')..add('можно подписывать')).text, ' Можно подписывать');
    });

    test('приветствие не с начала строки не выделяется', () {
      expect((doc(before: 'Передайте ему')..add('привет')).text, ' привет');
    });
  });

  test('тема из текста: первое содержательное предложение', () {
    String auto(List<String> phrases, {String lang = 'ru'}) {
      final d = doc(lang: lang);
      phrases.forEach(d.add);
      return d.subjectFromText();
    }

    expect(auto(['Здравствуйте Антон Как у вас дела', 'Отчёт за декабрь готов']), 'Отчёт за декабрь готов');
    expect(auto(['пожалуйста направьте акт сверки']), 'Направьте акт сверки');
    expect(auto(['получили ли вы мой отчёт']), 'Получили ли вы мой отчёт?');
    expect(auto(['Прошу сообщить когда будет готов акт который мы обсуждали вчера на совещании']),
        'Прошу сообщить, когда будет готов акт');
    expect(auto(['Привет']), '');
    expect(auto(['Hello Ann. The report is ready.'], lang: 'en'), 'The report is ready');
  });

  group('отмена, «дословно» и недослушанное (01.01.2027)', () {
    DictationDoc after(List<String> phrases, {bool business = false, bool letter = true}) {
      final d = doc(business: business, letter: letter);
      phrases.forEach(d.add);
      return d;
    }

    test('«верни как было» — после каждого удаления и замены', () {
      for (final cut in ['удали последнее предложение', 'удали последнюю фразу', 'удали последнее слово', 'удали всё']) {
        final d = after(['акт готов', 'Счёт отправили вчера', cut]);
        expect(d.finished, isNot('Акт готов. Счёт отправили вчера.'), reason: cut);
        expect(d.add('верни как было'), isEmpty);
        expect(d.finished, 'Акт готов. Счёт отправили вчера.', reason: cut);
      }
      final d = after(['счёт отправили вчера', 'замени вчера на сегодня']);
      expect(d.finished, 'Счёт отправили сегодня.');
      d.add('верни удалённое');
      expect(d.finished, 'Счёт отправили вчера.');
    });

    test('по шагам назад; сказанное после удаления остаётся', () {
      final d = after(['акт готов', 'Счёт отправили вчера', 'удали последнее предложение', 'Договор подписан', 'удали всё', 'Ждём ответа']);
      expect(d.finished, 'Ждём ответа.');
      d.add('верни как было');
      expect(d.finished, 'Акт готов. Договор подписан. Ждём ответа.');
      d.add('верни как было');
      expect(d.finished, 'Акт готов. Счёт отправили вчера. Договор подписан. Ждём ответа.');
      d.add('удали последнюю фразу');
      expect(d.finished, 'Акт готов. Счёт отправили вчера. Договор подписан.');
    });

    test('отменять нечего — это слова письма', () {
      expect(after(['верните обратно']).finished, contains('ерните обратно'));
    });

    test('«удали последнюю фразу» после команды убирает сказанное, а не команду', () {
      final d = after(['акт готов', 'Счёт отправили вчера', 'замени вчера на сегодня', 'удали последнюю фразу']);
      expect(d.finished, 'Акт готов.');
    });

    test('«дословно» — текст, а не команда, и слова не меняются', () {
      expect(after(['акт готов', 'дословно удали последнее предложение']).finished, contains('дали последнее предложение'));
      expect(after(['акт готов', 'дословно', 'удали всё']).finished, contains('дали всё'));
      expect(after(['дословно', 'акт готов', 'удали последнюю фразу']).finished, isEmpty, reason: 'только одна фраза');
      final d = after(['дословно привет ребята косяк наш'], business: true);
      expect(d.finished.toLowerCase(), contains('косяк'));
      expect(d.edits, isEmpty);
      final s = doc(step: DictationStep.subject);
      expect((s.add('дословно Тема закрыта').single as SaidSubject).text, 'Тема закрыта');
    });

    test('недослушанная фраза ничего не удаляет и не заменяет', () {
      for (final heard in [Heard.partial, Heard.broken]) {
        final d = after(['акт готов', 'Счёт отправили вчера']);
        for (final cut in ['удали всё', 'удали последнее предложение', 'замени вчера на сегодня']) {
          expect(d.add(cut, heard: heard), isEmpty);
          expect(d.finished, 'Акт готов. Счёт отправили вчера.', reason: '$cut, $heard');
        }
      }
    });

    test('связь оборвалась — получатели не добавляются; «Готово» — добавляются', () {
      expect(doc(step: DictationStep.to).add('Ветров Антон', heard: Heard.broken), isEmpty);
      expect(doc(step: DictationStep.to).add('ivan собака mail точка ru', heard: Heard.broken), isEmpty);
      expect(doc(step: DictationStep.to).add('Ветров Антон', heard: Heard.partial).single, isA<SaidPeople>());
    });

    test('правки «Делового стиля» видны, и сказанное возвращается', () {
      final d = after(['это наш косяк', 'Акт готов'], business: true);
      d.text;
      expect(d.edits, hasLength(1));
      expect(d.edits.single.said.toLowerCase(), contains('косяк'));
      expect(d.edits.single.now.toLowerCase(), isNot(contains('косяк')));
      d.keepSaid(d.edits.single.said);
      expect(d.finished.toLowerCase(), contains('косяк'));
      expect(d.edits, isEmpty);
    });

    test('длинная диктовка: собранное по фразам — то же, что с чистого листа', () {
      const base = ['мы отправили документы', 'Прошу сообщить когда будет готов акт', 'наверное перенесём встречу', 'если есть вопросы пишите мне'];
      for (final business in [false, true]) {
        final step = doc(business: business);
        for (var i = 0; i < 40; i++) {
          step.add(base[i % 4]);
          step.text;
        }
        final once = doc(business: business);
        for (var i = 0; i < 40; i++) {
          once.add(base[i % 4]);
        }
        expect(step.finished, once.finished);
      }
    });
  });

  group('недоговорённая фраза', () {
    test('вид — как у законченной, сам документ не меняется', () {
      final d = DictationDoc(lang: 'ru')..add('добрый день коллеги');
      final was = d.text;
      const said = 'прошу прислать акт запятая счёт и договор';
      expect(d.preview(said), (DictationDoc(lang: 'ru')..add('добрый день коллеги')..add(said)).text);
      expect(d.text, was);
    });

    test('команды и шаги письма — только в полоске', () {
      final d = DictationDoc(lang: 'ru', letter: true, subjectOpen: true)..add('акт готов');
      for (final s in ['тема поставка', 'кому Беловой Вере', 'переведи на английский', 'замени акт на счёт', 'верни как было', ' ']) {
        expect(d.preview(s), isNull, reason: s);
      }
      expect(d.preview('темнота мешает'), isNotNull);
      for (final step in [DictationStep.to, DictationStep.subject]) {
        expect(DictationDoc(lang: 'ru', letter: true, step: step).preview('анна белова'), isNull);
      }
    });

    test('длинная диктовка успевает за речью', () {
      final d = DictationDoc(lang: 'ru', business: true);
      for (var i = 0; i < 150; i++) {
        d.add('прошу прислать акт номер $i и счёт за прошлый месяц мы проверим до пятницы');
      }
      final sw = Stopwatch()..start();
      for (var i = 0; i < 10; i++) {
        d.preview('и сообщите когда отправите документы $i');
      }
      // Слова приходят несколько раз в секунду; запас — на медленный телефон.
      debugPrint('preview: ${sw.elapsedMilliseconds / 10} мс на 2000 слов');
      expect(sw.elapsedMilliseconds / 10, lessThan(60));
    });
  });
}

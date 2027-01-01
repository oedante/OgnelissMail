// lib/services/speech/dictation_text.dart
// Продиктованная фраза → текст письма (27.12.2026, просьба владельца).
// Русский с 28.12.2026 собирает dictation_doc.dart — весь текст сразу, со
// знаками препинания; здесь — слова-знаки, лишние слова и остальные языки.
//
// Без нейросети, только правила: знаки препинания и абзацы словами («точка»,
// «новый абзац»), заглавная в начале предложения, «э-э», «ну» и повторы слов —
// вон; «Деловой стиль» — business_tone.dart. Смысл не меняется.
//
// Правила осторожные: лучше оставить лишнее слово, чем убрать нужное.
// «Точка зрения», «это значит», «сделайте короче», «20 мм» остаются как есть.

import 'business_tone.dart';
import 'dictation_doc.dart';

abstract final class DictationText {
  /// [phrase] — что распознано, [before] — текст перед курсором в том же
  /// абзаце ('' — начало абзаца). Возвращает, что вставить: с пробелом
  /// впереди, если он нужен; `\n` — новая строка.
  static String format(String phrase, {required String lang, String before = '', bool business = false}) {
    if (lang == 'ru') return (DictationDoc(lang: lang, before: before, business: business)..add(phrase)).text;
    var s = clean(phrase, lang);
    if (business) s = spacing(BusinessTone.apply(s, lang, before: before));

    final prev = before.trimRight();
    if (prev.isEmpty) s = s.replaceFirst(RegExp(r'^[ .,;:!?…]+'), '');
    // Знак уже поставил распознаватель, а человек сказал его ещё раз.
    if (prev.isNotEmpty && '.!?…'.contains(prev[prev.length - 1])) s = s.replaceFirst(RegExp(r'^[.,;:]+ ?'), '');
    if (s.isEmpty) return '';

    final small = (_rules[lang] ?? _common).small;
    s = _capitals(s, start: prev.isEmpty || '.!?…'.contains(prev[prev.length - 1]), small: small);
    final glued = before.isEmpty ||
        RegExp(r'[\s(«“„]$').hasMatch(before) ||
        RegExp(r'^[.,;:!?…)»\n]').hasMatch(s);
    return glued ? s : ' $s';
  }

  /// Слова-знаки — знаками, без «э-э», «ну» и повторов.
  static String clean(String phrase, String lang) {
    final r = _rules[lang] ?? _common;
    var s = ' ${phrase.replaceAll(RegExp(r'\s+'), ' ').trim()} '.replaceAll('...', '…');
    if (s.trim().isEmpty) return '';
    for (final (words, sign) in r.signs) {
      s = s.replaceAll(words, sign.startsWith('\n') ? sign : ' $sign ');
    }
    // Лишние слова — по кругу: «ну короче э-э» открывает начало фразы для
    // следующего правила.
    for (var i = 0; i < 4; i++) {
      final was = s;
      for (final f in r.fillers) {
        s = s.replaceAllMapped(f, (m) => '${m.groupCount > 0 ? m.group(1) ?? '' : ''} ');
      }
      if (s == was) break;
    }
    // Повтор — оговорка только там, где язык известен: «vous vous», «anak
    // anak» — не ошибки.
    if (r.twice.isNotEmpty) {
      s = s.replaceAllMapped(_repeat, (m) => r.twice.contains(m.group(1)!.toLowerCase()) ? m.group(0)! : m.group(1)!);
    }
    return spacing(s);
  }

  /// Фраза продолжает набранное предложение: служебное слово — со строчной.
  static String continued(String s, String lang) => _capitals(s, start: false, small: (_rules[lang] ?? _common).small);

  /// Слова-знаки для подсказки в полоске записи; пусто — для этого языка
  /// правил нет, знаки ставит сам распознаватель.
  /// [letter] — новое письмо: есть тема и перевод; [task] — задача со сроком.
  static List<String> examples(String lang, {bool letter = false, bool task = false}) => switch (lang) {
        'ru' when task => const ['позвонить Анне завтра в 15:00', 'каждый понедельник', 'важная задача'],
        'en' when task => const ['call Anna tomorrow at 3 pm', 'every Monday'],
        _ when task => const [],
        'ru' => [
            'новый абзац', 'удали последнее предложение', 'верни как было', //
            if (letter) 'переведи на английский',
          ],
        'en' => const ['full stop', 'comma', 'new paragraph'],
        'de' => const ['Punkt', 'Komma', 'neuer Absatz'],
        _ => const [],
      };

  static String spacing(String s) => s
      .replaceAll(RegExp(r'[ \t]+'), ' ')
      .replaceAllMapped(RegExp(r' +([.,;:!?…)»])'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'([(«„]) +'), (m) => m.group(1)!)
      // «, .» и «. ,» — остаётся конец предложения; два одинаковых — один.
      .replaceAllMapped(RegExp(r'[,;:]+([.!?…])'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'([.!?…])[.,;:]+'), (m) => m.group(1)!)
      .replaceAllMapped(RegExp(r'([,;:])[,;:]+'), (m) => m.group(1)!)
      .replaceAll(RegExp(r' *\n[ ,;:.]*'), '\n')
      .replaceAll(RegExp(r'\n{3,}'), '\n\n')
      .replaceAll(RegExp(r'^ +| +$'), '');

  static final _letter = RegExp(r'\p{L}', unicode: true);

  static String _capitals(String s, {required bool start, required Set<String> small}) {
    final out = StringBuffer();
    var up = start;
    var i = 0;
    // Распознаватель пишет каждую фразу с заглавной, а фраза могла продолжить
    // предложение после паузы: служебное слово — со строчной. Остальные не
    // трогаем — это может быть имя.
    if (!start) {
      final first = RegExp(r'^\p{L}+', unicode: true).firstMatch(s)?.group(0);
      if (first != null && small.contains(first.toLowerCase())) {
        out.write(first.toLowerCase());
        i = first.length;
      }
    }
    for (; i < s.length; i++) {
      final c = s[i];
      if (up && _letter.hasMatch(c)) {
        out.write(c.toUpperCase());
        up = false;
        continue;
      }
      out.write(c);
      if (c == '\n' || c == '!' || c == '?' || c == '…') {
        up = true;
      } else if (c == '.') {
        // «10.30» и «mail.ru» — не конец предложения.
        up = i + 1 >= s.length || s[i + 1] == ' ' || s[i + 1] == '\n';
      } else if (up && RegExp(r'\p{N}', unicode: true).hasMatch(c)) {
        up = false;
      }
    }
    return out.toString();
  }

  /// Слово целиком: `\b` в Dart не знает кириллицы.
  static RegExp _w(String words) =>
      RegExp('(?<![\\p{L}\\p{N}-])(?:$words)(?![\\p{L}\\p{N}-])', caseSensitive: false, unicode: true);

  static final _repeat =
      RegExp(r'(?<![\p{L}\p{N}-])(\p{L}+)(?: +\1(?![\p{L}\p{N}-]))+', caseSensitive: false, unicode: true);

  /// Начало фразы: дальше можно убирать «короче», «значит», «в общем».
  static RegExp _head(String words) =>
      RegExp('(^ *|[.!?…\\n] *)(?:$words)(?: *,)?(?![\\p{L}\\p{N}-])(?= +\\p{L})', caseSensitive: false, unicode: true);

  static const _common = _Rules();

  static final _rules = <String, _Rules>{
    'ru': _Rules(
      signs: [
        (_w('с новой строки|новая строка'), '\n'),
        (_w('с нового абзаца|новый абзац|с красной строки|красная строка'), '\n\n'),
        (_w('точка с запятой'), ';'),
        (_w('вопросительный знак|знак вопроса'), '?'),
        (_w('восклицательный знак'), '!'),
        (_w('многоточие'), '…'),
        (_w('двоеточие'), ':'),
        (_w('запятая'), ','),
        (_w('открыть скобку|скобка открывается|открывается скобка'), '('),
        (_w('закрыть скобку|скобка закрывается|закрывается скобка'), ')'),
        (_w('открыть кавычки|кавычки открываются|открываются кавычки'), '«'),
        (_w('закрыть кавычки|кавычки закрываются|закрываются кавычки'), '»'),
        (_w('тире'), '—'),
        (
          RegExp(
              r'(?<![\p{L}\p{N}-])(?<!(?:торговая|контрольная|отправная|болевая|критическая|горячая|конечная|исходная|опорная|начальная|средняя|м[её]ртвая|одна|каждая|любая|эта|наша|ваша|новая|вторая|первая|ближайшая) )'
              r'точка(?! (?:зрения|доступа|отсч[её]та|опоры|входа|выхода|продаж|роста|сбора|подключения|невозврата|безубыточности|интереса|на карте))(?![\p{L}\p{N}-])',
              caseSensitive: false,
              unicode: true),
          '.'
        ),
      ],
      fillers: [
        // «мм» — миллиметры, «ммм» — раздумье.
        _w('э+(?:-э+)*|э+м+|м{3,}|м+(?:-м+)+|хм+'),
        _w('ну'),
        _w('так сказать|как его там'),
        _head('короче говоря|короче|в общем-то|в общем(?= *,)|значит|типа'),
      ],
      twice: {'очень', 'чуть', 'еле', 'едва', 'только', 'вот', 'да', 'нет', 'много', 'точь', 'давным', 'долго', //
        'ноль', 'один', 'два', 'три', 'четыре', 'пять', 'шесть', 'семь', 'восемь', 'девять'},
      small: {
        'и', 'а', 'но', 'или', 'что', 'чтобы', 'как', 'если', 'когда', 'где', 'в', 'во', 'на', 'с', 'со', 'по', //
        'для', 'до', 'от', 'из', 'за', 'к', 'ко', 'у', 'о', 'об', 'при', 'без', 'мы', 'я', 'он', 'она', 'они', //
        'это', 'не', 'же', 'бы', 'ли', 'то', 'так', 'также', 'которые', 'который', 'которая', 'которое',
      },
    ),
    'en': _Rules(
      signs: [
        (_w('new line'), '\n'),
        (_w('new paragraph'), '\n\n'),
        (_w('semicolon'), ';'),
        (_w('question mark'), '?'),
        (_w('exclamation (?:mark|point)'), '!'),
        (_w('ellipsis'), '…'),
        (_w('comma'), ','),
        (_w('open parenthesis'), '('),
        (_w('close parenthesis'), ')'),
        (_w('open quote'), '“'),
        (_w('close quote'), '”'),
        (_w('full stop'), '.'),
        // «Trial period» остаётся: «period» — знак только в конце фразы.
        (RegExp(r'(?<=\p{L}) period(?= $)', caseSensitive: false, unicode: true), '.'),
      ],
      fillers: [_w('u+h+m*|u+m+|e+r+m+|h+m{2,}')],
      twice: {'very', 'that', 'had', 'bye', 'no', 'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine'},
      small: {'and', 'or', 'but', 'that', 'which', 'if', 'when', 'in', 'on', 'at', 'to', 'for', 'of', 'with', 'from', 'the', 'a', 'an'},
    ),
    'de': _Rules(
      signs: [
        (_w('neue zeile'), '\n'),
        (_w('neuer absatz'), '\n\n'),
        (_w('semikolon|strichpunkt'), ';'),
        (_w('fragezeichen'), '?'),
        (_w('ausrufezeichen'), '!'),
        (_w('doppelpunkt'), ':'),
        (_w('komma'), ','),
        (RegExp(r'(?<=\p{L}) punkt(?= $)', caseSensitive: false, unicode: true), '.'),
      ],
      fillers: [_w('ä+h+m*|h+m{2,}')],
      twice: {'sehr', 'die', 'der', 'das', 'sie', 'null', 'eins', 'zwei', 'drei', 'vier', 'fünf', 'sechs', 'sieben', 'acht', 'neun'},
      small: {'und', 'oder', 'aber', 'dass', 'wenn', 'weil', 'in', 'im', 'an', 'am', 'auf', 'mit', 'für', 'von', 'zu', 'zum', 'zur'},
    ),
  };
}

class _Rules {
  /// Слова → знак.
  final List<(RegExp, String)> signs;

  /// Слова-паразиты; первая группа (если есть) остаётся.
  final List<RegExp> fillers;

  /// Повтор этих слов — не оговорка («очень-очень»).
  final Set<String> twice;

  /// Служебные слова: посреди предложения — со строчной.
  final Set<String> small;

  const _Rules({this.signs = const [], this.fillers = const [], this.twice = const {}, this.small = const {}});
}

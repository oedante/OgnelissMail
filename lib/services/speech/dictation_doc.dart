// lib/services/speech/dictation_doc.dart
// Всё, что продиктовано с начала записи, — одним текстом (28.12.2026,
// замечания владельца: «не заполняет тему и не ставит знаки препинания,
// деловой стиль не применяется, форматирование тоже, уточнения не
// срабатывают»).
//
// Раньше каждая фраза обрабатывалась отдельно и сразу забывалась: закрыть
// предложение, увидеть вопрос или поправить сказанное было нечем. Теперь
// текст каждый раз собирается заново из всех фраз, а в письмо уходит только
// разница (dictation_strip.dart).
//
//  · шаги письма: получатели → тема → текст ([step]);
//  · команды отдельной фразой: «тема …», «кому …», «копия …», «переведи на
//    английский», «удали последнее предложение», «замени … на …», «дальше»;
//  · знаки, вопросы и запятые — russian_text.dart; слова — business_tone.dart;
//  · «дословно …» — текст, даже если похоже на команду; «верни как было» —
//    отменить удаление или замену;
//  · «Деловой стиль» — ещё и вид письма: приветствие и прощание отдельной
//    строкой, абзацы, без второго приветствия и второй подписи.

import 'business_tone.dart';
import 'dictation_text.dart';
import 'russian_text.dart';
import 'spoken_people.dart';
import 'spoken_task.dart';

/// Что вокруг курсора в письме.
class DictationPlace {
  /// Текст строки до курсора и после него.
  final String before;
  final String after;

  /// Приветствие и подпись, которые стоят в письме.
  final String greeting;
  final String signature;

  /// Своего текста в письме ещё нет.
  final bool empty;

  const DictationPlace(
      {this.before = '', this.after = '', this.greeting = '', this.signature = '', this.empty = false});
}

/// Что сейчас диктуют.
enum DictationStep { to, subject, text }

/// Насколько распознаватель уверен во фразе.
enum Heard {
  /// Закончена и подтверждена.
  sure,

  /// Запись остановили, не дождавшись уточнения: удаления и замены по такой
  /// фразе не выполняются.
  partial,

  /// Связь оборвалась посреди фразы: получатели по ней тоже не добавляются.
  broken,
}

/// Что сделать экрану письма.
sealed class DictationCommand {
  const DictationCommand();
}

class SaidPeople extends DictationCommand {
  final String names;
  final bool copy;
  const SaidPeople(this.names, {this.copy = false});
}

class SaidSubject extends DictationCommand {
  final String text;
  const SaidSubject(this.text);
}

/// Перевести письмо на язык [lang]; [both] — оставить и исходный текст.
class SaidTranslate extends DictationCommand {
  final String lang;
  final bool both;
  const SaidTranslate(this.lang, {this.both = false});
}

class SaidStop extends DictationCommand {
  const SaidStop();
}

class DictationDoc {
  DictationDoc({
    required this.lang,
    this.before = '',
    this.business = false,
    this.letter = false,
    this.task = false,
    this.subjectOpen = false,
    this.step = DictationStep.text,
    this.greeting = '',
    this.signature = '',
  });

  final String lang;

  /// Текст перед курсором в том же абзаце, когда диктовка началась.
  final String before;

  bool business;

  /// Есть кому и тема (новое письмо); в быстром ответе — только текст.
  final bool letter;

  /// Задача одной строкой: срок и время цифрами, без точек ([SpokenTask]).
  final bool task;

  /// Темы ещё нет: «тема …» посреди речи — это тема, а не текст.
  bool subjectOpen;

  DictationStep step;

  /// Приветствие и подпись, которые уже стоят в письме.
  String greeting;
  String signature;

  final List<SpokenPart> _parts = [];

  /// С какого куска начиналась каждая фраза распознавателя.
  final List<int> _phrases = [];
  final List<(String, String)> _fixes = [];

  /// До удалений и замен — для «верни как было».
  final List<_Before> _history = [];

  /// Сказали одно слово «дословно»: следующая фраза — текст.
  bool _nextLiteral = false;
  Heard _heard = Heard.sure;

  /// Предложения, которым человек вернул сказанные слова.
  final Set<String> _asSaid = {};

  /// Что «Деловой стиль» поменял в словах: сказано → стоит в письме.
  List<({String said, String now})> get edits => [
        for (final e in _edits.entries)
          if (e.value != e.key) (said: e.key, now: e.value),
      ];
  final Map<String, String> _edits = {};

  /// Вернуть предложению сказанные слова.
  void keepSaid(String said) => _asSaid.add(said);

  bool get isEmpty => _parts.isEmpty;

  // ─── Фраза ─────────────────────────────────────────────────────────────

  /// Добавить распознанную фразу. Возвращает команды для экрана.
  List<DictationCommand> add(String phrase, {Heard heard = Heard.sure}) {
    _heard = heard;
    final out = _add(phrase);
    return heard == Heard.broken ? [...out.whereType<SaidSubject>()] : out;
  }

  List<DictationCommand> _add(String phrase) {
    final out = <DictationCommand>[];
    if (phrase.trim().isEmpty) return out;
    final exact = _exact.firstMatch(phrase.trim());
    if (exact != null || _nextLiteral) {
      final t = (exact == null ? phrase : exact.group(1) ?? '').trim();
      _nextLiteral = t.isEmpty;
      if (t.isEmpty) return out;
      if (letter && step == DictationStep.subject) {
        out.add(SaidSubject(t));
        subjectOpen = false;
        step = DictationStep.text;
        return out;
      }
      step = DictationStep.text;
      _phrases.add(_parts.length);
      final parts = lang == 'ru' ? RussianText.parts(DictationText.clean(t, lang)) : [SpokenPart(t, pause: true)];
      _parts.addAll(parts.map((p) => p..literal = true));
      return out;
    }
    if (letter && step == DictationStep.to) {
      // До разбора знаков: в адресе «точка» — не конец предложения.
      if (SpokenPeople.address(phrase) case final a?) return [SaidPeople(a)];
    }
    _phrases.add(_parts.length);
    if (lang == 'ru') {
      for (final p in RussianText.parts(DictationText.clean(phrase, lang))) {
        _take(p, out);
      }
    } else {
      _take(SpokenPart(phrase.trim(), pause: true), out);
    }
    return out;
  }

  /// Слова, с которых начинаются команды: пока фраза не закончена, в письмо
  /// их не пишем — только в полоску.
  static final _commandish = _r(r'^(?:(?:и|а|так) )?(?:кому|тем[аеу]|текст|содержание|копи[юяи]|получател|адресат|добавь|поставь|письмо (?:для|тема)'
      r'|отправь|переве|перевод|удали|сотри|стереть|убери|убрать|замени|исправь|поменяй|вместо|верни|восстанови|отмени|начн|дословно'
      r'|закончи|останови|стоп|конец диктовки|дальше|далее|следующий шаг|пропусти|subject|translate|verbatim)');

  /// Весь текст вместе с недоговорённой фразой (01.01.2027, владелец: «долго
  /// ждёшь результата»): слова встают в письмо, пока человек говорит, а
  /// законченная фраза их уточняет. Сам документ не меняется. null — это не
  /// текст письма: шаг «Кому» или «Тема», команда.
  String? preview(String partial) {
    final said = partial.trim();
    if (said.isEmpty || letter && step != DictationStep.text || _nextLiteral || _commandish.hasMatch(said)) return null;
    final d = DictationDoc(
      lang: lang,
      before: before,
      business: business,
      letter: letter,
      task: task,
      subjectOpen: subjectOpen,
      step: step,
      greeting: greeting,
      signature: signature,
    );
    d._parts.addAll([for (final p in _parts) p.copy()]);
    d._phrases.addAll(_phrases);
    d._fixes.addAll(_fixes);
    d._asSaid.addAll(_asSaid);
    // Разобранное раньше — общее; недоговорённое копиться не должно.
    if (_ready.length > 3000) _ready = {};
    if (_seen.length > 9000) _seen = {};
    d._ready = _ready;
    d._seen = _seen;
    return d.add(said, heard: Heard.partial).isEmpty && d.step == step ? d.text : null;
  }

  void _take(SpokenPart p, List<DictationCommand> out) {
    var t = p.text.replaceAll(RegExp(r'^[\s,;:—-]+|[\s,;:—-]+$'), '');
    if (t.isEmpty) {
      // Один знак: в шагах письма он ни к чему.
      if (step == DictationStep.text) _parts.add(p);
      return;
    }
    if (_command(t, p, out)) return;
    final hello = lang == 'ru' && RussianText.hello(t);
    if (letter && step != DictationStep.text) {
      // «To Anna White», «Betreff Lieferung»: слово — о шаге, не о человеке.
      final (who, about) = (_leadTo[lang], _leadSubject[lang]);
      if (about != null && about.hasMatch(t)) return _subject(t.replaceFirst(about, ''), out);
      if (who != null && step == DictationStep.to) t = t.replaceFirst(who, '');
    }
    final words = t.split(' ').length;
    switch (step) {
      case DictationStep.to
          when letter && !hello && (SpokenPeople.looksLike(t) || words <= 4 && !(lang == 'ru' && RussianText.predicate(t))):
        out.add(SaidPeople(t));
        return;
      case DictationStep.subject when letter && !hello && words <= 14:
        _subject(t, out);
        return;
      default:
        step = DictationStep.text;
    }
    // «Тестовое письмо тема проверка связи».
    final inner = letter && subjectOpen && lang == 'ru' ? _subjectInside.firstMatch(p.text) : null;
    if (inner != null) {
      _subject(inner.group(2)!, out);
      p.text = inner.group(1)!;
    }
    _parts.add(p);
  }

  void _subject(String s, List<DictationCommand> out) {
    var t = DictationText.format(s, lang: lang, business: business).trim();
    t = t.replaceFirst(RegExp(r'[.,;:]+$'), '');
    if (t.isNotEmpty) out.add(SaidSubject(t));
    subjectOpen = false;
    step = DictationStep.text;
  }

  // ─── Команды ───────────────────────────────────────────────────────────

  static RegExp _r(String s) => RegExp(s, caseSensitive: false, unicode: true);

  RegExp get _exact => lang == 'ru' ? _exactRu : _exactEn;
  static final _exactRu = _r(r'^дословно(?:[ ,:—-]+(.+))?$');
  static final _exactEn = _r(r'^verbatim(?:[ ,:—-]+(.+))?$');
  static final _restore = _r(
      r'^(?:(?:верни|восстанови)(?:те)?|вернуть)(?: (?:(?:вс[её] )?как было|удал[её]нное|удал[её]нный текст|обратно|назад))+$'
      r'|^отмени(?:ть|те)? (?:удаление|замену|последнюю команду)$');

  static final _subjectInside = _r(r'^(.*(?:сообщение|письмо)) тема (?:письма |сообщения )?((?:[^\s]+ ?){1,8})$');

  /// «Тема письма …» — всегда команда; просто «тема …» — пока темы нет и
  /// дальше не рассказ о теме («тема закрыта», «тема встречи»).
  static final _subjectFull = _r(
      r'^(?:(?:и|а|так|поставь(?:те)?|укажи(?:те)?|напиши(?:те)?|запиши(?:те)?) )*(?:в )?тем[аеу] (?:письма|сообщения)[ ,:—-]+(.+)$'
      r'|^(?:поставь(?:те)?|укажи(?:те)?|напиши(?:те)?|запиши(?:те)?) (?:в )?тем[аеу][ ,:—-]+(.+)$'
      r'|^тема *[:—-] *(.+)$');
  static final _subjectBare = _r(
      r'^тема,? (?!(?:закрыт|открыт|актуальн|важн|сложн|интересн|не |была|была|будет|уже|это|очень|встреч|совещани|разговор|доклад'
      r'|обсужден|семинар|вебинар|собрани|урок|лекци|диплом|проекта|для|с |про |о |об )[\p{L}]*)(.+)$');
  static final _to = _r(
      r'^(?:кому|получател[ьи]|адресаты?|добавь(?:те)? (?:получателя|адресата|в получатели)|письмо для|(?:отправь|напиши|создай)(?:те)? письмо)[ ,:—-]+(.+)$');

  /// Всё одной фразой: «кому Беловой Вере тема поставка текст насосы пришли».
  static final _atOnce = _r(r'^(?:(.{3,80}?),? )?тема(?: письма| сообщения)? (.{2,80}?)(?:,? текст(?: письма| сообщения)? (.+))?$');
  static final _toWord = _r(r'^(?:кому|получател[ьи]|письмо(?: для)?|(?:отправь|напиши|создай)(?:те)? письмо) ');
  static final _copy = _r(r'^(?:(?:поставь(?:те)?|добавь(?:те)?) )?(?:в )?копи[юяи](?: (?:для|письма))?[ ,:—-]+(.+)$');
  static final _translate = _r(
      r'^(?:переведи(?:те)?|перевести|перевод|сделай(?:те)? перевод)(?: (?:это|вс[её]|письмо|сообщение|текст|его))* на (\p{L}+)(?: язык)?(.*)$');
  static final _stepTo = _r(r'^(?:кому|получател[ьи])$');
  static final _stepSubject = _r(r'^тема(?: письма| сообщения)?$');
  static final _stepText = _r(r'^(?:текст(?: письма| сообщения)?|содержание)$');
  static final _next = _r(r'^(?:дальше|далее|следующий шаг|пропусти(?:ть)?)$');
  static final _stop = _r(r'^(?:закончи(?:ть)? диктовку|конец диктовки|останови(?:ть)? запись|стоп(?: диктовка)?)$');

  static const _drop = r'^(?:(?:удали|сотри|убери)(?:те)?|удалить|стереть|убрать) ';
  static final _dropWord = _r('$_drop(?:последнее слово)\$');
  static final _dropSentence = _r('$_drop(?:последнее предложение)\$');
  static final _dropPhrase = _r('$_drop(?:последнюю фразу)\$|^отмени(?:ть)?\$');
  static final _dropAll = _r('$_drop(?:вс[её]|весь текст|вс[её] письмо)\$|^начн(?:и|ём|ем) (?:с начала|сначала|заново)\$');
  static final _replace = _r(r'^(?:замени|исправь|поменяй)(?:те)? (?:слово )?(.+?) на (?:слово )?(.+)$');
  static final _instead = _r(r'^вместо (.+?) (?:напиши|поставь|запиши)(?:те)? (.+)$');

  /// Английский — самое нужное.
  static Map<String, RegExp> _lead(Map<String, String> words) =>
      {for (final e in words.entries) e.key: _r('^(?:${e.value})[ ,:-]+(?=\\S)')};

  /// «Кому» и «тема» перед именем и темой на других языках: в шагах письма.
  static final _leadTo = _lead(const {
    'en': '(?:send )?to|recipients?', 'de': 'an|empfänger', 'fr': 'à|destinataire', 'es': 'para|destinatario', //
    'it': 'a|destinatario', 'pt': 'para|destinatário', 'nl': 'aan', 'pl': 'do', 'cs': 'komu', 'sk': 'komu', //
    'da': 'til', 'nb': 'til', 'sv': 'till', 'ro': 'către',
  });
  static final _leadSubject = _lead(const {
    'en': 'subject(?: line)?', 'de': 'betreff', 'fr': 'objet', 'es': 'asunto', 'it': 'oggetto', 'pt': 'assunto', //
    'nl': 'onderwerp', 'pl': 'temat', 'cs': 'předmět', 'sk': 'predmet', 'da': 'emne', 'nb': 'emne', 'sv': 'ämne', //
    'ro': 'subiect',
  });
  static final _enSubject = _r(r'^subject(?: line)?[ ,:-]+(.+)$');
  static final _enTranslate = _r(r'^translate(?: (?:it|this|the letter|the email|everything))? (?:to|into) (\p{L}+)$');

  static const _langs = {
    'русск': 'ru', 'англ': 'en', 'немецк': 'de', 'француз': 'fr', 'испанск': 'es', 'итальянск': 'it', 'португал': 'pt', //
    'польск': 'pl', 'чешск': 'cs', 'словацк': 'sk', 'турецк': 'tr', 'китайск': 'zh', 'японск': 'ja', 'корейск': 'ko', //
    'арабск': 'ar', 'украинск': 'uk', 'белорус': 'be', 'голландск': 'nl', 'нидерланд': 'nl', 'шведск': 'sv', 'финск': 'fi', //
    'датск': 'da', 'норвежск': 'no', 'венгерск': 'hu', 'румынск': 'ro', 'болгарск': 'bg', 'греческ': 'el', 'иврит': 'he', //
    'хинди': 'hi', 'индонез': 'id', 'вьетнам': 'vi', 'тайск': 'th', 'эстонск': 'et', 'латышск': 'lv', 'литовск': 'lt', //
    'english': 'en', 'russian': 'ru', 'german': 'de', 'french': 'fr', 'spanish': 'es', 'italian': 'it', 'chinese': 'zh', //
    'turkish': 'tr', 'polish': 'pl', 'portuguese': 'pt', 'japanese': 'ja', 'korean': 'ko', 'arabic': 'ar',
  };

  static String? _langOf(String word) {
    final w = word.toLowerCase();
    return _langs.entries.where((e) => w.startsWith(e.key)).firstOrNull?.value;
  }

  bool _command(String t, SpokenPart p, List<DictationCommand> out) {
    if (lang == 'en') {
      if (letter && _enSubject.firstMatch(t) != null) {
        _subject(_enSubject.firstMatch(t)!.group(1)!, out);
        return true;
      }
      final to = letter ? _langOf(_enTranslate.firstMatch(t)?.group(1) ?? '') : null;
      if (to != null) out.add(SaidTranslate(to));
      return to != null;
    }
    if (lang != 'ru') return false;

    if (_stop.hasMatch(t)) {
      out.add(const SaidStop());
      return true;
    }
    // Отменять нечего — это слова письма («верните обратно»).
    if (_history.isNotEmpty && _restore.hasMatch(t)) return _edit(_undo, keep: false);
    if (_dropAll.hasMatch(t)) {
      return _edit(() {
        _parts.clear();
        _fixes.clear();
      });
    }
    if (_dropSentence.hasMatch(t)) {
      return _edit(() {
        final s = _sentences();
        if (s.isNotEmpty) _parts.removeRange(s.last.from, _parts.length);
      });
    }
    if (_dropPhrase.hasMatch(t)) {
      return _edit(() {
        // Последние в списке — сама команда и команды перед ней.
        while (_phrases.length > 1 && _phrases.last >= _parts.length) {
          _phrases.removeLast();
        }
        final at = _phrases.last.clamp(0, _parts.length);
        _parts.removeRange(at, _parts.length);
      });
    }
    if (_dropWord.hasMatch(t)) return _edit(_removeWord);
    final swap = _replace.firstMatch(t) ?? _instead.firstMatch(t);
    if (swap != null) {
      final (from, to) = (swap.group(1)!, swap.group(2)!);
      // Такого слова в тексте нет — это не команда, а текст письма.
      if (_whole(from).hasMatch(text)) return _edit(() => _fixes.add((from, to)));
    }
    if (!letter) return false;

    if (_translate.firstMatch(t) case final m?) {
      final tail = m.group(2)!.trim().toLowerCase();
      final both = RegExp('оба|остав|сохран').hasMatch(tail);
      final to = _langOf(m.group(1)!);
      if (to != null && (both || tail.isEmpty || tail == 'пожалуйста')) {
        out.add(SaidTranslate(to, both: both));
        return true;
      }
    }
    if (_atOnce.firstMatch(t) case final m?) {
      final who = (m.group(1) ?? '').replaceFirst(_toWord, '');
      final about = m.group(2)!;
      final rest = m.group(3) ?? '';
      // Без получателя или текста это просто «тема …» — ниже.
      if (who.isEmpty ? m.group(1) == null && rest.isNotEmpty && subjectOpen : SpokenPeople.looksLike(who)) {
        if (who.isNotEmpty) out.add(SaidPeople(who));
        _subject(about, out);
        if (rest.isNotEmpty) _take(SpokenPart(rest, end: p.end, brk: p.brk, pause: true), out);
        return true;
      }
    }
    if (_stepTo.hasMatch(t)) {
      step = DictationStep.to;
      return true;
    }
    if (_stepSubject.hasMatch(t)) {
      step = DictationStep.subject;
      return true;
    }
    if (_stepText.hasMatch(t)) {
      step = DictationStep.text;
      return true;
    }
    if (step != DictationStep.text && _next.hasMatch(t)) {
      step = DictationStep.values[step.index + 1];
      return true;
    }
    if (_to.firstMatch(t)?.group(1) case final n? when SpokenPeople.looksLike(n)) {
      out.add(SaidPeople(n));
      return true;
    }
    if (_copy.firstMatch(t)?.group(1) case final n? when SpokenPeople.looksLike(n)) {
      out.add(SaidPeople(n, copy: true));
      return true;
    }
    final full = _subjectFull.firstMatch(t);
    final bare = subjectOpen || step == DictationStep.subject ? _subjectBare.firstMatch(t)?.group(1) : null;
    final s = full?.group(1) ?? full?.group(2) ?? full?.group(3) ?? bare;
    if (s != null) {
      _subject(s, out);
      return true;
    }
    return false;
  }

  /// Удаление или замена: [change] можно отменить; недослушанная фраза ничего
  /// не меняет.
  bool _edit(void Function() change, {bool keep = true}) {
    if (_heard != Heard.sure) return true;
    if (!keep) {
      change();
      return true;
    }
    final was = _Before([for (final p in _parts) p.copy()], [..._phrases], [..._fixes]);
    change();
    _history.add(was
      ..partsAfter = _parts.length
      ..phrasesAfter = _phrases.length);
    return true;
  }

  /// Вернуть то, что было до последнего удаления или замены; сказанное после
  /// них остаётся.
  void _undo() {
    final was = _history.removeLast();
    final said = _parts.sublist(was.partsAfter.clamp(0, _parts.length));
    final shift = was.parts.length - was.partsAfter;
    final phrases = [for (final i in _phrases.skip(was.phrasesAfter)) i + shift];
    _parts
      ..clear()
      ..addAll(was.parts)
      ..addAll(said);
    _phrases
      ..clear()
      ..addAll(was.phrases)
      ..addAll(phrases);
    _fixes
      ..clear()
      ..addAll(was.fixes);
  }

  void _removeWord() {
    while (_parts.isNotEmpty) {
      final last = _parts.last;
      final cut = last.text.trimRight().lastIndexOf(' ');
      if (cut > 0) {
        last
          ..text = last.text.substring(0, cut)
          ..end = ''
          ..brk = '';
        return;
      }
      final had = last.text.isNotEmpty;
      _parts.removeLast();
      if (had) return;
    }
  }

  static RegExp _whole(String words) => RegExp(
      '(?<![\\p{L}\\p{N}-])${RegExp.escape(words.trim()).replaceAll(RegExp('[её]', caseSensitive: false), '[её]')}(?![\\p{L}\\p{N}-])',
      caseSensitive: false,
      unicode: true);

  // ─── Текст ─────────────────────────────────────────────────────────────

  /// Что стоит в письме сейчас: последнее предложение ещё не закончено.
  String get text => _render(closed: false);

  /// То же, когда запись закончена: последнее предложение закрыто знаком.
  String get finished => _render(closed: true);

  /// Задача: все фразы подряд, правки («замени … на …») — те же.
  String _taskLine() {
    var said = [
      for (final p in _parts) '${lang == 'ru' ? p.text : DictationText.clean(p.text, lang)}${p.end == '!' ? ' !' : ''}',
    ].join(' ');
    for (final (from, to) in _fixes) {
      said = said.replaceAllMapped(_whole(from), (m) => _sameCase(m.group(0)!, to));
    }
    final had = before.trim().isNotEmpty;
    final s = SpokenTask.line(said, lang: lang, after: had);
    return s.isEmpty || !had || before.endsWith(' ') ? s : ' $s';
  }

  String _render({required bool closed}) {
    if (task) return _taskLine();
    if (lang != 'ru') {
      final b = StringBuffer();
      for (final p in _parts) {
        b.write(DictationText.format(p.text, lang: lang, before: '$before$b'.split('\n').last, business: business));
      }
      return b.toString();
    }
    final list = _finish(_sentences(), closed: closed);
    if (list.isEmpty) return '';

    final prev = before.trimRight();
    final open = prev.isNotEmpty && !'.!?…'.contains(prev[prev.length - 1]);
    if (!open) {
      // Знак в начале: в пустом письме и после точки ставить его не к чему.
      final first = list.first..text = list.first.text.replaceFirst(RegExp(r'^[.,;:!?…\s]+'), '');
      if (first.text.isEmpty) first.end = '';
      if (first.text.isEmpty && first.brk.isEmpty) list.removeAt(0);
      if (list.isEmpty) return '';
    }
    final b = StringBuffer();
    for (var i = 0; i < list.length; i++) {
      final s = list[i];
      var t = s.text;
      if (i == 0) {
        t = open ? DictationText.continued(t, lang) : _upper(t);
      } else {
        t = _upper(t);
        final was = list[i - 1];
        final brk = was.brk.isNotEmpty ? '' : was.softBrk;
        b.write(was.brk.isNotEmpty ? '' : (brk.isEmpty ? ' ' : brk));
      }
      b.write('$t${s.end}${s.brk}');
    }
    final r = b.toString();
    if (r.isEmpty) return '';
    final glued = before.isEmpty || RegExp(r'[\s(«“„]$').hasMatch(before) || RegExp(r'^[.,;:!?…)»\n]').hasMatch(r);
    return glued ? r : ' $r';
  }

  static String _upper(String s) {
    // «10 документов», «mail.ru работает» — первая буква, а не первая буква
    // после числа.
    final m = RegExp(r'^[«(„“"\s]*\p{L}', unicode: true).firstMatch(s);
    if (m == null || RegExp(r'^[a-z][\w-]*[.@]').hasMatch(s)) return s;
    return s.replaceRange(m.end - 1, m.end, s[m.end - 1].toUpperCase());
  }

  /// Куски → предложения.
  List<_Sentence> _sentences() {
    final out = <_Sentence>[];
    for (var i = 0; i < _parts.length; i++) {
      final p = _parts[i];
      final last = out.lastOrNull;
      if (p.text.isEmpty) {
        if (last == null) {
          out.add(_Sentence('', from: i, end: p.end, brk: p.brk));
          continue;
        }
        if (p.end.isNotEmpty && last.end.isEmpty) last.end = p.end;
        if (p.brk.isNotEmpty) last.brk = p.brk;
        continue;
      }
      if (last != null && last.end.isEmpty && last.brk.isEmpty) {
        final left = last.text;
        final more = _once('j${p.pause}$left\n', p.text, () => RussianText.joined(left, p));
        if (more != null) {
          last
            ..text = '${last.text}${RegExp(r'^[,;:)»]').hasMatch(more) ? '' : ' '}$more'
            ..end = p.end
            ..brk = p.brk
            ..literal = last.literal || p.literal;
          continue;
        }
        last
          ..end = '.'
          ..auto = true;
      }
      out.add(_Sentence(p.text, from: i, end: p.end, brk: p.brk, literal: p.literal));
    }
    return out;
  }

  List<_Sentence> _finish(List<_Sentence> raw, {required bool closed}) {
    // Приветствие, «как дела», «с уважением», «спасибо за» — сами по себе.
    final list = <_Sentence>[];
    for (final s in raw) {
      var rest = s.text;
      if (list.isEmpty || list.last.end.isNotEmpty || list.last.brk.isNotEmpty) {
        final g = _once('g', rest, () => RussianText.greeting(rest));
        if (g != null && !(list.isEmpty && before.trim().isNotEmpty)) {
          list.add(_Sentence(g.who.isEmpty ? g.words : '${g.words}${g.words.isEmpty ? '' : ', '}${g.who}',
              from: s.from, literal: s.literal, kind: _Kind.hello, names: g.who));
          rest = g.rest;
          if (rest.isEmpty) {
            list.last
              ..end = s.end
              ..brk = s.brk
              ..auto = s.auto;
          } else {
            list.last
              ..end = '!'
              ..auto = true;
          }
          if (list.last.auto) list.last.end = '!';
        }
      }
      if (rest.isEmpty) {
        if (s.text.isEmpty) list.add(s);
        continue;
      }
      final pieces = _once('s', rest, () => RussianText.split(rest));
      for (var i = 0; i < pieces.length; i++) {
        final end = i == pieces.length - 1;
        list.add(_Sentence(pieces[i],
            from: s.from,
            end: end ? s.end : '.',
            brk: end ? s.brk : '',
            auto: !end || s.auto,
            literal: s.literal,
            kind: _once('b', pieces[i], () => RussianText.bye(pieces[i])) ? _Kind.bye : _Kind.plain));
      }
    }

    if (closed && list.isNotEmpty) {
      final last = list.last;
      if (last.end.isEmpty && last.brk.isEmpty && last.text.isNotEmpty && last.kind != _Kind.bye) {
        if (last.kind == _Kind.hello) {
          last
            ..end = '!'
            ..auto = true;
        } else if (!RegExp(r'[,;:—-]$').hasMatch(last.text) &&
            (last.text.split(' ').length > 2 || list.length > 1 || RussianText.predicate(last.text))) {
          last
            ..end = '.'
            ..auto = true;
        }
      }
    }

    _edits.clear();
    final out = <_Sentence>[];
    for (final s in list) {
      if (business && _known(s)) continue;
      if (s.text.isNotEmpty) {
        final open = s.end.isEmpty && s.brk.isEmpty;
        final from = out.isEmpty ? before : '';
        var t = _words(s.text, open: open, before: from, tone: false);
        if (business && !s.literal && !_asSaid.contains(t)) {
          t = _edits[t] = _words(s.text, open: open, before: from, tone: true);
        }
        for (final (from, to) in _fixes) {
          t = t.replaceAllMapped(_whole(from), (m) => _sameCase(m.group(0)!, to));
        }
        if (t.isEmpty) continue;
        s.text = t;
        if (s.auto && s.kind == _Kind.plain && _once('q', t, () => RussianText.question(t))) s.end = '?';
      }
      out.add(s);
    }
    // Прощание: «С уважением,» и имя — с новой строки.
    for (final s in out.where((s) => s.kind == _Kind.bye && business)) {
      final m = RegExp(r'^(с уважением|с наилучшими пожеланиями|с наилучшими),?\s+(.+)$', caseSensitive: false).firstMatch(s.text);
      if (m == null) continue;
      s.text = '${m.group(1)},\n${m.group(2)}';
      if (s.auto) s.end = '';
    }
    if (business) _paragraphs(out);
    return out;
  }

  /// Слова и запятые одного предложения. Письмо собирается заново после
  /// каждой фразы, а меняется в нём последнее предложение — остальные готовы.
  String _words(String s, {required bool open, required String before, required bool tone}) =>
      _ready[(s, open, before, tone)] ??= () {
        var t = s;
        if (tone) {
          t = BusinessTone.apply(open ? t : '$t.', lang, before: before);
          if (!open) t = t.substring(0, t.length - 1);
        }
        return DictationText.spacing(RussianText.commas(DictationText.spacing(t)));
      }();
  Map<(String, bool, String, bool), String> _ready = {};

  /// Разбор, который зависит только от слов: письмо собирается заново на
  /// каждое слово диктовки, а меняется в нём только конец.
  Map<String, Object?> _seen = {};
  T _once<T>(String what, String s, T Function() make) {
    final k = '$what$s';
    return (_seen.containsKey(k) ? _seen[k] : _seen[k] = make()) as T;
  }

  /// То же приветствие или прощание уже стоит в письме.
  bool _known(_Sentence s) {
    if (s.kind == _Kind.hello && s.from == 0 && before.trim().isEmpty && greeting.trim().isNotEmpty) {
      return s.names.isEmpty ||
          RussianText.words(s.names).any((w) =>
              RussianText.words(greeting).any((g) => SpokenPeople.stem(g) == SpokenPeople.stem(w)));
    }
    if (s.kind == _Kind.bye && RussianText.words(signature).join(' ').contains('уважением')) {
      final said = RussianText.words(s.text).skip(2);
      final have = RussianText.words(signature).toSet();
      return said.every(have.contains);
    }
    return false;
  }

  static final _ordinal = _r(r'^(?:во-первых|во-вторых|в-третьих|в-четв[её]ртых|в-пятых)(?![\p{L}-])');
  static final _newTopic = _r(
      r'^(?:что касается|по поводу|по вопросу|кроме того|также|второй вопрос|ещё один|отдельно'
      r'|относительно|дополнительно|теперь (?:о|об|по|про))(?![\p{L}-])');
  static final _lastWords = _r(
      r'^(?:заранее |спасибо|большое спасибо|благодар(?:ю|им)|жду |жд[её]м |буд(?:у|ем) (?:благодар|рад|ждать)'
      r'|если (?:есть|будут|появятся|возникнут) вопрос|при (?:возникновении )?вопрос)');

  void _paragraphs(List<_Sentence> list) {
    var count = 0;
    var length = before.length;
    for (var i = 0; i < list.length; i++) {
      final s = list[i];
      final prev = i > 0 ? list[i - 1] : null;
      if (prev != null && prev.brk.isEmpty) {
        final own = prev.kind == _Kind.hello ||
            s.kind == _Kind.bye ||
            _lastWords.hasMatch(s.text) && count > 0 ||
            _ordinal.hasMatch(s.text) ||
            _newTopic.hasMatch(s.text) && count > 1 ||
            count > 2 && length > 300;
        if (own) prev.softBrk = '\n\n';
      }
      if (prev != null && (prev.brk.isNotEmpty || prev.softBrk.isNotEmpty)) {
        count = 0;
        length = 0;
      }
      count++;
      length += s.text.length;
    }
  }

  static String _sameCase(String was, String now) {
    if (was.isEmpty || now.isEmpty) return now;
    final up = was[0] != was[0].toLowerCase();
    return up ? now[0].toUpperCase() + now.substring(1) : now;
  }

  // ─── Тема из текста ────────────────────────────────────────────────────

  static final _helloAny = _r(
      r'^(?:hello|hi|hey|dear|good (?:morning|afternoon|evening)|hallo|guten (?:tag|morgen|abend)|sehr geehrte|bonjour|hola|buenos'
      r'|ciao|buongiorno|ol[áa]|bom dia|cześć|dzień dobry|здравствуйте|привет|добр)');

  /// Тема, если её не назвали: первое содержательное предложение, до 60
  /// знаков; '' — не из чего.
  String subjectFromText() {
    final all = lang == 'ru'
        ? [
            for (final s in _finish(_sentences(), closed: true))
              if (s.kind == _Kind.plain) '${s.text}${s.end == '?' ? '?' : ''}',
          ]
        : finished.split(RegExp(r'(?<=[.!?。！？])\s+|\n+'));
    for (var t in all) {
      t = t.trim().replaceFirst(RegExp(r'[.,;:!…]+$'), '');
      if (_helloAny.hasMatch(t) || RegExp('^как .*дела', caseSensitive: false).hasMatch(t)) continue;
      t = t.replaceFirst(RegExp(r'^пожалуйста, ', caseSensitive: false), '').replaceAll(', пожалуйста,', '').replaceAll(', пожалуйста', '');
      final words = t.split(' ');
      if (t.length < 4 || words.length < 2 && all.length > 1) continue;
      if (t.length > 60) {
        // Законченная часть до запятой или целые слова.
        final comma = t.lastIndexOf(',', 60);
        t = t.substring(0, comma >= 20 ? comma : t.lastIndexOf(' ', 60).clamp(20, 60));
        t = t.replaceFirst(_r(r'(?:\s+(?:и|а|но|или|в|во|на|с|со|по|для|до|от|из|за|к|о|об|у|the|a|to|of|and|for|in|on))+$'), '');
      }
      return _upper(t.trim());
    }
    return '';
  }
}

/// Что было до удаления или замены и сколько осталось сразу после.
class _Before {
  _Before(this.parts, this.phrases, this.fixes);
  final List<SpokenPart> parts;
  final List<int> phrases;
  final List<(String, String)> fixes;
  int partsAfter = 0;
  int phrasesAfter = 0;
}

enum _Kind { plain, hello, bye }

class _Sentence {
  _Sentence(this.text,
      {required this.from,
      this.end = '',
      this.brk = '',
      this.auto = false,
      this.literal = false,
      this.kind = _Kind.plain,
      this.names = ''});

  String text;

  /// Номер куска, с которого предложение началось.
  final int from;
  String end;

  /// Сказанный перенос и абзац «делового» вида.
  String brk;
  String softBrk = '';

  /// Знак в конце — по правилам, а не сказанный.
  bool auto;
  bool literal;
  final _Kind kind;
  final String names;
}

// lib/services/speech/russian_text.dart
// Русская диктовка: где кончается предложение, где запятая и где вопрос
// (28.12.2026, замечание владельца: «не ставит знаки препинания»).
//
// Распознаватель Google часто отдаёт текст совсем без знаков, но начало
// предложения пишет с заглавной: «Договор готов Когда вы подпишете». Это
// главная подсказка. Вторая — пауза: распознаватель отдал фразу, и дальше
// снова подлежащее со сказуемым.
//
// Правила осторожные: лучше пропустить запятую, чем поставить лишнюю.
// Сказанный знак («точка», «запятая») важнее правила. Новое правило —
// только с тестом на обратный случай (test/unit/russian_text_test.dart).

import '../../core/utils/person_name_parts.dart' show GivenNames;
import 'business_tone.dart';

/// Кусок фразы: слова и знак после них.
class SpokenPart {
  SpokenPart(this.text, {this.end = '', this.brk = '', this.pause = false, this.literal = false});

  String text;

  /// Знак, который сказал человек или поставил распознаватель.
  String end;

  /// '\n' или '\n\n' после знака.
  String brk;

  /// С этого куска начинается фраза распознавателя (перед ним — пауза);
  /// иначе перед ним — заглавная буква посреди фразы или знак.
  final bool pause;

  /// Сказано «дословно …»: не команда, и «деловой стиль» слов не меняет.
  bool literal;

  SpokenPart copy() => SpokenPart(text, end: end, brk: brk, pause: pause, literal: literal);
}

abstract final class RussianText {
  // ─── Слова ─────────────────────────────────────────────────────────────

  static final _word = RegExp(r'[\p{L}\p{N}*-]+', unicode: true);

  static List<String> words(String s) => [for (final m in _word.allMatches(s)) m.group(0)!.toLowerCase()];

  /// С них начинают предложение, а имени так не пишут: заглавная посреди
  /// фразы у такого слова — новое предложение.
  static const _starters = {
    'я', 'мы', 'вы', 'ты', 'он', 'она', 'оно', 'они', 'это', 'этот', 'эта', 'эти', 'все', 'всё', 'всем', 'мне', 'нам', //
    'у', 'в', 'во', 'на', 'с', 'со', 'по', 'для', 'до', 'после', 'при', 'из', 'от', 'за', 'к', 'о', 'об', 'без', 'через', //
    'а', 'и', 'но', 'или', 'если', 'когда', 'чтобы', 'хотя', 'однако', 'поэтому', 'также', 'тоже', 'кроме', 'затем', //
    'потом', 'сначала', 'сейчас', 'сегодня', 'завтра', 'вчера', 'послезавтра', 'скоро', 'утром', 'вечером', 'днём', //
    'что', 'как', 'какой', 'какая', 'какое', 'какие', 'какого', 'какую', 'каким', 'где', 'куда', 'откуда', 'почему', //
    'зачем', 'сколько', 'кто', 'кому', 'чей', 'чья', 'чьи', 'неужели', 'разве', 'не', 'ни', 'нет', 'да', 'есть', //
    'нужно', 'надо', 'необходимо', 'можно', 'нельзя', 'возможно', 'важно', 'срочно', 'пожалуйста', 'спасибо', //
    'просьба', 'прошу', 'просим', 'жду', 'ждём', 'ждем', 'буду', 'будем', 'могу', 'можем', 'хочу', 'хотим', 'пора', //
    'здравствуйте', 'здравствуй', 'привет', 'добрый', 'доброе', 'доброго', 'уважаемый', 'уважаемая', 'уважаемые', //
    'коллеги', 'во-первых', 'во-вторых', 'в-третьих', 'кстати', 'например', 'наверное', 'конечно', 'заранее', //
    'документы', 'договор', 'смета', 'отчёт', 'отчет', 'акт', 'счёт', 'счет', 'письмо', 'срок', 'сроки', 'встреча', //
    'совещание', 'тема', 'текст', 'получатель', 'получатели', 'копия', 'копию', 'перевод', 'отмени', 'сотри', 'замени', //
    'нихрена', 'нифига', 'нахрена', 'нафига', 'блин', 'ну', 'так', 'там', 'тут', 'здесь', 'теперь', 'уже', 'ещё', 'еще', //
    'только', 'просто', 'опять', 'снова', 'давайте', 'давай', 'пусть', 'вот', 'вообще', 'короче', 'извините', 'прости', //
  };

  /// Незаконченное: после таких слов предложение не кончается.
  static const _open = {
    'в', 'во', 'на', 'с', 'со', 'по', 'для', 'до', 'после', 'при', 'из', 'от', 'за', 'к', 'ко', 'о', 'об', 'без', 'у', //
    'через', 'между', 'над', 'под', 'про', 'перед', 'около', 'и', 'а', 'но', 'или', 'что', 'чтобы', 'как', 'если', //
    'когда', 'где', 'который', 'которая', 'которое', 'которые', 'не', 'ни', 'очень', 'прошу', 'просим', 'мой', 'моя', //
    'наш', 'наша', 'наши', 'ваш', 'ваша', 'ваши', 'этот', 'эта', 'эти', 'весь', 'вся', 'самый', 'более', 'менее', //
    'нужно', 'надо', 'необходимо', 'можно', 'нельзя', 'пожалуйста', 'потому', 'поскольку', 'также', 'даже', 'только', //
    'уважаемый', 'уважаемая', 'уважаемые', 'номер', 'будет', 'будут', 'я', 'мы', 'вы', 'ты', 'он', 'она', 'они',
  };

  /// Продолжают предложение, даже если распознаватель начал с них фразу.
  static const _joiners = {
    'и', 'или', 'либо', 'а', 'но', 'что', 'чтобы', 'чтоб', 'потому', 'поскольку', 'чем', 'который', 'которая', 'которое', //
    'которые', 'которого', 'которой', 'которому', 'которую', 'которым', 'которых', 'которыми', 'котором', 'зато',
  };

  // ─── Сказуемое ─────────────────────────────────────────────────────────

  static final _past = RegExp(r'(?:[аяиеыуоё]л(?:а|о|и)?(?:с[ья])?|ш[её]л|шл[аои]|мог|н[её]с)$', unicode: true);
  static final _present = RegExp(
      r'(?:[ая]ю(?:сь)?'
      r'|[аяуюео](?:ет|ешь|ем|ете|ют)(?:ся|сь)?'
      r'|(?:дут|гут|жут|дет|жет|нут|дем|жем|дём|жём|сём|вём|дете|жете|нем|нём|чит|сит|сим|дит|дим|вит|вим|тит|тим|рит|рим|лит'
      r'|лим|дят|вят|тят|сят|рят|лят|нят|чат|жат|оит|оят|жит|шит|нит|пит|зит)(?:ся|сь)?'
      r'|(?:и|й|ь|ё)те(?:сь)?'
      r'|(?:[аяеиуоы]ть|помочь|йти|(?:ве|не)сти|зти)(?:ся|сь)?)$',
      unicode: true);

  static const _verbs = {
    'нет', 'есть', 'можно', 'нельзя', 'нужно', 'надо', 'необходимо', 'нужен', 'нужна', 'нужны', 'готов', 'готова', //
    'готово', 'готовы', 'согласен', 'согласна', 'согласны', 'должен', 'должна', 'должно', 'должны', 'рад', 'рада', //
    'рады', 'прав', 'правы', 'пора', 'жаль', 'важно', 'важен', 'важна', 'важны', 'возможно', 'прошу', 'отправлю', 'направлю', 'пришлю', 'жду', //
    'могу', 'хочу', 'буду', 'сделаю', 'проверю', 'напишу', 'позвоню', 'сообщу', 'посмотрю', 'подготовлю', 'приеду', //
    'приду', 'надеюсь', 'благодарю', 'перезвоню', 'уточню', 'передам', 'дам', 'закрыт', 'закрыта', 'открыт', 'открыта', //
    'принят', 'принята', 'занят', 'занята', 'подписан', 'подписана', 'отправлен', 'отправлена', 'согласован', //
    'согласована', 'оплачен', 'оплачена', 'утверждён', 'утвержден', 'утверждена', 'выполнен', 'выполнена', 'сделан', //
    'сделана', 'получен', 'получена', 'решён', 'решен', 'решена', 'назначен', 'назначена', 'перенесён', 'перенесен', //
    'перенесена', 'свободен', 'свободна', 'уверен', 'уверена', 'известно', 'понятно', 'ясно', 'касается', 'идёт', 'ждёт', //
    'придёт', 'начнём', 'возьму', 'найду', 'внесу', 'несу', 'везу', 'еду', 'иду',
  };

  static final _shortPassive = RegExp(r'(?:[аяе]н[оы]|[ая]т[оы])$', unicode: true);

  static const _notVerbs = {
    'опять', 'память', 'печать', 'сеть', 'кровать', 'путь', 'суть', 'мать', 'пять', 'десять', 'девять', 'хоть', 'чуть', //
    'гладь', 'или', 'ели', 'мало', 'около', 'начало', 'дело', 'тело', 'недели', 'неделя', 'цели', 'модели', 'детали', //
    'роли', 'доли', 'воли', 'голова', 'голо', 'этим', 'своим', 'третьим', 'кредит', 'аудит', 'бюджет', 'сюжет', 'прием', //
    'приём', 'заем', 'объем', 'чат', 'ответе', 'сайте', 'кредите', 'лимите', 'визите', 'аудите', 'рано', 'страны', //
    'стены', 'цены', 'планы', 'экраны', 'смены', 'замены', 'члены', 'обмены', 'размены', 'времена', 'даты', 'дата', //
    'зарплаты', 'затраты', 'платы', 'результаты', 'форматы', 'аппараты', 'мандаты', 'утраты', 'карты', 'если', 'совсем', //
    'зачем', 'затем', 'всем', 'вообщем', 'лет', 'свет', 'цвет', 'макет', 'совет', 'пакет', 'буфет', 'билет', 'отсутствии', //
    'совещании', 'станции', 'депозит', 'транзит', 'реквизит', 'магнит', 'гранит', 'сопит', //
    'часть', 'область', 'ряд', 'наряд', 'взгляд', 'подряд', 'доклад', 'склад', 'полгода', 'села',
  };

  /// Слово — глагол или другое сказуемое.
  static bool verb(String w) {
    final l = w.toLowerCase();
    if (_verbs.contains(l)) return true;
    if (l.length < 4 || _notVerbs.contains(l) || BusinessTone.isNoun(l)) return false;
    return _past.hasMatch(l) || _present.hasMatch(l) || _shortPassive.hasMatch(l) || BusinessTone.isRequest(l);
  }

  static int _verbCount(List<String> w) => w.where(verb).length;

  static bool predicate(String s) => words(s).any(verb);

  // ─── Имена ─────────────────────────────────────────────────────────────

  static final _surname = RegExp(
      r'(?:ов|ев|ёв|ин|ын)(?:а|у|ой|ым|е)?$|(?:ск|цк)(?:ий|ому|ого|ая|ой|им)$|(?:енко|чук|дзе|швили)(?:у|а)?$',
      unicode: true);
  static final _patronymic = RegExp(r'(?:вич(?:а|у|ем)?|(?:вн|ичн)(?:а|е|у|ы|ой))$', unicode: true);
  static final _capital = RegExp(r'^\p{Lu}', unicode: true);

  /// Имя, отчество или фамилия, в том числе в другом падеже.
  static bool name(String w) {
    final l = w.toLowerCase();
    if (_starters.contains(l) || l.length < 3) return false;
    if (_patronymic.hasMatch(l) || given(l)) return true;
    return _capital.hasMatch(w) && l.length > 4 && _surname.hasMatch(l) && !verb(l);
  }

  /// Частое имя: «Андрею» → «Андрей», «Марии» → «Мария», «Саше» → «Саша».
  static bool given(String w) =>
      nominatives(w.toLowerCase().replaceAll('ё', 'е')).any((n) => GivenNames.known(n) || fullNames.containsKey(n)) &&
      !(_common.contains(w) || _common.contains(w.toLowerCase()) && !_capital.hasMatch(w));

  /// Обычные слова, если не с заглавной.
  static const _common = {'света', 'свету', 'свете', 'слава', 'славу', 'славе', 'рома', 'ира', 'дима', 'надю'};

  /// Краткое имя → полные.
  static const fullNames = {
    'саша': ['александр', 'александра'], 'маша': ['мария'], 'даша': ['дарья'], 'паша': ['павел'], 'миша': ['михаил'], //
    'гриша': ['григорий'], 'леша': ['алексей'], 'алеша': ['алексей'], 'женя': ['евгений', 'евгения'], 'ваня': ['иван'], //
    'таня': ['татьяна'], 'аня': ['анна'], 'катя': ['екатерина'], 'настя': ['анастасия'], 'оля': ['ольга'], //
    'юля': ['юлия'], 'коля': ['николай'], 'толя': ['анатолий'], 'вова': ['владимир'], 'володя': ['владимир'], //
    'дима': ['дмитрий'], 'лена': ['елена'], 'наташа': ['наталья', 'наталия'], 'света': ['светлана'], //
    'сережа': ['сергей'], 'костя': ['константин'], 'петя': ['петр'], 'витя': ['виктор'], 'вика': ['виктория'], //
    'ира': ['ирина'], 'галя': ['галина'], 'рома': ['роман'], 'юра': ['юрий'], 'ксюша': ['ксения', 'оксана'], //
    'слава': ['вячеслав', 'владислав', 'ярослав'], 'стас': ['станислав'], 'макс': ['максим'], 'лиза': ['елизавета'], //
    'надя': ['надежда'], 'люда': ['людмила'], 'рита': ['маргарита'], 'соня': ['софья', 'софия'], 'лида': ['лидия'], //
    'боря': ['борис'], 'федя': ['федор'], 'влад': ['владислав', 'владимир'], 'гена': ['геннадий'], //
    'валя': ['валентина', 'валентин'],
  };

  static Iterable<String> nominatives(String w) sync* {
    yield w;
    const odd = {'павлу': 'павел', 'павла': 'павел', 'льву': 'лев', 'льва': 'лев', 'петру': 'петр', 'петра': 'петр'};
    if (odd[w] case final o?) yield o;
    if (w.length < 4) return;
    final s = w.substring(0, w.length - 1);
    switch (w[w.length - 1]) {
      case 'у' || 'а':
        yield s;
        yield '$sа';
      case 'ю' || 'я':
        yield '$sй';
        yield '$sь';
        yield '$sя';
      case 'е' || 'ы':
        yield '$sа';
        yield '$sя';
      case 'и':
        yield '$sа';
        yield '$sя';
        yield '$sь';
    }
  }

  // ─── Куски фразы ───────────────────────────────────────────────────────

  static final _tokens = RegExp(r'(?:[^\n.!?…]|[.!?…](?=[^\s.!?…]))+|[.!?…]+|\n+');
  static final _innerCapital = RegExp(r'(?<=[\p{Ll}\p{N}*»)]) +(?=\p{Lu}\p{Ll}*(?![\p{L}]))', unicode: true);

  /// Фраза (уже без «э-э», «точка» заменена знаком) → куски по знакам и по
  /// заглавным буквам.
  static List<SpokenPart> parts(String s) {
    final out = <SpokenPart>[];
    for (final m in _tokens.allMatches(s)) {
      final t = m.group(0)!;
      if (t.startsWith('\n')) {
        if (out.isEmpty) out.add(SpokenPart('', pause: true));
        out.last.brk = t.length > 1 ? '\n\n' : '\n';
      } else if ('.!?…'.contains(t[0]) && RegExp(r'^[.!?…]+$').hasMatch(t)) {
        if (out.isEmpty) out.add(SpokenPart('', pause: true));
        out.last.end = t[0];
      } else if (t.trim().isNotEmpty) {
        var from = 0;
        for (final c in _innerCapital.allMatches(t)) {
          final left = words(t.substring(from, c.start));
          final next = words(t.substring(c.end)).first;
          if (left.isEmpty || _open.contains(left.last)) continue;
          if (!_starts(next) && !_polite(t.substring(from, c.start), t.substring(c.end))) continue;
          out.add(SpokenPart(t.substring(from, c.start).trim(), pause: out.isEmpty));
          from = c.end;
        }
        out.add(SpokenPart(t.substring(from).trim(), pause: out.isEmpty));
      }
    }
    return out;
  }

  /// «Вам нужно», «Ваш ответ важен» — новое предложение, а «направлю Вам акт» —
  /// вежливая заглавная посреди него.
  static bool _polite(String left, String right) {
    final r = words(right);
    if (!const {'вам', 'вас', 'ваш', 'ваша', 'ваше', 'ваши'}.contains(r.first)) return false;
    final l = words(left);
    return predicate(left) && !verb(l.last) && r.skip(1).take(4).any(verb);
  }

  static bool _starts(String w) => _starters.contains(w) || (verb(w) && !given(w));

  /// Продолжает ли [next] предложение [left]. Текст — уже со строчной, если
  /// продолжает и это не имя; null — новое предложение.
  static String? joined(String left, SpokenPart next) {
    final l = words(left);
    final r = words(next.text);
    if (l.isEmpty || r.isEmpty || RegExp(r'^[,;:—)»]').hasMatch(next.text)) return next.text;
    final first = _word.firstMatch(next.text)!.group(0)!;
    String lower() {
      // «Отправил в» — пауза — «Казань»: после предлога может быть название.
      final keep = first.length > 1 && first == first.toUpperCase() ||
          !_starters.contains(first.toLowerCase()) &&
              (name(first) || RegExp(r'^[A-Za-z]').hasMatch(first) || _prepositions.contains(l.last));
      return keep ? next.text : next.text.replaceFirst(first, first.toLowerCase());
    }

    if (_joiners.contains(r.first)) {
      // Длинное предложение на «а» и «но» не тянем.
      return (r.first == 'а' || r.first == 'но') && l.length > 14 ? null : lower();
    }
    if (!next.pause) return null;
    if (_open.contains(l.last)) return lower();
    if (_closeStart.hasMatch(next.text)) return _beforeClosing.contains(l.last) ? lower() : null;
    if (_aside.contains(r.first)) return null;
    // «Сообщите» — пауза — «когда будет готово».
    if (_askWords.contains(r.first) && _askedEnd.hasMatch(left)) return lower();
    // Одно «пока» — прощание, «спасибо» — отдельно.
    if (r.length == 1) return r.first == 'пока' ? null : lower();
    if (!predicate(next.text)) {
      // «Прошу направить» — «акт сверки», «встреча завтра» — «в Москве»,
      // «направляю акт» — «сверки за март»; иначе после паузы — своё
      // предложение: «Отчёт во вложении».
      return verb(l.last) || l.length == 1 || _prepositions.contains(r.first) || r.first.length > 4 && _ofWhat.hasMatch(r.first) || _adds(r)
          ? lower()
          : null;
    }
    if (_adds(r)) return lower();
    if (predicate(left)) return null;
    // Слева — без сказуемого: «смета на январь» — «готова», но «тестовое
    // письмо» — «почему вы не ответили», «встреча завтра» — «буду в десять».
    if (_askWords.contains(r.first) || _capital.hasMatch(first) && _strong.contains(r.first)) return null;
    if (verb(r.first)) return _ownVerb.hasMatch(r.first) || BusinessTone.isRequest(r.first) ? null : lower();
    return l.length > 2 ? null : lower();
  }

  /// «…, если вам удобно», «…, хотя сроки прежние» — без главной части.
  static bool _adds(List<String> r) =>
      (r.first == 'если' || r.first == 'хотя') && r.length <= 6 && _verbCount(r) <= 1 && !BusinessTone.isRequest(r.last);

  static final _ofWhat = RegExp(r'(?:ого|его|ых|их|ости|ения|ания|ции|верки|авки|ровки)$', unicode: true);
  static final _ownVerb = RegExp(r'(?:ю|у|ем|им|ём|те)(?:сь)?$', unicode: true);

  static const _aside = {'блин', 'кстати', 'короче', 'итак', 'здравствуйте', 'привет'};
  static const _askWords = {
    'когда', 'где', 'куда', 'откуда', 'почему', 'зачем', 'сколько', 'как', 'какой', 'какая', 'какое', 'какие', 'каким', 'какую', //
    'кто', 'кому', 'чей', 'чья', 'можно', 'нужно', 'будет', 'есть',
  };
  static const _strong = {
    'я', 'мы', 'вы', 'ты', 'он', 'она', 'они', 'это', 'почему', 'зачем', 'какого', 'какой', 'какая', 'какое', 'какие', 'сколько', //
    'когда', 'где', 'кто', 'как', 'если', 'нужно', 'надо', 'необходимо', 'можно', 'пожалуйста', 'кроме', 'также', 'поэтому', 'нет', 'да',
  };
  static final _closeStart = RegExp(
      r'^(?:заранее |спасибо|большое спасибо|благодар(?:ю|им)|жду |жд[её]м |прош[уы] |просим |просьба |с уважением|с наилучшими)',
      caseSensitive: false);

  static const _prepositions = {
    'в', 'во', 'на', 'с', 'со', 'по', 'для', 'до', 'при', 'из', 'от', 'за', 'к', 'ко', 'о', 'об', 'без', 'у', 'через', 'про',
  };

  // ─── Обороты, после которых всегда новое предложение ───────────────────

  static final _hello = RegExp(
      r'^(?:(?:здравствуйте|здравствуй|привет|приветствую(?: вас)?|добр(?:ый|ое|ого) (?:день|вечер|утро|дня|вечера|утра|времени суток))(?![\p{L}-])'
      r'|(?=уважаем(?:ый|ая|ые) ))',
      caseSensitive: false,
      unicode: true);
  static final _helloWho = RegExp(
      r'^(?:уважаем(?:ый|ая|ые) )?(?:коллеги|друзья|господа|партн[её]ры)(?![\p{L}-])',
      caseSensitive: false,
      unicode: true);

  static final _helloLast = RegExp(
      r'^((?:уважаем(?:ый|ая|ые) )?\p{L}+(?: \p{L}+)?),? (здравствуйте|добр(?:ый|ое|ого) (?:день|вечер|утро|дня))(?![\p{L}-])',
      caseSensitive: false,
      unicode: true);

  static bool hello(String s) => _hello.hasMatch(s.trim()) || greeting(s.trim()) != null;

  /// Приветствие в начале предложения: (само приветствие, к кому, остальное);
  /// null — его нет или дальше сказано «запятая».
  static ({String words, String who, String rest})? greeting(String s) {
    // «Коллеги добрый день», «Анна Петровна здравствуйте».
    final back = _helloLast.firstMatch(s);
    if (back != null) {
      final who = back.group(1)!;
      if (_helloWho.hasMatch(who) || who.split(' ').every(name)) {
        final rest = s.substring(back.end).trimLeft();
        if (!rest.startsWith(RegExp(r'[,:;—-]'))) return (words: who, who: back.group(2)!.toLowerCase(), rest: rest);
      }
    }
    final m = _hello.firstMatch(s);
    if (m == null) return null;
    var rest = s.substring(m.end).trimLeft();
    if (rest.startsWith(RegExp(r'[,:;—-]'))) return null;
    var who = '';
    if (_helloWho.firstMatch(rest) case final w?) {
      who = w.group(0)!;
      rest = rest.substring(who.length).trimLeft();
    } else {
      final title = RegExp(r'^уважаем(?:ый|ая) ', caseSensitive: false).firstMatch(rest)?.group(0) ?? '';
      var tail = rest.substring(title.length);
      final names = <String>[];
      while (names.length < 3) {
        final w = RegExp(r'^\p{L}[\p{L}-]*', unicode: true).firstMatch(tail)?.group(0);
        // «Привет от Анны», «Здравствуйте, Анна отправила»: имя — подлежащее.
        if (w == null || !name(w)) break;
        names.add(w[0].toUpperCase() + w.substring(1));
        tail = tail.substring(w.length);
        if (!tail.startsWith(' ')) break;
        tail = tail.trimLeft();
      }
      if (title.isNotEmpty && names.isEmpty) return null;
      if (names.isNotEmpty) {
        who = '$title${names.join(' ')}';
        rest = tail.trimLeft();
      }
    }
    if (rest.startsWith(RegExp(r'[,:;—-]'))) return null;
    // «Привет Анне передайте», «добрый день у нас»: с предлогом — не обращение.
    return (words: m.group(0)!, who: who, rest: rest);
  }

  static final _howAreYou = RegExp(
      r'^как (?:(?:у (?:вас|тебя)|ваши|твои) )?дела(?![\p{L}-])(?! (?:с|со|у|на|в|по|обстоят|идут)(?![\p{L}-]))',
      caseSensitive: false,
      unicode: true);

  static final _bye = RegExp(
      r'(?:^| )(с уважением|с наилучшими пожеланиями|с наилучшими)(?=$|,| \p{Lu})',
      caseSensitive: true,
      unicode: true);
  static final _byeStart = RegExp(r'^(?:с уважением|с наилучшими)', caseSensitive: false, unicode: true);

  static bool bye(String s) => _byeStart.hasMatch(s);

  static final _closing = RegExp(
      r' (?=(?:заранее (?:спасибо|благодар\p{L}+)|большое спасибо|спасибо(?: за|$)|благодар(?:ю|им) |жду (?:ответ|ваш|обратн)|ждём |ждем |прош[уы] |просим |просьба )(?!$))',
      caseSensitive: false,
      unicode: true);
  static const _beforeClosing = {'и', 'не', 'я', 'мы', 'очень', 'вас', 'убедительно', 'также', 'что', 'но', 'а', 'ещё', 'еще', 'большое', 'заранее', 'огромное'};

  /// Разделить предложение там, где новое начинается и без подсказок
  /// распознавателя: «как дела», «с уважением», «спасибо за», «прошу».
  static List<String> split(String s) {
    final how = _howAreYou.firstMatch(s);
    if (how != null && how.end < s.length && !s.substring(how.end).startsWith(',')) {
      return [how.group(0)!, ...split(s.substring(how.end).trim())];
    }
    final end = _bye.firstMatch(s);
    if (end != null && end.start > 0) return [...split(s.substring(0, end.start).trim()), s.substring(end.start).trim()];
    for (final m in _closing.allMatches(s)) {
      final left = s.substring(0, m.start);
      final w = words(left);
      if (w.isEmpty || left.endsWith(',') || _beforeClosing.contains(w.last) || !predicate(left)) continue;
      return [left, ...split(s.substring(m.end))];
    }
    return [s];
  }

  // ─── Запятые ───────────────────────────────────────────────────────────

  static const _noComma = {'и', 'а', 'но', 'или', 'что', 'чтобы', 'если', 'не', 'только', 'даже', 'лишь', 'именно', 'как', 'то', 'да', 'ведь', 'же'};

  static const _that = {
    'я', 'мы', 'вы', 'ты', 'он', 'она', 'они', 'это', 'за', 'на', 'во', 'про', 'ни', 'не', 'почти', 'разве', 'пока', 'только', 'лишь', //
    'вряд', 'при', 'для', 'ну', 'и', 'а', 'но', 'или', 'потому', 'так', 'с', 'к', 'в', 'через', 'вот',
  };

  static const _letterA = {'категория', 'категории', 'литера', 'литер', 'корпус', 'класс', 'класса', 'блок', 'буква', 'группа', 'группы', 'подъезд', 'пункт'};

  static const _askVerbs = '(?:сообщите|скажите|подскажите|уточните|напишите|знаю|знаете|знаем|понимаю|понимаете|узнать|узнайте'
      '|расскажите|объясните|посмотрите|проверьте|спросите|помните|неясно|непонятно|интересно|интересует|уточнить|сказать|понять'
      '|сообщить|скажи|подскажи|сообщи|уточни|напиши|узнай|посмотри|проверь)';
  static final _asked = RegExp(
      '(?<![\\p{L}-])($_askVerbs(?: мне| нам)?)'
      r' (?=(?:когда|где|куда|откуда|почему|зачем|сколько|как|какой|какая|какое|какие|каким|какую|кто|кому|чей|чья|есть ли|можно ли'
      r'|нужно ли|будет ли)(?![\p{L}-])(?! (?:можно|следует|обычно|всегда|есть|только|раз)(?![\p{L}-])))',
      caseSensitive: false,
      unicode: true);

  static const _intro = 'пожалуйста|к сожалению|к счастью|кстати|наверное|наверно|на мой взгляд|по моему мнению|скорее всего'
      '|безусловно|например|разумеется|конечно(?! же)';
  static const _introStart = 'кроме того|во-первых|во-вторых|в-третьих|таким образом|итак|более того|к слову|как правило';

  static RegExp _before(String w) =>
      RegExp(' +(?=(?:$w)(?![\\p{L}\\p{N}-])(?= *[\\p{L}\\p{N}«(]))', caseSensitive: false, unicode: true);

  static final _askedEnd = RegExp('(?<![\\p{L}-])$_askVerbs(?: мне| нам)?\$', caseSensitive: false, unicode: true);
  static final _clauseFirst = RegExp(
      r'^((?:если|когда|кому|кто|как только|чтобы) [^,;:]+?) (?=(?:то|пожалуйста|\p{L}{3,}(?:ите|йте|ьте)(?:сь)?)(?![\p{L}-]))',
      caseSensitive: false,
      unicode: true);
  static final _none = RegExp(r'^([^,;:]+) (\p{L}+(?:ий|ов|ей|ок|ем) нет|спасибо)$', caseSensitive: false, unicode: true);

  static final _but = _before('но|однако|зато|чтобы|чтоб|поскольку|поэтому|потому что|хотя(?! бы)|если|ибо|так что');
  static final _since = _before('так как');
  static final _and = _before(r'а(?! \p{N})');
  static final _what = _before('что');
  static final _which = _before(
      '(?:(?:в|на|с|со|о|об|к|по|за|из|от|для|при|у|до|под|над|через|после|без) )?котор(?:ый|ая|ое|ые|ого|ой|ому|ую|ым|ых|ыми|ом)');

  static String commas(String s) {
    String put(String s, RegExp at, Set<String> notAfter) => s.replaceAllMapped(at, (m) {
          final left = s.substring(0, m.start);
          if (left.isEmpty || ',;:—–-('.contains(left[left.length - 1])) return m.group(0)!;
          final w = words(left);
          return w.isEmpty || notAfter.contains(w.last) ? m.group(0)! : ', ';
        });

    s = put(s, _but, _noComma);
    s = put(s, _since, {..._noComma, 'сделайте', 'сделать', 'сделай', 'всё', 'все', 'делайте', 'делать'});
    s = put(s, _and, {..._letterA, 'и'});
    s = put(s, _what, _that);
    s = put(s, _which, {..._noComma, ..._prepositions});
    s = s.replaceAllMapped(_asked, (m) => '${m.group(1)}, ');
    // «Если есть вопросы — пишите», «кому нужны документы — напишите».
    s = s.replaceFirstMapped(_clauseFirst, (m) => predicate(m.group(1)!) ? '${m.group(1)}, ' : m.group(0)!);
    // «Смету посмотрел — замечаний нет», «документы получил — спасибо».
    s = s.replaceFirstMapped(_none, (m) {
      final w = words(m.group(1)!);
      return predicate(m.group(1)!) && !_open.contains(w.last) ? '${m.group(1)}, ${m.group(2)}' : m.group(0)!;
    });
    s = _introduce(s);
    s = s.replaceFirstMapped(
        RegExp(
            r'^(да|нет) (?=(?:я|мы|вы|это|не|конечно|вс[её]|можно|хорошо|договорились|соглас(?:ен|на|ны)|спасибо|получил\p{L}*)(?![\p{L}-]))',
            caseSensitive: false,
            unicode: true),
        (m) => '${m.group(1)}, ');
    if (RegExp(r'^спасибо (?!за |вам|тебе|всем|большое|огромное|что|и |ещё|еще)', caseSensitive: false).hasMatch(s) &&
        predicate(s.substring(8))) {
      s = s.replaceFirst(' ', ', ');
    }
    // «Просил отправлял» — два одинаковых глагола подряд.
    return s.replaceAllMapped(
        RegExp(r'(?<![\p{L}-])(\p{L}{2,}[иаея]л([аи]?)) (?=(\p{L}{2,}[иаея]л\2)(?![\p{L}-]))', unicode: true), (m) {
      final a = m.group(1)!.toLowerCase(), b = m.group(3)!.toLowerCase();
      const aux = {'хотел', 'хотела', 'хотели', 'начал', 'начали', 'успел', 'успели', 'был', 'была', 'были', 'стал', 'стали'};
      return BusinessTone.isPast(a) && BusinessTone.isPast(b) && !aux.contains(a) ? '${m.group(1)}, ' : m.group(0)!;
    });
  }

  static final _introAt = RegExp('(?<![\\p{L}-])(?:$_intro)(?![\\p{L}-])', caseSensitive: false, unicode: true);
  static final _introStartAt = RegExp('^(?:$_introStart)(?= \\p{L})(?! что(?![\\p{L}-]))', caseSensitive: false, unicode: true);

  static String _introduce(String s) {
    s = s.replaceFirstMapped(_introStartAt, (m) => '${m.group(0)},');
    return s.replaceAllMapped(_introAt, (m) {
      final left = s.substring(0, m.start).trimRight();
      final right = s.substring(m.end);
      if (left.endsWith('большое') || left.endsWith('всегда')) return m.group(0)!;
      final a = left.isEmpty || ',;:—–-(«'.contains(left[left.length - 1]) ? '' : ',';
      final b = right.trim().isEmpty || RegExp(r'^ *[,;:—–.!?…)»]').hasMatch(right) ? '' : ',';
      return '${a.isEmpty ? '' : '\uE001'}${m.group(0)}$b';
      // \uE001 — запятая вместо пробела слева.
    }).replaceAll(RegExp(' *\uE001'), ', ');
  }

  // ─── Вопрос ────────────────────────────────────────────────────────────

  static final _askPolite =
      RegExp(r'^(?:и |а |но )?(?:не могли бы|могли бы (?:вы|ты)|не подскажете)(?![\p{L}-])', caseSensitive: false, unicode: true);
  static final _askAlways = RegExp(r'^(?:и |а |но |так )?(?:почему|зачем|неужели|разве|отчего)(?![\p{L}-])', caseSensitive: false, unicode: true);
  static final _askHow = RegExp(
      r'^(?:и |а )?как (?:дела|у вас|у тебя|ваши|твои|вы|ты|продвига|обсто|идут|ид[её]т|можно(?! (?:скорее|быстрее|раньше|меньше|больше))|лучше|быть|поступ|прош)',
      caseSensitive: false);
  static final _askWhat = RegExp(
      r'^(?:и |а )?что (?:с|со|по|у|насч[её]т|нового|делать|слышно|вы|думаете|нужно|требуется|сделано|осталось)(?![\p{L}-])',
      caseSensitive: false,
      unicode: true);
  static final _askOne = RegExp(
      r'^(?:и |а )?(?:(?:в|на|до|с|к|по|о|от|для|из) )?(?:когда|где|куда|откуда|сколько|кто|какой|какая|какое|какие|каков\p{L}*|чей|чья|чьи|какого'
      r'|какую|каким|каком|каких|кому|чем)(?![\p{L}-])',
      caseSensitive: false,
      unicode: true);

  static bool question(String s) {
    if (_askAlways.hasMatch(s) || _askPolite.hasMatch(s)) return true;
    final w = words(s);
    if (w.length > 1 && w[1] == 'ли' || w.length > 2 && w[2] == 'ли' && !const {'знаю', 'известно', 'важно'}.contains(w[1])) {
      return !const {'вряд', 'едва', 'мало'}.contains(w[0]);
    }
    final one = !s.contains(',') && _verbCount(w) <= 1;
    return one && (_askHow.hasMatch(s) || _askWhat.hasMatch(s) || _askOne.hasMatch(s));
  }
}

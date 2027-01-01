// lib/services/speech/spoken_task.dart
// Продиктованная задача → строка, как её набрали бы руками (01.01.2027,
// просьба владельца: «голосовой ввод добавим в задачи»). Дальше её разбирает
// TaskQuickParser: срок, напоминание, повтор, «!» — важная.
//
//  · точек и переносов нет: название задачи — одна строка;
//  · время и дата словами — цифрами: «в пятнадцать тридцать» → «в 15:30»,
//    «пятнадцатого января» → «15 января», «через две недели» → «через 2 недели»;
//  · «важная задача», «это важно» → «!».
// Русский — по правилам; на других языках — только знаки и заглавная.

abstract final class SpokenTask {
  /// [said] — все фразы подряд, [after] — в строке уже есть текст.
  static String line(String said, {required String lang, bool after = false}) {
    var s = ' ${said.replaceAll(RegExp(r'\s+'), ' ').trim()} ';
    // Точка после слова и числа — конец фразы распознавателя; «3 p.m.», «г.» —
    // сокращения.
    s = s.replaceAll(RegExp(r'(?<=[\p{L}\d]{2}|\d)[.…]+(?=\s)', unicode: true), '');
    if (lang == 'ru') s = _russian(s);
    s = s.replaceAll(RegExp(r'\s*!+(?=\s|$)'), ' !').replaceAll(RegExp(r'( !)+'), ' !');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (after || s.isEmpty || RegExp(r'^[a-z][\w-]*[.@]').hasMatch(s)) return s;
    return s[0].toUpperCase() + s.substring(1);
  }

  // ─── Русский ───────────────────────────────────────────────────────────

  static RegExp _r(String s) => RegExp(s, caseSensitive: false, unicode: true);
  static const _lb = r'(?<![\p{L}\p{N}])';
  static const _rb = r'(?![\p{L}\p{N}])';

  static const _units = {
    'ноль': 0, 'один': 1, 'одну': 1, 'одна': 1, 'два': 2, 'две': 2, 'три': 3, 'четыре': 4, 'пять': 5, 'шесть': 6, //
    'семь': 7, 'восемь': 8, 'девять': 9,
  };
  static const _teens = {
    'десять': 10, 'одиннадцать': 11, 'двенадцать': 12, 'тринадцать': 13, 'четырнадцать': 14, 'пятнадцать': 15, //
    'шестнадцать': 16, 'семнадцать': 17, 'восемнадцать': 18, 'девятнадцать': 19,
  };
  static const _tens = {'двадцать': 20, 'тридцать': 30, 'сорок': 40, 'пятьдесят': 50};

  static const _days = {
    'первого': 1, 'второго': 2, 'третьего': 3, 'четвёртого': 4, 'четвертого': 4, 'пятого': 5, 'шестого': 6, //
    'седьмого': 7, 'восьмого': 8, 'девятого': 9, 'десятого': 10, 'одиннадцатого': 11, 'двенадцатого': 12, //
    'тринадцатого': 13, 'четырнадцатого': 14, 'пятнадцатого': 15, 'шестнадцатого': 16, 'семнадцатого': 17, //
    'восемнадцатого': 18, 'девятнадцатого': 19, 'двадцатого': 20, 'тридцатого': 30,
  };
  static const _months = 'января|февраля|марта|апреля|мая|июня|июля|августа|сентября|октября|ноября|декабря';

  static final String _unit = _units.keys.where((w) => w != 'ноль').join('|');
  static final String _teen = _teens.keys.join('|');

  /// Час: «15», «пятнадцать», «двадцать один».
  static final String _hour = '\\d{1,2}|$_teen|двадцать(?: (?:один|два|три))?|$_unit|ноль';

  /// Минуты: «30», «тридцать», «сорок пять», «ноль ноль», «ноль пять».
  static final String _minute = '[0-5]\\d|(?:ноль|0) ?(?:ноль|0|$_unit)|$_teen|(?:двадцать|тридцать|сорок|пятьдесят)(?: (?:$_unit))?';

  static int? _number(String words) {
    var sum = 0;
    for (final w in words.toLowerCase().split(' ')) {
      final n = int.tryParse(w) ?? _units[w] ?? _teens[w] ?? _tens[w];
      if (n == null) return null;
      sum += n;
    }
    return sum;
  }

  /// После числа — счёт («в 15 20 человек»), а не минуты.
  static const _counted = r'(?! ?(?:%|раз|человек|штук|шт|страниц|лист|рубл|тысяч|км|кг|метр|документ|договор|дн|недел|месяц))';

  static final _hourMinute = _r('$_lb(в|во|к|на|до) ($_hour)(?: час(?:ов|а)?| ч)? ($_minute)(?: мин(?:ут[аыу]?)?)?(?: (утра|дня|вечера|ночи))?$_rb$_counted');

  /// «В час дня», «к часу ночи».
  static final _oneOClock = _r('$_lb(в|к) (?:час|часу) (дня|ночи)$_rb');

  /// Часы, которых нет в общем разборе словами: 13–23.
  static final _lateHour = _r(
      '$_lb(в|во|к|до) (тринадцать|четырнадцать|пятнадцать|шестнадцать|семнадцать|восемнадцать|девятнадцать'
      '|двадцать(?: (?:один|два|три))?)(?: час(?:ов|а)?)?$_rb$_counted');
  static final _dayMonth = _r('$_lb(?:(двадцать|тридцать) )?(${_days.keys.join('|')}) ($_months)$_rb');
  static final _through = _r('$_lb(через) ((?:(?:двадцать|тридцать|сорок|пятьдесят) )?(?:$_unit)|$_teen|двадцать|тридцать|сорок|пятьдесят) (?=мин|час|дн|день|недел)');
  static final _oneAndHalf = _r(_lb + r'через полтора часа' + _rb);

  /// «Важная задача …», «… это важно»: слова о задаче, а не её название
  /// («важно понять причину» остаётся).
  static final _important = _r(
      r'^\s*(?:(?:это )?важная задача|важная|важно)(?=\s*$|\s*[:,]) *[:,]?|^\s*(?:это )?важная задача(?=\s)'
      r'|[, ]+(?:это )?(?:важная задача|важная|очень важно|это важно)\s*$');

  static int _day24(int h, String? part) => switch (part?.toLowerCase()) {
        'дня' || 'вечера' when h < 12 => h + 12,
        'утра' || 'ночи' when h == 12 => 0,
        _ => h,
      };

  /// Фраза после паузы: распознаватель пишет её с заглавной, а строка одна.
  static final _later = _r('(?<=\\S )(?:завтра|сегодня|послезавтра|утром|вечером|днём|кажд(?:ый|ую|ое)|через|до|по|в|во|к|на|с|и|это|важная)$_rb');

  static String _russian(String s) {
    s = s.replaceAllMapped(_later, (m) => m.group(0)!.toLowerCase());
    s = s.replaceAllMapped(_hourMinute, (m) {
      final (h, min) = (_number(m.group(2)!), _number(m.group(3)!));
      if (h == null || min == null || h > 23 || min > 59) return m.group(0)!;
      return '${m.group(1)} ${_day24(h, m.group(4))}:${'$min'.padLeft(2, '0')}';
    });
    s = s.replaceAllMapped(_oneOClock, (m) => '${m.group(1)} ${m.group(2)!.toLowerCase() == 'дня' ? '13' : '1'}:00');
    s = s.replaceAllMapped(_lateHour, (m) => '${m.group(1)} ${_number(m.group(2)!)}:00');
    s = s.replaceAllMapped(_dayMonth, (m) {
      final d = (_tens[m.group(1)?.toLowerCase()] ?? 0) + _days[m.group(2)!.toLowerCase()]!;
      return d > 31 || (m.group(1) != null && _days[m.group(2)!.toLowerCase()]! > 9) ? m.group(0)! : '$d ${m.group(3)}';
    });
    s = s.replaceAll(_oneAndHalf, 'через 90 минут');
    s = s.replaceAllMapped(_through, (m) => '${m.group(1)} ${_number(m.group(2)!)} ');
    if (_important.hasMatch(s)) s = '${s.replaceFirst(_important, ' ')} !';
    return s;
  }
}

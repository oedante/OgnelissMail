// lib/features/tasks/task_quick_parser.dart
// Быстрое добавление напоминания одной строкой, как в Microsoft To Do и
// Todoist: «Позвонить Иванову завтра в 15:00 !» → задача «Позвонить
// Иванову», срок и напоминание завтра в 15:00, важная.
//
// Понимает (ru/en): сегодня/завтра/послезавтра, дни недели («в пятницу»),
// время («в 15:00», «в 9», «15:30»), «через N минут/часов/дней», «!» —
// важная, «каждый день/неделю/месяц», «каждый понедельник» — повтор, «до
// пятницы» — срок. Распознанные слова из
// названия убираются. Ничего не распознано — строка целиком в название.
// Даты и время с 1.9.x разбирает общий DatePhrase (им же пользуются
// календарь и даты в тексте письма).

import '../../core/utils/date_phrase.dart';
import '../../data/models/task_model.dart';

class ParsedTask {
  final String title;
  /// Срок: дата (полночь) или дата со временем.
  final DateTime? due;
  final DateTime? reminder;
  final bool important;
  final int repeat;
  const ParsedTask({
    required this.title,
    this.due,
    this.reminder,
    this.important = false,
    this.repeat = TaskRepeat.none,
  });

  bool get hasExtras => due != null || reminder != null || important || repeat != TaskRepeat.none;
}

class TaskQuickParser {
  TaskQuickParser._();

  static final _upper = RegExp(r'^\p{Lu}', unicode: true);
  static const _wd = ['понедельник', 'вторник', 'сред', 'четверг', 'пятниц', 'суббот', 'воскресень'];
  static const _wdName = ['в понедельник', 'во вторник', 'в среду', 'в четверг', 'в пятницу', 'в субботу', 'в воскресенье'];
  static String _weekdayOf(String word) => _wdName[_wd.indexWhere(word.toLowerCase().startsWith)];
  static final _everyWeekday = RegExp(
      r'\s(?:(?:кажд(?:ый|ую|ое)|every)\s+((?:понедельник|вторник|среду|четверг|пятницу|субботу|воскресенье)|(?:mon|tues|wednes|thurs|fri|satur|sun)day)'
      r'|по\s+(понедельникам|вторникам|средам|четвергам|пятницам|субботам|воскресеньям))(?=[\s,.])',
      caseSensitive: false);
  static final _untilWeekday = RegExp(
      r'\s(?:до\s+(?=понедельника|вторника|среды|четверга|пятницы|субботы|воскресенья)'
      r'|ко?\s+(?=понедельнику|вторнику|среде|четвергу|пятнице|субботе|воскресенью))([а-яё]+)(?=[\s,.])',
      caseSensitive: false);
  static final _untilDay = RegExp(
      r'\s(?:до|к)(?=\s+(?:завтра|послезавтра|\d{1,2}\s+(?:янв|фев|мар|апр|ма[йя]|июн|июл|авг|сен|окт|ноя|дек)))',
      caseSensitive: false);

  /// «До пятницы», «к среде», «до завтра» в [text] → «в пятницу», «в среду»,
  /// «завтра» — так срок понимает общий разбор дат.
  static String plainDeadline(String text) => text
      .replaceFirstMapped(_untilWeekday, (m) => ' ${_weekdayOf(m.group(1)!)}')
      .replaceFirst(_untilDay, ' ');

  static ParsedTask parse(String input, {DateTime? now}) {
    final n = now ?? DateTime.now();
    var text = ' ${input.trim()} ';
    var important = false;
    var repeat = TaskRepeat.none;

    // Первое подходящее совпадение вырезается из текста.
    String cut(RegExp re, void Function(RegExpMatch m) onMatch) {
      final m = re.firstMatch(text);
      if (m == null) return text;
      onMatch(m);
      return text.replaceRange(m.start, m.end, ' ');
    }

    // Важная: «!» отдельным словом или в конце.
    text = cut(RegExp(r'\s!{1,3}(?=\s)'), (_) => important = true);

    // Повтор.
    text = cut(RegExp(r'\s(каждый день|ежедневно|every day|daily)(?=\s)', caseSensitive: false),
        (_) => repeat = TaskRepeat.daily);
    text = cut(RegExp(r'\s(по будням|every weekday|weekdays)(?=\s)', caseSensitive: false),
        (_) => repeat = TaskRepeat.weekdays);
    text = cut(RegExp(r'\s(каждую неделю|еженедельно|every week|weekly)(?=\s)', caseSensitive: false),
        (_) => repeat = TaskRepeat.weekly);
    text = cut(RegExp(r'\s(каждый месяц|ежемесячно|every month|monthly)(?=\s)', caseSensitive: false),
        (_) => repeat = TaskRepeat.monthly);
    text = cut(RegExp(r'\s(каждый год|ежегодно|every year|yearly)(?=\s)', caseSensitive: false),
        (_) => repeat = TaskRepeat.yearly);

    // «Каждый понедельник», «по пятницам» — раз в неделю, срок — ближайший.
    text = text.replaceFirstMapped(_everyWeekday, (m) {
      repeat = TaskRepeat.weekly;
      return ' ${m.group(1) ?? _weekdayOf(m.group(2)!)}';
    });
    // «До пятницы», «к среде», «до завтра», «до 15 января» — срок.
    text = plainDeadline(text);

    // Дата и время — общий разбор фраз (core/utils/date_phrase.dart, 1.9.x):
    // тот же, что у встречи одной фразой и дат в тексте письма.
    final p = DatePhrase.parse(text, now: n);
    // «через 2 часа» — напоминание без срока.
    DateTime? reminder = p.offsetMinutes == null ? null : n.add(Duration(minutes: p.offsetMinutes!));

    // «Напомни …» в начале — служебное слово.
    text = ' ${p.rest} '.replaceFirst(RegExp(r'^\s*(напомни(ть)?( мне)?|remind me( to)?)\s+', caseSensitive: false), ' ');

    DateTime? due;
    final date = p.day;
    // «В 3» без «дня» и минут — днём, как в календаре.
    final hour = p.hour != null && p.loneHour && p.hour! >= 1 && p.hour! <= 6 ? p.hour! + 12 : p.hour;
    if (date != null || hour != null) {
      final base = date ?? DateTime(n.year, n.month, n.day);
      if (hour != null) {
        var dt = DateTime(base.year, base.month, base.day, hour, p.minute);
        // «в 9» без даты, а 9 уже прошло — завтра (календарём, не сутками).
        if (date == null && !dt.isAfter(n)) dt = DateTime(dt.year, dt.month, dt.day + 1, dt.hour, dt.minute);
        due = dt;
        reminder ??= dt; // со временем — напомнить в это время
      } else {
        due = base;
      }
    }

    var title = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Запятые и точки вокруг вырезанного: «Позвонить Анне, завтра, в 15:00».
    title = title.replaceAll(RegExp(r'\s*,(\s*,)+'), ',').replaceAll(RegExp(r'^[\s,.;:]+|\s+[,.;:]+$|,$'), '').trim();
    // Хвостовые предлоги после вырезания («позвонить в» → «позвонить»).
    title = title.replaceFirst(RegExp(r'\s+(в|во|на|к|до|at|on|by)$', caseSensitive: false), '');
    if (title.isEmpty) title = input.trim();
    // «Завтра в 10 позвонить Анне» → «Позвонить Анне»: фраза начиналась с
    // заглавной — и название тоже.
    final first = input.trimLeft();
    if (first.isNotEmpty && _upper.hasMatch(first)) title = title[0].toUpperCase() + title.substring(1);
    return ParsedTask(title: title, due: due, reminder: reminder, important: important, repeat: repeat);
  }
}

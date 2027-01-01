// lib/services/mail/letter_plan.dart
// Задача или встреча при письме (01.01.2027, просьба владельца: «если ты
// пишешь, что завтра надо что-то сделать, предложить создать задачу или
// встречу для обоих»).
//
// Письмо пишут — в своём тексте есть «завтра», «в пятницу в 15:00», «12.02»:
// над нижней панелью строка «Задача / Встреча» (compose_screen.dart). То же —
// пунктом меню «⋮». Выбранное прикрепляется к письму и создаётся, когда
// письмо действительно ушло (offline_send_service.dart): отменили отправку —
// ничего не создано и никто не приглашён.
//
// «Для обоих» ([shared]):
//  · встреча — с получателями из «Кому». Приглашения рассылает календарь
//    ящика (Exchange, CalDAV); у ящика без календаря на сервере приглашение
//    уходит файлом invite.ics в самом письме;
//  · задача — поручение самим письмом: в конце текста строка «что и к какому
//    сроку» и отметка поручения (assignment_codec.dart). Второго письма нет,
//    ответы собираются в «Поручениях».
// Только для себя — обычная задача или встреча без участников.

import 'dart:convert';
import 'dart:typed_data';

import '../../core/utils/date_phrase.dart';
import '../../data/models/email_model.dart' show EmailAddress;
import '../../features/calendar/quick_event.dart';
import '../../features/tasks/task_quick_parser.dart';
import 'dav/ical_parser.dart' show ICalWriter;

enum PlanKind { task, event }

class LetterPlan {
  final PlanKind kind;
  final String title;

  /// Начало встречи или срок задачи; весь день — полночь этого дня.
  final DateTime start;

  /// Конец встречи (у «весь день» — последний день); у задачи нет.
  final DateTime? end;
  final bool allDay;
  final String? location;

  /// Получателям письма тоже.
  final bool shared;

  /// Код поручения — у задачи получателям, когда письмо собрано.
  final String? taskId;

  /// Кому: получатели из «Кому», кроме себя (когда письмо собрано).
  final List<EmailAddress> people;

  const LetterPlan({
    required this.kind,
    required this.title,
    required this.start,
    this.end,
    this.allDay = false,
    this.location,
    this.shared = true,
    this.taskId,
    this.people = const [],
  });

  bool get isEvent => kind == PlanKind.event;

  LetterPlan copyWith({bool? shared, String? taskId, List<EmailAddress>? people}) => LetterPlan(
        kind: kind,
        title: title,
        start: start,
        end: end,
        allDay: allDay,
        location: location,
        shared: shared ?? this.shared,
        taskId: taskId ?? this.taskId,
        people: people ?? this.people,
      );

  /// Время прошло к моменту [now] (у «весь день» — прошёл весь день).
  bool isPast(DateTime now) =>
      allDay ? DateTime(start.year, start.month, start.day + 1).isBefore(now) : !start.isAfter(now);

  Map<String, Object?> toJson() => {
        'k': kind.name,
        'ti': title,
        'st': start.millisecondsSinceEpoch,
        if (end != null) 'en': end!.millisecondsSinceEpoch,
        if (allDay) 'ad': true,
        if ((location ?? '').isNotEmpty) 'loc': location,
        if (shared) 'sh': true,
        if (taskId != null) 'task': taskId,
        if (people.isNotEmpty)
          'to': [
            for (final p in people) {'e': p.email, if (p.displayName != null) 'n': p.displayName},
          ],
      };

  static LetterPlan? fromJson(Object? v) {
    if (v is! Map) return null;
    final st = v['st'], title = v['ti'], en = v['en'], task = v['task'], loc = v['loc'], to = v['to'];
    final kind = PlanKind.values.where((k) => k.name == v['k']).firstOrNull;
    if (kind == null || st is! num || title is! String || title.trim().isEmpty) return null;
    return LetterPlan(
      kind: kind,
      title: title,
      start: DateTime.fromMillisecondsSinceEpoch(st.toInt()),
      end: en is num ? DateTime.fromMillisecondsSinceEpoch(en.toInt()) : null,
      allDay: v['ad'] == true,
      location: loc is String ? loc : null,
      shared: v['sh'] == true,
      taskId: task is String ? task : null,
      people: [
        if (to is List)
          for (final p in to)
            if (p is Map && p['e'] is String) EmailAddress(email: p['e'] as String, displayName: p['n'] as String?),
      ],
    );
  }

  /// Приглашение файлом — у ящика без календаря на сервере: получатели
  /// добавят встречу из письма. null — приглашать некого.
  ({String name, String? contentType, Uint8List bytes})? invite({required String organizer, required String uid}) {
    if (!isEvent || !shared || people.isEmpty) return null;
    final until = end ?? start;
    final ics = ICalWriter.event(
      uid: uid,
      summary: title,
      location: location,
      start: start,
      end: allDay ? DateTime(until.year, until.month, until.day + 1) : (end ?? start.add(const Duration(hours: 1))),
      allDay: allDay,
      organizerEmail: organizer,
      attendees: [for (final p in people) (email: p.email, name: p.displayName, required: true)],
    ).replaceFirst('CALSCALE:GREGORIAN\r\n', 'CALSCALE:GREGORIAN\r\nMETHOD:REQUEST\r\n');
    return (name: 'invite.ics', contentType: 'text/calendar', bytes: Uint8List.fromList(utf8.encode(ics)));
  }

  /// Запрос на создание (очередь QuickCreateService); [accountId] — ящик
  /// письма, [organizer] — его адрес.
  Map<String, Object?> request({required String accountId}) => isEvent
      ? {
          't': 'event',
          'title': title,
          'st': start.millisecondsSinceEpoch,
          // Окно виджета передаёт конец «весь день» полуночью следующего дня.
          if (allDay)
            'en': DateTime((end ?? start).year, (end ?? start).month, (end ?? start).day + 1).millisecondsSinceEpoch
          else if (end != null)
            'en': end!.millisecondsSinceEpoch,
          'a': allDay,
          'acc': accountId,
          if ((location ?? '').isNotEmpty) 'loc': location,
          if (shared && people.isNotEmpty)
            'att': [
              for (final p in people) {'e': p.email, if (p.displayName != null) 'n': p.displayName},
            ],
        }
      : {
          't': 'task',
          'title': title,
          'due': start.millisecondsSinceEpoch,
          if (!allDay) 'rem': start.millisecondsSinceEpoch,
          'acc': accountId,
        };

  // ───────────────────────── Строка в письме ─────────────────────────

  static final _block = RegExp(r'<div id="ogn-plan"[^>]*>[\s\S]*?</div>', caseSensitive: false);

  /// Текст письма [html] со строкой задачи [block] (null — без неё): перед
  /// подписью, а без подписи — в конце. Прежняя строка (письмо вернули из
  /// «Исходящих» и отправляют снова) заменяется.
  static String withBlock(String html, String? block) {
    final clean = withoutBlock(html);
    if (block == null || block.isEmpty) return clean;
    final piece = '<div id="ogn-plan">$block</div>';
    final sig = clean.indexOf('id="ogn-signature"');
    final at = sig < 0 ? -1 : clean.lastIndexOf('<div', sig);
    return at < 0 ? '$clean$piece' : '${clean.substring(0, at)}$piece${clean.substring(at)}';
  }

  /// Письмо снова в редакторе — без строки задачи: она встанет при отправке.
  static String withoutBlock(String html) => html.replaceFirst(_block, '');

  // ──────────────────────── Дата в своём тексте ──────────────────────

  static final _sentence = RegExp(r'[^\n.!?;]+(?:[.!?;](?!\s|$)[^\n.!?;]*)*[.!?;]*');
  static final _lead = RegExp(
    r'^(?:(?:нам|вам|мне|тебе)\s+)?(?:надо|нужно|необходимо|предлагаю|давайте|давай|прошу(?:\s+вас)?|пожалуйста'
    r"|we\s+(?:need|have)\s+to|i\s+need\s+to|you\s+need\s+to|let['’]?s|let\s+us|please)[\s,]+",
    caseSensitive: false,
  );

  /// «В пятницу мы отправили» — о прошлом: предлагать нечего.
  static final _past = RegExp(
    r'(?<![а-яё])(?!недели(?![а-яё]))[а-яё]{2,}(?:али|или|ели|яли|ались|ились|елись|ялись)(?![а-яё])'
    r'|(?<![a-z])(?:was|were|sent|received|met|had)(?![a-z])',
    caseSensitive: false,
  );

  /// Дата в своём тексте письма [text] — основа задачи и встречи; null —
  /// предлагать нечего. Берётся последнее предложение с будущей датой:
  /// обычно его только что и написали. «Завтра», «в пятницу» годятся и без
  /// времени; «сегодня» — только со временем. Числа без явной даты (цены,
  /// номера, версии) не считаются — правила те же, что у дат в тексте
  /// полученного письма ([DatePhrase.find]).
  static LetterHint? hint(String text, {DateTime? now, bool monthFirst = false}) {
    final n = now ?? DateTime.now();
    final tail = text.length > _maxText ? text.substring(text.length - _maxText) : text;
    if (!DatePhrase.mayContain(tail) && !_dayWord.hasMatch(tail)) return null;
    for (final m in _sentence.allMatches(tail).toList().reversed) {
      var s = m.group(0)!.trim();
      if (s.length < 4 || (!DatePhrase.mayContain(s) && !_dayWord.hasMatch(s)) || _past.hasMatch(s)) continue;
      s = TaskQuickParser.plainDeadline(' ${_english(s)}').trim();
      final found = _hintOf(s, n, monthFirst);
      if (found != null) return found;
    }
    return null;
  }

  /// Дни словами на языках, которых общий разбор не знает: для него они
  /// заменяются английскими (в название дата не попадает). Утро («guten
  /// Morgen», «por la mañana») — не завтра.
  static const _days = <String, String>{
    'tomorrow': r'(?<!guten |guter |am |jeden |goede |la |esta )(?:morgen|mañana)|demain|domani|amanhã|jutro',
    'monday': 'montag|lundi|lunes|lunedì|segunda-feira|maandag|poniedziałek',
    'tuesday': 'dienstag|mardi|martes|martedì|terça-feira|dinsdag|wtorek',
    'wednesday': 'mittwoch|mercredi|miércoles|mercoledì|quarta-feira|woensdag|środę|środa',
    'thursday': 'donnerstag|jeudi|jueves|giovedì|quinta-feira|donderdag|czwartek',
    'friday': 'freitag|vendredi|viernes|venerdì|sexta-feira|vrijdag|piątek',
    'saturday': 'samstag|sonnabend|samedi|sábado|sabato|zaterdag|sobotę|sobota',
    'sunday': 'sonntag|dimanche|domingo|domenica|zondag|niedzielę|niedziela',
  };
  static final _foreign = {
    for (final e in _days.entries)
      e.key: RegExp(
        e.key == 'tomorrow'
            ? '(?<![\\p{L}-])(?:${e.value})(?![\\p{L}-])'
            : '(?<![\\p{L}-])(?:(?:am|le|el|il|op|na|we?)\\s+)?(?:${e.value})(?![\\p{L}-])',
        caseSensitive: false,
        unicode: true,
      ),
  };
  static final _dayWord = RegExp(
    'завтра|понедельник|вторник|сред[уаеы]|четверг|пятниц|суббот|воскресен|через|tomorrow|day|'
    '${_days.values.map((v) => v.replaceAll(RegExp(r'\(\?<![^)]*\)'), '')).join('|')}',
    caseSensitive: false,
    unicode: true,
  );

  static String _english(String s) {
    var out = s;
    _foreign.forEach((day, re) => out = out.replaceFirst(re, day));
    return out;
  }

  /// Смотрится только конец длинного письма.
  static const _maxText = 4000;

  static LetterHint? _hintOf(String s, DateTime now, bool monthFirst) {
    final p = DatePhrase.parse(s, now: now, monthFirst: monthFirst);
    if (!p.found) return null;
    // День назван словом («завтра», «в пятницу») или это явная дата либо
    // время по правилам текста письма.
    final word = p.day != null && p.spans.any((x) => !RegExp(r'\d').hasMatch(s.substring(x.$1, x.$2)));
    if (!word && DatePhrase.find(s, ref: now, monthFirst: monthFirst).isEmpty) return null;
    final e = QuickEventParser.parse(s, now: now, monthFirst: monthFirst, length: const Duration(hours: 1));
    if (!e.dated) return null;
    final today = DateTime(now.year, now.month, now.day);
    if (e.allDay ? !e.start.isAfter(today) : !e.start.isAfter(now)) return null;
    return LetterHint(
      start: e.start,
      end: e.end,
      allDay: e.allDay,
      location: e.location,
      title: _title(TaskQuickParser.parse(s, now: now).title),
    );
  }

  static String _title(String raw) {
    var t = raw.replaceAll(RegExp(r'\s+'), ' ').trim();
    t = t.replaceFirst(RegExp(r'^[\s.,;:!?–—-]+'), '').replaceFirst(_lead, '').replaceFirst(RegExp(r'[\s.,;:!?–—-]+$'), '').trim();
    if (t.isEmpty) return '';
    t = t[0].toUpperCase() + t.substring(1);
    return t.length > 120 ? '${t.substring(0, 117).trimRight()}…' : t;
  }
}

/// Найденная в тексте дата: что предложить.
class LetterHint {
  final DateTime start;
  final DateTime end;
  final bool allDay;
  final String? location;

  /// Что сделать — предложение без даты; пусто — в нём была одна дата.
  final String title;

  const LetterHint({required this.start, required this.end, this.allDay = false, this.location, this.title = ''});

  @override
  bool operator ==(Object other) =>
      other is LetterHint &&
      other.start == start &&
      other.end == end &&
      other.allDay == allDay &&
      other.location == location &&
      other.title == title;

  @override
  int get hashCode => Object.hash(start, end, allDay, location, title);
}

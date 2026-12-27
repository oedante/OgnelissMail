// lib/services/mail/flag_due.dart
// Срок флажка письма, как в Outlook (2.7.2, просьба владельца 24.11.2026:
// «флажок на письма устанавливается без даты — нужно, как в Outlook,
// флажок „сегодня“»).
//
// Нажатие на флажок — срок «Сегодня» (быстрый флажок Outlook). Удержание
// флажка в письме — выбор: сегодня, завтра, на этой неделе, на следующей
// неделе, без даты. Срок хранится в поле follow_up_at письма (то же, что
// срок «На контроле»; у письма с «На контроле» срок — его, флажок срок не
// меняет), в Exchange (ActiveSync и EWS) уходит датами начала и срока
// флажка — Outlook показывает «Сегодня», «Завтра» и т. д. В IMAP у флажка
// дат нет: срок остаётся на устройстве.
//
// Своя дата и время (26.12.2026, просьба на форуме): напоминание на
// устройстве в это время; в ActiveSync — и напоминанием флажка Outlook.
// В EWS уходит день: время остаётся на устройстве.
//
// Время срока — 18:00 дня (как у «На контроле»): флажок со сроком виден в
// календаре («Письма с флажком») и в виджете календаря в конце рабочего
// дня. Просроченным флажок считается со следующего дня, как в Outlook.

import 'package:intl/intl.dart';

import '../../l10n/app_localizations.dart';
import '../../core/utils/clock_format.dart';

enum FlagDue { today, tomorrow, thisWeek, nextWeek, none }

/// Флажок для сервера: дни начала и срока и напоминание (своё время).
class FlagPlan {
  final DateTime start;
  final DateTime due;
  final DateTime? remindAt;
  const FlagPlan({required this.start, required this.due, this.remindAt});

  /// null — флажок без даты. [at] — своя дата и время, важнее [due].
  static FlagPlan? of(FlagDue due, {DateTime? at, DateTime? now}) {
    if (at != null) {
      final day = DateTime(at.year, at.month, at.day);
      return FlagPlan(start: day, due: day, remindAt: at);
    }
    final d = FlagDues.datesOf(due, now);
    return d == null ? null : FlagPlan(start: d.start, due: d.due);
  }

  /// Значение follow_up_at.
  DateTime get followUpAt => remindAt ?? FlagDues.at(due);

  /// Для очереди отложенных действий.
  Map<String, String> toMap() => {
        'start': start.toIso8601String(),
        'due': due.toIso8601String(),
        'remindAt': ?remindAt?.toIso8601String(),
      };

  static FlagPlan? fromMap(Object? m) {
    if (m is! Map) return null;
    DateTime? d(String k) => DateTime.tryParse('${m[k]}');
    final start = d('start'), due = d('due');
    return start == null || due == null ? null : FlagPlan(start: start, due: due, remindAt: d('remindAt'));
  }
}

/// Начало и срок флажка (дни, полночь по местному времени).
typedef FlagDates = ({DateTime start, DateTime due});

abstract final class FlagDues {
  /// Час срока в поле follow_up_at.
  static const dueHour = 18;

  /// Даты флажка для варианта; null — без даты. [now] — для тестов.
  ///
  /// Как в Outlook: «На этой неделе» — срок в пятницу этой недели (в
  /// пятницу и выходные — сегодня), начало — через два дня, но не позже
  /// срока; «На следующей неделе» — с понедельника по пятницу следующей
  /// недели.
  static FlagDates? datesOf(FlagDue d, [DateTime? now]) {
    final n = now ?? DateTime.now();
    final today = DateTime(n.year, n.month, n.day);
    DateTime plus(DateTime day, int days) => DateTime(day.year, day.month, day.day + days);
    switch (d) {
      case FlagDue.today:
        return (start: today, due: today);
      case FlagDue.tomorrow:
        final t = plus(today, 1);
        return (start: t, due: t);
      case FlagDue.thisWeek:
        final toFriday = DateTime.friday - today.weekday;
        final due = toFriday > 0 ? plus(today, toFriday) : today;
        final start = plus(today, 2).isAfter(due) ? due : plus(today, 2);
        return (start: start, due: due);
      case FlagDue.nextWeek:
        final monday = plus(today, 8 - today.weekday);
        return (start: monday, due: plus(monday, 4));
      case FlagDue.none:
        return null;
    }
  }

  /// Значение follow_up_at для срока [dueDay]: этот день, 18:00.
  static DateTime at(DateTime dueDay) {
    final l = dueDay.isUtc ? dueDay.toLocal() : dueDay;
    return DateTime(l.year, l.month, l.day, dueHour);
  }

  /// follow_up_at для варианта; null — без даты.
  static DateTime? atFor(FlagDue d, [DateTime? now]) {
    final dates = datesOf(d, now);
    return dates == null ? null : at(dates.due);
  }

  /// Срок с сервера Exchange («плавающая» дата — полночь UTC дня срока) —
  /// в follow_up_at: тот же календарный день, 18:00 по местному времени;
  /// напоминание флажка в тот же день ([reminder]) — его время.
  static DateTime? fromServer(DateTime? due, {DateTime? reminder}) {
    if (due == null) return null;
    final u = due.toUtc();
    final r = reminder?.toLocal();
    if (r != null && r.year == u.year && r.month == u.month && r.day == u.day) return r;
    return DateTime(u.year, u.month, u.day, dueHour);
  }

  /// Срок флажка EWS (Flag/DueDate). Exchange отдаёт полночь дня срока —
  /// «плавающую» (00:00 UTC) или местную; местная узнаётся с запасом в 6
  /// часов на другой часовой пояс ящика.
  static DateTime? fromEws(String? due) {
    final u = DateTime.tryParse(due ?? '')?.toUtc();
    if (u == null) return null;
    if (u.hour == 0 && u.minute == 0) return fromServer(u);
    final l = u.toLocal().add(const Duration(hours: 6));
    return DateTime(l.year, l.month, l.day, dueHour);
  }

  /// follow_up_at письма, которое сервер прислал снова: день тот же —
  /// остаётся известное время; сервер снял флажок — срока нет; флажок без
  /// даты — как было (сервер IMAP дат не знает).
  static DateTime? merge({required bool wasFlagged, DateTime? was, required bool flagged, DateTime? server}) {
    if (!flagged) return wasFlagged ? null : was;
    if (server == null) return was;
    return was != null && _sameDay(was.toLocal(), server.toLocal()) ? was : server;
  }

  static bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

  /// У срока своё время (не 18:00 «дня без времени»).
  static bool hasTime(DateTime dueAt) {
    final l = dueAt.toLocal();
    return l.hour != dueHour || l.minute != 0;
  }

  /// Срок стоит показать в открытом письме: у него своё время или день позже
  /// сегодняшнего.
  static bool worthShowing(DateTime? dueAt, [DateTime? now]) {
    if (dueAt == null) return false;
    final n = now ?? DateTime.now();
    final l = dueAt.toLocal();
    return hasTime(dueAt) || DateTime(l.year, l.month, l.day).isAfter(DateTime(n.year, n.month, n.day));
  }

  /// Просрочен: день срока раньше сегодняшнего (не по часам — как в
  /// Outlook, флажок «Сегодня» вечером ещё не просрочен).
  static bool overdue(DateTime dueAt, [DateTime? now]) {
    final n = now ?? DateTime.now();
    final l = dueAt.toLocal();
    return DateTime(l.year, l.month, l.day).isBefore(DateTime(n.year, n.month, n.day));
  }

  /// «Сегодня», «Завтра», «Вчера», «пт, 28 нояб.», «28 нояб.»; своё время —
  /// «Завтра, 15:30».
  static String label(DateTime dueAt, AppLocalizations l10n, [DateTime? now]) {
    final day = _dayLabel(dueAt, l10n, now);
    return hasTime(dueAt) ? '$day, ${ClockFormat.time(l10n.localeCode).format(dueAt.toLocal())}' : day;
  }

  static String _dayLabel(DateTime dueAt, AppLocalizations l10n, DateTime? now) {
    final n = now ?? DateTime.now();
    final l = dueAt.toLocal();
    final diff = DateTime(l.year, l.month, l.day).difference(DateTime(n.year, n.month, n.day)).inDays;
    if (diff == 0) return l10n.tr('today');
    if (diff == 1) return l10n.tr('tomorrow');
    if (diff == -1) return l10n.tr('yesterday');
    if (diff > 1 && diff < 7) return DateFormat('EEE, d MMM', l10n.localeCode).format(l);
    return DateFormat('d MMM', l10n.localeCode).format(l);
  }
}

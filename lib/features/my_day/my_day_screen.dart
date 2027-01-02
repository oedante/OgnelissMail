// lib/features/my_day/my_day_screen.dart
// «Мой день» (отключаемый раздел) — мини-секретарь: что сейчас, что дальше и
// что ждёт ответа, одним взглядом. Только данные из телефона, без запросов к
// серверу (кроме погоды, если её включили).
//
// Виды — в меню «Вид», выбор запоминается: обзор (my_day_overview.dart,
// по умолчанию с 02.01.2027 — концепция «Малахит»), доска (канбан,
// my_day_board.dart) и шкала дня (my_day_timeline.dart). Верх у всех общий:
// ближайшая встреча и погода. Расчёты — day_stats.dart.
//
// Экран следит за временем: раз в полминуты пересчитывает «через сколько» и
// убирает закончившееся.

import 'dart:async';
import 'dart:convert' show jsonDecode;
import 'dart:math' show min;

import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';
import '../../widgets/common/work_surface.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../services/calendar/pending_invites.dart' show loadPendingInvites;
import '../../core/navigation/app_router.dart' show eventDetailsPath, mailOpenPath;
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/database/app_database.dart';
import '../../data/models/email_model.dart' show EmailMeeting;
import '../../data/models/task_model.dart' show taskFromRow, TaskStatus;
import '../../data/providers/database_provider.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/calendar/meeting_link_service.dart';
import '../../services/calendar/meeting_prep.dart' show meetingPrepProvider;
import '../../services/accounts/account_labels.dart' show accountLabelsProvider;
import '../../core/utils/text_safe.dart' show initialOf;
import '../../services/sync/sync_schedule.dart';
import '../../services/mail/control_service.dart';
import '../../services/mail/later_service.dart';
import '../../services/tasks/task_actions_service.dart' show tasksRevisionProvider, taskActionsProvider;
import '../../widgets/common/adaptive_layout.dart' show Breakpoints;
import '../../widgets/common/text_scale_cap.dart';
import '../../widgets/ui/section_band.dart';
import '../../widgets/ui/app_menu_button.dart';
import '../calendar/calendar_data.dart';
import '../calendar/widgets/event_tile.dart';
import '../mail/providers/mail_providers.dart';
import '../mail/screens/accounts_board_screen.dart' show AccountsStrip;
import '../mail/widgets/control_sheet.dart' show controlDeadlineLabel;
import '../settings/providers/settings_provider.dart';
import '../tasks/widgets/task_editor_sheet.dart' show showTaskEditor;
import '../tasks/widgets/task_tile.dart';
import '../tasks/widgets/quick_task_sheet.dart' show showQuickTaskSheet;
import '../mail/widgets/email_list_tile.dart' show EmailListTile;
import '../../widgets/common/hero_email_transition.dart' show HeroEmailAvatar;
import '../tasks/widgets/task_peek.dart' show showTaskPeek;
import '../../services/tasks/task_blocks.dart';
import '../../services/assignments/assignment_service.dart';
import '../assignments/assignment_widgets.dart';
import '../../widgets/common/peek_card.dart' show peekAnchorOf;
import '../../widgets/common/quick_long_press.dart' show secondaryAsHold;

import 'day_stats.dart';
import 'weather_look.dart';
import 'weather_strip.dart';
import 'weather_view.dart';
import '../../services/weather/weather_service.dart' show weatherForProvider, weatherSettingsProvider;
import '../../core/theme/ogneliss_look.dart';
import '../tasks/task_undo.dart';
import '../../core/utils/clock_format.dart';
import '../mail/widgets/mail_marks.dart';
import '../../widgets/common/bottom_notices.dart';
import '../../widgets/common/ui_zoom.dart';
import '../../widgets/ui/motion_widgets.dart';
import '../../widgets/ui/wheel_pickers.dart';
import '../../core/utils/motion.dart';
import '../calendar/join_meeting.dart';
import '../../widgets/ui/live_rows.dart';

part 'my_day_overview.dart';
part 'my_day_board.dart';
part 'my_day_timeline.dart';

class _MyDayData {
  final List<CalendarEvent> events;
  final List<Task> tasks;
  /// Доска: задачи «в работе» (любой срок) и выполненные сегодня.
  final List<Task> inProgress;
  final List<Task> doneToday;
  final List<Email> control;
  final List<Email> invites;
  /// «Позже»: вернувшиеся и со сроком сегодня.
  final List<Email> later;
  /// Завтрашние встречи (для вечернего «Завтра первая встреча в …»).
  final List<CalendarEvent> tomorrow;
  const _MyDayData({
    this.events = const [],
    this.tasks = const [],
    this.inProgress = const [],
    this.doneToday = const [],
    this.control = const [],
    this.invites = const [],
    this.later = const [],
    this.tomorrow = const [],
  });

}


/// Любое изменение писем (прочитано, перемещено, новое) — пересчёт «Моего
/// дня» не чаще раза в секунду. Раньше прочитанное письмо оставалось в
/// списке до перезахода на экран.
final _myDayMailTickProvider = StreamProvider.autoDispose<int>((ref) {
  final db = ref.watch(databaseProvider);
  var n = 0;
  Timer? t;
  final c = StreamController<int>();
  final sub = db.tableUpdates(TableUpdateQuery.onAllTables([db.emails, db.tasks, db.calendarEvents])).listen((_) {
    t?.cancel();
    t = Timer(const Duration(seconds: 1), () => c.add(++n));
  });
  ref.onDispose(() {
    t?.cancel();
    sub.cancel();
    c.close();
  });
  return c.stream;
});

/// Данные дня (по его полуночи). «Сегодня» — ещё и просроченное, дела в работе
/// и письма, которые ждут ответа; у другого дня — только то, что на нём.
final _myDayProvider = FutureProvider.autoDispose.family<_MyDayData, DateTime>((ref, start) async {
  ref.watch(_myDayMailTickProvider);
  ref.watch(controlRevisionProvider);
  ref.watch(laterRevisionProvider);
  ref.watch(tasksRevisionProvider);
  final db = ref.watch(databaseProvider);
  final ids = [for (final a in ref.watch(accountsProvider)) a.id];
  final showControl = ref.watch(settingsProvider.select((s) => s.mailControl));
  if (ids.isEmpty) return const _MyDayData();
  final now = DateTime.now();
  final isToday = start == DateTime(now.year, now.month, now.day);
  final end = DateTime(start.year, start.month, start.day + 1);

  final events = await (db.select(db.calendarEvents)
        ..where((e) => e.accountId.isIn(ids))
        ..where((e) => e.isCancelled.equals(false))
        ..where((e) => e.startTime.isSmallerThanValue(end))
        ..where((e) => e.endTime.isBiggerThanValue(start))
        ..orderBy([(e) => OrderingTerm(expression: e.startTime)]))
      .get();

  // Задачи со сроком или напоминанием до конца дня, невыполненные; у другого
  // дня — только его: просроченное показывает «сегодня».
  Expression<bool> inDay(GeneratedColumn<DateTime> at) =>
      at.isNotNull() &
      at.isSmallerThanValue(end) &
      (isToday ? const Constant(true) : at.isBiggerOrEqualValue(start));
  final tasks = await (db.select(db.tasks)
        ..where((t) => t.accountId.isIn(ids))
        ..where((t) => inDay(t.dueDate) | inDay(t.reminderAt))
        ..where((t) => t.status.isNotIn(const [2, 3]))
        ..limit(100))
      .get();

  // Для доски: «в работе» с любым сроком и выполненные сегодня.
  final inProgress = !isToday
      ? const <Task>[]
      : await (db.select(db.tasks)
            ..where((t) => t.accountId.isIn(ids))
            ..where((t) => t.status.equals(TaskStatus.inProgress.index))
            ..limit(50))
          .get();
  final doneToday = await (db.select(db.tasks)
        ..where((t) => t.accountId.isIn(ids))
        ..where((t) => t.status.equals(TaskStatus.completed.index))
        ..where((t) => t.completedAt.isBiggerOrEqualValue(start) & t.completedAt.isSmallerThanValue(end))
        ..orderBy([(t) => OrderingTerm(expression: t.completedAt, mode: OrderingMode.desc)])
        ..limit(50))
      .get();

  // Сначала те, что ещё ждут, затем «Исполнено» (их снимает пользователь).
  final controlled = showControl && isToday ? await db.controlledEmails(accountIds: ids) : const <Email>[];
  final control = [
    ...controlled.where((m) => m.controlState != ControlState.done),
    ...controlled.where((m) => m.controlState == ControlState.done),
  ];

  // «Посмотреть позже»: вернувшиеся и те, что вернутся сегодня.
  final allLater = await db.laterEmails(accountIds: ids);
  final later = [
    for (final m in allLater)
      if (m.laterState == LaterState.returned
          ? isToday
          : m.remindAt != null && m.remindAt!.isBefore(end) && (isToday || !m.remindAt!.isBefore(start)))
        m,
  ];

  // Приглашения без ответа — на любой день, не только сегодня (общий
  // запрос с календарём, 1.6.33).
  final invites = isToday ? await loadPendingInvites(db, ids, now: now) : const <Email>[];

  // Завтра: встречи (вечером «Моего дня» — с чего начнётся завтра).
  final tomorrow = await (db.select(db.calendarEvents)
        ..where((e) => e.accountId.isIn(ids))
        ..where((e) => e.isCancelled.equals(false))
        ..where((e) => e.startTime.isBiggerOrEqualValue(end))
        ..where((e) => e.startTime.isSmallerThanValue(DateTime(start.year, start.month, start.day + 2)))
        ..orderBy([(e) => OrderingTerm(expression: e.startTime)])
        ..limit(30))
      .get();

  return _MyDayData(
    tomorrow: tomorrow,
    events: events,
    tasks: tasks,
    inProgress: inProgress,
    doneToday: doneToday,
    control: control,
    invites: invites,
    later: later,
  );
});

/// Пункт расписания: встреча, задача или письмо, которое вернётся («Позже»).
class _Slot {
  final DateTime? at; // null — «весь день» / без времени
  final DateTime? until;
  final String title;
  final String? subtitle;
  final IconData icon;
  final Color color;
  final bool live;
  final VoidCallback onTap;
  final Widget? trailing;
  /// Встреча (для «К встрече» в карточке «Сейчас»).
  final CalendarEvent? event;
  /// «Пересекается: …» — встреча накладывается на другую.
  final String? conflict;
  const _Slot({
    required this.at,
    this.until,
    required this.title,
    this.subtitle,
    required this.icon,
    required this.color,
    this.live = false,
    required this.onTap,
    this.trailing,
    this.event,
    this.conflict,
  });
}

class MyDayScreen extends ConsumerStatefulWidget {
  const MyDayScreen({super.key});

  @override
  ConsumerState<MyDayScreen> createState() => _MyDayScreenState();
}

class _MyDayScreenState extends ConsumerState<MyDayScreen> {
  Timer? _tick;
  int _ticks = 0;

  /// Вид: обзор (по умолчанию), доска или шкала — запоминается. Прежний ключ
  /// хранил доску и шкалу; доска была видом по умолчанию — теперь это обзор.
  static const _viewKey = 'myday_view_v2';
  static const _oldViewKey = 'myday_view';
  late _DayView _view = () {
    final p = ref.read(sharedPrefsProvider);
    return _DayView.values.asNameMap()[p.getString(_viewKey) ?? ''] ??
        (p.getString(_oldViewKey) == 'timeline' ? _DayView.timeline : _DayView.overview);
  }();

  /// День обзора; null — сегодня (в полночь сменится сам).
  DateTime? _day;
  void _showDay(DateTime day) {
    final d = _dayOf(day);
    setState(() => _day = d == _dayOf(DateTime.now()) ? null : d);
  }

  /// Шкала: прокрутка (первый показ — к «сейчас»), куда встанет задача.
  final ScrollController _tlScroll = ScrollController();
  bool _tlScrolled = false;
  final GlobalKey _tlKey = GlobalKey();
  final GlobalKey _tlViewKey = GlobalKey();
  double? _tlHover;
  void _setTlHover(double? h) {
    if (_tlHover != h && mounted) setState(() => _tlHover = h);
  }

  /// Доска на телефоне: панели, раскрытые целиком («Показать все»).
  final Set<_Col> _boardExpanded = {};
  void _toggleBoardExpanded(_Col c) =>
      setState(() => _boardExpanded.contains(c) ? _boardExpanded.remove(c) : _boardExpanded.add(c));

  void _setView(_DayView v) {
    setState(() {
      _view = v;
      _day = null;
      _tlScrolled = false;
    });
    unawaited(ref.read(sharedPrefsProvider).setString(_viewKey, v.name));
  }

  /// Новая задача — на показанный день.
  void _newTask() {
    final day = _day ?? _dayOf(DateTime.now());
    unawaited(showQuickTaskSheet(context, day: day, due: day));
  }

  /// «Добавить»: задача или встреча — меню у самой кнопки.
  Future<void> _add(BuildContext button) async {
    final l10n = AppLocalizations.of(context);
    final kind = await showAnchoredMenu<String>(context, anchor: peekAnchorOf(button), entries: [
      AppMenuEntry(value: 'task', icon: AppIcons.add_task, label: l10n.tr('newTask')),
      AppMenuEntry(value: 'event', icon: AppIcons.event, label: l10n.tr('newMeeting')),
    ]);
    if (kind == null || !mounted) return;
    if (kind == 'task') return _newTask();
    final day = _day;
    if (day == null) {
      unawaited(context.push('/create-event'));
    } else {
      final start = DateTime(day.year, day.month, day.day, 10);
      unawaited(context.push('/create-event', extra: {'start': start, 'end': start.add(const Duration(minutes: 30))}));
    }
  }

  /// Доска: переносы задач, ещё не дошедшие до базы (ключ карточки → колонка),
  /// и карточка, которую сейчас тянут.
  final Map<String, _Col> _boardMoves = {};
  String? _boardDragging;
  void _markBoardMove(String key, _Col to) => setState(() => _boardMoves[key] = to);
  void _setBoardDragging(String? key) {
    if (_boardDragging != key && mounted) setState(() => _boardDragging = key);
  }

  /// Список: задачи, отмеченные выполненными, — скрыты сразу, не дожидаясь
  /// перечитывания базы (экран больше не «дёргается»).
  final Set<String> _doneLocal = {};

  @override
  void initState() {
    super.initState();
    // Экран следит за временем: раз в 30 с — «сейчас», закончившиеся встречи
    // уходят; раз в 2 мин — перечитать данные (новые письма, синхронизация).
    // Изменения базы (письма, задачи, встречи) экран и так получает через
    // _myDayMailTickProvider; полное перечитывание по таймеру — только для
    // смены суток и подобного, раз в 10 минут (было раз в 2 минуты). Свёрнутое
    // приложение экран не перестраивает (аудит 11.10.2026).
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      final state = WidgetsBinding.instance.lifecycleState;
      if (state != null && state != AppLifecycleState.resumed) return;
      _ticks++;
      if (_ticks % 20 == 0) {
        ref.invalidate(_myDayProvider);
        // Погода — из кэша до срока ответа сервиса, потом с сервера.
        ref.invalidate(weatherForProvider);
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _tlScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final now = DateTime.now();
    final day = _day ?? _dayOf(now);
    final overview = _view == _DayView.overview;
    final data = ref.watch(_myDayProvider(day));
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.tablet;
    return Scaffold(
      // Ящики кружками у нижней панели (2.7.4): новые письма — числом.
      bottomNavigationBar: const BottomObstacle(child: AccountsStrip()),
      appBar: TextScaleCapBar(child: AppBar(
        title: overview && wide
            ? Row(children: [
                Expanded(child: BarTitle(l10n.tr('myDay'))),
                Expanded(flex: 3, child: _dayBar(context, day, now, l10n, wide: true)),
              ])
            : overview
                ? BarTitle(l10n.tr('myDay'))
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      BarTitle(l10n.tr('myDay')),
                      Text(capitalize(DateFormat('EEEE, d MMMM', l10n.localeCode).format(now)),
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                    ],
                  ),
        actions: [
          Builder(
            builder: (button) => wide
                ? FilledButton.icon(
                    icon: const Icon(AppIcons.add, size: Sizes.iconInline),
                    label: Text(l10n.tr('add')),
                    onPressed: () => unawaited(_add(button)),
                  )
                : IconButton(
                    tooltip: l10n.tr('add'),
                    icon: const Icon(AppIcons.add),
                    onPressed: () => unawaited(_add(button)),
                  ),
          ),
          SizedBox(width: wide ? Space.s : 0),
          AppMenuButton<String>(
            tooltip: l10n.tr('myDayView'),
            icon: const Icon(AppIcons.tune),
            initialValue: _view.name,
            onSelected: (v) => switch (v) {
              'weather' => unawaited(showWeatherSheet(context, placeKey: ref.read(weatherShownProvider))),
              'weatherLook' => unawaited(showWeatherLook(context)),
              _ => _setView(_DayView.values.byName(v)),
            },
            itemBuilder: (_) => [
              AppMenuEntry(value: _DayView.overview.name, icon: AppIcons.view_agenda, label: l10n.tr('myDayViewOverview')),
              AppMenuEntry(value: _DayView.board.name, icon: AppIcons.view_column, label: l10n.tr('myDayViewBoard')),
              AppMenuEntry(value: _DayView.timeline.name, icon: AppIcons.view_timeline, label: l10n.tr('myDayViewTimeline')),
              // Погода (1.15.1): включить — выбор города; включена — прогноз.
              if (weatherAllowed(ref)) ...[
                const AppMenuEntry.divider(),
                AppMenuEntry(value: 'weather', icon: AppIcons.partly_cloudy_day, label: l10n.tr('weather')),
                // Полоса спрятана — вернуть её можно здесь же.
                if (ref.watch(weatherSettingsProvider.select((s) => s.active && s.place != null)))
                  AppMenuEntry(
                    value: 'weatherLook',
                    icon: AppIcons.tune,
                    label: l10n.tr('weatherLook'),
                    subtitle: weatherLookLabel(ref.watch(weatherLookProvider), l10n),
                  ),
              ],
            ],
          ),
        ],
      )),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(_myDayProvider);
          ref.invalidate(weatherForProvider);
        },
        // На доске списки — внутри листаемых вбок колонок: обновление
        // жестом вниз из любой колонки.
        notificationPredicate: (n) => n.metrics.axis == Axis.vertical,
        // Перечитывание (новая задача, отметка «выполнено», синхронизация)
        // идёт под старыми данными: раньше на это время экран сменялся
        // кругом загрузки и «дёргался», прокрутка сбрасывалась.
        child: data.when(
          skipLoadingOnReload: true,
          skipLoadingOnRefresh: true,
          loading: () => const LoadingCenter(),
          // Ошибка чтения базы — без всплывающих окон, просто пустой экран.
          error: (e, _) => ListView(children: const [SizedBox(height: Space.xxl)]),
          data: (d) => switch (_view) {
            _DayView.overview => WorkSurface(
                beside: true,
                child: Builder(builder: (context) => _overviewBody(context, d, day, now, l10n, dayBar: !wide)),
              ),
            _DayView.board => _boardBody(context, d, now, l10n),
            _DayView.timeline => _timelineBody(context, d, now, l10n),
          },
        ),
      ),
    );
  }

  // ── Строка верхней карточки ──

  Widget _nowLine(BuildContext context, IconData icon, Color color, String text, String? tail) {
    final texts = Theme.of(context).textTheme;
    final title = Text(text, maxLines: context.textLines(1), overflow: TextOverflow.ellipsis, style: texts.titleSmall);
    final note = tail == null ? null : Text(tail, style: texts.labelMedium?.copyWith(color: color));
    // Крупный шрифт — примечание под строкой: рядом им тесно.
    final below = context.textLines(1) > 1;
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Row(children: [
        Icon(icon, size: Sizes.iconInline, color: color),
        const SizedBox(width: Space.s),
        Expanded(
          child: below && note != null
              ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [title, note])
              : title,
        ),
        if (!below && note != null) ...[const SizedBox(width: Space.s), note],
      ]),
    );
  }

  static String _left(Duration d, AppLocalizations l10n) {
    final m = d.inMinutes.clamp(0, 24 * 60);
    if (m < 60) return l10n.tr('myDayMinutes').replaceAll('{m}', '$m');
    // Ровно часы — без «0 мин».
    if (m % 60 == 0) return l10n.tr('durHours').replaceAll('{h}', '${m ~/ 60}');
    return l10n.tr('myDayHours').replaceAll('{h}', '${m ~/ 60}').replaceAll('{m}', '${m % 60}');
  }

  // ── Расписание ──

  List<_Slot> _slots(BuildContext context, _MyDayData d, DateTime now, AppLocalizations l10n) {
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime(now.year, now.month, now.day);
    final out = <_Slot>[];
    // Пересечения встреч сегодня (обе «занят») — секретарь предупредил бы.
    final clashes = DayStats.conflicts([
      for (final e in d.events)
        if (!e.isAllDay) DayMeeting(id: e.id, title: e.title, start: e.startTime.toLocal(), end: e.endTime.toLocal(), free: e.showAs == 0),
    ]);
    for (final e in d.events) {
      final s = e.startTime.toLocal(), en = e.endTime.toLocal();
      if (!e.isAllDay && !en.isAfter(now)) continue; // прошло — не показываем
      final color = e.colorValue != null ? Color(e.colorValue!) : scheme.primary;
      out.add(_Slot(
        at: e.isAllDay ? null : (s.isBefore(today) ? today : s),
        until: e.isAllDay ? null : en,
        title: e.title.trim().isEmpty ? l10n.tr('noSubject') : e.title,
        subtitle: [
          if (!e.isAllDay) '${ClockFormat.time(l10n.localeCode).format(s)}–${ClockFormat.time(l10n.localeCode).format(en)}',
          if ((e.location ?? '').trim().isNotEmpty) e.location!.trim(),
        ].join(' · '),
        icon: (e.onlineMeetingUrl ?? '').isNotEmpty ? AppIcons.videocam : AppIcons.event,
        color: color,
        live: !e.isAllDay && !s.isAfter(now) && en.isAfter(now),
        onTap: () => context.push(eventDetailsPath(e.id, accountId: e.accountId)),
        event: e,
        conflict: clashes[e.id] == null
            ? null
            : l10n.tr('myDayConflict').replaceAll('{names}', clashes[e.id]!.map((t) => t.trim().isEmpty ? l10n.tr('noSubject') : t).join(', ')),
      ));
    }
    // Задачи на сегодня: со временем — по времени, без времени — «весь день».
    // Прошедшие и невыполненные — в группе «Не выполнено» (_overdueTasks).
    for (final t in d.tasks) {
      if (_doneLocal.contains('${t.accountId}|${t.id}')) continue; // только что выполнена
      final when = _taskTime(t);
      if (when == null) continue;
      final hasTime = when.hour != 0 || when.minute != 0;
      final day = DateTime(when.year, when.month, when.day);
      if (day.isBefore(today) || (hasTime && when.isBefore(now))) continue;
      out.add(_Slot(
        at: hasTime ? when : null,
        title: t.title,
        subtitle: l10n.tr('myDayTask'),
        icon: AppIcons.task_alt,
        color: scheme.primary,
        onTap: () => showTaskEditor(context, task: taskFromRow(t), accountId: t.accountId),
        trailing: _doneButton(t, l10n),
      ));
    }
    // «Позже», которые вернутся сегодня, — напоминание в расписании.
    for (final m in d.later) {
      final at = m.remindAt?.toLocal();
      if (m.laterState != LaterState.waiting || at == null || !at.isAfter(now)) continue;
      out.add(_Slot(
        at: at,
        title: _subjectOf(m, l10n),
        subtitle: '${l10n.tr('myDayLaterReturns')} · ${m.fromName ?? m.fromEmail}',
        icon: AppIcons.watch_later,
        color: AppColors.laterText(context),
        onTap: () => context.push(mailOpenPath(context, m.id, accountId: m.accountId)),
      ));
    }
    return out;
  }

  static DateTime? _taskTime(Task t) => (t.reminderAt ?? t.dueDate)?.toLocal();


  static String _whenShort(DateTime at, DateTime now, AppLocalizations l10n) {
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(at.year, at.month, at.day);
    final hasTime = at.hour != 0 || at.minute != 0;
    final time = hasTime ? ClockFormat.time(l10n.localeCode).format(at) : '';
    if (day == today) return '${l10n.tr('today')}${time.isEmpty ? '' : ', $time'}';
    return '${DateFormat('d MMM', l10n.localeCode).format(at)}${time.isEmpty ? '' : ', $time'}';
  }

  Widget _doneButton(Task t, AppLocalizations l10n) => IconButton(
        tooltip: l10n.tr('ntfTaskDone'),
        icon: const Icon(AppIcons.radio_button_unchecked),
        onPressed: () async {
          unawaited(HapticFeedback.selectionClick());
          setState(() => _doneLocal.add('${t.accountId}|${t.id}'));
          await ref.read(taskActionsProvider).setDone(t.accountId, t.id, true);
          if (mounted) ref.invalidate(_myDayProvider);
        },
      );


  /// Тема письма.
  String _subjectOf(Email m, AppLocalizations l10n) {
    return m.subject.trim().isEmpty ? l10n.tr('noSubject') : m.subject.trim();
  }


}


// lib/features/calendar/screens/calendar_screen.dart
// Календарь (переработан 07.10.2026 по образцу Google Календаря и Outlook):
//  · виды «Расписание», «День», «3 дня», «Неделя», «Месяц»; выбранный вид
//    запоминается;
//  · день/неделя — сетка времени с блоками встреч, линией «сейчас»,
//    полосой «весь день»; нажатие на пустое время — новая встреча;
//  · листание периодов жестом влево/вправо;
//  · месяц — названия встреч в ячейках и расписание выбранного дня ниже;
//  · встреча открывается целиком (участники, «Подключиться», напоминание);
//  · фильтр «Календари»: ящики со своими цветами и слои (задачи, письма);
//  · поиск по всем событиям в базе, а не только по загруженному окну.
// Данные — поток из базы за видимый период (calendar_data.dart).

import '../../../widgets/ui/wheel_pickers.dart';
import 'dart:async';
import 'dart:io' show Platform;
import '../../../core/theme/app_icons.dart';

import 'package:drift/drift.dart' hide Column;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';
import '../../../widgets/common/work_surface.dart';
import '../../../widgets/navigation/app_bottom_bar.dart';
import '../../../services/accounts/account_labels.dart' show AccountLabels;
import '../../../services/mail/account_services.dart';
import '../../../services/mail/dav/dav_pim_service.dart';
import '../../mail/providers/mail_providers.dart' show accountsProvider, emailModelFromRow;
import '../../mail/widgets/mail_peek_card.dart' show showMailPeek, PeekAction;
import '../../mail/widgets/peek_helpers.dart' show peekCanRespondInvite, peekInviteActions;
import '../../../widgets/common/peek_card.dart' show peekAnchorAtFinger;
import '../widgets/event_peek.dart';
import '../../tasks/widgets/quick_task_sheet.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/navigation/app_router.dart' show eventDetailsPath, mailOpenPath, tasksPath;
import '../../../data/database/app_database.dart';
import '../../../data/providers/database_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/sync/sync_service.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../../data/models/task_model.dart' show taskFromRow;
import '../../../services/tasks/task_actions_service.dart' show taskActionsProvider;
import '../../tasks/widgets/task_editor_sheet.dart' show showTaskEditor;
import '../../../services/assignments/assignment_service.dart' show AssignmentView, assignmentsProvider;
import '../../assignments/assignment_widgets.dart' show showAssignmentPeek;
import '../../settings/providers/module_settings_provider.dart';
import '../../../widgets/navigation/panel_requests.dart' show calendarDayRequestProvider;
import '../../../data/models/email_model.dart' show EmailMeeting;
import '../../../services/calendar/pending_invites.dart' show pendingInvitesProvider;
import '../calendar_data.dart';
import '../widgets/agenda_view.dart';
import '../widgets/event_tile.dart';
import '../widgets/month_grid_view.dart';
import '../widgets/time_grid_view.dart';
import '../widgets/week_strip.dart';
import '../widgets/today_pill.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/common/calendar_day_icon.dart';
import '../../../widgets/common/adaptive_layout.dart';
import 'event_details_screen.dart';
import '../../../core/permissions/app_permissions.dart';
import '../../../services/notifications/reminder_scheduler_service.dart';
import '../../../widgets/ui/settings_group.dart' show SettingsSectionTitle;
import '../../../widgets/common/account_avatar.dart';
import '../../../widgets/common/section_search_button.dart';
import '../../../widgets/common/quick_long_press.dart' show secondaryAsHold;
import '../../tasks/task_undo.dart';
import '../../../widgets/ui/empty_state.dart';
import '../../../core/utils/clock_format.dart';
import '../../../widgets/common/glass_surface.dart';
import '../../../widgets/common/ui_zoom.dart';
import '../../../widgets/ui/motion_widgets.dart';
import '../../../core/utils/motion.dart';
import '../../../widgets/ui/live_rows.dart';

export '../calendar_data.dart' show calendarEventsProvider, calendarLayersProvider, CalendarLayers;

class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  /// Выбранный день (кнопка «+» → «Поручение»: срок — этот день).
  static DateTime? selectedDay;

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  static const _base = 10000;

  CalendarDefaultView? _view; // null → из настроек
  /// Опорная дата текущей страницы (день, первый день недели, месяц).
  DateTime _anchor = CalendarViewUtils.dayOf(DateTime.now());
  /// Дата, от которой отсчитываются страницы PageView (страница _base).
  DateTime _origin = CalendarViewUtils.dayOf(DateTime.now());
  DateTime? _selectedDay = CalendarViewUtils.dayOf(DateTime.now());
  /// День соседнего месяца, нажатый в сетке «Месяц»: остаётся выбранным,
  /// когда листание дойдёт до его месяца.
  DateTime? _pendingMonthDay;
  /// Встреча в правой панели (планшет, iPad, широкое окно): (id, аккаунт).
  (String, String)? _pane;
  /// Ширина области содержимого при последней сборке (без боковой
  /// навигации): по ней решается, поместится ли панель справа.
  double _bodyWidth = 0;
  int _pagerGeneration = 0;
  PageController _pager = PageController(initialPage: _base);

  /// Вертикальная прокрутка сетки времени, общая для страниц: с утра.
  // Меньше нуля — сетка сама откроется на часе до текущего (шкала времени
  // по периодам, 1.5.11: высота часа зависит от дней и экрана).
  final _gridScroll = ValueNotifier<double>(-1);

  // «Расписание»: период ленты.
  late DateTime _agendaFrom = CalendarViewUtils.dayOf(DateTime.now());
  late DateTime _agendaTo = _agendaFrom.add(const Duration(days: 60));

  /// Прокрутка «Расписания»: начало ленты (сегодня) ушло с экрана — кнопка
  /// «Сегодня» (21.12.2026).
  // Без PageStorage: открытое заново «Расписание» — с начала ленты.
  final _agendaScroll = ScrollController(keepScrollOffset: false);
  bool _agendaScrolled = false;

  void _onAgendaScroll() {
    final p = _agendaScroll.position;
    final away = p.pixels > p.viewportDimension / 2;
    if (away != _agendaScrolled) setState(() => _agendaScrolled = away);
  }

  @override
  void initState() {
    super.initState();
    _agendaScroll.addListener(_onAgendaScroll);
    // Опорная дата первой страницы по виду: у недели — её первый день.
    _anchor = _pageStart(_currentView, _base);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _consumeDayRequest();
      _askExactAlarmsOnce();
      // Открыли календарь — встречи, созданные в другом календаре (Google,
      // Outlook), подтягиваются сразу, а не по расписанию проверки.
      unawaited(ref.read(syncServiceProvider).refreshCalendarsIfStale());
    });
  }

  bool _viewInited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Широкое окно и вид ещё не выбирали — неделя (просьба владельца
    // 12.11.2026: «Расписание» на всю ширину компьютера выглядело пусто).
    if (_viewInited) return;
    _viewInited = true;
    final mod = ref.read(moduleSettingsProvider);
    if (_view == null && !mod.calendarViewChosen && MediaQuery.sizeOf(context).width >= _weekDefaultMin) {
      _view = CalendarDefaultView.week;
      _anchor = _pageStart(_currentView, _base);
    }
  }

  /// С этой ширины окна вид по умолчанию — неделя.
  static const _weekDefaultMin = 900.0;

  /// С этой ширины области справа — колонка ближайших событий.
  static const _upcomingMin = 1000.0;

  /// «Мой день» → «Календарь на сегодня»: день в режиме «День».
  void _consumeDayRequest() {
    if (!mounted) return;
    final day = ref.read(calendarDayRequestProvider);
    if (day == null) return;
    ref.read(calendarDayRequestProvider.notifier).state = null;
    _jumpTo(day, view: CalendarDefaultView.day);
  }

  /// Точные будильники (Android 12+): без них напоминание о встрече
  /// приходит с опозданием до 15 минут. Разрешение «особое» и по умолчанию
  /// не выдано; раньше его можно было дать только на экране «Разрешения».
  /// Спрашиваем один раз — при первом открытии календаря.
  Future<void> _askExactAlarmsOnce() async {
    if (kIsWeb || !Platform.isAndroid) return;
    const key = 'perm_exact_asked_calendar_v1';
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(key) ?? false) return;
    if (await AppPermissions.state(AppPermission.exactAlarms) != AppPermissionState.denied) return;
    await prefs.setBool(key, true);
    if (!mounted) return;
    final ok = await AppPermissions.ensure(context, AppPermission.exactAlarms);
    // Уже запланированные напоминания стоят «неточно» — перевыставляем.
    if (ok || await AppPermissions.state(AppPermission.exactAlarms) == AppPermissionState.granted) {
      await ref.read(reminderSchedulerProvider).rescheduleAll();
    }
  }

  @override
  void dispose() {
    _pager.dispose();
    _gridScroll.dispose();
    _agendaScroll.dispose();
    super.dispose();
  }

  CalendarDefaultView get _currentView => _view ?? ref.read(moduleSettingsProvider).calendarView;

  int get _weekStartDay => ref.read(moduleSettingsProvider).weekStartDay;

  /// Дней на странице сетки.
  int _daysOf(CalendarDefaultView v) => switch (v) {
        CalendarDefaultView.day => 1,
        CalendarDefaultView.threeDay => 3,
        CalendarDefaultView.week => 7,
        _ => 0,
      };

  /// Начало страницы с номером [page] для вида [v].
  DateTime _pageStart(CalendarDefaultView v, int page) {
    final k = page - _base;
    switch (v) {
      case CalendarDefaultView.day:
        return DateTime(_origin.year, _origin.month, _origin.day + k);
      case CalendarDefaultView.threeDay:
        return DateTime(_origin.year, _origin.month, _origin.day + 3 * k);
      case CalendarDefaultView.week:
        final ws = CalendarViewUtils.weekStart(_origin, _weekStartDay);
        return DateTime(ws.year, ws.month, ws.day + 7 * k);
      case CalendarDefaultView.month:
        return DateTime(_origin.year, _origin.month + k, 1);
      case CalendarDefaultView.agenda:
        return _origin;
    }
  }

  /// Перейти к дате (и/или виду): страницы пересчитываются от неё.
  void _jumpTo(DateTime date, {CalendarDefaultView? view}) {
    final d = CalendarViewUtils.dayOf(date);
    setState(() {
      if (view != null) _view = view;
      _origin = d;
      _selectedDay = d;
      final v = _currentView;
      _anchor = v == CalendarDefaultView.week
          ? CalendarViewUtils.weekStart(d, _weekStartDay)
          : v == CalendarDefaultView.month
              ? DateTime(d.year, d.month, 1)
              : d;
      if (v == CalendarDefaultView.agenda) {
        _agendaFrom = d;
        _agendaTo = d.add(const Duration(days: 60));
      }
      _agendaScrolled = false;
      // Старый контроллер ещё привязан к PageView до перестройки — освобождаем
      // его после кадра.
      final old = _pager;
      _pager = PageController(initialPage: _base);
      WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
      _pagerGeneration++;
    });
  }

  /// К сегодняшнему дню (кнопка с числом в шапке и всплывающая «Сегодня»):
  /// «Расписание» — ещё и к началу ленты.
  void _goToday() {
    _jumpTo(DateTime.now());
    if (_agendaScroll.hasClients) _agendaScroll.jumpTo(0);
  }

  void _setView(CalendarDefaultView v) {
    HapticFeedback.selectionClick();
    // Выбор запоминается: в следующий раз календарь откроется так же.
    ref.read(moduleSettingsProvider.notifier).setCalendarView(v);
    final keep = _selectedDay ?? _anchor;
    _jumpTo(keep, view: v);
  }

  @override
  Widget build(BuildContext context) {
    CalendarScreen.selectedDay = _selectedDay;
    ref.listen<DateTime?>(calendarDayRequestProvider, (_, next) {
      if (next != null) WidgetsBinding.instance.addPostFrameCallback((_) => _consumeDayRequest());
    });
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // Пересборка при смене настроек (начало недели, номера недель).
    final mod = ref.watch(moduleSettingsProvider);
    final view = _view ?? mod.calendarView;
    final ru = l10n.isRussian;
    final now = ref.watch(nowTickerProvider).value ?? DateTime.now();
    final inlineSwitch = MediaQuery.sizeOf(context).width >= _weekDefaultMin && !AppBottomBar.inUse(context);
    final switcher = SegmentedButton<CalendarDefaultView>(
      key: const ValueKey('calendar_view_switch'),
      showSelectedIcon: false,
      style: const ButtonStyle(padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: Space.xs))),
      segments: [
        for (final v in const [
          CalendarDefaultView.agenda,
          CalendarDefaultView.day,
          CalendarDefaultView.threeDay,
          CalendarDefaultView.week,
          CalendarDefaultView.month,
        ])
          ButtonSegment(
            value: v,
            tooltip: _viewLabel(v, l10n),
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(_viewLabel(v, l10n), maxLines: 1)),
          ),
      ],
      selected: {view},
      onSelectionChanged: (s) => _setView(s.first),
    );

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        titleSpacing: 16,
        // «Календарь», под ним — период (нажатие — выбор даты); вид —
        // переключателем под шапкой (просьба владельца 12.11.2026: заголовок
        // «Расписание ▾» читался как название раздела).
        // Нажимается и название: сам период — строка в 18 точек.
        title: InkWell(
          borderRadius: Radii.tinyAll,
          onTap: () => _pickDate(l10n),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: UiZoom.tap(context, 44)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                BarTitle(l10n.tr('calendar')),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Flexible(
                    child: Text(
                      _period(view, l10n),
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                  ),
                  Icon(AppIcons.arrow_drop_down, size: 18, color: theme.colorScheme.onSurfaceVariant),
                ]),
              ],
            ),
          ),
        ),
        // Телефон — переключатель под шапкой; компьютер и планшет — в
        // самой шапке: высота шапки та же, что у других разделов (замечание
        // владельца 12.11.2026: шапки «прыгали» при переходе).
        bottom: inlineSwitch
            ? null
            : PreferredSize(
                // Переключатель — 40, нажимается на все 44.
                preferredSize: Size.fromHeight(UiZoom.tap(context, 44) + Space.xs),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.xs),
                  child: SizedBox(width: double.infinity, child: switcher),
                ),
              ),
        actions: [
          if (inlineSwitch) Padding(padding: const EdgeInsets.only(right: Space.s), child: SizedBox(width: 420, child: switcher)),
          IconButton(
            tooltip: l10n.tr('today'),
            onPressed: _goToday,
            // Число дня — тем же значком, что вкладка внизу (CalendarDayIcon).
            icon: CalendarDayIcon(day: now.day),
          ),
          SectionSearchButton(onTap: () => _openSearch(l10n)),
          IconButton(
            icon: const Icon(AppIcons.tune),
            tooltip: l10n.tr('calendarLayers'),
            onPressed: () => _showCalendars(l10n),
          ),
        ],
      )),
      // Сетка дня/недели/месяца — ячейки фиксированного размера: при крупном
      // системном шрифте подписи в них растут умеренно (повестка — полностью).
      body: WorkSurface(beside: true, child: LayoutBuilder(builder: (context, c) {
        _bodyWidth = c.maxWidth;
        final inner = view == CalendarDefaultView.agenda
            ? _body(view, mod, ru, now, l10n)
            : TextScaleCap.grid(child: _body(view, mod, ru, now, l10n));
        // Хаб: строка ящиков над сеткой — нажатие включает и выключает
        // календарь ящика, долгое нажатие — «только этот».
        // «Сегодня» — над нижней панелью, когда сегодняшнего дня нет на
        // экране (21.12.2026, просьба владельца: «пользователи не всегда
        // понимают, куда перелистнули»).
        final toToday = todayDirection(
          view: view,
          today: now,
          anchor: _anchor,
          days: _daysOf(view),
          agendaFrom: _agendaFrom,
          agendaScrolled: _agendaScrolled,
        );
        final grid = Column(children: [
          _AccountChips(l10n: l10n),
          // Приглашения без ответа — на любой день (1.6.33).
          _PendingInvitesBar(l10n: l10n),
          // Телефон: неделя над повесткой (концепция «Малахит», 02.01.2027).
          if (view == CalendarDefaultView.agenda && AppBottomBar.inUse(context)) _weekStrip(mod, now, l10n),
          Expanded(
            child: Stack(children: [
              Positioned.fill(child: inner),
              Positioned(
                left: 0,
                right: 0,
                bottom: AppBottomBar.scrollEnd(context, Space.l),
                child: Center(
                  child: CalendarTodayPill(
                    direction: toToday,
                    vertical: view == CalendarDefaultView.agenda,
                    label: l10n.tr('today'),
                    onTap: _goToday,
                  ),
                ),
              ),
            ]),
          ),
        ]);
        final pane = _pane;
        // Широкое окно без открытой встречи — справа ближайшие события (как
        // в Outlook и Google Календаре, просьба владельца 12.11.2026).
        if (pane == null && c.maxWidth >= _upcomingMin) {
          return Row(children: [
            Expanded(child: grid),
            VerticalDivider(width: 1, thickness: 1, color: theme.colorScheme.outlineVariant),
            SizedBox(width: 300, child: _upcoming(ru, now, l10n)),
          ]);
        }
        if (pane == null || c.maxWidth < Breakpoints.tablet) return grid;
        return Row(children: [
          Expanded(child: grid),
          VerticalDivider(width: 1, thickness: 1, color: theme.colorScheme.outlineVariant),
          SizedBox(
            width: (c.maxWidth * 0.4).clamp(340.0, 460.0),
            child: EventDetailsScreen(
              key: ValueKey(pane),
              eventId: pane.$1,
              accountId: pane.$2,
              onClose: () => setState(() => _pane = null),
            ),
          ),
        ]);
      })),
      // На телефоне «Создать встречу» — в центре нижней панели.
      floatingActionButton: AppBottomBar.inUse(context) ? null : AppFab(
        tooltip: l10n.tr('createMeeting'),
        onPressed: () => _createAt(null),
        icon: const Icon(AppIcons.add),
      ),
    );
  }

  Widget _body(CalendarDefaultView view, ModuleSettings mod, bool ru, DateTime now, AppLocalizations l10n) {
    switch (view) {
      case CalendarDefaultView.agenda:
        return _agenda(ru, now);
      case CalendarDefaultView.month:
        return _month(mod, ru, now, l10n);
      case CalendarDefaultView.day:
      case CalendarDefaultView.threeDay:
      case CalendarDefaultView.week:
        final days = _daysOf(view);
        return PageView.builder(
          key: ValueKey('grid_${view.name}_$_pagerGeneration'),
          controller: _pager,
          onPageChanged: (p) => setState(() {
            _anchor = _pageStart(view, p);
            _selectedDay = _anchor;
          }),
          itemBuilder: (context, page) {
            final start = _pageStart(view, page);
            final range = (from: start, to: start.add(Duration(days: days)));
            return Consumer(builder: (context, ref, _) {
              final events = ref.watch(calendarEventsProvider(range)).value ?? const <CalendarEvent>[];
              return TimeGridView(
                  start: start,
                  days: days,
                  events: events,
                  accountColors: ref.watch(accountColorsProvider),
                  isRussian: ru,
                  now: now,
                  scrollOffset: _gridScroll,
                  onEventTap: _open,
                  onEventLongPress: _quickActions,
                  onSlotTap: (t) => _createAt(t),
                  onDayHeaderTap: days == 1 ? null : (d) => _jumpTo(d, view: CalendarDefaultView.day),
              );
            });
          },
        );
    }
  }

  /// Неделя над «Расписанием»: нажатие — повестка с этого дня.
  Widget _weekStrip(ModuleSettings mod, DateTime now, AppLocalizations l10n) => WeekStrip(
        selected: _selectedDay ?? _agendaFrom,
        now: now,
        weekStartDay: mod.weekStartDay,
        locale: l10n.localeCode,
        onPick: (d) {
          _jumpTo(d);
          if (_agendaScroll.hasClients) _agendaScroll.jumpTo(0);
        },
        withBusyDays: (start, build) => Consumer(builder: (context, ref, _) {
          final to = DateTime(start.year, start.month, start.day + 7);
          final events =
              ref.watch(calendarEventsProvider((from: start, to: to))).value ?? const <CalendarEvent>[];
          return build({
            for (var i = 0; i < 7; i++)
              if (DateTime(start.year, start.month, start.day + i) case final d
                  when CalendarViewUtils.eventCountForDay(events, d) > 0)
                d.day,
          });
        }),
      );

  // ── Расписание ──
  Widget _agenda(bool ru, DateTime now) {
    final range = (from: _agendaFrom, to: _agendaTo);
    final async = ref.watch(calendarEventsProvider(range));
    final events = async.value;
    if (events == null) return const LoadingCenter();
    // Пусто — одна строка и кнопка (просьба владельца 12.11.2026: ряд
    // «свободно» на два месяца выглядел как сбой).
    if (events.isEmpty) {
      final l10n = AppLocalizations.of(context);
      final theme = Theme.of(context);
      final months = (_agendaTo.difference(_agendaFrom).inDays / 30).round();
      return RefreshIndicator(
        onRefresh: _refresh,
        child: LayoutBuilder(
          builder: (context, box) => SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: box.maxHeight),
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(Space.xl),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(AppIcons.event_available, size: 48, color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.5)),
                    const SizedBox(height: Space.m),
                    Text(
                      // Показали дальше — до какого числа пусто (раньше —
                      // «Нет событий на этот день»).
                      months == 2
                          ? l10n.tr('calFree2Months')
                          : l10n.tr('calFreeUntil').replaceAll(
                              '{date}', DateFormat('d MMMM yyyy', l10n.localeCode).format(_agendaTo)),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: Space.l),
                    FilledButton.tonalIcon(
                      onPressed: () => _createAt(null),
                      icon: const Icon(AppIcons.add),
                      label: Text(l10n.tr('newMeeting')),
                    ),
                    const SizedBox(height: Space.s),
                    TextButton(
                      onPressed: () => setState(() => _agendaTo = _agendaTo.add(const Duration(days: 60))),
                      child: Text(l10n.tr('calShowMore')),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: AgendaView(
        controller: _agendaScroll,
        from: _agendaFrom,
        to: _agendaTo,
        events: events,
        accountColors: ref.watch(accountColorsProvider),
        isRussian: ru,
        now: now,
        onEventTap: _open,
        onEventLongPress: _quickActions,
        onLoadEarlier: () => setState(() => _agendaFrom = _agendaFrom.subtract(const Duration(days: 30))),
        onLoadMore: () => setState(() => _agendaTo = _agendaTo.add(const Duration(days: 60))),
        onEmptyDayTap: (d) => _jumpTo(d, view: CalendarDefaultView.day),
      ),
    );
  }

  // ── Месяц ──
  Widget _month(ModuleSettings mod, bool ru, DateTime now, AppLocalizations l10n) {
    return Column(
      children: [
        Expanded(
          flex: 11,
          child: PageView.builder(
            key: ValueKey('month_$_pagerGeneration'),
            controller: _pager,
            onPageChanged: (p) => setState(() {
              _anchor = _pageStart(CalendarDefaultView.month, p);
              final pending = _pendingMonthDay;
              _pendingMonthDay = null;
              // Выбранный день — нажатый день соседнего месяца; иначе сегодня,
              // если он в этом месяце, иначе 1-е.
              _selectedDay = pending != null && MonthGridView.monthShift(_anchor, pending) == 0
                  ? pending
                  : (now.year == _anchor.year && now.month == _anchor.month)
                      ? CalendarViewUtils.dayOf(now)
                      : _anchor;
            }),
            itemBuilder: (context, page) {
              final month = _pageStart(CalendarDefaultView.month, page);
              final gs = MonthGridView.gridStart(month, mod.weekStartDay);
              final range = (from: gs, to: gs.add(const Duration(days: 42)));
              return Consumer(builder: (context, ref, _) {
                final events = ref.watch(calendarEventsProvider(range)).value ?? const <CalendarEvent>[];
                return MonthGridView(
                  month: month,
                  events: events,
                  weekStartDay: mod.weekStartDay,
                  showWeekNumbers: mod.showWeekNumbers,
                  isRussian: ru,
                  selectedDay: _selectedDay,
                  now: now,
                  accountColors: ref.watch(accountColorsProvider),
                  onDaySelected: (d) {
                    HapticFeedback.selectionClick();
                    // День прошлого или следующего месяца (замечание владельца
                    // 29.11.2026: «нельзя нажать на предыдущий месяц или
                    // следующий») — листаем к его месяцу, день выбран.
                    final shift = MonthGridView.monthShift(month, d);
                    if (shift != 0) {
                      _pendingMonthDay = d;
                      setState(() => _selectedDay = d);
                      Motion.toPage(context, _pager, page + shift);
                      return;
                    }
                    if (_selectedDay != null && CalendarViewUtils.sameDay(d, _selectedDay!)) {
                      // Второе нажатие на выбранный день — его сетка времени.
                      _jumpTo(d, view: CalendarDefaultView.day);
                      return;
                    }
                    setState(() => _selectedDay = d);
                  },
                );
              });
            },
          ),
        ),
        const Divider(height: 1),
        Expanded(flex: 8, child: _selectedDayList(ru, now, l10n)),
      ],
    );
  }

  Widget _selectedDayList(bool ru, DateTime now, AppLocalizations l10n) {
    final day = _selectedDay ?? _anchor;
    final theme = Theme.of(context);
    final range = (from: day, to: day.add(const Duration(days: 1)));
    final events = CalendarViewUtils.eventsForDay(
        ref.watch(calendarEventsProvider(range)).value ?? const <CalendarEvent>[], day);
    final colors = ref.watch(accountColorsProvider);
    final locale = l10n.localeCode;
    return ListView(
      padding: EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, AppBottomBar.scrollEnd(context, 96)),
      children: [
        // День — полосой, как разделы в остальном приложении.
        SettingsSectionTitle(
          DateFormat('EEEE, d MMMM', locale).format(day),
          trailing: TextButton.icon(
            onPressed: () => _createAt(DateTime(day.year, day.month, day.day, 9), dayOnly: true),
            icon: const Icon(AppIcons.add, size: Sizes.iconInline),
            label: Text(l10n.tr('add')),
          ),
        ),
        LiveRows(
          scope: day,
          builder: (context, rows) => rows.isEmpty
              ? Padding(
                  padding: const EdgeInsets.symmetric(vertical: 20),
                  child: Center(
                    child: Text(l10n.tr('noEventsThisDay'),
                        style: theme.textTheme.bodyMedium?.copyWith(color: theme.hintColor)),
                  ),
                )
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
          rows: [
        for (final e in events)
          LiveRow('${e.accountId}|${e.id}', twin: (e.accountId, e.title, e.startTime), EventTile(
            event: e,
            day: day,
            color: eventColor(e, colors),
            isRussian: ru,
            now: now,
            onTap: () => _open(e),
            onLongPress: () => _quickActions(e),
          )),
          ],
        ),
      ],
    );
  }

  // ── Заголовок и подписи ──
  String _title(CalendarDefaultView view, AppLocalizations l10n) {
    final locale = l10n.localeCode;
    final now = DateTime.now();
    switch (view) {
      case CalendarDefaultView.agenda:
        return l10n.tr('viewAgenda');
      case CalendarDefaultView.day:
        final fmt = _anchor.year == now.year ? 'd MMMM' : 'd MMMM yyyy';
        return DateFormat(fmt, locale).format(_anchor);
      case CalendarDefaultView.threeDay:
      case CalendarDefaultView.week:
        final end = _anchor.add(Duration(days: _daysOf(view) - 1));
        if (end.month == _anchor.month) {
          return capitalize(DateFormat('LLLL yyyy', locale).format(_anchor));
        }
        return '${capitalize(DateFormat('LLL', locale).format(_anchor))} – ${DateFormat('LLL yyyy', locale).format(end)}';
      case CalendarDefaultView.month:
        return capitalize(DateFormat('LLLL yyyy', locale).format(_anchor));
    }
  }

  /// Период под заголовком «Календарь»: у «Расписания» — месяц начала.
  String _period(CalendarDefaultView view, AppLocalizations l10n) => view == CalendarDefaultView.agenda
      ? capitalize(DateFormat('LLLL yyyy', l10n.localeCode).format(_agendaFrom))
      : _title(view, l10n);

  /// Ближайшие события (две недели) — колонка справа на широком экране.
  Widget _upcoming(bool ru, DateTime now, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final today = CalendarViewUtils.dayOf(now);
    final range = (from: today, to: today.add(const Duration(days: 14)));
    final events = (ref.watch(calendarEventsProvider(range)).value ?? const <CalendarEvent>[])
        .where((e) => e.endTime.toLocal().isAfter(now))
        .toList();
    final colors = ref.watch(accountColorsProvider);
    final locale = l10n.localeCode;
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs),
        child: Text(l10n.tr('upcoming'), style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
      ),
    ];
    // Пусто — про две недели колонки (2.6.8: было «Нет событий на этот
    // день» — фраза от вида «День»).
    if (events.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Text(l10n.tr('calFree2Weeks'),
            style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
      ));
    }
    for (var d = today; d.isBefore(range.to); d = DateTime(d.year, d.month, d.day + 1)) {
      final day = CalendarViewUtils.eventsForDay(events, d);
      if (day.isEmpty) continue;
      final label = CalendarViewUtils.sameDay(d, today)
          ? l10n.tr('today')
          : CalendarViewUtils.sameDay(d, today.add(const Duration(days: 1)))
              ? l10n.tr('tomorrow')
              : capitalize(DateFormat('EEEE, d MMMM', locale).format(d));
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(Space.s, Space.m, Space.s, Space.xs),
        child: Text(label,
            style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.onSurfaceVariant, fontWeight: FontWeight.w600)),
      ));
      for (final e in day) {
        children.add(EventTile(
          event: e,
          day: d,
          color: eventColor(e, colors),
          isRussian: ru,
          now: now,
          onTap: () => _open(e),
          onLongPress: () => _quickActions(e),
        ));
      }
    }
    return ListView(
      key: const ValueKey('calendar_upcoming'),
      padding: const EdgeInsets.fromLTRB(Space.s, 0, Space.s, 96),
      children: children,
    );
  }

  String _viewLabel(CalendarDefaultView v, AppLocalizations l10n) => switch (v) {
        CalendarDefaultView.agenda => l10n.tr('viewAgenda'),
        CalendarDefaultView.day => l10n.tr('viewDay'),
        CalendarDefaultView.threeDay => l10n.tr('view3Days'),
        CalendarDefaultView.week => l10n.tr('viewWeek'),
        CalendarDefaultView.month => l10n.tr('viewMonth'),
      };

  // ── Действия ──
  Future<void> _refresh() async {
    unawaited(HapticFeedback.mediumImpact());
    // Ручное обновление — календари CalDAV выгружаются целиком, даже если
    // метка изменений на сервере та же.
    for (final a in ref.read(accountsProvider)) {
      await DavPimService.invalidateTags(a.id);
    }
    // Календарь, который раньше не отозвался (не было VPN), — искать сейчас.
    await AccountServices.retryNow();
    // Календари — без 15-минутной паузы DAV (журнал пользователя 22.11.2026:
    // встреча из Google не появлялась после «обновить»).
    final sync = ref.read(syncServiceProvider)..forcePimAll();
    await sync.syncAll();
  }

  Future<void> _pickDate(AppLocalizations l10n) async {
    final picked = await showWheelDatePicker(context,
        initial: _selectedDay ?? _anchor, first: DateTime(2000), last: DateTime(2100));
    if (picked != null && mounted) _jumpTo(picked);
  }

  /// Создать в календаре: встречу или задачу (замечание 10.10.2026 —
  /// из календаря создавалась только встреча). Время ячейки — начало встречи
  /// или срок задачи.
  Future<void> _createAt(DateTime? start, {bool dayOnly = false}) async {
    final l10n = AppLocalizations.of(context);
    final kind = await showActionSheet<String>(context, items: [
      ActionSheetItem(icon: AppIcons.event, label: l10n.tr('createMeeting'), value: 'event'),
      ActionSheetItem(
          icon: AppIcons.add_task, label: l10n.tr('newTask'), subtitle: l10n.tr('newTaskHint'), value: 'task'),
    ]);
    if (kind == null || !mounted) return;
    if (kind == 'task') {
      final now = DateTime.now();
      final day = start ?? _selectedDay ?? now;
      // Ячейка времени — срок со временем; кнопка дня — срок на день.
      final due = start != null && !dayOnly ? start : DateTime(day.year, day.month, day.day);
      // Задача одной фразой (1.10.2), потом карточка с заполненными полями.
      unawaited(showQuickTaskSheet(context, day: day, due: due));
      return;
    }
    // Встреча — сразу редактор (1.10.2: «Встреча одной фразой» убрана по
    // просьбе владельца).
    if (start == null) {
      unawaited(context.push('/create-event'));
      return;
    }
    unawaited(context.push('/create-event', extra: {
      'start': start,
      'end': start.add(Duration(minutes: _defaultDuration)),
    }));
  }

  /// Длительность новой встречи по умолчанию — 30 минут, как в Outlook (1.6.8).
  int get _defaultDuration => 30;

  /// Нажатие на событие: встреча — целиком; задача — в «Напоминаниях»;
  /// письмо с напоминанием — само письмо.
  void _open(CalendarEvent e) {
    HapticFeedback.selectionClick();
    if (isTaskItem(e)) {
      // Задача открывается здесь же, карточкой поверх календаря: календарь и
      // задачи — один план дня (раньше — переход в раздел «Задачи»).
      unawaited(_openTask(e));
      return;
    }
    if (isMailItem(e)) {
      context.push(mailOpenPath(context, e.id.substring(mailPrefix.length), accountId: e.accountId));
      return;
    }
    // Поручение — его карточка.
    if (isAssignItem(e)) {
      context.push('/assignments/${e.id.substring(assignPrefix.length)}');
      return;
    }
    // Приглашение без ответа — письмо с «Принять / Под вопросом / Отклонить».
    if (isInviteItem(e)) {
      context.push(mailOpenPath(context, e.id.substring(invitePrefix.length), accountId: e.accountId));
      return;
    }
    // Широкий экран: встреча открывается справа, календарь остаётся виден.
    if (_bodyWidth >= Breakpoints.tablet) {
      setState(() => _pane = (e.id, e.accountId));
      return;
    }
    context.push(eventDetailsPath(e.id, accountId: e.accountId));
  }

  /// Долгое нажатие: быстрые действия без открытия встречи.
  /// 1.6.47: карточка встречи «как в Telegram» (кнопки под ней, «Ещё» —
  /// все действия по группам здесь же, 1.6.49+95); приглашение без ответа —
  /// карточка письма с «Принять / Под вопросом / Отклонить».
  Future<void> _quickActions(CalendarEvent e) async {
    if (isTaskItem(e)) {
      await _taskActions(e);
      return;
    }
    if (isInviteItem(e)) {
      await _invitePeek(e);
      return;
    }
    // Поручение — та же карточка с быстрыми действиями, что в «Поручениях».
    if (isAssignItem(e)) {
      final id = e.id.substring(assignPrefix.length);
      final v = (ref.read(assignmentsProvider).value ?? const <AssignmentView>[]).where((x) => x.id == id).firstOrNull;
      if (v == null) {
        _open(e);
        return;
      }
      await showAssignmentPeek(context, ref, v, anchor: peekAnchorAtFinger(context));
      return;
    }
    if (!isRealEvent(e)) {
      _open(e);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    await showEventPeek(
      context,
      ref,
      e,
      color: eventColor(e, ref.read(accountColorsProvider)),
      onOpen: () => _open(e),
      onDuplicate: () => _duplicate(e),
    );
  }

  /// Приглашение без ответа (письмо) — карточка письма с ответом.
  Future<void> _invitePeek(CalendarEvent e) async {
    final l10n = AppLocalizations.of(context);
    final row = await ref.read(databaseProvider).getEmailById(e.id.substring(invitePrefix.length), accountId: e.accountId);
    if (!mounted) return;
    if (row == null) {
      _open(e);
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    final email = emailModelFromRow(row);
    final account = ref.read(accountsProvider).where((a) => a.id == e.accountId).firstOrNull;
    await showMailPeek(
      context,
      email: email,
      anchor: peekAnchorAtFinger(context),
      previewLines: 2,
      onOpen: () => _open(e),
      actions: [
        if (account != null && peekCanRespondInvite(account, email))
          ...peekInviteActions(context, ref, account, email, l10n),
        PeekAction(icon: AppIcons.mail, label: l10n.tr('ntfOpen'), onTap: () => _open(e)),
      ],
    );
  }

  void _duplicate(CalendarEvent e) => context.push('/create-event', extra: {'duplicate': e});

  Future<void> _openTask(CalendarEvent e) async {
    final id = e.id.substring(taskPrefix.length);
    final db = ref.read(databaseProvider);
    final row = await (db.select(db.tasks)
          ..where((t) => t.id.equals(id) & t.accountId.equals(e.accountId)))
        .getSingleOrNull();
    if (!mounted) return;
    if (row == null) {
      context.go(tasksPath(openTaskId: id, accountId: e.accountId));
      return;
    }
    await showTaskEditor(context, task: taskFromRow(row), accountId: row.accountId);
  }

  /// Долгое нажатие на задачу: выполнено, открыть, удалить.
  Future<void> _taskActions(CalendarEvent e) async {
    final l10n = AppLocalizations.of(context);
    final id = e.id.substring(taskPrefix.length);
    final a = await showActionSheet<String>(
      context,
      title: e.title,
      leading: const Icon(AppIcons.task_alt),
      items: [
        ActionSheetItem(icon: AppIcons.check_circle, label: l10n.tr('taskMarkDone'), value: 'done'),
        ActionSheetItem(icon: AppIcons.open_in_full, label: l10n.tr('ntfOpen'), value: 'open'),
        ActionSheetItem(icon: AppIcons.delete, label: l10n.delete, value: 'delete', destructive: true),
      ],
    );
    if (a == null || !mounted) return;
    final actions = ref.read(taskActionsProvider);
    switch (a) {
      case 'done':
        await actions.setDone(e.accountId, id, true);
      case 'open':
        await _openTask(e);
      case 'delete':
        // «Вернуть» — как в разделе «Задачи» (26.12.2026).
        await deleteTaskWithUndo(actions, e.accountId, id, AppLocalizations.of(context));
    }
  }

  /// «Календари»: ящики (галочка — показывать) и слои.
  void _showCalendars(AppLocalizations l10n) {
    showAppSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Consumer(
        builder: (ctx, ref, _) {
          final scope = ref.watch(calendarScopeProvider);
          final hidden = ref.watch(calendarHiddenAccountsProvider);
          final layers = ref.watch(calendarLayersProvider);
          final layersN = ref.read(calendarLayersProvider.notifier);
          final theme = Theme.of(ctx);
          return SafeArea(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, Space.s, Space.s, 0),
                    child: Row(children: [
                      Expanded(child: Text(l10n.tr('calendarsTitle'), style: theme.textTheme.titleMedium)),
                      if (hidden.isNotEmpty)
                        TextButton(
                          onPressed: () => ref.read(calendarHiddenAccountsProvider.notifier).setHidden(const {}),
                          child: Text(l10n.tr('calShowAll')),
                        ),
                    ]),
                  ),
                  SwitchListTile(
                    value: ref.watch(calendarHubProvider),
                    onChanged: (v) => ref.read(calendarHubProvider.notifier).set(v),
                    secondary: const Icon(AppIcons.calendar_month),
                    title: Text(l10n.tr('calHubAll')),
                    subtitle: Text(l10n.tr('calHubAllDesc')),
                  ),
                  for (final a in scope)
                    CheckboxListTile(
                      value: !hidden.contains(a.id),
                      onChanged: (_) => ref.read(calendarHiddenAccountsProvider.notifier).toggle(a.id),
                      activeColor: Color(a.colorValue),
                      secondary: CircleAvatar(radius: 7, backgroundColor: Color(a.colorValue)),
                      // Название ящика («Работа», «Семья»), если задано.
                      title: Text(AccountLabels.current[a.id] ?? (a.displayName.isNotEmpty ? a.displayName : a.email)),
                      subtitle: a.displayName.isNotEmpty || AccountLabels.current[a.id] != null ? Text(a.email) : null,
                    ),
                  const Divider(),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, Space.s, 20, Space.xs),
                    child: Text(l10n.tr('calendarLayers'), style: theme.textTheme.titleMedium),
                  ),
                  CheckboxListTile(
                    value: layers.showTasks,
                    onChanged: (v) => layersN.set(layers.copyWith(showTasks: v ?? false)),
                    secondary: const Icon(AppIcons.check_circle),
                    title: Text(l10n.tr('layerTasks')),
                  ),
                  CheckboxListTile(
                    value: layers.showFlaggedMail,
                    onChanged: (v) => layersN.set(layers.copyWith(showFlaggedMail: v ?? false)),
                    secondary: const Icon(AppIcons.flag),
                    title: Text(l10n.tr('layerFlaggedMail')),
                    subtitle: Text(l10n.tr('layerFlaggedMailHint')),
                  ),
                  CheckboxListTile(
                    value: layers.showAssignments,
                    onChanged: (v) => layersN.set(layers.copyWith(showAssignments: v ?? false)),
                    secondary: const Icon(AppIcons.assignment_ind),
                    title: Text(l10n.tr('assignments')),
                  ),
                  ListTile(
                    leading: const Icon(AppIcons.settings),
                    title: Text(l10n.tr('calendarSettings')),
                    onTap: () {
                      Navigator.pop(ctx);
                      context.push('/settings/calendar');
                    },
                  ),
                  const SizedBox(height: Space.s),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Поиск по всем событиям в базе (видимых ящиков), не только по окну.
  Future<void> _openSearch(AppLocalizations l10n) async {
    final picked = await showSearch<CalendarEvent?>(
      context: context,
      delegate: _EventSearchDelegate(
        db: ref.read(databaseProvider),
        accountIds: ref.read(calendarVisibleAccountIdsProvider),
        l10n: l10n,
      ),
    );
    if (picked != null && mounted) _open(picked);
  }
}

class _EventSearchDelegate extends SearchDelegate<CalendarEvent?> {
  _EventSearchDelegate({required this.db, required this.accountIds, required this.l10n});

  final AppDatabase db;
  final List<String> accountIds;
  final AppLocalizations l10n;

  Future<List<CalendarEvent>> _search(String q) {
    return db.searchEvents(q, accountIds);
  }

  @override
  List<Widget> buildActions(BuildContext context) => [
        if (query.isNotEmpty) IconButton(tooltip: MaterialLocalizations.of(context).deleteButtonTooltip, icon: const Icon(AppIcons.clear), onPressed: () => query = ''),
      ];

  @override
  Widget buildLeading(BuildContext context) =>
      IconButton(tooltip: MaterialLocalizations.of(context).backButtonTooltip, icon: const Icon(AppIcons.arrow_back), onPressed: () => close(context, null));

  @override
  Widget buildResults(BuildContext context) => _list(context);

  @override
  Widget buildSuggestions(BuildContext context) => _list(context);

  Widget _list(BuildContext context) {
    final q = query.trim();
    if (q.length < 2) {
      return EmptyState(icon: AppIcons.search, title: l10n.tr('calendarSearchHint'));
    }
    final locale = l10n.localeCode;
    final now = DateTime.now();
    return FutureBuilder<List<CalendarEvent>>(
      future: _search(q),
      builder: (context, snap) {
        if (!snap.hasData) return const LoadingCenter();
        final results = snap.data!;
        if (results.isEmpty) return EmptyState(icon: AppIcons.search, title: l10n.tr('recipientSearchNone'));
        // Сначала будущие (ближайшие сверху), затем прошедшие.
        final future = results.where((e) => e.endTime.isAfter(now)).toList()
          ..sort((a, b) => a.startTime.compareTo(b.startTime));
        final past = results.where((e) => !e.endTime.isAfter(now)).toList();
        final all = [...future, ...past];
        return ListView.builder(
          itemCount: all.length,
          itemBuilder: (ctx, i) {
            final e = all[i];
            final dateStr = e.isAllDay
                ? DateFormat('d MMM yyyy', locale).format(e.startTime.toLocal())
                : ClockFormat.at('d MMM yyyy', locale).format(e.startTime.toLocal());
            return ListTile(
              leading: Icon(e.endTime.isAfter(now) ? AppIcons.event : AppIcons.event_available,
                  color: e.endTime.isAfter(now) ? null : Theme.of(ctx).hintColor),
              title: Text(e.title, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                (e.location ?? '').isEmpty ? dateStr : '$dateStr · ${e.location}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onTap: () => close(context, e),
            );
          },
        );
      },
    );
  }
}

/// Строка ящиков календаря («хаб»): цветная метка — календарь ящика виден,
/// серая — выключен. Нажатие — включить/выключить, долгое — только этот.
/// Один ящик — строки нет.
class _AccountChips extends ConsumerWidget {
  final AppLocalizations l10n;
  const _AccountChips({required this.l10n});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(calendarScopeProvider);
    if (scope.length < 2) return const SizedBox.shrink();
    final hidden = ref.watch(calendarHiddenAccountsProvider);
    final n = ref.read(calendarHiddenAccountsProvider.notifier);
    final theme = Theme.of(context);
    final allOff = scope.every((a) => hidden.contains(a.id));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: UiZoom.tap(context),
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: Space.l),
            children: [
              for (final a in scope)
                Padding(
                  padding: const EdgeInsets.only(right: Space.s),
                  // Без подсказки (tooltip): её долгое нажатие перехватывало
                  // «только этот».
                  child: GestureDetector(
                    onLongPress: () => n.setHidden({for (final o in scope) if (o.id != a.id) o.id}),
                    onSecondaryTapUp: secondaryAsHold(() => n.setHidden({for (final o in scope) if (o.id != a.id) o.id})),
                    child: FilterChip(
                      showCheckmark: false,
                      selected: !hidden.contains(a.id),
                      onSelected: (_) => n.toggle(a.id),
                      // Портрет ящика с кольцом его цвета (1.10.3); скрытый —
                      // бледный, с серым кольцом.
                      avatar: Opacity(
                        opacity: hidden.contains(a.id) ? 0.45 : 1,
                        child: AccountAvatar(
                          account: a,
                          radius: 8,
                          ringColor: hidden.contains(a.id) ? theme.colorScheme.outlineVariant : null,
                        ),
                      ),
                      label: Text(
                        a.displayName.trim().isNotEmpty ? a.displayName.trim() : a.email.split('@').first,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (allOff)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs),
            child: Text(l10n.tr('calNoneVisible'),
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ),
      ],
    );
  }
}

/// «Ждут ответа: N» — приглашения на встречи без ответа (1.6.33, просьба
/// 18.10.2026: «даже если они не на сегодня»). Полоса над сеткой; одно
/// приглашение — нажатие открывает письмо с кнопками «Принять / Под вопросом
/// / Отклонить», несколько — список. Нет приглашений — полосы нет.
class _PendingInvitesBar extends ConsumerWidget {
  final AppLocalizations l10n;
  const _PendingInvitesBar({required this.l10n});

  static String _when(Email m, String locale, AppLocalizations l10n) {
    final meet = EmailMeeting.parse(m.meetingJson);
    final s = meet?.start;
    if (s == null) return '';
    final now = DateTime.now();
    final day = DateFormat(s.year == now.year ? 'EEE, d MMM' : 'EEE, d MMM yyyy', locale).format(s);
    if (meet!.allDay) return '$day · ${l10n.tr('allDay')}';
    final e = meet.end;
    final t = ClockFormat.time(locale);
    return e == null ? '$day, ${t.format(s)}' : '$day, ${t.format(s)}–${t.format(e)}';
  }

  static String _subject(Email m, AppLocalizations l10n) =>
      m.subject.trim().isEmpty ? l10n.tr('noSubject') : m.subject.trim();

  static String _who(Email m) {
    final n = (m.fromName ?? '').trim();
    return n.isNotEmpty ? n : m.fromEmail;
  }

  void _openMail(BuildContext context, Email m) =>
      context.push(mailOpenPath(context, m.id, accountId: m.accountId));

  Future<void> _showAll(BuildContext context, List<Email> list) async {
    final locale = l10n.localeCode;
    // Карточкой (1.8.8), как меню «⋮»: приглашение — открыть письмо.
    final i = await showChoiceSheet<int>(
      context,
      title: l10n.tr('invitesPendingTitle'),
      entries: [
        for (final (i, m) in list.indexed)
          AppMenuEntry(
            value: i,
            icon: AppIcons.event_available,
            label: _subject(m, l10n),
            subtitle: [_when(m, locale, l10n), _who(m)].where((x) => x.isNotEmpty).join(' · '),
          ),
      ],
    );
    if (i != null && context.mounted) _openMail(context, list[i]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(pendingInvitesProvider).value ?? const <Email>[];
    if (list.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final first = list.first;
    final title = list.length == 1
        ? _subject(first, l10n)
        : l10n.tr('invitesPendingN').replaceAll('{n}', '${list.length}');
    final sub = list.length == 1
        ? [l10n.tr('invitePendingOne'), _when(first, l10n.localeCode, l10n)].where((x) => x.isNotEmpty).join(' · ')
        : '${l10n.tr('invitesPendingNext')}: ${_subject(first, l10n)} · ${_when(first, l10n.localeCode, l10n)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.xs),
      child: Material(
        color: scheme.primaryContainer.withValues(alpha: 0.55),
        borderRadius: Radii.fieldAll,
        child: InkWell(
          borderRadius: Radii.fieldAll,
          onTap: () => list.length == 1 ? _openMail(context, first) : _showAll(context, list),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
            child: Row(children: [
              Icon(AppIcons.event_available, color: scheme.primary),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  Text(sub,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                ]),
              ),
              Icon(AppIcons.chevron_right, color: scheme.onSurfaceVariant),
            ]),
          ),
        ),
      ),
    );
  }
}

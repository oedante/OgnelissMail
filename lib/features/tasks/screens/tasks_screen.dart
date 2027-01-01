// lib/features/tasks/screens/tasks_screen.dart
// Задачи и напоминания (переработано 07.10.2026 по образцу Microsoft To Do и
// Google Tasks):
//  · умные списки: «Мой день», «Запланировано», «Важное», «Все», «Письма»
//    (письма с «Напомнить» и «нет ответа»), «Выполнено»;
//  · круглая отметка «выполнено», звезда «важное», свайп вправо — выполнить,
//    влево — удалить (с «Отменить»);
//  · у задачи отдельно срок и напоминание, повтор, подзадачи — в карточке
//    задачи (нажатие), а не в меню по долгому нажатию;
//  · быстрое добавление одной строкой: «Позвонить завтра в 15:00 !»;
//  · список обновляется сам (поток из базы) — синхронизация, кнопка
//    «Выполнено» в уведомлении и календарь видны сразу.

import 'dart:math' as math;

import '../../../services/mail/flag_due.dart';
import '../../../widgets/common/section_search_button.dart';
import '../../../widgets/ui/section_band.dart';
import 'dart:async';
import 'package:drift/drift.dart' hide Column;
import '../../../core/theme/app_icons.dart';
import 'package:material_ui/material_ui.dart';
import '../../../widgets/navigation/panel_requests.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/ui/empty_state.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/navigation/app_router.dart' show mailOpenPath;
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ogneliss_look.dart';
import '../../../data/database/app_database.dart';
import '../../../data/models/task_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/sync/sync_service.dart';
import '../../../services/mail/email_actions_service.dart' show emailActionsProvider;
import '../../../services/tasks/task_actions_service.dart';
import '../../../widgets/common/shared_mailbox_badge.dart';
import '../../../widgets/common/peek_card.dart';
import '../../../widgets/common/dictation_strip.dart';
import '../widgets/task_peek.dart';
import '../../../widgets/common/quick_long_press.dart';
import '../../calendar/calendar_data.dart' show calendarScopeProvider, capitalize;
import '../../../services/accounts/account_labels.dart' show accountLabelsProvider;
import '../../mail/providers/mail_providers.dart';
import '../../mail/widgets/email_list_tile.dart' show EmailListTile;
import '../../settings/providers/module_settings_provider.dart';
import '../task_quick_parser.dart';
import '../widgets/task_editor_sheet.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/common/adaptive_layout.dart';
import '../../../widgets/common/inline_notice.dart' show showInlineNotice;
import '../../../widgets/ui/app_menu_button.dart';
import '../../../core/errors/error_text.dart';
import '../task_undo.dart';
import '../../../widgets/ui/unsaved_guard.dart';
import '../../../core/utils/clock_format.dart';
import '../../../widgets/common/bottom_notices.dart';
import '../../../widgets/common/ui_zoom.dart';
import '../../../widgets/ui/motion_widgets.dart';

/// Умные списки.
enum TaskList { myDay, planned, important, all, mail, completed }

/// Задачи ящиков текущей области (как у почты и календаря) — поток.
final tasksStreamProvider = StreamProvider.autoDispose<List<TaskModel>>((ref) {
  final db = ref.watch(databaseProvider);
  final ids = [for (final a in ref.watch(calendarScopeProvider)) a.id];
  ref.watch(tasksRevisionProvider);
  if (ids.isEmpty) return Stream.value(const <TaskModel>[]);
  return (db.select(db.tasks)..where((t) => t.accountId.isIn(ids)))
      .watch()
      .map((rows) => rows.map(taskFromRow).toList());
});

/// Письма с напоминанием («Напомнить») или контролем ответа.
final mailRemindersProvider = StreamProvider.autoDispose<List<Email>>((ref) {
  final db = ref.watch(databaseProvider);
  final ids = [for (final a in ref.watch(calendarScopeProvider)) a.id];
  if (ids.isEmpty) return Stream.value(const <Email>[]);
  // Без текстов писем (15.11.2026): поток перечитывается при каждом
  // изменении таблицы писем, а строки с телами копировались в основной поток.
  return db
      .emailsLight((e) => e.accountId.isIn(ids) & (e.remindAt.isNotNull() | e.followUpAt.isNotNull()), limit: 200)
      .watch();
});

class TasksScreen extends ConsumerStatefulWidget {
  /// Открыть карточку задачи (из уведомления или календаря).
  final String? openTaskId;
  final String? openAccountId;
  /// Сразу открыть новое напоминание (быстрое действие на значке).
  final bool openNew;
  /// Фраза нового напоминания от Siri или Ассистента (1.9.x): «позвонить
  /// маме завтра в 10» — разбирается, как строка быстрого ввода.
  final String? openText;
  const TasksScreen({super.key, this.openTaskId, this.openAccountId, this.openNew = false, this.openText});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  /// Карточка задачи в правой панели (планшет, iPad, широкое окно).
  ({TaskModel? task, ParsedTask? draft, String? accountId, int gen})? _pane;
  int _paneGen = 0;
  /// Ширина области содержимого при последней сборке (без боковой
  /// навигации): по ней решается, поместится ли панель справа.
  double _bodyWidth = 0;

  /// Открыть карточку: на широком экране — справа от списка, на телефоне —
  /// снизу листом (как раньше).
  Future<void> _openEditor({TaskModel? task, ParsedTask? draft, String? accountId}) async {
    if (_bodyWidth >= Breakpoints.tablet) {
      // Та же задача уже открыта и правится — не сбрасывать.
      if (task != null && _pane?.task?.id == task.id && _paneDirty.value) return;
      if (!await _leavePane()) return;
      setState(() => _pane = (task: task, draft: draft, accountId: accountId, gen: ++_paneGen));
      return;
    }
    await showTaskEditor(context, task: task, draft: draft, accountId: accountId);
  }

  final _paneDirty = TaskEditorDirty();

  /// Карточку справа можно убрать: правок нет или человек согласился их
  /// потерять. Раньше выбор другой задачи терял набранное молча.
  Future<bool> _leavePane() async {
    if (_pane == null || !_paneDirty.value) return true;
    final leave = await confirmLeaveUnsaved(context);
    return leave && mounted;
  }

  static const _kList = 'tasks_last_list';

  late TaskList _list;
  bool _searchActive = false;
  String _search = '';
  final _searchCtrl = TextEditingController();
  /// Смахнутые строки — скрыты до прихода обновления из базы.
  final Set<String> _hidden = {};
  String? _pendingOpen;
  String? _pendingOpenAccount;

  @override
  void initState() {
    super.initState();
    final saved = ref.read(sharedPrefsProvider).getInt(_kList);
    if (saved != null && saved >= 0 && saved < TaskList.values.length) {
      _list = TaskList.values[saved];
    } else {
      _list = switch (ref.read(moduleSettingsProvider).taskView) {
        TaskDefaultView.today => TaskList.myDay,
        TaskDefaultView.upcoming => TaskList.planned,
        TaskDefaultView.all => TaskList.all,
      };
    }
    // Список «Сегодня» убран (08.10.2026): задачи объединены с календарём, день
    // смотрят в режиме «День» календаря. Сохранённый выбор — на «Запланировано»
    // (там тоже есть «Просрочено» и «Сегодня»).
    if (_list == TaskList.myDay) _list = TaskList.planned;
    _pendingOpen = widget.openTaskId;
    _pendingOpenAccount = widget.openAccountId;
    if (widget.openNew) _openNewSoon();
  }

  void _openNewSoon() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final acc = widget.openAccountId;
      final text = widget.openText?.trim() ?? '';
      _openEditor(
        draft: text.isEmpty ? null : TaskQuickParser.parse(text),
        accountId: (acc != null && acc.isNotEmpty) ? acc : _defaultAccount(),
      );
    });
  }

  @override
  void didUpdateWidget(covariant TasksScreen old) {
    super.didUpdateWidget(old);
    // Экран уже открыт, а пришло быстрое действие — новое напоминание.
    if (widget.openNew && (!old.openNew || widget.openText != old.openText)) _openNewSoon();
    if (widget.openTaskId != null && widget.openTaskId != old.openTaskId) {
      _pendingOpen = widget.openTaskId;
      _pendingOpenAccount = widget.openAccountId;
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _setList(TaskList l) {
    HapticFeedback.selectionClick();
    setState(() => _list = l);
    ref.read(sharedPrefsProvider).setInt(_kList, l.index);
  }

  String _key(TaskModel t) => '${t.accountId}|${t.id}';

  @override
  Widget build(BuildContext context) {
    // «Новая задача» из центра нижней панели.
    ref.listen<int>(tasksAddRequestProvider, (_, _) => _openEditor(accountId: null));
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final async = ref.watch(tasksStreamProvider);
    final mail = ref.watch(mailRemindersProvider).value ?? const <Email>[];
    final mod = ref.watch(moduleSettingsProvider);

    final all = (async.value ?? const <TaskModel>[])
        .where((t) => !_hidden.contains(_key(t)))
        .where((t) => _search.isEmpty ||
            t.title.toLowerCase().contains(_search) ||
            (t.description ?? '').toLowerCase().contains(_search) ||
            t.tags.any((g) => g.toLowerCase().contains(_search)))
        .toList();

    // Открыть задачу, когда список загружен.
    if (_pendingOpen != null && async.hasValue) {
      final id = _pendingOpen!;
      final acc = _pendingOpenAccount;
      _pendingOpen = null;
      final t = (async.value ?? const <TaskModel>[])
          .where((x) => x.id == id && (acc == null || acc.isEmpty || x.accountId == acc))
          .firstOrNull;
      if (t != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _openEditor(task: t);
        });
      }
    }

    final counts = _counts(all, mail);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        title: _searchActive
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: InputDecoration(hintText: l10n.tr('search'), border: InputBorder.none, filled: false),
                onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
              )
            : Text(l10n.tasksLabel),
        actions: [
          if (_searchActive)
            IconButton(
              tooltip: l10n.tr('close'),
              icon: const Icon(AppIcons.close),
              onPressed: () => setState(() {
                _searchActive = false;
                _search = '';
                _searchCtrl.clear();
              }),
            )
          else
            SectionSearchButton(onTap: () => setState(() => _searchActive = true)),
          AppMenuButton<String>(
            onSelected: (v) async {
              switch (v) {
                case 'clear_done':
                  await _clearCompleted(l10n, all);
                  break;
                case 'settings':
                  if (mounted) unawaited(context.push('/settings/tasks'));
                  break;
              }
            },
            itemBuilder: (_) => [
              AppMenuEntry(value: 'clear_done', icon: AppIcons.delete_sweep, label: l10n.tr('clearCompleted')),
              AppMenuEntry(value: 'settings', icon: AppIcons.settings, label: l10n.tr('settings')),
            ],
          ),
        ],
      )),
      body: LayoutBuilder(builder: (context, c) {
        _bodyWidth = c.maxWidth;
        final list = _mainColumn(l10n, theme, counts, async, all, mail, mod);
        final pane = _pane;
        if (c.maxWidth < Breakpoints.tablet) return list;
        // Широкое окно — две колонки сразу, как в «Контактах» (просьба
        // владельца 12.11.2026: справа было пусто).
        if (pane == null) {
          final muted = theme.colorScheme.onSurfaceVariant;
          return Row(children: [
            Expanded(child: list),
            VerticalDivider(width: 1, thickness: 1, color: theme.dividerColor),
            SizedBox(
              width: (c.maxWidth * 0.42).clamp(340.0, 480.0),
              child: Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(AppIcons.check_box, size: 48, color: muted.withValues(alpha: 0.5)),
                  const SizedBox(height: Space.m),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.l),
                    child: Text(l10n.tr('taskSelectPrompt'),
                        textAlign: TextAlign.center, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                  ),
                  const SizedBox(height: Space.l),
                  FilledButton.tonalIcon(
                    onPressed: () => _openEditor(accountId: _defaultAccount()),
                    icon: const Icon(AppIcons.add),
                    label: Text(l10n.tr('newTask')),
                  ),
                ]),
              ),
            ),
          ]);
        }
        return Row(children: [
          Expanded(child: list),
          VerticalDivider(width: 1, thickness: 1, color: theme.dividerColor),
          SizedBox(
            width: (c.maxWidth * 0.42).clamp(340.0, 480.0),
            child: Column(children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: IconButton(
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  icon: const Icon(AppIcons.close),
                  onPressed: () async {
                    if (await _leavePane()) setState(() => _pane = null);
                  },
                ),
              ),
              Expanded(
                child: TaskEditor(
                  key: ValueKey('pane_${pane.gen}'),
                  task: pane.task,
                  draft: pane.draft,
                  accountId: pane.accountId,
                  dirty: _paneDirty,
                  onDone: () => setState(() => _pane = null),
                ),
              ),
            ]),
          ),
        ]);
      }),
      bottomNavigationBar: BottomObstacle(child: _QuickAddBar(
        list: _list,
        onOpenEditor: (draft) => _openEditor(draft: draft, accountId: _defaultAccount()),
        onAdd: _quickAdd,
        account: _defaultAccount,
      )),
    );
  }

  Widget _mainColumn(AppLocalizations l10n, ThemeData theme, Map<TaskList, int> counts, AsyncValue<List<TaskModel>> async,
      List<TaskModel> all, List<Email> mail, ModuleSettings mod) {
    return Column(
        children: [
          _listChips(l10n, counts),
          Expanded(
            child: async.when(
              loading: () => const LoadingCenter(),
              error: (e, _) => Center(child: Text(shownErrorText(e, l10n))),
              data: (_) => RefreshIndicator(
                onRefresh: () async {
                  unawaited(HapticFeedback.mediumImpact());
                  await ref.read(syncServiceProvider).syncAll();
                },
                child: _list == TaskList.mail
                    ? _mailList(l10n, theme, mail)
                    : _taskList(l10n, theme, all, mod),
              ),
            ),
          ),
        ],
      );
  }

  String? _defaultAccount() => ref.read(activeAccountProvider)?.id ?? ref.read(calendarScopeProvider).firstOrNull?.id;

  // ── Счётчики и вкладки ──
  Map<TaskList, int> _counts(List<TaskModel> all, List<Email> mail) {
    final now = DateTime.now();
    final active = all.where((t) => !t.isDone).toList();
    return {
      TaskList.myDay: active.where((t) => _inMyDay(t, now)).length,
      TaskList.planned: active.where((t) => t.dueDate != null || t.reminderAt != null).length,
      TaskList.important: active.where((t) => t.isFlagged).length,
      TaskList.all: active.length,
      TaskList.mail: mail.length,
      TaskList.completed: all.where((t) => t.isDone).length,
    };
  }

  static bool _inMyDay(TaskModel t, DateTime now) {
    final end = DateTime(now.year, now.month, now.day + 1);
    final due = t.dueDate?.toLocal();
    final rem = t.reminderAt?.toLocal();
    return (due != null && due.isBefore(end)) || (rem != null && rem.isBefore(end));
  }

  Widget _listChips(AppLocalizations l10n, Map<TaskList, int> counts) {
    final items = <(TaskList, IconData, String)>[
      (TaskList.planned, AppIcons.event_note, l10n.tr('planned')),
      (TaskList.important, AppIcons.star, l10n.tr('important')),
      (TaskList.all, AppIcons.all_inbox, l10n.tr('allTasks')),
      (TaskList.mail, AppIcons.mark_email_unread, l10n.tr('mailReminders')),
      (TaskList.completed, AppIcons.task_alt, l10n.tr('completed')),
    ];
    // Высота ряда растёт вместе с (ограниченным) шрифтом чипов — иначе
    // при крупном шрифте чипы обрезались снизу.
    return TextScaleCap.compact(child: Builder(builder: (context) => SizedBox(
      height: math.max(UiZoom.tap(context) + 2 * Space.xs, 36 + 16 * context.textScale),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: Space.xs),
        children: [
          for (final it in items)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 3),
              child: ChoiceChip(
                avatar: Icon(it.$2, size: 18),
                label: Text((counts[it.$1] ?? 0) > 0 ? '${it.$3} ${counts[it.$1]}' : it.$3),
                selected: _list == it.$1,
                showCheckmark: false,
                onSelected: (_) => _setList(it.$1),
              ),
            ),
        ],
      ),
    )));
  }

  // ── Список задач ──
  Widget _taskList(AppLocalizations l10n, ThemeData theme, List<TaskModel> all, ModuleSettings mod) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    // Конец недели — по календарю (с понедельника или воскресенья — как в
    // языке телефона), а не «через 7 дней» (4PDA, 28.11.2026: в субботу
    // задачи на понедельник–четверг стояли в «На этой неделе»).
    final weekEnd = weekEndAfter(today, MaterialLocalizations.of(context).firstDayOfWeekIndex);

    DateTime? when(TaskModel t) => t.dueDate?.toLocal() ?? t.reminderAt?.toLocal();
    int byWhen(TaskModel a, TaskModel b) {
      final wa = when(a), wb = when(b);
      if (wa == null && wb == null) {
        if (a.isFlagged != b.isFlagged) return a.isFlagged ? -1 : 1;
        return b.createdAt.compareTo(a.createdAt);
      }
      if (wa == null) return 1;
      if (wb == null) return -1;
      return wa.compareTo(wb);
    }

    bool overdue(TaskModel t) => TaskModel.dueOverdue(t.dueDate, now);

    final active = all.where((t) => !t.isDone).toList()..sort(byWhen);
    final sections = <(String, List<TaskModel>, Color?)>[];

    switch (_list) {
      case TaskList.myDay:
        final od = active.where(overdue).toList();
        final td = active.where((t) => !overdue(t) && _inMyDay(t, now)).toList();
        sections.add((l10n.tr('overdue'), od, AppColors.errorText(context)));
        sections.add((l10n.tr('today'), td, null));
        break;
      case TaskList.planned:
        final planned = active.where((t) => when(t) != null).toList();
        final od = planned.where(overdue).toList();
        final rest = planned.where((t) => !overdue(t)).toList();
        bool inDay(TaskModel t, DateTime a, DateTime b) {
          final w = when(t)!;
          return !w.isBefore(a) && w.isBefore(b);
        }
        sections.add((l10n.tr('overdue'), od, AppColors.errorText(context)));
        sections.add((l10n.tr('today'), rest.where((t) => when(t)!.isBefore(tomorrow)).toList(), null));
        sections.add((l10n.tr('tomorrow'), rest.where((t) => inDay(t, tomorrow, tomorrow.add(const Duration(days: 1)))).toList(), null));
        sections.add((l10n.tr('thisWeek'), rest.where((t) => inDay(t, tomorrow.add(const Duration(days: 1)), weekEnd)).toList(), null));
        // В последний день недели «завтра» — уже следующая неделя: она
        // начинается после «завтра», без повторов.
        final dayAfter = tomorrow.add(const Duration(days: 1));
        final nextStart = weekEnd.isAfter(dayAfter) ? weekEnd : dayAfter;
        final nextWeekEnd = weekEnd.add(const Duration(days: 7));
        sections.add((l10n.tr('flagNextWeek'), rest.where((t) => inDay(t, nextStart, nextWeekEnd)).toList(), null));
        sections.add((l10n.tr('deadline_later'), rest.where((t) => !when(t)!.isBefore(nextWeekEnd)).toList(), null));
        break;
      case TaskList.important:
        sections.add(('', active.where((t) => t.isFlagged).toList(), null));
        break;
      case TaskList.all:
        sections.add((l10n.tr('withDate'), active.where((t) => when(t) != null).toList(), null));
        sections.add((l10n.tr('noDueDate'), active.where((t) => when(t) == null).toList(), null));
        break;
      case TaskList.completed:
        final done = all.where((t) => t.isDone).toList()
          ..sort((a, b) => (b.completedAt ?? b.createdAt).compareTo(a.completedAt ?? a.createdAt));
        sections.add(('', done, null));
        break;
      case TaskList.mail:
        break;
    }

    final nonEmpty = sections.where((s) => s.$2.isNotEmpty).toList();
    if (nonEmpty.isEmpty) return _empty(l10n, theme);

    final accounts = ref.watch(accountsProvider);
    final labels = ref.watch(accountLabelsProvider);
    final multi = ref.watch(calendarScopeProvider).length > 1;
    final children = <Widget>[];
    for (final s in nonEmpty) {
      if (s.$1.isNotEmpty) {
        // Раздел — полосой, как в боковом меню (10.10.2026).
        children.add(SectionBand(title: s.$1, count: s.$2.length, color: s.$3));
      }
      for (final t in s.$2) {
        children.add(_TaskTile(
          key: ValueKey(_key(t)),
          task: t,
          l10n: l10n,
          mailbox: multi ? EmailListTile.accountMarkOf(accounts, t.accountId, labels: labels) : null,
          isShared: _isShared(t.accountId),
          onToggle: () => _toggle(t),
          onStar: () => ref.read(taskActionsProvider).toggleImportant(t.accountId, t.id),
          onTap: () => _openEditor(task: t),
          onDelete: () => _delete(t, l10n),
          onLongPress: (tileCtx) => _peek(tileCtx, t, l10n),
        ));
      }
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: Space.xl),
      children: children,
    );
  }

  /// Карточка задачи по удержанию (1.7.0, как у писем, встреч, контактов и
  /// заметок) — общая с «Моим днём» (task_peek.dart).
  void _peek(BuildContext tileCtx, TaskModel t, AppLocalizations l10n) => unawaited(showTaskPeek(
        context,
        ref,
        t,
        anchor: peekAnchorOf(tileCtx),
        onEdit: () => _openEditor(task: t),
        onToggleDone: () => unawaited(_toggle(t)),
        onDelete: () => unawaited(_delete(t, l10n)),
      ));

  bool _isShared(String accountId) =>
      ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull?.isSharedMailbox ?? false;

  Future<void> _toggle(TaskModel t) async {
    unawaited(HapticFeedback.lightImpact());
    final l10n = AppLocalizations.of(context);
    final actions = ref.read(taskActionsProvider);
    final done = !t.isDone;
    await actions.setDone(t.accountId, t.id, done);
    // Повторяющаяся задача: выполненная тут же появляется со следующим
    // сроком — объяснить, что произошло.
    if (done && t.isRepeating) showInlineNotice(l10n.tr('taskNextOccurrence'));
  }

  Future<void> _delete(TaskModel t, AppLocalizations l10n) async {
    setState(() => _hidden.add(_key(t)));
    await deleteTaskWithUndo(ref.read(taskActionsProvider), t.accountId, t.id, l10n);
    if (mounted) setState(() => _hidden.remove(_key(t)));
  }

  Future<void> _clearCompleted(AppLocalizations l10n, List<TaskModel> all) async {
    final done = all.where((t) => t.isDone).toList();
    if (done.isEmpty) return;
    final ok = await confirmDestructive(context,
        title: l10n.tr('clearCompleted'),
        message: l10n.tr('clearCompletedConfirm').replaceAll('{n}', '${done.length}'));
    if (!ok) return;
    final actions = ref.read(taskActionsProvider);
    for (final t in done) {
      await actions.delete(t.accountId, t.id);
    }
  }

  Future<void> _quickAdd(String text) async {
    final p = TaskQuickParser.parse(text);
    final accountId = _defaultAccount();
    if (accountId == null || p.title.isEmpty) return;
    unawaited(HapticFeedback.mediumImpact());
    // В «Мой день» без даты — срок сегодня; в «Важном» — важная.
    final due = p.due ?? (_list == TaskList.myDay ? DateTime(DateTime.now().year, DateTime.now().month, DateTime.now().day) : null);
    await ref.read(taskActionsProvider).create(
          accountId: accountId,
          title: p.title,
          dueDate: due,
          reminderAt: p.reminder,
          repeat: p.repeat,
          important: p.important || _list == TaskList.important,
        );
  }

  Widget _empty(AppLocalizations l10n, ThemeData theme) {
    final (icon, text) = switch (_list) {
      TaskList.myDay => (AppIcons.myDay, l10n.tr('myDayEmpty')),
      TaskList.planned => (AppIcons.event_note, l10n.tr('plannedEmpty')),
      TaskList.important => (AppIcons.star, l10n.tr('importantEmpty')),
      TaskList.completed => (AppIcons.task_alt, l10n.tr('completedEmpty')),
      TaskList.mail => (AppIcons.mark_email_unread, l10n.tr('mailRemindersEmpty')),
      TaskList.all => (AppIcons.check_box, l10n.tr('noTasks')),
    };
    return EmptyState(icon: icon, title: text, scrollable: true);
  }

  // ── Письма с напоминанием ──
  Widget _mailList(AppLocalizations l10n, ThemeData theme, List<Email> mail) {
    if (mail.isEmpty) return _empty(l10n, theme);
    final locale = l10n.localeCode;
    DateTime at(Email e) => (e.remindAt ?? e.followUpAt)!.toLocal();
    final sorted = [...mail]..sort((a, b) => at(a).compareTo(at(b)));
    final now = DateTime.now();
    return ListView.builder(
      physics: const AlwaysScrollableScrollPhysics(),
      itemCount: sorted.length,
      itemBuilder: (ctx, i) {
        final e = sorted[i];
        final w = at(e);
        final followUp = e.remindAt == null;
        // Флажок со сроком (2.7.2) — «С флажком», просрочен со следующего дня.
        final flag = followUp && e.isFlagged && e.controlState == 0;
        final due = flag ? FlagDues.overdue(w, now) : w.isBefore(now);
        return ListTile(
          leading: CircleAvatar(
            backgroundColor: (due ? AppColors.errorRed : theme.colorScheme.primary).withValues(alpha: 0.12),
            child: Icon(flag ? AppIcons.flag : (followUp ? AppIcons.reply : AppIcons.alarm),
                color: due ? AppColors.errorText(context) : theme.colorScheme.primary, size: 20),
          ),
          title: Text(e.subject.isEmpty ? l10n.tr('noSubject') : e.subject, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: Text(
            flag
                ? '${l10n.tr('flagged')} · ${FlagDues.label(w, l10n)}'
                : '${followUp ? l10n.tr('followUpNoReply') : l10n.tr('remindMe')} · '
                    '${capitalize(ClockFormat.at('EEE, d MMM', locale).format(w))}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: due ? AppColors.errorTextOn(theme) : null),
          ),
          trailing: IconButton(
            tooltip: l10n.tr('removeReminder'),
            icon: const Icon(AppIcons.alarm_off),
            onPressed: () async {
              final db = ref.read(databaseProvider);
              // «Позже» снимается вместе с напоминанием (и уведомление тоже).
              if (e.remindAt != null) {
                await ref.read(emailActionsProvider).setLater(e.id, e.accountId, on: false);
              }
              await (db.update(db.emails)..where((x) => x.id.equals(e.id) & x.accountId.equals(e.accountId)))
                  .write(const EmailsCompanion(remindAt: Value(null), followUpAt: Value(null)));
            },
          ),
          onTap: () => context.push(mailOpenPath(context, e.id, accountId: e.accountId)),
        );
      },
    );
  }
}

/// Строка задачи.
class _TaskTile extends StatelessWidget {
  final TaskModel task;
  final AppLocalizations l10n;

  /// Ящик задачи, когда их несколько: цвет и название словами — точку одного
  /// цвета не различить тому, кто не видит цветов (01.01.2027).
  final ({int color, String label})? mailbox;
  final bool isShared;
  final VoidCallback onToggle;
  final VoidCallback onStar;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  /// Удержание — карточка задачи (1.7.0); получает context строки.
  final void Function(BuildContext tileContext)? onLongPress;

  const _TaskTile({
    super.key,
    required this.task,
    required this.l10n,
    required this.onToggle,
    required this.onStar,
    required this.onTap,
    required this.onDelete,
    this.onLongPress,
    this.mailbox,
    this.isShared = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = task;
    final scheme = theme.colorScheme;
    final meta = _meta(context, theme);

    return Dismissible(
      key: ValueKey('dismiss_${t.accountId}|${t.id}'),
      // Спокойные тональные цвета, как у свайпов в почте.
      background: Container(
        color: SwipeTone.of(context, AppColors.successGreen).$1,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: Space.xl),
        child: Icon(t.isDone ? AppIcons.undo : AppIcons.check,
            color: SwipeTone.of(context, AppColors.successGreen).$2),
      ),
      secondaryBackground: Container(
        color: SwipeTone.of(context, AppColors.errorRed).$1,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.xl),
        child: Icon(AppIcons.delete, color: SwipeTone.of(context, AppColors.errorRed).$2),
      ),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          onToggle();
          return false; // строку обновит поток из базы
        }
        return true;
      },
      onDismissed: (_) => onDelete(),
      child: SharedMailboxStripe(
        isShared: isShared,
        child: QuickLongPress(
          onLongPress: onLongPress == null ? null : () => onLongPress!(context),
          pressEffect: true,
          child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(right: Space.xs),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Кружок — 24, нажимается всё поле слева от текста.
                TaskRoundCheck(value: t.isDone, onChanged: onToggle, color: scheme.primary),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.s),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          decoration: t.isDone ? TextDecoration.lineThrough : null,
                          color: t.isDone ? theme.hintColor : null,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: meta,
                          ),
                        ),
                    ],
                  )),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s),
                  child: IconButton(
                  tooltip: l10n.tr('important'),
                  icon: Icon(AppIcons.star, fill: t.isFlagged ? 1 : 0,
                      color: t.isFlagged ? AppColors.brandAmber : theme.hintColor),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onStar();
                  },
                ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  List<Widget> _meta(BuildContext context, ThemeData theme) {
    final t = task;
    final out = <Widget>[];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final locale = l10n.localeCode;
    final small = theme.textTheme.bodySmall;

    /// Значок без подписи: что он значит — по удержанию и вслух.
    Widget mark(IconData icon, String meaning) => Tooltip(
          message: meaning,
          child: Icon(icon, size: 14, color: theme.hintColor),
        );
    Widget item(IconData icon, String text, {Color? color}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color ?? theme.hintColor),
            const SizedBox(width: 3),
            Text(text, style: small?.copyWith(color: color ?? theme.hintColor)),
          ],
        );

    String rel(DateTime d) {
      final day = DateTime(d.year, d.month, d.day);
      final hasTime = d.hour != 0 || d.minute != 0;
      final tm = hasTime ? ' ${ClockFormat.time(locale).format(d)}' : '';
      if (day == today) return '${l10n.tr('today')}$tm';
      if (day == today.add(const Duration(days: 1))) return '${l10n.tr('tomorrow')}$tm';
      if (day == today.subtract(const Duration(days: 1))) return '${l10n.tr('yesterday')}$tm';
      final diff = day.difference(today).inDays;
      if (diff > 0 && diff < 7) return '${capitalize(DateFormat('EEE', locale).format(d))}$tm';
      return '${DateFormat(d.year == now.year ? 'd MMM' : 'd MMM yyyy', locale).format(d)}$tm';
    }

    final due = t.dueDate?.toLocal();
    if (due != null) {
      final od = !t.isDone && TaskModel.dueOverdue(due, now);
      final isToday = DateTime(due.year, due.month, due.day) == today;
      out.add(item(AppIcons.event, rel(due),
          color: od ? AppColors.errorText(context) : (isToday && !t.isDone ? theme.colorScheme.primary : null)));
    }
    final rem = t.reminderAt?.toLocal();
    if (rem != null && !t.isDone) {
      out.add(item(AppIcons.notifications, rel(rem),
          color: rem.isBefore(now) ? theme.hintColor : null));
    }
    if (t.isRepeating) out.add(mark(AppIcons.repeat, l10n.tr('repeat')));
    if (t.subtasks.isNotEmpty) {
      out.add(item(AppIcons.checklist, '${t.subtasks.where((s) => s.done).length}/${t.subtasks.length}'));
    }
    if ((t.description ?? '').trim().isNotEmpty) out.add(mark(AppIcons.notes, l10n.tr('taskNotesHint')));
    if (t.linkedEmailId != null) out.add(mark(AppIcons.mail, l10n.tr('emailWord')));
    if (t.priority == TaskPriority.high || t.priority == TaskPriority.urgent) {
      out.add(item(AppIcons.priority_high, l10n.tr('highPriority'), color: AppColors.errorText(context)));
    }
    final box = mailbox;
    if (box != null) {
      out.add(Row(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(radius: 4, backgroundColor: Color(box.color)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(box.label,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: small?.copyWith(color: theme.hintColor)),
        ),
      ]));
    }
    for (final tag in t.tags.take(3)) {
      out.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: AppTheme.getTagColor(tag).withValues(alpha: 0.15),
          borderRadius: Radii.tinyAll,
        ),
        child: Text(tag, style: TextStyle(fontSize: 10.5, color: AppTheme.getTagColor(tag))),
      ));
    }
    return out;
  }
}

/// Содержимое карточки задачи по удержанию: название, срок и напоминание,
/// описание, подзадачи (до пяти), письмо, из которого задача.

/// Строка быстрого добавления: разбор на лету («завтра в 15:00» → чипы
/// срока и напоминания), Enter — добавить, ⋯ — открыть полную карточку.
class _QuickAddBar extends StatefulWidget {
  final TaskList list;
  final Future<void> Function(String text) onAdd;
  final void Function(ParsedTask draft) onOpenEditor;

  /// Ящик новой задачи — для согласия на облачную диктовку.
  final String? Function() account;
  const _QuickAddBar({required this.list, required this.onAdd, required this.onOpenEditor, required this.account});

  @override
  State<_QuickAddBar> createState() => _QuickAddBarState();
}

class _QuickAddBarState extends State<_QuickAddBar> {
  final _ctrl = TextEditingController();
  final _focus = FocusNode();
  ParsedTask? _parsed;
  late final DictationField _dictation = DictationField.text(_ctrl, task: true, account: () => widget.account());

  @override
  void initState() {
    super.initState();
    // И набранное, и продиктованное.
    _ctrl.addListener(() {
      final v = _ctrl.text;
      setState(() => _parsed = v.trim().isEmpty ? null : TaskQuickParser.parse(v));
    });
  }

  @override
  void dispose() {
    _dictation.dispose();
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final typing = _focus.hasFocus;
    await _stopDictation();
    if (!mounted) return;
    final v = _ctrl.text.trim();
    if (v.isEmpty) return;
    _ctrl.clear();
    await widget.onAdd(v);
    // Продиктовали — клавиатура ни к чему.
    if (mounted && typing) _focus.requestFocus();
  }

  Future<void> _openEditor() async {
    await _stopDictation();
    if (!mounted) return;
    final v = _ctrl.text.trim();
    _ctrl.clear();
    widget.onOpenEditor(v.isEmpty ? const ParsedTask(title: '') : TaskQuickParser.parse(v));
  }

  /// Недоговорённое тоже попадает в строку.
  Future<void> _stopDictation() async {
    if (_dictation.dictation.listening) await _dictation.dictation.stop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final locale = l10n.localeCode;
    final p = _parsed;
    String fmt(DateTime d) => (d.hour == 0 && d.minute == 0)
        ? DateFormat('EEE, d MMM', locale).format(d)
        : ClockFormat.at('EEE, d MMM', locale).format(d);

    // Плоская строка с тонкой линией сверху, цвета страницы — как нижние
    // панели «воздушного» вида (замечание владельца 27.10.2026: «окно задач
    // тоже нужно к общему UI привести»); в высоком контрасте — с тенью.
    final outlined = OgnelissLook.of(context).outlined;
    return Material(
      elevation: outlined ? 3 : 0,
      color: outlined ? theme.colorScheme.surfaceContainer : theme.scaffoldBackgroundColor,
      shape: outlined ? null : Border(top: BorderSide(color: theme.colorScheme.outlineVariant)),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.only(left: Space.s, right: Space.s, top: 6, bottom: 6 + MediaQuery.of(context).viewInsets.bottom * 0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DictationStrip(field: _dictation),
              if (p != null && p.hasExtras)
                Padding(
                  padding: const EdgeInsets.only(left: 44, bottom: Space.xs),
                  child: Wrap(
                    spacing: 6,
                    children: [
                      if (p.due != null)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(AppIcons.event, size: 16),
                          label: Text(fmt(p.due!)),
                        ),
                      if (p.reminder != null && p.reminder != p.due)
                        Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(AppIcons.notifications, size: 16),
                          label: Text(fmt(p.reminder!)),
                        ),
                      if (p.important)
                        const Chip(
                          visualDensity: VisualDensity.compact,
                          avatar: Icon(AppIcons.star, size: 16, fill: 1, color: AppColors.brandAmber),
                          label: Text('!'),
                        ),
                      if (p.repeat != TaskRepeat.none)
                        const Chip(
                          visualDensity: VisualDensity.compact,
                          label: Icon(AppIcons.repeat, size: 16),
                        ),
                    ],
                  ),
                ),
              Row(
                children: [
                  IconButton(
                    tooltip: l10n.tr('taskDetails'),
                    icon: const Icon(AppIcons.add_task),
                    onPressed: _openEditor,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      focusNode: _focus,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      decoration: InputDecoration(
                        hintText: l10n.tr('quickAddHint'),
                        border: InputBorder.none,
                        filled: false,
                        isDense: true,
                      ),
                      onSubmitted: (_) => _submit(),
                    ),
                  ),
                  DictationButton(field: _dictation),
                  IconButton.filled(
                    style: IconButton.styleFrom(shape: Radii.buttonShape),
                    tooltip: l10n.tr('add'),
                    onPressed: _submit,
                    icon: const Icon(AppIcons.arrow_upward),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Начало следующей недели после [today] (полночь): [firstDayOfWeek] — 0
/// воскресенье, 1 понедельник (MaterialLocalizations.firstDayOfWeekIndex).
@visibleForTesting
DateTime weekEndAfter(DateTime today, int firstDayOfWeek) {
  final dow = today.weekday % 7; // 0 — воскресенье
  final sinceStart = (dow - firstDayOfWeek + 7) % 7;
  return DateTime(today.year, today.month, today.day - sinceStart + 7);
}

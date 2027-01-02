// lib/features/my_day/my_day_overview.dart
// «Мой день» обзором — основной вид (02.01.2027, концепция «Малахит», экраны
// 06, 09 и 15): под датой — погода полосой, ниже ближайшая встреча, задачи,
// расписание и письма. Широкое окно — погода и встреча узкой колонкой слева,
// рабочие колонки справа. День можно сменить; доска и шкала — в меню вида.
//
// Верх ([_dayTop]) — общий для обзора, доски и шкалы. Пейзаж — только внутри
// полосы погоды, дела — на ровном фоне.

part of 'my_day_screen.dart';

/// Вид «Моего дня».
enum _DayView { overview, board, timeline }

extension _MyDayOverview on _MyDayScreenState {
  /// Шкала: отсюда погода и встреча — рядом, уже — друг под другом.
  static const _pairWidth = 620.0;

  /// Отсюда погода и встреча — колонкой слева от дел.
  static const _columnsWidth = 700.0;

  /// Отсюда задачи и расписание — двумя колонками.
  static const _twoWidth = 640.0;

  /// Полоса погоды не тянется во всю доску: пейзаж на ней — фон, а не баннер.
  static double _sideOf(double width) => (width * 0.36).clamp(320.0, 380.0);

  /// Шире строки читаются с трудом: содержимое — по середине окна.
  static const _maxWidth = 1240.0;

  /// [dayBar] — строка с датой над встречей: на телефоне, у широкого окна она в
  /// шапке.
  Widget _overviewBody(BuildContext context, _MyDayData d, DateTime day, DateTime now, AppLocalizations l10n,
      {required bool dayBar}) {
    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= _columnsWidth;
      final surface = WorkSurface.inside(context);
      final pad = surface ? Space.l : Space.m;
      final width = min(c.maxWidth, _maxWidth);
      final side = (c.maxWidth - width) / 2 + pad;
      final inner = width - 2 * pad;
      final tasks = _tasksSection(context, d, now, l10n);
      final letters = _lettersSection(context, d, now, l10n);
      final schedule = _scheduleSection(context, d, day, now, l10n);
      final side0 = _sideOf(inner);
      final rest = inner - side0 - Space.l;
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(side, surface ? Space.m : 0, side, Space.xl),
        children: [
          if (dayBar) _dayBar(context, day, now, l10n),
          if (wide)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: side0,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _dayTop(context, d, day, now, l10n, width: side0),
                  ?letters,
                ]),
              ),
              const SizedBox(width: Space.l),
              if (rest >= _twoWidth) ...[
                Expanded(child: tasks),
                const SizedBox(width: Space.l),
                Expanded(child: schedule),
              ] else
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [tasks, schedule]),
                ),
            ])
          else ...[
            _dayTop(context, d, day, now, l10n, width: inner),
            const SizedBox(height: Space.xs),
            tasks,
            schedule,
            ?letters,
          ],
        ],
      );
    });
  }

  // ── День: стрелки и выбор даты ──

  Widget _dayBar(BuildContext context, DateTime day, DateTime now, AppLocalizations l10n, {bool wide = false}) {
    final theme = Theme.of(context);
    final today = _dayOf(now);
    final text = capitalize(DateFormat('EEEE, d MMMM', l10n.localeCode).format(day));
    Widget arrow(IconData icon, String tip, int by) => IconButton(
          tooltip: l10n.tr(tip),
          icon: Icon(icon),
          onPressed: () => _showDay(DateTime(day.year, day.month, day.day + by)),
        );
    final back = TextButton(onPressed: () => _showDay(today), child: Text(l10n.tr('today')));
    return TextScaleCap.compact(
      child: Row(mainAxisAlignment: wide ? MainAxisAlignment.end : MainAxisAlignment.start, children: [
        if (wide && day != today) back,
        arrow(AppIcons.chevron_left, 'myDayPrevDay', -1),
        Flexible(
          child: TextButton(
            key: const ValueKey('my_day_date'),
            onPressed: () async {
              final picked = await showWheelDatePicker(context, initial: day, title: l10n.tr('taskPickDate'));
              if (picked != null) _showDay(picked);
            },
            child: Text(text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.onSurface)),
          ),
        ),
        arrow(AppIcons.chevron_right, 'myDayNextDay', 1),
        if (!wide && day != today) back,
      ]),
    );
  }

  // ── Верх: погода и ближайшая встреча ──

  /// [compact] — над шкалой: там важна высота, встреча и так стоит на шкале.
  Widget _dayTop(BuildContext context, _MyDayData d, DateTime day, DateTime now, AppLocalizations l10n,
      {required double width, bool compact = false}) {
    // Прогноз — на сейчас: у другого дня погоды нет.
    final weather = day == _dayOf(now) && WeatherStrip.on(ref);
    final meeting = _meetingCard(context, d, day, now, l10n, compact: compact);
    if (!weather) return Padding(padding: const EdgeInsets.only(top: Space.xs), child: meeting);
    if (compact && width >= _pairWidth) {
      return Padding(
        padding: const EdgeInsets.only(top: Space.xs),
        child: Row(children: [
          SizedBox(width: _sideOf(width), child: const WeatherStrip()),
          const SizedBox(width: Space.m),
          Expanded(child: meeting),
        ]),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        WeatherStrip(low: compact),
        SizedBox(height: compact ? Space.s : Space.xs),
        meeting,
      ]),
    );
  }

  /// Встреча верхней карточки: идущая, иначе ближайшая.
  static CalendarEvent? _mainMeeting(_MyDayData d, DateTime now) {
    CalendarEvent? next;
    for (final e in d.events) {
      if (e.isAllDay || !e.endTime.toLocal().isAfter(now)) continue;
      if (!e.startTime.toLocal().isAfter(now)) return e;
      if (next == null || e.startTime.isBefore(next.startTime)) next = e;
    }
    return next;
  }

  /// С чем пересекается встреча (ещё не закончившиеся).
  static Map<String, List<String>> _clashes(_MyDayData d, DateTime now) => DayStats.conflicts([
        for (final e in d.events)
          if (!e.isAllDay && e.endTime.toLocal().isAfter(now))
            DayMeeting(id: e.id, title: e.title, start: e.startTime.toLocal(), end: e.endTime.toLocal(), free: e.showAs == 0),
      ]);

  static String _clashText(List<String> names, AppLocalizations l10n) => l10n.tr('myDayConflict').replaceAll(
      '{names}', names.map((t) => t.trim().isEmpty ? l10n.tr('noSubject') : t).join(', '));

  Widget _meetingCard(BuildContext context, _MyDayData d, DateTime day, DateTime now, AppLocalizations l10n,
      {required bool compact}) {
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final t = ClockFormat.time(l10n.localeCode);
    final isToday = day == _dayOf(now);
    final timed = [
      for (final e in d.events)
        if (!e.isAllDay && e.endTime.toLocal().isAfter(now)) e,
    ];
    final live = [for (final e in timed) if (!e.startTime.toLocal().isAfter(now)) e];
    final next = timed.where((e) => e.startTime.toLocal().isAfter(now)).firstOrNull;
    final e = live.firstOrNull ?? next;

    // Кроме главной встречи — другие идущие, следующая за ними и то, что
    // раньше неё: задача со временем, письмо, которое вернётся.
    final extra = <Widget>[];
    if (isToday && !compact) {
      for (final x in live.skip(1)) {
        extra.add(_nowLine(context, AppIcons.play_circle, AppColors.successText(context), _titleOf(x, l10n),
            l10n.tr('myDayUntil').replaceAll('{time}', t.format(x.endTime.toLocal()))));
      }
      final soonest = [
        for (final s in _slots(context, d, now, l10n))
          if (s.at != null && s.at!.isAfter(now) && (s.event == null || live.isNotEmpty)) s,
      ]..sort((a, b) => a.at!.compareTo(b.at!));
      final s = soonest.firstOrNull;
      if (s != null && (live.isNotEmpty || next == null || s.at!.isBefore(next.startTime.toLocal()))) {
        extra.add(_nowLine(context, s.icon, theme.colorScheme.primary, '${t.format(s.at!)} — ${s.title}',
            l10n.tr('myDayIn').replaceAll('{d}', _MyDayScreenState._left(s.at!.difference(now), l10n))));
      }
    }
    // Вечером или когда встреч больше нет — с чего начнётся завтра.
    if (isToday && (now.hour >= 16 || e == null)) {
      final tomorrow = [for (final x in d.tomorrow) if (!x.isAllDay && x.showAs != 0) x];
      extra.add(_nowLine(
        context,
        AppIcons.event_upcoming,
        muted,
        tomorrow.isEmpty
            ? l10n.tr('myDayTomorrowFree')
            : l10n
                .tr('myDayTomorrowFirst')
                .replaceAll('{time}', t.format(tomorrow.first.startTime.toLocal()))
                .replaceAll('{title}', _titleOf(tomorrow.first, l10n)),
        tomorrow.length > 1 ? l10n.plural('digestEventsN', tomorrow.length) : null,
      ));
    }

    if (e == null) {
      final was = d.events.any((x) => !x.isAllDay);
      return _dayCard(
        context,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l + Space.xs, Space.m, Space.l, Space.l),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            _nowLine(context, AppIcons.event_available, muted, l10n.tr(!was ? 'boardFreeDay' : (isToday ? 'myDayNoMore' : 'boardNoMoreEvents')), null),
            ...extra,
          ]),
        ),
      );
    }

    final start = e.startTime.toLocal(), end = e.endTime.toLocal();
    final isLive = live.isNotEmpty;
    final label = isLive ? l10n.tr('myDayNowLabel') : l10n.tr('myDayNextMeeting');
    final left = isLive
        ? l10n.tr('myDayUntil').replaceAll('{time}', t.format(end))
        : (isToday ? l10n.tr('myDayIn').replaceAll('{d}', _MyDayScreenState._left(start.difference(now), l10n)) : '');
    final place = (e.location ?? '').trim();
    final link = (e.onlineMeetingUrl ?? '').isNotEmpty
        ? e.onlineMeetingUrl
        : MeetingLinkService.find(location: e.location, description: e.description)?.url;
    final where = place.isNotEmpty && place != link ? place : (link != null ? l10n.tr('calOnlineMeeting') : '');
    void open() => unawaited(context.push(eventDetailsPath(e.id, accountId: e.accountId)));
    final accent = isLive ? AppColors.successText(context) : theme.colorScheme.primary;
    const digits = [FontFeature.tabularFigures()];
    final hours = '${t.format(start)} – ${t.format(end)}';

    if (compact) {
      return _dayCard(
        context,
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text([label, left].where((x) => x.isNotEmpty).join(' · '),
                key: const ValueKey('my_day_next_label'),
                maxLines: context.textLines(1),
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium
                    ?.copyWith(color: accent, fontWeight: FontWeight.w600, fontFeatures: digits)),
            Text(_titleOf(e, l10n),
                maxLines: context.textLines(1),
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            Text([hours, where].where((x) => x.isNotEmpty).join(' · '),
                maxLines: context.textLines(1),
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: muted, fontFeatures: digits)),
          ]),
        ),
      );
    }

    // «К встрече» — письма по теме — ближайшей в пределах двух часов.
    final soon = isToday && start.difference(now) <= const Duration(hours: 2);
    final letters = soon ? (ref.watch(meetingPrepProvider(e)).value?.mails.length ?? 0) : 0;
    final accounts = ref.watch(accountsProvider);
    final box = accounts.length > 1
        ? EmailListTile.accountMarkOf(accounts, e.accountId, labels: ref.watch(accountLabelsProvider))
        : null;
    final clash = _clashes(d, now)[e.id];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHead(
        context,
        key: const ValueKey('my_day_next_label'),
        title: label,
        trailing: [
          if (left.isNotEmpty)
            Flexible(
              // Крупный шрифт — в две строки рядом с названием раздела.
              flex: context.isLargeText ? 1 : 0,
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: Space.s, end: Space.xs),
                child: Text(capitalize(left),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodyMedium?.copyWith(color: isLive ? accent : muted, fontFeatures: digits)),
              ),
            ),
        ],
      ),
      _dayCard(
        context,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                // Время слева, ящик справа; крупный шрифт — ящик под временем.
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: Space.s,
                    runSpacing: Space.xs,
                    children: [
                      Text(hours,
                          style: theme.textTheme.titleSmall
                              ?.copyWith(color: accent, fontWeight: FontWeight.w600, fontFeatures: digits)),
                      if (box != null) _boxMark(context, box),
                    ],
                  ),
                ),
                const SizedBox(height: Space.xs),
                Text(_titleOf(e, l10n),
                    maxLines: context.textLines(2),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleLarge?.copyWith(fontSize: 20, height: 1.25, fontWeight: FontWeight.w600)),
                if (where.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Row(children: [
                      Icon(place.isNotEmpty && place != link ? AppIcons.location_on : AppIcons.videocam,
                          size: Sizes.iconInline, color: muted),
                      const SizedBox(width: Space.s),
                      Expanded(
                        child: Text(where,
                            maxLines: context.textLines(1),
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                      ),
                    ]),
                  ),
                if (clash != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.xs),
                    child: Text(_clashText(clash, l10n),
                        style: theme.textTheme.bodySmall?.copyWith(color: AppColors.errorText(context))),
                  ),
                ?_people(context, e, l10n),
                if (link != null)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.s),
                    child: FilledButton.tonalIcon(
                      icon: const Icon(AppIcons.videocam, size: Sizes.iconInline),
                      label: Text(l10n.tr('calJoin')),
                      onPressed: () => unawaited(joinMeeting(link, l10n)),
                    ),
                  ),
                if (extra.isNotEmpty) const SizedBox(height: Space.s),
                ...extra,
              ]),
            ),
          ),
          if (letters > 0) ...[
            const Divider(height: 1, thickness: 1, indent: Space.l, endIndent: Space.l),
            InkWell(
              onTap: open,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Sizes.tapTarget),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.l),
                  child: Row(children: [
                    Icon(AppIcons.mail, size: Sizes.iconInline + 2, color: theme.colorScheme.primary),
                    const SizedBox(width: Space.m),
                    Expanded(
                      child: Text(l10n.tr('myDayPrepChip').replaceAll('{n}', '$letters'),
                          style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary)),
                    ),
                    Icon(AppIcons.chevron_right, size: Sizes.iconRow, color: theme.colorScheme.primary),
                  ]),
                ),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }

  /// Ящик встречи: точка его цвета и название.
  Widget _boxMark(BuildContext context, ({int color, String label}) box) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xxs + 1),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.6),
        borderRadius: Radii.chipAll,
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 8, height: 8, decoration: BoxDecoration(color: Color(box.color), shape: BoxShape.circle)),
        const SizedBox(width: Space.xs + Space.xxs),
        Flexible(
          child: Text(box.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.onSecondaryContainer)),
        ),
      ]),
    );
  }

  /// Участники: портреты и имена; больше трёх — числом.
  Widget? _people(BuildContext context, CalendarEvent e, AppLocalizations l10n) {
    final people = <({String email, String name})>[];
    try {
      final raw = e.attendeesJson;
      if (raw == null || raw.isEmpty) return null;
      for (final a in (jsonDecode(raw) as List).whereType<Map>()) {
        final email = (a['email'] ?? '').toString().trim();
        if (email.isEmpty || people.any((p) => p.email == email)) continue;
        final name = (a['displayName'] ?? a['name'] ?? '').toString().trim();
        people.add((email: email, name: name.isEmpty ? email.split('@').first : name));
      }
    } catch (_) {
      return null;
    }
    if (people.isEmpty) return null;
    // Свой портрет в ряду есть, а имя не нужно: кто ещё будет на встрече.
    final own = {for (final a in ref.watch(accountsProvider)) a.email.toLowerCase()};
    final others = [for (final p in people) if (!own.contains(p.email.toLowerCase())) p.name];
    final few = others.isNotEmpty && others.length <= 3;
    final shown = people.take(4).toList();
    const r = 14.0;
    return Padding(
      padding: const EdgeInsets.only(top: Space.m),
      child: Row(children: [
        for (final (i, p) in shown.indexed)
          Align(
            alignment: AlignmentDirectional.centerStart,
            widthFactor: i == shown.length - 1 ? 1 : 0.72,
            child: Container(
              padding: const EdgeInsets.all(1.5),
              decoration: BoxDecoration(color: CanvasCard.fill(context), shape: BoxShape.circle),
              child: ExcludeSemantics(
                child: HeroEmailAvatar(
                  emailId: 'day${e.id}$i',
                  initial: initialOf(p.name),
                  color: HeroEmailAvatar.colorForEmail(p.email),
                  radius: r,
                  hero: false,
                  email: p.email,
                ),
              ),
            ),
          ),
        const SizedBox(width: Space.s),
        Expanded(
          child: Text(few ? others.join(', ') : l10n.plural('calAttendeesN', people.length),
              maxLines: context.textLines(1),
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium),
        ),
      ]),
    );
  }

  // ── Задачи ──

  Widget _tasksSection(BuildContext context, _MyDayData d, DateTime now, AppLocalizations l10n) {
    final today = _dayOf(now);
    final seen = <String>{};
    // По сроку, выполненная остаётся на своём месте — отметку можно снять.
    final rows = [
      for (final t in [...d.tasks, ...d.inProgress, ...d.doneToday])
        if (seen.add('${t.accountId}|${t.id}')) t,
    ]..sort((a, b) {
        final wa = _MyDayScreenState._taskTime(a), wb = _MyDayScreenState._taskTime(b);
        if (wa == null || wb == null) return wa == wb ? 0 : (wa == null ? 1 : -1);
        final byDay = _dayOf(wa).compareTo(_dayOf(wb));
        if (byDay != 0) return byDay;
        // Без времени — после тех, что к часу.
        bool timed(DateTime w) => w.hour != 0 || w.minute != 0;
        if (timed(wa) != timed(wb)) return timed(wa) ? -1 : 1;
        return wa.compareTo(wb);
      });
    bool done(Task t) => _colOf(t) == _Col.done;
    bool late(Task t) {
      final w = _MyDayScreenState._taskTime(t);
      return !done(t) && w != null && _dayOf(w).isBefore(today);
    }

    final overdue = [for (final t in rows) if (late(t)) t];
    final left = rows.where((t) => !done(t)).length;
    final accounts = ref.watch(accountsProvider);
    final labels = ref.watch(accountLabelsProvider);
    final actions = ref.read(taskActionsProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHead(
        context,
        title: l10n.tr('tasksLabel'),
        count: left,
        trailing: [
          if (overdue.isNotEmpty)
            TextButton(
              onPressed: () async {
                unawaited(HapticFeedback.selectionClick());
                for (final t in overdue) {
                  await _moveTask(t, _Col.upcoming);
                }
              },
              child: TextScaleCap.compact(child: Text(l10n.tr('boardAllToday'))),
            ),
          IconButton(
            tooltip: l10n.tr('newTask'),
            icon: const Icon(AppIcons.add),
            onPressed: _newTask,
          ),
        ],
      ),
      LiveRows(
        scope: ('tasks', today),
        builder: (context, rows) => rows.isEmpty
            ? _emptyCard(context, AppIcons.task_alt, l10n.tr('noTasks'))
            : _rowsCard(context, rows),
        rows: _ruled([
          for (final t in rows)
            LiveRow('${t.accountId}|${t.id}', twin: (t.accountId, t.title, t.dueDate), Builder(builder: (context) {
              final model = taskFromRow(done(t) == (t.status == TaskStatus.completed.index)
                  ? t
                  : t.copyWith(status: (done(t) ? TaskStatus.completed : TaskStatus.pending).index));
              return TaskTile(
                key: ValueKey('day_t${t.accountId}|${t.id}'),
                task: model,
                l10n: l10n,
                mailbox: accounts.length > 1 ? EmailListTile.accountMarkOf(accounts, t.accountId, labels: labels) : null,
                isShared: accounts.where((a) => a.id == t.accountId).firstOrNull?.isSharedMailbox ?? false,
                onToggle: () {
                  unawaited(HapticFeedback.lightImpact());
                  unawaited(_moveTask(t, model.isDone ? _Col.upcoming : _Col.done));
                },
                onStar: () => actions.toggleImportant(t.accountId, t.id),
                onTap: () => showTaskEditor(context, task: taskFromRow(t), accountId: t.accountId),
                onDelete: () => unawaited(deleteTaskWithUndo(actions, t.accountId, t.id, l10n)),
                onLongPress: (tile) => _taskPeek(tile, t),
              );
            })),
        ]),
      ),
    ]);
  }

  // ── Письма и поручения: то, что ждёт ответа ──

  Widget? _lettersSection(BuildContext context, _MyDayData d, DateTime now, AppLocalizations l10n) {
    final cols = _boardColumns(context, d, now, l10n);
    final rows = [
      for (final col in const [_Col.overdue, _Col.work, _Col.upcoming])
        for (final c in cols[col]!)
          if (c.task == null && !c.key.startsWith('e')) c,
    ];
    if (rows.isEmpty) return null;
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHead(context, title: l10n.tr('myDayLetters'), count: rows.length),
      LiveRows(
        scope: ('letters', _dayOf(now)),
        builder: _rowsCard,
        rows: _ruled([
        for (final c in rows)
          LiveRow(c.key, Builder(
            key: ValueKey('day_${c.key}'),
            builder: (tile) => InkWell(
              onTap: c.onTap,
              onLongPress: c.onLongPress == null ? null : () => c.onLongPress!(tile),
              onSecondaryTapUp: secondaryAsHold(c.onLongPress == null ? null : () => c.onLongPress!(tile)),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: Sizes.tapTarget),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s),
                  child: Row(children: [
                    SizedBox(width: Sizes.tapTarget, child: Icon(c.icon, size: Sizes.iconRow, color: c.iconColor)),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyLarge),
                        if ((c.subtitle ?? '').isNotEmpty)
                          Text(c.subtitle!,
                              maxLines: context.textLines(1),
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(color: c.subtitleColor ?? muted)),
                      ]),
                    ),
                    const SizedBox(width: Space.m),
                  ]),
                ),
              ),
            ),
          )),
      ]),
      ),
    ]);
  }

  // ── Расписание ──

  Widget _scheduleSection(BuildContext context, _MyDayData d, DateTime day, DateTime now, AppLocalizations l10n) {
    final colors = ref.watch(accountColorsProvider);
    final events = [...d.events]..sort((a, b) {
        if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
        return a.startTime.compareTo(b.startTime);
      });
    final clashes = _clashes(d, now);
    // Встреча верхней карточки — только там: дважды на одном экране не нужна.
    final main = day == _dayOf(now) ? _mainMeeting(d, now) : null;
    final rest = [
      for (final e in events)
        if (main == null || e.id != main.id || e.accountId != main.accountId) e,
    ];
    final error = Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.errorText(context));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _sectionHead(
        context,
        title: l10n.tr('viewAgenda'),
        trailing: [
          IconButton(
            tooltip: l10n.tr('calendarLabel'),
            icon: const Icon(AppIcons.calendar_month),
            onPressed: () => context.go('/calendar'),
          ),
        ],
      ),
      LiveRows(
        scope: ('events', day),
        builder: (context, rows) => rows.isEmpty
            ? _emptyCard(context, AppIcons.event_available, l10n.tr(main == null ? 'noEventsThisDay' : 'myDayNoOther'))
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
        rows: [
      for (final e in rest)
        LiveRow('${e.accountId}|${e.id}', twin: (e.accountId, e.title, e.startTime), Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        EventTile(
          key: ValueKey('day_e${e.accountId}|${e.id}'),
          event: e,
          day: day,
          color: eventColor(e, colors),
          isRussian: l10n.localeCode == 'ru',
          now: now,
          onTap: () => context.push(eventDetailsPath(e.id, accountId: e.accountId)),
        ),
        if (clashes[e.id] case final names?)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.xs),
            child: Text(_clashText(names, l10n), style: error),
          ),
        ])),
        ],
      ),
    ]);
  }

  // ── Общие части ──

  /// Название раздела, число и действия справа — на одной высоте у всех.
  Widget _sectionHead(BuildContext context, {Key? key, required String title, int? count, List<Widget> trailing = const []}) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      key: key,
      constraints: const BoxConstraints(minHeight: Sizes.tapTarget),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: Space.xs),
        child: Row(children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(count == null || count == 0 ? title : '$title · $count',
                  maxLines: context.textLines(1),
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ),
          ...trailing,
        ]),
      ),
    );
  }

  /// Карточка «Моего дня»: та же заливка и скругление, что у строк списков.
  Widget _dayCard(BuildContext context, {required Widget child, VoidCallback? onTap}) => Material(
        color: CanvasCard.fill(context),
        shape: RoundedRectangleBorder(
          borderRadius: Radii.cardAll,
          side: OgnelissLook.of(context).cardBorder ? BorderSide(color: AppColors.cardEdge(context)) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: onTap == null ? child : InkWell(onTap: onTap, child: child),
      );

  /// Строки одной карточкой.
  Widget _rowsCard(BuildContext context, List<Widget> rows) =>
      _dayCard(context, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows));

  /// Между строками — тонкая черта от текста; уходит вместе со строкой.
  List<LiveRow> _ruled(List<LiveRow> rows) => [
        for (final (i, r) in rows.indexed)
          LiveRow(
            r.id,
            twin: r.twin,
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (i > 0) const Divider(height: 1, thickness: 1, indent: Sizes.tapTarget, endIndent: Space.m),
              KeyedSubtree(key: const ValueKey('row'), child: r.child),
            ]),
          ),
      ];

  Widget _emptyCard(BuildContext context, IconData icon, String text) => _dayCard(
        context,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
          child: _nowLine(context, icon, AppColors.mutedText(context), text, null),
        ),
      );

  static String _titleOf(CalendarEvent e, AppLocalizations l10n) =>
      e.title.trim().isEmpty ? l10n.tr('noSubject') : e.title.trim();
}

DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

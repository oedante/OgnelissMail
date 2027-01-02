// lib/features/my_day/my_day_overview.dart
// «Мой день» обзором — основной вид (02.01.2027, концепция «Малахит», экраны
// 09 и 15): ближайшая встреча и погода, ниже — задачи и расписание. Широкое
// окно — встреча слева, погода справа, под ними две колонки; узкое — столбцом.
// День можно сменить; доска и шкала — в меню вида.
//
// Верх ([_dayTop]) — общий для обзора, доски и шкалы. Фон ровный, без
// свечения; погода выключена — её место занимает встреча.

part of 'my_day_screen.dart';

/// Вид «Моего дня».
enum _DayView { overview, board, timeline }

extension _MyDayOverview on _MyDayScreenState {
  /// Уже — встреча и погода друг под другом.
  static const _pairWidth = 620.0;

  /// Отсюда задачи и расписание — двумя колонками.
  static const _columnsWidth = 700.0;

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
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(side, surface ? Space.m : 0, side, Space.xl),
        children: [
          if (dayBar) _dayBar(context, day, now, l10n),
          _dayTop(context, d, day, now, l10n, width: inner),
          const SizedBox(height: Space.s),
          if (wide)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [tasks, ?letters])),
              const SizedBox(width: Space.l),
              Expanded(child: schedule),
            ])
          else ...[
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

  // ── Верх: ближайшая встреча и погода ──

  Widget _dayTop(BuildContext context, _MyDayData d, DateTime day, DateTime now, AppLocalizations l10n,
      {required double width, bool compact = false}) {
    // Прогноз — на сейчас: у другого дня погоды нет.
    final weather = day == _dayOf(now) && WeatherCard.on(ref);
    final meeting = _meetingCard(context, d, day, now, l10n, compact: compact);
    if (!weather) return Padding(padding: const EdgeInsets.only(top: Space.xs), child: meeting);
    if (width >= _pairWidth && !compact) {
      final side = (width - Space.m) * 0.4;
      return Padding(
        padding: const EdgeInsets.only(top: Space.xs),
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: meeting),
            const SizedBox(width: Space.m),
            SizedBox(width: side, child: WeatherCard(width: side)),
          ]),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: Space.xs),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        meeting,
        SizedBox(height: compact ? Space.s : Space.m),
        WeatherCard(width: width, line: compact),
      ]),
    );
  }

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
            _nowLine(context, AppIcons.event_available, muted, l10n.tr(isToday && was ? 'myDayNoMore' : 'boardFreeDay'), null),
            ...extra,
          ]),
        ),
      );
    }

    final start = e.startTime.toLocal(), end = e.endTime.toLocal();
    final isLive = live.isNotEmpty;
    final label = isLive
        ? '${l10n.tr('myDayNow')} · ${l10n.tr('myDayUntil').replaceAll('{time}', t.format(end))}'
        : [
            l10n.tr('myDayNextMeeting'),
            if (isToday) l10n.tr('myDayIn').replaceAll('{d}', _MyDayScreenState._left(start.difference(now), l10n)),
          ].join(' · ');
    final place = (e.location ?? '').trim();
    final link = (e.onlineMeetingUrl ?? '').isNotEmpty
        ? e.onlineMeetingUrl
        : MeetingLinkService.find(location: e.location, description: e.description)?.url;
    // «К встрече» — письма по теме — ближайшей в пределах двух часов.
    final soon = isToday && start.difference(now) <= const Duration(hours: 2);
    final letters = soon && !compact ? (ref.watch(meetingPrepProvider(e)).value?.mails.length ?? 0) : 0;
    void open() => unawaited(context.push(eventDetailsPath(e.id, accountId: e.accountId)));
    return _dayCard(
      context,
      onTap: open,
      child: Padding(
        padding: EdgeInsets.fromLTRB(Space.l + Space.xs, compact ? Space.m : Space.l, Space.l, compact ? Space.m : Space.l),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(
            _caps(label, l10n.localeCode),
            semanticsLabel: label,
            key: const ValueKey('my_day_next_label'),
            maxLines: context.textLines(2),
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: isLive ? AppColors.successText(context) : theme.colorScheme.primary,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.4,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: Space.xs),
          Text(_titleOf(e, l10n),
              maxLines: context.textLines(compact ? 1 : 2),
              overflow: TextOverflow.ellipsis,
              style: (compact ? theme.textTheme.titleMedium : theme.textTheme.headlineSmall)
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: Space.xxs),
          Text(
            [
              '${t.format(start)} – ${t.format(end)}',
              if (place.isNotEmpty && place != link) place else if (link != null) l10n.tr('calOnlineMeeting'),
            ].join(' · '),
            maxLines: context.textLines(1),
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          if (!compact) ...[
            ?_people(context, e, l10n),
            if (link != null || letters > 0)
              Padding(
                padding: const EdgeInsets.only(top: Space.s),
                child: Wrap(spacing: Space.s, runSpacing: Space.xs, children: [
                  if (link != null)
                    FilledButton.tonalIcon(
                      icon: const Icon(AppIcons.videocam, size: Sizes.iconInline),
                      label: Text(l10n.tr('calJoin')),
                      onPressed: () => unawaited(launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication)),
                    ),
                  if (letters > 0)
                    TextButton.icon(
                      icon: const Icon(AppIcons.mail, size: Sizes.iconInline),
                      label: Text(l10n.tr('myDayPrepChip').replaceAll('{n}', '$letters')),
                      onPressed: open,
                    ),
                ]),
              ),
            if (extra.isNotEmpty) const SizedBox(height: Space.s),
            ...extra,
          ],
        ]),
      ),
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
      if (rows.isEmpty)
        _emptyCard(context, AppIcons.task_alt, l10n.tr('noTasks'))
      else
        _rowsCard(context, [
          for (final t in rows)
            Builder(builder: (context) {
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
            }),
        ]),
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
      _rowsCard(context, [
        for (final c in rows)
          Builder(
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
          ),
      ]),
    ]);
  }

  // ── Расписание ──

  Widget _scheduleSection(BuildContext context, _MyDayData d, DateTime day, DateTime now, AppLocalizations l10n) {
    final colors = ref.watch(accountColorsProvider);
    final events = [...d.events]..sort((a, b) {
        if (a.isAllDay != b.isAllDay) return a.isAllDay ? -1 : 1;
        return a.startTime.compareTo(b.startTime);
      });
    final clashes = DayStats.conflicts([
      for (final e in events)
        if (!e.isAllDay && e.endTime.toLocal().isAfter(now))
          DayMeeting(id: e.id, title: e.title, start: e.startTime.toLocal(), end: e.endTime.toLocal(), free: e.showAs == 0),
    ]);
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
      if (events.isEmpty) _emptyCard(context, AppIcons.event_available, l10n.tr('boardFreeDay')),
      for (final e in events) ...[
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
            child: Text(
              l10n.tr('myDayConflict').replaceAll(
                  '{names}', names.map((t) => t.trim().isEmpty ? l10n.tr('noSubject') : t).join(', ')),
              style: error,
            ),
          ),
      ],
    ]);
  }

  // ── Общие части ──

  /// Название раздела, число и действия справа — на одной высоте у всех.
  Widget _sectionHead(BuildContext context, {required String title, int? count, List<Widget> trailing = const []}) {
    final theme = Theme.of(context);
    return ConstrainedBox(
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

  /// Строки одной карточкой, между ними — тонкая черта от текста.
  Widget _rowsCard(BuildContext context, List<Widget> rows) => _dayCard(
        context,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, indent: Sizes.tapTarget, endIndent: Space.m),
            r,
          ],
        ]),
      );

  Widget _emptyCard(BuildContext context, IconData icon, String text) => _dayCard(
        context,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.l),
          child: _nowLine(context, icon, AppColors.mutedText(context), text, null),
        ),
      );

  static String _titleOf(CalendarEvent e, AppLocalizations l10n) =>
      e.title.trim().isEmpty ? l10n.tr('noSubject') : e.title.trim();

  /// Прописными — по правилам языка: в турецком «i» → «İ».
  static String _caps(String s, String locale) =>
      (locale.startsWith('tr') ? s.replaceAll('i', 'İ') : s).toUpperCase();
}

DateTime _dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

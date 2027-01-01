// lib/features/compose/widgets/letter_plan_sheet.dart
// Задача или встреча при письме: строка-предложение над нижней панелью
// («Завтра, 15:00 — Задача / Встреча»), метка под темой и шторка, где видно,
// что именно появится и у кого. Что это и когда создаётся — letter_plan.dart.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/clock_format.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/letter_plan.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/ui/wheel_pickers.dart';

/// «Завтра, 15:00–16:00», «пт, 8 янв.» — когда.
String planWhen(AppLocalizations l10n, DateTime start, {DateTime? end, bool allDay = false, DateTime? now}) {
  final n = now ?? DateTime.now();
  DateTime day(DateTime d) => DateTime(d.year, d.month, d.day);
  String name(DateTime d) {
    if (day(d) == day(n)) return l10n.tr('today');
    if (day(d) == DateTime(n.year, n.month, n.day + 1)) return l10n.tr('tomorrow');
    return (d.year == n.year ? DateFormat.MMMEd(l10n.localeCode) : DateFormat.yMMMEd(l10n.localeCode)).format(d);
  }

  if (allDay) return end == null || day(end) == day(start) ? name(start) : '${name(start)} – ${name(end)}';
  final hm = ClockFormat.time(l10n.localeCode);
  final from = '${name(start)}, ${hm.format(start)}';
  if (end == null) return from;
  return day(end) == day(start) ? '$from–${hm.format(end)}' : '$from – ${name(end)}, ${hm.format(end)}';
}

/// «Встреча · завтра, 15:00–16:00 · с получателями» — метка при письме.
String planLabel(AppLocalizations l10n, LetterPlan p, {DateTime? now}) => [
      l10n.tr(p.isEvent ? 'qcMeeting' : 'qcTask'),
      planWhen(l10n, p.start, end: p.end, allDay: p.allDay, now: now),
      if (p.shared) l10n.tr('planForAll'),
    ].join(' · ');

/// Предложение: дата из письма и две кнопки. Крестик — в этом письме больше
/// не предлагать.
class LetterPlanStrip extends StatelessWidget {
  final LetterHint hint;
  final void Function(PlanKind kind) onPick;
  final VoidCallback onClose;
  const LetterPlanStrip({super.key, required this.hint, required this.onPick, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    Widget chip(PlanKind k, IconData icon, String label) => ActionChip(
          key: ValueKey('plan_${k.name}'),
          avatar: Icon(icon, size: Sizes.iconInline),
          label: Text(label),
          onPressed: () => onPick(k),
        );
    return Material(
      key: const ValueKey('plan_strip'),
      color: theme.colorScheme.surfaceContainer,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(Space.l, Space.xs, Space.xs, Space.xs),
        child: Row(children: [
          Expanded(
            child: Wrap(
              spacing: Space.s,
              runSpacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  planWhen(l10n, hint.start, allDay: hint.allDay),
                  style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                chip(PlanKind.task, AppIcons.task_alt, l10n.tr('qcTask')),
                chip(PlanKind.event, AppIcons.event, l10n.tr('qcMeeting')),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('plan_hide'),
            tooltip: l10n.tr('close'),
            icon: const Icon(AppIcons.close, size: Sizes.iconRow),
            onPressed: onClose,
          ),
        ]),
      ),
    );
  }
}

/// Итог шторки: [plan] — прикрепить, null — убрать.
typedef PlanAnswer = ({LetterPlan? plan});

/// Шторка «Задача или встреча». [current] — уже прикреплено к письму. null —
/// закрыли без изменений.
Future<PlanAnswer?> showLetterPlanSheet(
  BuildContext context, {
  required LetterPlan initial,
  bool current = false,
}) =>
    showAppSheet<PlanAnswer>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PlanSheet(initial: initial, current: current),
    );

class _PlanSheet extends StatefulWidget {
  final LetterPlan initial;
  final bool current;
  const _PlanSheet({required this.initial, required this.current});

  @override
  State<_PlanSheet> createState() => _PlanSheetState();
}

class _PlanSheetState extends State<_PlanSheet> {
  late final _title = TextEditingController(text: widget.initial.title);
  late PlanKind _kind = widget.initial.kind;
  late DateTime _start = widget.initial.start;
  late DateTime _end = widget.initial.end ?? widget.initial.start.add(const Duration(hours: 1));
  late bool _allDay = widget.initial.allDay;
  late bool _shared = widget.initial.shared;
  String? _error;

  bool get _event => _kind == PlanKind.event;

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    if (_allDay) {
      final d = await showWheelDatePicker(context,
          initial: _start, first: DateTime(now.year, now.month, now.day), title: l10n.tr(_event ? 'start' : 'dueDate'));
      if (d == null || !mounted) return;
      setState(() {
        _start = DateTime(d.year, d.month, d.day);
        _end = _start;
        _error = null;
      });
      return;
    }
    if (_event) {
      final length = _end.difference(_start);
      final r = await showWheelRangePicker(context, start: _start, length: length);
      if (r == null || !mounted) return;
      setState(() {
        _start = r.start;
        _end = r.end;
        _error = null;
      });
      return;
    }
    final d = await showWheelDateTimePicker(context,
        initial: _start.isBefore(now) ? now.add(const Duration(hours: 1)) : _start,
        first: now,
        title: l10n.tr('dueDate'));
    if (d == null || !mounted) return;
    setState(() {
      _start = d;
      _end = d.add(const Duration(hours: 1));
      _error = null;
    });
  }

  void _setAllDay(bool v) => setState(() {
        _allDay = v;
        _error = null;
        if (v) {
          _start = DateTime(_start.year, _start.month, _start.day);
          _end = _start;
        } else {
          // Рабочее утро выбранного дня; сегодня — ближайший час.
          final now = DateTime.now();
          final nine = DateTime(_start.year, _start.month, _start.day, 9);
          _start = nine.isAfter(now) ? nine : DateTime(now.year, now.month, now.day, now.hour + 1);
          _end = _start.add(const Duration(hours: 1));
        }
      });

  void _save() {
    final l10n = AppLocalizations.of(context);
    final title = _title.text.trim();
    final plan = LetterPlan(
      kind: _kind,
      title: title,
      start: _start,
      end: _event ? _end : null,
      allDay: _allDay,
      location: widget.initial.location,
      shared: _shared,
    );
    if (title.isEmpty) {
      setState(() => _error = l10n.tr(_event ? 'enterMeetingTitle' : 'assignWhatHint'));
      return;
    }
    if (plan.isPast(DateTime.now())) {
      setState(() => _error = l10n.tr('timeInPast'));
      return;
    }
    Navigator.of(context).pop((plan: plan));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Text(l10n.tr('planTitle'), style: theme.textTheme.titleLarge),
          const SizedBox(height: Space.xs),
          Text(l10n.tr('planAfterSend'), style: theme.textTheme.bodySmall?.copyWith(color: muted)),
          const SizedBox(height: Space.m),
          SegmentedButton<PlanKind>(
            key: const ValueKey('plan_kind'),
            segments: [
              ButtonSegment(value: PlanKind.task, icon: const Icon(AppIcons.task_alt), label: Text(l10n.tr('qcTask'))),
              ButtonSegment(value: PlanKind.event, icon: const Icon(AppIcons.event), label: Text(l10n.tr('qcMeeting'))),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() {
              _kind = s.first;
              _error = null;
            }),
          ),
          const SizedBox(height: Space.m),
          TextField(
            key: const ValueKey('plan_name'),
            controller: _title,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: l10n.tr('titleField')),
          ),
          const SizedBox(height: Space.s),
          ListTile(
            key: const ValueKey('plan_when'),
            contentPadding: EdgeInsets.zero,
            leading: const Icon(AppIcons.schedule),
            title: Text(planWhen(l10n, _start, end: _event ? _end : null, allDay: _allDay)),
            subtitle: Text(l10n.tr(_event ? 'eventWhen' : 'dueDate')),
            onTap: () => unawaited(_pick()),
          ),
          SwitchListTile(
            key: const ValueKey('plan_all_day'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.tr(_event ? 'allDay' : 'tlNoTime')),
            value: _allDay,
            onChanged: _setAllDay,
          ),
          SwitchListTile(
            key: const ValueKey('plan_shared'),
            contentPadding: EdgeInsets.zero,
            title: Text(l10n.tr(_event ? 'planInvite' : 'planAssign')),
            subtitle: Text(l10n
                .tr(_event ? 'planInviteDesc' : 'planAssignDesc')
                .replaceAll('{section}', l10n.tr('assignments'))),
            value: _shared,
            onChanged: (v) => setState(() => _shared = v),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: Space.xs),
              child: Text(_error!,
                  key: const ValueKey('plan_error'),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error)),
            ),
          const SizedBox(height: Space.m),
          FilledButton(
            key: const ValueKey('plan_save'),
            onPressed: _save,
            child: Text(l10n.tr(widget.current ? 'done' : 'planAdd')),
          ),
          if (widget.current)
            TextButton(
              key: const ValueKey('plan_remove'),
              onPressed: () => Navigator.of(context).pop((plan: null)),
              child: Text(l10n.tr('weatherRemoveSecond')),
            ),
        ]),
      ),
    );
  }
}

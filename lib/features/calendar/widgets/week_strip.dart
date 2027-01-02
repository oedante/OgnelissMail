// lib/features/calendar/widgets/week_strip.dart
// Неделя над повесткой (концепция «Малахит», docs/design/MALACHITE.md):
// выбранный день — овалом цвета темы, сегодняшний — числом цвета темы, день с
// событиями — точкой. Листается вбок по неделям; нажатие — повестка с этого
// дня.

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:intl/intl.dart' hide TextDirection;
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/motion.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/common/work_surface.dart';
import '../calendar_data.dart';

class WeekStrip extends StatefulWidget {
  final DateTime selected;
  final DateTime now;

  /// Первый день недели: 1 — понедельник, 7 — воскресенье.
  final int weekStartDay;
  final String locale;
  final ValueChanged<DateTime> onPick;

  /// Есть ли события в этот день — строит точку под числом сам вызывающий:
  /// события недели читаются, когда неделя на экране.
  final Widget Function(DateTime weekStart, Widget Function(Set<int> busy) build) withBusyDays;

  const WeekStrip({
    super.key,
    required this.selected,
    required this.now,
    required this.weekStartDay,
    required this.locale,
    required this.onPick,
    required this.withBusyDays,
  });

  @override
  State<WeekStrip> createState() => _WeekStripState();
}

class _WeekStripState extends State<WeekStrip> {
  static const _base = 5000;
  late DateTime _origin = CalendarViewUtils.weekStart(widget.selected, widget.weekStartDay);
  final _pager = PageController(initialPage: _base);

  @override
  void didUpdateWidget(covariant WeekStrip old) {
    super.didUpdateWidget(old);
    if (old.weekStartDay != widget.weekStartDay) {
      _origin = CalendarViewUtils.weekStart(widget.selected, widget.weekStartDay);
      if (_pager.hasClients) _pager.jumpToPage(_base);
      return;
    }
    if (CalendarViewUtils.sameDay(old.selected, widget.selected) || !_pager.hasClients) return;
    final page = _pageOf(widget.selected);
    final at = _pager.page?.round() ?? _base;
    if (page == at) return;
    // Соседняя неделя — перелистнуть, дальняя — сразу.
    if ((page - at).abs() > 1 || Motion.off(context)) {
      _pager.jumpToPage(page);
    } else {
      _pager.animateToPage(page, duration: Motion.ms(context, Motion.expand), curve: Motion.enter);
    }
  }

  @override
  void dispose() {
    _pager.dispose();
    super.dispose();
  }

  /// Дни считаются по календарю, а не по часам: переход на летнее время не
  /// сдвигает неделю.
  int _pageOf(DateTime d) {
    final w = CalendarViewUtils.weekStart(d, widget.weekStartDay);
    final days = DateTime.utc(w.year, w.month, w.day)
        .difference(DateTime.utc(_origin.year, _origin.month, _origin.day))
        .inDays;
    return _base + (days / 7).round();
  }

  DateTime _start(int page) =>
      DateTime(_origin.year, _origin.month, _origin.day + (page - _base) * 7);

  @override
  Widget build(BuildContext context) => TextScaleCap.compact(
        child: Builder(
          builder: (context) => Padding(
            padding: const EdgeInsets.fromLTRB(0, Space.xs, 0, Space.s),
            child: CanvasCard(
              child: SizedBox(
                height: context.textExtent(40, fixed: Space.xxl, max: TextScaleLimits.compact),
                child: PageView.builder(
                  controller: _pager,
                  itemBuilder: (context, page) {
                    final start = _start(page);
                    return widget.withBusyDays(
                      start,
                      (busy) => Padding(
                        padding: const EdgeInsets.all(Space.xs),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < 7; i++)
                              Expanded(child: _day(context, DateTime(start.year, start.month, start.day + i), busy)),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );

  Widget _day(BuildContext context, DateTime d, Set<int> busy) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final selected = CalendarViewUtils.sameDay(d, widget.selected);
    final today = CalendarViewUtils.sameDay(d, widget.now);
    final fg = selected
        ? scheme.onPrimary
        : today
            ? scheme.primary
            : scheme.onSurface;
    return Semantics(
      button: true,
      selected: selected,
      label: DateFormat('EEEE, d MMMM', widget.locale).format(d),
      excludeSemantics: true,
      onTap: () => widget.onPick(d),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.xxs),
        child: Material(
          color: selected ? scheme.primary : Colors.transparent,
          borderRadius: Radii.fieldAll,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('week_day_${d.day}'),
            onTap: () {
              HapticFeedback.selectionClick();
              widget.onPick(d);
            },
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  DateFormat('EEE', widget.locale).format(d),
                  maxLines: 1,
                  style: theme.textTheme.labelSmall
                      ?.copyWith(color: selected ? scheme.onPrimary : scheme.onSurfaceVariant),
                ),
              ),
              const SizedBox(height: Space.xxs),
              Text('${d.day}',
                  maxLines: 1, style: theme.textTheme.titleMedium?.copyWith(color: fg, fontWeight: FontWeight.w700)),
              const SizedBox(height: Space.xxs),
              Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: busy.contains(d.day) ? fg.withValues(alpha: 0.7) : Colors.transparent,
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

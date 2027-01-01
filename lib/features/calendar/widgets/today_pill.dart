// lib/features/calendar/widgets/today_pill.dart
// Всплывающая кнопка «Сегодня» в календаре (21.12.2026, просьба владельца:
// «пользователи не всегда понимают, куда перелистнули»). Появляется над
// нижней панелью, когда сегодняшнего дня нет на экране: перелистнули день,
// неделю или месяц, выбрали дату или прокрутили «Расписание». Стрелка
// показывает, в какую сторону сегодня. Кнопка с числом дня в шапке осталась —
// всплывающая заметнее и подсказывает, что ушли от сегодня.

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../settings/providers/module_settings_provider.dart' show CalendarDefaultView;
import '../../../widgets/common/glass_surface.dart';
import '../../../widgets/common/ui_zoom.dart';

/// Где сегодняшний день относительно показанного: 0 — на экране, -1 —
/// раньше (листать назад, в «Расписании» — вверх), 1 — позже.
///
/// [anchor] — первый день страницы (день, первый день недели или трёх
/// дней, первое число месяца), [days] — дней на странице сетки (1, 3, 7).
/// «Расписание» начинается с [agendaFrom]; [agendaScrolled] — ленту
/// прокрутили так, что её начало ушло с экрана.
int todayDirection({
  required CalendarDefaultView view,
  required DateTime today,
  required DateTime anchor,
  required int days,
  required DateTime agendaFrom,
  bool agendaScrolled = false,
}) {
  final t = DateTime(today.year, today.month, today.day);
  switch (view) {
    case CalendarDefaultView.agenda:
      final from = DateTime(agendaFrom.year, agendaFrom.month, agendaFrom.day);
      if (from.isAfter(t)) return -1;
      // Подгрузили прошлые дни — сегодня ниже их.
      if (from.isBefore(t)) return 1;
      return agendaScrolled ? -1 : 0;
    case CalendarDefaultView.month:
      return ((t.year - anchor.year) * 12 + t.month - anchor.month).sign;
    case CalendarDefaultView.day:
    case CalendarDefaultView.threeDay:
    case CalendarDefaultView.week:
      final start = DateTime(anchor.year, anchor.month, anchor.day);
      if (t.isBefore(start)) return -1;
      final end = DateTime(start.year, start.month, start.day + (days < 1 ? 1 : days));
      return t.isBefore(end) ? 0 : 1;
  }
}

/// Кнопка «Сегодня» со стрелкой в сторону сегодняшнего дня. [direction] 0 —
/// кнопки нет (плавно исчезает). [vertical] — «Расписание»: стрелка вверх
/// или вниз, у сетки — влево или вправо (в языках справа налево значки
/// отражаются сами).
class CalendarTodayPill extends StatelessWidget {
  final int direction;
  final bool vertical;
  final String label;
  final VoidCallback onTap;

  const CalendarTodayPill({
    super.key,
    required this.direction,
    required this.label,
    required this.onTap,
    this.vertical = false,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final shown = direction != 0;
    final duration = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 200);
    final IconData icon = vertical
        ? (direction < 0 ? AppIcons.keyboard_arrow_up : AppIcons.keyboard_arrow_down)
        : (direction < 0 ? AppIcons.chevron_left : AppIcons.chevron_right);
    final arrow = Icon(icon, size: Sizes.iconInline, color: scheme.onPrimaryContainer);
    // Стрелка — со стороны сегодняшнего дня: «‹ Сегодня» или «Сегодня ›».
    final before = vertical || direction < 0;
    return IgnorePointer(
      ignoring: !shown,
      child: AnimatedSlide(
        offset: shown ? Offset.zero : const Offset(0, 0.6),
        duration: duration,
        curve: Curves.easeOutCubic,
        child: AnimatedOpacity(
          opacity: shown ? 1 : 0,
          duration: duration,
          child: Semantics(
            button: true,
            label: label,
            excludeSemantics: true,
            onTap: shown ? onTap : null,
            child: GlassSurface(
              key: const ValueKey('calendar_today_pill'),
              color: scheme.primaryContainer,
              foreground: scheme.onPrimaryContainer,
              radius: BorderRadius.circular(Space.xl),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: shown ? onTap : null,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: UiZoom.tap(context, 44)),
                  child: Padding(
                    padding: EdgeInsetsDirectional.only(
                      start: before ? Space.m : Space.l,
                      end: before ? Space.l : Space.m,
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      if (before) ...[arrow, const SizedBox(width: Space.xs)],
                      Text(label,
                          maxLines: 1,
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: scheme.onPrimaryContainer)),
                      if (!before) ...[const SizedBox(width: Space.xs), arrow],
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

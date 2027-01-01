// lib/features/assignments/gantt_chart.dart
// Диаграмма Ганта проекта (просьба владельца 12.11.2026, как Timeline в
// Jira и MS Project): этапы строками, полоса — от начала до срока, заливка —
// доля выполненного, цвет — статус; просроченный этап — красной рамкой;
// линия «сегодня»; стрелки «после этапа» (окончание → начало). Названия
// этапов — слева и не уезжают; дни листаются вбок. Нажатие на строку —
// карточка этапа.

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart' show DateFormat;

import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../../services/assignments/assignment_store.dart' show PlanStage;

class GanttChart extends StatefulWidget {
  final List<PlanStage> stages;
  final DateTime today;
  final void Function(String stageId)? onTap;

  /// Номера строк («1. Сбор») — у этапов проекта; у сводки поручений — нет.
  final bool numbered;

  /// Вторая строка названия — исполнитель (PlanStage.assignee).
  final bool showAssignee;

  /// Открыть на сегодняшнем дне (сводка), а не на первом незавершённом.
  final bool focusToday;

  /// Вид строк по id (сводка, 16.11.2026): цвет моей роли — полоска слева
  /// и лёгкий фон строки; отступ — этап внутри проекта.
  final Map<String, GanttRowStyle> styles;

  /// Срок — подписью у конца полосы («до 18.11»; прошёл — красным).
  final bool dueLabels;

  const GanttChart({
    super.key,
    required this.stages,
    required this.today,
    this.onTap,
    this.numbered = true,
    this.showAssignee = false,
    this.focusToday = false,
    this.styles = const {},
    this.dueLabels = false,
  });

  static const rowHeight = 40.0;
  static const headerHeight = 44.0;
  static const dayWidth = 30.0;

  @override
  State<GanttChart> createState() => _GanttChartState();
}

class _GanttChartState extends State<GanttChart> {
  final _scroll = ScrollController();
  bool _scrolledToToday = false;

  DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  ({DateTime from, int days}) _range() {
    final dates = <DateTime>[
      _day(widget.today),
      for (final s in widget.stages) ...[if (s.start != null) _day(s.start!), if (s.due != null) _day(s.due!)],
    ];
    var from = dates.reduce((a, b) => a.isBefore(b) ? a : b).subtract(const Duration(days: 1));
    // Справа — место для подписи срока.
    var to = dates.reduce((a, b) => a.isAfter(b) ? a : b).add(Duration(days: widget.dueLabels ? 4 : 2));
    // Не меньше двух недель — диаграмма не сжимается в столбик.
    if (to.difference(from).inDays < 14) to = from.add(const Duration(days: 14));
    from = DateTime(from.year, from.month, from.day);
    return (from: from, days: to.difference(from).inDays + 1);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final range = _range();
    final rows = widget.stages.length;
    final height = GanttChart.headerHeight + rows * GanttChart.rowHeight + Space.s;
    final width = range.days * GanttChart.dayWidth;
    if (!_scrolledToToday) {
      _scrolledToToday = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scroll.hasClients) return;
        // С начала первого незавершённого этапа (видно, сколько сделано и
        // что впереди), а если он ещё не начался — с сегодня.
        DateTime? focus;
        for (final s in widget.stages) {
          if (s.status == 4 || s.status == 6) continue;
          final d = s.start ?? s.due;
          if (d != null && (focus == null || _day(d).isBefore(focus))) focus = _day(d);
        }
        final today = _day(widget.today);
        final at = widget.focusToday || focus == null || today.isBefore(focus) ? today : focus;
        // С сегодня — немного прошлого слева (видно опоздавших).
        final back = widget.focusToday ? 5 : 1;
        final x = at.difference(range.from).inDays * GanttChart.dayWidth - back * GanttChart.dayWidth;
        _scroll.jumpTo(x.clamp(0, _scroll.position.maxScrollExtent));
      });
    }
    // Колонка названий — шире на планшете и компьютере.
    final screen = MediaQuery.sizeOf(context).width;
    final namesWidth = screen >= 1000 ? 260.0 : (screen >= 600 ? 200.0 : (widget.showAssignee ? 156.0 : 132.0));
    final names = SizedBox(
      width: namesWidth,
      height: height,
      child: Column(children: [
        // Месяц первого видного дня — над названиями, при листании меняется.
        SizedBox(
          height: GanttChart.headerHeight,
          child: Align(
            alignment: Alignment.bottomLeft,
            child: Padding(
              padding: const EdgeInsets.only(left: Space.m, bottom: 6),
              child: ListenableBuilder(
                listenable: _scroll,
                builder: (context, _) {
                  final off = _scroll.hasClients ? _scroll.offset : 0.0;
                  final first = range.from.add(Duration(days: (off / GanttChart.dayWidth).round().clamp(0, range.days - 1)));
                  return Text(DateFormat('LLLL yyyy', l10n.localeCode).format(first),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(fontWeight: FontWeight.w700));
                },
              ),
            ),
          ),
        ),
        for (var i = 0; i < rows; i++)
          InkWell(
            onTap: widget.onTap == null ? null : () => widget.onTap!(widget.stages[i].id),
            child: Container(
              height: GanttChart.rowHeight,
              decoration: BoxDecoration(
                color: widget.styles[widget.stages[i].id]?.accent?.withValues(alpha: 0.10),
                border: widget.styles[widget.stages[i].id]?.accent == null
                    ? null
                    : Border(left: BorderSide(color: widget.styles[widget.stages[i].id]!.accent!, width: 4)),
              ),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.only(
                      left: Space.m + 14.0 * (widget.styles[widget.stages[i].id]?.indent ?? 0), right: Space.xs),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(widget.numbered ? '${i + 1}. ${widget.stages[i].title}' : widget.stages[i].title,
                        maxLines: widget.showAssignee ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w500)),
                    if (widget.showAssignee && (widget.stages[i].assignee ?? '').isNotEmpty)
                      Text(widget.stages[i].assignee!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(color: AppColors.mutedText(context))),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
    final chart = SingleChildScrollView(
      controller: _scroll,
      scrollDirection: Axis.horizontal,
      child: GestureDetector(
        onTapUp: widget.onTap == null
            ? null
            : (d) {
                final i = ((d.localPosition.dy - GanttChart.headerHeight) / GanttChart.rowHeight).floor();
                if (i >= 0 && i < rows) widget.onTap!(widget.stages[i].id);
              },
        child: CustomPaint(
          size: Size(width, height),
          painter: _GanttPainter(
            stages: widget.stages,
            from: range.from,
            days: range.days,
            today: _day(widget.today),
            locale: l10n.localeCode,
            colors: _GanttColors.of(context),
            textStyle: theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11),
            styles: widget.styles,
            dueLabel: widget.dueLabels ? l10n.tr('assignDueShort') : null,
          ),
        ),
      ),
    );
    return Semantics(
      label: l10n.tr('projPlan'),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        names,
        Expanded(child: chart),
      ]),
    );
  }
}

class _GanttColors {
  final Color grid;
  final Color weekend;
  final Color text;
  final Color muted;
  final Color today;
  final Color open;
  final Color progress;
  final Color review;
  final Color done;
  final Color late;
  final Color waiting;
  final Color arrow;
  final Color surface;

  const _GanttColors({
    required this.grid,
    required this.weekend,
    required this.text,
    required this.muted,
    required this.today,
    required this.open,
    required this.progress,
    required this.review,
    required this.done,
    required this.late,
    required this.waiting,
    required this.arrow,
    required this.surface,
  });

  static _GanttColors of(BuildContext context) {
    final s = Theme.of(context).colorScheme;
    return _GanttColors(
      grid: s.outlineVariant.withValues(alpha: 0.5),
      weekend: s.onSurface.withValues(alpha: 0.04),
      text: s.onSurface,
      muted: AppColors.mutedText(context),
      today: AppColors.errorText(context),
      open: s.primary.withValues(alpha: 0.25),
      progress: s.primary,
      review: const Color(0xFFE0A100),
      done: AppColors.successText(context),
      late: AppColors.errorText(context),
      waiting: s.outline.withValues(alpha: 0.35),
      arrow: s.onSurfaceVariant,
      surface: s.surface,
    );
  }
}

/// Вид строки диаграммы: [accent] — цвет моей роли, [indent] — уровень
/// (этап внутри проекта — 1).
class GanttRowStyle {
  final Color? accent;
  final int indent;
  const GanttRowStyle({this.accent, this.indent = 0});
}

class _GanttPainter extends CustomPainter {
  final List<PlanStage> stages;
  final DateTime from;
  final int days;
  final DateTime today;
  final String locale;
  final _GanttColors colors;
  final TextStyle textStyle;
  final Map<String, GanttRowStyle> styles;

  /// Подпись срока («до {due}»); null — без подписей.
  final String? dueLabel;

  _GanttPainter({
    required this.stages,
    required this.from,
    required this.days,
    required this.today,
    required this.locale,
    required this.colors,
    required this.textStyle,
    this.styles = const {},
    this.dueLabel,
  });

  static const _done = 4;
  static const _review = 3;
  static const _cancelled = 6;

  double _x(DateTime d) =>
      DateTime(d.year, d.month, d.day).difference(from).inDays * GanttChart.dayWidth;

  void _text(Canvas c, String t, Offset at, {Color? color, bool bold = false, double? maxWidth}) {
    final tp = TextPainter(
      text: TextSpan(text: t, style: textStyle.copyWith(color: color ?? colors.muted, fontWeight: bold ? FontWeight.w700 : null)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxWidth ?? 200);
    tp.paint(c, at);
  }

  ({Rect bar, PlanStage s})? _bar(int i) {
    final s = stages[i];
    final start = s.start ?? s.due;
    final end = s.due ?? s.start;
    if (start == null || end == null) return null;
    final top = GanttChart.headerHeight + i * GanttChart.rowHeight + 10;
    final x1 = _x(start) + 2;
    final x2 = _x(end) + GanttChart.dayWidth - 2;
    return (bar: Rect.fromLTRB(x1, top, math.max(x2, x1 + 6), top + GanttChart.rowHeight - 20), s: s);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = colors.grid
      ..strokeWidth = 1;
    final weekend = Paint()..color = colors.weekend;
    final dayFmt = DateFormat('d', locale);
    final monFmt = DateFormat('LLL', locale);
    // Дни: выходные тоном, сетка, числа; месяц — у первого числа (месяц
    // первого видного дня — над названиями этапов).
    for (var i = 0; i < days; i++) {
      final d = from.add(Duration(days: i));
      final x = i * GanttChart.dayWidth;
      if (d.weekday >= 6) {
        canvas.drawRect(
            Rect.fromLTWH(x, GanttChart.headerHeight, GanttChart.dayWidth, size.height - GanttChart.headerHeight), weekend);
      }
      canvas.drawLine(Offset(x, GanttChart.headerHeight - 4), Offset(x, size.height), grid);
      _text(canvas, dayFmt.format(d), Offset(x + 8, GanttChart.headerHeight - 20),
          color: d == today ? colors.today : colors.muted, bold: d == today);
      if (d.day == 1 && i > 0) {
        _text(canvas, monFmt.format(d), Offset(x + 4, 4), color: colors.text, bold: true, maxWidth: 90);
      }
    }
    canvas.drawLine(const Offset(0, GanttChart.headerHeight), Offset(size.width, GanttChart.headerHeight), grid);
    for (var r = 1; r <= stages.length; r++) {
      final y = GanttChart.headerHeight + r * GanttChart.rowHeight;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid..color = colors.grid.withValues(alpha: 0.3));
    }

    // Стрелки «после этапа»: из конца предыдущего — в начало следующего.
    final bars = {for (var i = 0; i < stages.length; i++) stages[i].id: _bar(i)};
    final arrow = Paint()
      ..color = colors.arrow
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (final s in stages) {
      final to = bars[s.id];
      final fromBar = s.after == null ? null : bars[s.after];
      if (to == null || fromBar == null) continue;
      final a = Offset(fromBar.bar.right, fromBar.bar.center.dy);
      final b = Offset(to.bar.left, to.bar.center.dy);
      final midX = math.max(a.dx + 6, b.dx - 8);
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..lineTo(midX, a.dy)
        ..lineTo(midX, b.dy)
        ..lineTo(b.dx - 1, b.dy);
      canvas.drawPath(path, arrow);
      final head = Path()
        ..moveTo(b.dx - 1, b.dy)
        ..lineTo(b.dx - 6, b.dy - 4)
        ..lineTo(b.dx - 6, b.dy + 4)
        ..close();
      canvas.drawPath(head, Paint()..color = colors.arrow);
    }

    // Строки моей роли — лёгким фоном (как в колонке названий).
    for (var i = 0; i < stages.length; i++) {
      final accent = styles[stages[i].id]?.accent;
      if (accent == null) continue;
      canvas.drawRect(
          Rect.fromLTWH(0, GanttChart.headerHeight + i * GanttChart.rowHeight, size.width, GanttChart.rowHeight),
          Paint()..color = accent.withValues(alpha: 0.10));
    }
    final dueFmt = DateFormat('d.MM', locale);
    // Полосы этапов.
    final dueTexts = <(String, Offset, bool)>[];
    for (var i = 0; i < stages.length; i++) {
      final b = _bar(i);
      if (b == null) continue;
      final s = b.s;
      final r = RRect.fromRectAndRadius(b.bar, Radius.circular(Radii.of(Radii.tiny)));
      final status = s.status;
      final late = status != _done && status != _cancelled && s.due != null && DateTime(s.due!.year, s.due!.month, s.due!.day).isBefore(today);
      final base = switch (status) {
        _done => colors.done.withValues(alpha: 0.35),
        _cancelled => colors.waiting,
        null => colors.waiting,
        _ => colors.open,
      };
      canvas.drawRRect(r, Paint()..color = base);
      final fill = (status == _done ? 1.0 : s.progress).clamp(0.0, 1.0);
      if (fill > 0) {
        final color = switch (status) {
          _done => colors.done,
          _review => colors.review,
          _ => colors.progress,
        };
        canvas.save();
        canvas.clipRRect(r);
        canvas.drawRect(Rect.fromLTWH(b.bar.left, b.bar.top, b.bar.width * fill, b.bar.height), Paint()..color = color);
        canvas.restore();
      }
      if (late) {
        canvas.drawRRect(
            r,
            Paint()
              ..color = colors.late
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2);
      }
      // Фактическое окончание принятого этапа — ромбом.
      final doneAt = s.doneAt;
      if (status == _done && doneAt != null) {
        final cx = _x(doneAt) + GanttChart.dayWidth / 2;
        final cy = b.bar.center.dy;
        final d = Path()
          ..moveTo(cx, cy - 6)
          ..lineTo(cx + 6, cy)
          ..lineTo(cx, cy + 6)
          ..lineTo(cx - 6, cy)
          ..close();
        canvas.drawPath(d, Paint()..color = colors.done);
      }
      // Срок — у конца полосы; прошёл — красным. Рисуется поверх линии
      // «сегодня» (ниже), на подложке.
      final dl = dueLabel;
      if (dl != null && s.due != null && status != _done) {
        dueTexts.add((dl.replaceAll('{due}', dueFmt.format(s.due!)), Offset(b.bar.right + 6, b.bar.center.dy), late));
      }
      final pct = '${(fill * 100).round()}%';
      if (fill > 0 && fill < 1 && b.bar.width > 34) {
        final h = (textStyle.fontSize ?? 11) * 1.3;
        // На заливке — белым, на светлой части полосы — обычным цветом.
        _text(canvas, pct, Offset(b.bar.left + 6, b.bar.center.dy - h / 2),
            color: b.bar.width * fill >= 34 ? Colors.white : colors.text, maxWidth: b.bar.width - 8);
      }
    }

    // Сегодня — вертикальной линией.
    final tx = _x(today) + GanttChart.dayWidth / 2;
    if (tx >= 0 && tx <= size.width) {
      canvas.drawLine(
          Offset(tx, GanttChart.headerHeight - 6),
          Offset(tx, size.height),
          Paint()
            ..color = colors.today
            ..strokeWidth = 1.5);
    }
    for (final (t, at, late) in dueTexts) {
      final tp = TextPainter(
        text: TextSpan(
            text: t,
            style: textStyle.copyWith(color: late ? colors.late : colors.muted, fontWeight: late ? FontWeight.w700 : null)),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout(maxWidth: 90);
      final o = Offset(at.dx, at.dy - tp.height / 2);
      canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(o.dx - 3, o.dy - 1, tp.width + 6, tp.height + 2), Radius.circular(Radii.of(Radii.tiny))),
          Paint()..color = colors.surface.withValues(alpha: 0.85));
      tp.paint(canvas, o);
    }
  }

  @override
  bool shouldRepaint(covariant _GanttPainter old) =>
      old.stages != stages || old.from != from || old.days != days || old.today != today || old.styles != styles;
}

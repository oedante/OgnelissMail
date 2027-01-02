// lib/widgets/ui/live_rows.dart
// Раскрытие и живые списки (02.01.2027, просьба владельца: микроанимации
// «новые события, отметка пунктов, раскрытие любых панелей»).
//
//  · [Unfold] — панель раскрывается и сворачивается по высоте, а не рывком;
//  · [LiveRows] — в показанном списке новая строка раздвигает соседей,
//    убранная — смыкает их;
//  · [JustAddedGlow] — только что созданное подсвечено один раз.
//
// Правила — docs/design/MOTION.md: строки при прокрутке и первый показ списка
// стоят на месте, движение есть только у того, что изменилось на глазах.

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/utils/just_added.dart';
import '../../core/utils/motion.dart';
import 'motion_widgets.dart';

/// Панель под строкой-заголовком: [open] — раскрыта. Свёрнутое не строится
/// вовсе, первый показ — сразу в нужном виде.
class Unfold extends StatefulWidget {
  final bool open;
  final WidgetBuilder builder;
  const Unfold({super.key, required this.open, required this.builder});

  @override
  State<Unfold> createState() => _UnfoldState();
}

class _UnfoldState extends State<Unfold> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, value: widget.open ? 1 : 0);
  late final _size = CurvedAnimation(parent: _c, curve: Motion.move, reverseCurve: Motion.move.flipped);

  @override
  void didUpdateWidget(Unfold old) {
    super.didUpdateWidget(old);
    if (old.open == widget.open) return;
    _c.duration = Motion.ms(context, Motion.expand);
    (widget.open ? _c.forward() : _c.reverse()).ignore();
  }

  @override
  void dispose() {
    _size.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (context, _) {
          if (_c.isDismissed && !widget.open) return const SizedBox.shrink();
          // Сворачивается — нажать и услышать уже нельзя.
          return _Reveal(
            factor: _size,
            child: IgnorePointer(
              ignoring: !widget.open,
              child: ExcludeSemantics(
                excluding: !widget.open,
                child: ExcludeFocus(excluding: !widget.open, child: Builder(builder: widget.builder)),
              ),
            ),
          );
        },
      );
}

/// Размер содержимого меняется плавно: строк стало больше или меньше, а
/// заголовка с отдельной панелью нет (превью письма, участники встречи).
class SmoothSize extends StatelessWidget {
  final Widget child;
  const SmoothSize({super.key, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedSize(
        duration: Motion.ms(context, Motion.expand),
        curve: Motion.move,
        alignment: AlignmentDirectional.topStart,
        child: child,
      );
}

/// Строка [LiveRows]. [twin] — чем строка остаётся собой, если сменился её
/// id (задача ушла на сервер и получила его номер): такая замена — без
/// движения.
class LiveRow {
  final String id;
  final Object? twin;
  final Widget child;
  const LiveRow(this.id, this.child, {this.twin});
}

/// Список, который меняется на глазах. Строки [rows] отдаются в [builder]
/// обёрнутыми — вместе с теми, что ещё смыкаются; пустой список — пора
/// показать «пусто».
///
/// [scope] сменился (другой список, день, поиск) — это другое содержимое, без
/// движения. Меняется сразу больше [most] строк — тоже: пришла
/// синхронизация, а не одно изменение.
class LiveRows extends StatefulWidget {
  final Object? scope;
  final List<LiveRow> rows;

  /// Ушли под пальцем (свайп): место уже сомкнулось.
  final Set<String> swept;
  final Widget Function(BuildContext context, List<Widget> rows) builder;

  static const most = 3;

  const LiveRows({super.key, this.scope, required this.rows, this.swept = const {}, required this.builder});

  @override
  State<LiveRows> createState() => _LiveRowsState();
}

class _LiveRowsState extends State<LiveRows> {
  late List<LiveRow> _shown = widget.rows;
  final _leaving = <String>{};
  final _entering = <String>{};

  /// Строки, построенные сейчас: за экраном двигать нечего.
  final _built = <String>{};

  @override
  void didUpdateWidget(LiveRows old) {
    super.didUpdateWidget(old);
    final rows = widget.rows;
    final now = {for (final r in rows) r.id};
    final before = {for (final r in _shown) r.id};
    final gone = [
      for (final r in _shown)
        if (!now.contains(r.id) && !widget.swept.contains(r.id)) r,
    ];
    final added = [
      for (final r in rows)
        if (!before.contains(r.id)) r,
    ];
    // Сменился только номер записи — строка та же.
    for (final a in [...added]) {
      final i = a.twin == null ? -1 : gone.indexWhere((g) => g.twin == a.twin);
      if (i < 0) continue;
      gone.removeAt(i);
      added.remove(a);
    }
    final fresh = gone.where((r) => !_leaving.contains(r.id)).length;
    _entering.clear();
    if (old.scope != widget.scope || Motion.off(context) || added.length > LiveRows.most || fresh > LiveRows.most) {
      _leaving.clear();
      _shown = rows;
      return;
    }
    gone.removeWhere((r) => !_built.contains(r.id));
    _leaving
      ..clear()
      ..addAll([for (final r in gone) r.id]);
    _entering.addAll([for (final r in added) r.id]);
    if (_entering.isNotEmpty) {
      // Не построилась сразу (за экраном) — потом появится уже на месте.
      WidgetsBinding.instance.addPostFrameCallback((_) => _entering.clear());
    }
    if (gone.isEmpty) {
      _shown = rows;
      return;
    }
    // Уходящая строка — там же, где была: сразу за своей прежней соседкой.
    final merged = [...rows];
    String? prev;
    for (final r in _shown) {
      if (_leaving.contains(r.id)) {
        merged.insert(prev == null ? 0 : merged.indexWhere((m) => m.id == prev) + 1, r);
        prev = r.id;
      } else if (now.contains(r.id)) {
        prev = r.id;
      }
    }
    _shown = merged;
  }

  void _left(String id) {
    if (!mounted || !_leaving.remove(id)) return;
    setState(() => _shown = [
          for (final r in _shown)
            if (r.id != id) r,
        ]);
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, [
        for (final r in _shown)
          _LiveRow(key: ValueKey('live_${r.id}'), id: r.id, list: this, leaving: _leaving.contains(r.id), child: r.child),
      ]);
}

class _LiveRow extends StatefulWidget {
  final String id;
  final _LiveRowsState list;
  final bool leaving;
  final Widget child;
  const _LiveRow({super.key, required this.id, required this.list, required this.leaving, required this.child});

  @override
  State<_LiveRow> createState() => _LiveRowState();
}

class _LiveRowState extends State<_LiveRow> with SingleTickerProviderStateMixin {
  late final bool _enter = widget.list._entering.contains(widget.id);

  /// Заводится при первом движении: строк в списке много, меняется одна.
  AnimationController? _c;
  CurvedAnimation? _size;

  /// Убранная строка мгновение стоит: успевает прорисоваться галочка
  /// «выполнено» — и только потом смыкается.
  static const _hold = Motion.swap / (Motion.swap + Motion.expand);

  void _start(double from) {
    _c ??= AnimationController(vsync: this, value: from)
      ..addStatusListener((s) {
        if (s != AnimationStatus.dismissed || !widget.leaving) return;
        WidgetsBinding.instance.addPostFrameCallback((_) => widget.list._left(widget.id));
      });
    _size ??= CurvedAnimation(
      parent: _c!,
      curve: Motion.move,
      reverseCurve: Interval(0, 1 - _hold, curve: Motion.move.flipped),
    );
  }

  @override
  void initState() {
    super.initState();
    widget.list._built.add(widget.id);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_enter || _c != null) return;
    _start(0);
    _c!
      ..duration = Motion.ms(context, Motion.expand)
      ..forward().ignore();
  }

  @override
  void didUpdateWidget(_LiveRow old) {
    super.didUpdateWidget(old);
    if (old.leaving == widget.leaving) return;
    _start(1);
    if (widget.leaving) {
      _c!
        ..reverseDuration = Motion.ms(context, Motion.swap + Motion.expand)
        ..reverse().ignore();
    } else {
      // Вернули («Отменить»), пока строка смыкалась.
      _c!
        ..duration = Motion.ms(context, Motion.expand)
        ..forward().ignore();
    }
  }

  @override
  void dispose() {
    widget.list._built.remove(widget.id);
    if (widget.leaving) {
      // Уехала за экран, не успев сомкнуться.
      final list = widget.list, id = widget.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => list._left(id));
    }
    _size?.dispose();
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Reveal(
        factor: _size ?? kAlwaysCompleteAnimation,
        child: IgnorePointer(
          ignoring: widget.leaving,
          child: ExcludeSemantics(excluding: widget.leaving, child: widget.child),
        ),
      );
}

/// Подсветить строку, если её только что создали ([JustAdded]): горит, пока
/// уезжает окно создания, и гаснет.
class JustAddedGlow extends StatelessWidget {
  final Added kind;
  final String id;
  final BorderRadius? borderRadius;
  final Widget child;
  const JustAddedGlow({super.key, required this.kind, required this.id, this.borderRadius, required this.child});

  @override
  Widget build(BuildContext context) =>
      ChangeGlow(play: JustAdded.has(kind, id), long: true, borderRadius: borderRadius, child: child);
}

/// Раскрытая на [factor] часть: высота и проявление вместе.
class _Reveal extends StatelessWidget {
  final Animation<double> factor;
  final Widget child;
  const _Reveal({required this.factor, required this.child});

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: factor, child: _Clip(factor: factor, child: child));
}

/// Содержимое, видное сверху на долю [factor] своей высоты. Ограничения
/// ширины проходят как есть (SizeTransition их ослабляет, и строка без своей
/// ширины сжималась бы).
class _Clip extends SingleChildRenderObjectWidget {
  final Animation<double> factor;
  const _Clip({required this.factor, required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderReveal(factor);

  @override
  void updateRenderObject(BuildContext context, _RenderReveal renderObject) => renderObject.factor = factor;
}

class _RenderReveal extends RenderProxyBox {
  _RenderReveal(this._factor);

  Animation<double> _factor;
  set factor(Animation<double> v) {
    if (identical(v, _factor)) return;
    if (attached) {
      _factor.removeListener(markNeedsLayout);
      v.addListener(markNeedsLayout);
    }
    _factor = v;
    markNeedsLayout();
  }

  double get _part => _factor.value.clamp(0.0, 1.0);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _factor.addListener(markNeedsLayout);
  }

  @override
  void detach() {
    _factor.removeListener(markNeedsLayout);
    super.detach();
  }

  Size _sized(BoxConstraints c, Size inner) => c.constrain(Size(inner.width, inner.height * _part));

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = constraints.smallest;
      return;
    }
    c.layout(constraints, parentUsesSize: true);
    size = _sized(constraints, c.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      child == null ? constraints.smallest : _sized(constraints, child!.getDryLayout(constraints));

  @override
  double computeMinIntrinsicHeight(double width) => super.computeMinIntrinsicHeight(width) * _part;

  @override
  double computeMaxIntrinsicHeight(double width) => super.computeMaxIntrinsicHeight(width) * _part;

  final _clip = LayerHandle<ClipRectLayer>();

  @override
  void paint(PaintingContext context, Offset offset) {
    final part = _part;
    _clip.layer = switch (part) {
      1 => null,
      0 => null,
      _ => context.pushClipRect(needsCompositing, offset, Offset.zero & size, super.paint, oldLayer: _clip.layer),
    };
    if (part == 1) super.paint(context, offset);
  }

  @override
  void dispose() {
    _clip.layer = null;
    super.dispose();
  }
}

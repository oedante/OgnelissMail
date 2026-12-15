// lib/widgets/navigation/bar_island_over.dart
// Содержимое под островом (2.7.22, владелец 15.12.2026: «Давай панель
// внутри письма и контакта тоже сделаем островом»). Там, где нет Scaffold с
// extendBody (шторка карточки контакта), остров кладётся поверх содержимого
// у нижнего края, а содержимое получает его высоту отступом снизу: конец
// прокрутки — выше острова, по краям острова видно то, что под ним.
//
// Высота острова (крупный шрифт, подписи) известна после раскладки — она
// передаётся содержимому кадром позже; до этого — [initialHeight].

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

class BarIslandOver extends StatefulWidget {
  /// Содержимое; [bottom] — высота острова: отступ снизу у прокрутки.
  final Widget Function(BuildContext context, double bottom) body;

  /// Остров (вместе с полями вокруг него).
  final Widget island;

  /// Высота острова до первой раскладки.
  final double initialHeight;

  const BarIslandOver({super.key, required this.body, required this.island, this.initialHeight = 0});

  @override
  State<BarIslandOver> createState() => _BarIslandOverState();
}

class _BarIslandOverState extends State<BarIslandOver> {
  late double _height = widget.initialHeight;

  void _measured(double h) {
    if (!mounted || h == _height) return;
    setState(() => _height = h);
  }

  @override
  Widget build(BuildContext context) => Stack(
        children: [
          widget.body(context, _height),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _MeasureHeight(onHeight: _measured, child: widget.island),
          ),
        ],
      );
}

/// Сообщает высоту [child] после кадра, когда она изменилась.
class _MeasureHeight extends SingleChildRenderObjectWidget {
  final ValueChanged<double> onHeight;
  const _MeasureHeight({required this.onHeight, super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderMeasureHeight(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderMeasureHeight renderObject) {
    renderObject.onHeight = onHeight;
  }
}

class _RenderMeasureHeight extends RenderProxyBox {
  _RenderMeasureHeight(this.onHeight);

  ValueChanged<double> onHeight;
  double? _last;

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    if (h == _last) return;
    _last = h;
    // Во время раскладки предка перестраивать нельзя — после кадра.
    SchedulerBinding.instance.addPostFrameCallback((_) => onHeight(h));
  }
}

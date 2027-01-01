// lib/widgets/common/tap_area.dart
// Область нажатия больше рисунка (27.12.2026, доступность): плашка в 32 точки
// остаётся тонкой, а попасть по ней можно, как по обычной кнопке, — 48.
//
// Нажатие мимо рисунка, но внутри области, приходит в ближайшую к пальцу точку
// рисунка: у плашки со стрелкой край со стрелкой открывает меню, остальное —
// саму плашку. Своих обработчиков нет, поэтому экранный диктор не видит
// лишней кнопки.

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../core/theme/tokens.dart';
import 'ui_zoom.dart';

class TapArea extends SingleChildRenderObjectWidget {
  /// В точках экрана — без уменьшения всего интерфейса ([UiZoom.tap]).
  final double minHeight;

  /// Узкая кнопка (один значок) — ещё и по ширине; у плашек с текстом — 0.
  final double minWidth;
  const TapArea({super.key, this.minHeight = Sizes.tapTarget, this.minWidth = 0, required Widget super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTapArea(UiZoom.tap(context, minHeight), UiZoom.tap(context, minWidth));

  @override
  void updateRenderObject(BuildContext context, covariant RenderObject renderObject) =>
      (renderObject as _RenderTapArea)
        ..minHeight = UiZoom.tap(context, minHeight)
        ..minWidth = UiZoom.tap(context, minWidth);
}

class _RenderTapArea extends RenderShiftedBox {
  _RenderTapArea(this._minHeight, this._minWidth) : super(null);

  double _minHeight;
  set minHeight(double v) {
    if (v == _minHeight) return;
    _minHeight = v;
    markNeedsLayout();
  }

  double _minWidth;
  set minWidth(double v) {
    if (v == _minWidth) return;
    _minWidth = v;
    markNeedsLayout();
  }

  Size _size(Size child, BoxConstraints c) =>
      c.constrain(Size(math.max(child.width, _minWidth), math.max(child.height, _minHeight)));

  @override
  double computeMinIntrinsicWidth(double height) => math.max(super.computeMinIntrinsicWidth(height), _minWidth);

  @override
  double computeMaxIntrinsicWidth(double height) => math.max(super.computeMaxIntrinsicWidth(height), _minWidth);

  @override
  double computeMinIntrinsicHeight(double width) => math.max(super.computeMinIntrinsicHeight(width), _minHeight);

  @override
  double computeMaxIntrinsicHeight(double width) => math.max(super.computeMaxIntrinsicHeight(width), _minHeight);

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) =>
      _size(child?.getDryLayout(constraints.loosen()) ?? Size.zero, constraints);

  @override
  void performLayout() {
    final c = child;
    if (c == null) {
      size = _size(Size.zero, constraints);
      return;
    }
    c.layout(constraints.loosen(), parentUsesSize: true);
    size = _size(c.size, constraints);
    (c.parentData! as BoxParentData).offset = Alignment.center.alongOffset(size - c.size as Offset);
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (super.hitTest(result, position: position)) return true;
    final c = child;
    if (c == null || !size.contains(position) || c.size.isEmpty) return false;
    final at = position - (c.parentData! as BoxParentData).offset;
    // На полточки внутрь: сам край рисунка нажатием не считается.
    final near = Offset(
      at.dx.clamp(0.5, math.max(0.5, c.size.width - 0.5)),
      at.dy.clamp(0.5, math.max(0.5, c.size.height - 0.5)),
    );
    return result.addWithRawTransform(
      transform: MatrixUtils.forceToPoint(near),
      position: near,
      hitTest: (result, position) => c.hitTest(result, position: near),
    );
  }
}

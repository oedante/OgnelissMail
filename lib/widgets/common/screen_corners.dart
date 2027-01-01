// lib/widgets/common/screen_corners.dart
//
// Скруглённые углы экрана (01.01.2027, просьба владельца и жалоба с форума
// «панель обрезается скруглением экрана»). Обычно низ экрана закрывает
// отступ жестовой полосы (16–24 dp) или кнопок — он больше, чем срезает угол.
// Но полосу жестов на многих телефонах скрывают, отступ становится нулевым,
// и крайние кнопки и подписи нижней панели попадали под скругление.
//
// Радиусы сообщает система: Android 12 и новее (в разделённом экране — только
// те углы, что у окна). На iPhone угол закрывает отступ полосы «Домой»; на
// Android 11 и старше радиус неизвестен — как раньше.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

abstract final class ScreenCorners {
  /// Поле по бокам, с которого начинаются кнопки и подписи у нижнего края
  /// (Space.m), и поле снизу, которое у них есть всегда.
  static const double _side = 12;
  static const double _own = 4;

  /// Насколько поднять содержимое, чтобы угол радиусом [radius] не срезал
  /// то, что начинается в [side] от края: высота дуги в этом месте.
  @visibleForTesting
  static double cut(double radius, {double side = _side}) {
    if (radius <= side) return 0;
    final dx = radius - side;
    return radius - math.sqrt(radius * radius - dx * dx);
  }

  /// Наименьший отступ снизу (точки экрана, до UiZoom). Клавиатура закрывает
  /// углы — отступ уходит вместе с её появлением, как системный.
  static double bottom(MediaQueryData mq, double zoom) {
    final corners = mq.displayCornerRadii;
    if (corners == null) return 0;
    final r = math.max(corners.bottomLeft.x, corners.bottomRight.x);
    final need = cut(r, side: _side * zoom) - _own * zoom - mq.viewInsets.bottom;
    return math.max(0, need.ceilToDouble());
  }
}

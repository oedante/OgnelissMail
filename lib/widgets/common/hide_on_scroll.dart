// lib/widgets/common/hide_on_scroll.dart
// Панели, уступающие место тексту (05.12.2026, письмо пользователя: на
// телефоне в горизонтальном режиме «ничего не видно» — шапка, адресаты и
// нижние кнопки занимали почти весь экран). Прокрутка вниз прячет верхнюю и
// нижнюю панели, прокрутка вверх и начало текста возвращают их — как в
// браузере телефона.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

/// Что делать с панелями после прокрутки [n]: true — показать, false —
/// спрятать, null — оставить как есть. Учитывается только своя
/// вертикальная прокрутка (строка чипов вбок и вложенные списки — нет).
bool? barsVisibleAfter(UserScrollNotification n) {
  if (n.depth != 0 || n.metrics.axis != Axis.vertical) return null;
  // Направление — первым: прокрутка вниз начинается, когда текст ещё в
  // самом начале.
  return switch (n.direction) {
    ScrollDirection.reverse => false,
    ScrollDirection.forward => true,
    ScrollDirection.idle => n.metrics.pixels <= n.metrics.minScrollExtent ? true : null,
  };
}

/// Верхняя панель, которая уезжает вверх по [visible] (1 — видна, 0 —
/// спрятана). Полоса под строкой состояния остаётся: текст не заходит под
/// часы и значки.
class HideableTopBar extends StatelessWidget implements PreferredSizeWidget {
  const HideableTopBar({super.key, required this.visible, required this.color, required this.child});

  final Animation<double> visible;

  /// Цвет панели — им же закрашена полоса под строкой состояния.
  final Color color;
  final PreferredSizeWidget child;

  @override
  Size get preferredSize => child.preferredSize;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final dark = ThemeData.estimateBrightnessForColor(color) == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: ColoredBox(
        color: color,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(height: top),
            SizeTransition(
              sizeFactor: visible,
              alignment: Alignment.bottomCenter,
              child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
            ),
          ],
        ),
      ),
    );
  }
}

/// Нижняя панель, которая уезжает вниз по [visible].
class HideableBottomBar extends StatelessWidget {
  const HideableBottomBar({super.key, required this.visible, required this.child});

  final Animation<double> visible;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizeTransition(sizeFactor: visible, alignment: Alignment.topCenter, child: child);
}

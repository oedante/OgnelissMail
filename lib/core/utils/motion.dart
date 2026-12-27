// lib/core/utils/motion.dart
// Движение с учётом «Уменьшить движение» — своего и системного: main.dart
// сводит оба в MediaQuery.disableAnimations (27.12.2026, доступность).
// Прокрутка к месту без анимации — прыжком: с нулевым временем
// animateTo падает на проверке.

import 'package:flutter/widgets.dart';

abstract final class Motion {
  static bool off(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration ms(BuildContext context, int milliseconds) =>
      off(context) ? Duration.zero : Duration(milliseconds: milliseconds);

  static void scrollTo(BuildContext context, ScrollController controller, double offset,
      {int milliseconds = 280, Curve curve = Curves.easeOutCubic}) {
    if (off(context)) {
      controller.jumpTo(offset);
    } else {
      controller.animateTo(offset, duration: Duration(milliseconds: milliseconds), curve: curve).ignore();
    }
  }

  static void toPage(BuildContext context, PageController controller, int page,
      {int milliseconds = 280, Curve curve = Curves.easeOutCubic}) {
    if (off(context)) {
      controller.jumpToPage(page);
    } else {
      controller.animateToPage(page, duration: Duration(milliseconds: milliseconds), curve: curve).ignore();
    }
  }
}

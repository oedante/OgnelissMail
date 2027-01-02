// lib/core/utils/motion.dart
// Единый стиль движения (01.01.2027, просьба владельца: «единый стиль
// анимаций», «сохранить плавность и минималистичность»). Основа — Material 3
// Motion: короткое движение с торможением к концу, одно на зону внимания.
//
// Длительности и кривые — только отсюда; «голых» Duration в анимациях нет
// (следит test/unit/ui_consistency_test.dart). Правила и таблица —
// docs/design/MOTION.md.
//
// Скорость — настройка «Скорость анимаций» ([MotionSpeed]): умножает все
// длительности сразу. «Без анимаций» и системное «Убрать анимацию» main.dart
// сводит в MediaQuery.disableAnimations. Прокрутка к месту без анимации —
// прыжком: с нулевым временем animateTo падает на проверке.

import 'package:flutter/widgets.dart';

/// «Скорость анимаций» в «Специальных возможностях».
enum MotionSpeed {
  off(0),
  fast(0.6),
  standard(1),
  slow(1.7);

  const MotionSpeed(this.factor);

  /// Во сколько раз длиннее обычного.
  final double factor;
}

abstract final class Motion {
  /// Отклик: нажатие, возврат размера, выбранный пункт.
  static const press = 100;

  /// Смена содержимого на том же месте: значок, подпись, лента ящика.
  static const swap = 160;

  /// Меню и карточка по удержанию.
  static const menu = 180;

  /// Раскрытие, сворачивание, вставка и удаление строки, полоса поверх ленты.
  static const expand = 200;

  /// Подсветка изменённого места ([ChangeGlow]).
  static const glow = 240;

  /// Найденная поиском настройка: подсветка строки гаснет.
  static const spot = 900;

  /// Шторка снизу.
  static const sheet = 250;
  static const sheetBack = 200;

  /// Прокрутка к месту, перелистывание.
  static const scroll = 280;

  /// Новый экран и возврат. Письмо — короче: его тело ждёт конца перехода.
  static const screen = 300;
  static const screenBack = 250;
  static const mail = 260;
  static const mailBack = 220;

  /// Появление: быстро начать и мягко остановиться.
  static const Curve enter = Curves.easeOutCubic;

  /// Исчезновение: уходит с ускорением.
  static const Curve exit = Curves.easeInCubic;

  /// Изменение размера и места (Material 3, «standard»).
  static const Curve move = Cubic(0.2, 0, 0, 1);

  /// Скорость из настроек; [MotionSpeed.off] — и при системном «Убрать
  /// анимацию». Ставит main.dart.
  static MotionSpeed speed = MotionSpeed.standard;

  static bool off(BuildContext context) =>
      speed == MotionSpeed.off || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);

  /// Длительность с учётом скорости — где контекста нет (переходы, темы).
  static Duration time(int milliseconds) => Duration(microseconds: (milliseconds * 1000 * speed.factor).round());

  /// Длительность с учётом скорости и «Убрать анимацию».
  static Duration ms(BuildContext context, int milliseconds) => off(context) ? Duration.zero : time(milliseconds);

  static void scrollTo(BuildContext context, ScrollController controller, double offset) {
    if (off(context)) {
      controller.jumpTo(offset);
    } else {
      controller.animateTo(offset, duration: time(scroll), curve: enter).ignore();
    }
  }

  static void toPage(BuildContext context, PageController controller, int page) {
    if (off(context)) {
      controller.jumpToPage(page);
    } else {
      controller.animateToPage(page, duration: time(scroll), curve: enter).ignore();
    }
  }
}

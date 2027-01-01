// lib/core/theme/tokens.dart
// Дизайн-токены (этап 4, docs/plan/UI_REDESIGN.md). Значения — из Ogneliss
// Dialer 1.3.4. В экранах чисел нет: отступы, радиусы и размеры берутся
// отсюда, цвета — из ролей ColorScheme.

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Шкала отступов.
abstract final class Space {
  /// Под подписью раздела («воздушный» вид, 1.8.0).
  static const xxs = 2.0;
  /// Между карточками, значок — подпись.
  static const xs = 4.0;
  /// Внутри групп, вертикальное поле строки.
  static const s = 8.0;
  /// Поля экрана, между блоками панели.
  static const m = 12.0;
  /// Горизонтальное поле карточки.
  static const l = 16.0;
  /// Между разделами, низ шторки.
  static const xl = 24.0;
  /// Пустые состояния.
  static const xxl = 32.0;
}

/// Радиусы скругления.
abstract final class Radii {
  // Одна лестница на всё приложение (владелец 02.01.2027: «про радиусы — это ко
  // всему приложению»): 4 · 8 · 12 · 16 · 20 · 28. Своих чисел экраны не
  // заводят (ui_consistency_test): иначе их не меняет «Скругление» из
  // «Оформления», и кнопка с одним углом лежит в области с другим.

  /// Полоски, метки дел в сетке календаря.
  static const tiny = 4.0;
  /// Миниатюры, подложки внутри карточек, подсказки.
  static const small = 8.0;
  /// Кнопки, плашки, чипы. Мягкий стиль 1.6.20: 12 (было 8).
  static const chip = 12.0;
  /// Поля ввода и меню.
  static const field = 16.0;
  /// Карточки-группы, первая и последняя строки внутри карточки.
  /// Мягкий стиль 1.6.20: 20 (было 16).
  static const card = 20.0;
  /// Шторки, верх нижней панели.
  static const panel = 28.0;

  /// Множитель скругления из «Оформления» (1.9.x, просьба владельца
  /// 31.10.2026: малое / среднее / большое): 1 — как было. Ставит main.dart
  /// до сборки тем (как AppTheme.fontFamily); экраны, которые строятся
  /// заново со сменой темы, берут новый радиус сами.
  static double scale = 1.0;

  /// Радиус [base] с учётом [scale]. Шторки при большом скруглении — не
  /// больше 32: иначе верх шторки становится «капсулой».
  static double of(double base) => base >= panel ? (base * scale).clamp(0.0, 32.0) : base * scale;

  /// Скругление элемента внутри области [outer] в [gap] точках от её края:
  /// дуги с общим центром, зазор вдоль угла одинаковый.
  static double inside(double outer, double gap) => math.max(0, of(outer) - gap);

  /// «Капсула» высотой [height] (метка с числом, выбранная вкладка): концы
  /// полукруглые, а при малом скруглении — как у остальных углов.
  static double capsule(double height) => scale < 1 ? math.min(height / 2, of(field)) : height / 2;

  /// То же формой — для элементов, высота которых заранее не известна.
  static OutlinedBorder get capsuleShape =>
      scale < 1 ? RoundedRectangleBorder(borderRadius: fieldAll) : const StadiumBorder();

  /// Залитая кнопка-значок — как остальные кнопки.
  static OutlinedBorder get buttonShape => RoundedRectangleBorder(borderRadius: chipAll);

  static BorderRadius capsuleAll(double height) => BorderRadius.all(Radius.circular(capsule(height)));
  static BorderRadius get tinyAll => BorderRadius.all(Radius.circular(of(tiny)));
  static BorderRadius get smallAll => BorderRadius.all(Radius.circular(of(small)));
  static BorderRadius get fieldAll => BorderRadius.all(Radius.circular(of(field)));
  static BorderRadius get chipAll => BorderRadius.all(Radius.circular(of(chip)));
  static BorderRadius get cardAll => BorderRadius.all(Radius.circular(of(card)));
  static BorderRadius get panelTop => BorderRadius.vertical(top: Radius.circular(of(panel)));
}

/// Размеры элементов.
abstract final class Sizes {
  /// Минимальная область нажатия.
  static const tapTarget = 48.0;
  /// Строка письма: две строки текста.
  static const mailRow = 72.0;
  /// Строка письма с превью.
  static const mailRowPreview = 88.0;
  /// Аватар отправителя (48 — в крупном режиме).
  static const avatar = 40.0;
  static const avatarLarge = 48.0;
  /// Кнопка «Написать».
  static const composeButton = 56.0;
  /// Кнопка нижней панели — пилюля.
  static const panelPillWidth = 56.0;
  static const panelPillHeight = 32.0;
  /// Слот аватара ящика слева в нижней панели телефона.
  static const bottomLeadingWidth = 52.0;
  /// Иконки: обычная, в строке письма, в тексте.
  static const icon = 24.0;
  static const iconRow = 20.0;
  static const iconInline = 18.0;
}

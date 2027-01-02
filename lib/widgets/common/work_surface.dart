// lib/widgets/common/work_surface.dart
// Холст и поверхности концепции «Малахит» (02.01.2027,
// docs/design/MALACHITE.md). Телефон: фон экрана, на нём — группы строк
// белыми карточками ([CanvasCard]). Широкое окно: боковая панель и шапка — на
// холсте, а список и открытая карточка рядом — одной скруглённой поверхностью
// ([WorkSurface]). Высокий контраст — без карточек: строки разделяют линии.

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/ogneliss_look.dart';
import '../../core/theme/tokens.dart';
import '../navigation/app_bottom_bar.dart';
import 'adaptive_layout.dart' show Breakpoints;

/// Группа строк на фоне экрана (телефон). В широком окне и при высоком
/// контрасте — строки как есть.
class CanvasCard extends StatelessWidget {
  final Widget child;

  /// Скруглить верх и низ: карточка длинного списка собирается из строк, и
  /// углы — у первой и последней.
  final bool top;
  final bool bottom;
  const CanvasCard({super.key, required this.child, this.top = true, this.bottom = true});

  /// Строки этого экрана — карточками на холсте.
  static bool on(BuildContext context) => AppBottomBar.inUse(context) && !OgnelissLook.of(context).outlined;

  /// Заливка карточки там, где она стоит: на холсте — белая (в тёмной теме на
  /// ступень светлее), на рабочей поверхности — приглушённая, второй слой.
  static Color fill(BuildContext context) => WorkSurface.inside(context)
      ? Theme.of(context).colorScheme.surfaceContainerLow
      : AppColors.rowCard(context);

  /// Фон экрана со списком: холст под карточками, иначе — заливка списка.
  static Color background(BuildContext context) => on(context) || WorkSurface.on(context)
      ? Theme.of(context).scaffoldBackgroundColor
      : AppColors.listFill(context);

  @override
  Widget build(BuildContext context) {
    if (!on(context)) return child;
    final corner = Radius.circular(Radii.of(Radii.card));
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.m),
      child: Material(
        color: AppColors.rowCard(context),
        borderRadius: BorderRadius.vertical(top: top ? corner : Radius.zero, bottom: bottom ? corner : Radius.zero),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

/// Рабочая область широкого окна: список и то, что открыто рядом, — одна
/// поверхность со скруглением. Телефон, низкое окно (там дорога каждая точка)
/// и высокий контраст — без полей.
class WorkSurface extends StatelessWidget {
  final Widget child;

  /// Слева уже есть панель на холсте: её поля достаточно.
  final bool beside;
  const WorkSurface({super.key, required this.child, this.beside = false});

  static bool on(BuildContext context) =>
      !AppBottomBar.inUse(context) && !Breakpoints.low(context) && !OgnelissLook.of(context).outlined;

  /// Виджет стоит на рабочей поверхности, а не на холсте.
  static bool inside(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_OnSurface>() != null;

  @override
  Widget build(BuildContext context) {
    if (!on(context)) return child;
    final safe = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsetsDirectional.fromSTEB(beside ? 0 : Space.m, Space.xs, Space.m, Space.m + safe),
      child: MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: Material(
          color: AppColors.listFill(context),
          borderRadius: Radii.cardAll,
          clipBehavior: Clip.antiAlias,
          child: _OnSurface(child: child),
        ),
      ),
    );
  }
}

/// Строка списка, открытая рядом (широкое окно): заливка со скруглением и
/// полоса цвета темы у начала строки — выбор виден и без различения цветов.
/// Высота и место текста — те же, что у обычной строки.
class SelectedRow extends StatelessWidget {
  final bool selected;

  /// Заливка строки.
  final Color color;

  /// Что видно вокруг скруглённой заливки.
  final Color behind;
  final Widget child;
  const SelectedRow({
    super.key,
    required this.selected,
    required this.color,
    required this.behind,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (!selected) return Material(color: color, child: child);
    return Material(
      color: behind,
      child: Stack(children: [
        PositionedDirectional(
          start: Space.xs,
          end: Space.xs,
          top: 0,
          bottom: 0,
          child: Material(
            key: const ValueKey('selected_row'),
            color: color,
            borderRadius: Radii.chipAll,
            clipBehavior: Clip.antiAlias,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                heightFactor: 0.6,
                child: Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: Radii.capsuleAll(3),
                  ),
                ),
              ),
            ),
          ),
        ),
        Material(type: MaterialType.transparency, child: child),
      ]),
    );
  }
}

/// «Мой день» в тёмной теме — мягкое свечение вверху экрана (концепция
/// «Малахит»): цвет темы уходит в фон. Неподвижное. Светлая тема, высокий
/// контраст и чёрный фон AMOLED — ровный фон.
class DayGlow extends StatelessWidget {
  final Widget child;
  const DayGlow({super.key, required this.child});

  static bool on(BuildContext context) {
    final t = Theme.of(context);
    return t.brightness == Brightness.dark &&
        !OgnelissLook.of(context).outlined &&
        t.scaffoldBackgroundColor != Colors.black;
  }

  @override
  Widget build(BuildContext context) {
    if (!on(context)) return child;
    final t = Theme.of(context);
    final glow = t.colorScheme.primaryContainer;
    final base = t.scaffoldBackgroundColor;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: const Alignment(0.36, -1.05),
          radius: 1.25,
          colors: [glow, Color.lerp(glow, base, 0.5)!, Color.lerp(glow, base, 0.85)!, base],
          stops: const [0, 0.35, 0.7, 1],
        ),
      ),
      child: Theme(
        data: t.copyWith(
          scaffoldBackgroundColor: Colors.transparent,
          appBarTheme: t.appBarTheme.copyWith(backgroundColor: Colors.transparent),
        ),
        child: child,
      ),
    );
  }
}

class _OnSurface extends InheritedWidget {
  const _OnSurface({required super.child});

  @override
  bool updateShouldNotify(_OnSurface old) => false;
}

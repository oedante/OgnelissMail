// lib/widgets/ui/motion_widgets.dart
// Общие движения интерфейса (01.01.2027): занятая кнопка, загрузка экрана и
// подсветка изменённого места. Длительности — core/utils/motion.dart.

import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../../core/utils/motion.dart';

/// Значок, который на время работы сменяется кругом ожидания на том же
/// месте и того же размера: кнопка не меняет ширину, подпись не прыгает.
class BusyIcon extends StatelessWidget {
  final bool busy;

  /// Что показано, пока ничего не выполняется. null — пусто.
  final Widget? icon;
  /// Размер места; null — как у значка в этой кнопке.
  final double? size;

  /// Цвет круга; null — из темы.
  final Color? color;

  const BusyIcon({super.key, required this.busy, this.icon, this.size, this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size ?? IconTheme.of(context).size ?? Sizes.icon,
        child: AnimatedSwitcher(
          duration: Motion.ms(context, Motion.swap),
          switchInCurve: Motion.enter,
          switchOutCurve: Motion.exit,
          transitionBuilder: (child, a) => FadeTransition(
            opacity: a,
            child: ScaleTransition(scale: Tween(begin: 0.8, end: 1.0).animate(a), child: child),
          ),
          child: busy
              ? Padding(
                  key: const ValueKey('busy'),
                  padding: const EdgeInsets.all(1),
                  child: CircularProgressIndicator(strokeWidth: 2, color: color),
                )
              : KeyedSubtree(
                  key: const ValueKey('icon'),
                  child: Center(child: icon ?? const SizedBox.shrink()),
                ),
        ),
      );
}

/// Подпись кнопки без значка: на время работы — круг посередине, а место
/// подписи остаётся, поэтому кнопка не сужается и соседние не прыгают.
class BusyLabel extends StatelessWidget {
  final bool busy;
  final Widget child;

  /// Цвет круга; null — из темы.
  final Color? color;

  const BusyLabel({super.key, required this.busy, required this.child, this.color});

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, children: [
        AnimatedOpacity(
          opacity: busy ? 0 : 1,
          // Диктор читает подпись и во время работы.
          alwaysIncludeSemantics: true,
          duration: Motion.ms(context, Motion.swap),
          curve: Motion.enter,
          child: child,
        ),
        if (busy)
          SizedBox.square(
            dimension: Sizes.iconInline,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
      ]);
}

/// Загрузка экрана или списка: круг проявляется, только если ждать пришлось
/// заметно, — быстрая загрузка проходит без мелькания.
class LoadingCenter extends StatelessWidget {
  const LoadingCenter({super.key});

  /// Сколько ждать до появления, мс (не движение — от скорости не зависит).
  static const _wait = 200;

  @override
  Widget build(BuildContext context) => Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: _wait + Motion.swap),
          curve: const Interval(_wait / (_wait + Motion.swap), 1, curve: Motion.enter),
          child: const CircularProgressIndicator(),
          builder: (_, v, child) => Opacity(opacity: v, child: child),
        ),
      );
}

/// Короткая подсветка места, которое только что изменилось: сменились
/// адресаты, вернулось письмо. Один проход к обычному фону; размеров не
/// меняет. Без анимаций её нет — само изменение видно и так.
class ChangeGlow extends StatefulWidget {
  /// Сменилось значение — подсветить. Первое показанное не подсвечивается.
  final Object? value;

  /// Подсветить сразу при появлении (возвращённое письмо).
  final bool play;
  final BorderRadius? borderRadius;
  final Widget child;

  const ChangeGlow({super.key, this.value, this.play = false, this.borderRadius, required this.child});

  @override
  State<ChangeGlow> createState() => _ChangeGlowState();
}

class _ChangeGlowState extends State<ChangeGlow> with SingleTickerProviderStateMixin {
  /// Заводится при первой подсветке: в ленте такие обёртки — у каждой строки.
  AnimationController? _glow;
  bool _played = false;

  void _run() {
    if (Motion.off(context)) return;
    (_glow ??= AnimationController(vsync: this))
      ..duration = Motion.time(Motion.glow)
      ..forward(from: 0).ignore();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_played) return;
    _played = true;
    if (widget.play) _run();
  }

  @override
  void didUpdateWidget(ChangeGlow old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) setState(_run);
  }

  @override
  void dispose() {
    _glow?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final glow = _glow ?? kAlwaysCompleteAnimation;
    return AnimatedBuilder(
      animation: glow,
      child: widget.child,
      // Поверх содержимого и прозрачно: у строк ленты свой непрозрачный фон.
      builder: (_, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18 * (1 - Motion.enter.transform(glow.value))),
          borderRadius: widget.borderRadius,
        ),
        child: child,
      ),
    );
  }
}

/// Круг ожидания в строке (справа, на месте значка или переключателя):
/// проявляется, а не выскакивает.
class BusyDot extends StatelessWidget {
  final double size;
  const BusyDot({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Motion.ms(context, Motion.swap),
        curve: Motion.enter,
        builder: (_, v, child) => Opacity(opacity: v, child: child),
        child: SizedBox.square(dimension: size, child: const CircularProgressIndicator(strokeWidth: 2)),
      );
}

// lib/widgets/common/animated_appearance.dart
// Тонкие, быстрые анимации появления. Без внешних зависимостей и без явных
// контроллеров (TweenAnimationBuilder проигрывает один раз при монтировании).

import 'package:material_ui/material_ui.dart';
import '../../core/utils/motion.dart';

/// Плавное появление: затухание + лёгкий сдвиг снизу. Тонко и быстро — подходит
/// для элементов списка, карточек, секций. Проигрывается один раз при появлении.
class AnimatedAppearance extends StatelessWidget {
  final Widget child;
  final double offsetY;

  /// false — показать сразу, без анимации (строка, уже виденная раньше).
  /// Тип виджета при этом не меняется, поэтому начатая анимация не
  /// обрывается при перестроении.
  final bool play;

  const AnimatedAppearance({
    super.key,
    required this.child,
    this.offsetY = 6,
    this.play = true,
  });

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: play ? 0.0 : 1.0, end: 1.0),
      duration: Motion.ms(context, Motion.expand),
      curve: Motion.enter,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - t) * offsetY), child: child),
      ),
    );
  }
}

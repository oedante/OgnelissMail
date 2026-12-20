// lib/widgets/common/animated_appearance.dart
// Тонкие, быстрые анимации появления. Без внешних зависимостей и без явных
// контроллеров (TweenAnimationBuilder проигрывает один раз при монтировании).

import 'package:material_ui/material_ui.dart';

/// Декоративные анимации интерфейса (появление новых писем). Разделы
/// сменяются переходом экрана из темы — сдвигом вбок, как письмо; своего
/// второго слоя у них нет с 06.12.2026 (замечание владельца: движение
/// «из правого нижнего угла»).
/// Задаётся выключателем «Анимации интерфейса» в «Специальных возможностях»
/// с учётом «Уменьшить движение» и системной «Убрать анимацию» — см.
/// main.dart. 07.10.2026 на тестовых устройствах выглядели рваными (рывки
/// давал WebView письма в режиме гибридной композиции; с 2.7.13 по умолчанию
/// — HCPP), с 05.12.2026 были на пробе, с 06.12.2026 настройка по умолчанию
/// включена (решение владельца). Портрет в письмо не перелетает (решение
/// владельца 05.12.2026). Здесь false — до первой сборки приложения и в тестах.
bool uiAnimations = false;

/// Плавное появление: затухание + лёгкий сдвиг снизу. Тонко и быстро — подходит
/// для элементов списка, карточек, секций. Проигрывается один раз при появлении.
class AnimatedAppearance extends StatelessWidget {
  final Widget child;
  final Duration duration;
  final double offsetY;
  final Curve curve;
  /// false — показать сразу, без анимации (строка, уже виденная раньше).
  /// Тип виджета при этом не меняется, поэтому начатая анимация не
  /// обрывается при перестроении.
  final bool play;

  const AnimatedAppearance({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 240),
    this.offsetY = 10,
    this.curve = Curves.easeOut,
    this.play = true,
  });

  @override
  Widget build(BuildContext context) {
    // Анимации появления отключены (замечание 07.10.2026).
    if (!uiAnimations) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: play ? 0.0 : 1.0, end: 1.0),
      duration: duration,
      curve: curve,
      child: child,
      builder: (context, t, child) => Opacity(
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(offset: Offset(0, (1 - t) * offsetY), child: child),
      ),
    );
  }
}

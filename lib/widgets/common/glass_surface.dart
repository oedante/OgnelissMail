// lib/widgets/common/glass_surface.dart
// Матовое стекло приложения — одно на всех (27.12.2026, владелец: «использовать
// жидкое стекло… например на кнопках, но сохраняя их оттенок», «как в панели
// островом»). Из него сделаны остров нижней панели (`BarIsland`), плавающие
// кнопки ([AppFab]), «Сегодня» в календаре и «N новых» над лентой.
//
// Стекло — только у того, что лежит ПОВЕРХ прокручиваемого содержимого: под
// кнопкой в форме или строке ровный фон, размывать там нечего, и кнопка
// выглядела бы просто бледной. Строки сообщений и ошибок — плотные: их
// читают.

import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import '../../core/platform/reduce_transparency.dart';
import '../../core/theme/ogneliss_look.dart';
import '../../core/theme/tokens.dart';
import 'tap_area.dart';

class GlassSurface extends StatelessWidget {
  /// Непрозрачность подложки острова (Dialer: GLASS_ALPHA): сквозь неё видна
  /// размытая лента.
  static const alpha = 0.72;

  /// Размытие под стеклом. Dialer — радиус 24 dp; у Android радиус
  /// переводится в сигму как 0,577 × радиус + 0,5 — около 14.
  static const blur = 14.0;

  /// Непрозрачность над письмом и редактором (WebView): размыть встроенное
  /// окно нельзя, и сквозь [alpha] читались бы строки письма.
  static const alphaOverWeb = 0.94;

  final Widget child;
  final Color color;
  final BorderRadius radius;
  final bool overWeb;

  /// Стекло с оттенком (кнопка): цвет текста и значка на нём. Непрозрачность
  /// подбирается по контрасту с ним ([tintAlpha]), по краю — блик.
  final Color? foreground;

  /// Кнопка лежит на самом острове: он уже размыл экран под собой.
  final bool onGlass;

  const GlassSurface({
    super.key,
    required this.child,
    required this.color,
    required this.radius,
    this.overWeb = false,
    this.foreground,
    this.onGlass = false,
  });

  /// Наименьшая непрозрачность не ниже [alpha], при которой [fg] на стекле
  /// оттенка [tint] читается (4,5 : 1) и над пустым фоном, и над плотным
  /// текстом или картинкой (размытые — это середина между [surface] и
  /// [onSurface]). Цвет темы и ящика выбирает пользователь, поэтому — счётом,
  /// а не одним числом.
  @visibleForTesting
  static double tintAlpha(Color tint, Color fg, {required Color surface, required Color onSurface}) {
    double contrast(Color a, Color b) {
      final x = a.computeLuminance(), y = b.computeLuminance();
      return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
    }

    final behind = [surface, Color.lerp(surface, onSurface, 0.5)!];
    // Сочетание, которое не дотягивает и на плотной подложке, хуже не делаем.
    final want = math.min(4.5, contrast(fg, tint));
    for (var a = alpha; a < alphaOverWeb; a += 0.02) {
      if (behind.every((b) => contrast(fg, Color.alphaBlend(tint.withValues(alpha: a), b)) >= want)) return a;
    }
    return alphaOverWeb;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: ReduceTransparency.on,
        builder: (context, solid, _) => _build(context, solid: solid),
      );

  Widget _build(BuildContext context, {required bool solid}) {
    final scheme = Theme.of(context).colorScheme;
    final glass = !solid && !OgnelissLook.of(context).outlined;
    final fg = foreground;
    final double opacity = !glass
        ? 1
        : overWeb
            ? alphaOverWeb
            : fg == null
                ? alpha
                : tintAlpha(color, fg, surface: scheme.surface, onSurface: scheme.onSurface);
    Widget body = Material(
      color: glass ? color.withValues(alpha: color.a * opacity) : color,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: fg != null && glass ? BorderSide.none : BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    if (glass && fg != null) {
      body = CustomPaint(
        foregroundPainter: _GlassRim(
          radius: radius,
          light: Colors.white.withValues(alpha: Theme.of(context).brightness == Brightness.dark ? 0.34 : 0.85),
          shade: fg.withValues(alpha: 0.22),
        ),
        child: body,
      );
    }
    if (glass && !onGlass) {
      // Размытие — только в пределах фигуры: BackdropFilter размывает всё
      // под собой до ближайшего клипа.
      body = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur), child: body),
      );
    }
    return body;
  }
}

/// Край стеклянной кнопки: блик слева сверху, тень её же цвета справа снизу.
class _GlassRim extends CustomPainter {
  final BorderRadius radius;
  final Color light;
  final Color shade;
  const _GlassRim({required this.radius, required this.light, required this.shade});

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRRect(
      radius.toRRect(rect).deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [light, light.withValues(alpha: light.a * 0.35), shade],
          stops: const [0, 0.45, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_GlassRim old) => old.radius != radius || old.light != light || old.shade != shade;
}

/// Плавающая кнопка: «Создать» на планшете и компьютере, «Добавить» в
/// настройках, «К последнему письму», «Вернуться к письму». Стекло оттенка
/// темы вместо плотной подложки с тенью.
class AppFab extends StatelessWidget {
  static const _size = 56.0;
  static const _smallSize = 40.0;
  static const _radius = 20.0;

  final Widget icon;

  /// Подпись рядом со значком; null — только значок.
  final String? label;
  final String? tooltip;
  final VoidCallback? onPressed;
  final bool _small;

  /// Кнопка над письмом или редактором (WebView).
  final bool overWeb;

  const AppFab({super.key, required this.icon, required String this.tooltip, required this.onPressed, this.overWeb = false})
      : label = null,
        _small = false;

  const AppFab.small({
    super.key,
    required this.icon,
    required String this.tooltip,
    required this.onPressed,
    this.overWeb = false,
  })  : label = null,
        _small = true;

  const AppFab.extended({super.key, required this.icon, required String this.label, required this.onPressed})
      : tooltip = null,
        overWeb = false,
        _small = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = scheme.onPrimaryContainer;
    final height = _small ? _smallSize : _size;
    final radius = BorderRadius.circular(_radius);
    final text = label;
    Widget body = GlassSurface(
      color: scheme.primaryContainer,
      foreground: fg,
      radius: radius,
      overWeb: overWeb,
      child: InkWell(
        borderRadius: radius,
        onTap: onPressed,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: height, minHeight: height),
          child: IconTheme.merge(
            data: IconThemeData(color: fg, size: Sizes.icon),
            child: text == null
                ? Center(widthFactor: 1, heightFactor: 1, child: icon)
                : Padding(
                    padding: const EdgeInsetsDirectional.only(start: Space.l, end: Space.l + Space.xs),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      icon,
                      const SizedBox(width: Space.s),
                      Flexible(child: Text(text, style: theme.textTheme.labelLarge?.copyWith(color: fg))),
                    ]),
                  ),
          ),
        ),
      ),
    );
    if (tooltip case final t?) body = Tooltip(message: t, child: body);
    body = Semantics(button: true, enabled: onPressed != null, child: body);
    return _small ? TapArea(minWidth: Sizes.tapTarget, child: body) : body;
  }
}

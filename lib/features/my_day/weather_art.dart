// lib/features/my_day/weather_art.dart
// Рисунок погоды (02.01.2027, «Малахит»: погода в деловом виде) — контурный
// знак с матовой заливкой рядом с температурой, а не фоном под ней. Файл — по
// точному коду прогноза и теме приложения (weather_symbols.dart): ночь в
// светлой теме — луна на светлом, пасмурный день в тёмной остаётся днём.
// Рисунка нет, высокий контраст — обычный значок погоды. Неподвижный.

import 'package:material_ui/material_ui.dart';

import '../../core/theme/ogneliss_look.dart';
import '../../services/weather/weather_service.dart';
import '../../services/weather/weather_symbols.dart';
import 'weather_view.dart' show weatherIcon;

class WeatherArt extends StatelessWidget {
  final WeatherPoint point;

  /// Ширина; высота — 4/5 её, как у самих рисунков.
  final double width;
  const WeatherArt({super.key, required this.point, required this.width});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final height = width * 0.8;
    final icon = Icon(weatherIcon(point.kind, night: point.night), size: height * 0.72, color: theme.colorScheme.primary);
    final plain = OgnelissLook.of(context).outlined || MediaQuery.highContrastOf(context);
    final path = plain
        ? null
        : WeatherSymbols.asset(point.symbol, dark: theme.brightness == Brightness.dark, temp: point.temp);
    return ExcludeSemantics(
      child: SizedBox(
        width: width,
        height: height,
        child: path == null
            ? Center(child: icon)
            : Image.asset(
                path,
                // Другая погода — другой рисунок сразу, без прежнего под новой
                // температурой.
                key: ValueKey(path),
                fit: BoxFit.contain,
                // Декодируется в размер показа, а не целиком.
                cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 480),
                filterQuality: FilterQuality.medium,
                errorBuilder: (_, _, _) => Center(child: icon),
              ),
      ),
    );
  }
}

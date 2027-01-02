// lib/features/my_day/weather_look.dart
// Вид погоды в «Моём дне» (02.01.2027, «Малахит»: погода полосой): высота
// полосы, пейзаж или ровный фон — и какой пейзаж какой погоде. Выбор один на
// «Мой день» и настройки; «Не показывать» убирает только полосу, города и
// погода в виджетах остаются.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers/shared_prefs_provider.dart';
import '../../services/weather/weather_service.dart';

enum WeatherLook { normal, compact, plain, hidden }

class WeatherLookNotifier extends Notifier<WeatherLook> {
  static const prefKey = 'myday_weather_look';

  @override
  WeatherLook build() {
    final saved = ref.read(sharedPrefsProvider).getString(prefKey);
    return WeatherLook.values.where((v) => v.name == saved).firstOrNull ?? WeatherLook.normal;
  }

  Future<void> set(WeatherLook v) async {
    state = v;
    await ref.read(sharedPrefsProvider).setString(prefKey, v.name);
  }
}

final weatherLookProvider = NotifierProvider<WeatherLookNotifier, WeatherLook>(WeatherLookNotifier.new);

/// Фон полосы: панорама [scene] (null — только ровный [color]).
class WeatherBackdrop {
  final String? scene;
  final Color color;
  const WeatherBackdrop(this.scene, this.color);

  static const _dir = 'assets/weather/panorama';

  /// Ровный фон: «Без фотографии», нет прогноза, незнакомый код.
  static const plain = WeatherBackdrop(null, Color(0xFF18584F));

  /// Сцена — по погоде и времени суток в городе, а не по теме приложения.
  /// Чего на картинках нет, то говорит подпись: мокрый снег — холодный фон,
  /// гроза — тёмные тучи без молний.
  static WeatherBackdrop of(WeatherPoint? now) => switch (now?.kind) {
        WeatherKind.clear || WeatherKind.fair => now!.night
            ? const WeatherBackdrop('night', Color(0xFF0C2C3A))
            : const WeatherBackdrop('day', Color(0xFF1B5566)),
        WeatherKind.partlyCloudy || WeatherKind.cloudy => now!.night
            ? const WeatherBackdrop('cloudy_night', Color(0xFF14303B))
            : const WeatherBackdrop('cloudy', Color(0xFF35555B)),
        WeatherKind.fog => now!.night
            ? const WeatherBackdrop('cloudy_night', Color(0xFF14303B))
            : const WeatherBackdrop('fog', Color(0xFF44606D)),
        WeatherKind.lightRain || WeatherKind.rain || WeatherKind.heavyRain => now!.night
            ? const WeatherBackdrop('rain_night', Color(0xFF15262E))
            : const WeatherBackdrop('rain', Color(0xFF25474E)),
        WeatherKind.snow => now!.night
            ? const WeatherBackdrop('snow_night', Color(0xFF1C3444))
            : const WeatherBackdrop('snow', Color(0xFF3A6072)),
        WeatherKind.sleet => WeatherBackdrop(null, now!.night ? const Color(0xFF1C3444) : const Color(0xFF35525F)),
        WeatherKind.thunder => const WeatherBackdrop('rain_night', Color(0xFF15262E)),
        null => plain,
      };

  /// Файл панорамы для [place]: Москва — со своими высотками, остальным —
  /// река и деревья без зданий: чужой город за свой не выдаём.
  String? asset(WeatherPlace place) =>
      scene == null ? null : '$_dir/$scene${isMoscow(place) ? '' : '_any'}.webp';

  /// Все сцены — для проверки, что у каждой есть оба файла.
  @visibleForTesting
  static const scenes = ['day', 'night', 'cloudy', 'cloudy_night', 'fog', 'rain', 'rain_night', 'snow', 'snow_night'];

  /// Сам город (центр по GeoNames), а не область: у Химок и Зеленограда своего
  /// Сити нет.
  static bool isMoscow(WeatherPlace p) {
    final dy = (p.lat - 55.7522) * 111.2;
    final dx = (p.lon - 37.6156) * 111.2 * math.cos(55.75 * math.pi / 180);
    return dx * dx + dy * dy < 64;
  }
}

/// Затемнение под текстом: от края, где он начинается, до его конца — густое,
/// дальше сходит на нет. [end] — где кончается текст (доля ширины): длинное
/// название или другой язык — темнее шире, а не текст на светлом небе.
class WeatherShade {
  final List<double> stops;
  final List<Color> colors;
  const WeatherShade._(this.stops, this.colors);

  /// Слабее под текстом нельзя: белое облако под белыми буквами.
  static const atText = 0.68;

  factory WeatherShade(double end) {
    const tone = Color(0xFF06222E);
    final e = end.clamp(0.45, 1.0);
    final clear = math.min(1.0, e + 0.26);
    // Текст почти во всю ширину — до прозрачного не доходит.
    final rest = clear < e + 0.26 ? atText * (1 - (clear - e) / 0.26) : 0.06;
    return WeatherShade._(
      [0, e * 0.6, e, clear, 1],
      [
        tone.withValues(alpha: 0.86),
        tone.withValues(alpha: 0.78),
        tone.withValues(alpha: atText),
        tone.withValues(alpha: rest),
        tone.withValues(alpha: rest == 0.06 ? 0 : rest),
      ],
    );
  }
}

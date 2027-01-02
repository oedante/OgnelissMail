// lib/features/my_day/weather_look.dart
// Вид погоды в «Моём дне» (02.01.2027, «Малахит»: погода полосой): высота
// полосы, пейзаж или ровный фон — и какой пейзаж какой погоде. Выбор один на
// «Мой день» и настройки; «Не показывать» убирает только полосу, города и
// погода в виджетах остаются.

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers/shared_prefs_provider.dart';
import '../../services/weather/weather_scene.dart';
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

/// Фон полосы: пейзаж [scene] (null — только ровный [color]).
class WeatherBackdrop {
  final String? scene;
  final Color color;
  const WeatherBackdrop(this.scene, this.color);

  /// Ровный фон: «Без фотографии», нет прогноза, незнакомый код.
  static const plain = WeatherBackdrop(null, Color(0xFF18584F));

  /// Пейзаж — по погоде и времени суток в городе, а не по теме приложения;
  /// цвет под ним виден, пока картинка читается или если не прочиталась.
  static WeatherBackdrop of(WeatherPoint? now) {
    final scene = now == null ? null : WeatherScene.of(now.kind, night: now.night, temp: now.temp);
    if (scene == null) return plain;
    final night = now!.night;
    return WeatherBackdrop(
      scene,
      switch (now.kind!) {
        WeatherKind.clear || WeatherKind.fair => night ? const Color(0xFF0C2C3A) : const Color(0xFF1B5566),
        WeatherKind.partlyCloudy => night ? const Color(0xFF0C2431) : const Color(0xFF1F5A80),
        WeatherKind.cloudy => night ? const Color(0xFF2B2F2E) : const Color(0xFF35555B),
        WeatherKind.fog => night ? const Color(0xFF24474C) : const Color(0xFF44606D),
        WeatherKind.lightRain ||
        WeatherKind.rain ||
        WeatherKind.heavyRain =>
          night ? const Color(0xFF15262E) : const Color(0xFF25474E),
        WeatherKind.snow || WeatherKind.sleet => night ? const Color(0xFF12303A) : const Color(0xFF3A6072),
        WeatherKind.thunder => night ? const Color(0xFF1B1D2E) : const Color(0xFF263B4A),
      },
    );
  }

  String? get asset => scene == null ? null : 'assets/weather/panorama/$scene.webp';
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

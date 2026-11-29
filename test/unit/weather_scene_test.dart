// Рисунок погоды «Моего дня» (29.11.2026): картинки владельца из
// assets/weather. Для каждой погоды днём и ночью — свои слои, все файлы на
// месте; ночью — луна, в ясный мороз — зимнее солнце.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/my_day/weather_scene.dart';
import 'package:ogneliss/services/weather/weather_service.dart';

void main() {
  test('у каждой погоды днём и ночью есть рисунок, файлы на месте', () {
    for (final k in WeatherKind.values) {
      for (final night in [false, true]) {
        final layers = weatherLayers(k, night: night, temp: 10);
        expect(layers, isNotEmpty, reason: '$k night=$night');
        for (final l in layers) {
          expect(File('assets/weather/${l.asset}.webp').existsSync(), isTrue, reason: '${l.asset} для $k');
        }
      }
    }
  });

  test('ночью — луна, в ясный мороз — зимнее солнце', () {
    expect(weatherLayers(WeatherKind.clear, night: true).single.asset, 'moon');
    expect(weatherLayers(WeatherKind.clear, temp: 3).single.asset, 'sun');
    expect(weatherLayers(WeatherKind.clear, temp: -11).single.asset, 'sun_cold');
    expect(weatherLayers(WeatherKind.partlyCloudy, night: true).map((l) => l.asset), ['moon', 'clouds']);
    expect(weatherLayers(WeatherKind.sleet).map((l) => l.asset), ['drops', 'snow_light']);
  });
}

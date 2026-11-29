// Рисунок погоды «Моего дня» (29.11.2026): картинки из assets/weather
// (2.7.7 — нарисованы кодом в крупном размере, tool/dev/weather_art). Для
// каждой погоды днём и ночью — свои слои, все файлы на месте; ночью — луна,
// в ясный мороз — зимнее солнце.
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

  test('2.7.7: рисунки крупные — не растягиваются на карточке (≈600 пикселей в высоту)', () {
    int height(String name) {
      // Размер из заголовка WebP (VP8X: ширина и высота — 24 бита с 24-го байта).
      final b = File('assets/weather/$name.webp').readAsBytesSync();
      expect(String.fromCharCodes(b.sublist(12, 16)), 'VP8X', reason: name);
      return (b[27] | b[28] << 8 | b[29] << 16) + 1;
    }

    for (final n in ['clouds', 'cloud_small', 'crescent_clouds', 'fog', 'drops', 'rain', 'rain_heavy', 'snow_big',
        'snow_light', 'thunder']) {
      expect(height(n), greaterThanOrEqualTo(600), reason: n);
    }
    for (final n in ['sun', 'sun_cold', 'moon']) {
      expect(height(n), greaterThanOrEqualTo(700), reason: n);
    }
  });

  test('ночью — луна, в ясный мороз — зимнее солнце', () {
    expect(weatherLayers(WeatherKind.clear, night: true).single.asset, 'moon');
    expect(weatherLayers(WeatherKind.clear, temp: 3).single.asset, 'sun');
    expect(weatherLayers(WeatherKind.clear, temp: -11).single.asset, 'sun_cold');
    expect(weatherLayers(WeatherKind.partlyCloudy, night: true).map((l) => l.asset), ['moon', 'cloud_small']);
    expect(weatherLayers(WeatherKind.sleet).map((l) => l.asset), ['drops', 'snow_light']);
  });
}

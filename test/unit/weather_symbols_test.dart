// Рисунки погоды (02.01.2027, «Малахит»: погода в деловом виде): у каждого
// кода MET Norway — свой файл для светлой и тёмной темы, в ясный мороз —
// холодное солнце; чужая строка из ответа в имя файла не попадает.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/weather/weather_service.dart';
import 'package:ogneliss/services/weather/weather_symbols.dart';

(int, int) _size(File f) {
  final b = f.readAsBytesSync();
  final kind = String.fromCharCodes(b.sublist(12, 16));
  // Размер из заголовка WebP: расширенный (VP8X), без потерь (VP8L), обычный.
  return switch (kind) {
    'VP8X' => ((b[24] | b[25] << 8 | b[26] << 16) + 1, (b[27] | b[28] << 8 | b[29] << 16) + 1),
    'VP8L' => () {
        final v = b[21] | b[22] << 8 | b[23] << 16 | b[24] << 24;
        return ((v & 0x3FFF) + 1, ((v >> 14) & 0x3FFF) + 1);
      }(),
    _ => ((b[26] | b[27] << 8) & 0x3FFF, (b[28] | b[29] << 8) & 0x3FFF),
  };
}

void main() {
  test('83 кода: файлы обеих тем на месте, 480×384; лишних файлов нет', () {
    expect(WeatherSymbols.all.length, 83);
    final wanted = <String>{
      for (final code in WeatherSymbols.all)
        for (final dark in [false, true])
          for (final temp in [10.0, -20.0]) WeatherSymbols.asset(code, dark: dark, temp: temp)!,
    };
    expect(wanted.length, 2 * (83 + 3));
    for (final path in wanted) {
      final file = File(path);
      expect(file.existsSync(), isTrue, reason: path);
      expect(_size(file), (480, 384), reason: path);
    }
    final have = {
      for (final f in Directory('assets/weather').listSync(recursive: true).whereType<File>())
        // Панорамы полосы — weather_strip_test.dart.
        if (!f.path.contains('panorama')) f.path.replaceAll(r'\', '/'),
    };
    expect(have.difference(wanted), isEmpty);
  });

  test('каталоги рисунков и панорам входят в сборку', () {
    final spec = File('pubspec.yaml').readAsStringSync();
    expect(spec, contains('- assets/weather/light/'));
    expect(spec, contains('- assets/weather/dark/'));
    expect(spec, contains('- assets/weather/panorama/'));
  });

  test('у каждого кода есть вид погоды — для подписи, значка и виджетов', () {
    for (final code in WeatherSymbols.all) {
      expect(WeatherApi.kindOf(code), isNotNull, reason: code);
    }
  });

  test('холодное солнце — от −5,0 и только у ясных дней', () {
    String? at(String code, double? t) => WeatherSymbols.asset(code, dark: false, temp: t);
    expect(at('clearsky_day', -5.0), 'assets/weather/light/clearsky_day_cold.webp');
    expect(at('clearsky_day', -4.9), 'assets/weather/light/clearsky_day.webp');
    expect(at('clearsky_day', null), 'assets/weather/light/clearsky_day.webp');
    expect(at('partlycloudy_day', -11), endsWith('partlycloudy_day_cold.webp'));
    expect(at('clearsky_night', -20), endsWith('/clearsky_night.webp'));
    expect(at('cloudy', -20), endsWith('/cloudy.webp'));
  });

  test('тема приложения выбирает файл, ночь остаётся ночью', () {
    expect(WeatherSymbols.asset('clearsky_night', dark: false), 'assets/weather/light/clearsky_night.webp');
    expect(WeatherSymbols.asset('cloudy', dark: true), 'assets/weather/dark/cloudy.webp');
  });

  test('незнакомый код, путь, число, пусто — рисунка нет', () {
    for (final raw in [null, '', 'meteorshower_day', '../../../secrets', 'cloudy.webp', 'CLOUDY', 42]) {
      expect(WeatherSymbols.known(raw), isNull, reason: '$raw');
    }
    expect(WeatherSymbols.asset('../x', dark: false), isNull);
    expect(WeatherSymbols.asset(null, dark: true), isNull);
  });
}

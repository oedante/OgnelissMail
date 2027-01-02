// lib/services/weather/weather_scene.dart
// Пейзаж по погоде и времени суток в городе (02.01.2027): небо, деревья и река
// без единого здания — один и тот же во всём мире (решение владельца: «Может
// город не показывать? У нас же международное приложение»). Им пользуются
// полоса «Моего дня» и карточки городов в виджете календаря; файлы делает
// tool/dev/weather_art/panorama.py.

import 'weather_service.dart' show WeatherKind;

abstract final class WeatherScene {
  /// Все пейзажи; у каждого — `_day` и `_night`.
  static const names = [
    'clear', 'clear_cold', 'fair', 'fair_cold', 'partly_cloudy', 'partly_cloudy_cold', 'cloudy', 'cloudy_cold', //
    'fog', 'light_rain', 'rain', 'heavy_rain', 'thunder', 'sleet', 'snow',
  ];

  /// Имя пейзажа без расширения; null — вид погоды неизвестен.
  ///
  /// Градусы с минусом — берег в инее: под подписью «−8°» зелёных деревьев не
  /// бывает. По тому же округлению, что и сама подпись.
  static String? of(WeatherKind? kind, {required bool night, required double temp}) {
    final cold = temp.round() < 0 ? '_cold' : '';
    final name = switch (kind) {
      WeatherKind.clear => 'clear$cold',
      WeatherKind.fair => 'fair$cold',
      WeatherKind.partlyCloudy => 'partly_cloudy$cold',
      WeatherKind.cloudy => 'cloudy$cold',
      WeatherKind.fog => 'fog',
      WeatherKind.lightRain => 'light_rain',
      WeatherKind.rain => 'rain',
      WeatherKind.heavyRain => 'heavy_rain',
      WeatherKind.thunder => 'thunder',
      WeatherKind.sleet => 'sleet',
      WeatherKind.snow => 'snow',
      null => null,
    };
    return name == null ? null : '${name}_${night ? 'night' : 'day'}';
  }
}

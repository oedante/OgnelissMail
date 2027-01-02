// lib/services/weather/weather_symbols.dart
// Рисунок погоды по точному коду MET Norway (02.01.2027, «Малахит», погода в
// деловом виде): ливень, ливень с грозой, мокрый снег и снег — разные рисунки,
// а не один на вид погоды ([WeatherKind] остаётся для подписи, значка и
// виджетов).
//
// Код из ответа сервера — чужая строка: файл выбирается только по этому
// списку, сама строка в имя файла не попадает. 41 код, у 21 — день, ночь и
// полярные сумерки: 83 рисунка (справочник — github.com/metno/weathericons,
// weather/legend.csv). Удвоенная «s» в двух кодах — так у MET Norway.

abstract final class WeatherSymbols {
  /// Со своими рисунками для дня, ночи и полярных сумерек.
  static const _withPeriod = {
    'clearsky', 'fair', 'partlycloudy', //
    'lightrainshowers', 'rainshowers', 'heavyrainshowers', //
    'lightrainshowersandthunder', 'rainshowersandthunder', 'heavyrainshowersandthunder', //
    'lightsleetshowers', 'sleetshowers', 'heavysleetshowers', //
    'lightssleetshowersandthunder', 'sleetshowersandthunder', 'heavysleetshowersandthunder', //
    'lightsnowshowers', 'snowshowers', 'heavysnowshowers', //
    'lightssnowshowersandthunder', 'snowshowersandthunder', 'heavysnowshowersandthunder',
  };

  /// Одинаковые днём и ночью.
  static const _plain = {
    'cloudy', 'fog', //
    'lightrain', 'rain', 'heavyrain', //
    'lightrainandthunder', 'rainandthunder', 'heavyrainandthunder', //
    'lightsleet', 'sleet', 'heavysleet', //
    'lightsleetandthunder', 'sleetandthunder', 'heavysleetandthunder', //
    'lightsnow', 'snow', 'heavysnow', //
    'lightsnowandthunder', 'snowandthunder', 'heavysnowandthunder',
  };

  static const _periods = ['day', 'night', 'polartwilight'];

  /// Дни, у которых в мороз солнце холодное — решение приложения, своего кода
  /// у MET Norway для этого нет.
  static const _coldDays = {'clearsky_day', 'fair_day', 'partlycloudy_day'};
  static const coldBelow = -5.0;

  /// Все известные коды.
  static final Set<String> all = {
    ..._plain,
    for (final code in _withPeriod)
      for (final period in _periods) '${code}_$period',
  };

  /// Код из ответа сервера → код из списка; null — такого рисунка нет.
  static String? known(Object? raw) => raw is String && all.contains(raw) ? raw : null;

  /// Файл рисунка для темы приложения; null — кода нет, показывается значок.
  static String? asset(String? code, {required bool dark, double? temp}) {
    final c = known(code);
    if (c == null) return null;
    final cold = _coldDays.contains(c) && temp != null && temp <= coldBelow;
    return 'assets/weather/${dark ? 'dark' : 'light'}/$c${cold ? '_cold' : ''}.webp';
  }
}

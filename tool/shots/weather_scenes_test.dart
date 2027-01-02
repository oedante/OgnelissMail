// ignore_for_file: invalid_use_of_visible_for_testing_member

// Полоса погоды «Моего дня» на всех пейзажах, день и ночь (02.01.2027).
//
//   flutter test --no-pub tool/shots/weather_scenes_test.dart --update-goldens
//   → tool/shots/out/weather_{normal,low}.png

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/my_day/weather_strip.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/weather/weather_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _days = [
  (WeatherKind.clear, 19.0), (WeatherKind.fair, 17.0), (WeatherKind.partlyCloudy, 16.0), (WeatherKind.cloudy, 12.0), //
  (WeatherKind.fog, 6.0), (WeatherKind.lightRain, 10.0), (WeatherKind.rain, 8.0), (WeatherKind.heavyRain, 14.0), //
  (WeatherKind.thunder, 21.0), (WeatherKind.sleet, 1.0), (WeatherKind.snow, -4.0), (WeatherKind.clear, -12.0), //
  (WeatherKind.fair, -9.0), (WeatherKind.partlyCloudy, -7.0), (WeatherKind.cloudy, -8.0),
];
const _cities = ['Москва', 'Екатеринбург', 'Lisboa', 'Санкт-Петербург', 'Tokyo'];

void main() {
  for (final low in const [false, true]) {
    testWidgets('пейзажи — ${low ? 'узкая' : 'обычная'}', (t) async {
      t.view.physicalSize = Size(1680, (_days.length * (low ? 68 : 92) + 8) * 2);
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      // Городов не больше пяти: у каждой полосы — свой набор данных.
      final strips = <Widget>[];
      for (var i = 0; i < _days.length * 2; i++) {
        SharedPreferences.resetStatic();
        SharedPreferences.setMockInitialValues({
          'weather_on': true,
          'weather_place_v1': jsonEncode(
              {'name': _cities[i % _cities.length], 'region': '', 'lat': 10.0, 'lon': 20.0, 'tz': 'Europe/Moscow'}),
        });
        final sp = await SharedPreferences.getInstance();
        final (kind, temp) = _days[i ~/ 2];
        final data = ProviderContainer(overrides: [
          sharedPrefsProvider.overrideWithValue(sp),
          weatherApprovedProvider.overrideWithValue(true),
          weatherForProvider.overrideWith((ref, key) async => WeatherForecast(
              now: WeatherPoint(at: DateTime.now(), temp: temp, kind: kind, night: i.isOdd), min: temp, max: temp)),
        ]);
        addTearDown(data.dispose);
        strips.add(UncontrolledProviderScope(
          container: data,
          child: SizedBox(width: 380, child: WeatherStrip(low: low)),
        ));
      }
      await t.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(1.0),
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(8),
              child: Wrap(spacing: 32, runSpacing: 8, children: strips),
            ),
          ),
        ),
      );
      for (var i = 0; i < 4; i++) {
        await t.pump();
      }
      await t.runAsync(() async {
        for (final e in find.byType(Image).evaluate()) {
          await precacheImage((e.widget as Image).image, e);
        }
      });
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/weather_${low ? 'low' : 'normal'}.png'));
    });
  }
}

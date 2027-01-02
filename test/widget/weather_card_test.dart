// Погода в «Моём дне» (02.01.2027, «Малахит», погода в деловом виде): город,
// температура, что на улице, время там и рисунок рядом; несколько городов —
// стрелкой или смахиванием, чужой температуры под названием не бывает.
import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/my_day/weather_art.dart';
import 'package:ogneliss/features/my_day/weather_view.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/weather/weather_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

WeatherForecast _f(double t, WeatherKind? k, {String? symbol}) =>
    WeatherForecast(now: WeatherPoint(at: DateTime.now(), temp: t, kind: k, symbol: symbol), min: t - 2, max: t + 2);

const _ekb = {'name': 'Екатеринбург', 'region': '', 'lat': 56.84, 'lon': 60.61, 'tz': 'Asia/Yekaterinburg'};
const _msk = {'name': 'Москва', 'region': '', 'lat': 55.75, 'lon': 37.62, 'tz': 'Europe/Moscow'};
const _kzn = {'name': 'Казань', 'region': '', 'lat': 55.8, 'lon': 49.11};

Future<void> _pump(WidgetTester t, Widget child,
    {Map<String, Object> prefs = const {},
    bool approved = true,
    double scale = 1,
    bool highContrast = false,
    Future<WeatherForecast?> Function(String key)? forecast}) async {
  SharedPreferences.setMockInitialValues({'weather_on': true, ...prefs});
  final sp = await SharedPreferences.getInstance();
  final temps = {'56.84,60.61': -3.0, '55.75,37.62': 5.0, '55.8,49.11': 1.0};
  await t.pumpWidget(ProviderScope(
    overrides: [
      sharedPrefsProvider.overrideWithValue(sp),
      weatherApprovedProvider.overrideWithValue(approved),
      weatherForProvider.overrideWith((ref, key) =>
          forecast?.call(key) ?? Future.value(_f(temps[key] ?? 0, WeatherKind.cloudy, symbol: 'cloudy'))),
    ],
    child: MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(
        builder: (c) => MediaQuery(
          data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale), highContrast: highContrast),
          child: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: child)),
        ),
      ),
    ),
  ));
  await t.pump();
  await t.pump();
}

/// Карточка шириной [width], как на экране.
Widget _card([double width = 380]) =>
    Align(alignment: Alignment.topLeft, child: SizedBox(width: width, child: WeatherCard(width: width)));

final _two = {'weather_place_v1': jsonEncode(_ekb), 'weather_place2_v1': jsonEncode(_msk)};

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(ValueKey(key))).data!;

void main() {
  testWidgets('один город: название, температура крупно, что на улице, время и диапазон; без стрелки', (t) async {
    await _pump(t, _card(), prefs: {'weather_place_v1': jsonEncode(_ekb)});
    expect(_text(t, 'weather_city'), 'Екатеринбург');
    expect(_text(t, 'weather_temp'), '−3°');
    expect(t.widget<Text>(find.byKey(const ValueKey('weather_temp'))).style!.fontSize, greaterThanOrEqualTo(26));
    expect(find.text('Облачно'), findsOneWidget);
    expect(find.textContaining('−5°…−1°'), findsOneWidget);
    expect(find.byKey(const ValueKey('weather_city_menu')), findsNothing);
  });

  testWidgets('рисунок — рядом с текстом, в правой части, текст под него не заходит', (t) async {
    for (final width in [300.0, 380.0, 480.0]) {
      await _pump(t, _card(width), prefs: _two);
      final art = t.getRect(find.byType(WeatherArt));
      expect(art.left, greaterThan(16 + width * 0.5), reason: '$width');
      for (final key in ['weather_temp', 'weather_city']) {
        final text = t.getRect(find.byKey(ValueKey(key)));
        expect(text.overlaps(art), isFalse, reason: '$key при $width');
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('крупный шрифт и узкая карточка — без рисунка, всё остальное на месте', (t) async {
    await _pump(t, _card(320), prefs: _two, scale: 2);
    expect(t.takeException(), isNull);
    expect(find.byType(WeatherArt), findsNothing);
    expect(_text(t, 'weather_temp'), '−3°');
    await t.pumpWidget(const SizedBox());
    await _pump(t, _card(220), prefs: _two);
    expect(t.takeException(), isNull);
    expect(find.byType(WeatherArt), findsNothing);
  });

  testWidgets('высокий контраст и незнакомый код — обычный значок вместо рисунка', (t) async {
    await _pump(t, _card(), prefs: _two, highContrast: true);
    expect(find.byType(WeatherArt), findsOneWidget);
    expect(find.byType(Image), findsNothing);
    await t.pumpWidget(const SizedBox());
    await _pump(t, _card(), prefs: _two, forecast: (_) async => _f(4, null));
    expect(find.byType(Image), findsNothing);
    expect(find.text('Без описания'), findsOneWidget);
  });

  testWidgets('два города: выбор из меню у названия; время — города', (t) async {
    await _pump(t, _card(), prefs: _two);
    expect(_text(t, 'weather_city'), 'Екатеринбург');
    await t.tap(find.byKey(const ValueKey('weather_city_menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Москва').last);
    await t.pumpAndSettle();
    expect(_text(t, 'weather_city'), 'Москва');
    expect(_text(t, 'weather_temp'), '+5°');
    expect(find.text('−3°'), findsNothing);
  });

  testWidgets('смахивание по всей карточке листает города, дальше последнего — на месте', (t) async {
    await _pump(t, _card(), prefs: _two);
    final card = find.byKey(const ValueKey('weather_swipe'));
    await t.fling(card, const Offset(-200, 0), 900);
    await t.pumpAndSettle();
    expect(_text(t, 'weather_temp'), '+5°', reason: 'вперёд — Москва');
    await t.fling(card, const Offset(-200, 0), 900);
    await t.pumpAndSettle();
    expect(_text(t, 'weather_temp'), '+5°', reason: 'дальше последнего — на месте');
    await t.fling(card, const Offset(200, 0), 900);
    await t.pumpAndSettle();
    expect(_text(t, 'weather_temp'), '−3°', reason: 'назад — свой город');
  });

  testWidgets('прогноз нового города ещё идёт — прочерк, а не температура прежнего', (t) async {
    final wait = Completer<WeatherForecast?>();
    await _pump(t, _card(),
        prefs: _two, forecast: (key) => key.startsWith('56') ? Future.value(_f(-3, WeatherKind.cloudy)) : wait.future);
    expect(_text(t, 'weather_temp'), '−3°');
    await t.fling(find.byKey(const ValueKey('weather_swipe')), const Offset(-200, 0), 900);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(_text(t, 'weather_city'), 'Москва');
    expect(_text(t, 'weather_temp'), '—');
    expect(find.byType(WeatherArt), findsNothing);
    wait.complete(_f(5, WeatherKind.cloudy));
    await t.pumpAndSettle();
    expect(_text(t, 'weather_temp'), '+5°');
  });

  testWidgets('диктору — одна фраза: город, температура, что на улице', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, _card(), prefs: _two);
    expect(find.bySemanticsLabel(RegExp(r'^Погода\. Екатеринбург, −3°, Облачно')), findsOneWidget);
    expect(find.bySemanticsLabel('−3°'), findsNothing, reason: 'отдельно не повторяется');
    handle.dispose();
  });

  testWidgets('нажатие — окно погоды этого города', (t) async {
    await _pump(t, _card(), prefs: _two);
    await t.tap(find.byKey(const ValueKey('weather_temp')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather_add_city')), findsOneWidget);
  });

  testWidgets('строкой (над шкалой): температура, город и погода; тоже открывает окно', (t) async {
    await _pump(t, const WeatherCard(width: 380, line: true), prefs: _two);
    expect(find.text('−3°'), findsOneWidget);
    expect(find.text('Екатеринбург · Облачно'), findsOneWidget);
    expect(find.byType(WeatherArt), findsNothing);
  });

  testWidgets('выключена, запрещена или без города — карточки нет', (t) async {
    for (final (prefs, approved) in [
      ({..._two, 'weather_on': false}, true),
      (_two, false),
      (const <String, Object>{}, true),
    ]) {
      await _pump(t, _card(), prefs: prefs, approved: approved);
      expect(find.byKey(const ValueKey('weather_temp')), findsNothing);
      await t.pumpWidget(const SizedBox());
    }
  });

  test('часы города: пояс есть — время пояса и разница с телефоном; нет — null', () {
    const msk = WeatherPlace(name: 'Москва', lat: 55.75, lon: 37.62, tz: 'Europe/Moscow');
    final at = DateTime.utc(2026, 11, 24, 9, 0);
    expect(cityNow(msk, at), DateTime(2026, 11, 24, 12, 0));
    expect(cityNow(const WeatherPlace(name: 'Казань', lat: 55.8, lon: 49.11), at), isNull);
    const tokyo = WeatherPlace(name: 'Токио', lat: 35.68, lon: 139.69, tz: 'Asia/Tokyo');
    expect(cityNow(tokyo, at), DateTime(2026, 11, 24, 18, 0));
  });

  testWidgets('окно погоды: города, «в виджетах» не больше двух, добавить', (t) async {
    final places = [
      {..._ekb, 'w': true},
      {..._msk, 'w': true},
      _kzn,
    ];
    await _pump(t, Builder(builder: (c) => TextButton(onPressed: () => showWeatherSheet(c), child: const Text('open'))),
        prefs: {'weather_places_v2': jsonEncode(places)});
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather_place_55.8,49.11')), findsOneWidget);
    // Третий город в виджеты не ставится, пока там два.
    final kznWidget = t.widget<IconButton>(find.byKey(const ValueKey('weather_widget_55.8,49.11')));
    expect(kznWidget.onPressed, isNull);
    expect(find.text('В виджетах — не больше двух городов'), findsOneWidget);
    expect(find.byKey(const ValueKey('weather_add_city')), findsOneWidget);
  });

  // 2.7.5 (замечание владельца 27.11.2026): сверху окна — не всегда первый
  // город; «в виджетах» — заметно.
  testWidgets('окно погоды: открывается на пролистанном городе, нажатие — другой город; «в виджетах» залито', (t) async {
    final places = [
      {..._ekb, 'w': true},
      _msk,
      _kzn,
    ];
    await _pump(t,
        Builder(builder: (c) => TextButton(onPressed: () => showWeatherSheet(c, placeKey: '55.75,37.62'), child: const Text('open'))),
        prefs: {'weather_places_v2': jsonEncode(places)});
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    // Заголовок — Москва (первая строка окна — titleLarge).
    Text title() => t.widget<Text>(find.byWidgetPredicate(
        (w) => w is Text && w.style?.fontSize == Theme.of(t.element(find.byType(Scaffold))).textTheme.titleLarge?.fontSize));
    expect(title().data, 'Москва');
    await t.tap(find.byKey(const ValueKey('weather_place_55.8,49.11')));
    await t.pumpAndSettle();
    expect(title().data, 'Казань');
    // «В виджетах» — залитая кнопка (filledTonal), остальные — обычные.
    expect(find.descendant(of: find.byKey(const ValueKey('weather_widget_56.84,60.61')), matching: find.byType(IconButton)),
        findsNothing, reason: 'сам ключ — у IconButton');
    final ekb = t.widget<IconButton>(find.byKey(const ValueKey('weather_widget_56.84,60.61')));
    final kzn = t.widget<IconButton>(find.byKey(const ValueKey('weather_widget_55.8,49.11')));
    expect(ekb.isSelected, isTrue);
    expect(kzn.isSelected, isFalse);
    expect(kzn.onPressed, isNotNull, reason: 'в виджетах один город — можно добавить');
  });
}


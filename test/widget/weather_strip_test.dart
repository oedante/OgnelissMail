// Погода в «Моём дне» полосой (02.01.2027, «Малахит»): температура, город, его
// время и что на улице — на затемнённом пейзаже без зданий, одном на весь мир;
// несколько городов — стрелкой или смахиванием, чужой температуры под
// названием не бывает.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/my_day/weather_look.dart';
import 'package:ogneliss/features/my_day/weather_strip.dart';
import 'package:ogneliss/features/my_day/weather_view.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/weather/weather_scene.dart';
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
    double screen = 412,
    Future<WeatherForecast?> Function(String key)? forecast}) async {
  t.view.physicalSize = Size(screen, 900);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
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

/// Полоса шириной [width], как на экране.
Widget _card([double width = 380]) =>
    Align(alignment: Alignment.topLeft, child: SizedBox(width: width, child: const WeatherStrip()));

/// Файл панорамы на полосе; null — ровный фон.
String? _scene(WidgetTester t) {
  final images = t.widgetList<Image>(find.descendant(of: find.byType(WeatherStrip), matching: find.byType(Image)));
  if (images.isEmpty) return null;
  final p = images.last.image;
  return (p is ResizeImage ? p.imageProvider : p as AssetImage) is AssetImage
      ? ((p is ResizeImage ? p.imageProvider : p) as AssetImage).assetName.split('/').last
      : null;
}

double _lum(Color c) {
  double f(double v) => v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * f(c.r) + 0.7152 * f(c.g) + 0.0722 * f(c.b);
}

final _two = {'weather_place_v1': jsonEncode(_ekb), 'weather_place2_v1': jsonEncode(_msk)};

String _text(WidgetTester t, String key) => t.widget<Text>(find.byKey(ValueKey(key))).data!;

/// Настоящий шрифт: у тестового буквы шире, и полоса росла бы там, где на
/// телефоне помещается в строку.
Future<void> _font() async {
  final manifest = jsonDecode(await rootBundle.loadString('FontManifest.json')) as List;
  for (final entry in manifest.cast<Map<String, dynamic>>().where((e) => e['family'] == 'AppRoboto')) {
    final loader = FontLoader('Roboto');
    for (final font in (entry['fonts'] as List).cast<Map<String, dynamic>>()) {
      loader.addFont(rootBundle.load(font['asset'] as String));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(_font);

  testWidgets('один город: температура, город со временем, что на улице; без стрелки', (t) async {
    await _pump(t, _card(), prefs: {'weather_place_v1': jsonEncode(_ekb)});
    expect(_text(t, 'weather_city'), startsWith('Екатеринбург • '));
    expect(_text(t, 'weather_temp'), '−3°');
    expect(t.widget<Text>(find.byKey(const ValueKey('weather_temp'))).style!.fontSize, 36);
    expect(_text(t, 'weather_state'), 'Облачно');
    expect(find.byKey(const ValueKey('weather_city_menu')), findsNothing);
    expect(t.getSize(find.byType(WeatherStrip)), const Size(380, 84));
  });

  testWidgets('высота: обычная 84, узкий телефон 72, «Узкая» и над шкалой 60', (t) async {
    for (final (screen, prefs, low, height) in [
      (412.0, _two, false, 84.0),
      (375.0, _two, false, 72.0),
      (320.0, _two, false, 72.0),
      (412.0, {..._two, 'myday_weather_look': 'compact'}, false, 60.0),
      (412.0, _two, true, 60.0),
    ]) {
      await _pump(t, SizedBox(width: screen - 32, child: Column(children: [WeatherStrip(low: low)])), prefs: prefs, screen: screen);
      expect(t.takeException(), isNull);
      expect(t.getSize(find.byType(WeatherStrip)).height, height, reason: '$screen $low');
      await t.pumpWidget(const SizedBox());
    }
  });

  testWidgets('длинное название и крупный шрифт — полоса растёт, ничего не обрезано', (t) async {
    final long = {'weather_place_v1': jsonEncode({..._kzn, 'name': 'Петропавловск-Камчатский', 'tz': 'Asia/Kamchatka'})};
    for (final screen in [320.0, 412.0, 840.0]) {
      for (final scale in [1.0, 2.0]) {
        await _pump(t, Column(children: [SizedBox(width: math.min(screen - 32, 380), child: const WeatherStrip())]),
            prefs: long, screen: screen, scale: scale, forecast: (_) async => _f(-24, WeatherKind.partlyCloudy));
        expect(t.takeException(), isNull, reason: '$screen ×$scale');
        for (final key in ['weather_temp', 'weather_city', 'weather_state']) {
          final p = t.renderObject<RenderParagraph>(
              find.descendant(of: find.byKey(ValueKey(key)), matching: find.byType(RichText)));
          expect(p.didExceedMaxLines, isFalse, reason: '$key $screen ×$scale');
        }
        await t.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('пейзаж — по погоде и ночи в городе, одинаковый для всех городов; с минусом — иней', (t) async {
    final msk = {'weather_place_v1': jsonEncode(_msk)}, kzn = {'weather_place_v1': jsonEncode(_kzn)};
    for (final (prefs, kind, night, temp, want) in [
      (msk, WeatherKind.clear, false, 19.0, 'clear_day.webp'),
      (kzn, WeatherKind.clear, false, 19.0, 'clear_day.webp'),
      (kzn, WeatherKind.clear, true, -18.0, 'clear_cold_night.webp'),
      (msk, WeatherKind.cloudy, false, -8.0, 'cloudy_cold_day.webp'),
      (msk, WeatherKind.cloudy, false, -0.4, 'cloudy_day.webp'),
      (msk, WeatherKind.partlyCloudy, true, 9.0, 'partly_cloudy_night.webp'),
      (msk, WeatherKind.heavyRain, false, 14.0, 'heavy_rain_day.webp'),
      (msk, WeatherKind.sleet, false, 1.0, 'sleet_day.webp'),
      (msk, WeatherKind.thunder, true, 16.0, 'thunder_night.webp'),
      (msk, null, false, 1.0, null),
    ]) {
      await _pump(t, _card(),
          prefs: prefs,
          forecast: (_) async => WeatherForecast(
              now: WeatherPoint(at: DateTime.now(), temp: temp, kind: kind, night: night), min: 0, max: 2));
      expect(_scene(t), want, reason: '$kind, ночь: $night');
      await t.pumpWidget(const SizedBox());
    }
  });

  test('у каждой погоды есть пейзаж, у каждого пейзажа — день и ночь; лишних файлов нет', () {
    final files = Directory('assets/weather/panorama').listSync().map((f) => f.uri.pathSegments.last).toSet();
    expect(files, {
      for (final s in WeatherScene.names)
        for (final phase in ['day', 'night']) '${s}_$phase.webp',
    });
    for (final k in WeatherKind.values) {
      for (final night in [false, true]) {
        for (final temp in [-12.0, 0.0, 12.0]) {
          final b = WeatherBackdrop.of(WeatherPoint(at: DateTime(2027), temp: temp, kind: k, night: night));
          expect(files, contains(b.asset!.split('/').last), reason: '$k');
          // Ровный фон виден сам по себе (картинка не прочиталась).
          expect(1.05 / (_lum(b.color) + 0.05), greaterThan(4.5), reason: '$k');
        }
      }
    }
  });

  test('затемнение: белый текст читается даже над белым облаком — до конца текста', () {
    for (final end in [0.3, 0.5, 0.62, 0.8, 0.95, 1.2]) {
      final s = WeatherShade(end);
      expect(s.stops, orderedEquals([...s.stops]..sort()), reason: '$end');
      for (final (i, stop) in s.stops.indexed) {
        if (stop > end.clamp(0.45, 1.0)) continue;
        final under = Color.alphaBlend(s.colors[i], Colors.white);
        expect(1.05 / (_lum(under) + 0.05), greaterThanOrEqualTo(4.5), reason: '$end, остановка $stop');
      }
    }
  });

  testWidgets('высокий контраст и «Без фотографии» — без панорамы; «Не показывать» — полосы нет, города на месте', (t) async {
    await _pump(t, _card(), prefs: _two, highContrast: true);
    expect(_scene(t), isNull);
    expect(_text(t, 'weather_temp'), '−3°');
    await t.pumpWidget(const SizedBox());
    await _pump(t, _card(), prefs: {..._two, 'myday_weather_look': 'plain'});
    expect(_scene(t), isNull);
    await t.pumpWidget(const SizedBox());
    await _pump(t, _card(), prefs: {..._two, 'myday_weather_look': 'hidden'});
    expect(find.byKey(const ValueKey('weather_temp')), findsNothing);
    final c = ProviderScope.containerOf(t.element(find.byType(WeatherStrip)));
    expect(c.read(weatherSettingsProvider).places, hasLength(2));
    expect(c.read(weatherSettingsProvider).active, isTrue);
  });

  testWidgets('нет прогноза — сказано и «Повторить»; выдуманной температуры нет', (t) async {
    var asked = 0;
    await _pump(t, _card(), prefs: {'weather_place_v1': jsonEncode(_ekb)}, forecast: (_) async {
      asked++;
      return asked < 2 ? null : _f(-3, WeatherKind.cloudy);
    });
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather_temp')), findsNothing);
    expect(_text(t, 'weather_state'), 'Прогноз недоступен');
    await t.tap(find.byKey(const ValueKey('weather_retry')));
    await t.pumpAndSettle();
    expect(_text(t, 'weather_temp'), '−3°');
  });

  testWidgets('старый прогноз — с временем, когда получен', (t) async {
    await _pump(t, _card(),
        prefs: {'weather_place_v1': jsonEncode(_ekb)},
        forecast: (_) async =>
            _f(-3, WeatherKind.cloudy).withFetchedAt(DateTime.now().subtract(const Duration(hours: 7))));
    expect(_text(t, 'weather_state'), startsWith('Облачно · Получено в '));
  });

  testWidgets('два города: выбор из меню у названия; время — города', (t) async {
    await _pump(t, _card(), prefs: _two);
    expect(_text(t, 'weather_city'), startsWith('Екатеринбург'));
    await t.tap(find.byKey(const ValueKey('weather_city_menu')));
    await t.pumpAndSettle();
    await t.tap(find.text('Москва').last);
    await t.pumpAndSettle();
    expect(_text(t, 'weather_city'), startsWith('Москва'));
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
    expect(_text(t, 'weather_city'), startsWith('Москва'));
    expect(_text(t, 'weather_temp'), '—');
    expect(_scene(t), isNull);
    wait.complete(_f(5, WeatherKind.cloudy));
    await t.pumpAndSettle();
    expect(_text(t, 'weather_temp'), '+5°');
  });

  testWidgets('диктору — одна фраза: город, температура, что на улице', (t) async {
    final handle = t.ensureSemantics();
    await _pump(t, _card(), prefs: _two);
    expect(find.bySemanticsLabel(RegExp(r'^Погода\. Екатеринбург, .*−3°, Облачно$')), findsOneWidget);
    expect(find.bySemanticsLabel('−3°'), findsNothing, reason: 'отдельно не повторяется');
    handle.dispose();
  });

  testWidgets('нажатие — окно погоды этого города', (t) async {
    await _pump(t, _card(), prefs: _two);
    await t.tap(find.byKey(const ValueKey('weather_temp')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('weather_add_city')), findsOneWidget);
  });

  testWidgets('окно прогноза: полоса, часы строками, вид полосы меняется и запоминается', (t) async {
    final at = DateTime.now();
    await _pump(t, Column(children: [_card()]), prefs: _two, forecast: (_) async => WeatherForecast(
        now: WeatherPoint(at: at, temp: -3, kind: WeatherKind.cloudy), min: -5, max: 0, fetchedAt: at,
        hours: [for (var i = 1; i < 4; i++) WeatherPoint(at: at.add(Duration(hours: i)), temp: -i.toDouble(), kind: WeatherKind.snow)]));
    await t.tap(find.byKey(const ValueKey('weather_temp')));
    await t.pumpAndSettle();
    expect(find.text('Ближайшие часы'), findsOneWidget);
    expect(find.text('Снег'), findsNWidgets(3));
    expect(find.byType(WeatherStrip), findsNWidgets(2));
    await t.ensureVisible(find.byKey(const ValueKey('weather_look')));
    await t.tap(find.byKey(const ValueKey('weather_look')));
    await t.pumpAndSettle();
    await t.tap(find.text('Узкая полоса').last);
    await t.pumpAndSettle();
    expect((await SharedPreferences.getInstance()).getString('myday_weather_look'), 'compact');
    expect(t.getSize(find.byType(WeatherStrip).first).height, 60);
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


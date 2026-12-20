// 2.7.12 (03.12.2026): падение с HCPP вызывала бета Android System WebView
// 160 (с заводской 137 работал — проверка владельца). Проверяем: версия
// WebView в журнале и диагностике, привязка версии к сбою HCPP и подпись
// под выключателем HCPP — «несовместим» с той же версией, «можно попробовать
// снова» после обновления WebView.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/platform/graphics_mode.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/features/settings/widgets/graphics_item.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(Widget home) => MaterialApp(
      theme: AppTheme.lightTheme(1.0),
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Scaffold(body: home),
    );

final _crashAt = DateTime(2026, 12, 3, 8, 51);

Map<Object?, Object?> _state({bool hcpp = false, String? webView, String? crashWebView, bool crash = true}) => {
      'mode': 'auto',
      'active': 'impeller',
      'next': 'impeller',
      'backend': 'Vulkan',
      'hcpp': hcpp,
      'hcppNext': hcpp,
      'hcppActive': hcpp,
      'hcppSupported': true,
      if (crash) 'hcppCrashAt': _crashAt.millisecondsSinceEpoch,
      'webView': ?webView,
      'hcppCrashWebView': ?crashWebView,
    };

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('журнал и диагностика: версия WebView и версия при сбое HCPP', () {
    final s = GraphicsState.fromMap(_state(webView: '160.0.8195.6', crashWebView: '160.0.8195.6'));
    expect(s.summary,
        'Impeller (Vulkan), автоматически; HCPP выключен после сбоя 2026-12-03T08:51 (WebView 160.0.8195.6); WebView 160.0.8195.6');
    expect(s.hcppCrashSameWebView, isTrue);
    expect(GraphicsState.fromMap(_state(webView: '137.0.7151.115', crashWebView: '160.0.8195.6')).hcppCrashSameWebView,
        isFalse);
    // Без версии — как раньше.
    expect(GraphicsState.fromMap(_state()).summary,
        'Impeller (Vulkan), автоматически; HCPP выключен после сбоя 2026-12-03T08:51');
  });

  test('версия WebView привязывается к сбою при первом чтении и не меняется потом', () async {
    final now = _crashAt.add(const Duration(seconds: 5));
    final raw = {'hcppCrashAt': _crashAt.millisecondsSinceEpoch};
    final first = await GraphicsMode.withWebView(raw, version: () async => '160.0.8195.6', now: now);
    expect(first['webView'], '160.0.8195.6');
    expect(first['hcppCrashWebView'], '160.0.8195.6');
    // WebView откатили до заводской — сбой остаётся за 160.
    final later = await GraphicsMode.withWebView(raw,
        version: () async => '137.0.7151.115', now: now.add(const Duration(days: 2)));
    expect(later['webView'], '137.0.7151.115');
    expect(later['hcppCrashWebView'], '160.0.8195.6');
  });

  test('сбой старше суток при первом чтении — версию не угадываем', () async {
    final raw = {'hcppCrashAt': _crashAt.millisecondsSinceEpoch};
    final m = await GraphicsMode.withWebView(raw,
        version: () async => '160.0.8195.6', now: _crashAt.add(const Duration(days: 3)));
    expect(m['webView'], '160.0.8195.6');
    expect(m.containsKey('hcppCrashWebView'), isFalse);
  });

  test('версия неизвестна сразу после сбоя — привязка при следующем чтении', () async {
    final raw = {'hcppCrashAt': _crashAt.millisecondsSinceEpoch};
    final now = _crashAt.add(const Duration(minutes: 1));
    final m = await GraphicsMode.withWebView(raw, version: () async => null, now: now);
    expect(m.containsKey('hcppCrashWebView'), isFalse);
    final next = await GraphicsMode.withWebView(raw, version: () async => '160.0.8195.6', now: now);
    expect(next['hcppCrashWebView'], '160.0.8195.6');
  });

  test('сбоя не было — только версия WebView', () async {
    final m = await GraphicsMode.withWebView(const {'hcpp': true}, version: () async => '160.0.8195.6');
    expect(m['webView'], '160.0.8195.6');
    expect(m.containsKey('hcppCrashWebView'), isFalse);
  });

  Future<String> hcppSubtitle(WidgetTester tester, Map<Object?, Object?> m) async {
    await tester.pumpWidget(_app(GraphicsDialog(key: UniqueKey(), initial: GraphicsState.fromMap(m))));
    await tester.pump();
    final tile = tester.widget<SwitchListTile>(find.byKey(const ValueKey('graphics_hcpp')));
    return (tile.subtitle! as Text).data!;
  }

  testWidgets('под выключателем HCPP: несовместим / можно снова / просто дата', (tester) async {
    expect(await hcppSubtitle(tester, _state(webView: '160.0.8195.6', crashWebView: '160.0.8195.6')),
        contains('Выключен после сбоя 03.12.2026: несовместим с текущей версией WebView (160.0.8195.6).'));
    expect(await hcppSubtitle(tester, _state(webView: '161.0.1.1', crashWebView: '160.0.8195.6')),
        contains('Выключен после сбоя 03.12.2026 с WebView 160.0.8195.6. Сейчас WebView 161.0.1.1 — можно попробовать снова.'));
    expect(await hcppSubtitle(tester, _state(webView: '160.0.8195.6')), contains('Выключен после сбоя 03.12.2026.'));
    // Включили снова с той же версией — предупреждение.
    expect(await hcppSubtitle(tester, _state(hcpp: true, webView: '160.0.8195.6', crashWebView: '160.0.8195.6')),
        contains('С этой версией WebView (160.0.8195.6) был сбой 03.12.2026 — может повториться.'));
    // Сбоя не было — только описание.
    expect(await hcppSubtitle(tester, _state(crash: false, webView: '160.0.8195.6')), isNot(contains('сбо')));
    // Версия WebView — в окне «Графика».
    expect(find.textContaining('WebView 160.0.8195.6'), findsOneWidget);
  });
}

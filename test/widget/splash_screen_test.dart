// Экран запуска без своей заставки (05.12.2026, внешний аудит и решение
// владельца): раньше после системной заставки шла вторая, тёмная, не короче
// 1,8 с при каждом запуске. Теперь — белый экран со знаком, переход сразу,
// как всё готово; ошибка — текст и «Повторить».

import 'dart:async';

import 'package:drift/drift.dart' show LazyDatabase, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/background_service.dart';
import 'package:ogneliss/splash_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBg extends BackgroundService {
  _FakeBg(super.ref);
  static int calls = 0;

  @override
  Future<void> initialize() async => calls++;
}

Widget _app(List<Override> overrides) {
  final router = GoRouter(initialLocation: '/splash', routes: [
    GoRoute(path: '/splash', builder: (_, _) => const SplashScreen()),
    for (final p in const ['/license', '/login', '/mail'])
      GoRoute(path: p, builder: (_, _) => Scaffold(body: Text('route:$p'))),
  ]);
  return ProviderScope(
    overrides: [backgroundServiceProvider.overrideWith(_FakeBg.new), ...overrides],
    child: MaterialApp.router(
      routerConfig: router,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
  );
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('ящиков нет — сразу к соглашению, без ожидания заставки', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    _FakeBg.calls = 0;

    await tester.pumpWidget(_app([databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)]));
    await tester.pump(); // первый кадр маршрутизатора
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'первую секунду — только знак');

    // Запрос к базе идёт в настоящем времени, а не в тестовом.
    for (var i = 0; i < 10 && find.text('route:/license').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('route:/license'), findsOneWidget, reason: 'переход меньше чем за секунду, без 1,8 с заставки');
    expect(_FakeBg.calls, 1);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(db.close);
  });

  testWidgets('подготовка не удалась — понятный текст и «Повторить»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    _FakeBg.calls = 0;

    await tester.pumpWidget(_app([
      databaseProvider.overrideWith((ref) => throw StateError('база не открылась')),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]));
    await tester.pump();
    await tester.pump();

    expect(find.text('Не удалось запустить приложение'), findsOneWidget);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.text('route:/login'), findsNothing, reason: 'раньше молча открывался вход');
    expect(_FakeBg.calls, 1);

    await tester.tap(find.text('Повторить'));
    await tester.pump();
    await tester.pump();
    expect(_FakeBg.calls, 2, reason: '«Повторить» запускает подготовку заново');
    expect(find.text('Повторить'), findsOneWidget, reason: 'ошибка та же — снова текст и кнопка');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  testWidgets('подготовка дольше секунды — под знаком индикатор', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    // База открывается, только когда разрешим.
    final open = Completer<void>();
    final db = AppDatabase.forTesting(LazyDatabase(() async {
      await open.future;
      return NativeDatabase.memory();
    }));

    await tester.pumpWidget(_app([databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)]));
    // Заставка появляется после загрузки строк языка — это отдельный кадр.
    // Без него тест проходил, только если в файле шёл не первым (в прогоне по
    // частям — первый).
    await tester.pump();
    expect(find.byType(SplashScreen), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 1100));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    open.complete();

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(db.close);
  });

  // 2.7.23 (отзыв пользователя на форуме: «вспышка белым цветом, в
  // результате бьёт по глазам»): фон — как у системной заставки, по теме
  // телефона; раньше был белым всегда.
  testWidgets('тёмная тема телефона — тёмный фон, светлая — белый', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    Color bg() => tester.widget<Scaffold>(find.descendant(
        of: find.byType(SplashScreen), matching: find.byType(Scaffold))).backgroundColor!;

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpWidget(_app([
      databaseProvider.overrideWith((ref) => throw StateError('база не открылась')),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]));
    await tester.pump();
    await tester.pump();
    expect(bg(), launchBackgroundDark);
    expect(find.text('Повторить'), findsOneWidget, reason: 'и ошибка видна на тёмном фоне');

    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pump();
    expect(bg(), launchBackground);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}

// Смена раздела — тем же сдвигом вбок, что и открытие письма (замечание
// владельца 06.12.2026: «анимация странная. Появление из правого нижнего
// угла что ли. Нужно сделать единообразно. Письмо появляется просто
// сдвигом»). Причина была в двух слоях: переход экрана из темы (сдвиг
// справа) и свой слой оболочки при включённых «Анимациях интерфейса»
// (проявление со сдвигом снизу) — вместе выходило по диагонали.

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/animated_appearance.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/main_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _sections = ['/mail', '/calendar', '/contacts', '/tasks', '/notes', '/my-day', '/accounts', '/assignments', '/files'];

void main() {
  tearDown(() {
    uiAnimations = false;
    AppBottomBar.debugIgnoreDesktopPlatform = false;
  });

  testWidgets('телефон: раздел въезжает только вбок, как письмо, без сдвига снизу', (tester) async {
    // Самый «подвижный» случай: «Анимации интерфейса» на пробе включены.
    uiAnimations = true;
    // Тест идёт на Linux — вид телефона по ширине окна, с нижней панелью.
    AppBottomBar.debugIgnoreDesktopPlatform = true;
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      'perm_setup_shown_v2': true,
      'start_screen_offered_v1': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final router = GoRouter(initialLocation: '/mail', routes: [
      ShellRoute(
        builder: (_, _, child) => MainShell(child: child),
        routes: [
          for (final p in _sections)
            GoRoute(path: p, builder: (_, _) => Scaffold(body: Center(child: Text('РАЗДЕЛ $p')))),
        ],
      ),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
      child: MaterialApp.router(
        // Переходы — как в приложении без «Уменьшить движение».
        theme: AppTheme.withTransitions(AppTheme.lightTheme(1.0), true),
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: router,
      ),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('РАЗДЕЛ /mail'), findsOneWidget);

    // «Календарь» на нижней панели.
    await tester.tap(find.text('Календарь').last);
    await tester.pump();
    final target = find.text('РАЗДЕЛ /calendar');
    final path = <Offset>[];
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      if (target.evaluate().isNotEmpty) path.add(tester.getTopLeft(target));
    }
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final end = tester.getTopLeft(target);
    expect(path, isNotEmpty);
    // Был сдвиг вбок — переход есть (как у письма).
    expect(path.first.dx, greaterThan(end.dx + 1), reason: 'раздел въезжает справа: $path → $end');
    // По вертикали — ни на пиксель: весь путь на одной высоте.
    for (final p in path) {
      expect(p.dy, moreOrLessEquals(end.dy, epsilon: 0.01), reason: 'без сдвига снизу: $path → $end');
    }

    // Отложенные дела оболочки (значок, обслуживание, архив) — после ухода экрана.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 2));
    await tester.runAsync(db.close);
  });
}

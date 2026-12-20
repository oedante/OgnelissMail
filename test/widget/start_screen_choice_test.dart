// Выбор начального экрана (2.7.8, предложение владельца 01.12.2026: «при
// первом открытии показать, что первым экраном можно выбрать „Мои
// аккаунты“, „Мой день“ или оставить почту»): окно один раз — тем, кто
// начальный экран не выбирал; «Готово» с другим экраном — сразу на него.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/start_screen.dart';
import 'package:ogneliss/features/mail/widgets/start_screen_choice.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<(ProviderContainer, GoRouter)> pumpApp(WidgetTester tester, Map<String, Object> prefsInit) async {
    SharedPreferences.setMockInitialValues(prefsInit);
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(initialLocation: '/mail', routes: [
      GoRoute(
        path: '/mail',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              key: const ValueKey('offer'),
              onPressed: () async => maybeOfferStartScreen(context, await SharedPreferences.getInstance()),
              child: const Text('ЛЕНТА'),
            ),
          ),
        ),
      ),
      GoRoute(path: '/accounts', builder: (_, _) => const Scaffold(body: Text('АККАУНТЫ'))),
      GoRoute(path: '/my-day', builder: (_, _) => const Scaffold(body: Text('МОЙ ДЕНЬ'))),
    ]);
    final container = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routerConfig: router,
      ),
    ));
    await tester.pumpAndSettle();
    return (container, router);
  }

  testWidgets('окно один раз: выбрали «Мои аккаунты» — запомнено и открыто', (tester) async {
    final (container, _) = await pumpApp(tester, {});
    await tester.tap(find.byKey(const ValueKey('offer')));
    await tester.pumpAndSettle();
    expect(find.text('Что открывать при запуске?'), findsOneWidget);
    expect(find.byKey(const ValueKey('start_choice_mail')), findsOneWidget);
    expect(find.byKey(const ValueKey('start_choice_myDay')), findsOneWidget);
    expect(find.byKey(const ValueKey('start_choice_board')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('start_choice_board')));
    await tester.pumpAndSettle();
    expect(container.read(startScreenProvider), StartScreen.board);
    await tester.tap(find.byKey(const ValueKey('start_choice_done')));
    await tester.pumpAndSettle();
    expect(find.text('АККАУНТЫ'), findsOneWidget, reason: '«Готово» — сразу на выбранный экран');
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool(startScreenOfferedKey), isTrue);
  });

  testWidgets('второй раз и у тех, кто выбрал сам, — окна нет', (tester) async {
    await pumpApp(tester, {startScreenOfferedKey: true});
    await tester.tap(find.byKey(const ValueKey('offer')));
    await tester.pumpAndSettle();
    expect(find.text('Что открывать при запуске?'), findsNothing);

    await pumpApp(tester, {StartScreenNotifier.prefKey: 'myDay'});
    await tester.tap(find.byKey(const ValueKey('offer')));
    await tester.pumpAndSettle();
    expect(find.text('Что открывать при запуске?'), findsNothing);
  });

  testWidgets('оставили почту — «Готово» остаётся в ленте', (tester) async {
    final (container, _) = await pumpApp(tester, {});
    await tester.tap(find.byKey(const ValueKey('offer')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('start_choice_done')));
    await tester.pumpAndSettle();
    expect(container.read(startScreenProvider), StartScreen.mail);
    expect(find.text('ЛЕНТА'), findsOneWidget);
  });
}

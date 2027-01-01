// Первый запуск (27.12.2026, решение владельца): вводных страниц нет — после
// согласия с условиями сразу вход. Тема — шторкой из «⋮» ленты.

import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/auth/screens/license_agreement_screen.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/ui/theme_quick_switch.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart' show DrawerQuickItem, hiddenQuickItemsProvider;

const _l10n = [
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void main() {
  testWidgets('условия: одна фраза о приложении, дальше — вход', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final router = GoRouter(initialLocation: '/license', routes: [
      GoRoute(path: '/license', builder: (_, _) => const LicenseAgreementScreen()),
      GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: Text('route:/login'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: _l10n,
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Вся почта в одном месте'), findsOneWidget);

    // Без согласия дальше не пускает.
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('route:/login'), findsNothing);

    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton));
    await tester.pumpAndSettle();
    expect(find.text('route:/login'), findsOneWidget);
    // «Поручения» в меню нового пользователя скрыты.
    final again = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(again.dispose);
    expect(again.read(hiddenQuickItemsProvider), contains(DrawerQuickItem.assignments));
  });

  testWidgets('тема — шторкой: выбор применяется сразу', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    late WidgetRef ref;
    await tester.pumpWidget(ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: _l10n,
        home: Scaffold(
          body: Consumer(builder: (context, r, _) {
            ref = r;
            return TextButton(onPressed: () => showThemeQuickSheet(context), child: const Text('открыть'));
          }),
        ),
      ),
    ));
    await tester.pumpAndSettle(); // строки языка загружаются отдельно
    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    expect(find.text('Тема'), findsOneWidget);
    await tester.tap(find.text('Светлая'));
    await tester.pumpAndSettle();
    expect(ref.read(settingsProvider).themeChoice, AppThemeChoice.light);
    expect(find.text('Тема'), findsOneWidget, reason: 'шторка остаётся — видно, как выглядит');
  });
}

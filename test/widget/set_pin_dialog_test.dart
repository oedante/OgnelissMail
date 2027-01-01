// PIN-код вводится дважды (26.12.2026): раньше его набирали один раз вслепую,
// и опечатка закрывала доступ к приложению.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/screens/privacy_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/security/pin_lock_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late ProviderContainer container;

  Future<void> open(WidgetTester t, {Widget dialog = const SetPinDialog()}) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    container = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);
    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.lightTheme(1.0),
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(context: context, builder: (_) => dialog),
              child: const Text('ОТКРЫТЬ'),
            ),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle(); // строки языка загружаются не сразу
    await t.tap(find.text('ОТКРЫТЬ'));
    await t.pumpAndSettle();
  }

  Future<void> save(WidgetTester t) async {
    await t.tap(find.text('Сохранить'));
    // PIN хешируется долго (PBKDF2) — в настоящем времени.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await t.pumpAndSettle();
  }

  testWidgets('Короткий и несовпавший PIN — подсказка под полем, PIN не задан', (t) async {
    await open(t);
    await t.enterText(find.byType(TextField).first, '12');
    await save(t);
    expect(find.text('Нужно не меньше 4 цифр'), findsOneWidget);

    await t.enterText(find.byType(TextField).first, '1234');
    await t.enterText(find.byType(TextField).last, '1243');
    await save(t);
    expect(find.text('PIN-коды не совпадают'), findsOneWidget);
    expect(container.read(pinLockProvider).isPinSet, isFalse);
  });

  testWidgets('Совпали — PIN задан, окно закрылось', (t) async {
    await open(t);
    await t.enterText(find.byType(TextField).first, '1234');
    await t.enterText(find.byType(TextField).last, '1234');
    await save(t);
    await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
    await t.pumpAndSettle();
    expect(find.byType(SetPinDialog), findsNothing);
    expect(container.read(pinLockProvider).isPinSet, isTrue);
  });

  // Ревизия 2027, этап 2: выключить PIN можно, только зная его.
  testWidgets('Выключить PIN: неверный — остаётся, верный — снят', (t) async {
    await open(t, dialog: const RemovePinDialog());
    Future<void> wait() async {
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 1)));
      await t.pumpAndSettle();
    }

    await t.runAsync(() => container.read(pinLockProvider.notifier).setPin('1234'));
    await t.enterText(find.byKey(const ValueKey('pin_remove_field')), '9999');
    await t.tap(find.byKey(const ValueKey('pin_remove_ok')));
    await wait();
    expect(find.text('Неверный PIN (1/5)'), findsOneWidget);
    expect(container.read(pinLockProvider).isPinSet, isTrue);

    await t.enterText(find.byKey(const ValueKey('pin_remove_field')), '1234');
    await t.tap(find.byKey(const ValueKey('pin_remove_ok')));
    await wait();
    expect(find.byType(RemovePinDialog), findsNothing);
    expect(container.read(pinLockProvider).isPinSet, isFalse);
  });
}

// Строка «Устройство может останавливать приложение в фоне» (отзыв на форуме:
// все разрешения выданы, а она возвращается после каждой заморозки): не чаще
// раза в 7 дней, и её можно скрыть насовсем.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/widgets/background_hint_strip.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/foreground_sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final l10n = AppLocalizations(const Locale('ru'));
  final strip = find.text(l10n.tr('bgHintStrip'));
  late SharedPreferences prefs;

  int ago(Duration d) => DateTime.now().subtract(d).millisecondsSinceEpoch;

  setUp(() async {
    BackgroundHintStrip.debugAndroid = true;
    // Разрешения выданы (проверка телефона ничего не находит), заморозка — час назад.
    SharedPreferences.setMockInitialValues(
        {'bg_hint_dismissed': true, ForegroundSyncController.frozenLastKey: ago(const Duration(hours: 1))});
    prefs = await SharedPreferences.getInstance();
  });
  tearDown(() => BackgroundHintStrip.debugAndroid = null);

  /// Запуск приложения заново.
  Future<void> launch(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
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
        home: const Scaffold(body: BackgroundHintStrip()),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> freeze() => prefs.setInt(ForegroundSyncController.frozenLastKey, ago(const Duration(minutes: 5)));

  Future<void> close(WidgetTester t, String choice) async {
    await t.tap(find.byIcon(AppIcons.close));
    await t.pumpAndSettle();
    await t.tap(find.text(l10n.tr(choice)));
    await t.pumpAndSettle();
  }

  testWidgets('закрыта: новая заморозка возвращает строку не раньше чем через 7 дней', (t) async {
    await launch(t);
    expect(strip, findsOneWidget);
    await close(t, 'trayHide');
    expect(strip, findsNothing);

    await freeze();
    await launch(t);
    expect(strip, findsNothing);

    await prefs.setInt('bg_hint_dismissed_at', ago(const Duration(days: 8)));
    await launch(t);
    expect(strip, findsOneWidget);
  });

  testWidgets('«Больше не показывать» — насовсем', (t) async {
    await launch(t);
    await close(t, 'bgHintNever');
    expect(strip, findsNothing);
    await freeze();
    await prefs.setInt('bg_hint_dismissed_at', ago(const Duration(days: 30)));
    await launch(t);
    expect(strip, findsNothing);
  });

  testWidgets('выбор закрыт без ответа — строка остаётся', (t) async {
    await launch(t);
    await t.tap(find.byIcon(AppIcons.close));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(5, 590));
    await t.pumpAndSettle();
    expect(strip, findsOneWidget);
  });
}

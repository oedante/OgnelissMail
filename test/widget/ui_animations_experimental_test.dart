// «Анимации интерфейса» на пробе (05.12.2026, внешний аудит и решение
// владельца: «давай добавим включение в экспериментальные настройки. Может
// уже лучше стало. Но без перелетающего аватара как раньше»).

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/features/settings/screens/experimental_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/animated_appearance.dart';
import 'package:ogneliss/widgets/common/hero_email_transition.dart';
import 'package:shared_preferences/shared_preferences.dart';

Widget _app(SharedPreferences prefs, Widget home) => ProviderScope(
      overrides: [sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: home,
      ),
    );

void main() {
  tearDown(() => uiAnimations = false);

  testWidgets('выключатель в «Экспериментальном»: по умолчанию выключен, включается', (tester) async {
    // Прежняя настройка (убрана 10.10.2026) у кого-то осталась включённой —
    // проба от неё не включается.
    SharedPreferences.setMockInitialValues({'s_ui_animations': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs, const ExperimentalSettingsScreen()));
    await tester.pump();

    expect(find.text('Анимации интерфейса'), findsOneWidget);
    expect(find.text('Сейчас на пробе ничего нет — новые функции появятся здесь.'), findsNothing);
    final sw = find.byType(Switch);
    expect(tester.widget<Switch>(sw).value, isFalse, reason: 'на пробе — по умолчанию выключено');

    await tester.tap(sw);
    await tester.pump();
    expect(tester.widget<Switch>(sw).value, isTrue);
    expect(prefs.getBool('s_ui_animations_exp'), isTrue);
  });

  testWidgets('«Уменьшить движение» важнее — выключатель неактивен и объясняет почему', (tester) async {
    SharedPreferences.setMockInitialValues({'s_ui_animations_exp': true, 's_reduce_motion': true});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs, const ExperimentalSettingsScreen()));
    await tester.pump();

    final sw = tester.widget<Switch>(find.byType(Switch));
    expect(sw.value, isFalse);
    expect(sw.onChanged, isNull);
    expect(find.text('Выключено: включено «Уменьшить движение»'), findsOneWidget);
  });

  testWidgets('с анимациями интерфейса портрет не перелетает (нет Hero)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    uiAnimations = true;
    await tester.pumpWidget(_app(
      prefs,
      const Scaffold(
        body: HeroEmailAvatar(emailId: 'm1', initial: 'А', color: Colors.teal, openHero: true),
      ),
    ));
    await tester.pump();
    expect(find.byType(CircleAvatar), findsOneWidget);
    expect(find.byType(Hero), findsNothing);
  });

  test('настройка: новый ключ, по умолчанию выключено', () async {
    SharedPreferences.setMockInitialValues({'s_ui_animations': true});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    expect(c.read(settingsProvider).uiAnimations, isFalse);
    await c.read(settingsProvider.notifier).setUiAnimations(true);
    expect(c.read(settingsProvider).uiAnimations, isTrue);
  });
}

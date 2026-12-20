// «Анимации интерфейса»: на пробе с 05.12.2026 (внешний аудит и решение
// владельца: «давай добавим включение в экспериментальные настройки. Может
// уже лучше стало. Но без перелетающего аватара как раньше»); с 06.12.2026
// включены по умолчанию и стоят в «Специальных возможностях → Движение»
// (владелец: «Давай включим анимацию по-умолчанию»).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/features/settings/screens/accessibility_screen.dart';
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

/// Выключатель строки с этим заголовком.
Finder _switchOf(String title) => find.descendant(
      of: find.ancestor(of: find.text(title), matching: find.byType(ListTile)).first,
      matching: find.byType(Switch),
    );

Future<void> _pumpA11y(WidgetTester tester, SharedPreferences prefs) async {
  // Весь экран «Специальных возможностей» — без прокрутки.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(prefs, const AccessibilityScreen()));
  await tester.pump();
}

void main() {
  tearDown(() => uiAnimations = false);

  testWidgets('«Специальные возможности → Движение»: по умолчанию включено, выключается', (tester) async {
    // Прежняя настройка (убрана 10.10.2026) на новый ключ не влияет.
    SharedPreferences.setMockInitialValues({'s_ui_animations': false});
    final prefs = await SharedPreferences.getInstance();
    await _pumpA11y(tester, prefs);

    expect(find.text('Анимации интерфейса'), findsOneWidget);
    expect(find.text('Новые письма плавно появляются в ленте'), findsOneWidget);
    // Рядом с «Уменьшить движение» — выше него.
    expect(tester.getTopLeft(find.text('Анимации интерфейса')).dy,
        lessThan(tester.getTopLeft(find.text('Уменьшить движение')).dy));
    final sw = _switchOf('Анимации интерфейса');
    expect(tester.widget<Switch>(sw).value, isTrue, reason: 'по умолчанию включено (06.12.2026)');

    await tester.tap(sw);
    await tester.pump();
    expect(tester.widget<Switch>(sw).value, isFalse);
    expect(prefs.getBool('s_ui_animations_exp'), isFalse);
  });

  testWidgets('кто выключил на пробе — остаётся выключенным', (tester) async {
    SharedPreferences.setMockInitialValues({'s_ui_animations_exp': false});
    final prefs = await SharedPreferences.getInstance();
    await _pumpA11y(tester, prefs);
    expect(tester.widget<Switch>(_switchOf('Анимации интерфейса')).value, isFalse);
  });

  testWidgets('«Уменьшить движение» важнее — выключатель неактивен и объясняет почему', (tester) async {
    SharedPreferences.setMockInitialValues({'s_reduce_motion': true});
    final prefs = await SharedPreferences.getInstance();
    await _pumpA11y(tester, prefs);

    final sw = tester.widget<Switch>(_switchOf('Анимации интерфейса'));
    expect(sw.value, isFalse);
    expect(sw.onChanged, isNull);
    expect(find.text('Выключено: включено «Уменьшить движение»'), findsOneWidget);
  });

  testWidgets('«Экспериментальное» снова пустое', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs, const ExperimentalSettingsScreen()));
    await tester.pump();
    expect(find.text('Анимации интерфейса'), findsNothing);
    expect(find.text('Сейчас на пробе ничего нет — новые функции появятся здесь.'), findsOneWidget);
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

  test('настройка: по умолчанию включено, прежний ключ не влияет', () async {
    SharedPreferences.setMockInitialValues({'s_ui_animations': false});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    expect(c.read(settingsProvider).uiAnimations, isTrue);
    expect(const AppSettings().uiAnimations, isTrue);
    await c.read(settingsProvider.notifier).setUiAnimations(false);
    expect(c.read(settingsProvider).uiAnimations, isFalse);
    expect(prefs.getBool('s_ui_animations_exp'), isFalse);
  });
}

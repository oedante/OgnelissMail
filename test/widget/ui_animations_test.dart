// «Скорость анимаций» (01.01.2027, просьба владельца: «без анимаций, быстрый,
// стандартный, медленный») — вместо выключателей «Анимации интерфейса» и
// «Уменьшить движение». Движения — docs/design/MOTION.md.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/motion.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/features/settings/screens/accessibility_screen.dart';
import 'package:ogneliss/features/settings/screens/experimental_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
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

Future<void> _pumpA11y(WidgetTester tester, SharedPreferences prefs) async {
  // Весь экран «Специальных возможностей» — без прокрутки.
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(prefs, const AccessibilityScreen()));
  await tester.pump();
}

void main() {
  tearDown(() => Motion.speed = MotionSpeed.standard);

  testWidgets('«Движение»: одна строка, четыре скорости, выбор сохраняется', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await _pumpA11y(tester, prefs);
    final row = find.byKey(const ValueKey('motionSpeed'));
    expect(find.descendant(of: row, matching: find.text('Стандартная')), findsOneWidget);
    expect(find.text('Уменьшить движение'), findsNothing, reason: 'выключателей больше нет');

    await tester.tap(row);
    await tester.pumpAndSettle();
    for (final v in ['Без анимаций', 'Быстрая', 'Медленная']) {
      expect(find.text(v), findsOneWidget);
    }
    await tester.tap(find.text('Быстрая'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: row, matching: find.text('Быстрая')), findsOneWidget);
    expect(prefs.getString('s_motion_speed'), 'fast');
  });

  testWidgets('анимация выключена в телефоне — строка это говорит', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pumpA11y(tester, prefs);
    expect(find.text('Анимация выключена в настройках телефона'), findsOneWidget);
  });

  // Прежние выключатели: кто выбрал меньше движения — остаётся без анимаций.
  for (final (name, old, speed) in const [
    ('ничего не меняли', <String, Object>{}, MotionSpeed.standard),
    ('старый ключ не влияет', <String, Object>{'s_ui_animations': false}, MotionSpeed.standard),
    ('было «Уменьшить движение»', <String, Object>{'s_reduce_motion': true}, MotionSpeed.off),
    ('были выключены «Анимации интерфейса»', <String, Object>{'s_ui_animations_exp': false}, MotionSpeed.off),
    ('новый выбор важнее', <String, Object>{'s_reduce_motion': true, 's_motion_speed': 'slow'}, MotionSpeed.slow),
  ]) {
    test('переход с прежних настроек: $name', () async {
      SharedPreferences.setMockInitialValues(old);
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      expect(c.read(settingsProvider).motionSpeed, speed);
    });
  }

  testWidgets('«Экспериментальное» снова пустое', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(prefs, const ExperimentalSettingsScreen()));
    await tester.pump();
    expect(find.text('Скорость анимаций'), findsNothing);
    expect(find.text('Сейчас на пробе ничего нет — новые функции появятся здесь.'), findsOneWidget);
  });

  testWidgets('с анимациями интерфейса портрет не перелетает (нет Hero)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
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

}

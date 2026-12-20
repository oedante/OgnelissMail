// «Настройки → Задачи» — выключатель «Показывать задачи» (2.7.7, жалоба
// пользователя 29.11.2026: «при первичной настройке не стал синхронизировать
// задачи и сейчас не может их включить обратно»). Раздел «Задачи» включался
// только в «Расширенные → Разделы приложения»; теперь — и здесь.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/providers/feature_flags_provider.dart';
import 'package:ogneliss/features/settings/screens/tasks_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('выключенные задачи включаются в «Настройки → Задачи»', (tester) async {
    SharedPreferences.setMockInitialValues({'ff_tasks_tab': false});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const TasksSettingsScreen(),
      ),
    ));
    await tester.pump();
    bool switchOn() => tester
        .widget<Switch>(find.descendant(of: find.byKey(const ValueKey('tasks_show')), matching: find.byType(Switch)))
        .value;

    expect(find.text('Показывать задачи'), findsOneWidget);
    expect(container.read(featureFlagsProvider).showTasksTab, isFalse);
    expect(switchOn(), isFalse);

    await tester.tap(find.byKey(const ValueKey('tasks_show')));
    await tester.pump();

    expect(container.read(featureFlagsProvider).showTasksTab, isTrue);
    expect(prefs.getBool('ff_tasks_tab'), isTrue);
    expect(switchOn(), isTrue);
  });
}

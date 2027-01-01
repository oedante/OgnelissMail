// Строка задачи понятна без цвета: важность и ящик — словами, у значков есть
// название (ревью 2.11.1, «Взгляд пользователя»).
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/task_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/tasks/screens/tasks_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('важность и ящик — словами, значки — с названием', (tester) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final now = DateTime.now();
    await tester.runAsync(() async {
      for (final (id, mail) in [('a1', 'me@work.example'), ('a2', 'me@home.example')]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, type: 7, email: mail, displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
      }
      await db.into(db.tasks).insert(TasksCompanion.insert(
          id: 't1',
          accountId: 'a1',
          title: 'Сдать отчёт',
          description: const Value('подробности'),
          priority: Value(TaskPriority.high.index),
          isRecurring: const Value(true),
          recurrenceDays: const Value(7),
          linkedEmailId: const Value('m1'),
          createdAt: now,
          dueDate: Value(DateTime(now.year, now.month, now.day, 23))));
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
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
        home: const TasksScreen(),
      ),
    ));
    for (var i = 0; i < 30 && find.text('Сдать отчёт').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Сдать отчёт'), findsOneWidget);
    expect(find.text('Высокий приоритет'), findsOneWidget);
    expect(find.text('work'), findsOneWidget);
    for (final name in ['Повторение', 'Заметки', 'Письмо']) {
      expect(find.byTooltip(name), findsOneWidget, reason: name);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(db.close);
  });
}

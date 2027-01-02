// Список задач на настоящем экране (02.01.2027): отметил — галочка сразу,
// потом строка уходит; новая задача раздвигает список и подсвечена.
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/utils/just_added.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/tasks/screens/tasks_screen.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart' show TaskRoundCheck;
import 'package:ogneliss/features/tasks/widgets/task_tile.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/ui/motion_widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('отметка — сразу, строка уходит за ней; новая задача подсвечена', (t) async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final now = DateTime.now();
    TasksCompanion task(String id, String title) => TasksCompanion.insert(
        id: id,
        accountId: 'a1',
        title: title,
        createdAt: now,
        dueDate: Value(DateTime(now.year, now.month, now.day + 1)));
    await t.runAsync(() async {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: 7, email: 'me@work.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
      for (final (id, title) in [('t1', 'Первая'), ('t2', 'Вторая'), ('t3', 'Третья')]) {
        await db.into(db.tasks).insert(task(id, title));
      }
    });
    await t.pumpWidget(ProviderScope(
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
    Finder tile(String title) => find.ancestor(of: find.text(title, skipOffstage: false), matching: find.byType(TaskTile));
    // База отвечает в настоящем времени, кадры — в тестовом.
    Future<void> until(bool Function() ready) async {
      for (var i = 0; i < 60 && !ready(); i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump();
      }
      expect(ready(), isTrue);
    }

    bool there(String title) => find.text(title, skipOffstage: false).evaluate().isNotEmpty;
    await until(() => there('Третья'));
    await t.pumpAndSettle();
    final third = t.getTopLeft(find.text('Третья')).dy;

    final check = find.descendant(of: tile('Вторая'), matching: find.byType(TaskRoundCheck));
    await t.tap(check);
    await t.pump();
    // До ответа базы: галочка уже стоит, строка — на месте.
    expect(t.widget<TaskRoundCheck>(check).value, isTrue);
    expect(t.getTopLeft(find.text('Третья')).dy, third);
    for (var i = 0; i < 40 && there('Вторая'); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
      await t.pump(const Duration(milliseconds: 20));
      // Уходит отмеченной: галочка по дороге не снимается.
      if (there('Вторая')) expect(t.widget<TaskRoundCheck>(check).value, isTrue);
    }
    expect(there('Вторая'), isFalse);
    expect(t.getTopLeft(find.text('Третья')).dy, lessThan(third));

    JustAdded.mark(Added.task, 'a1|t4');
    await t.runAsync(() => db.into(db.tasks).insert(task('t4', 'Новая')));
    await until(() => there('Новая'));
    final glow = t.widget<ChangeGlow>(find.descendant(of: tile('Новая'), matching: find.byType(ChangeGlow)).first);
    expect(glow.play, isTrue);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 2));
    await t.runAsync(db.close);
  });
}

// Планшет: карточка задачи — справа от списка (26.12.2026, обзор
// интерфейса). Выбор другой задачи или крестик при несохранённой правке
// спрашивают, а не теряют набранное молча; без правки — сразу.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/tasks/screens/tasks_screen.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _ru = AppLocalizations(const Locale('ru'));

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.accounts).insert(AccountsCompanion.insert(
      id: 'a1', type: 7, email: 'me@example.com', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
  final now = DateTime.now();
  for (final (id, title) in [('t1', 'Согласовать график'), ('t2', 'Заказать пропуск')]) {
    await db.into(db.tasks).insert(TasksCompanion.insert(
        id: id, accountId: 'a1', title: title, createdAt: now, dueDate: Value(DateTime(now.year, now.month, now.day, 23))));
  }
  return db;
}

Future<void> _settle(WidgetTester t, {int rounds = 6}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 120));
  }
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  testWidgets('правка в карточке справа не теряется молча', (t) async {
    SharedPreferences.setMockInitialValues({});
    final sp = await SharedPreferences.getInstance();
    final db = (await t.runAsync(_db))!;
    t.view.physicalSize = const Size(1200, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(sp)],
      child: MaterialApp(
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
    await _settle(t);

    Finder row(String title) => find.descendant(of: find.byType(Scrollable), matching: find.text(title)).first;
    final title = find.descendant(of: find.byType(TaskEditor), matching: find.byType(TextField)).first;
    String shown() => t.widget<TextField>(title).controller!.text;

    // Без правки — другая задача сразу.
    await t.tap(row('Согласовать график'));
    await _settle(t);
    expect(shown(), 'Согласовать график');
    await t.tap(row('Заказать пропуск'));
    await _settle(t);
    expect(shown(), 'Заказать пропуск');

    // С правкой — вопрос; «Отмена» оставляет набранное.
    await t.enterText(title, 'Заказать пропуск на четверг');
    await t.pump();
    await t.tap(row('Согласовать график'));
    await _settle(t);
    expect(find.text(_ru.tr('unsavedTitle')), findsOneWidget);
    await t.tap(find.text(_ru.tr('cancel')).last);
    await _settle(t);
    expect(shown(), 'Заказать пропуск на четверг');

    // Крестик — тот же вопрос; «Выйти» убирает карточку.
    await t.tap(find.byTooltip(MaterialLocalizations.of(t.element(find.byType(TasksScreen))).closeButtonTooltip));
    await _settle(t);
    expect(find.text(_ru.tr('unsavedTitle')), findsOneWidget);
    await t.tap(find.text(_ru.tr('unsavedLeave')));
    await _settle(t);
    expect(find.byType(TaskEditor), findsNothing);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
    await t.runAsync(db.close);
  });
}

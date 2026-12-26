// Заметки (26.12.2026): «Назад» на телефоне сохраняет набранное; поиск —
// полем в шапке; у строки списка видна дата, даже когда текст длинный.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/notes/screens/note_edit_screen.dart';
import 'package:ogneliss/features/notes/screens/notes_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    await initializeDateFormatting('ru');
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  Future<void> addNote(String id, String title, String body) => db.into(db.notes).insert(NotesCompanion.insert(
        id: id,
        title: Value(title),
        body: Value(body),
        createdAt: DateTime.utc(2026, 12, 1),
        modifiedAt: DateTime.utc(2026, 12, 1, 9),
      ));

  Future<void> pump(WidgetTester t, Widget home) async {
    t.view.physicalSize = const Size(420, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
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
        home: home,
      ),
    ));
    await t.pumpAndSettle();
  }

  Widget opener(String? id) => Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () =>
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => NoteEditScreen(noteId: id))),
            child: const Text('ОТКРЫТЬ'),
          ),
        ),
      );

  Future<void> finish(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
  }

  testWidgets('Новая заметка сохраняется по «Назад»', (t) async {
    await pump(t, opener(null));
    await t.tap(find.text('ОТКРЫТЬ'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'Купить лампочки');
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    final rows = await db.select(db.notes).get();
    expect(rows.map((n) => n.body), ['Купить лампочки']);
    await finish(t);
  });

  testWidgets('Открыли и вышли — заметка не изменилась', (t) async {
    await addNote('n1', 'Список', 'Хлеб');
    await pump(t, opener('n1'));
    await t.tap(find.text('ОТКРЫТЬ'));
    await t.pumpAndSettle();
    // Курсор в поле — ещё не правка.
    await t.tap(find.text('Хлеб'));
    await t.pump();
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    final row = (await db.select(db.notes).get()).single;
    expect(row.modifiedAt.toUtc(), DateTime.utc(2026, 12, 1, 9));
    expect(row.isLocallyModified, isFalse);
    await finish(t);
  });

  testWidgets('Поиск — полем в шапке, дата в строке видна', (t) async {
    await addNote('n1', 'Ремонт', 'Краска белая, валик, плёнка, шпатель и ещё много всего, чтобы строка не помещалась');
    await addNote('n2', 'Отпуск', 'Билеты');
    await pump(t, const NotesScreen());
    expect(find.text('Ремонт'), findsOneWidget);
    expect(find.textContaining('дек'), findsNWidgets(2), reason: 'дата у каждой заметки');

    await t.tap(find.byIcon(AppIcons.search));
    await t.pumpAndSettle();
    await t.enterText(find.byKey(const ValueKey('notes_search')), 'валик');
    await t.pumpAndSettle();
    expect(find.text('Ремонт'), findsOneWidget);
    expect(find.text('Отпуск'), findsNothing);

    await t.enterText(find.byKey(const ValueKey('notes_search')), 'такого нет');
    await t.pumpAndSettle();
    expect(find.text('Нет результатов'), findsOneWidget);

    await t.tap(find.byIcon(AppIcons.close));
    await t.pumpAndSettle();
    expect(find.text('Отпуск'), findsOneWidget);
    await finish(t);
  });
}

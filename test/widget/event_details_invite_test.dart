// Встреча в календаре (01.12.2026, замечания владельца по приглашению):
// участники свёрнуты, файлы встречи, описание с оформлением, ответ, данный
// из письма, и три кнопки ответа в ряд.

import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/calendar_event_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/calendar/screens/event_details_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.accounts).insert(AccountsCompanion.insert(
      id: 'a1',
      type: AccountType.activesync.index,
      email: 'me@corp.example',
      displayName: 'Я',
      username: 'me',
      createdAt: DateTime(2026)));
  final start = DateTime.now().add(const Duration(days: 1));
  await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
        id: 'eas_1',
        accountId: 'a1',
        title: 'Изменение МВЗ в ОС',
        startTime: start,
        endTime: start.add(const Duration(hours: 1)),
        organizerEmail: const Value('boss@corp.example'),
        attendeesJson: Value(jsonEncode([
          {'email': 'me@corp.example', 'displayName': 'Я', 'isRequired': true},
          for (var i = 0; i < 12; i++) {'email': 'p$i@corp.example', 'displayName': 'Участник $i', 'isRequired': true},
        ])),
        description: const Value('Прошу принять участие'),
        descriptionHtml: const Value('<p>Прошу <b>принять участие</b></p><a href="https://meet.example/j">Присоединиться</a>'),
        attachmentsJson: Value(EventFile.encode(const [EventFile(id: 'ref-1', name: 'ОС с МВЗ.xlsx', size: 52000)])),
        createdAt: DateTime(2026),
      ));
  return db;
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  testWidgets('участники свёрнуты, файлы, описание с оформлением, ответ из письма, кнопки в ряд', (tester) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    // Ответ дан из письма — экран встречи его знает.
    SharedPreferences.setMockInitialValues({'evt_resp:a1:eas_1': 'accept'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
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
        home: const EventDetailsScreen(eventId: 'eas_1', accountId: 'a1'),
      ),
    ));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);

    // Участники: организатор и четверо, остальные — по кнопке.
    expect(find.text('Участник 2'), findsOneWidget);
    expect(find.text('Участник 10'), findsNothing);
    final toggle = find.byKey(const ValueKey('event_people_toggle'));
    expect(toggle, findsOneWidget);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pump();
    expect(find.text('Участник 10'), findsOneWidget);

    // Файл встречи и описание с оформлением — ниже, после участников.
    final scroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(find.byKey(const ValueKey('event_file_ОС с МВЗ.xlsx')), 300, scrollable: scroll);
    expect(find.byKey(const ValueKey('event_file_ОС с МВЗ.xlsx')), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('Присоединиться', findRichText: true), 300, scrollable: scroll);
    expect(find.textContaining('Присоединиться', findRichText: true), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Принять'), -300, scrollable: scroll);

    // Ответ, данный из письма, и три кнопки в одном ряду.
    expect(find.text('Вы приняли приглашение'), findsOneWidget);
    final accept = tester.getCenter(find.text('Принять'));
    final decline = tester.getCenter(find.text('Отклонить'));
    expect((accept.dy - decline.dy).abs(), lessThan(2), reason: 'кнопки в одном ряду');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });
}

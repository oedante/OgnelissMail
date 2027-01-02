// «Мой день» строится на настоящей базе (в памяти): обзор (по умолчанию с
// 02.01.2027, «Малахит»), доска и шкала, письмо без грифа, «Позже», задача на сегодня, просроченная задача
// (решение владельца 09.11.2026: «Просрочено» на доске, долгое нажатие). Версия 1.5.0 падала здесь на любом
// письме без грифа (подпись письма вызывала саму себя) — этот тест ловит
// такие ошибки до выдачи сборки.
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/calendar/widgets/event_tile.dart';
import 'package:ogneliss/features/my_day/my_day_screen.dart';
import 'package:ogneliss/features/my_day/weather_view.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart' show TaskRoundCheck;
import 'package:ogneliss/features/tasks/widgets/task_tile.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/later_service.dart';
import 'package:ogneliss/services/weather/weather_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _laterSubject = 'Квартальный отчёт по ремонтам';
const _taskTitle = 'Согласовать график ТОиР';
const _overdueTitle = 'Узнать у коллеги про акт';

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final now = DateTime.now();
  await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: 7,
        email: 'me@example.com',
        displayName: 'Я',
        username: 'me',
        createdAt: DateTime(2026),
      ));
  await db.into(db.folders).insert(FoldersCompanion.insert(
        id: 'inbox',
        accountId: 'a1',
        displayName: 'Входящие',
        type: Value(FolderType.inbox.index),
      ));
  // Письмо без грифа (sensitivity = null), вернувшееся из «Позже».
  await db.into(db.emails).insert(EmailsCompanion.insert(
        id: 'm1',
        accountId: 'a1',
        folderId: 'inbox',
        fromEmail: 'boss@example.com',
        toRecipients: '[]',
        subject: _laterSubject,
        receivedAt: now.subtract(const Duration(hours: 2)),
        laterState: const Value(LaterState.returned),
        remindAt: Value(now.subtract(const Duration(minutes: 5))),
      ));
  // Непрочитанное без грифа — для счётчика и «почты за сегодня».
  await db.into(db.emails).insert(EmailsCompanion.insert(
        id: 'm2',
        accountId: 'a1',
        folderId: 'inbox',
        fromEmail: 'colleague@example.com',
        toRecipients: '[]',
        subject: 'Без грифа',
        receivedAt: now.subtract(const Duration(minutes: 30)),
      ));
  await db.into(db.tasks).insert(TasksCompanion.insert(
        id: 't1',
        accountId: 'a1',
        title: _taskTitle,
        createdAt: now,
        dueDate: Value(DateTime(now.year, now.month, now.day, 23, 0)),
      ));
  // Несделанная со вчера — в «Просрочено».
  await db.into(db.tasks).insert(TasksCompanion.insert(
        id: 't2',
        accountId: 'a1',
        title: _overdueTitle,
        createdAt: now,
        dueDate: Value(DateTime(now.year, now.month, now.day).subtract(const Duration(days: 1))),
      ));
  return db;
}

Future<void> _pumpScreen(WidgetTester tester, AppDatabase db, SharedPreferences prefs,
    {List<Override> extra = const []}) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      ...extra,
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
      home: const MyDayScreen(),
    ),
  ));
  // Запросы к базе идут настоящим временем: даём им завершиться.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await tester.pump(const Duration(milliseconds: 100));
    if (find.textContaining(_taskTitle, findRichText: true).evaluate().isNotEmpty) break;
  }
}

Future<void> _tearDown(WidgetTester tester, AppDatabase db) async {
  // Убрать экран (таймер «сейчас», потоки базы) и закрыть базу.
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 2));
  await tester.runAsync(db.close);
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  testWidgets('обзор по умолчанию: письмо из «Позже», задача на сегодня и просроченная; погода выключена — без неё', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;

    await _pumpScreen(tester, db, prefs);

    expect(tester.takeException(), isNull);
    expect(find.byType(TaskTile, skipOffstage: false), findsNWidgets(2));
    expect(find.textContaining(_overdueTitle, findRichText: true), findsOneWidget);
    expect(find.text('Всё на сегодня'), findsOneWidget);
    expect(find.byKey(const ValueKey('weather_temp')), findsNothing);
    expect(find.byType(WeatherCard), findsNothing);
    await tester.scrollUntilVisible(find.textContaining(_laterSubject, findRichText: true), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Письма и поручения', findRichText: true), findsOneWidget);

    await _tearDown(tester, db);
  });

  testWidgets('обзор: ближайшая встреча сверху и в расписании, прошедшая — с галочкой', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    Future<void> event(String id, String title, DateTime from, DateTime to) =>
        db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
            id: id, accountId: 'a1', title: title, startTime: from, endTime: to, createdAt: now));
    // В любое время суток: одна идёт сейчас, другая — завтра.
    await tester.runAsync(() async {
      await event('e1', 'Обзор проекта', today, today.add(const Duration(hours: 23, minutes: 59)));
      await event('e2', 'Завтрашняя встреча', DateTime(now.year, now.month, now.day + 1, 10), DateTime(now.year, now.month, now.day + 1, 11));
    });

    await _pumpScreen(tester, db, prefs);

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('my_day_next_label')), findsOneWidget);
    expect(find.text('Обзор проекта'), findsWidgets);
    expect(find.text('Завтрашняя встреча', skipOffstage: false), findsNothing);

    // Другой день: своё расписание, задачи и просроченное сегодняшнего — не его.
    await tester.tap(find.byTooltip('Следующий день'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    expect(find.text('Завтрашняя встреча', skipOffstage: false), findsWidgets);
    expect(find.text('Обзор проекта', skipOffstage: false), findsNothing);
    expect(find.textContaining(_overdueTitle, findRichText: true, skipOffstage: false), findsNothing);

    // «Сегодня» — назад.
    await tester.tap(find.text('Сегодня'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Обзор проекта', skipOffstage: false), findsWidgets);
    expect(find.byType(EventTile, skipOffstage: false), findsWidgets);

    await _tearDown(tester, db);
  });

  testWidgets('прошедший день со встречами — «больше нет», а не «встреч нет»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    final now = DateTime.now();
    DateTime yesterday(int h) => DateTime(now.year, now.month, now.day - 1, h);
    await tester.runAsync(() => db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
        id: 'e1', accountId: 'a1', title: 'Вчерашняя', startTime: yesterday(10), endTime: yesterday(11), createdAt: now)));
    await _pumpScreen(tester, db, prefs);
    await tester.tap(find.byTooltip('Предыдущий день'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Вчерашняя', skipOffstage: false), findsOneWidget);
    expect(find.text('Больше встреч нет'), findsOneWidget);
    expect(find.text('Встреч нет'), findsNothing);
    await _tearDown(tester, db);
  });

  testWidgets('потянуть вниз — и погода перечитывается', (tester) async {
    SharedPreferences.setMockInitialValues({
      'weather_on': true,
      'weather_place_v1': '{"name":"Казань","region":"","lat":55.8,"lon":49.11,"tz":"Europe/Moscow"}',
    });
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    var asked = 0;
    await _pumpScreen(tester, db, prefs, extra: [
      weatherApprovedProvider.overrideWithValue(true),
      weatherForProvider.overrideWith((ref, key) async {
        asked++;
        return WeatherForecast(
            now: WeatherPoint(at: DateTime.now(), temp: asked.toDouble(), kind: WeatherKind.cloudy, symbol: 'cloudy'),
            min: 0,
            max: 9);
      }),
    ]);
    await tester.pump(const Duration(milliseconds: 300));
    expect(asked, 1);
    expect(find.text('+1°'), findsOneWidget);
    await tester.fling(find.byType(Scrollable).first, const Offset(0, 400), 1200);
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(asked, 2);
    expect(find.text('+2°'), findsOneWidget);
    await _tearDown(tester, db);
  });

  testWidgets('обзор: задачу можно выполнить и вернуть', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    await _pumpScreen(tester, db, prefs);

    Future<int> status() async => (await tester.runAsync(
        () async => (await (db.select(db.tasks)..where((t) => t.id.equals('t1'))).getSingle()).status))!;
    Future<void> tick() async {
      final tile = find.ancestor(of: find.textContaining(_taskTitle, findRichText: true), matching: find.byType(TaskTile));
      await tester.ensureVisible(tile.first);
      await tester.pump();
      await tester.tap(find.descendant(of: tile.first, matching: find.byType(TaskRoundCheck)));
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    expect(await status(), 0);
    await tick();
    expect(await status(), 2);
    expect(find.textContaining(_taskTitle, findRichText: true, skipOffstage: false), findsWidgets,
        reason: 'сделанная сегодня — остаётся в списке, зачёркнутой');
    await tick();
    expect(await status(), 0);
    expect(tester.takeException(), isNull);

    await _tearDown(tester, db);
  });

  testWidgets('вид меняется из меню «Вид» и запоминается', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    await _pumpScreen(tester, db, prefs);
    await tester.tap(find.byTooltip('Вид «Моего дня»'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text('Доска'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(prefs.getString('myday_view_v2'), 'board');
    expect(find.text('Просрочено'), findsOneWidget);
    await _tearDown(tester, db);
  });

  testWidgets('доска: «Позже», задача на сегодня, «Просрочено»', (tester) async {
    SharedPreferences.setMockInitialValues({'myday_view_v2': 'board'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;

    await _pumpScreen(tester, db, prefs);

    expect(tester.takeException(), isNull);
    expect(find.byType(MyDayScreen), findsOneWidget);
    expect(find.textContaining(_taskTitle, findRichText: true), findsWidgets);
    expect(find.textContaining(_laterSubject, findRichText: true), findsWidgets);
    expect(find.text('Просрочено'), findsOneWidget);
    expect(find.textContaining(_overdueTitle, findRichText: true), findsOneWidget);
    expect(find.text('Всё на сегодня'), findsOneWidget);

    await _tearDown(tester, db);
  });

  testWidgets('подсказка доски — в первый день, пока задачу не передвинули', (tester) async {
    final now = DateTime.now();
    for (final (seen, shown) in [
      (null, true),
      ('${now.year}-${now.month}-${now.day}', true),
      ('2026-1-1', false),
      ('moved', false),
    ]) {
      SharedPreferences.setMockInitialValues({'myday_view_v2': 'board', 'my_day_board_hint_day': ?seen});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _pumpScreen(tester, db, prefs);
      expect(find.textContaining('Прошедшие встречи уходят', findRichText: true), shown ? findsOneWidget : findsNothing,
          reason: '$seen');
      if (seen == null) expect(prefs.getString('my_day_board_hint_day'), isNotNull);
      await _tearDown(tester, db);
    }
  });

  testWidgets('долгое нажатие на задачу — карточка: сегодня, завтра, выполнено', (tester) async {
    SharedPreferences.setMockInitialValues({'myday_view_v2': 'board'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;

    await _pumpScreen(tester, db, prefs);
    await tester.longPress(find.textContaining(_overdueTitle, findRichText: true));
    await tester.pump(const Duration(milliseconds: 400));

    expect(tester.takeException(), isNull);
    expect(find.text('Выполнено'), findsWidgets);
    expect(find.text('Сегодня'), findsWidgets);
    expect(find.text('Завтра'), findsWidgets);

    await tester.tapAt(const Offset(5, 5)); // закрыть карточку
    await tester.pump(const Duration(milliseconds: 400));
    await _tearDown(tester, db);
  });

  // Ключ — прежний: выбранная до обновления шкала остаётся шкалой.
  testWidgets('шкала: задача со временем — на шкале, просроченная — в лотке', (tester) async {
    SharedPreferences.setMockInitialValues({'myday_view': 'timeline'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;

    await _pumpScreen(tester, db, prefs);

    expect(tester.takeException(), isNull);
    expect(find.textContaining('Без времени', findRichText: true), findsOneWidget);
    expect(find.textContaining(_taskTitle, findRichText: true), findsWidgets);
    expect(find.textContaining(_overdueTitle, findRichText: true), findsOneWidget);

    await _tearDown(tester, db);
  });

  testWidgets('без ящиков — пустой день без ошибок', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await _pumpScreen(tester, db, prefs);

    expect(tester.takeException(), isNull);
    expect(find.byType(MyDayScreen), findsOneWidget);

    await _tearDown(tester, db);
  });
}

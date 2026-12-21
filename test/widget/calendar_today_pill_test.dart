// Кнопка «Сегодня» в календаре (21.12.2026, просьба владельца:
// «пользователи не всегда понимают, куда перелистнули»): всплывает, когда
// сегодняшнего дня нет на экране, со стрелкой в его сторону; нажатие —
// обратно к сегодня.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/calendar/screens/calendar_screen.dart';
import 'package:ogneliss/features/calendar/widgets/month_grid_view.dart';
import 'package:ogneliss/features/calendar/widgets/today_pill.dart';
import 'package:ogneliss/features/settings/providers/module_settings_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _monthTitle(DateTime d) {
  final s = DateFormat('LLLL yyyy', 'ru').format(d);
  return s[0].toUpperCase() + s.substring(1);
}

Finder _cell(DateTime d) => find.byKey(ValueKey('month_day_${d.year}_${d.month}_${d.day}'));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Кнопка видна и нажимается.
bool _pillShown(WidgetTester tester) {
  final pill = tester.widget<CalendarTodayPill>(find.byType(CalendarTodayPill));
  return pill.direction != 0;
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  group('todayDirection', () {
    final today = DateTime(2026, 12, 21, 15, 30);
    final agendaFrom = DateTime(2026, 12, 21);

    int dir(CalendarDefaultView view, DateTime anchor, {int days = 1, DateTime? from, bool scrolled = false}) =>
        todayDirection(
          view: view,
          today: today,
          anchor: anchor,
          days: days,
          agendaFrom: from ?? agendaFrom,
          agendaScrolled: scrolled,
        );

    test('день: сегодня, вчера, завтра', () {
      expect(dir(CalendarDefaultView.day, DateTime(2026, 12, 21)), 0);
      expect(dir(CalendarDefaultView.day, DateTime(2026, 12, 22)), -1, reason: 'листали вперёд — сегодня раньше');
      expect(dir(CalendarDefaultView.day, DateTime(2026, 12, 20)), 1);
    });

    test('неделя и три дня: сегодня внутри страницы или нет', () {
      expect(dir(CalendarDefaultView.week, DateTime(2026, 12, 21), days: 7), 0);
      expect(dir(CalendarDefaultView.week, DateTime(2026, 12, 15), days: 7), 0, reason: '15–21: сегодня последний день');
      expect(dir(CalendarDefaultView.week, DateTime(2026, 12, 14), days: 7), 1, reason: '14–20: сегодня — следующая неделя');
      expect(dir(CalendarDefaultView.week, DateTime(2026, 12, 28), days: 7), -1);
      expect(dir(CalendarDefaultView.threeDay, DateTime(2026, 12, 19), days: 3), 0);
      expect(dir(CalendarDefaultView.threeDay, DateTime(2026, 12, 18), days: 3), 1);
    });

    test('месяц: этот, следующий, прошлый (и через год)', () {
      expect(dir(CalendarDefaultView.month, DateTime(2026, 12, 1)), 0);
      expect(dir(CalendarDefaultView.month, DateTime(2027, 1, 1)), -1);
      expect(dir(CalendarDefaultView.month, DateTime(2026, 11, 1)), 1);
      expect(dir(CalendarDefaultView.month, DateTime(2025, 12, 1)), 1);
    });

    test('расписание: с сегодня, прокрутили, подгрузили прошлое, выбрали дату', () {
      expect(dir(CalendarDefaultView.agenda, today), 0);
      expect(dir(CalendarDefaultView.agenda, today, scrolled: true), -1, reason: 'сегодня — выше');
      expect(dir(CalendarDefaultView.agenda, today, from: DateTime(2026, 11, 21)), 1, reason: 'сегодня — ниже');
      expect(dir(CalendarDefaultView.agenda, today, from: DateTime(2027, 1, 10)), -1);
    });
  });

  testWidgets('кнопка скрыта — не нажимается; видна — нажатие вызывает переход', (tester) async {
    var taps = 0;
    Widget app(int direction) => MaterialApp(
          home: Scaffold(
            body: Center(
              child: CalendarTodayPill(direction: direction, label: 'Сегодня', onTap: () => taps++),
            ),
          ),
        );
    await tester.pumpWidget(app(0));
    await tester.pumpAndSettle();
    expect(tester.widget<IgnorePointer>(
            find.ancestor(of: find.byKey(const ValueKey('calendar_today_pill')), matching: find.byType(IgnorePointer)).first)
        .ignoring, isTrue);
    await tester.pumpWidget(app(1));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сегодня'));
    expect(taps, 1);
  });

  testWidgets('месяц: перелистнули — «Сегодня» всплывает и возвращает к текущему месяцу', (tester) async {
    tester.view.physicalSize = const Size(1080, 2200);
    tester.view.devicePixelRatio = 2.7;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({'mod_calendar_view': CalendarDefaultView.month.index});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());

    await tester.pumpWidget(ProviderScope(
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
        home: const CalendarScreen(),
      ),
    ));
    await _settle(tester);

    final now = DateTime.now();
    final month = DateTime(now.year, now.month, 1);
    final next = DateTime(now.year, now.month + 1, 1);
    expect(_pillShown(tester), isFalse, reason: 'на экране текущий месяц');

    // Последняя ячейка шести недель — всегда следующий месяц.
    final start = MonthGridView.gridStart(month, 1);
    await tester.tap(_cell(DateTime(start.year, start.month, start.day + 41)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _settle(tester);
    expect(find.text(_monthTitle(next)), findsWidgets);
    expect(_pillShown(tester), isTrue, reason: 'перелистнули на следующий месяц');
    expect(tester.widget<CalendarTodayPill>(find.byType(CalendarTodayPill)).direction, -1,
        reason: 'сегодня — в прошлом месяце, стрелка назад');

    await tester.tap(find.byKey(const ValueKey('calendar_today_pill')));
    await tester.pump(const Duration(milliseconds: 400));
    await _settle(tester);
    expect(tester.takeException(), isNull);
    expect(find.text(_monthTitle(month)), findsWidgets, reason: 'обратно к текущему месяцу');
    expect(_pillShown(tester), isFalse);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(db.close);
  });
}

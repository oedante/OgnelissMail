// Календарь, вид «Месяц» (замечание владельца 29.11.2026: «в раскладке по
// месяцам нельзя нажать на предыдущий месяц или следующий — только на дни
// текущего»): нажатие на день соседнего месяца по краю сетки листает к его
// месяцу, и этот день остаётся выбранным (его расписание внизу).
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
import 'package:ogneliss/features/settings/providers/module_settings_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/ui/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _monthTitle(DateTime d) {
  final s = DateFormat('LLLL yyyy', 'ru').format(d);
  return s[0].toUpperCase() + s.substring(1);
}

String _dayTitle(DateTime d) => DateFormat('EEEE, d MMMM', 'ru').format(d);

/// Ячейка дня в видимой сетке месяца.
Finder _cell(DateTime d) => find.byKey(ValueKey('month_day_${d.year}_${d.month}_${d.day}'));

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  test('monthShift: прошлый, этот, следующий месяц (и через год)', () {
    final nov = DateTime(2026, 11, 1);
    expect(MonthGridView.monthShift(nov, DateTime(2026, 10, 27)), -1);
    expect(MonthGridView.monthShift(nov, DateTime(2026, 11, 30)), 0);
    expect(MonthGridView.monthShift(nov, DateTime(2026, 12, 3)), 1);
    expect(MonthGridView.monthShift(DateTime(2026, 12, 1), DateTime(2027, 1, 2)), 1);
    expect(MonthGridView.monthShift(DateTime(2027, 1, 1), DateTime(2026, 12, 28)), -1);
  });

  testWidgets('день соседнего месяца — переход к его месяцу, день выбран', (tester) async {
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
    expect(find.text(_monthTitle(month)), findsWidgets);

    // Последняя ячейка шести недель — всегда следующий месяц.
    final start = MonthGridView.gridStart(month, 1);
    final last = DateTime(start.year, start.month, start.day + 41);
    expect(last.month, next.month);
    await tester.tap(_cell(last));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await _settle(tester);

    expect(tester.takeException(), isNull);
    expect(find.text(_monthTitle(next)), findsWidgets, reason: 'перелистнулось на следующий месяц');
    expect(find.byWidgetPredicate((w) => w is SettingsSectionTitle && w.text == _dayTitle(last)), findsOneWidget,
        reason: 'выбран нажатый день, а не 1-е');

    // В сетке следующего месяца — день текущего (если неделя начинается не с
    // 1-го): назад к текущему месяцу, день выбран.
    // В январе 2027 таких дней нет (1 февраля — понедельник): остаёмся в следующем.
    var shown = next;
    final nextStart = MonthGridView.gridStart(next, 1);
    if (nextStart.month != next.month) {
      await tester.tap(_cell(nextStart));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await _settle(tester);
      expect(find.text(_monthTitle(month)), findsWidgets, reason: 'назад к прошлому месяцу');
      expect(find.byWidgetPredicate((w) => w is SettingsSectionTitle && w.text == _dayTitle(nextStart)),
          findsOneWidget);
      shown = month;
    }

    // Нажатие на день своего месяца — как прежде: месяц не меняется.
    final inMonth = DateTime(shown.year, shown.month, 15);
    await tester.tap(_cell(inMonth));
    await tester.pump(const Duration(milliseconds: 400));
    await _settle(tester);
    expect(find.text(_monthTitle(shown)), findsWidgets);
    expect(find.byWidgetPredicate((w) => w is SettingsSectionTitle && w.text == _dayTitle(inMonth)),
        findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(db.close);
  });
}

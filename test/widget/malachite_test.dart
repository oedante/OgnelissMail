// «Малахит» — основной вид (02.01.2027, docs/design/MALACHITE.md): неделя над
// повесткой, быстрые фильтры, выбранная строка, карточки второго слоя.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/appearance.dart';
import 'package:ogneliss/core/utils/clock_format.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/features/calendar/widgets/event_tile.dart';
import 'package:ogneliss/features/calendar/widgets/week_strip.dart';
import 'package:ogneliss/widgets/common/work_surface.dart';
import 'package:ogneliss/widgets/ui/filter_pills.dart';

const _look = Appearance(preset: ThemePreset.malachite);

Future<void> _pump(WidgetTester t, Widget child, {ThemeData? theme, double scale = 1, Size size = const Size(412, 884)}) => t.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.lightTheme(1.0, appearance: _look),
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: MediaQuery(
        data: MediaQueryData(size: size, textScaler: TextScaler.linear(scale)),
        child: Scaffold(body: child),
      ),
    ));

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  group('неделя над повесткой', () {
    Widget strip(DateTime selected, ValueChanged<DateTime> onPick, {int first = 1, Set<int> busy = const {}}) =>
        WeekStrip(
          selected: selected,
          now: DateTime(2027, 1, 13),
          weekStartDay: first,
          locale: 'ru',
          onPick: onPick,
          withBusyDays: (_, build) => build(busy),
        );
    Color fill(WidgetTester t, int day) => t
        .widget<Material>(
            find.ancestor(of: find.byKey(ValueKey('week_day_$day')), matching: find.byType(Material)).first)
        .color!;

    testWidgets('семь дней с первого дня недели, нажатие выбирает день', (t) async {
      final picked = <DateTime>[];
      await _pump(t, strip(DateTime(2027, 1, 14), picked.add));
      for (var d = 11; d <= 17; d++) {
        expect(find.byKey(ValueKey('week_day_$d')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('week_day_10')), findsNothing);
      await t.tap(find.byKey(const ValueKey('week_day_16')));
      expect(picked, [DateTime(2027, 1, 16)]);
      final scheme = Theme.of(t.element(find.byType(WeekStrip))).colorScheme;
      expect(fill(t, 14), scheme.primary);
      expect(fill(t, 13), Colors.transparent, reason: 'сегодня — только цветом числа');

      await _pump(t, strip(DateTime(2027, 1, 14), picked.add, first: 7));
      expect(find.byKey(const ValueKey('week_day_10')), findsOneWidget);
      expect(find.byKey(const ValueKey('week_day_17')), findsNothing);
    });

    testWidgets('другой день — своя неделя, и через перевод часов', (t) async {
      await _pump(t, strip(DateTime(2027, 1, 14), (_) {}));
      await _pump(t, strip(DateTime(2027, 1, 20), (_) {}));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('week_day_18')).hitTestable(), findsOneWidget);
      await _pump(t, strip(DateTime(2027, 4, 1), (_) {}));
      await t.pumpAndSettle();
      for (final d in [29, 30, 31, 1, 2, 3, 4]) {
        expect(find.byKey(ValueKey('week_day_$d')).hitTestable(), findsOneWidget, reason: '$d');
      }
    });

    testWidgets('листание вбок выбранный день не меняет', (t) async {
      final picked = <DateTime>[];
      await _pump(t, strip(DateTime(2027, 1, 14), picked.add));
      await t.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('week_day_18')).hitTestable(), findsOneWidget);
      expect(picked, isEmpty);
    });

    testWidgets('диктор: день словами; крупный шрифт помещается', (t) async {
      final h = t.ensureSemantics();
      await _pump(t, strip(DateTime(2027, 1, 14), (_) {}), scale: 2);
      expect(find.bySemanticsLabel('четверг, 14 января'), findsOneWidget);
      expect(t.takeException(), isNull);
      h.dispose();
    });
  });

  testWidgets('повестка: время по телефону 12/24 ч целиком, полосы — друг под другом', (t) async {
    addTearDown(() => ClockFormat.phone = null);
    final at = DateTime(2027, 1, 13);
    CalendarEvent event(int hour) => CalendarEvent(
          id: '$hour',
          accountId: 'a',
          title: 'Встреча',
          startTime: at.add(Duration(hours: hour)),
          endTime: at.add(Duration(hours: hour, minutes: 30)),
          createdAt: at,
          isAllDay: false,
          recurrence: 0,
          priority: 1,
          showAs: 2,
          isPrivate: false,
          isCancelled: false,
          isLocallyModified: false,
        );
    for (final twentyFour in [true, false]) {
      for (final scale in [1.0, 1.6]) {
        ClockFormat.phone = twentyFour;
        await _pump(
            t,
            ListView(children: [
              for (final h in [9, 22])
                EventTile(event: event(h), day: at, color: Colors.blue, isRussian: true, now: at, onTap: () {}),
            ]),
            scale: scale);
        expect(t.takeException(), isNull);
        final hm = ClockFormat.time('ru');
        final bars = <double>{};
        for (final h in [9, 22]) {
          final time = find.text(hm.format(at.add(Duration(hours: h))));
          final bar = find.descendant(
              of: find.ancestor(of: time, matching: find.byType(EventTile)),
              matching: find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 4));
          final box = t.renderObject<RenderParagraph>(find.descendant(of: time, matching: find.byType(RichText)));
          expect(box.size.width, greaterThanOrEqualTo(box.getMaxIntrinsicWidth(double.infinity)),
              reason: '24 ч: $twentyFour, шрифт $scale, $h ч');
          expect(t.getTopRight(time).dx, lessThan(t.getTopLeft(bar).dx));
          bars.add(t.getTopLeft(bar).dx);
        }
        expect(bars, hasLength(1));
      }
    }
  });

  testWidgets('быстрые фильтры: выбранный — с галочкой и цвета темы', (t) async {
    final picked = <int>[];
    await _pump(
        t,
        FilterPills<int>(
          items: const [(value: 0, label: 'Все'), (value: 1, label: 'Непрочитанные')],
          selected: 0,
          onSelected: picked.add,
        ));
    expect(find.descendant(of: find.byKey(const ValueKey('pill_0')), matching: find.byIcon(AppIcons.check)), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('pill_1')), matching: find.byIcon(AppIcons.check)), findsNothing);
    await t.tap(find.text('Непрочитанные'));
    expect(picked, [1]);
    // Нажать можно по высоте 48, хотя нарисовано 36.
    await t.tapAt(t.getTopLeft(find.byKey(const ValueKey('pill_1'))) + const Offset(20, 2));
    expect(picked, [1, 1]);
  });

  testWidgets('выбранная строка: скруглённая заливка с полосой, место текста прежнее', (t) async {
    Widget row(bool on) => SelectedRow(
          selected: on,
          color: Colors.green,
          behind: Colors.white,
          child: const SizedBox(height: 60, child: Text('Письмо')),
        );
    await _pump(t, row(false));
    final at = t.getTopLeft(find.text('Письмо'));
    expect(find.byKey(const ValueKey('selected_row')), findsNothing);
    await _pump(t, row(true));
    expect(t.getTopLeft(find.text('Письмо')), at);
    expect(t.widget<Material>(find.byKey(const ValueKey('selected_row'))).color, Colors.green);
  });

  testWidgets('карточка на рабочей поверхности: в тёмной теме светлее её, в светлой — приглушена', (t) async {
    Future<(Color, Color)> fills(ThemeData theme) async {
      late Color card, page;
      await t.pumpWidget(const SizedBox());
      await _pump(
          t,
          WorkSurface(
            beside: true,
            child: Builder(builder: (c) {
              card = CanvasCard.fill(c);
              page = AppColors.listFill(c);
              return const SizedBox.expand();
            }),
          ),
          theme: theme,
          size: const Size(1200, 800));
      return (card, page);
    }

    final (darkCard, darkPage) = await fills(AppTheme.darkTheme(1.0, appearance: _look));
    expect(darkCard.computeLuminance(), greaterThan(darkPage.computeLuminance()));
    final (card, page) = await fills(AppTheme.lightTheme(1.0, appearance: _look));
    expect(card.computeLuminance(), lessThan(page.computeLuminance()));
  });
}

// Обзор всего интерфейса 01.01.2027 (docs/design/UI_REVIEW_2027-01-01.md):
// что нашлось на снимках экранов и исправлено.
import 'package:flutter/rendering.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/features/calendar/widgets/month_grid_view.dart';
import 'package:ogneliss/features/calendar/widgets/time_grid_view.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/text_scale_cap.dart';
import 'package:ogneliss/widgets/ui/settings_group.dart';

Future<void> _pump(WidgetTester t, Widget home, {double scale = 1, Size size = const Size(393, 852)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.lightTheme(1.0),
    locale: const Locale('ru'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (c, child) =>
        MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
    home: home,
  ));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  group('BarTitle', () {
    RenderParagraph text(WidgetTester t, String s) => t.renderObject<RenderParagraph>(
        find.descendant(of: find.text(s), matching: find.byType(RichText)));
    Widget bar(String s, {int buttons = 1}) => Scaffold(
          appBar: AppBar(title: BarTitle(s), actions: [
            for (var i = 0; i < buttons; i++) IconButton(icon: const Icon(AppIcons.search), onPressed: () {}),
          ]),
        );

    testWidgets('короткое название — обычным размером', (t) async {
      await _pump(t, bar('Задачи'));
      final size = text(t, 'Задачи').text.style!.fontSize;
      expect(size, Theme.of(t.element(find.byType(AppBar))).appBarTheme.titleTextStyle?.fontSize ?? size);
    });

    testWidgets('длинное — мельче, но целиком', (t) async {
      // Буквы тестового шрифта — квадраты в полную ширину.
      const s = 'Создать встречу';
      await _pump(t, bar(s), size: const Size(380, 780));
      expect(text(t, s).didExceedMaxLines, isFalse);
      expect(text(t, s).text.style!.fontSize, inInclusiveRange(BarTitle.minSize, 21.9));
    });

    testWidgets('совсем длинное — не мельче 16, с многоточием', (t) async {
      final s = 'Очень длинное название ' * 4;
      await _pump(t, bar(s), size: const Size(360, 780));
      final p = t.renderObject<RenderParagraph>(
          find.descendant(of: find.byType(BarTitle), matching: find.byType(RichText)));
      expect(p.text.style!.fontSize, BarTitle.minSize);
      expect(p.didExceedMaxLines, isTrue);
    });
  });

  testWidgets('строки настроек со справкой: для диктора нет безымянных кнопок', (t) async {
    final h = t.ensureSemantics();
    await _pump(
        t,
        Scaffold(
          body: SettingsGroup(children: [
            SettingsItem(title: 'Пункт', hint: 'Подсказка', onTap: () {}),
            SettingsSwitchItem(title: 'Переключатель', hint: 'Подсказка', value: true, onChanged: (_) {}),
          ]),
        ));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    h.dispose();
  });

  testWidgets('кружок задачи читается как «Выполнено» с отметкой', (t) async {
    final h = t.ensureSemantics();
    await _pump(t, Scaffold(body: Center(child: TaskRoundCheck(value: true, onChanged: () {}, color: Colors.green))));
    final node = t.getSemantics(find.bySemanticsLabel('Выполнено'));
    expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    h.dispose();
  });

  final day = DateTime(2027, 1, 1);
  final short = CalendarEvent(
    id: 'c1',
    accountId: 'a1',
    title: 'Звонок поставщику',
    startTime: DateTime(2027, 1, 1, 15),
    endTime: DateTime(2027, 1, 1, 15, 30),
    createdAt: DateTime(2026),
    isAllDay: false,
    recurrence: 0,
    priority: 1,
    showAs: 2,
    isPrivate: false,
    isCancelled: false,
    isLocallyModified: false,
  );

  testWidgets('короткая встреча при крупном шрифте помещается в свою плашку', (t) async {
    await _pump(
        t,
        Scaffold(
          body: TimeGridView(
            start: day,
            days: 1,
            events: [short],
            accountColors: const {},
            isRussian: true,
            now: DateTime(2027, 1, 1, 12),
            onEventTap: (_) {},
            onSlotTap: (_) {},
            scrollOffset: ValueNotifier(0),
          ),
        ),
        scale: 1.3,
        size: const Size(320, 640));
    expect(t.takeException(), isNull);
  });

  testWidgets('месяц: день называет дату и число событий', (t) async {
    final h = t.ensureSemantics();
    DateTime? tapped;
    await _pump(
        t,
        Scaffold(
          body: MonthGridView(
            month: day,
            events: [short],
            accountColors: const {},
            isRussian: true,
            now: day,
            weekStartDay: 1,
            showWeekNumbers: false,
            selectedDay: null,
            onDaySelected: (d) => tapped = d,
          ),
        ));
    final cell = find.bySemanticsLabel(RegExp(r'^пятница, 1 янв\.?, 1$'));
    expect(cell, findsOneWidget);
    t.semantics.tap(find.semantics.byLabel(RegExp(r'^пятница, 1 янв\.?, 1$')));
    expect(tapped, day);
    h.dispose();
  });
}

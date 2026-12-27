// Плашки над лентой (26.12.2026): видна одна, самая важная, остальные — по
// «+N»; скрытые не нажимаются и не читаются с экрана.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/features/mail/widgets/feed_strips.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

void main() {
  final taps = <String>[];

  Widget strip(String text) => FeedStrip(
      icon: AppIcons.info, text: text, actionLabel: 'Кнопка $text', onAction: () => taps.add(text), onClose: () {});

  Future<void> pump(WidgetTester t, List<Widget> strips, {double width = 360, double scale = 1}) async {
    taps.clear();
    t.view.physicalSize = Size(width, 700);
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
      home: MediaQuery(
        data: MediaQueryData(size: Size(width, 700), textScaler: TextScaler.linear(scale)),
        child: Scaffold(
          body: Column(children: [
            FeedStrips(strips: strips),
            const Expanded(child: Text('ЛЕНТА')),
          ]),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  double feedTop(WidgetTester t) => t.getTopLeft(find.text('ЛЕНТА')).dy;

  testWidgets('Пустых плашек нет — лента сразу под шапкой', (t) async {
    await pump(t, const [SizedBox.shrink(), SizedBox.shrink()]);
    expect(feedTop(t), 0);
    expect(find.byKey(const ValueKey('feed_strips_more')), findsNothing);
  });

  testWidgets('Одна плашка — во всю ширину, без «+N»', (t) async {
    await pump(t, [const SizedBox.shrink(), strip('Б')]);
    expect(find.byKey(const ValueKey('feed_strips_more')), findsNothing);
    expect(t.getSize(find.byType(InkWell).first).width, 360 - 32);
    await t.tap(find.text('Кнопка Б'));
    expect(taps, ['Б']);
  });

  testWidgets('Три плашки: видна первая, «+2» раскрывает, «Свернуть» — обратно', (t) async {
    final handle = t.ensureSemantics();
    await pump(t, [const SizedBox.shrink(), strip('А'), strip('Б'), const SizedBox.shrink(), strip('В')]);
    final closed = feedTop(t);
    expect(closed, lessThan(80));
    expect(find.text('+2'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Кнопка А')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Кнопка Б')), findsNothing);
    await t.tap(find.text('Кнопка Б'), warnIfMissed: false);
    expect(taps, isNot(contains('Б')));

    await t.tap(find.text('+2'));
    await t.pumpAndSettle();
    expect(feedTop(t), greaterThan(closed + 100));
    expect(find.bySemanticsLabel(RegExp('Кнопка В')), findsOneWidget);
    await t.tap(find.text('Кнопка В'));
    expect(taps, contains('В'));

    await t.tap(find.text('Свернуть'));
    await t.pumpAndSettle();
    expect(feedTop(t), closed);
    handle.dispose();
  });

  testWidgets('Узкий экран и крупный шрифт — без переполнения', (t) async {
    await pump(t, [
      strip('Не удаётся войти в ящик user@corp.example'),
      strip('Автоответ включён · до 20 янв, 09:00'),
    ], width: 320, scale: 1.6);
    expect(t.takeException(), isNull);
    expect(find.text('+1'), findsOneWidget);
  });
}

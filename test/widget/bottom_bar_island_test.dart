// Нижняя панель «островом» (13.12.2026, просьба владельца — как в Telegram):
// скруглённая, с полями; поля прозрачные — экран уходит под панель, по краям
// острова видно ленту («то что за панелью видно по краям»), а списки
// прибавляют снизу высоту острова. Системная полоса под приложением — фон
// экрана. Во всю ширину — как раньше: линия сверху, полоса цвета панели.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/tokens.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/system_strip.dart';

Widget _bar({bool island = false}) => AppBottomBar(
      selectedIndex: 0,
      onSelected: (_) {},
      island: island,
      destinations: const [
        NavigationDestination(icon: Icon(Icons.mail), label: 'Почта'),
        NavigationDestination(icon: Icon(Icons.event), label: 'Календарь'),
      ],
      center: PanelAction(icon: Icons.edit, label: 'Написать', onPressed: () {}),
    );

Material _barMaterial(WidgetTester tester) => tester.widget<Material>(find
    .descendant(of: find.byType(AppBottomBar), matching: find.byType(Material))
    .first);

void main() {
  tearDown(() => SystemStrip.color.value = null);

  testWidgets('остров: поля, скругление; поля прозрачные, касание доходит до экрана', (tester) async {
    var behind = 0;
    double? listEnd;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme(1.0),
      home: Scaffold(
        extendBody: true,
        body: Builder(builder: (context) {
          listEnd = AppBottomBar.scrollEnd(context, 20);
          return GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: () => behind++, child: const SizedBox.expand());
        }),
        bottomNavigationBar: _bar(island: true),
      ),
    ));
    final material = _barMaterial(tester);
    expect(material.shape, isA<RoundedRectangleBorder>());
    expect(material.clipBehavior, Clip.antiAlias);
    final box = tester.getRect(find.byWidget(material));
    final screen = tester.getRect(find.byType(Scaffold));
    expect(box.left, AppBottomBar.islandMargin.left);
    expect(screen.right - box.right, AppBottomBar.islandMargin.right);
    expect(screen.bottom - box.bottom, AppBottomBar.islandMargin.bottom);
    expect(find.descendant(of: find.byType(AppBottomBar), matching: find.byType(ColoredBox)), findsNothing,
        reason: 'вокруг острова нет заливки — виден экран');
    // Касание в поле слева от острова — экрану под ним.
    await tester.tapAt(Offset(AppBottomBar.islandMargin.left / 2, box.center.dy));
    expect(behind, 1);
    // Список прокручивается выше острова: отступ — высота панели с полями.
    final barHeight = tester.getSize(find.byType(AppBottomBar)).height;
    expect(listEnd, barHeight + Space.s);
  });

  testWidgets('без острова отступ списка — прежний', (tester) async {
    double? listEnd;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          listEnd = AppBottomBar.scrollEnd(context, 96);
          return const SizedBox.expand();
        }),
        bottomNavigationBar: _bar(),
      ),
    ));
    expect(listEnd, 96);
  });

  testWidgets('во всю ширину — как раньше: от края до края, линия сверху', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme(1.0),
      home: Scaffold(body: const SizedBox.expand(), bottomNavigationBar: _bar()),
    ));
    final material = _barMaterial(tester);
    expect(material.shape, isA<Border>());
    final box = tester.getRect(find.byWidget(material));
    expect(box.left, 0);
    expect(box.bottom, tester.getRect(find.byType(Scaffold)).bottom);
  });

  testWidgets('полоса под приложением: цвет острова, пока экран виден', (tester) async {
    const page = Color(0xFF123456);
    final nav = GlobalKey<NavigatorState>();
    final show = ValueNotifier(true);
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: ValueListenableBuilder<bool>(
        valueListenable: show,
        builder: (_, on, _) => on ? const SystemStripColor(color: page, child: SizedBox()) : const SizedBox(),
      ),
    ));
    await tester.pump();
    expect(SystemStrip.color.value, page);

    // Экран закрыт другим (новое письмо, настройки) — полоса по теме.
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(SystemStrip.color.value, isNull);

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(SystemStrip.color.value, page);

    // Панель убрана (письмо внутри оболочки) — полоса по теме.
    show.value = false;
    await tester.pump();
    await tester.pump();
    expect(SystemStrip.color.value, isNull);
  });
}

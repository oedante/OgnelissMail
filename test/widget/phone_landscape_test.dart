// Телефон в альбомной ориентации (05.12.2026, владелец: «в альбомном режиме
// приложение переходит в режим десктопа и шапка съедает всё место»): узкий
// телефон лёжа — вид телефона: одна панель, нижняя навигация, письмо
// отдельным экраном. С 06.12.2026 телефон лёжа узнаётся по соотношению
// сторон (вопрос владельца: «может лучше использовать соотношение сторон, а
// не размер одной стороны?»), и широкий — лента слева, письмо справа во всю
// высоту, панели узкие («слева папки и меню, а справа только прокручивание
// письма»). Окно компьютера — по ширине, низкое — по высоте.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/widgets/common/adaptive_layout.dart';
import 'package:ogneliss/widgets/common/hide_on_scroll.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';

void main() {
  testWidgets('телефон лёжа — по соотношению сторон, при любом масштабе экрана', (tester) async {
    AppBottomBar.debugIgnoreDesktopPlatform = true;
    addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
    addTearDown(tester.view.reset);
    late bool phone;
    late bool low;
    Future<void> pump(Size size, double dpr) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = dpr;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          phone = AppBottomBar.inUse(c);
          low = Breakpoints.low(c);
          return const AdaptiveLayout(body: Text('ЛЕНТА'), detailBody: Text('ПИСЬМО'), showDetail: true);
        }),
      ));
    }

    // Телефон владельца 2400×1080 лёжа: обычный масштаб (914×411) и мелкий
    // (1129×508) — одинаково: лента и письмо рядом, окно низкое.
    for (final dpr in [2.625, 2.125, 1.75]) {
      await pump(const Size(2400, 1080), dpr);
      expect(low, isTrue, reason: 'лёжа, масштаб $dpr');
      expect(phone, isFalse, reason: 'шире разделения, масштаб $dpr');
      expect(find.text('ПИСЬМО'), findsOneWidget, reason: 'масштаб $dpr');
    }

    // Узкий телефон лёжа (16:9, 640×360) — вид телефона, одна панель.
    await pump(const Size(1920, 1080), 3);
    expect(low, isTrue);
    expect(phone, isTrue);
    expect(find.text('ПИСЬМО'), findsNothing);

    // Телефон стоя — вид телефона, окно не низкое.
    await pump(const Size(1080, 2400), 2.625);
    expect(phone, isTrue);
    expect(low, isFalse);
    expect(find.text('ПИСЬМО'), findsNothing);

    // Планшеты лёжа (4:3, 16:10) — не низкие: обычные панели.
    for (final size in [const Size(2388, 1668), const Size(2560, 1600)]) {
      await pump(size, 2);
      expect(phone, isFalse, reason: '$size');
      expect(low, isFalse, reason: '$size');
      expect(find.text('ПИСЬМО'), findsOneWidget);
    }
  });

  testWidgets('компьютер: развёрнутое окно 16:9 — не низкое, низкое — по высоте', (tester) async {
    addTearDown(tester.view.reset);
    late bool low;
    Future<void> pump(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(home: Builder(builder: (c) {
        low = Breakpoints.low(c);
        return const SizedBox();
      })));
    }

    await pump(const Size(1920, 1040));
    expect(low, isFalse, reason: 'тесты идут на Linux — окно компьютера');
    await pump(const Size(1280, 560));
    expect(low, isTrue);
  });

  testWidgets('низкое окно: шапка ленты — только над лентой, письмо — с самого верха', (tester) async {
    AppBottomBar.debugIgnoreDesktopPlatform = true;
    addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(2400, 1080);
    tester.view.devicePixelRatio = 2.125;
    // Строка состояния — отступ сверху.
    tester.view.padding = const FakeViewPadding(top: 51);
    double? listTopPadding;
    double? paneTopPadding;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: AdaptiveLayout(
          bodyHeader: AppBar(title: const Text('ВСЯ ПОЧТА')),
          body: Builder(builder: (c) {
            listTopPadding = MediaQuery.paddingOf(c).top;
            return const Text('ЛЕНТА');
          }),
          detailBody: Builder(builder: (c) {
            paneTopPadding = MediaQuery.paddingOf(c).top;
            return const Align(alignment: Alignment.topLeft, child: Text('ПИСЬМО'));
          }),
          showDetail: true,
        ),
      ),
    ));
    final bar = tester.getRect(find.byType(AppBar));
    final list = tester.getRect(find.text('ЛЕНТА'));
    final pane = tester.getTopLeft(find.text('ПИСЬМО'));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    // Шапка — над лентой, не через всё окно.
    expect(bar.left, 0);
    expect(bar.width, lessThan(screen.width / 2));
    expect(list.top, greaterThanOrEqualTo(bar.bottom));
    // Письмо — справа от ленты и с самого верха окна; строка состояния —
    // его отступ, а у ленты её уже учла шапка.
    expect(pane.dx, greaterThanOrEqualTo(bar.right));
    expect(pane.dy, 0);
    expect(paneTopPadding, greaterThan(20));
    expect(listTopPadding, 0);
  });

  testWidgets('низкое окно компьютера — по-прежнему две панели', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.physicalSize = const Size(1280, 420);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(const MaterialApp(
      home: AdaptiveLayout(body: Text('ЛЕНТА'), detailBody: Text('ПИСЬМО'), showDetail: true),
    ));
    expect(find.text('ПИСЬМО'), findsOneWidget);
  });

  testWidgets('прокрутка: вниз — спрятать панели, вверх и в начале — показать', (tester) async {
    await tester.pumpWidget(const SizedBox());
    final context = tester.element(find.byType(SizedBox));
    UserScrollNotification n(double pixels, ScrollDirection d, {Axis axis = Axis.vertical}) => UserScrollNotification(
          metrics: FixedScrollMetrics(
            minScrollExtent: 0,
            maxScrollExtent: 2000,
            pixels: pixels,
            viewportDimension: 300,
            axisDirection: axis == Axis.vertical ? AxisDirection.down : AxisDirection.right,
            devicePixelRatio: 1,
          ),
          context: context,
          direction: d,
        );
    expect(barsVisibleAfter(n(200, ScrollDirection.reverse)), isFalse);
    expect(barsVisibleAfter(n(200, ScrollDirection.forward)), isTrue);
    expect(barsVisibleAfter(n(200, ScrollDirection.idle)), isNull);
    expect(barsVisibleAfter(n(0, ScrollDirection.idle)), isTrue, reason: 'начало письма');
    expect(barsVisibleAfter(n(0, ScrollDirection.reverse)), isFalse, reason: 'прокрутка вниз от начала');
    expect(barsVisibleAfter(n(200, ScrollDirection.reverse, axis: Axis.horizontal)), isNull,
        reason: 'строка чипов вбок');
  });
}

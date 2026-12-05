// Телефон в альбомной ориентации (05.12.2026, владелец: «в альбомном режиме
// приложение переходит в режим десктопа и шапка съедает всё место»): по
// ширине (больше 600) телефон считался планшетом — лента и письмо вставали
// рядом. Теперь низкое окно телефона — вид телефона: одна панель, нижняя
// навигация, письмо отдельным экраном. Окно компьютера — по ширине, как было.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/widgets/common/adaptive_layout.dart';
import 'package:ogneliss/widgets/common/hide_on_scroll.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';

void main() {
  testWidgets('альбомный телефон — без двух панелей; планшет — с ними', (tester) async {
    AppBottomBar.debugIgnoreDesktopPlatform = true;
    addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
    addTearDown(tester.view.reset);
    late bool phone;
    Future<void> pump(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (c) {
          phone = AppBottomBar.inUse(c);
          return const AdaptiveLayout(body: Text('ЛЕНТА'), detailBody: Text('ПИСЬМО'), showDetail: true);
        }),
      ));
    }

    await pump(const Size(852, 393));
    expect(phone, isTrue, reason: 'альбомный телефон');
    expect(find.text('ЛЕНТА'), findsOneWidget);
    expect(find.text('ПИСЬМО'), findsNothing);

    await pump(const Size(393, 852));
    expect(phone, isTrue);
    expect(find.text('ПИСЬМО'), findsNothing);

    await pump(const Size(1194, 834));
    expect(phone, isFalse, reason: 'планшет');
    expect(find.text('ПИСЬМО'), findsOneWidget);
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

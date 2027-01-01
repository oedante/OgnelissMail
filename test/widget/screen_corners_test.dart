// Скруглённые углы экрана: кнопки у нижнего края не попадают под срез.
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/widgets/common/screen_corners.dart';

MediaQueryData _mq({double? radius, double keyboard = 0, double gesture = 0}) => MediaQueryData(
      size: const Size(412, 915),
      padding: EdgeInsets.only(bottom: math.max(0, gesture - keyboard)),
      viewPadding: EdgeInsets.only(bottom: gesture),
      viewInsets: EdgeInsets.only(bottom: keyboard),
      displayCornerRadii: radius == null ? null : BorderRadius.circular(radius),
    );

/// Точка внутри экрана с углами [r] (левый нижний угол).
bool _visible(double x, double fromBottom, double r) =>
    x >= r || fromBottom >= r || math.pow(r - x, 2) + math.pow(r - fromBottom, 2) <= r * r + 0.01;

void main() {
  test('угол не срезает то, что в 12 точках от края', () {
    for (final r in <double>[0, 10, 24, 36, 48, 60]) {
      for (final zoom in <double>[0.85, 1, 1.1]) {
        final up = ScreenCorners.bottom(_mq(radius: r), zoom);
        expect(_visible(12 * zoom, up + 4 * zoom, r), isTrue, reason: 'радиус $r, масштаб $zoom');
        expect(up, lessThanOrEqualTo(28), reason: 'лишняя полоса: радиус $r');
      }
    }
  });

  test('прямые углы, неизвестный радиус и клавиатура — без отступа', () {
    expect(ScreenCorners.bottom(_mq(radius: 0), 1), 0);
    expect(ScreenCorners.bottom(_mq(), 1), 0);
    expect(ScreenCorners.bottom(_mq(radius: 48, keyboard: 300), 1), 0);
    final mid = ScreenCorners.bottom(_mq(radius: 48, keyboard: 5), 1);
    expect(mid, inExclusiveRange(0, ScreenCorners.bottom(_mq(radius: 48), 1)), reason: 'уходит плавно');
  });

  testWidgets('отступ жестовой полосы не складывается со скруглением', (t) async {
    Future<double> gap(MediaQueryData mq) async {
      t.view.physicalSize = mq.size * t.view.devicePixelRatio;
      addTearDown(t.view.reset);
      await t.pumpWidget(Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: mq,
          child: SafeArea(
            top: false,
            minimum: EdgeInsets.only(bottom: ScreenCorners.bottom(mq, 1)),
            child: const SizedBox.expand(key: Key('body')),
          ),
        ),
      ));
      return mq.size.height - t.getBottomLeft(find.byKey(const Key('body'))).dy;
    }

    expect(await gap(_mq(radius: 48, gesture: 24)), 24);
    expect(await gap(_mq(radius: 48)), ScreenCorners.bottom(_mq(radius: 48), 1));
    expect(await gap(_mq(radius: 48, gesture: 24, keyboard: 300)), 0);
  });
}

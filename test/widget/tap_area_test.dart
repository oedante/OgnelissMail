// Область нажатия больше рисунка (27.12.2026): плашка тонкая, а попасть можно
// на 48 точек; край со стрелкой открывает меню, остальное — саму плашку.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/features/mail/widgets/mail_marks.dart';
import 'package:ogneliss/widgets/common/tap_area.dart';

void main() {
  testWidgets('нажатие рядом с рисунком — в ближайшую его точку', (t) async {
    final taps = <String>[];
    await t.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: TapArea(
            child: Material(
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                InkWell(onTap: () => taps.add('плашка'), child: const SizedBox(width: 100, height: 32)),
                InkWell(onTap: () => taps.add('меню'), child: const SizedBox(width: 40, height: 32)),
              ]),
            ),
          ),
        ),
      ),
    ));
    final area = t.getRect(find.byType(TapArea));
    expect(area.size, const Size(140, 48));
    await t.tapAt(area.topLeft + const Offset(20, 2));
    await t.tapAt(area.topRight + const Offset(-10, 2));
    await t.tapAt(area.bottomLeft + const Offset(20, -2));
    await t.tapAt(area.center);
    expect(taps, ['плашка', 'меню', 'плашка', 'плашка']);
    await t.tapAt(area.topLeft + const Offset(20, -4));
    expect(taps, hasLength(4), reason: 'мимо области — мимо');
  });

  testWidgets('крупный рисунок не меняется', (t) async {
    await t.pumpWidget(const MaterialApp(
      home: Center(child: TapArea(child: SizedBox(width: 60, height: 70))),
    ));
    expect(t.getSize(find.byType(TapArea)), const Size(60, 70));
  });

  test('состояния «На контроле» и «Позже» — разными рисунками', () {
    final icons = [for (final s in [1, 2, 3]) MailMarks.controlIcon(s), for (final s in [1, 2]) MailMarks.laterIcon(s)];
    expect(icons.toSet(), hasLength(icons.length));
    expect(MailMarks.laterIcon(1), AppIcons.watch_later);
  });
}

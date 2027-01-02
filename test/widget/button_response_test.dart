// Отклик кнопок (02.01.2027, просьба владельца по ролику с 42 приёмами: «на
// кнопки добавим microinteractions»): ход и итог — на самой кнопке, значки с
// двумя состояниями сменяются мягко, без анимаций — сразу.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/utils/motion.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart' show TaskRoundCheck;
import 'package:ogneliss/widgets/ui/motion_widgets.dart';

Widget _app(Widget child, {bool still = false}) => MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: Scaffold(body: Center(child: child)),
        ),
      ),
    );

void main() {
  tearDown(() => Motion.speed = MotionSpeed.standard);

  double shown(WidgetTester tester, String text) => tester
      .widget<AnimatedOpacity>(find.ancestor(of: find.text(text), matching: find.byType(AnimatedOpacity)).first)
      .opacity;

  testWidgets('«Скопировать»: в буфере текст, на кнопке галочка и «Скопировано», ширина та же, потом — как было',
      (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await tester.pumpWidget(_app(TickButton.text(
      icon: AppIcons.content_copy,
      label: 'Скопировать',
      done: 'Скопировано',
      onPressed: TickButton.copy(() => 'AA:BB'),
    )));
    final width = tester.getSize(find.byType(TickButton)).width;
    await tester.tap(find.byType(TickButton));
    await tester.pumpAndSettle();
    expect(copied, 'AA:BB');
    expect(find.byIcon(AppIcons.check), findsOneWidget);
    expect(find.byIcon(AppIcons.content_copy), findsNothing);
    expect((shown(tester, 'Скопировать'), shown(tester, 'Скопировано')), (0, 1));
    expect(tester.getSize(find.byType(TickButton)).width, width, reason: 'соседние кнопки не прыгают');

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byIcon(AppIcons.content_copy), findsOneWidget);
    expect(shown(tester, 'Скопировать'), 1);
  });

  testWidgets('работа: круг, второе нажатие не начинает её снова; не получилось — галочки нет', (tester) async {
    var starts = 0;
    var work = Completer<bool>();
    await tester.pumpWidget(_app(TickButton(
      icon: AppIcons.save_alt,
      label: 'Сохранить',
      onPressed: () {
        starts++;
        return work.future;
      },
    )));
    for (final ok in [true, false]) {
      work = Completer<bool>();
      starts = 0;
      await tester.tap(find.byType(TickButton));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(TickButton));
      expect(starts, 1);
      work.complete(ok);
      await tester.pumpAndSettle();
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byIcon(AppIcons.check), ok ? findsOneWidget : findsNothing, reason: 'получилось: $ok');
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('экран закрыли, пока кнопка работала или показывала итог, — без ошибок', (tester) async {
    final work = Completer<bool>();
    await tester.pumpWidget(_app(TickButton(icon: AppIcons.save_alt, label: 'Сохранить', onPressed: () => work.future)));
    await tester.tap(find.byType(TickButton));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    work.complete(true);
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(_app(TickButton(icon: AppIcons.save_alt, label: 'Сохранить', onPressed: () => true)));
    await tester.tap(find.byType(TickButton));
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('звёздочка наливается по нажатию, а при появлении строки стоит на месте', (tester) async {
    double fill() => tester.widget<Icon>(find.byIcon(AppIcons.star)).fill!;
    double scale() => tester.widget<Transform>(
        find.descendant(of: find.byType(FillIcon), matching: find.byType(Transform)).first).transform.getMaxScaleOnAxis();
    await tester.pumpWidget(_app(const FillIcon(AppIcons.star, on: true, color: Colors.amber)));
    expect(fill(), 1);
    expect(scale(), closeTo(1, 0.001));

    await tester.pumpWidget(_app(const FillIcon(AppIcons.star, on: false, color: Colors.amber)));
    await tester.pumpAndSettle();
    expect(fill(), 0);
    await tester.pumpWidget(_app(const FillIcon(AppIcons.star, on: true, color: Colors.amber)));
    await tester.pump(const Duration(milliseconds: 30));
    expect(fill(), allOf(greaterThan(0), lessThan(1)));
    expect(scale(), greaterThan(1.02));
    await tester.pumpAndSettle();
    expect(fill(), 1);
    expect(scale(), closeTo(1, 0.001));
  });

  testWidgets('стрелка «развернуть» поворачивается вверх', (tester) async {
    await tester.pumpWidget(_app(const TurnIcon(open: false)));
    await tester.pumpWidget(_app(const TurnIcon(open: true)));
    await tester.pump(const Duration(milliseconds: 60));
    final turns = tester.widget<RotationTransition>(find.descendant(of: find.byType(TurnIcon), matching: find.byType(RotationTransition))).turns;
    expect(turns.value, allOf(greaterThan(0), lessThan(0.5)));
    await tester.pumpAndSettle();
    expect(turns.value, 0.5);
  });

  testWidgets('задача: галочка прорисовывается и видна на заливке любой темы', (tester) async {
    for (final color in const [Color(0xFF1D4F91), Color(0xFF9DBDEB), Color(0xFFA2E8C7)]) {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(_app(TaskRoundCheck(value: false, onChanged: () {}, color: color)));
      expect(find.byIcon(AppIcons.check), findsNothing);
      await tester.pumpWidget(_app(TaskRoundCheck(value: true, onChanged: () {}, color: color)));
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.widget<DrawnTick>(find.byType(DrawnTick)).shown, allOf(greaterThan(0), lessThan(1)));
      await tester.pumpAndSettle();
      expect(tester.widget<DrawnTick>(find.byType(DrawnTick)).shown, 1);
      final tick = tester.widget<Icon>(find.byIcon(AppIcons.check)).color!;
      final (a, b) = (tick.computeLuminance() + 0.05, color.computeLuminance() + 0.05);
      expect(a > b ? a / b : b / a, greaterThan(4.5), reason: '$color');
    }
  });

  testWidgets('«Без анимаций»: всё меняется сразу', (tester) async {
    Motion.speed = MotionSpeed.off;
    Widget page(bool on) => _app(Column(children: [
          FillIcon(AppIcons.star, on: on),
          TurnIcon(open: on),
          SwapIcon(on ? AppIcons.close : AppIcons.search),
          TaskRoundCheck(value: on, onChanged: () {}, color: Colors.blue),
        ]));
    await tester.pumpWidget(page(false));
    await tester.pumpWidget(page(true));
    await tester.pump();
    expect(tester.widget<Icon>(find.byIcon(AppIcons.star)).fill, 1);
    expect(tester.widget<DrawnTick>(find.byType(DrawnTick)).shown, 1);
    expect(find.byIcon(AppIcons.search), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });
}

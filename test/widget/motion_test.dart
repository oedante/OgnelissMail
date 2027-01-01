// Единый стиль анимаций (docs/design/MOTION.md): скорость умножает все
// длительности, «Без анимаций» — сразу конечный вид, занятая кнопка не
// меняет размер, подсветка гаснет сама.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/utils/motion.dart';
import 'package:ogneliss/widgets/ui/app_dialog.dart';
import 'package:ogneliss/widgets/ui/motion_widgets.dart';

Widget _app(Widget child, {MotionSpeed speed = MotionSpeed.standard}) => MaterialApp(
      theme: AppTheme.withMotion(AppTheme.lightTheme(1.0), speed),
      home: Scaffold(body: Center(child: child)),
    );

void main() {
  tearDown(() => Motion.speed = MotionSpeed.standard);

  test('скорость умножает длительность', () {
    const full = Duration(milliseconds: 300);
    expect(Motion.time(300), full);
    Motion.speed = MotionSpeed.fast;
    expect(Motion.time(300), lessThan(full));
    Motion.speed = MotionSpeed.slow;
    expect(Motion.time(300), greaterThan(full));
    Motion.speed = MotionSpeed.off;
    expect(Motion.time(300), Duration.zero);
  });

  testWidgets('занятая кнопка: ни размер, ни место не меняются', (t) async {
    Widget row(bool busy) => _app(Row(mainAxisSize: MainAxisSize.min, children: [
          FilledButton(onPressed: busy ? null : () {}, child: BusyLabel(busy: busy, child: const Text('Сохранить'))),
          FilledButton.icon(
              onPressed: busy ? null : () {},
              icon: BusyIcon(busy: busy, icon: const Icon(AppIcons.send)),
              label: const Text('Отправить')),
        ]));
    await t.pumpWidget(row(false));
    final before = [for (final e in t.widgetList(find.bySubtype<FilledButton>())) t.getRect(find.byWidget(e))];
    await t.pumpWidget(row(true));
    for (var i = 0; i < 8; i++) {
      await t.pump(const Duration(milliseconds: 40));
      expect([for (final e in t.widgetList(find.bySubtype<FilledButton>())) t.getRect(find.byWidget(e))], before);
    }
    expect(find.byType(CircularProgressIndicator), findsNWidgets(2));
    expect(find.bySemanticsLabel('Сохранить'), findsOneWidget, reason: 'диктор читает подпись и во время работы');
  });

  testWidgets('нажатие: углы поджимаются, размер кнопки тот же', (t) async {
    await t.pumpWidget(_app(FilledButton(onPressed: () {}, child: const Text('Готово'))));
    final button = find.byType(FilledButton);
    Material material() => t.widget<Material>(find.descendant(of: button, matching: find.byType(Material)).first);
    final rect = t.getRect(button);
    final calm = material().shape;
    final g = await t.startGesture(t.getCenter(button));
    await t.pump(const Duration(milliseconds: 150));
    await t.pump(const Duration(milliseconds: 150));
    expect(material().shape, isNot(calm));
    expect(t.getRect(button), rect);
    await g.up();
    await t.pumpAndSettle();
    expect(material().shape, calm);
  });

  testWidgets('окно с вопросом идёт со скоростью анимаций', (t) async {
    late BuildContext context;
    await t.pumpWidget(_app(Builder(builder: (c) {
      context = c;
      return const SizedBox();
    })));
    Future<double> opacityAfterFrame() async {
      showAppDialog<void>(context: context, builder: (_) => const AlertDialog(title: Text('Удалить?'))).ignore();
      await t.pump();
      await t.pump(const Duration(milliseconds: 1));
      final v = t
          .widget<FadeTransition>(find.ancestor(of: find.byType(AlertDialog), matching: find.byType(FadeTransition)).first)
          .opacity
          .value;
      await t.pumpAndSettle();
      Navigator.of(context).pop();
      await t.pumpAndSettle();
      return v;
    }

    expect(await opacityAfterFrame(), lessThan(0.5));
    Motion.speed = MotionSpeed.off;
    expect(await opacityAfterFrame(), 1, reason: 'без анимаций — сразу');
  });

  testWidgets('подсветка: только при смене значения и гаснет сама', (t) async {
    Widget box(int v) => _app(ChangeGlow(value: v, child: const SizedBox(width: 100, height: 40)));
    double alpha() {
      final d = t.widget<DecoratedBox>(
          find.descendant(of: find.byType(ChangeGlow), matching: find.byType(DecoratedBox)).first);
      return (d.decoration as BoxDecoration).color!.a;
    }

    await t.pumpWidget(box(1));
    expect(alpha(), 0);
    await t.pumpWidget(box(2));
    await t.pump(const Duration(milliseconds: 16));
    expect(alpha(), greaterThan(0.05));
    await t.pumpAndSettle();
    expect(alpha(), 0);

    Motion.speed = MotionSpeed.off;
    await t.pumpWidget(box(3));
    await t.pump(const Duration(milliseconds: 16));
    expect(alpha(), 0, reason: 'без анимаций подсветки нет');
  });

  testWidgets('быстрая загрузка проходит без круга ожидания', (t) async {
    await t.pumpWidget(_app(const LoadingCenter()));
    double opacity() => t
        .widget<Opacity>(find.ancestor(of: find.byType(CircularProgressIndicator), matching: find.byType(Opacity)).first)
        .opacity;
    await t.pump(const Duration(milliseconds: 150));
    expect(opacity(), 0);
    await t.pump(const Duration(milliseconds: 300));
    expect(opacity(), 1);
  });
}

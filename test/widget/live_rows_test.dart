// Раскрытие панелей и живые списки (02.01.2027, просьба владельца:
// микроанимации «новые события, отметка пунктов, раскрытие любых панелей»).

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/utils/just_added.dart';
import 'package:ogneliss/core/utils/motion.dart';
import 'package:ogneliss/widgets/ui/live_rows.dart';
import 'package:ogneliss/widgets/ui/motion_widgets.dart';

Widget _app(Widget child, {bool still = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: still),
        child: Scaffold(body: Align(alignment: Alignment.topCenter, child: SizedBox(width: 300, child: child))),
      ),
    );

LiveRow _row(String id, {Object? twin}) => LiveRow(id, SizedBox(height: 50, child: Text(id)), twin: twin);

Widget _list(List<LiveRow> rows, {Object? scope, Set<String> swept = const {}}) => LiveRows(
      scope: scope,
      rows: rows,
      swept: swept,
      builder: (_, rows) => rows.isEmpty
          ? const Text('пусто')
          : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
    );

double _height(WidgetTester t, String id) =>
    t.getSize(find.ancestor(of: find.text(id, skipOffstage: false), matching: find.byType(FadeTransition)).first).height;

void main() {
  tearDown(() => Motion.speed = MotionSpeed.standard);

  testWidgets('панель раскрывается по высоте; свёрнутая не построена, первый показ — сразу', (t) async {
    Widget panel(bool open) =>
        _app(Unfold(open: open, builder: (_) => const SizedBox(height: 100, width: 300, child: Text('внутри'))));
    await t.pumpWidget(panel(false));
    expect(find.text('внутри'), findsNothing);
    await t.pumpWidget(panel(true));
    await t.pump(const Duration(milliseconds: 60));
    final part = t.getSize(find.byType(Unfold));
    expect(part.height, inExclusiveRange(0, 100));
    expect(part.width, 300);
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(Unfold)).height, 100);

    await t.pumpWidget(panel(false));
    await t.pump(const Duration(milliseconds: 60));
    expect(t.getSize(find.byType(Unfold)).height, inExclusiveRange(0, 100));
    await t.pumpAndSettle();
    expect(find.text('внутри'), findsNothing);

    await t.pumpWidget(_app(Unfold(key: UniqueKey(), open: true, builder: (_) => const SizedBox(height: 100))));
    expect(t.getSize(find.byType(Unfold)).height, 100);
    expect(t.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('новая строка раздвигает соседей, остальные стоят', (t) async {
    await t.pumpWidget(_app(_list([_row('а'), _row('в')])));
    expect(_height(t, 'а'), 50);
    await t.pumpWidget(_app(_list([_row('а'), _row('б'), _row('в')])));
    await t.pump(const Duration(milliseconds: 60));
    expect(_height(t, 'б'), inExclusiveRange(0, 50));
    expect(_height(t, 'а'), 50);
    await t.pumpAndSettle();
    expect(_height(t, 'б'), 50);
  });

  testWidgets('убранная строка мгновение стоит, потом смыкается на своём месте', (t) async {
    await t.pumpWidget(_app(_list([_row('а'), _row('б'), _row('в')])));
    await t.pumpWidget(_app(_list([_row('а'), _row('в')])));
    await t.pump(const Duration(milliseconds: 100));
    // Галочка «выполнено» ещё прорисовывается.
    expect(_height(t, 'б'), 50);
    expect(t.getTopLeft(find.text('б')).dy, 50);
    await t.pump(const Duration(milliseconds: 120));
    expect(_height(t, 'б'), inExclusiveRange(0, 50));
    await t.pumpAndSettle();
    expect(find.text('б', skipOffstage: false), findsNothing);
    expect(t.getTopLeft(find.text('в')).dy, 50);
  });

  testWidgets('вернули, пока смыкалась, — на месте и в одном экземпляре', (t) async {
    final all = [_row('а'), _row('б')];
    await t.pumpWidget(_app(_list(all)));
    await t.pumpWidget(_app(_list([_row('а')])));
    await t.pump();
    await t.pump(const Duration(milliseconds: 250));
    await t.pumpWidget(_app(_list(all)));
    await t.pumpAndSettle();
    expect(find.text('б'), findsOneWidget);
    expect(_height(t, 'б'), 50);
  });

  testWidgets('последняя строка ушла — «пусто» показано после неё', (t) async {
    await t.pumpWidget(_app(_list([_row('а')])));
    await t.pumpWidget(_app(_list(const [])));
    await t.pump();
    expect(find.text('пусто'), findsNothing);
    await t.pumpAndSettle();
    expect(find.text('пусто'), findsOneWidget);
  });

  testWidgets('без движения: другой список, много сразу, свайп, сменился номер записи, анимации выключены', (t) async {
    Future<void> still(String why, Widget before, Widget after, List<String> there, {bool off = false}) async {
      await t.pumpWidget(_app(before, still: off));
      await t.pumpWidget(_app(after, still: off));
      await t.pump();
      for (final id in there) {
        expect(_height(t, id), 50, reason: why);
      }
      expect(find.byType(Text, skipOffstage: false), findsNWidgets(there.length), reason: why);
      await t.pumpWidget(const SizedBox());
    }

    await still('другой список', _list([_row('а')], scope: 1), _list([_row('б')], scope: 2), ['б']);
    await still('синхронизация', _list([_row('а')]), _list([for (final i in 'абвгде'.split('')) _row(i)]),
        'абвгде'.split(''));
    await still('свайп', _list([_row('а'), _row('б')]), _list([_row('а')], swept: {'б'}), ['а']);
    await still('номер', _list([_row('м1', twin: 'дело')]), _list([_row('с1', twin: 'дело')]), ['с1']);
    await still('выключены', _list([_row('а'), _row('б')]), _list([_row('б'), _row('в')]), ['б', 'в'], off: true);
  });

  testWidgets('за экраном двигать нечего: строка просто исчезла', (t) async {
    Widget list(int n) => _app(SizedBox(
          height: 200,
          child: LiveRows(
            rows: [for (var i = 0; i < n; i++) _row('с$i')],
            builder: (_, rows) => ListView(children: rows),
          ),
        ));
    await t.pumpWidget(list(60));
    await t.pumpWidget(list(59));
    await t.pumpAndSettle();
    await t.drag(find.byType(ListView), const Offset(0, -5000));
    await t.pumpAndSettle();
    expect(find.text('с58'), findsOneWidget);
    expect(find.text('с59'), findsNothing);
  });

  testWidgets('только что созданное подсвечено один раз, обычная строка — нет', (t) async {
    Color glow() => (t
            .widgetList<DecoratedBox>(find.descendant(of: find.byType(ChangeGlow), matching: find.byType(DecoratedBox)))
            .first
            .decoration as BoxDecoration)
        .color!;
    Widget row(String id) =>
        _app(JustAddedGlow(key: UniqueKey(), kind: Added.task, id: id, child: const SizedBox(height: 50)));
    await t.pumpWidget(row('старая'));
    expect(glow().a, 0);
    JustAdded.mark(Added.task, 'новая');
    await t.pumpWidget(row('новая'));
    await t.pump(const Duration(milliseconds: 200));
    // Окно создания ещё уезжает — подсветка ждёт.
    expect(glow().a, closeTo(0.18, 0.01));
    await t.pumpAndSettle();
    expect(glow().a, 0);
  });

  testWidgets('сменилось содержимое на том же месте — новое проявляется, первое стоит сразу', (t) async {
    Widget swap(bool on) => _app(FadeOnChange(value: on, child: Text(on ? 'поиск' : 'название')));
    double opacity() => t.widget<FadeTransition>(find.descendant(of: find.byType(FadeOnChange), matching: find.byType(FadeTransition))).opacity.value;
    await t.pumpWidget(swap(false));
    expect(opacity(), 1);
    await t.pumpWidget(swap(true));
    await t.pump(const Duration(milliseconds: 20));
    expect(opacity(), lessThan(1));
    await t.pumpAndSettle();
    expect(opacity(), 1);
  });
}

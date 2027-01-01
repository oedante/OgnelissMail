// Алфавитный указатель (01.01.2027): во всю высоту списка, выбор касанием и
// движением пальца; длинный алфавит прореживается, а не обрезается.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/widgets/ui/letter_index.dart';

void main() {
  final picked = <(String, bool)>[];
  setUp(picked.clear);

  Future<void> pump(WidgetTester t, List<String> letters, {double scale = 1}) async {
    t.view.physicalSize = const Size(360, 700);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme(1.0),
      home: MediaQuery(
        data: MediaQueryData(
            size: const Size(360, 700), padding: const EdgeInsets.only(bottom: 100), textScaler: TextScaler.linear(scale)),
        child: Material(
          child: Align(
            alignment: Alignment.topRight,
            child: LetterIndex(letters: letters, onPick: (l, {required dragging}) => picked.add((l, dragging))),
          ),
        ),
      ),
    ));
  }

  final russian = 'АБВГДЕЖЗИКЛМНОПРСТУФХЧШЭЮЯ'.split('');

  testWidgets('буквы — до нижней панели, не под ней', (t) async {
    await pump(t, russian);
    expect(t.getTopLeft(find.text('А')).dy, lessThan(20));
    final last = t.getBottomLeft(find.text('Я')).dy;
    expect(last, greaterThan(560));
    expect(last, lessThanOrEqualTo(600));
  });

  testWidgets('три буквы не растянуты на весь экран', (t) async {
    await pump(t, ['А', 'Б', 'В']);
    expect(t.getCenter(find.text('В')).dy, lessThan(LetterIndex.maxStep * 3 + 8));
  });

  testWidgets('касание и движение пальца', (t) async {
    await pump(t, russian);
    await t.tap(find.text('К'));
    expect(picked, [('К', false)]);
    picked.clear();
    final g = await t.startGesture(t.getCenter(find.text('А')));
    for (var i = 0; i < 30; i++) {
      await g.moveBy(const Offset(0, 20));
    }
    await g.up();
    expect(picked.last, ('Я', true));
    expect(picked.length, greaterThan(20), reason: 'по дороге — каждая буква, по одному разу');
    expect(picked.toSet().length, picked.length);
  });

  testWidgets('две азбуки и крупный шрифт: прорежено, без переполнения', (t) async {
    await pump(t, ['#', ...'ABCDEFGHIJKLMNOPQRSTUVWXYZ'.split(''), ...russian, 'Ъ', 'Ё', 'Щ'], scale: 2);
    expect(t.takeException(), isNull);
    expect(find.text('·'), findsWidgets);
    expect(find.text('#'), findsOneWidget);
  });
}

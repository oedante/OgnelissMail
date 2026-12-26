// Быстрые кнопки строки письма — только под мышью и тачпадом (26.12.2026,
// отзыв на форуме: на телефоне со стилусом они появлялись под пером).

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/features/mail/widgets/row_hover_actions.dart';

void main() {
  Future<void> show(WidgetTester tester) => tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RowHoverActions(
            actions: [RowHoverAction(Icons.delete, 'Удалить', () {})],
            child: const SizedBox(height: 80, width: double.infinity, child: Text('Письмо')),
          ),
        ),
      ));

  Future<void> hover(WidgetTester tester, PointerDeviceKind kind) async {
    final g = await tester.createGesture(kind: kind);
    await g.addPointer(location: const Offset(790, 590));
    addTearDown(g.removePointer);
    await g.moveTo(tester.getCenter(find.byType(RowHoverActions)));
    await tester.pumpAndSettle();
  }

  testWidgets('мышь — кнопки есть, увели — нет', (tester) async {
    await show(tester);
    final g = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await g.addPointer(location: const Offset(790, 590));
    addTearDown(g.removePointer);
    await g.moveTo(tester.getCenter(find.byType(RowHoverActions)));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete), findsOneWidget);
    await g.moveTo(const Offset(790, 590));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete), findsNothing);
  });

  testWidgets('стилус — кнопок нет', (tester) async {
    await show(tester);
    await hover(tester, PointerDeviceKind.stylus);
    expect(find.byIcon(Icons.delete), findsNothing);
    // Перо «осталось» над строкой (Android не сообщает, что его убрали), а
    // список перестроился — кнопок по-прежнему нет.
    await show(tester);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.delete), findsNothing);
  });
}

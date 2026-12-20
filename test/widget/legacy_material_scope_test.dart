// flutter_html 3.0 ещё на старом Material: тег <details> он рисует через
// ExpansionTile старого Material. В приложении на material_ui запасной показ
// письма обёрнут в LegacyMaterialScope (HANDOFF 4.51) — без него раскрывающийся
// блок падает: нет старых Material, Theme и MaterialLocalizations.
//
// Семантика выключена: у flutter_html 3.0 на <details> отладочная проверка
// семантики ('!conflict') срабатывает и на старом Material — это его давняя
// особенность, не перехода; в выпускной сборке её нет.
import 'package:flutter_html/flutter_html.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/legacy_material_scope.dart';

void main() {
  testWidgets('письмо с <details> во flutter_html показывается и раскрывается', semanticsEnabled: false, (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: LegacyMaterialScope(
            child: Html(data: '<details><summary>Состав заказа</summary><p>Книга — 1 шт.</p></details>'),
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Состав заказа'), findsOneWidget);

    await tester.tap(find.textContaining('Состав заказа'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.textContaining('Книга — 1 шт.'), findsOneWidget);
  });
}

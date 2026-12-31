// Доступность (27.12.2026): что слышит человек с экранным диктором и до чего
// он может добраться — лента, боковое меню, карточка письма.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/utils/action_time.dart';
import 'package:ogneliss/features/mail/widgets/email_list_tile.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';

import '../support/menu_harness.dart';
import '../support/tap_targets.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('лента, меню, карточка: у каждого нажатия есть имя', (t) async {
    final handle = t.ensureSemantics();
    catchOverflow('доступность');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed(accounts: 3)))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(411, 891));
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));

    // Строка письма — один элемент: новое ли, от кого, тема.
    final row = find.byType(EmailListTile).hitTestable().first;
    final node = t.getSemantics(row);
    expect(node.label, startsWith('Не прочитано. Анна Смирнова. Смета по ремонту'));
    var children = 0;
    node.visitChildren((_) {
      children++;
      return true;
    });
    expect(children, 0, reason: 'строка — без лишних остановок внутри');
    final data = node.getSemanticsData();
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    // Вместо свайпов — меню действий диктора.
    final actions = [
      for (final id in data.customSemanticsActionIds ?? const <int>[]) CustomSemanticsAction.getAction(id)?.label,
    ];
    expect(actions, containsAll(['Удалить', 'Прочитано', 'Выбрать']));

    await openMenu(t);
    expect(find.byType(MailDrawer), findsOneWidget);
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    // Значки меню — не меньше 48 точек.
    final small = [
      for (final e in find.descendant(of: find.byType(MailDrawer), matching: find.byType(IconButton)).evaluate())
        if (e.size!.width < 48 || e.size!.height < 48) '${(e.widget as IconButton).tooltip}: ${e.size}',
    ];
    expect(small, isEmpty);
    Navigator.of(t.element(find.byType(MailDrawer))).pop();
    await settle(t, 8);

    t.semantics.longPress(find.semantics.byLabel(RegExp('^Не прочитано')).first);
    await settle(t, 6);
    expect(find.text('Ещё'), findsOneWidget);
    await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
    expect(find.semantics.byLabel('Закрыть'), findsAtLeast(1));
    handle.dispose();
    await done(t, db);
  });

  // Узкий экран и крупный шрифт уменьшают весь интерфейс (UiZoom) — кнопки под
  // пальцем от этого меньше не становятся.
  for (final (width, scale) in const [(411.0, 1.0), (393.0, 1.0), (360.0, 1.0), (360.0, 2.0)]) {
    testWidgets('кнопки на экране не меньше 48 точек: ширина $width, шрифт $scale', (t) async {
      final handle = t.ensureSemantics();
      catchOverflow('кнопки $width $scale');
      final prefs = await prefsOf();
      final db = (await t.runAsync(() => seed(accounts: 3)))!;
      await pumpShell(t, db: db, prefs: prefs, size: Size(width, 820), textScale: scale);
      expect(smallTapTargets(t), isEmpty, reason: 'почта');
      await openMenu(t);
      expect(smallTapTargets(t), isEmpty, reason: 'боковое меню');
      handle.dispose();
      await done(t, db);
    });
  }

  testWidgets('время на «Вернуть»: дольше с диктором и по настройке Android', (t) async {
    const base = Duration(seconds: 7);
    expect(ActionTime.of(base), base);
    ActionTime.debugSystem = const Duration(seconds: 60);
    expect(ActionTime.of(base), const Duration(seconds: 60));
    ActionTime.debugSystem = Duration.zero;
    t.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
    expect(ActionTime.of(base), ActionTime.reader);
  });
}

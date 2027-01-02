// Поиск и фильтры ленты на телефоне (02.01.2027, просьба владельца): места над
// письмами не занимают — они в меню «⋮»; поле и строка фильтров включаются в
// «Настройки → Список писем».
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/widgets/email_list_tile.dart';
import 'package:ogneliss/widgets/common/work_surface.dart';
import 'package:ogneliss/widgets/ui/filter_pills.dart';

import '../support/menu_harness.dart';

const _phone = Size(390, 844);
final _field = find.byKey(const ValueKey('mail_search_field'));

Future<void> _menu(WidgetTester t) async {
  await t.tap(find.byIcon(AppIcons.more_vert).hitTestable().first);
  await settle(t, 6);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('телефон: над лентой пусто, поиск и фильтр — в меню «⋮»', (t) async {
    catchOverflow('меню ленты');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed(unread: const [2])))!;
    await pumpShell(t, db: db, prefs: prefs, size: _phone);
    expect(_field, findsNothing);
    expect(find.byType(FilterPills<MailFilter>), findsNothing);
    expect(find.byIcon(AppIcons.search), findsNothing);
    expect(find.byIcon(AppIcons.filter_list), findsNothing);

    await _menu(t);
    await t.tap(find.text('Фильтр'));
    await settle(t, 6);
    await t.tap(find.text('Непрочитанные').hitTestable().last);
    await settle(t, 6);
    expect(box(t).read(mailFilterProvider), MailFilter.unread);
    // Включённый фильтр виден: плашкой над лентой и в самом меню.
    expect(find.text('Сбросить'), findsOneWidget);
    await _menu(t);
    expect(find.text('Непрочитанные'), findsWidgets);

    await t.tap(find.text('Поиск').hitTestable().last);
    await settle(t, 6);
    expect(find.byType(TextField), findsOneWidget);
    // Закрыть поиск — крестиком в шапке; в меню при поиске его пункта нет.
    await _menu(t);
    expect(find.text('Поиск'), findsNothing);
    expect(find.text('Фильтр'), findsOneWidget);
    expect(errors, isEmpty);
    await done(t, db);
  });

  // Владелец 02.01.2027: «в списке почты уберем разбивку на отдельные области».
  testWidgets('телефон: лента сплошная — без карточек по дням, шапка того же фона', (t) async {
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed(unread: const [3])))!;
    await pumpShell(t, db: db, prefs: prefs, size: _phone);
    expect(find.byType(EmailListTile), findsWidgets);
    expect(find.ancestor(of: find.byType(EmailListTile), matching: find.byType(CanvasCard)), findsNothing);
    final tile = t.element(find.byType(EmailListTile).first);
    final page = tile.findAncestorWidgetOfExactType<Scaffold>()!;
    expect(page.backgroundColor, AppColors.listFill(tile));
    expect(t.widget<AppBar>(find.byType(AppBar).first).backgroundColor, page.backgroundColor);
    expect(t.getRect(find.byType(EmailListTile).first).width, _phone.width, reason: 'строка — во всю ширину');
    await done(t, db);
  });

  testWidgets('телефон: поле и быстрые фильтры включены в настройках', (t) async {
    catchOverflow('поле над лентой');
    final prefs = await prefsOf({'mail_feed_search': true, 'mail_quick_filters': true});
    final db = (await t.runAsync(() => seed(unread: const [2])))!;
    await pumpShell(t, db: db, prefs: prefs, size: _phone);
    expect(_field.hitTestable(), findsOneWidget);
    expect(find.byType(FilterPills<MailFilter>), findsOneWidget);
    await t.tap(_field);
    await settle(t, 6);
    expect(find.byType(TextField), findsOneWidget);
    expect(errors, isEmpty);
    await done(t, db);
  });

  testWidgets('компьютер: поиск и фильтр — в шапке, в меню не повторяются', (t) async {
    catchOverflow('шапка компьютера');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed(unread: const [2])))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(1440, 900), desktop: true);
    expect(find.byKey(const ValueKey('mail_search_pill')), findsOneWidget);
    expect(find.byTooltip('Фильтр'), findsOneWidget);
    await t.tap(find.byIcon(AppIcons.more_vert).hitTestable().last);
    await settle(t, 6);
    expect(find.text('Фильтр'), findsNothing);
    expect(errors, isEmpty);
    await done(t, db);
  });
}

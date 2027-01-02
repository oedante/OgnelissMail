// Боковое меню в настоящей оболочке (26.12.2026, обзор интерфейса): папкам —
// не меньше четырёх строк, разделы — плитками «Избранного», группа не мешает
// открыть папку, «Назад» закрывает меню, мышь тащит письмо на папку, а не
// удаляет его свайпом.
import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/gestures.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderContainer, UncontrolledProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/widgets/mail_drag.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/features/settings/providers/account_groups_provider.dart';
import 'package:ogneliss/features/settings/screens/menu_order_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/tile_grid.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/section_nav.dart';

import '../support/menu_harness.dart';

Finder _inMenu(Finder f) => find.descendant(of: find.byType(MailDrawer), matching: f);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final (name, size, accounts, desktop, scale) in const [
    ('телефон 360×800, один ящик', Size(360, 800), 1, false, 1.0),
    ('телефон 360×800, семь ящиков', Size(360, 800), 7, false, 1.0),
    ('телефон 411×891, семь ящиков', Size(411, 891), 7, false, 1.0),
    ('планшет, семь ящиков', Size(1280, 800), 7, true, 1.0),
    ('компьютер, семь ящиков', Size(1440, 900), 7, true, 1.0),
  ]) {
    testWidgets('$name — не меньше четырёх папок', (t) async {
      catchOverflow(name);
      final prefs = await prefsOf();
      final db = (await t.runAsync(() => seed(accounts: accounts, favorites: desktop)))!;
      await pumpShell(t, db: db, prefs: prefs, size: size, desktop: desktop, textScale: scale);
      if (!desktop) {
        await openMenu(t);
        // Рядом с меню видна почта (владелец 27.12.2026: «широкая панель»).
        expect(t.getSize(find.byType(MailDrawer)).width, lessThanOrEqualTo(304));
      }
      expect(fullFolderRows(t), greaterThanOrEqualTo(4));
      expect(errors, isEmpty);
      // Почта, умные папки и разделы — одной сеткой (27.12.2026); разделы —
      // маленькими плитками с названием в подсказке и для экранного чтения.
      final grid = _inMenu(find.byType(TileGrid));
      expect(grid, findsOneWidget);
      expect(_inMenu(find.text('Умные папки')), findsNothing);
      for (final id in ['allMail', 'smart:preset_unread', 'assignments']) {
        expect(find.descendant(of: grid, matching: find.byKey(ValueKey('tile_$id'))), findsOneWidget, reason: id);
      }
      expect(find.descendant(of: grid, matching: find.byTooltip('Поручения')), findsOneWidget);
      await done(t, db);
    });
  }

  for (final (name, size, desktop, docked, width, onTop) in const [
    ('планшет лёжа', Size(1280, 800), false, true, 320.0, true),
    ('планшет 1024 лёжа, закреплено', Size(1024, 768), false, true, 304.0, true),
    ('планшет стоя', Size(800, 1280), false, false, 320.0, true),
    ('компьютер', Size(1280, 800), true, true, 240.0, false),
  ]) {
    testWidgets('$name: ящики и ширина меню', (t) async {
      catchOverflow(name);
      final prefs = await prefsOf();
      await prefs.setBool('drawer_pinned', docked);
      final db = (await t.runAsync(() => seed(accounts: 7)))!;
      await pumpShell(t, db: db, prefs: prefs, size: size, desktop: desktop);
      if (!docked) await openMenu(t);
      expect(errors, isEmpty);
      expect(t.getSize(find.byType(MailDrawer)).width, width);
      final boxes = t.getTopLeft(_inMenu(find.text('Ящики'))).dy;
      final folders = t.getTopLeft(_inMenu(find.text('Папки'))).dy;
      expect(boxes < folders, onTop, reason: 'ящики $boxes, папки $folders');
      expect(fullFolderRows(t), greaterThanOrEqualTo(4));
      await done(t, db);
    });
  }

  // Ревью 01.01.2027 (UI-06): на компьютере — по выбору сверху; всех ящиков,
  // которые не поместились, — списком с адресами.
  testWidgets('компьютер: «Ящики сверху» и «+N»', (t) async {
    catchOverflow('ящики сверху');
    final prefs = await prefsOf({'drawer_boxes_on_top': true});
    final db = (await t.runAsync(() => seed(accounts: 7)))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(1280, 800), desktop: true);
    expect(t.getTopLeft(_inMenu(find.text('Ящики'))).dy, lessThan(t.getTopLeft(_inMenu(find.text('Папки'))).dy));
    expect(fullFolderRows(t), greaterThanOrEqualTo(4));
    final all = _inMenu(find.byKey(const ValueKey('drawer_all_boxes')));
    expect(all, findsOneWidget);
    await t.tap(all);
    await settle(t);
    expect(find.text('office@corp.example'), findsOneWidget);
    await t.tap(find.text('office@corp.example'));
    await settle(t);
    expect(box(t).read(activeAccountProvider)?.id, 'a7');
    expect(errors, isEmpty);
    await done(t, db);
  });

  // «Порядок блоков» (02.01.2027): любая расстановка помещается, у папок
  // остаётся место, «Избранное» видно.
  for (final (size, desktop) in const [(Size(1280, 800), true), (Size(1180, 820), false)]) {
    testWidgets('${desktop ? 'компьютер' : 'планшет'}: части меню — в любом порядке', (t) async {
      catchOverflow('порядок частей');
      final prefs = await prefsOf();
      await prefs.setBool('drawer_pinned', true);
      final db = (await t.runAsync(() => seed(accounts: 7)))!;
      await pumpShell(t, db: db, prefs: prefs, size: size, desktop: desktop);
      Finder part(DrawerBlock b) => switch (b) {
            DrawerBlock.boxes => _inMenu(find.text('Ящики')),
            DrawerBlock.sections => _inMenu(find.byType(SectionNav)),
            DrawerBlock.folders => _inMenu(find.text('Папки')),
            DrawerBlock.favorites => _inMenu(find.text('Избранное')),
          };
      List<List<DrawerBlock>> all(List<DrawerBlock> left) => left.isEmpty
          ? [[]]
          : [for (final b in left) for (final rest in all([...left]..remove(b))) [b, ...rest]];
      for (final order in all(DrawerBlock.values)) {
        await t.runAsync(() => box(t).read(drawerOrderProvider(desktop).notifier).set(order));
        await settle(t);
        // Места мало — части листаются вместе: нижней сначала не видно.
        final seen = [for (final b in order) if (part(b).evaluate().isNotEmpty) b];
        final tops = [for (final b in seen) t.getTopLeft(part(b).first).dy];
        expect(tops, [...tops]..sort(), reason: '$order');
        if (seen.length < order.length) {
          expect(seen, order.take(seen.length), reason: '$order');
          await t.drag(part(seen.last).first, const Offset(0, -700));
          await settle(t);
          expect(part(order.last), findsWidgets, reason: '$order: до нижней части можно долистать');
        }
        expect(errors, isEmpty, reason: '$order');
      }
      await done(t, db);
    });
  }

  testWidgets('«Порядок блоков»: выше, по умолчанию, сохранить; без сохранения — вопрос', (t) async {
    final prefs = await prefsOf();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    AppBottomBar.debugIgnoreDesktopPlatform = false;
    const l10n = [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ];
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: l10n,
        home: Builder(builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MenuOrderScreen())),
            child: const Text('открыть'))),
      ),
    ));
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
    expect(find.text('На компьютере'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Ящики, 4 из 4')), findsOneWidget, reason: 'место — вслух');
    await t.tap(find.byKey(const ValueKey('menu_order_up_boxes')));
    await t.pumpAndSettle();
    await t.tap(find.byType(BackButton));
    await t.pumpAndSettle();
    expect(find.text('Выйти без сохранения?'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu_order_default')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('menu_order_save')));
    await t.pumpAndSettle();
    expect(find.byType(MenuOrderScreen), findsNothing);
    expect(c.read(drawerOrderProvider(true)), DrawerBlock.values);
    expect(prefs.getStringList('drawer_blocks_desktop'), ['boxes', 'sections', 'folders', 'favorites']);
    expect(prefs.getStringList('drawer_blocks_tablet'), isNull, reason: 'планшет — отдельно');
    await t.pumpWidget(const SizedBox());
    c.dispose();
  });

  test('сохранённый порядок: повторы и неизвестное — убрать, новое — один раз', () {
    final r = DrawerOrderNotifier.repair(['folders', 'labels', 'folders', 'boxes']);
    expect(r.toSet(), DrawerBlock.values.toSet());
    expect(r.length, 4);
    expect(r.indexOf(DrawerBlock.folders), lessThan(r.indexOf(DrawerBlock.boxes)), reason: 'выбранное — как было');
  });

  testWidgets('поиск: место видно и меняется, запрос остаётся', (t) async {
    catchOverflow('место поиска');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed(accounts: 3, unread: const [2, 1, 1])))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(390, 844));
    // Поиск — в меню «⋮» (02.01.2027).
    await t.tap(find.byIcon(AppIcons.more_vert).hitTestable().first);
    await settle(t);
    await t.tap(find.text('Поиск').hitTestable());
    await settle(t);
    expect(find.text('В ящике Иван Петров'), findsOneWidget);
    expect(find.text('Все поля'), findsOneWidget);
    expect(find.text('Введите имя, тему или часть адреса'), findsOneWidget);
    await t.enterText(find.byType(TextField), 'договор');
    await settle(t);
    await t.tap(find.byKey(const ValueKey('search_scope')));
    await settle(t);
    await t.tap(find.text('Во всех ящиках (3)'));
    await settle(t);
    expect(find.text('Во всех ящиках (3)'), findsOneWidget);
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'договор');
    expect(box(t).read(mailSearchScopeProvider), (accountId: null, groupId: null));
    expect(errors, isEmpty);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
    await done(t, db);
  });

  testWidgets('область чтения: число непрочитанных — открытого ящика, с подписью', (t) async {
    catchOverflow('число');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed(accounts: 3, unread: const [7, 3, 2])))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(1440, 900), desktop: true);
    expect(find.text('В ящике Иван Петров'), findsOneWidget);
    expect(find.text('Непрочитанных: 12'), findsNothing);
    box(t).read(allAccountsModeProvider.notifier).state = true;
    await settle(t);
    expect(find.text('Во всех ящиках (3)'), findsOneWidget);
    expect(find.text('Непрочитанных: 12'), findsOneWidget);
    await done(t, db);
  });

  testWidgets('телефон боком: до выбора письма — одна лента, без клавиш', (t) async {
    catchOverflow('боком, лента');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed()))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(844, 390));
    expect(find.textContaining('Ctrl+'), findsNothing);
    expect(find.text('Выберите письмо'), findsNothing);
    await done(t, db);
  });

  testWidgets('телефон боком: папки и ряд ящиков достижимы прокруткой', (t) async {
    catchOverflow('боком');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed(accounts: 7)))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(891, 411), desktop: true);
    await openMenu(t);
    expect(errors, isEmpty);
    final list = _inMenu(find.byType(Scrollable)).first;
    await t.scrollUntilVisible(_inMenu(find.text('Черновики')), 120, scrollable: list);
    expect(_inMenu(find.text('Черновики')).hitTestable(), findsOneWidget);
    await t.scrollUntilVisible(_inMenu(find.byTooltip('Настройки')), 160, scrollable: list);
    expect(_inMenu(find.byTooltip('Настройки')), findsWidgets);
    await done(t, db);
  });

  testWidgets('открыта группа — папка из меню открывается', (t) async {
    catchOverflow('группа');
    final prefs = await prefsOf({
      'account_groups': jsonEncode([{'id': 'g1', 'name': 'Рабочие', 'accounts': ['a1', 'a2']}]),
    });
    final db = (await t.runAsync(() => seed(accounts: 3, unread: const [7, 3, 2])))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(1440, 900), desktop: true);
    final c = box(t);
    await t.tap(find.byKey(const ValueKey('tile_group:g1')));
    await settle(t, 6);
    expect(c.read(activeGroupIdProvider), 'g1');
    // Чьи папки — строкой ящика над веткой; ящиков не из группы нет.
    Finder account(String id) => _inMenu(find.byKey(Key('drawer_account_$id'), skipOffstage: false));
    expect(account('a1'), findsOneWidget);
    expect(account('a3'), findsNothing);
    await t.tap(account('a1'));
    await settle(t, 6);
    expect(account('a2'), findsOneWidget);
    await t.tap(_inMenu(find.text('Входящие')));
    await settle(t, 6);
    expect(c.read(activeGroupIdProvider), isNull);
    expect(c.read(selectedFolderIdProvider), 'INBOX');
    expect({for (final e in c.read(emailsProvider).emails) e.accountId}, {'a2'});
    await done(t, db);
  });

  testWidgets('«Назад» при открытом меню закрывает его и не уводит из папки', (t) async {
    catchOverflow('назад');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed()))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(411, 891));
    final c = box(t);
    c.read(unifiedModeProvider.notifier).state = false;
    c.read(selectedFolderIdProvider.notifier).state = 'c1';
    await settle(t, 5);
    await openMenu(t);
    expect(find.byType(MailDrawer), findsOneWidget);
    await t.binding.handlePopRoute();
    await settle(t, 6);
    expect(find.byType(MailDrawer), findsNothing);
    expect(c.read(selectedFolderIdProvider), 'c1');
    await done(t, db);
  });

  testWidgets('мышь тащит письмо на папку, а не свайпает его в корзину', (t) async {
    catchOverflow('мышь');
    final prefs = await prefsOf();
    final db = (await t.runAsync(() => seed()))!;
    await pumpShell(t, db: db, prefs: prefs, size: const Size(1440, 900), desktop: true);
    final from = t.getCenter(find.textContaining('Смета по ремонту № 2').first);
    final to = t.getCenter(_inMenu(find.text('Архив')).first);
    final g = await t.startGesture(from, kind: PointerDeviceKind.mouse);
    final n = ((to - from).distance / 6).ceil();
    var dragged = false;
    for (var i = 1; i <= n; i++) {
      await g.moveTo(Offset.lerp(from, to, i / n)!);
      await t.pump(const Duration(milliseconds: 8));
      dragged |= MailDrag.active.value != null;
    }
    await g.up();
    await settle(t, 6);
    expect(dragged, isTrue);
    // Письмо ушло в «Архив»: семь секунд на «Вернуть», затем — перенос.
    await t.pump(const Duration(seconds: 8));
    await settle(t, 6);
    final row = await t.runAsync(() => db.customSelect("SELECT folder_id FROM emails WHERE id = 'e0-2'").getSingle());
    expect(row!.data['folder_id'], 'Archive');
    await done(t, db);
  });
}

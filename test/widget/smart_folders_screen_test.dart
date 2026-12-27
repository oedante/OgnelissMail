// Умные папки (29.11.2026): окно папки, список с выключателями, плитки в
// «Избранном» бокового меню (27.12.2026 — раньше отдельный раздел) и их
// размер в «Настроить избранное».
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart'
    show DrawerQuickItem, DrawerSection, favoriteIconOnlyProvider, hiddenDrawerSectionsProvider, hiddenQuickItemsProvider;
import 'package:ogneliss/features/settings/widgets/look_sections.dart' show PhoneLayoutSections;
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show MailFilter, accountsProvider;
import 'package:ogneliss/features/mail/providers/smart_folders.dart';
import 'package:ogneliss/features/mail/screens/smart_folders_screen.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ogneliss/services/assignments/assignment_store.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  // Меню с крутящимся «Папки загружаются» не успокаивается — там кадры по
  // времени.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> setUpApp(WidgetTester tester, Widget home,
      {bool animated = false, Future<void> Function(AppDatabase db)? seed}) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    if (seed != null) await tester.runAsync(() => seed(db));
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: home,
      ),
    ));
    if (animated) {
      await settle(tester);
    } else {
      await tester.pumpAndSettle();
    }
  }

  Future<void> tearDownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  testWidgets('новая папка: без условия сохранить нельзя; название, условия — в список', (tester) async {
    await setUpApp(tester, const SmartFolderEditScreen());
    TextButton save() => tester.widget<TextButton>(find.byKey(const ValueKey('smart_save')));
    expect(save().onPressed, isNull);
    expect(find.text('Задайте хотя бы одно условие'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('smart_name')), 'Сметы');
    await tester.tap(find.byKey(const ValueKey('smart_flag_unread')));
    await tester.enterText(find.byKey(const ValueKey('smart_words')), 'смета');
    await tester.tap(find.byKey(const ValueKey('smart_days_30')));
    await tester.pump();
    expect(save().onPressed, isNotNull);
    await tester.tap(find.byKey(const ValueKey('smart_save')));
    await tester.pumpAndSettle();
    final list = container.read(smartFoldersProvider);
    final f = list.last;
    expect((f.name, f.words, f.days), ('Сметы', 'смета', 30));
    expect(f.icon, isNull, reason: 'значок не выбирали — «Авто»');
    expect(f.flags, {MailFilter.unread});
    expect(list.where((x) => x.preset != null).length, SmartFolder.presets.length,
        reason: 'предустановленные остаются');
    await tearDownApp(tester);
  });

  testWidgets('значок: выбрать «Счета» — сохраняется; «Авто» — снова по условию', (tester) async {
    await setUpApp(tester, const SmartFolderEditScreen());
    await tester.enterText(find.byKey(const ValueKey('smart_name')), 'Счета');
    await tester.tap(find.byKey(const ValueKey('smart_flag_unread')));
    await tester.pump();
    expect(find.text('Значок'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('smart_icon_bills')));
    await tester.tap(find.byKey(const ValueKey('smart_icon_bills')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('smart_save')));
    await tester.pumpAndSettle();
    final f = container.read(smartFoldersProvider).last;
    expect(f.icon, 'bills');
    expect(smartFolderIcon(f), smartFolderIcons['bills']);
    await tearDownApp(tester);
  });

  testWidgets('ящики папки: по умолчанию — открытый; выбрать рабочий ящик', (tester) async {
    await setUpApp(tester, const SmartFolderEditScreen(), seed: (db) async {
      for (final (id, mail) in [('work', 'me@corp.example'), ('home', 'me@home.example')]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, type: 7, email: mail, displayName: id, username: id, createdAt: DateTime(2026)));
      }
    });
    for (var i = 0; i < 20 && container.read(accountsProvider).length < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
    ChoiceChip chip(String key) => tester.widget<ChoiceChip>(find.byKey(ValueKey(key)));
    expect(chip('smart_scope_view').selected, isTrue, reason: 'новая папка — для открытого ящика');
    await tester.enterText(find.byKey(const ValueKey('smart_name')), 'Сметы');
    await tester.tap(find.byKey(const ValueKey('smart_flag_unread')));
    await tester.ensureVisible(find.byKey(const ValueKey('smart_acc_work')));
    await tester.tap(find.byKey(const ValueKey('smart_acc_work')));
    await tester.pump();
    expect(chip('smart_scope_view').selected, isFalse);
    await tester.tap(find.byKey(const ValueKey('smart_save')));
    await tester.pumpAndSettle();
    final f = container.read(smartFoldersProvider).last;
    expect(f.followView, isFalse);
    expect(f.accountIds, ['work']);
    await tearDownApp(tester);
  });

  testWidgets('список: выключенная папка остаётся в списке, но выключена', (tester) async {
    await setUpApp(tester, const SmartFoldersScreen());
    expect(find.byKey(const ValueKey('smart_row_preset_unread')), findsOneWidget);
    expect(find.byKey(const ValueKey('smart_row_preset_files')), findsOneWidget, reason: 'выключенные тоже в списке — их можно включить');
    await tester.tap(find.byKey(const ValueKey('smart_switch_preset_unread')));
    await tester.pump();
    expect(container.read(smartFoldersProvider).firstWhere((f) => f.id == 'preset_unread').enabled, isFalse);
    await tester.tap(find.byKey(const ValueKey('smart_switch_preset_files')));
    await tester.pump();
    expect(container.read(smartFoldersProvider).firstWhere((f) => f.id == 'preset_files').enabled, isTrue);
    // Где размер и порядок плиток — в подсказке.
    expect(find.textContaining('Настроить избранное'), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('меню: умные папки — в «Избранном», только включённые; «Папки» сворачиваются', (tester) async {
    await setUpApp(tester, const Scaffold(body: Row(children: [SizedBox(width: 360, child: MailDrawer(docked: true))])),
        animated: true);
    expect(find.text('Умные папки'), findsNothing, reason: 'отдельного раздела нет');
    expect(find.byKey(const ValueKey('tile_smart:preset_unread')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile_smart:preset_tome')), findsOneWidget);
    expect(find.byKey(const ValueKey('tile_smart:preset_files')), findsNothing, reason: 'выключенная — не в меню');
    // Отборов в «Избранном» больше нет — они умные папки.
    expect(find.text('С флагом'), findsNothing);
    expect(tester.getTopLeft(find.byKey(const ValueKey('tile_smart:preset_unread'))).dy,
        greaterThan(tester.getTopLeft(find.text('Избранное')).dy));

    await tester.tap(find.text('Папки'));
    await settle(tester);
    expect(container.read(drawerCollapsedSectionsProvider), contains(DrawerSectionsNotifier.folders));

    await tester.tap(find.byKey(const ValueKey('tile_smart:preset_unread')));
    await settle(tester);
    expect(container.read(selectedSmartFolderProvider), 'preset_unread');
    expect(container.read(openSmartFolderProvider)?.flags, {MailFilter.unread});

    // Выключили — пропала из меню, открытая — закрылась.
    await container.read(smartFoldersProvider.notifier).setEnabled('preset_unread', false);
    await settle(tester);
    expect(find.byKey(const ValueKey('tile_smart:preset_unread')), findsNothing);
    await tearDownApp(tester);
  });

  // 27.12.2026, отзыв владельца: «в боковой панели пропала возможность
  // настраивать размер».
  testWidgets('«Настроить избранное»: размер и показ — у умных папок и у разделов', (tester) async {
    await setUpApp(tester, const Scaffold(body: Row(children: [SizedBox(width: 360, child: MailDrawer(docked: true))])),
        animated: true);
    Finder tile(String id) => find.byKey(ValueKey('tile_$id'));
    Future<void> tap(Finder f) async {
      await tester.scrollUntilVisible(f, 120, scrollable: find.byType(Scrollable).last);
      await tester.tap(f);
      await settle(tester);
    }

    final small = tester.getSize(tile('notes')).width;
    expect(tester.getSize(tile('smart:preset_unread')).width, greaterThan(small * 1.9));
    await tester.tap(find.byTooltip('Настроить избранное'));
    await settle(tester);
    await tap(find.byKey(const ValueKey('favSize_smart:preset_unread')));
    await tap(find.byKey(const ValueKey('favSwitch_smart:preset_files')));
    await tap(find.byKey(const ValueKey('favSize_notes')));
    expect(container.read(favoriteIconOnlyProvider), allOf(contains('smart:preset_unread'), isNot(contains('notes'))));
    expect(container.read(smartFoldersProvider).firstWhere((f) => f.id == 'preset_files').enabled, isTrue);
    // У выключенного пункта плитки нет — и размера тоже.
    IconButton size(String id) => tester.widget<IconButton>(find.byKey(ValueKey('favSize_$id')));
    await tap(find.byKey(const ValueKey('favSwitch_board')));
    expect(size('board').onPressed, isNull);
    expect(size('notes').onPressed, isNotNull);

    await tester.tapAt(const Offset(880, 20));
    await settle(tester);
    expect(tester.getSize(tile('smart:preset_unread')).width, lessThan(small * 1.5));
    expect(tester.getSize(tile('notes')).width, greaterThan(small * 1.9));
    expect(tile('smart:preset_files'), findsOneWidget);
    expect(tile('board'), findsNothing);
    await tearDownApp(tester);
  });

  // Просьба пользователей 07.12.2026: разделы меню можно убрать, вернуть — в
  // настройках, а вход в настройки остаётся всегда.
  testWidgets('меню: разделы убираются, «Настройки» в меню остаются всегда', (tester) async {
    await setUpApp(tester, const Scaffold(body: Row(children: [SizedBox(width: 360, child: MailDrawer(docked: true))])),
        animated: true);
    const settingsRow = ValueKey('drawer_settings_row');
    expect(find.text('Папки'), findsOneWidget);
    expect(find.text('Избранное'), findsOneWidget);
    expect(find.byKey(settingsRow), findsNothing, reason: 'есть плитка «Настройки» в избранном');

    // Долгое нажатие на заголовок — «Убрать из меню».
    await tester.longPress(find.text('Избранное'));
    await settle(tester);
    expect(find.textContaining('Вернуть: Настройки'), findsOneWidget);
    await tester.tap(find.text('Убрать из меню'));
    await settle(tester);
    expect(container.read(hiddenDrawerSectionsProvider), {DrawerSection.favorites});
    expect(find.text('Избранное'), findsNothing);
    expect(find.byKey(settingsRow), findsOneWidget, reason: 'плитки нет, ящик один — строка внизу');

    final hidden = container.read(hiddenDrawerSectionsProvider.notifier);
    await hidden.setVisible(DrawerSection.folders, false);
    await settle(tester);
    expect(find.text('Папки'), findsNothing);
    expect(find.byKey(const ValueKey('tile_smart:preset_unread')), findsNothing);
    expect(find.byIcon(AppIcons.push_pin), findsOneWidget, reason: 'значок закрепления на месте');
    expect(find.byKey(settingsRow), findsOneWidget);

    // Избранное вернули — снова плитка; плитку выключили — снова строка.
    await hidden.setVisible(DrawerSection.favorites, true);
    await settle(tester);
    expect(find.byKey(settingsRow), findsNothing);
    await container.read(hiddenQuickItemsProvider.notifier).setVisible(DrawerQuickItem.settings, false);
    await settle(tester);
    expect(find.byKey(settingsRow), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('«Поручения»: у нового пользователя скрыты до первого поручения', (tester) async {
    final icon = find.byIcon(AppIcons.assignment_ind);
    await setUpApp(tester, const Scaffold(body: Row(children: [SizedBox(width: 360, child: MailDrawer(docked: true))])),
        animated: true,
        seed: (db) => db.into(db.accounts).insert(AccountsCompanion.insert(
            id: 'a1', type: 7, email: 'me@corp.example', displayName: 'a1', username: 'a1', createdAt: DateTime(2026))));

    // Кто пользовался приложением раньше — как было.
    expect(icon, findsOneWidget);

    // Первый запуск.
    final items = container.read(hiddenQuickItemsProvider.notifier);
    await items.startAsNewUser();
    await settle(tester);
    expect(icon, findsNothing);

    // Пришло первое поручение — раздел появился; поручение удалили — остался.
    await tester.runAsync(() => AssignmentStore.insert(db,
        id: 'ABCDEFGHJKMN',
        accountId: 'a1',
        title: 'Собрать даты',
        ownerEmail: 'boss@example.com',
        at: DateTime(2026, 12, 27),
        outgoing: false));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle(tester);
    expect(icon, findsOneWidget);
    await tester.runAsync(() async {
      await db.delete(db.assignmentEvents).go();
      await db.delete(db.assignmentParticipants).go();
      await db.delete(db.assignments).go();
    });
    await settle(tester);
    expect(icon, findsOneWidget);

    // Убрал сам — новое поручение раздел не возвращает.
    await items.setVisible(DrawerQuickItem.assignments, false);
    await tester.runAsync(() => AssignmentStore.insert(db,
        id: 'KMNPQRSTVWXY',
        accountId: 'a1',
        title: 'График отпусков',
        ownerEmail: 'boss@example.com',
        at: DateTime(2026, 12, 27),
        outgoing: false));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await settle(tester);
    expect(icon, findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('настройки: убранный раздел меню включается обратно', (tester) async {
    await setUpApp(tester, const Scaffold(body: SingleChildScrollView(child: PhoneLayoutSections())));
    expect(find.text('Разделы бокового меню'), findsOneWidget);
    await container.read(hiddenDrawerSectionsProvider.notifier).setVisible(DrawerSection.favorites, false);
    await tester.pumpAndSettle();
    expect(find.text('Умные папки'), findsNothing, reason: 'с 27.12.2026 — плитки «Избранного»');
    final sw = find.byKey(const ValueKey('drawerSection_favorites'));
    expect(tester.widget<SwitchListTile>(find.descendant(of: sw, matching: find.byType(SwitchListTile))).value, isFalse);
    await tester.tap(sw);
    await tester.pumpAndSettle();
    expect(container.read(hiddenDrawerSectionsProvider), isEmpty);
    expect((await SharedPreferences.getInstance()).getStringList('drawer_sections_hidden'), isEmpty);
    await tearDownApp(tester);
  });
}

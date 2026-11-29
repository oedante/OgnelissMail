// Умные папки (29.11.2026): окно папки, список с выключателями, раздел
// бокового меню между «Папками» и «Избранным».
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show MailFilter;
import 'package:ogneliss/features/mail/providers/smart_folders.dart';
import 'package:ogneliss/features/mail/screens/smart_folders_screen.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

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

  Future<void> setUpApp(WidgetTester tester, Widget home, {bool animated = false}) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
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
    expect(f.flags, {MailFilter.unread});
    expect(list.where((x) => x.preset != null).length, SmartFolder.presets.length,
        reason: 'предустановленные остаются');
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
    await tearDownApp(tester);
  });

  testWidgets('меню: раздел умных папок — только включённые; «Папки» сворачиваются', (tester) async {
    await setUpApp(tester, const Scaffold(body: Row(children: [SizedBox(width: 360, child: MailDrawer(docked: true))])),
        animated: true);
    expect(find.text('Умные папки'), findsOneWidget);
    expect(find.byKey(const ValueKey('drawer_smart_preset_unread')), findsOneWidget);
    expect(find.byKey(const ValueKey('drawer_smart_preset_tome')), findsOneWidget);
    expect(find.byKey(const ValueKey('drawer_smart_preset_files')), findsNothing, reason: 'выключенная — не в меню');
    // Отборов в «Избранном» больше нет — они умные папки.
    expect(find.text('С флагом'), findsNothing);
    // Раздел «Умные папки» — ниже «Папок».
    expect(tester.getTopLeft(find.text('Умные папки')).dy, greaterThan(tester.getTopLeft(find.text('Папки')).dy));

    await tester.tap(find.text('Папки'));
    await settle(tester);
    expect(container.read(drawerCollapsedSectionsProvider), contains(DrawerSectionsNotifier.folders));

    await tester.tap(find.byKey(const ValueKey('drawer_smart_preset_unread')));
    await settle(tester);
    expect(container.read(selectedSmartFolderProvider), 'preset_unread');
    expect(container.read(openSmartFolderProvider)?.flags, {MailFilter.unread});

    // Выключили — пропала из меню, открытая — закрылась.
    await container.read(smartFoldersProvider.notifier).setEnabled('preset_unread', false);
    await settle(tester);
    expect(find.byKey(const ValueKey('drawer_smart_preset_unread')), findsNothing);
    await tearDownApp(tester);
  });
}

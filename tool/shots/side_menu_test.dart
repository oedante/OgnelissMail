// Снимки бокового меню в настоящей оболочке: телефон, телефон боком,
// планшет, компьютер, крупный шрифт, арабский. Запуск:
//   flutter test --no-pub tool/shots/side_menu_test.dart --update-goldens
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';

import '../../test/support/menu_harness.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  for (final (tag, size, accounts, desktop, scale, lang, dark) in const [
    ('360_1', Size(360, 800), 1, false, 1.0, 'ru', false),
    ('360_7', Size(360, 800), 7, false, 1.0, 'ru', false),
    ('411_1', Size(411, 891), 1, false, 1.0, 'ru', false),
    ('411_7_dark', Size(411, 891), 7, false, 1.0, 'ru', true),
    ('360_7_x16', Size(360, 800), 7, false, 1.6, 'ru', false),
    ('411_3_ar', Size(411, 891), 3, false, 1.0, 'ar', false),
    ('land_7', Size(891, 411), 7, true, 1.0, 'ru', false),
    ('tablet_7', Size(1280, 800), 7, true, 1.0, 'ru', false),
    ('desk_7', Size(1440, 900), 7, true, 1.0, 'ru', false),
  ]) {
    testWidgets('menu $tag', (tester) async {
      catchOverflow(tag);
      final prefs = await prefsOf();
      final db = (await tester.runAsync(() => seed(accounts: accounts, favorites: desktop, unread: const [7, 0, 1234])))!;
      await pumpShell(tester, db: db, prefs: prefs, size: size, desktop: desktop, textScale: scale, lang: lang,
          theme: dark ? AppTheme.darkTheme(1.0) : null);
      if (size.shortestSide < 700) await openMenu(tester);
      debugPrint('[$tag] папок целиком: ${fullFolderRows(tester)}; переполнений: ${errors.length}');
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/menu_$tag.png'));
      await done(tester, db);
    });
  }

  // «Все ящики»: папки каждого ящика своей веткой (01.01.2027).
  for (final (tag, size, desktop, scale, lang) in const [
    ('all_411', Size(411, 891), false, 1.0, 'ru'),
    ('all_360_x16', Size(360, 800), false, 1.6, 'ru'),
    ('all_411_ar', Size(411, 891), false, 1.0, 'ar'),
    ('all_tablet', Size(1280, 800), true, 1.0, 'ru'),
  ]) {
    testWidgets('menu $tag', (tester) async {
      catchOverflow(tag);
      final db = (await tester.runAsync(() => seed(accounts: 3, custom: 2, unread: const [7, 0, 1234])))!;
      await pumpShell(tester, db: db, prefs: await prefsOf(), size: size, desktop: desktop, textScale: scale, lang: lang);
      ProviderScope.containerOf(tester.element(find.byType(Scaffold).first)).read(allAccountsModeProvider.notifier).state = true;
      await settle(tester);
      if (size.shortestSide < 700) await openMenu(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/menu_$tag.png'));
      expect(errors, isEmpty);
      await done(tester, db);
    });
  }

  // Свой набор: умных папок нет, разделы разного размера, свой порядок;
  // настройка «Избранного» — сверху и ниже.
  for (final (tag, prefs) in const [
    ('sections', {
      'drawer_sections_hidden': ['smart'],
      'drawer_quick_hidden': ['triage', 'myDay', 'board', 'tasks', 'unread', 'flagged', 'vip', 'attachments'],
      'drawer_quick_on_contacts': true,
      'drawer_fav_order': ['allMail', 'contacts', 'assignments', 'notes', 'fileHub'],
    }),
    ('sizes', {
      'drawer_favorites_merged_v1': true,
      'drawer_fav_icon_only': ['board', 'myDay', 'notes', 'tasks', 'smart:preset_flagged'],
    }),
  ]) {
    testWidgets('menu $tag', (tester) async {
      catchOverflow(tag);
      final db = (await tester.runAsync(() => seed(accounts: 2, custom: 3)))!;
      await pumpShell(tester, db: db, prefs: await prefsOf({...prefs}), size: const Size(411, 891));
      await openMenu(tester);
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/menu_$tag.png'));
      if (tag == 'sizes') {
        await tester.tap(find.byTooltip('Настроить избранное'));
        await settle(tester);
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/menu_editor.png'));
        for (var i = 0; i < 2; i++) {
          await tester.drag(find.byKey(const ValueKey('favSwitch_smart:preset_flagged')).hitTestable(), Offset(0, i == 0 ? -250 : -560));
          await settle(tester);
        }
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/menu_editor_2.png'));
      }
      expect(errors, isEmpty);
      await done(tester, db);
    });
  }
}

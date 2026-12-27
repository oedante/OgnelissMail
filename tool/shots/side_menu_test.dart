// Снимки бокового меню в настоящей оболочке: телефон, телефон боком,
// планшет, компьютер, крупный шрифт, арабский. Запуск:
//   flutter test --no-pub tool/shots/side_menu_test.dart --update-goldens
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';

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
}

// Плитки «Избранного» (1.10.3, просьба владельца 02.11.2026: «панелями в
// стиле пуска Windows 10», у каждого пункта — значок с подписью или только
// значок): ширина плитки, подпись, подсказка, число и нажатие.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart';
import 'package:ogneliss/widgets/common/tile_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('широкая — две клетки с подписью, маленькая — одна, без подписи', (tester) async {
    var tapped = '';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SizedBox(
          width: 304,
          child: TileGrid(items: [
            TileItem(id: 'allMail', icon: Icons.inbox, label: 'Вся почта', count: 12, onTap: () => tapped = 'allMail'),
            TileItem(id: 'flagged', icon: Icons.flag, label: 'С флажком', iconOnly: true, onTap: () => tapped = 'flagged'),
            const TileItem(id: 'vip', icon: Icons.star, label: 'VIP', iconOnly: true, selected: true),
          ]),
        ),
      ),
    ));
    final wide = tester.getSize(find.byKey(const ValueKey('tile_allMail')));
    final small = tester.getSize(find.byKey(const ValueKey('tile_flagged')));
    expect(wide.width, greaterThan(small.width * 2));
    expect(wide.height, small.height);
    // Широкая и обе маленькие — в одном ряду (4 клетки).
    expect(tester.getTopLeft(find.byKey(const ValueKey('tile_vip'))).dy,
        tester.getTopLeft(find.byKey(const ValueKey('tile_allMail'))).dy);
    expect(find.text('Вся почта'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('С флажком'), findsNothing);
    expect(find.byTooltip('С флажком'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('tile_flagged')));
    expect(tapped, 'flagged');
    await tester.tap(find.byKey(const ValueKey('tile_allMail')));
    expect(tapped, 'allMail');
  });

  // 27.12.2026 (владелец: «панели разные по длине»): широкие — одной длины при
  // любой ширине панели, свободную клетку занимает маленькая.
  testWidgets('широкие плитки одной длины, колонок — чётное число', (tester) async {
    TileItem tile(String id, {bool small = false}) => TileItem(id: id, icon: Icons.inbox, label: id, iconOnly: small);
    Future<void> grid(List<TileItem> items, double width) => tester.pumpWidget(MaterialApp(
          home: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: TileGrid(padding: EdgeInsets.zero, items: items))),
        ));
    Rect at(String id) => tester.getRect(find.byKey(ValueKey('tile_$id')));

    for (final width in [216.0, 280.0, 312.0, 336.0, 396.0]) {
      await grid([tile('a'), tile('b'), tile('c'), tile('s', small: true), tile('t', small: true), tile('d')], width);
      final wide = at('a').width;
      for (final id in ['b', 'c', 'd']) {
        expect(at(id).width, moreOrLessEquals(wide), reason: '$id при $width');
      }
      expect(at('t').width, moreOrLessEquals(at('s').width));
      expect(wide, moreOrLessEquals(at('s').width * 2 + 6));
    }

    // Узкая панель: ряды — две широкие; широкая и две маленькие.
    await grid([tile('a'), tile('b'), tile('c'), tile('s', small: true), tile('t', small: true)], 312);
    expect(at('b').right, moreOrLessEquals(312));
    expect(at('t').right, moreOrLessEquals(312));
    expect(at('s').top, at('c').top);

    // Широкая, маленькая, широкая: в свободную клетку — следующая маленькая.
    await grid([tile('a'), tile('s', small: true), tile('b'), tile('t', small: true)], 280);
    expect(at('t').top, at('a').top);
    expect(at('t').right, moreOrLessEquals(280));
    expect(at('b').top, greaterThan(at('a').top));
    expect(tester.takeException(), isNull);
  });

  test('выбор «только значок» сохраняется', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    final key = FavoriteIconOnlyNotifier.folderKey('a1', 'INBOX/Проекты');
    await c.read(favoriteIconOnlyProvider.notifier).set(key, true);
    await c.read(favoriteIconOnlyProvider.notifier).set('flagged', true);
    await c.read(favoriteIconOnlyProvider.notifier).set('flagged', false);
    // Разделы приложения — маленькими, пока их не сделают широкими.
    expect(c.read(favoriteIconOnlyProvider), {...favoriteSections, key});
    await c.read(favoriteIconOnlyProvider.notifier).set('contacts', false);
    final again = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(again.dispose);
    expect(again.read(favoriteIconOnlyProvider), {...favoriteSections, key}..remove('contacts'));
  });

  // 1.10.5 (просьба владельца 03.11.2026): порядок плиток — свой.
  test('порядок плиток: сохранённый, новые — рядом с обычной соседкой', () async {
    const items = ['allMail', 'unread', 'flagged', 'folder:a/INBOX', 'settings'];
    expect(orderFavorites(items, (s) => s, const []), items);
    expect(orderFavorites(items, (s) => s, const ['settings', 'folder:a/INBOX', 'allMail']),
        ['settings', 'folder:a/INBOX', 'allMail', 'unread', 'flagged']);
    // Ключи плиток, которых больше нет, не мешают.
    expect(orderFavorites(items, (s) => s, const ['gone', 'settings', 'folder:a/INBOX']),
        ['allMail', 'unread', 'flagged', 'settings', 'folder:a/INBOX']);
    // Обычный порядок: почта, умные папки, избранные папки, разделы.
    expect(orderFavorites(['notes', 'folder:a/x', 'contacts', 'smart:s1', 'allMail', 'group:g', 'allAccounts'], (s) => s, const []),
        ['group:g', 'allAccounts', 'allMail', 'smart:s1', 'folder:a/x', 'contacts', 'notes']);
    // Порядок сохранён до объединения: умные папки — рядом с почтой.
    expect(orderFavorites(['allMail', 'smart:s1', 'smart:s2', 'contacts', 'notes'], (s) => s, const ['notes', 'allMail', 'contacts']),
        ['notes', 'allMail', 'smart:s1', 'smart:s2', 'contacts']);

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    await c.read(favoriteOrderProvider.notifier).set(['settings', 'allMail']);
    final again = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(again.dispose);
    expect(again.read(favoriteOrderProvider), ['settings', 'allMail']);
    // Перетащили в другом ящике: его плитки — по-новому, папка первого ящика
    // остаётся на своём месте.
    await again.read(favoriteOrderProvider.notifier).set(['allMail', 'folder:a/x', 'settings']);
    await again.read(favoriteOrderProvider.notifier).set(['settings', 'folder:b/y', 'allMail']);
    expect(again.read(favoriteOrderProvider), ['settings', 'folder:a/x', 'folder:b/y', 'allMail']);
    await again.read(favoriteOrderProvider.notifier).reset();
    expect(again.read(favoriteOrderProvider), isEmpty);
  });
}


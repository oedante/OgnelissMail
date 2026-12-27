// Перенос прежнего бокового меню в одно «Избранное» (27.12.2026): умные
// папки и разделы приложения — его плитки, выбор пользователя сохраняется.
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart';
import 'package:ogneliss/features/mail/providers/smart_folders.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> start(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance())]);
    addTearDown(c.dispose);
    return c;
  }

  Set<String> enabled(ProviderContainer c) =>
      {for (final f in c.read(smartFoldersProvider)) if (f.enabled) f.id};

  String saved(Set<String> on) => jsonEncode([
        for (final p in SmartFolder.presets) p.copyWith(enabled: on.contains(p.id)).toJson(),
        const SmartFolder(id: 'own', name: 'Сметы', words: 'смета').toJson(),
      ]);

  test('размер разделов: не выбирали — маленькие; выбирали — свой выбор', () async {
    final fresh = await start({});
    expect(fresh.read(favoriteIconOnlyProvider), {...favoriteSections});

    final mailOnly = await start({'drawer_fav_icon_only': ['allMail']});
    expect(mailOnly.read(favoriteIconOnlyProvider), {'allMail', ...favoriteSections});

    // До ряда значков 26.12.2026 «Заметки» сделали маленькими, остальные
    // оставили широкими — так и вернулось.
    final own = await start({'drawer_fav_icon_only': ['notes']});
    expect(own.read(favoriteIconOnlyProvider), {'notes'});
  });

  test('раздел «Умные папки» был убран — плитки не появляются сами', () async {
    final c = await start({
      'drawer_sections_hidden': ['smart', 'folders'],
      'smart_folders_v1': saved({'preset_unread', 'preset_flagged'}),
    });
    // Порядок чтения настроек неважен: первыми — умные папки.
    expect(enabled(c), isEmpty);
    expect(c.read(smartFoldersProvider).last.name, 'Сметы', reason: 'сами папки остаются');
    expect(c.read(hiddenDrawerSectionsProvider), {DrawerSection.folders});

    // Включили одну — после перезапуска она на месте: перенос один раз.
    await c.read(smartFoldersProvider.notifier).setEnabled('own', true);
    final again = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance())]);
    addTearDown(again.dispose);
    expect(enabled(again), {'own'});
  });

  test('убрано было «Избранное», умные папки оставлены — в «Избранном» только они', () async {
    final c = await start({
      'drawer_sections_hidden': ['favorites'],
      'drawer_quick_on_contacts': true,
      'smart_folders_v1': saved({'preset_unread'}),
    });
    expect(c.read(hiddenDrawerSectionsProvider), isEmpty);
    expect(enabled(c), {'preset_unread', 'own'});
    expect(c.read(hiddenQuickItemsProvider), {...DrawerQuickItem.values});
  });

  test('убрано всё — так и остаётся; ничего не убирали — умные папки видны', () async {
    final none = await start({'drawer_sections_hidden': ['smart', 'favorites']});
    expect(none.read(hiddenDrawerSectionsProvider), {DrawerSection.favorites});
    expect(enabled(none), isEmpty);

    final all = await start({'smart_folders_v1': saved({'preset_tome'})});
    expect(all.read(hiddenDrawerSectionsProvider), isEmpty);
    expect(enabled(all), {'preset_tome', 'own'});
    expect(all.read(hiddenQuickItemsProvider), isNot(contains(DrawerQuickItem.allMail)));
  });
}

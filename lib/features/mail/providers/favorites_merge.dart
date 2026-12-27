// lib/features/mail/providers/favorites_merge.dart
// «Умные папки» и разделы приложения — плитками «Избранного» (27.12.2026,
// предложение владельца: «объединить умные папки и избранное, чтобы не
// делить их»). Настройки прежнего меню переносятся один раз, чтобы меню
// осталось таким, каким его настроили:
//  · размер разделов: кто выбирал его сам (до ряда значков 26.12.2026) —
//    получает свой выбор обратно, остальным — маленькие плитки;
//  · раздел «Умные папки» был убран из меню — умные папки выключены
//    (в «Настроить избранное» их можно включить по одной);
//  · убрано было «Избранное», а умные папки оставлены — в «Избранном»
//    только они.
//
// Вызывается из провайдеров настроек меню перед чтением: какой из них
// прочитан первым, неважно.

import 'dart:async' show unawaited;
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'drawer_prefs.dart';
import 'smart_folders.dart' show SmartFolder, SmartFoldersNotifier;

/// Перенос сделан. Копия настроек из прежней версии его не содержит — после
/// восстановления перенос повторяется (BackupService).
const favoritesMergedKey = 'drawer_favorites_merged_v1';

/// Прежнее имя раздела «Умные папки» в списке убранных.
const _smartSection = 'smart';

void mergeSmartIntoFavorites(SharedPreferences prefs) {
  if (prefs.getBool(favoritesMergedKey) ?? false) return;
  unawaited(prefs.setBool(favoritesMergedKey, true));

  final small = prefs.getStringList(FavoriteIconOnlyNotifier.prefKey) ?? const <String>[];
  if (!small.any(favoriteSections.contains)) {
    unawaited(prefs.setStringList(FavoriteIconOnlyNotifier.prefKey, [...small, ...favoriteSections]));
  }

  final hidden = prefs.getStringList(HiddenDrawerSectionsNotifier.prefKey) ?? const <String>[];
  if (hidden.contains(_smartSection)) {
    unawaited(prefs.setString(SmartFoldersNotifier.prefsKey, jsonEncode([
      for (final f in _folders(prefs)) f.copyWith(enabled: false).toJson(),
    ])));
    unawaited(prefs.setStringList(
        HiddenDrawerSectionsNotifier.prefKey, [for (final s in hidden) if (s != _smartSection) s]));
  } else if (hidden.contains(DrawerSection.favorites.name) && _folders(prefs).any((f) => f.enabled)) {
    unawaited(HiddenQuickItemsNotifier.hideAll(prefs));
    unawaited(prefs.setStringList(HiddenDrawerSectionsNotifier.prefKey,
        [for (final s in hidden) if (s != DrawerSection.favorites.name) s]));
  }
}

/// Сохранённые умные папки; ещё не сохранялись — предустановленные.
List<SmartFolder> _folders(SharedPreferences prefs) {
  try {
    if (prefs.getString(SmartFoldersNotifier.prefsKey) case final raw?) {
      return [for (final j in jsonDecode(raw) as List) ?SmartFolder.fromJson(j)];
    }
  } catch (_) {}
  return SmartFolder.presets;
}

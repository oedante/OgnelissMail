// lib/features/mail/providers/feed_folder_badge.dart
// Названия папок у писем в ленте — там, где в ленте письма из разных папок
// («Вся почта», поиск, умные папки).
//
// «Настройки → Лента и письма → Названия папок в ленте»: «Показывать» (по
// умолчанию, как было) или «Не показывать». 01.12.2026 (2.7.9, решение
// владельца): режимы со значками папок вместо названий (2.7.8) убраны —
// «показывать названия папок, не показывать названия папок».

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/providers/shared_prefs_provider.dart';

enum FolderBadgeMode { show, hide }

class FolderBadgeModeNotifier extends Notifier<FolderBadgeMode> {
  static const prefKey = 'feed_folder_badge';

  /// Значения 2.7.8: «allNames», «ownNames» (значки у стандартных папок) —
  /// теперь «Показывать»; «icons» (без названий) — «Не показывать».
  static FolderBadgeMode fromPref(String? v) => switch (v) {
        'hide' || 'icons' => FolderBadgeMode.hide,
        _ => FolderBadgeMode.show,
      };

  @override
  FolderBadgeMode build() => fromPref(ref.read(sharedPrefsProvider).getString(prefKey));

  Future<void> set(FolderBadgeMode v) async {
    state = v;
    await ref.read(sharedPrefsProvider).setString(prefKey, v.name);
  }
}

final folderBadgeModeProvider =
    NotifierProvider<FolderBadgeModeNotifier, FolderBadgeMode>(FolderBadgeModeNotifier.new);

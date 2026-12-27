// lib/features/mail/providers/feed_folder_badge.dart
// Названия папок у писем в ленте — там, где в ленте письма из разных папок
// («Вся почта», поиск, умные папки).
//
// «Настройки → Лента и письма → Названия папок в ленте»: «Показывать» (по
// умолчанию, как было) или «Не показывать». 01.12.2026 (2.7.9, решение
// владельца): режимы со значками папок вместо названий (2.7.8) убраны —
// «показывать названия папок, не показывать названия папок».
//
// «Входящие» не подписываются (27.12.2026, решение владельца): во «Всей
// почте» метка стояла почти у каждого письма и занимала место у текста.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/folder_model.dart' show FolderType;
import '../../../data/providers/database_provider.dart';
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

/// «Входящие» всех ящиков — по типу папки, а не по названию: у Exchange и
/// IMAP она бывает «Posteingang», «Boîte de réception»…
final inboxFolderKeysProvider = StreamProvider<Set<String>>((ref) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.folders)..where((f) => f.type.equals(FolderType.inbox.index)))
      .watch()
      .map((rows) => {for (final f in rows) inboxFolderKey(f.accountId, f.id)});
});

String inboxFolderKey(String accountId, String folderId) => '$accountId\n$folderId';

final folderBadgeModeProvider =
    NotifierProvider<FolderBadgeModeNotifier, FolderBadgeMode>(FolderBadgeModeNotifier.new);

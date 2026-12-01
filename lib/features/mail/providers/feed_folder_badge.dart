// lib/features/mail/providers/feed_folder_badge.dart
// Метка папки у письма в ленте (01.12.2026, просьба владельца: «будем
// менять основные папки на значки. И для вложенных папок или не относящихся
// к стандартным сделаем в настройках выбор»).
//
// Метка видна там, где в ленте письма из разных папок («Вся почта», поиск,
// умные папки). «Настройки → Лента и письма → Названия папок в ленте»:
//  1. «Названия всех папок» — как было до 01.12.2026;
//  2. «Названия только своих папок» (по умолчанию) — стандартные папки
//     (Входящие, Отправленные, Черновики, Архив, Спам, Корзина, Исходящие)
//     и служебные папки серверов (Журнал бесед, Заметки, Задачи…) —
//     значком, как в меню; свои — названием;
//  3. «Без названий» — стандартные и служебные — их значком, своя папка —
//     значком папки, вложенная — значком вложенной папки.
// Название остаётся подсказкой при наведении и для чтения с экрана.

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/utils/folder_icons.dart';
import '../../../data/models/folder_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../services/mail/special_folders.dart';

enum FolderBadgeMode { allNames, ownNames, icons }

class FolderBadgeModeNotifier extends Notifier<FolderBadgeMode> {
  static const prefKey = 'feed_folder_badge';

  @override
  FolderBadgeMode build() {
    final name = ref.read(sharedPrefsProvider).getString(prefKey);
    return FolderBadgeMode.values.where((v) => v.name == name).firstOrNull ?? FolderBadgeMode.ownNames;
  }

  Future<void> set(FolderBadgeMode v) async {
    state = v;
    await ref.read(sharedPrefsProvider).setString(prefKey, v.name);
  }
}

final folderBadgeModeProvider =
    NotifierProvider<FolderBadgeModeNotifier, FolderBadgeMode>(FolderBadgeModeNotifier.new);

/// Папка для метки: тип и вложенность (родитель — тоже папка ящика).
typedef FeedFolderShape = ({int type, bool nested});

/// Папки всех ящиков: «ящик|папка» → тип и вложенность. Новое значение —
/// только когда меняется сам состав папок (не счётчики непрочитанных).
final feedFolderShapesProvider = StreamProvider<Map<String, FeedFolderShape>>((ref) {
  final db = ref.watch(databaseProvider);
  return db
      .customSelect('SELECT id, account_id, type, parent_id FROM folders', readsFrom: {db.folders})
      .watch()
      .map((rows) {
        final ids = {for (final r in rows) '${r.read<String>('account_id')}|${r.read<String>('id')}'};
        return <String, FeedFolderShape>{
          for (final r in rows)
            '${r.read<String>('account_id')}|${r.read<String>('id')}': (
              type: r.read<int>('type'),
              nested: () {
                final p = r.readNullable<String>('parent_id');
                return p != null && p.isNotEmpty && ids.contains('${r.read<String>('account_id')}|$p');
              }(),
            ),
        };
      })
      .distinct(mapEquals);
});

/// Как показать папку письма: значок (null — названием) и вложенность.
class FeedFolderBadge {
  /// Значок вместо названия; null — показать название.
  final IconData? icon;

  /// Вложенная своя папка — перед значком стрелка вложенности.
  final bool nested;

  const FeedFolderBadge({this.icon, this.nested = false});

  static const name = FeedFolderBadge();

  /// [folderName] — название папки письма, [shape] — папка из базы (null —
  /// не нашлась: локальные «Исходящие», «Черновики» на телефоне).
  static FeedFolderBadge of(FolderBadgeMode mode, String folderName, FeedFolderShape? shape) {
    if (mode == FolderBadgeMode.allNames) return name;
    final type = shape != null && shape.type >= 0 && shape.type < FolderType.values.length
        ? FolderType.values[shape.type]
        : FolderType.custom;
    IconData? standard;
    if (type != FolderType.custom) {
      standard = folderTypeIcon(type);
    } else {
      final n = folderName.trim();
      final last = n.contains('/') ? n.substring(n.lastIndexOf('/') + 1) : n;
      final byName = SpecialFolders.typeByName(n) ??
          SpecialFolders.typeByName(last) ??
          (const {'inbox', 'входящие'}.contains(last.toLowerCase()) ? FolderType.inbox : null);
      if (byName != null) {
        standard = folderTypeIcon(byName);
      } else {
        final service = folderIconByName(n);
        if (service != AppIcons.folder) standard = service;
      }
    }
    if (standard != null) return FeedFolderBadge(icon: standard);
    if (mode == FolderBadgeMode.ownNames) return name;
    return FeedFolderBadge(icon: AppIcons.folder, nested: shape?.nested ?? false);
  }
}

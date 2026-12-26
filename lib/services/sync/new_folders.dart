// lib/services/sync/new_folders.dart
// Новые папки ящика, который уже подключён (отзыв пользователя 26.12.2026:
// «я вчера переделал папки на работе, а в приложении просто удалились папки
// и всё»; у новых папок обновление было выключено).
//
// При подключении ящика Exchange обновляются только основные папки: в своих
// годами копятся десятки тысяч писем, их включают в «Синхронизации папок».
// То же умолчание получали и папки, появившиеся на сервере позже. Человек
// перестроил папки в Outlook — прежние (включённые) исчезли, а новые пришли
// выключенными и, если выключенные скрыты, даже не показывались в меню.
//
// Теперь папка, появившаяся после подключения:
//  · создана заново под тем же именем (сервер дал ей другой номер) —
//    получает выбор прежней, включён он или выключен;
//  · лежит в своей папке — как эта папка;
//  · остальные — включены, если в ящике обновляется хоть одна своя папка
//    или своих папок раньше не было; если человек оставил все свои папки
//    выключенными — выключены, как и они.
// Папки в «Удалённых», «Нежелательной почте» и других особых папках (кроме
// «Входящих») остаются с умолчанием сервера.

import '../../data/models/folder_model.dart';

/// Папка, известная телефону до обновления списка.
typedef KnownFolder = ({String id, String? parentId, String name, FolderType type, bool isSynced});

/// Выбор для новой папки: обновлять ли её и id прежней папки с тем же
/// именем, которую она заменила (null — такой не было).
typedef NewFolderChoice = ({bool isSynced, String? replaces});

/// Выбор для папок из [server], которых нет в [known]. Пусто — ящик только
/// подключают (действуют умолчания сервера).
Map<String, NewFolderChoice> chooseNewFolders(List<KnownFolder> known, List<FolderModel> server) {
  if (known.isEmpty) return const {};
  final knownById = {for (final k in known) k.id: k};
  final serverById = {for (final f in server) f.id: f};
  final fresh = [for (final f in server) if (!knownById.containsKey(f.id)) f];
  if (fresh.isEmpty) return const {};

  String norm(String s) => s.trim().toLowerCase();
  final gone = <String, List<KnownFolder>>{};
  for (final k in known) {
    if (k.type == FolderType.custom && !serverById.containsKey(k.id)) (gone[norm(k.name)] ??= []).add(k);
  }

  // Прежняя папка с тем же именем: в той же родительской папке, а если
  // такая одна на весь ящик — в любой (папку перенесли). Двум новым папкам
  // одна прежняя не достаётся.
  final replaces = <String, KnownFolder>{};
  void take(FolderModel f, KnownFolder? k) {
    if (k == null) return;
    replaces[f.id] = k;
    gone[norm(f.displayName)]?.remove(k);
  }

  final own = [for (final f in fresh) if (f.type == FolderType.custom) f];
  for (final f in own) {
    take(f, gone[norm(f.displayName)]?.where((k) => k.parentId == f.parentId).firstOrNull);
  }
  final byName = <String, int>{};
  for (final f in own) {
    if (!replaces.containsKey(f.id)) byName.update(norm(f.displayName), (n) => n + 1, ifAbsent: () => 1);
  }
  for (final f in own) {
    final name = norm(f.displayName);
    final left = gone[name];
    if (!replaces.containsKey(f.id) && byName[name] == 1 && left != null && left.length == 1) take(f, left.single);
  }

  final mine = [for (final k in known) if (k.type == FolderType.custom) k];
  final usesOwn = mine.isEmpty || mine.any((k) => k.isSynced);

  final done = <String, NewFolderChoice>{};
  final visiting = <String>{};
  bool resolve(FolderModel f) {
    final ready = done[f.id];
    if (ready != null) return ready.isSynced;
    var on = f.isSynced;
    final old = replaces[f.id];
    if (old != null) {
      on = old.isSynced;
    } else if (!on && f.type == FolderType.custom && visiting.add(f.id)) {
      final parent = f.parentId == null ? null : serverById[f.parentId];
      if (parent == null || parent.type == FolderType.inbox) {
        on = usesOwn;
      } else if (parent.type == FolderType.custom) {
        on = knownById[parent.id]?.isSynced ?? resolve(parent);
      }
    }
    done[f.id] = (isSynced: on, replaces: old?.id);
    return on;
  }

  for (final f in fresh) {
    resolve(f);
  }
  return done;
}

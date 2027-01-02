// lib/core/utils/just_added.dart
// Только что созданное человеком (02.01.2027): встреча, задача, заметка,
// контакт, поручение. Вернулся из окна создания — новая строка на пару
// мгновений подсвечена, её не приходится искать глазами (JustAddedGlow в
// widgets/ui/live_rows.dart). Отмечает тот, кто пишет запись в базу.

enum Added { event, task, note, contact, assignment }

abstract final class JustAdded {
  static final _at = <(Added, String), DateTime>{};

  /// Дольше строка уже не новость: прокрутили к ней потом — не светится.
  static const _fresh = Duration(seconds: 3);

  static void mark(Added kind, String id) {
    final now = DateTime.now();
    _at
      ..removeWhere((_, t) => now.difference(t) > _fresh)
      ..[(kind, id)] = now;
  }

  static bool has(Added kind, String id) {
    final t = _at[(kind, id)];
    return t != null && DateTime.now().difference(t) < _fresh;
  }
}

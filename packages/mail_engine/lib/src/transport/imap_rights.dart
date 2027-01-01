// packages/mail_engine/lib/src/transport/imap_rights.dart
// Права ящика на папку IMAP (RFC 4314, ответ MYRIGHTS): в общих папках
// Dovecot, SOGo, CommuniGate читать можно, а удалять — не всегда.

/// Права на папку — буквами, как их назвал сервер.
class ImapRights {
  const ImapRights(this.letters);
  final String letters;

  bool _has(String c) => letters.contains(c);

  /// Убрать письмо из папки: пометить и стереть (t и e). Сервер по старому
  /// RFC 2086 называет одну букву d; новый может добавить её к своим.
  bool get canRemove => RegExp('[ktxe]').hasMatch(letters) ? _has('t') && _has('e') : _has('d');

  /// Положить письмо в папку.
  bool get canInsert => _has('i');

  /// Менять «прочитано».
  bool get canSeen => _has('s');

  /// Менять остальные отметки (флажок).
  bool get canFlag => _has('w');

  /// Права из строки «* MYRIGHTS папка буквы»; null — другая строка.
  static ImapRights? parse(String line) {
    if (!RegExp(r'^\* MYRIGHTS ', caseSensitive: false).hasMatch(line)) return null;
    final m = RegExp(r'\s"?([a-z0-9]*)"?\s*$').firstMatch(line);
    return m == null ? null : ImapRights(m[1]!);
  }

  @override
  String toString() => letters;
}

/// На папку нет нужного права: действие не отправлялось, повторять нечего.
class ImapNoRight implements Exception {
  const ImapNoRight(this.action);

  /// Какое действие: remove, insert, seen, flag.
  final String action;

  @override
  String toString() => 'IMAP: у ящика нет права на действие с папкой ($action)';
}

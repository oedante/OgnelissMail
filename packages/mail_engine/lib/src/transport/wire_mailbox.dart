// packages/mail_engine/lib/src/transport/wire_mailbox.dart
// Папка IMAP по пути в том виде, в каком его прислал сервер (20.12.2026).
//
// Пути папок в приложении — Mailbox.encodedPath из LIST: modified UTF-7
// (RFC 3501, 5.1.3), «&BB4EQgQ,BEAEMAQyBDsENQQ9BD0ESwQ1-» вместо
// «Отправленные». enough_mail 3 кодирует путь-строку сам: selectMailboxByPath
// — весь путь, APPEND/COPY/MOVE с targetMailboxPath — последний сегмент.
// Готовый путь сервера закодировался бы второй раз («&» → «&-»), и
// кириллическая папка не открылась бы. Объект Mailbox enough_mail передаёт
// серверу как есть — поэтому везде папка по пути сервера, без
// раскодирования и обратного кодирования.

import 'package:enough_mail/enough_mail.dart';

extension WireMailboxPaths on ImapClient {
  /// Папка с путём [encodedPath] — как его прислал сервер в LIST.
  Mailbox wireMailbox(String encodedPath) {
    final sep = serverInfo.pathSeparator ?? '/';
    final i = sep.isEmpty ? -1 : encodedPath.lastIndexOf(sep);
    return Mailbox(
      encodedName: i < 0 ? encodedPath : encodedPath.substring(i + sep.length),
      encodedPath: encodedPath,
      // Изменяемый список: конструктор сам добавляет отметку INBOX.
      flags: <MailboxFlag>[],
      pathSeparator: sep,
    );
  }

  /// SELECT папки по пути сервера (вместо selectMailboxByPath).
  Future<Mailbox> selectWirePath(String encodedPath,
      {bool enableCondStore = false, QResyncParameters? qresync}) async {
    // Как в selectMailboxByPath: разделитель частей пути — из LIST.
    if (serverInfo.pathSeparator == null) await listMailboxes();
    return selectMailbox(wireMailbox(encodedPath), enableCondStore: enableCondStore, qresync: qresync);
  }
}

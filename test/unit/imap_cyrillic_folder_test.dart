// Папки с русскими именами (20.12.2026, переход на enough_mail 3).
//
// Путь папки в приложении — как его прислал сервер в LIST: modified UTF-7
// (RFC 3501, 5.1.3). enough_mail 3 кодирует путь-строку сам, и готовый путь
// закодировался бы второй раз («&BB4E…-» → «&-BB4E…-»): сервер ответил бы
// «нет такой папки». Приложение передаёт папку объектом с путём сервера
// (WireMailboxPaths). Сервер — поддельный (fake_imap_server.dart).

import 'package:enough_mail/enough_mail.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart' show EmailAddress;
import 'package:ogneliss/services/mail/imap/imap_service.dart';

import 'fake_imap_server.dart';

/// «Отправленные», «Архив/Счета» и «Удалённые» в modified UTF-7.
const _sentPath = '&BB4EQgQ,BEAEMAQyBDsENQQ9BD0ESwQ1-';
const _billsPath = '&BBAEQARFBDgEMg-/&BCEERwQ1BEIEMA-';
const _trashPath = '&BCMENAQwBDsENQQ9BD0ESwQ1-';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeImapServer srv;
  late ImapService imap;
  late FakeMailbox inbox;
  late FakeMailbox sent;
  late FakeMailbox bills;

  AccountModel account() => AccountModel(
        id: 'a1',
        type: AccountType.imap,
        email: 'me@example.com',
        displayName: 'Me',
        username: 'me@example.com',
        imapServer: '127.0.0.1',
        imapPort: srv.port,
        imapEncryption: EncryptionType.none,
        createdAt: DateTime(2026),
      );

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret'});
    imap = ImapService(SecureStorageService());
    ImapService.sentCopyWait = const Duration(milliseconds: 20);
    srv = FakeImapServer(caps: 'IMAP4rev1 IDLE UIDPLUS MOVE', capsAtLogin: true);
    inbox = srv.box('INBOX');
    sent = srv.box(_sentPath, listFlags: r'\Sent');
    srv.box('&BBAEQARFBDgEMg-');
    bills = srv.box(_billsPath);
    srv.box(_trashPath, listFlags: r'\Trash');
    await srv.start();
  });

  tearDown(() async {
    imap.dispose();
    await srv.close();
  });

  test('папка внутри папки: SELECT по пути сервера, письма загружаются', () async {
    bills.add('Счёт за декабрь');
    final d = await imap.syncFolderDelta(account(), folderId: _billsPath, backfill: 0);
    expect([for (final e in d.added) e.subject], ['Счёт за декабрь']);
    expect(srv.commands, contains('SELECT "$_billsPath"'));
    expect(srv.commands.where((c) => c.contains('&-')), isEmpty, reason: 'путь не закодирован второй раз');
  });

  test('перенос в русскую папку: UID MOVE по пути сервера', () async {
    final m = inbox.add('Чек');
    await imap.moveEmail(account(), fromFolderId: 'INBOX', toFolderId: _billsPath, uid: '${m.uid}');
    expect(inbox.messages, isEmpty);
    expect([for (final x in bills.messages) x.subject], ['Чек']);
    expect(srv.commands, contains('UID MOVE ${m.uid} "$_billsPath"'));
  });

  test('копия в русские «Отправленные»: APPEND по пути сервера', () async {
    final letter = ImapService.buildOutgoingMessage(
      fromName: 'Me',
      fromEmail: 'me@example.com',
      to: const [EmailAddress(email: 'anna@example.com', displayName: 'Anna')],
      subject: 'Test',
      bodyHtml: '<p>Hello</p>',
    );
    // С проверкой (как у Яндекса): ещё и SELECT «Отправленных» и поиск копии.
    await imap.saveSentCopy(account(), letter, verify: true);
    expect(sent.messages, hasLength(1));
    expect(sent.messages.single.flags, contains(MessageFlags.seen));
    expect(srv.commands.where((c) => c.startsWith('APPEND "$_sentPath" ')), hasLength(1));
    expect(srv.commands, contains('SELECT "$_sentPath"'));
    expect(srv.commands.where((c) => c.contains('&-')), isEmpty);
  });
}

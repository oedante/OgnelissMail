// Черновики в «Корзине» Gmail (замечание владельца 19.12.2026: «при
// написании письма в корзине мог появляться черновик или несколько
// черновиков»). Прежняя копия черновика удаляется безвозвратно: \Deleted +
// UID EXPUNGE. Gmail так письмо не стирает — делает то, что задано в
// настройках IMAP ящика (во «Всю почту» или в «Корзину»). Безвозвратно
// Gmail стирает только в самой «Корзине»: у Gmail (возможность X-GM-EXT-1)
// письмо переносится туда и стирается там. Другие серверы — как раньше.

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';

import 'fake_imap_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeImapServer srv;
  late ImapService imap;
  late FakeMailbox drafts;
  late FakeMailbox trash;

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

  Future<void> start(String caps) async {
    FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret'});
    imap = ImapService(SecureStorageService());
    srv = FakeImapServer(caps: caps, capsAtLogin: true);
    srv.box('INBOX');
    drafts = srv.box('[Gmail]/Drafts', listFlags: r'\Drafts');
    trash = srv.box('[Gmail]/Trash', listFlags: r'\Trash');
    await srv.start();
  }

  tearDown(() async {
    imap.dispose();
    await srv.close();
  });

  const gmail = 'IMAP4rev1 IDLE MOVE UIDPLUS X-GM-EXT-1';

  test('Gmail: прежняя копия черновика — через «Корзину» и стёрта там', () async {
    await start(gmail);
    final d = drafts.add('Черновик');
    await imap.deleteEmail(account(), folderId: '[Gmail]/Drafts', uid: '${d.uid}', hard: true);
    expect(drafts.messages, isEmpty);
    expect(trash.messages, isEmpty, reason: 'в «Корзине» не осталось');
    expect(srv.commands.where((c) => c.toUpperCase().startsWith('UID MOVE ')), hasLength(1));
    expect(srv.commands.where((c) => c.toUpperCase().startsWith('UID EXPUNGE ')), hasLength(1));
  });

  test('Gmail: копия без номера (по Message-ID) — тоже стёрта в «Корзине»', () async {
    await start(gmail);
    drafts.add('Черновик', messageId: '<draft.1@example.com>');
    await imap.deleteDraftByMessageId(account(), '<draft.1@example.com>');
    expect(drafts.messages, isEmpty);
    expect(trash.messages, isEmpty);
  });

  test('Gmail: обычное удаление — в «Корзину», как раньше', () async {
    await start(gmail);
    final d = drafts.add('Черновик');
    await imap.deleteEmail(account(), folderId: '[Gmail]/Drafts', uid: '${d.uid}');
    expect(drafts.messages, isEmpty);
    expect(trash.messages.single.subject, 'Черновик');
  });

  test('Gmail: «Удалить навсегда» в самой «Корзине» — без переноса', () async {
    await start(gmail);
    final t = trash.add('Старое');
    await imap.deleteEmail(account(), folderId: '[Gmail]/Trash', uid: '${t.uid}', hard: true);
    expect(trash.messages, isEmpty);
    expect(srv.commands.where((c) => c.toUpperCase().startsWith('UID MOVE ')), isEmpty);
  });

  test('не Gmail: безвозвратно в самой папке, без «Корзины»', () async {
    await start('IMAP4rev1 IDLE MOVE UIDPLUS');
    final d = drafts.add('Черновик');
    await imap.deleteEmail(account(), folderId: '[Gmail]/Drafts', uid: '${d.uid}', hard: true);
    expect(drafts.messages, isEmpty);
    expect(trash.messages, isEmpty);
    expect(srv.commands.where((c) => c.toUpperCase().startsWith('UID MOVE ')), isEmpty);
  });
}

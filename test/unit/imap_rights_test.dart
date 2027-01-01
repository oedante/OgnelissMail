// Права на общие папки IMAP (RFC 4314; B2, ТЗ I10 и RT08): запрещённое не
// отправляется, письмо остаётся на месте и не размножается в корзине.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart' show ImapNoRight, ImapRights;
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_imap_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const shared = 'shared/"Отдел"';
  const wire = 'shared/team';
  late FakeImapServer srv;
  late ImapService imap;
  late FakeMailbox team, trash;

  AccountModel account() => AccountModel(
      id: 'a1', type: AccountType.imap, email: 'me@example.com', displayName: 'Me', username: 'me@example.com',
      imapServer: '127.0.0.1', imapPort: srv.port, imapEncryption: EncryptionType.none, createdAt: DateTime(2026),
      syncDays: 0);

  Future<void> serve(String caps, {String? rights}) async {
    FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret'});
    imap = ImapService(SecureStorageService());
    srv = FakeImapServer(caps: 'IMAP4rev1 IDLE $caps', capsAtLogin: true);
    srv.box('INBOX');
    trash = srv.box('Trash', listFlags: r'\Trash');
    team = srv.box(wire)..rights = rights;
    await srv.start();
  }

  tearDown(() async {
    imap.dispose();
    await srv.close();
  });

  int asked() => srv.commands.where((c) => c.startsWith('MYRIGHTS')).length;
  bool sent(String what) => srv.commands.any((c) => c.contains(what));

  group('буквы прав', () {
    setUp(() => serve(''));
    test('новые и прежние серверы', () {
      expect(ImapRights.parse('* MYRIGHTS INBOX lrs')!.letters, 'lrs');
      expect(ImapRights.parse('* MYRIGHTS "$shared" lrswite')!.canRemove, isTrue);
      expect(ImapRights.parse('* MYRIGHTS "a b" ""')!.letters, '');
      expect(ImapRights.parse('* LIST () "/" a'), isNull);
      expect(const ImapRights('lrswipcda').canRemove, isTrue, reason: 'RFC 2086');
      expect(const ImapRights('lrswi').canRemove, isFalse);
      expect(const ImapRights('lrstd').canRemove, isFalse, reason: 'пометить можно, стереть — нет');
      expect(const ImapRights('lrw').canSeen, isFalse);
      expect(const ImapRights('lrs').canFlag, isFalse);
    });
  });

  test('сервер без MOVE: удалить нельзя — в корзину ничего не скопировано', () async {
    await serve('ACL', rights: 'lrs');
    final m = team.add('Отчёт');
    for (var i = 0; i < 3; i++) {
      await expectLater(imap.deleteEmail(account(), folderId: wire, uid: '${m.uid}'), throwsA(isA<ImapNoRight>()));
    }
    expect(trash.messages, isEmpty);
    expect(team.messages, hasLength(1));
    expect(sent('COPY'), isFalse);
    expect(asked(), 1, reason: 'права запоминаются на 10 минут');
    // «Прочитано» можно, флажок — нет.
    await imap.markAsRead(account(), folderId: wire, uid: '${m.uid}', isRead: true);
    expect(m.flags, {r'\Seen'});
    await expectLater(
        imap.flagEmail(account(), folderId: wire, uid: '${m.uid}', isFlagged: true), throwsA(isA<ImapNoRight>()));
  });

  test('положить нельзя — письмо не уходит; все права и сервер без ACL — как раньше', () async {
    await serve('ACL MOVE UIDPLUS', rights: 'lrste');
    final inbox = srv.boxes['INBOX']!;
    final a = inbox.add('Своё');
    await expectLater(imap.moveEmail(account(), fromFolderId: 'INBOX', toFolderId: wire, uid: '${a.uid}'),
        throwsA(isA<ImapNoRight>()));
    expect(inbox.messages, hasLength(1));
    final b = team.add('Общее');
    await imap.deleteEmail(account(), folderId: wire, uid: '${b.uid}');
    expect(trash.messages.map((m) => m.subject), ['Общее']);
    expect(srv.commands, isNot(contains('MYRIGHTS "INBOX"')));
  });

  test('сервер прав не называет или отказал — действие идёт', () async {
    await serve('MOVE UIDPLUS', rights: 'l');
    final a = team.add('Раз');
    await imap.deleteEmail(account(), folderId: wire, uid: '${a.uid}');
    expect(asked(), 0);
    srv.caps = '${srv.caps} ACL';
    srv.failOn.add('MYRIGHTS');
    imap.dispose();
    imap = ImapService(SecureStorageService());
    final b = team.add('Два');
    await imap.deleteEmail(account(), folderId: wire, uid: '${b.uid}');
    expect(asked(), 2, reason: 'папка письма и корзина');
    expect(trash.messages, hasLength(2));
  });

  for (final caps in ['ACL', 'ACL MOVE UIDPLUS CONDSTORE']) {
    test('удалили без права — письмо возвращается при следующей проверке ($caps)', () async {
      await serve(caps, rights: 'lrs');
      team
        ..add('Первое')
        ..add('Второе');
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me',
          username: 'me@example.com', createdAt: DateTime(2026), syncDays: const Value(0)));
      for (final (id, type) in [(wire, FolderType.custom), ('Trash', FolderType.trash)]) {
        await db.into(db.folders).insert(FoldersCompanion.insert(
            id: id, accountId: 'a1', displayName: id, type: Value(type.index)));
      }
      final c = ProviderContainer(overrides: [
        imapServiceProvider.overrideWithValue(imap),
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
      ]);
      await c.read(accountsProvider.notifier).reload();
      const folder = FolderModel(id: wire, accountId: 'a1', displayName: wire, type: FolderType.custom, serverPath: wire);
      final sync = c.read(syncServiceProvider);
      Future<Set<String>> ids() async => {for (final e in await db.select(db.emails).get()) e.id};
      await sync.syncSingleFolder(account(), folder);
      await sync.syncSingleFolder(account(), folder);
      expect(await ids(), {'$wire:1', '$wire:2'});

      await (db.delete(db.emails)..where((e) => e.id.equals('$wire:1'))).go();
      await sync.enqueueOperation(
          accountId: 'a1', operationType: 'delete', targetId: '$wire:1', payload: {'folderId': wire, 'hard': false});
      await sync.syncSingleFolder(account(), folder);
      expect(await db.select(db.syncQueue).get(), isEmpty, reason: 'повторять нечего');
      expect(await ids(), {'$wire:1', '$wire:2'});
      expect(trash.messages, isEmpty);
      c.dispose();
      await db.close();
    });
  }
}

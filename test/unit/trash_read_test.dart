// Удалённое письмо — в «Корзине» прочитанным (26.12.2026, просьба на
// форуме), «В спам» — тоже (27.12.2026): папки не копят счётчик. Отправитель, просивший
// уведомление о прочтении, ложного «прочитано» не получает.

import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show accountsProvider;
import 'package:ogneliss/services/mail/email_actions_service.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Imap extends ImapService {
  _Imap() : super(SecureStorageService());
  final calls = <String>[];
  bool offline = false;

  Future<void> _call(String what) async {
    if (offline) throw Exception('нет сети');
    calls.add(what);
  }

  @override
  Future<void> markAsRead(AccountModel account, {required String folderId, required String uid, required bool isRead}) =>
      _call('read $uid=$isRead');
  @override
  Future<void> deleteEmail(AccountModel account, {required String folderId, required String uid, bool hard = false}) =>
      _call('delete $uid${hard ? ' hard' : ''}');
  @override
  Future<void> moveEmail(AccountModel account,
          {required String fromFolderId, required String toFolderId, required String uid}) =>
      _call('move $uid → $toFolderId');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late ProviderContainer c;
  late _Imap imap;
  final acc = AccountModel(
      id: 'a', type: AccountType.imap, email: 'me@example.com', displayName: 'Я', username: 'me@example.com', createdAt: DateTime(2026));

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a', type: AccountType.imap.index, email: acc.email, displayName: 'Я', username: acc.email, createdAt: DateTime(2026)));
    for (final (id, type) in [('INBOX', FolderType.inbox), ('Trash', FolderType.trash), ('Spam', FolderType.junk), ('Work', FolderType.custom)]) {
      await db.into(db.folders)
          .insert(FoldersCompanion.insert(id: id, accountId: 'a', displayName: id, type: Value(type.index)));
    }
    Future<void> mail(String id, String folder, {bool read = false, bool receipt = false}) =>
        db.into(db.emails).insert(EmailsCompanion.insert(
            id: id,
            accountId: 'a',
            folderId: folder,
            fromEmail: 'x@example.com',
            toRecipients: '[]',
            subject: id,
            receivedAt: DateTime(2026, 12, 1),
            isRead: Value(read),
            readReceiptRequested: Value(receipt)));
    await mail('INBOX:1', 'INBOX');
    await mail('INBOX:2', 'INBOX', read: true);
    await mail('INBOX:3', 'INBOX', receipt: true);
    await mail('Trash:4', 'Trash');
    imap = _Imap();
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      imapServiceProvider.overrideWithValue(imap),
    ]);
    c.read(accountsProvider);
    for (var i = 0; i < 50 && c.read(accountsProvider).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  EmailActionsService actions() => c.read(emailActionsProvider);

  test('непрочитанное — «прочитано», потом удаление', () async {
    await actions().delete(acc, 'INBOX:1', 'INBOX');
    expect(imap.calls, ['read INBOX:1=true', 'delete INBOX:1']);
  });

  test('прочитанное, безвозвратное и уже в «Корзине» — только удаление', () async {
    await actions().delete(acc, 'INBOX:2', 'INBOX');
    await actions().delete(acc, 'INBOX:1', 'INBOX', hard: true);
    await actions().delete(acc, 'Trash:4', 'Trash');
    expect(imap.calls, ['delete INBOX:2', 'delete INBOX:1 hard', 'delete Trash:4']);
  });

  test('отправитель просил уведомление о прочтении — письмо остаётся непрочитанным', () async {
    await actions().delete(acc, 'INBOX:3', 'INBOX');
    expect(imap.calls, ['delete INBOX:3']);
  });

  test('перенос в «Корзину» — тоже прочитанным; в другую папку — как есть', () async {
    await actions().moveTo(acc, 'INBOX:3', 'INBOX', 'Work');
    await actions().moveTo(acc, 'INBOX:1', 'INBOX', 'Trash');
    expect(imap.calls, ['move INBOX:3 → Work', 'read INBOX:1=true', 'move INBOX:1 → Trash']);
    expect((await db.getEmailById('INBOX:1', accountId: 'a'))!.isRead, isTrue);
    expect((await db.getEmailById('INBOX:3', accountId: 'a'))!.isRead, isFalse);
  });

  test('«В спам» — прочитанным; просившему уведомление и по отметке сервера — как есть', () async {
    await actions().moveTo(acc, 'INBOX:2', 'INBOX', 'Spam');
    await actions().moveTo(acc, 'INBOX:3', 'INBOX', 'Spam');
    await actions().moveTo(acc, 'INBOX:1', 'INBOX', 'Spam', keepUnread: true);
    expect(imap.calls, ['move INBOX:2 → Spam', 'move INBOX:3 → Spam', 'move INBOX:1 → Spam']);
    expect((await db.getEmailById('INBOX:1', accountId: 'a'))!.isRead, isFalse);
    imap.calls.clear();
    await actions().moveTo(acc, 'INBOX:1', 'INBOX', 'Spam');
    expect(imap.calls, ['read INBOX:1=true', 'move INBOX:1 → Spam']);
    expect((await db.getEmailById('INBOX:1', accountId: 'a'))!.isRead, isTrue);
  });

  test('без связи — «В спам» ждёт в очереди с отметкой', () async {
    imap.offline = true;
    await actions().moveTo(acc, 'INBOX:1', 'INBOX', 'Spam');
    final q = await db.select(db.syncQueue).get();
    expect((jsonDecode(q.single.payloadJson) as Map)['markRead'], isTrue);
  });

  test('без связи — отметка ждёт в очереди вместе с удалением', () async {
    imap.offline = true;
    await actions().delete(acc, 'INBOX:1', 'INBOX');
    await actions().delete(acc, 'INBOX:2', 'INBOX');
    final q = {for (final o in await db.select(db.syncQueue).get()) o.targetId: jsonDecode(o.payloadJson) as Map};
    expect(q['INBOX:1']!['markRead'], isTrue);
    expect(q['INBOX:2']!.containsKey('markRead'), isFalse);
  });
}

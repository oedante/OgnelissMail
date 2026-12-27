// Лента после удаления свайпом (21.12.2026, отзыв: «после второго свайпа
// список передёргивается и появляется значок непрочитанного»).
//
// Второе удаление сразу выполняет первое (EmailUndoManager), и по
// завершении письмо снималось со скрытия показом последней выборки ленты.
// Поток ленты — не чаще раза в 250 мс, и у быстрого сервера эта выборка была
// ещё до переноса: удалённое письмо на мгновение возвращалось в ленту.
// Заодно: после догрузки ленты во время синхронизации изменения из базы
// переставали доходить до ленты (остановленный таймер оставался в поле).

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/folder_model.dart' show FolderType;
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late ProviderContainer c;
  late StateNotifierProvider<EmailsNotifier, EmailListState> provider;
  final seen = <List<String>>[];
  final base = DateTime(2026, 12, 21, 12);

  Future<void> addEmail(String id, {required int minutesAgo}) => db.into(db.emails).insert(EmailsCompanion.insert(
        id: id,
        accountId: 'a',
        folderId: 'in',
        fromEmail: 'sender@example.com',
        toRecipients: '[]',
        subject: 'Письмо $id',
        conversationId: Value('c-$id'),
        receivedAt: base.subtract(Duration(minutes: minutesAgo)),
      ));

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final acc = AccountModel(
        id: 'a', type: AccountType.imap, email: 'me@example.com', displayName: 'Я', username: 'me', createdAt: DateTime(2026));
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
    await db.into(db.folders).insert(
        FoldersCompanion.insert(id: 'in', accountId: 'a', displayName: 'Входящие', type: Value(FolderType.inbox.index)));
    await db.into(db.folders).insert(
        FoldersCompanion.insert(id: 'bin', accountId: 'a', displayName: 'Удалённые', type: Value(FolderType.trash.index)));
    for (var i = 0; i < 40; i++) {
      await addEmail('m$i', minutesAgo: i);
    }
    provider = StateNotifierProvider<EmailsNotifier, EmailListState>((ref) => EmailsNotifier(
          ref: ref,
          db: db,
          account: acc,
          accounts: [acc],
          folderId: 'in',
          isUnified: false,
          allAccountsMode: false,
          groupByConversation: false,
        ));
    c = ProviderContainer();
    seen.clear();
    final sub = c.listen(provider, (_, s) => seen.add([for (final e in s.emails) e.id]));
    await wait(400);
    addTearDown(() async {
      sub.close();
      c.dispose();
      await db.close();
    });
  });

  EmailModel row(String id) => c.read(provider).emails.firstWhere((e) => e.id == id);
  Future<void> moveToBin(String id) =>
      (db.update(db.emails)..where((e) => e.id.equals(id))).write(const EmailsCompanion(folderId: Value('bin')));

  test('удалённое письмо не возвращается в ленту, пока лента не получила свежую выборку', () async {
    final n = c.read(provider.notifier);
    final first = row('m0');
    final second = row('m1');
    n.hideLocally(first);
    n.hideLocally(second);
    // Второе удаление выполнило первое: перенос в базе и сразу — «готово».
    seen.clear();
    await moveToBin('m0');
    n.unhideLocally(first);
    await wait(400);
    expect(seen.where((ids) => ids.contains('m0')), isEmpty, reason: 'm0 мелькнуло в ленте: $seen');
    expect(c.read(provider).emails.map((e) => e.id), isNot(contains('m0')));
    expect(c.read(provider).emails.map((e) => e.id), isNot(contains('m1')), reason: 'второе ещё ждёт «Вернуть»');
  });

  // 27.12.2026: при двух удалениях подряд первой приходит выборка, сделанная
  // до второго, — письмо в ней ещё на месте, и показывать его рано.
  test('выборка, сделанная до удаления, не возвращает письмо', () async {
    final n = c.read(provider.notifier);
    final first = row('m0');
    n.hideLocally(first);
    seen.clear();
    n.unhideLocally(first);
    await addEmail('new1', minutesAgo: -1); // выборка, где m0 ещё во «Входящих»
    await wait(400);
    expect(c.read(provider).emails.map((e) => e.id), contains('new1'));
    expect(seen.where((ids) => ids.contains('m0')), isEmpty, reason: 'm0 мелькнуло в ленте: $seen');
    await moveToBin('m0');
    await wait(2300); // и запасной таймер его не возвращает
    expect(seen.where((ids) => ids.contains('m0')), isEmpty, reason: 'm0 вернулось в ленту');
  });

  test('«Вернуть» — письмо в ленте сразу', () async {
    final n = c.read(provider.notifier);
    final first = row('m0');
    n.hideLocally(first);
    expect(c.read(provider).emails.map((e) => e.id), isNot(contains('m0')));
    n.unhideLocally(first, now: true);
    expect(c.read(provider).emails.map((e) => e.id), contains('m0'));
  });

  test('действие не изменило базу (сбой) — письмо возвращается само', () async {
    final n = c.read(provider.notifier);
    final first = row('m0');
    n.hideLocally(first);
    n.unhideLocally(first);
    expect(c.read(provider).emails.map((e) => e.id), isNot(contains('m0')));
    await wait(2300);
    expect(c.read(provider).emails.map((e) => e.id), contains('m0'));
  });

  test('после догрузки во время обновления лента получает изменения из базы', () async {
    final n = c.read(provider.notifier);
    expect(c.read(provider).hasMore, isTrue);
    // Изменение в базе — выборка ждёт паузы в 250 мс, и тут догрузка.
    await addEmail('new1', minutesAgo: -1);
    await wait(30);
    await n.loadNextPage();
    await wait(400);
    expect(c.read(provider).emails.map((e) => e.id), contains('new1'));
    // Следующее изменение тоже доходит до ленты.
    await addEmail('new2', minutesAgo: -2);
    await wait(600);
    expect(c.read(provider).emails.map((e) => e.id), contains('new2'));
  });
}

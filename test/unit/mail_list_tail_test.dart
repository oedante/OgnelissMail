// Лента дальше 2000 писем (22.12.2026, отзыв пользователя на форуме: «не
// получается загрузить письма старше одного года во „Входящих“, а в
// дополнительных папках загружается весь период»).
//
// Лента останавливалась на 2000 письмах (предел живого окна): во «Входящих»
// это около года, в других папках писем меньше — там видна вся история.
// Теперь дальше окна — «хвост» порциями по 500 писем, до мягкого предела
// (maxListRows), и в конце ленты — «более старые письма — через поиск».
// Проверяется: порядок без повторов и пропусков, новые письма сверху (в
// пределах запаса и больше него), удаление и отметка письма из «хвоста»,
// мягкий предел.

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart' show FolderType;
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late ProviderContainer c;
  late StateNotifierProvider<EmailsNotifier, EmailListState> provider;
  final base = DateTime(2026, 12, 22, 12);

  EmailsCompanion email(String id, int minutesAgo) => EmailsCompanion.insert(
        id: id,
        accountId: 'a',
        folderId: 'in',
        fromEmail: 'sender@example.com',
        toRecipients: '[]',
        subject: 'Письмо $id',
        conversationId: Value('c-$id'),
        receivedAt: base.subtract(Duration(minutes: minutesAgo)),
      );

  /// Письма m0 (самое новое) … m{n-1}.
  Future<void> addMany(int n, {String prefix = 'm', int from = 0}) =>
      db.batch((b) => b.insertAll(db.emails, [for (var i = 0; i < n; i++) email('$prefix${from + i}', from + i)]));

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  EmailListState st() => c.read(provider);
  List<String> ids() => [for (final e in st().emails) e.id];

  Future<void> until(bool Function() ok, {int ms = 8000}) async {
    for (var t = 0; t < ms && !ok(); t += 20) {
      await wait(20);
    }
  }

  /// Листать до конца ленты (или до [rows] писем).
  Future<void> scrollAll({int? rows}) async {
    final n = c.read(provider.notifier);
    for (var i = 0; i < 200; i++) {
      await until(() => !st().isLoadingMore && !st().isLoading);
      if (!st().hasMore || (rows != null && st().emails.length >= rows)) return;
      final before = st().emails.length;
      await n.loadNextPage();
      await until(() => st().emails.length > before || !st().hasMore);
    }
  }

  Future<void> open(int count) async {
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
    await addMany(count);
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
    final sub = c.listen(provider, (_, _) {});
    await until(() => !st().isLoading);
    addTearDown(() async {
      sub.close();
      c.dispose();
      await db.close();
    });
  }

  void expectInOrder(List<String> expected) {
    final got = ids();
    expect(got.toSet(), hasLength(got.length), reason: 'повторы в ленте');
    expect(got, expected);
  }

  test('дальше 2000 писем — порциями, по порядку, без повторов', () async {
    await open(2600);
    await scrollAll(rows: 2000);
    expect(st().emails, hasLength(2000));
    expect(st().hasMore, isTrue, reason: 'раньше лента здесь останавливалась');

    await c.read(provider.notifier).loadNextPage();
    await until(() => st().emails.length > 2000);
    expect(st().emails, hasLength(2300), reason: 'порция — 500 писем с запасом 200 внутри окна');
    await scrollAll();
    expectInOrder([for (var i = 0; i < 2600; i++) 'm$i']);
    expect(st().hasMore, isFalse);
    expect(st().limitReached, isFalse);
  });

  test('новые письма сверху: в пределах запаса и больше него — без пропусков', () async {
    await open(2600);
    await scrollAll();
    expect(st().emails, hasLength(2600));

    // Одно новое: окно сдвинулось на письмо — оно не потерялось на стыке.
    await db.into(db.emails).insert(email('n0', -1));
    await until(() => st().emails.length == 2601);
    expectInOrder(['n0', for (var i = 0; i < 2600; i++) 'm$i']);

    // Ещё 250 — сдвиг больше запаса: «хвост» перечитывается; конец ленты
    // догружается прокруткой.
    await db.batch((b) => b.insertAll(db.emails, [for (var i = 1; i <= 250; i++) email('n$i', -1 - i)]));
    await wait(3600);
    await scrollAll();
    expectInOrder([for (var i = 250; i >= 0; i--) 'n$i', for (var i = 0; i < 2600; i++) 'm$i']);
  });

  test('удаление и отметка письма из «хвоста»', () async {
    await open(2600);
    await scrollAll();
    final n = c.read(provider.notifier);
    final far = st().emails.firstWhere((e) => e.id == 'm2500');
    final edge = st().emails.firstWhere((e) => e.id == 'm1900'); // и в окне, и в «хвосте»

    // Удаление с «Отменить»: скрыто, перенесено, снято со скрытия. Ни на
    // мгновение письмо не возвращается: выборка, сделанная до второго
    // удаления, приходит уже после него (27.12.2026).
    final gone = <String>{}, back = <String>{};
    final watch = c.listen(provider, (_, s) => back.addAll([for (final e in s.emails) if (gone.contains(e.id)) e.id]));
    addTearDown(watch.close);
    for (final e in [far, edge]) {
      n.hideLocally(e);
      gone.add(e.id);
      await (db.update(db.emails)..where((x) => x.id.equals(e.id))).write(const EmailsCompanion(folderId: Value('bin')));
      n.unhideLocally(e);
      await wait(0);
    }
    await wait(400);
    expect(back, isEmpty, reason: 'удалённое письмо мелькнуло в ленте');
    expect(ids(), isNot(contains('m2500')));
    expect(ids(), isNot(contains('m1900')));
    expect(st().emails, hasLength(2598));

    // Отметка «прочитано» — сразу; следующая выборка окна её не сбрасывает.
    n.applyLocalFlags('m2400', isRead: true);
    await (db.update(db.emails)..where((x) => x.id.equals('m2400'))).write(const EmailsCompanion(isRead: Value(true)));
    await db.into(db.emails).insert(email('n0', -1));
    await until(() => st().emails.length == 2599);
    expect(st().emails.firstWhere((e) => e.id == 'm2400').isRead, isTrue);

    // И после перечитывания «хвоста» — то же.
    await wait(3600);
    expect(ids(), isNot(contains('m2500')));
    expect(st().emails.firstWhere((e) => e.id == 'm2400').isRead, isTrue);
    expect(st().emails, hasLength(2599));
  });

  test('мягкий предел: дальше — поиском', () async {
    await open(maxListRows + 600);
    await scrollAll();
    expect(st().emails, hasLength(maxListRows));
    expect(st().hasMore, isFalse);
    expect(st().limitReached, isTrue);
    expectInOrder([for (var i = 0; i < maxListRows; i++) 'm$i']);

    // Сброс ленты (поиск закрыт) — снова первые письма, без «хвоста».
    await c.read(provider.notifier).loadFirstPage();
    await until(() => st().emails.length <= 30);
    expect(st().emails, hasLength(30));
    expect(st().limitReached, isFalse);
  }, timeout: const Timeout(Duration(minutes: 3)));
}

// Поиск без пределов (22.12.2026, просьба владельца: «снять эти ограничения и
// догружать при прокрутке или по мере нахождения. Иначе получается, что
// старые письма вообще никогда не покажутся пользователю»).
//
// Раньше поиск показывал 100 самых новых совпадений на телефоне (по 50 на
// ящик в «Моих аккаунтах») и 50 с сервера. Теперь найденное догружается
// порциями при прокрутке. Проверяется: все совпадения по порядку и без
// повторов; лента не перескакивает — каждый показ продолжает предыдущий
// (письма двух ящиков и с сервера); «Сначала старые»; отбор по отправителю;
// порции поиска в базе.

import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/folder_model.dart' show FolderType;
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/mail/mail_search_query.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Сервер без сети: найденное — порциями из списка, считает запросы.
class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs) : super(SecureStorageService(), prefs);

  final hits = <String, List<EmailModel>>{};
  final asked = <({String account, int offset})>[];

  /// Ответ сервера приходит не сразу — как настоящий (24.12.2026).
  final delays = <String, Duration>{};

  /// Сервер отдаёт на любую порцию одно и то же и говорит, что есть ещё.
  bool stuck = false;

  @override
  Future<({List<EmailModel> emails, bool more, int next})> serverSearchPage(AccountModel account, String query,
      {int limit = 50, int offset = 0, MailSearchQuery? scoped}) async {
    asked.add((account: account.id, offset: offset));
    final all = hits[account.id] ?? const <EmailModel>[];
    final delay = delays[account.id];
    if (delay != null) await Future<void>.delayed(delay);
    if (stuck) return (emails: all, more: true, next: offset + limit);
    final end = offset + limit > all.length ? all.length : offset + limit;
    final page = offset >= all.length ? const <EmailModel>[] : all.sublist(offset, end);
    return (emails: page, more: end < all.length, next: end);
  }
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late ProviderContainer c;
  late _Engine engine;
  late StateNotifierProvider<EmailsNotifier, EmailListState> provider;
  final base = DateTime(2026, 12, 22, 12);
  // Все показанные ленты поиска — по порядку.
  late List<List<String>> shown;

  AccountModel acc(String id, [AccountType type = AccountType.imap]) => AccountModel(
      id: id, type: type, email: '$id@example.com', displayName: id, username: id, createdAt: DateTime(2026));

  EmailsCompanion email(String account, String id, int minutesAgo, {String subject = 'Отчёт', String from = 'boss@example.com'}) =>
      EmailsCompanion.insert(
        id: id,
        accountId: account,
        folderId: 'in-$account',
        fromEmail: from,
        toRecipients: '[]',
        subject: '$subject $id',
        conversationId: Value('c-$id'),
        receivedAt: base.subtract(Duration(minutes: minutesAgo)),
      );

  Future<void> wait(int ms) => Future<void>.delayed(Duration(milliseconds: ms));

  EmailListState st() => c.read(provider);
  List<String> ids() => [for (final e in st().emails) e.id];

  Future<void> until(bool Function() ok, {int ms = 8000}) async {
    for (var t = 0; t < ms && !ok(); t += 20) {
      await wait(20);
    }
  }

  /// Листать найденное до конца.
  Future<void> scrollAll() async {
    final n = c.read(provider.notifier);
    for (var i = 0; i < 200; i++) {
      await until(() => !st().isLoadingMore && !st().isLoading);
      if (!st().hasMore) return;
      final before = st().emails.length;
      await n.loadNextPage();
      await until(() => st().emails.length > before || !st().hasMore);
    }
  }

  Future<void> open(List<String> accounts, List<EmailsCompanion> rows,
      {MailSort sort = MailSort.dateNewest, AccountType type = AccountType.imap, List<String> group = const [], String? one}) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    engine = _Engine(prefs);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    for (final a in accounts) {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: a, type: type.index, email: '$a@example.com', displayName: a, username: a, createdAt: DateTime(2026)));
      await db.into(db.folders).insert(
          FoldersCompanion.insert(id: 'in-$a', accountId: a, displayName: 'Входящие', type: Value(FolderType.inbox.index)));
    }
    await db.batch((b) => b.insertAll(db.emails, rows));
    await db.rebuildFts();
    final all = [for (final a in accounts) acc(a, type)];
    provider = StateNotifierProvider<EmailsNotifier, EmailListState>((ref) => EmailsNotifier(
          ref: ref,
          db: db,
          account: one != null ? acc(one, type) : all.length == 1 ? all.first : null,
          accounts: all,
          folderId: all.length == 1 ? 'in-${all.first.id}' : null,
          isUnified: false,
          allAccountsMode: one == null && group.isEmpty && all.length > 1,
          groupAccountIds: group,
          groupByConversation: false,
          sortBy: sort,
        ));
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      mailEngineServiceProvider.overrideWithValue(engine),
    ]);
    shown = [];
    final sub = c.listen(provider, (_, s) {
      if (!s.isLoading) shown.add([for (final e in s.emails) e.id]);
    });
    await until(() => !st().isLoading);
    addTearDown(() async {
      sub.close();
      c.dispose();
      await db.close();
    });
  }

  Future<void> search(String q) async {
    shown.clear();
    await c.read(provider.notifier).search(q);
    await until(() => !st().isLoading);
  }

  /// Каждый показ продолжает предыдущий: строки не перескакивают, новые —
  /// только ниже показанных.
  void expectNoJumps(List<String> expected) {
    for (final s in shown) {
      expect(s, expected.sublist(0, s.length), reason: 'показ ${s.length} строк — не начало итоговой ленты');
    }
  }

  void expectAll(List<String> expected) {
    final got = ids();
    expect(got.toSet(), hasLength(got.length), reason: 'повторы в ленте');
    expect(got, expected);
    expect(st().hasMore, isFalse);
  }

  EmailModel hit(String id, int minutesAgo, {String account = 'a'}) => EmailModel(
        id: id,
        accountId: account,
        folderId: 'in-$account',
        from: const EmailAddress(email: 'boss@example.com'),
        to: const [],
        subject: 'Отчёт $id',
        receivedAt: base.subtract(Duration(minutes: minutesAgo)),
      );

  // Ревью 01.01.2027 (UI-04): где искать — видно и выбирается. В группе искался
  // только последний открытый ящик.
  group('место поиска', () {
    final rows = [email('a', 'a1', 1), email('b', 'b1', 2), email('c', 'c1', 3)];

    test('открыта группа — все её ящики и только они', () async {
      await open(['a', 'b', 'c'], rows, one: 'a', group: ['a', 'b']);
      await search('отчёт');
      expect(ids(), ['a1', 'b1']);
    });

    test('открыт один ящик — другие только по выбору; запрос тот же', () async {
      await open(['a', 'b', 'c'], rows, one: 'a');
      await search('отчёт');
      expect(ids(), ['a1']);
      c.read(mailSearchScopeProvider.notifier).state = (accountId: 'c', groupId: null);
      await search('отчёт');
      expect(ids(), ['c1']);
      c.read(mailSearchScopeProvider.notifier).state = (accountId: null, groupId: null);
      await search('отчёт');
      expect(ids(), ['a1', 'b1', 'c1']);
    });
  });

  test('больше 100 совпадений — догружаются при прокрутке, по порядку', () async {
    await open(['a'], [
      for (var i = 0; i < 450; i++) email('a', 'r$i', 2 * i),
      for (var i = 0; i < 100; i++) email('a', 'x$i', 2 * i + 1, subject: 'Счёт'),
    ]);
    await search('отчёт');
    expect(st().emails, hasLength(200), reason: 'первая порция на телефоне');
    expect(st().hasMore, isTrue, reason: 'раньше здесь было 100 писем и конец');
    await scrollAll();
    final expected = [for (var i = 0; i < 450; i++) 'r$i'];
    expectAll(expected);
    expectNoJumps(expected);
    // Сервер спрошен (там ничего) — один раз.
    expect(engine.asked, [(account: 'a', offset: 0)]);
  });

  test('«Мои аккаунты»: письма двух ящиков — вперемешку по дате, без перескоков', () async {
    await open(['a', 'b'], [
      for (var i = 0; i < 300; i++) email('a', 'a$i', 2 * i),
      for (var i = 0; i < 300; i++) email('b', 'b$i', 2 * i + 1),
    ]);
    await search('отчёт');
    expect(st().hasMore, isTrue);
    expect(st().emails.length, greaterThan(100), reason: 'раньше — по 50 с ящика');
    await scrollAll();
    final expected = [for (var i = 0; i < 300; i++) ...['a$i', 'b$i']];
    expectAll(expected);
    expectNoJumps(expected);
  });

  test('найденное на сервере — порциями при прокрутке, без копий найденного на телефоне', () async {
    await open(['a'], [for (var i = 0; i < 30; i++) email('a', 'r$i', i)]);
    engine.hits['a'] = [
      // Те же письма, что на телефоне, и ещё 120 более старых.
      for (var i = 0; i < 30; i++) hit('r$i', i),
      for (var i = 0; i < 120; i++) hit('s$i', 1000 + i),
    ];
    await search('отчёт');
    await until(() => engine.asked.isNotEmpty && !st().isLoadingMore);
    expect(st().hasMore, isTrue, reason: 'на сервере есть ещё');
    await scrollAll();
    final expected = [for (var i = 0; i < 30; i++) 'r$i', for (var i = 0; i < 120; i++) 's$i'];
    expectAll(expected);
    expectNoJumps(expected);
    expect([for (final a in engine.asked) a.offset], [0, 50, 100]);
    // Найденное на сервере — в базе (письмо открывается из неё).
    expect(await (db.select(db.emails)..where((e) => e.id.equals('s119'))).getSingleOrNull(), isNotNull);
  });

  test('«Сначала старые» — с самого старого, догрузка дальше по дате', () async {
    await open(['a'], [for (var i = 0; i < 260; i++) email('a', 'r$i', i)], sort: MailSort.dateOldest);
    await search('отчёт');
    expect(st().emails.first.id, 'r259');
    await scrollAll();
    final expected = [for (var i = 259; i >= 0; i--) 'r$i'];
    expectAll(expected);
    expectNoJumps(expected);
  });

  test('отбор по отправителю: все письма отправителя, не только 100 новых', () async {
    await open(['a'], [
      for (var i = 0; i < 300; i++) email('a', 'r$i', 2 * i, subject: 'Новости', from: 'news@example.com'),
      for (var i = 0; i < 300; i++) email('a', 'o$i', 2 * i + 1, subject: 'Новости', from: 'other@example.com'),
    ]);
    await search('from:news@example.com');
    await scrollAll();
    final expected = [for (var i = 0; i < 300; i++) 'r$i'];
    expectAll(expected);
    expectNoJumps(expected);
  });

  /// Бесконечный цикл микрозадач не даёт выполниться ничему другому — ни
  /// ответу сервера, ни таймеру теста (на телефоне это «Приложение не
  /// отвечает»). Здесь такой цикл обрывается ошибкой.
  Future<void> noSpin(Future<void> Function() body) async {
    var inTurn = 0;
    Object? spin;
    final beat = Timer.periodic(const Duration(milliseconds: 1), (_) => inTurn = 0);
    try {
      await runZonedGuarded(
        body,
        (e, st) => spin ??= e,
        zoneSpecification: ZoneSpecification(scheduleMicrotask: (self, parent, zone, f) {
          if (++inTurn > 200000) throw StateError('цикл микрозадач: приложение зависло бы');
          parent.scheduleMicrotask(zone, f);
        }),
      )?.timeout(const Duration(seconds: 20), onTimeout: () => spin ??= 'не дождались');
    } finally {
      beat.cancel();
    }
    expect(spin, isNull);
  }

  // 24.12.2026, отзыв владельца: «При поиске приложение зависло, выдало
  // черный экран и вылетело с ошибкой».
  test('на телефоне найдено мало, сервер ещё отвечает — приложение не зависает', () async {
    await open(['a'], [for (var i = 0; i < 3; i++) email('a', 'r$i', i)]);
    engine.delays['a'] = const Duration(milliseconds: 80);
    engine.hits['a'] = [for (var i = 0; i < 120; i++) hit('s$i', 1000 + i)];
    await noSpin(() async {
      await search('отчёт');
      await until(() => st().emails.length > 3);
    });
    expect(st().emails.length, greaterThan(15));
    await scrollAll();
    final expected = [for (var i = 0; i < 3; i++) 'r$i', for (var i = 0; i < 120; i++) 's$i'];
    expectAll(expected);
    expectNoJumps(expected);
    expect([for (final a in engine.asked) a.offset], [0, 50, 100]);
  });

  test('ничего не найдено на телефоне, один сервер отвечает раньше другого', () async {
    await open(['a', 'b'], []);
    engine.delays['a'] = const Duration(milliseconds: 20);
    engine.delays['b'] = const Duration(milliseconds: 300);
    engine.hits['a'] = [for (var i = 0; i < 4; i++) hit('a$i', 2 * i)];
    engine.hits['b'] = [for (var i = 0; i < 60; i++) hit('b$i', 2 * i + 1, account: 'b')];
    await noSpin(() async {
      await search('отчёт');
      await until(() => !st().hasMore || st().emails.length > 15);
    });
    await scrollAll();
    expect(ids(), hasLength(64));
    expect(st().hasMore, isFalse);
  });

  // Как у владельца: ящик Exchange (ActiveSync) отдаёт найденное «поисковыми»
  // копиями, часть писем есть и на телефоне; запрос дописывают, и на телефоне
  // остаётся меньше 15 писем.
  test('Exchange: запрос дописали, на телефоне осталось мало — без зависания и копий', () async {
    await open(['a'], [
      for (var i = 0; i < 40; i++) email('a', 'r$i', i * 10),
      for (var i = 0; i < 2; i++) email('a', 'z$i', 500 + i * 10, subject: 'Отчётность'),
    ], type: AccountType.activesync);
    EmailModel easHit(String id, String subject, int minutesAgo) => EmailModel(
          id: 'eas_$id',
          accountId: 'a',
          folderId: 'search',
          from: const EmailAddress(email: 'boss@example.com'),
          to: const [],
          subject: subject,
          receivedAt: base.subtract(Duration(minutes: minutesAgo)),
        );
    engine.delays['a'] = const Duration(milliseconds: 60);
    engine.hits['a'] = [
      for (var i = 0; i < 2; i++) easHit('z$i', 'Отчётность z$i', 500 + i * 10),
      for (var i = 0; i < 70; i++) easHit('s$i', 'Отчётность s$i', 2000 + i * 10),
    ];
    await noSpin(() async {
      await search('отчёт');
      await until(() => !st().isLoadingMore);
      await search('отчётность');
      await until(() => st().emails.length > 15 && !st().isLoadingMore);
    });
    await scrollAll();
    expectAll(['z0', 'z1', for (var i = 0; i < 70; i++) 'eas_s$i']);
  });

  test('прокрутка, пока сервер отвечает, — тоже без зависания', () async {
    await open(['a'], [for (var i = 0; i < 5; i++) email('a', 'r$i', i)]);
    engine.delays['a'] = const Duration(milliseconds: 100);
    engine.hits['a'] = [for (var i = 0; i < 5; i++) hit('s$i', 1000 + i)];
    await noSpin(() async {
      final done = search('отчёт');
      await until(() => engine.asked.isNotEmpty);
      for (var i = 0; i < 5; i++) {
        await c.read(provider.notifier).loadNextPage();
      }
      await done;
      await until(() => !st().hasMore);
    });
    expect(ids(), [for (var i = 0; i < 5; i++) 'r$i', for (var i = 0; i < 5; i++) 's$i']);
  });

  test('новый запрос, пока грузится порция прежнего, — новый поиск идёт до конца', () async {
    await open(['a'], [
      for (var i = 0; i < 3; i++) email('a', 'r$i', i),
      for (var i = 0; i < 3; i++) email('a', 'x$i', i, subject: 'Счёт'),
    ]);
    engine.delays['a'] = const Duration(milliseconds: 1500);
    engine.hits['a'] = [for (var i = 0; i < 6; i++) hit('s$i', 1000 + i)];
    await noSpin(() async {
      final first = c.read(provider.notifier).search('счёт');
      await until(() => engine.asked.isNotEmpty);
      engine.delays['a'] = const Duration(milliseconds: 20);
      await search('отчёт');
      await until(() => !st().hasMore);
      await first;
    });
    expect(ids(), [for (var i = 0; i < 3; i++) 'r$i', for (var i = 0; i < 6; i++) 's$i']);
  });

  test('сервер повторяет одну и ту же порцию — поиск заканчивается сам', () async {
    await open(['a'], []);
    engine.delays['a'] = const Duration(milliseconds: 5);
    engine.stuck = true;
    engine.hits['a'] = [for (var i = 0; i < 4; i++) hit('s$i', i)];
    await noSpin(() async {
      await search('отчёт');
      await until(() => !st().hasMore, ms: 4000);
    });
    expect(st().hasMore, isFalse);
    expect(ids(), hasLength(4));
    expect(engine.asked.length, lessThan(8), reason: 'без бесконечных запросов');
  });

  test('порции поиска в базе: граница, конец', () async {
    await open(['a'], [
      for (var i = 0; i < 450; i++) email('a', 'r$i', i),
      for (var i = 0; i < 50; i++) email('a', 'o$i', i, subject: 'Счёт', from: 'other@example.com'),
    ]);
    final got = <String>[];
    ({DateTime at, String id})? last;
    final pages = <int>[];
    while (true) {
      final p = await db.searchPage(accountId: 'a', query: 'отчёт', after: last, limit: 200);
      got.addAll([for (final r in p.rows) r.id]);
      pages.add(p.scanned);
      if (p.rows.isNotEmpty) expect(p.last, (at: p.rows.last.receivedAt, id: p.rows.last.id));
      last = p.last;
      if (p.scanned < 200) break;
    }
    expect(pages, [200, 200, 50]);
    expect(got, [for (var i = 0; i < 450; i++) 'r$i']);
    // Строки ленты — без текстов писем.
    final p = await db.searchPage(accountId: 'a', query: 'отчёт', limit: 1);
    expect(p.rows.single.bodyHtml, isNull);
    // С отправителем: в порции только его письма, просмотрено — сколько строк.
    final s = await db.searchPage(accountId: 'a', query: '', scoped: MailSearchQuery.parse('from:other'), limit: 200);
    expect(s.rows, hasLength(50));
    expect(s.scanned, 50);
  });

  // Ревью 2.11.1, п. 12: порция начиналась с «пропустить N строк», и письмо,
  // удалённое или пришедшее между порциями (синхронизация идёт и во время
  // поиска), сдвигало следующую — письма терялись. Порция продолжается после
  // последнего просмотренного письма (дата и номер).
  group('письма меняются между порциями', () {
    // По 20 писем с одной датой: порция кончается посреди одинаковых дат.
    List<EmailsCompanion> rows({String Function(int i)? from}) => [
          for (var i = 0; i < 150; i++)
            email('a', 'r${'$i'.padLeft(3, '0')}', 10 + i ~/ 20, from: from?.call(i) ?? 'boss@example.com'),
        ];

    Future<void> remove(Iterable<String> gone, {bool index = true}) async {
      for (final id in gone) {
        await (db.delete(db.emails)..where((e) => e.id.equals(id))).go();
        if (index) await db.removeEmailFts(id, accountId: 'a');
      }
    }

    Future<void> add(String id, int minutesAgo, {bool index = true}) async {
      await db.into(db.emails).insert(email('a', id, minutesAgo));
      if (index) {
        await db.indexEmailFts(emailId: id, accountId: 'a', subject: 'Отчёт $id', fromText: 'boss@example.com', body: '');
      }
    }

    for (final oldest in [false, true]) {
      for (final (name, query, scoped) in [
        ('по индексу', 'отчёт', null),
        ('по индексу с отправителем', '', MailSearchQuery.parse('from:boss отчёт')),
        ('по отправителю', '', MailSearchQuery.parse('from:boss')),
        ('запасной', 'отчёт', null),
      ]) {
        test('${oldest ? 'сначала старые' : 'сначала новые'}, $name', () async {
          // Первые 45 писем порядка — от другого: порции, пустые после
          // точного отбора, всё равно двигают поиск дальше.
          bool other(int i) => scoped != null && (oldest ? i >= 105 : i < 45);
          await open(['a'], rows(from: (i) => other(i) ? 'other@example.com' : 'boss@example.com'));
          final index = name != 'запасной';
          if (!index) await db.customStatement('DROP TABLE emails_fts');
          final all = await db.select(db.emails).get()
            ..sort((x, y) {
              final c = x.receivedAt.compareTo(y.receivedAt);
              final n = c != 0 ? c : x.id.compareTo(y.id);
              return oldest ? n : -n;
            });
          final expected = [
            for (final e in all)
              if (scoped == null || e.fromEmail.startsWith('boss')) e.id,
          ];
          final got = <String>[];
          ({DateTime at, String id})? last;
          for (var page = 0; page < 60; page++) {
            final p = await db.searchPage(
                accountId: 'a', query: query, scoped: scoped, after: last, limit: 7, oldestFirst: oldest);
            got.addAll([for (final r in p.rows) r.id]);
            if (p.scanned < 7) break;
            last = p.last;
            // Просмотренное (и само последнее письмо порции) удалено, а
            // раньше просмотренного места появилось новое.
            if (page.isEven) {
              await remove([last!.id, if (got.length > 3) got[got.length - 3]], index: index);
            } else {
              await add('new$page', oldest ? 1000 + page : page % 9, index: index);
            }
          }
          expect(got, expected);
        });
      }
    }

    test('лента: удалили показанное и пришло новое — ничего не потеряно', () async {
      await open(['a'], [for (var i = 0; i < 450; i++) email('a', 'r${'$i'.padLeft(3, '0')}', 10 + i ~/ 30)]);
      await search('отчёт');
      expect(st().hasMore, isTrue);
      final before = [for (var i = 0; i < 450; i++) 'r${'$i'.padLeft(3, '0')}'];
      await remove(ids().take(40).toList());
      await add('new', 0);
      await scrollAll();
      expect(ids().toSet().containsAll(before), isTrue);
      expect(ids(), hasLength(450));
    });
  });

  // Ревью 2.11.1, п. 11: поиск мимо индекса не видит текста и вложений, и
  // человек думал, что письма нет.
  group('индекс не отвечает', () {
    setUp(EmailsNotifier.debugResetRepair);

    Future<void> corrupt() => open(['a'], [
          email('a', 'r1', 1),
          email('a', 'r2', 2, subject: 'Счёт').copyWith(bodyPlain: const Value('внутри слово накладная')),
        ]);

    test('индекс удалён — создаётся заново, поиск повторяется и видит текст писем', () async {
      await corrupt();
      await db.customStatement('DROP TABLE emails_fts');
      await search('накладная');
      final n = c.read(provider.notifier);
      await until(() => ids().contains('r2'));
      expect(ids(), ['r2']);
      expect(st().searchLimited, isFalse);
      expect(await db.ftsBroken(), isFalse);
      await n.loadFirstPage();
    });

    test('восстановить нельзя — поиск честно ограничен; следующий поиск по целому индексу — нет', () async {
      await corrupt();
      // На месте индекса — таблица с тем же именем: запросы к ней не работают,
      // а создать индекс не даёт представление, которое её использует.
      await db.customStatement('ALTER TABLE emails_fts RENAME TO good_fts');
      await db.customStatement('CREATE VIEW emails_fts AS SELECT 1 AS x');
      await search('отчёт');
      await until(() => st().searchLimited);
      expect(ids(), ['r1'], reason: 'темы просмотрены');
      await wait(100);
      expect(st().searchLimited, isTrue);
      await db.customStatement('DROP VIEW emails_fts');
      await db.customStatement('ALTER TABLE good_fts RENAME TO emails_fts');
      await search('накладная');
      expect(st().searchLimited, isFalse);
      expect(ids(), ['r2']);
    });

    test('сбой одного запроса при целом индексе — индекс не трогается', () async {
      await corrupt();
      expect(await db.ftsBroken(), isFalse);
      await db.setFtsAttachmentsText('a', 'r1', 'текст вложения');
      await db.recreateFts();
      expect(await db.ftsAttachmentsText('a', 'r1'), '');
      final p = await db.searchPage(accountId: 'a', query: 'накладная', limit: 10);
      expect((p.rows.single.id, p.limited), ('r2', false));
    });
  });
}

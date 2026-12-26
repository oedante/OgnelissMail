// «Весь период» показывал письма только за последний год (16.12.2026, отзыв
// пользователя на форуме: «поставил период синхронизации „весь период“, но
// показывает только за последний год»).
//
// Письма старше прежнего периода (по умолчанию — год) сервер присылал, а
// приложение их не сохраняло; после расширения периода они уже не
// приходили. Проверяется:
//  · когда период считается расширенным (SyncService.periodWidened) и что
//    отметка периода папки — одна на расширение (ActiveSync и EWS загружают
//    папку заново один раз);
//  · IMAP: история догружается от самого старого письма на устройстве —
//    последняя порция у прежнего среза, загруженная и не сохранённая, не
//    теряется;
//  · IMAP, «весь период»: история, остановленная пределом в 10 000 писем на
//    папку (до 2.7.22), догружается один раз;
//  · IMAP: «дыра» в истории — письма у прежнего среза, потерянные, когда
//    период расширили ещё на 2.7.22 (22.12.2026, отзыв пользователя на
//    форуме: «не получается загрузить письма старше одного года во
//    „Входящих“»), — догружаются сверкой истории папки, один раз на период,
//    пачками по 200; на сервере с CONDSTORE — полным способом, пока не
//    догружены.

import 'package:drift/drift.dart' hide isNull, isNotNull;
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
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/sync/folder_load.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_imap_server.dart';

/// Как Яндекс: без CONDSTORE — каждый проход полным способом.
const _plain = 'IMAP4rev1 IDLE';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('расширение периода: больше дней или «весь период»', () {
    expect(SyncService.periodWidened(365, 0), isTrue);
    expect(SyncService.periodWidened(30, 0), isTrue);
    expect(SyncService.periodWidened(365, 730), isTrue);
    expect(SyncService.periodWidened(30, 365), isTrue);
    expect(SyncService.periodWidened(365, 30), isFalse);
    expect(SyncService.periodWidened(0, 365), isFalse, reason: 'со «всего периода» — сужение');
    expect(SyncService.periodWidened(0, 0), isFalse);
    expect(SyncService.periodWidened(365, 365), isFalse);
  });

  group('SyncService', () {
    late FakeImapServer srv;
    late ImapService imap;
    late AppDatabase db;
    late ProviderContainer c;
    late SharedPreferences prefs;

    const folder =
        FolderModel(id: 'INBOX', accountId: 'a1', displayName: 'INBOX', type: FolderType.custom, serverPath: 'INBOX');

    AccountModel account(int days) => AccountModel(
          id: 'a1',
          type: AccountType.imap,
          email: 'me@example.com',
          displayName: 'Me',
          username: 'me@example.com',
          imapServer: '127.0.0.1',
          imapPort: srv.port,
          imapEncryption: EncryptionType.none,
          createdAt: DateTime(2026),
          syncDays: days,
        );

    /// Ящик: [old] писем позапрошлого года, затем [fresh] свежих.
    Future<void> serve({required int old, required int fresh, String caps = _plain}) async {
      srv = FakeImapServer(caps: caps, capsAtLogin: true);
      final box = srv.box('INBOX');
      for (var i = 1; i <= old; i++) {
        box.add('Старое $i').internalDate = '01-Mar-2024 10:00:00 +0000';
      }
      for (var i = 1; i <= fresh; i++) {
        box.add('Свежее $i');
      }
      await srv.start();
    }

    Future<void> init(int days) async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me',
          username: 'me@example.com', createdAt: DateTime(2026), syncDays: Value(days)));
      await db.into(db.folders).insert(FoldersCompanion.insert(
          id: 'INBOX', accountId: 'a1', displayName: 'INBOX', type: Value(FolderType.custom.index)));
      c = ProviderContainer(overrides: [
        imapServiceProvider.overrideWithValue(imap),
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
      ]);
      await c.read(accountsProvider.notifier).reload();
    }

    Future<void> setDays(int days) async {
      await (db.update(db.accounts)..where((a) => a.id.equals('a1'))).write(AccountsCompanion(syncDays: Value(days)));
      await c.read(accountsProvider.notifier).reload();
    }

    Future<int> count() async => (await db.select(db.emails).get()).length;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret'});
      imap = ImapService(SecureStorageService());
    });

    tearDown(() async {
      c.dispose();
      await db.close();
      imap.dispose();
      await srv.close();
    });

    test('отметка периода папки (ActiveSync, EWS): одна на расширение; до 2.7.22 — год', () async {
      await serve(old: 0, fresh: 1);
      await init(365);
      final sync = c.read(syncServiceProvider);
      // Отметки ещё нет — папка загружалась с годом по умолчанию.
      expect(await sync.takePeriodWidened(account(365), folder), isFalse);
      expect(prefs.getInt('sync_period:a1:INBOX'), isNull);
      expect(await sync.takePeriodWidened(account(0), folder), isTrue);
      expect(prefs.getInt('sync_period:a1:INBOX'), 0);
      // Второй раз — уже загружается заново, не сначала.
      expect(await sync.takePeriodWidened(account(0), folder), isFalse);
      // Сужение — только отметка.
      expect(await sync.takePeriodWidened(account(30), folder), isFalse);
      expect(prefs.getInt('sync_period:a1:INBOX'), 30);
      expect(await sync.takePeriodWidened(account(730), folder), isTrue);
    });

    test('IMAP: год → весь период — письма старше года догружаются', () async {
      await serve(old: 140, fresh: 10);
      await init(365);
      final sync = c.read(syncServiceProvider);
      await sync.syncSingleFolder(account(365), folder);
      // Сервер отдал все 150, сохранены свежие; история «загружена».
      expect(await count(), 10);
      final st = ImapFolderState.fromJson(prefs.getString('imap_state:a1:INBOX'))!;
      expect(st.historyDone, isTrue);
      expect(st.minUid, 1, reason: 'нижняя граница окна — ниже сохранённых писем');

      await setDays(0);
      await sync.syncSingleFolder(account(0), folder);
      expect(await count(), 150);
      final after = ImapFolderState.fromJson(prefs.getString('imap_state:a1:INBOX'))!;
      expect(after.historyDone, isTrue);
      expect(after.syncDays, 0);
    });

    test('IMAP, весь период: история, остановленная пределом писем, догружается один раз', () async {
      await serve(old: 0, fresh: 150);
      await init(0);
      final sync = c.read(syncServiceProvider);
      await sync.syncSingleFolder(account(0), folder);
      expect(await count(), 150);
      // Как до 2.7.22 на большой папке: история «загружена» с UID 141,
      // ниже — ничего, отметки о снятом пределе нет.
      await (db.delete(db.emails)..where((e) => e.id.isNotIn([for (var u = 141; u <= 150; u++) 'INBOX:$u']))).go();
      final st = ImapFolderState.fromJson(prefs.getString('imap_state:a1:INBOX'))!;
      await prefs.setString('imap_state:a1:INBOX',
          '{"v":${st.uidValidity},"min":141,"max":${st.maxUid},"d":1,"days":0}');
      await prefs.remove('imap_all:a1:INBOX');
      expect(await count(), 10);

      await sync.syncSingleFolder(account(0), folder);
      expect(await count(), 150);
      expect(prefs.getBool('imap_all:a1:INBOX'), isTrue);

      // Дальше — без догрузки истории: только флаги.
      srv.commands.clear();
      await sync.syncSingleFolder(account(0), folder);
      expect(srv.commands, ['SELECT "INBOX"', 'UID FETCH 1:* (UID FLAGS)']);
    });

    /// Как после расширения периода на 2.7.22: история загружена до начала
    /// папки, но писем с UID [from]…[to] на устройстве нет, а отметки о
    /// сверке истории — тоже нет.
    Future<void> punchHole(int from, int to) async {
      await (db.delete(db.emails)..where((e) => e.id.isIn([for (var u = from; u <= to; u++) 'INBOX:$u']))).go();
      await prefs.remove('imap_gap:a1:INBOX');
      await prefs.remove('imap_gap_more:a1:INBOX');
    }

    /// Синхронизация папки и её продолжения (шаги через 2 секунды) — до конца.
    Future<void> syncAll(SyncService sync) async {
      await sync.syncSingleFolder(account(0), folder);
      for (var i = 0; i < 300 && c.read(folderLoadsProvider).isNotEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(c.read(folderLoadsProvider), isEmpty, reason: 'загрузка папки закончилась');
    }

    /// Папка из [n] писем загружена целиком (первая загрузка — 200 новых,
    /// остальное — догрузкой истории).
    Future<SyncService> loaded(int n, {String caps = _plain}) async {
      await serve(old: 0, fresh: n, caps: caps);
      await init(0);
      final sync = c.read(syncServiceProvider);
      await syncAll(sync);
      expect(await count(), n);
      expect(prefs.getInt('imap_gap:a1:INBOX'), 0, reason: 'папку загрузила эта версия — сверять нечего');
      return sync;
    }

    test('IMAP: «дыра» в истории после 2.7.22 — догружается один раз', () async {
      final sync = await loaded(400);
      // Глубже трёхсот самых новых писем — обычная сверка верха папки их не видит.
      await punchHole(51, 90);
      expect(await count(), 360);
      srv.commands.clear();
      await sync.syncSingleFolder(account(0), folder);
      expect(await count(), 400);
      expect(srv.commands.where((c) => c.startsWith('UID FETCH 51:90 ')), hasLength(1),
          reason: 'недостающие — одним запросом');
      expect(prefs.getInt('imap_gap:a1:INBOX'), 0);
      expect(prefs.getBool('imap_gap_more:a1:INBOX'), isNull);

      // Сверка закончена — дальше только флаги.
      srv.commands.clear();
      await sync.syncSingleFolder(account(0), folder);
      expect(srv.commands, ['SELECT "INBOX"', 'UID FETCH 1:* (UID FLAGS)']);
    });

    test('IMAP: большая «дыра» — пачками по 200; на сервере с CONDSTORE — полным способом', () async {
      final sync = await loaded(700, caps: 'IMAP4rev1 IDLE CONDSTORE ESEARCH');
      srv.commands.clear();
      await sync.syncSingleFolder(account(0), folder);
      expect(srv.commands, isNot(contains('UID FETCH 1:* (UID FLAGS)')), reason: 'обычно — быстрым способом');

      await punchHole(51, 300);
      expect(await count(), 450);
      srv.commands.clear();
      await syncAll(sync);
      expect(srv.commands.where((c) => c == 'UID FETCH 1:* (UID FLAGS)'), hasLength(2),
          reason: 'сверки не было — номера всех писем окна, а не только изменённых, оба прохода');
      // Первая пачка — 200 самых новых из недостающих (запросами по 100), вторая — остаток.
      expect(
          srv.commands.where((c) => RegExp(r'^UID FETCH \d+:\d+ \(UID FLAGS INTERNALDATE').hasMatch(c)).map((c) => c.split(' ')[2]),
          ['201:300', '101:200', '51:100']);
      expect(await count(), 700);
      expect(prefs.getBool('imap_gap_more:a1:INBOX'), isNull);
      expect(prefs.getInt('imap_gap:a1:INBOX'), 0);

      // Дальше — снова быстрым способом.
      srv.commands.clear();
      await sync.syncSingleFolder(account(0), folder);
      expect(srv.commands, isNot(contains('UID FETCH 1:* (UID FLAGS)')));
    });

    /// Телефон после восстановления из копии до 26.12.2026: отметка
    /// «история загружена» приехала, а писем нет — кроме [kept] новых.
    Future<void> restoredWith(List<int> kept) async {
      await (db.delete(db.emails)..where((e) => e.id.isNotIn([for (final u in kept) 'INBOX:$u']))).go();
      await prefs.remove('imap_hist:a1:INBOX');
      expect(await count(), kept.length);
    }

    test('IMAP: ящик из старой копии, писем нет — папка загружается заново', () async {
      final sync = await loaded(400);
      await restoredWith(const []);
      await syncAll(sync);
      expect(await count(), 400);
      expect(prefs.getBool('imap_hist:a1:INBOX'), isTrue);
    });

    test('IMAP: ящик из старой копии, есть только новые письма — догружаются старые, один раз', () async {
      final sync = await loaded(400);
      await restoredWith(const [398, 399, 400]);
      await syncAll(sync);
      expect(await count(), 400);
      srv.commands.clear();
      await sync.syncSingleFolder(account(0), folder);
      expect(srv.commands, ['SELECT "INBOX"', 'UID FETCH 1:* (UID FLAGS)']);
    });

    test('IMAP: сервер не отдаёт недостающие — сверка не повторяется без конца', () async {
      final sync = await loaded(400);
      await punchHole(51, 60);
      srv.failOn.add('UID FETCH 51:60 ');
      await sync.syncSingleFolder(account(0), folder);
      expect(await count(), 390);
      expect(prefs.getInt('imap_gap:a1:INBOX'), 0, reason: 'пачка ничего не дала — сверка закончена');
      srv.commands.clear();
      await sync.syncSingleFolder(account(0), folder);
      expect(srv.commands.where((c) => c.startsWith('UID FETCH 51:60 ')), isEmpty);
    });

    test('флажок сняли на другом устройстве — срока больше нет (26.12.2026)', () async {
      await serve(old: 0, fresh: 3);
      srv.boxes['INBOX']!.setFlags(1, {r'\Flagged'});
      srv.boxes['INBOX']!.setFlags(2, {r'\Flagged'});
      await init(0);
      final sync = c.read(syncServiceProvider);
      await sync.syncSingleFolder(account(0), folder);
      final due = DateTime(2030, 5, 14, 18);
      await db.update(db.emails).write(EmailsCompanion(followUpAt: Value(due)));
      srv.boxes['INBOX']!.setFlags(1, {});
      await sync.syncSingleFolder(account(0), folder);
      final rows = {for (final e in await db.select(db.emails).get()) e.id: e};
      expect((rows['INBOX:1']!.isFlagged, rows['INBOX:1']!.followUpAt), (false, null));
      expect(rows['INBOX:2']!.isFlagged, isTrue);
      expect(rows['INBOX:2']!.followUpAt!.toLocal(), due, reason: 'флажок стоит — срок на устройстве остаётся');
    });
  });
}

// Папки Exchange не обновлялись (2.7.23, отзыв пользователя на форуме
// 17.12.2026: «Не синхронизируются письма в папках в почте на iOS»).
//
// Свои папки ящика Exchange (их наполняют правила Outlook) сами не
// проверяются — только если потянуть список вниз. Открытие папки проверку не
// запускало, а свайп вниз после ответа шлюза 502 на загрузке другой папки
// 20 секунд молча пропускался. Проверяется:
//  · открытая папка, которую ящик сам не проверяет, проверяется в фоне — не
//    чаще раза в 2 минуты; папка с автоматической проверкой, ящик «Только
//    вручную», ящик IMAP — нет;
//  · после сбоя связи на одной папке другая по push пропускается 20 с, как
//    раньше, а по просьбе человека (свайп вниз, открытие) — проверяется;
//  · загрузка папки видна индикатору ленты (folderLoadsProvider) со
//    счётом писем — и в паузах между шагами большой папки, а по окончании
//    (и после сбоя) запись снимается.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/sync/folder_load.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Движок ActiveSync без сети: записывает, какие папки синхронизировались;
/// папки из [failing] отвечают как шлюз с 502.
class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs) : super(SecureStorageService(), prefs);

  final synced = <String>[];
  final failing = <String>{};

  /// Шаги загрузки: сколько писем в шаге; после последнего — «всё».
  final steps = <int>[];
  var _uid = 0;

  /// Что видел индикатор ленты во время шага.
  final seen = <Map<String, int>>[];
  Map<String, int> Function()? loads;

  @override
  Future<EngineFolderSync> syncFolder(
    AccountModel account,
    String folderId, {
    String? sinceToken,
    int maxRounds = 20,
    Future<void> Function(EngineFolderSync batch)? onBatch,
  }) async {
    synced.add(folderId);
    if (failing.contains(folderId)) throw Exception('EAS Sync: нет ответа (HTTP 502)');
    if (steps.isEmpty) return const EngineFolderSync(newSyncToken: 'k2');
    final n = steps.removeAt(0);
    final batch = EngineFolderSync(
      added: [
        for (var i = 0; i < n; i++)
          EmailModel(
            id: 'm${++_uid}',
            accountId: account.id,
            folderId: folderId,
            from: const EmailAddress(email: 'anna@corp.example'),
            to: const [EmailAddress(email: 'oleg@corp.example')],
            subject: 'Приказ $_uid',
            receivedAt: DateTime.now(),
          ),
      ],
      newSyncToken: 'k$_uid',
      moreAvailable: steps.isNotEmpty,
    );
    await onBatch?.call(batch);
    seen.add({...?loads?.call()});
    return batch;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SharedPreferences prefs;
  late _Engine engine;
  late ProviderContainer c;

  // Свои папки Exchange по умолчанию сами не проверяются.
  const rules =
      FolderModel(id: '12', accountId: 'a1', displayName: 'Руководство', type: FolderType.custom, isSynced: false);
  const big = FolderModel(id: '4', accountId: 'a1', displayName: '!SD', type: FolderType.custom, isSynced: false);
  const inbox = FolderModel(id: '5', accountId: 'a1', displayName: 'Входящие', type: FolderType.inbox);

  AccountModel account({AccountType type = AccountType.activesync, SyncInterval every = SyncInterval.minutes15}) =>
      AccountModel(
        id: 'a1',
        type: type,
        email: 'oleg@corp.example',
        displayName: 'Олег',
        username: 'oleg',
        createdAt: DateTime(2026),
        syncInterval: every,
      );

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    engine = _Engine(prefs);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: AccountType.activesync.index, email: 'oleg@corp.example', displayName: 'Олег',
        username: 'oleg', createdAt: DateTime(2026)));
    for (final f in [rules, big, inbox]) {
      await db.into(db.folders).insert(FoldersCompanion.insert(
          id: f.id, accountId: 'a1', displayName: f.displayName, type: Value(f.type.index), isSynced: Value(f.isSynced)));
    }
    c = ProviderContainer(overrides: [
      mailEngineServiceProvider.overrideWithValue(engine),
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    await c.read(accountsProvider.notifier).reload();
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  test('открытая папка Exchange без автоматической проверки — проверяется, не чаще раза в 2 минуты', () async {
    final sync = c.read(syncServiceProvider);
    await sync.checkOpenedFolder(account(), rules);
    expect(engine.synced, ['12']);
    // Снова открыли (сменили фильтр, вернулись в папку) — сразу не проверяем.
    await sync.checkOpenedFolder(account(), rules);
    expect(engine.synced, ['12']);
    // Своя пауза у каждой папки.
    await sync.checkOpenedFolder(account(), big);
    expect(engine.synced, ['12', '4']);
  });

  test('при открытии не проверяются: папка с автоматической проверкой, «Только вручную», IMAP', () async {
    final sync = c.read(syncServiceProvider);
    await sync.checkOpenedFolder(account(), inbox);
    await sync.checkOpenedFolder(account(every: SyncInterval.manual), rules);
    await sync.checkOpenedFolder(account(type: AccountType.imap), rules);
    expect(engine.synced, isEmpty);
  });

  test('после 502 на другой папке: push пропускается 20 с, свайп вниз и открытие — нет', () async {
    final sync = c.read(syncServiceProvider);
    engine.failing.add('4');
    await expectLater(sync.syncSingleFolder(account(), big, userAsked: true), throwsException);
    expect(engine.synced, ['4']);
    // Push: связь только что пропала — папку не дёргаем.
    await sync.syncSingleFolder(account(), rules);
    expect(engine.synced, ['4']);
    // Человек потянул вниз — проверяем.
    await sync.syncSingleFolder(account(), rules, userAsked: true);
    expect(engine.synced, ['4', '12']);
    // Открытие папки — тоже по просьбе человека.
    engine.failing.clear();
    await expectLater(sync.syncSingleFolder(account(), big, userAsked: true), completes);
    engine.failing.add('4');
    await expectLater(sync.syncSingleFolder(account(), big, userAsked: true), throwsException);
    await sync.checkOpenedFolder(account(), rules);
    expect(engine.synced.last, '12');
  });

  test('индикатор ленты: загрузка папки со счётом писем, с паузами между шагами', () async {
    final sync = c.read(syncServiceProvider);
    Map<String, int> loads() => c.read(folderLoadsProvider);
    engine.loads = loads;
    // Большая папка: два шага по 3 письма (продолжение — через 2 с).
    engine.steps.addAll([3, 3]);
    await sync.syncSingleFolder(account(), big, userAsked: true);
    expect(engine.seen.single, {'a1|4': 3});
    // Шаг кончился, следующий ждёт паузы — загрузка не закончена.
    expect(loads(), {'a1|4': 3});
    await Future<void>.delayed(const Duration(milliseconds: 2600));
    expect(engine.seen.last, {'a1|4': 6});
    expect(loads(), isEmpty, reason: 'загружено всё — индикатора нет');

    // Сбой — запись тоже снимается.
    engine.failing.add('12');
    await expectLater(sync.syncSingleFolder(account(), rules, userAsked: true), throwsException);
    expect(loads(), isEmpty);
  });
}

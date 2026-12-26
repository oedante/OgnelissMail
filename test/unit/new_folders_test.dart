// Новые папки подключённого ящика (отзыв пользователя 26.12.2026: «я вчера
// переделал папки на работе, а в приложении просто удалились папки и всё»;
// у новых папок обновление было выключено). Папка, появившаяся на сервере
// после подключения, обновляется, как соседние; созданная заново под тем же
// именем — как прежняя. Выбор человека не меняется.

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
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/notifications/account_notify_mode.dart' show FolderNotify;
import 'package:ogneliss/services/sync/new_folders.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

KnownFolder _k(String id, String name, {String? parent, bool on = true, FolderType type = FolderType.custom}) =>
    (id: id, parentId: parent, name: name, type: type, isSynced: on);

/// Папка с сервера: у ActiveSync по умолчанию включены только основные.
FolderModel _s(String id, String name, {String? parent, FolderType type = FolderType.custom, bool? on}) => FolderModel(
      id: id,
      accountId: 'work',
      parentId: parent,
      displayName: name,
      type: type,
      isSynced: on ?? type == FolderType.inbox,
    );

const _inbox = FolderType.inbox;

class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs) : super(SecureStorageService(), prefs);
  List<FolderModel> list = const [];

  @override
  Future<List<FolderModel>> getFolders(AccountModel account) async => list;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('выбор для новой папки', () {
    Map<String, bool> on(List<KnownFolder> known, List<FolderModel> server) =>
        {for (final e in chooseNewFolders(known, server).entries) e.key: e.value.isSynced};

    test('ящик только подключают — умолчания сервера', () {
      expect(chooseNewFolders(const [], [_s('1', 'Входящие', type: _inbox), _s('2', 'Проекты')]), isEmpty);
    });

    test('новых папок нет — менять нечего', () {
      expect(chooseNewFolders([_k('2', 'Проекты', on: false)], [_s('2', 'Проекты')]), isEmpty);
    });

    test('свои папки обновляются — новая тоже', () {
      expect(
          on([_k('1', 'Входящие', type: _inbox), _k('2', 'Проекты', parent: '1')],
              [_s('1', 'Входящие', type: _inbox), _s('2', 'Проекты', parent: '1'), _s('3', 'Сметы', parent: '1')]),
          {'3': true});
    });

    test('человек оставил свои папки выключенными — новая такая же', () {
      expect(
          on([_k('1', 'Входящие', type: _inbox), _k('2', 'Проекты', parent: '1', on: false)],
              [_s('1', 'Входящие', type: _inbox), _s('2', 'Проекты', parent: '1'), _s('3', 'Сметы', parent: '1')]),
          {'3': false});
    });

    test('первая своя папка ящика — включена', () {
      expect(on([_k('1', 'Входящие', type: _inbox)], [_s('1', 'Входящие', type: _inbox), _s('2', 'Проекты')]),
          {'2': true});
    });

    test('в своей папке — как она; новое дерево — вместе с новой родительской', () {
      final known = [
        _k('1', 'Входящие', type: _inbox),
        _k('2', 'Проекты', parent: '1'),
        _k('3', 'Старое', parent: '1', on: false),
      ];
      expect(
          on(known, [
            _s('1', 'Входящие', type: _inbox),
            _s('2', 'Проекты', parent: '1'),
            _s('3', 'Старое', parent: '1'),
            _s('6', 'Мосты', parent: '5'),
            _s('4', '2019', parent: '3'),
            _s('5', 'Стройка', parent: '1'),
          ]),
          {'4': false, '5': true, '6': true});
    });

    test('создана заново под тем же именем — выбор прежней', () {
      final r = chooseNewFolders([
        _k('1', 'Входящие', type: _inbox),
        _k('2', 'Проекты', parent: '1'),
        _k('3', 'Рассылки', parent: '1', on: false),
      ], [
        _s('1', 'Входящие', type: _inbox),
        _s('12', 'Проекты', parent: '1'),
        _s('13', ' рассылки', parent: '1'),
      ]);
      expect(r, {'12': (isSynced: true, replaces: '2'), '13': (isSynced: false, replaces: '3')});
    });

    test('одно имя в двух местах: заменяет папку с той же родительской, другая — по соседям', () {
      final r = chooseNewFolders([
        _k('1', 'Входящие', type: _inbox),
        _k('2', 'Проекты', parent: '1'),
        _k('3', 'Архив 2025', parent: '2', on: false),
      ], [
        _s('1', 'Входящие', type: _inbox),
        _s('2', 'Проекты', parent: '1'),
        _s('8', 'Архив 2025', parent: '1'),
        _s('9', 'Архив 2025', parent: '2'),
      ]);
      expect(r['9'], (isSynced: false, replaces: '3'));
      expect(r['8'], (isSynced: true, replaces: null));
    });

    test('папка в «Удалённых» и особые папки — с умолчанием сервера', () {
      expect(
          on([
            _k('1', 'Входящие', type: _inbox),
            _k('2', 'Проекты', parent: '1'),
            _k('7', 'Удалённые', type: FolderType.trash),
          ], [
            _s('1', 'Входящие', type: _inbox),
            _s('2', 'Проекты', parent: '1'),
            _s('7', 'Удалённые', type: FolderType.trash),
            _s('8', 'Черновое', parent: '7'),
            _s('9', 'Архив', type: FolderType.archive),
          ]),
          {'8': false, '9': false});
    });

    test('IMAP: новая включена всегда, перенесённая — как была', () {
      final r = chooseNewFolders([
        _k('INBOX', 'INBOX', type: _inbox),
        _k('Рассылки', 'Рассылки', on: false),
      ], [
        _s('INBOX', 'INBOX', type: _inbox),
        _s('Разное', 'Разное', on: true),
        _s('Разное/Рассылки', 'Рассылки', parent: 'Разное', on: true),
      ]);
      expect(r, {
        'Разное': (isSynced: true, replaces: null),
        'Разное/Рассылки': (isSynced: false, replaces: 'Рассылки'),
      });
    });

    test('папки вложены по кругу — без зависания', () {
      expect(
          on([_k('2', 'Проекты')], [_s('2', 'Проекты'), _s('3', 'А', parent: '4'), _s('4', 'Б', parent: '3')]).keys,
          unorderedEquals(['3', '4']));
    });
  });

  group('список папок ящика ActiveSync', () {
    late AppDatabase db;
    late ProviderContainer c;
    late _Engine engine;
    late SharedPreferences prefs;

    AccountModel box(String id) => AccountModel(
        id: id,
        type: AccountType.activesync,
        email: 'oleg@corp.example',
        displayName: 'Олег',
        username: 'oleg',
        createdAt: DateTime(2026));

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      for (final id in ['work', 'archive_work']) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, type: 1, email: 'oleg@corp.example', displayName: 'Олег', username: 'oleg', createdAt: DateTime(2026)));
      }
      engine = _Engine(prefs);
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        mailEngineServiceProvider.overrideWithValue(engine),
      ]);
    });

    tearDown(() async {
      c.dispose();
      await db.close();
    });

    Future<Map<String, Folder>> refresh(List<FolderModel> list, {String id = 'work'}) async {
      engine.list = list;
      await c.read(syncServiceProvider).refreshFolders(box(id));
      return {for (final f in await db.select(db.folders).get()) f.id: f};
    }

    test('папки перестроили в Outlook: новые обновляются, выбор человека на месте', () async {
      final first = await refresh([
        _s('1', 'Входящие', type: _inbox),
        _s('2', 'Проекты', parent: '1'),
        _s('3', 'Рассылки', parent: '1'),
      ]);
      expect({for (final f in first.values) f.id: f.isSynced}, {'1': true, '2': false, '3': false},
          reason: 'подключение ящика — только основные');

      // Человек включил «Проекты», отметил звёздочкой и выключил звук.
      await (db.update(db.folders)..where((f) => f.id.equals('2')))
          .write(const FoldersCompanion(isSynced: Value(true), isFavorite: Value(true)));
      await FolderNotify.set(prefs, 'work', ['2'], false);

      final next = await refresh([
        _s('1', 'Входящие', type: _inbox),
        _s('3', 'Рассылки', parent: '1'),
        _s('12', 'Проекты', parent: '1'),
        _s('13', 'Стройка', parent: '1'),
        _s('14', 'Мосты', parent: '13'),
      ]);
      expect({for (final id in ['1', '3', '12', '13', '14']) id: next[id]!.isSynced},
          {'1': true, '3': false, '12': true, '13': true, '14': true});
      expect(next['12']!.isFavorite, isTrue, reason: 'та же папка под новым номером');
      expect(FolderNotify.isMuted(prefs, 'work', '12'), isTrue);
      expect(FolderNotify.isMuted(prefs, 'work', '13'), isFalse);

      // Выключил новую — следующее обновление списка её не включает.
      await (db.update(db.folders)..where((f) => f.id.equals('13'))).write(const FoldersCompanion(isSynced: Value(false)));
      expect((await refresh(engine.list))['13']!.isSynced, isFalse);
    });

    test('архив Exchange: новые папки — по выбору, как раньше', () async {
      FolderModel a(String id, String name, {FolderType type = FolderType.custom}) => FolderModel(
          id: id, accountId: 'archive_work', displayName: name, type: type, isSynced: type == _inbox);
      await refresh([a('1', 'Входящие', type: _inbox)], id: 'archive_work');
      final r = await refresh([a('1', 'Входящие', type: _inbox), a('2', '2019')], id: 'archive_work');
      expect(r['2']!.isSynced, isFalse);
    });
  });
}

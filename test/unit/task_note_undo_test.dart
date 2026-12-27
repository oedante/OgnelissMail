// «Вернуть» после удаления задачи и заметки (26.12.2026). Раньше задача с
// сервера возвращалась с прежним номером, которого там уже нет: правка не
// принималась, и задача оставалась только на этом устройстве или пропадала.

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/notes/providers/notes_provider.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/tasks/task_actions_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Server extends Fake implements MailEngineService {
  bool offline = false;
  Completer<void>? hold;
  final deleted = <String>[];
  final pushed = <String>[];

  @override
  Future<void> deleteTaskServer(AccountModel account, String modelId) async {
    await hold?.future;
    if (offline) throw Exception('нет сети');
    deleted.add(modelId);
  }

  @override
  Future<void> pushTask(AccountModel account, String id) async => pushed.add(id);

  @override
  Future<void> pushPendingNotes(AccountModel account) async {}
}

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late _Server server;
  late ProviderContainer c;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: 0, email: 'me@corp.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
    server = _Server();
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      mailEngineServiceProvider.overrideWithValue(server),
    ]);
    c.listen(accountsProvider, (_, _) {});
    for (var i = 0; i < 100 && c.read(accountsProvider).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(c.read(accountsProvider), isNotEmpty);
  });
  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<void> addTask(String id) => db.into(db.tasks).insert(TasksCompanion.insert(
      id: id, accountId: 'a1', title: 'Отчёт', createdAt: DateTime(2026)));

  test('Удалена на сервере — возвращается новой задачей', () async {
    await addTask('eas_5:1');
    final row = await c.read(taskActionsProvider).delete('a1', 'eas_5:1');
    expect(server.deleted, ['eas_5:1']);
    await c.read(taskActionsProvider).restore(row!);
    final tasks = await db.select(db.tasks).get();
    expect(tasks.single.title, 'Отчёт');
    expect(tasks.single.id, isNot('eas_5:1'));
    expect(server.pushed, [tasks.single.id]);
  });

  test('Сервер ещё удаляет — задача сразу на экране', () async {
    server.hold = Completer<void>();
    await addTask('eas_5:2');
    final row = await c.read(taskActionsProvider).delete('a1', 'eas_5:2', background: true);
    final back = c.read(taskActionsProvider).restore(row!);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect((await db.select(db.tasks).get()).single.title, 'Отчёт');
    server.hold!.complete();
    await back;
    expect((await db.select(db.tasks).get()), hasLength(1));
  });

  test('Удаление не ушло (нет сети) — остаётся прежняя, без копии на сервере', () async {
    server.offline = true;
    await addTask('eas_5:3');
    final row = await c.read(taskActionsProvider).delete('a1', 'eas_5:3');
    expect((await db.select(db.syncQueue).get()).single.operationType, 'delete_task');
    await c.read(taskActionsProvider).restore(row!);
    expect((await db.select(db.tasks).get()).single.id, 'eas_5:3');
    expect((await db.select(db.syncQueue).get()).where((q) => q.operationType == 'delete_task'), isEmpty);
  });

  test('Локальная задача — тем же номером', () async {
    await addTask('local-1');
    final row = await c.read(taskActionsProvider).delete('a1', 'local-1');
    expect(server.deleted, isEmpty);
    await c.read(taskActionsProvider).restore(row!);
    expect((await db.select(db.tasks).get()).single.id, 'local-1');
  });

  test('Заметка возвращается новой записью, прежняя уходит с сервера', () async {
    await db.into(db.notes).insert(NotesCompanion.insert(
        id: 'eas_9:1',
        accountId: const Value('a1'),
        serverId: const Value('9:1'),
        title: const Value('Список'),
        body: const Value('текст'),
        createdAt: DateTime.utc(2026, 12, 1),
        modifiedAt: DateTime.utc(2026, 12, 2)));
    final notes = c.read(notesNotifierProvider);
    final gone = await notes.delete('eas_9:1');
    await notes.restore(gone!);
    final all = await db.select(db.notes).get();
    final back = all.singleWhere((n) => !n.isDeleted);
    expect((back.title, back.body, back.serverId, back.isLocallyModified), ('Список', 'текст', null, true));
    expect(back.createdAt.toUtc(), DateTime.utc(2026, 12, 1));
    expect(all.singleWhere((n) => n.isDeleted).id, 'eas_9:1');
  });
}

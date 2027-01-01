// Удалённое стирание по команде Exchange: команда администратора стирает и
// закреплённый ящик, переживает прерывание и сбой базы, не теряет вторую
// команду и не задевает чужие ящики. База — в памяти, файлы — во временной
// папке.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart' show EasEngine, RemoteWipeKind;
import 'package:ogneliss/core/errors/app_exceptions.dart' show AccountRevokedException;
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/draft_files.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/notifications/notification_service.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:ogneliss/services/security/remote_wipe_service.dart';
import 'package:ogneliss/services/security/remote_wipe_tasks.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _work = 'user@example.org';

late AppDatabase db;
late Directory dir;

Future<void> _account(String id, String email,
    {AccountType type = AccountType.activesync, String? parent}) async {
  await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: id,
        type: type.index,
        email: email,
        displayName: email,
        username: email,
        createdAt: DateTime(2026, 11, 1),
        parentAccountId: Value(parent),
      ));
  await db.into(db.emails).insert(EmailsCompanion.insert(
        id: 'm-$id',
        accountId: id,
        folderId: 'inbox',
        fromEmail: 'a@example.com',
        toRecipients: '[]',
        subject: 'тема',
        receivedAt: DateTime(2026, 11, 2),
      ));
  await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
      accountId: id, operationType: 'send', targetId: 'x', payloadJson: '{}', createdAt: DateTime(2026, 11, 2)));
}

/// «Запуск приложения»: свой контейнер на той же базе.
Future<ProviderContainer> _start() async {
  final c = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
  ]);
  addTearDown(c.dispose);
  await c.read(accountsProvider.notifier).reload();
  return c;
}

Future<Set<String>> _rows() async => {for (final a in await db.select(db.accounts).get()) a.id};
Set<String> _shown(ProviderContainer c) => {for (final a in c.read(accountsProvider)) a.id};

/// База не даёт удалить строку ящика [id].
Future<void> _failDelete(String id) => db.customStatement('CREATE TRIGGER no_del BEFORE DELETE ON accounts '
    "WHEN old.id = '$id' BEGIN SELECT RAISE(ABORT, 'busy'); END");

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('wipe');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    RemoteWipeTasks.debugRoot = Directory('${dir.path}/wipe_tasks');
    DraftFiles.debugRoot = Directory('${dir.path}/draft_files');
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() async {
    ManagedPolicy.current = ManagedPolicy.none;
    RemoteWipeTasks.debugRoot = null;
    DraftFiles.debugRoot = null;
    await db.close();
    await dir.delete(recursive: true);
  });

  void lock() => ManagedPolicy.current =
      ManagedPolicy.fromMap(const {'account_email': _work, 'account_locked': true});

  test('закреплённый ящик по команде стирается вместе с общими, личный цел', () async {
    await _account('w', _work);
    await _account('s', 'shared@example.org', parent: 'w');
    await _account('p', 'me@example.com', type: AccountType.imap);
    lock();
    final c = await _start();
    expect(ManagedPolicy.current.lockedAccount(_work), isTrue);

    await c.read(remoteWipeProvider).handleRemoteWipe(email: _work, kind: RemoteWipeKind.account);

    expect(await _rows(), {'p'});
    expect(_shown(c), {'p'});
    expect((await db.select(db.emails).get()).map((e) => e.id), ['m-p']);
    expect((await db.select(db.syncQueue).get()).map((q) => q.accountId), ['p']);
    expect(RemoteWipeTasks.hasPending, isFalse);
  });

  test('человек закреплённый ящик по-прежнему не удаляет', () async {
    await _account('w', _work);
    lock();
    final c = await _start();
    await c.read(accountsProvider.notifier).removeAccount('w');
    expect(await _rows(), {'w'});
    expect(_shown(c), {'w'});
  });

  test('прервано после записи задания: после перезапуска ящика нет, очистка завершается', () async {
    await _account('w', _work);
    await _account('s', 'shared@example.org', parent: 'w');
    await _account('p', 'me@example.com', type: AccountType.imap);
    final before = await _start();
    expect(
        await before.read(remoteWipeProvider).accept((kind: RemoteWipeKind.account, email: _work, accountKey: 'w')),
        isTrue);
    before.dispose();
    expect(await _rows(), {'w', 's', 'p'}, reason: 'принята, но не выполнена');
    // На диске — только вид и id, без адреса.
    for (final f in RemoteWipeTasks.debugRoot!.listSync().whereType<File>()) {
      expect('${f.path}${f.readAsStringSync()}', isNot(contains('example')));
    }

    final after = await _start();
    expect(_shown(after), {'p'});
    // Движок к ящику не подключается, даже если его модель у кого-то осталась.
    final engine = after.read(mailEngineServiceProvider);
    final model = AccountModel(
        id: 'w', type: AccountType.activesync, email: _work, displayName: '', username: _work, createdAt: DateTime(2026));
    await expectLater(engine.ensureConnected(model), throwsA(anything));
    expect(engine.lastConnectError('w'), EasEngine.wipeRequestedError);

    expect(await after.read(remoteWipeProvider).resume(), isTrue);
    expect(await _rows(), {'p'});
    expect(RemoteWipeTasks.hasPending, isFalse);
  });

  test('сбой базы: не «завершена», ящик скрыт, повтор доводит до конца', () async {
    await _account('w', _work);
    final c = await _start();
    await _failDelete('w');
    final wipe = c.read(remoteWipeProvider);
    expect(await wipe.handleRemoteWipe(accountId: 'w', email: _work, kind: RemoteWipeKind.account), isFalse);
    expect(await _rows(), {'w'});
    expect(_shown(c), isEmpty, reason: 'в список не возвращается');
    expect(RemoteWipeTasks.pending(), [const RemoteWipeTask.account('w')]);

    await db.customStatement('DROP TRIGGER no_del');
    expect(await wipe.resume(), isTrue);
    expect(await _rows(), isEmpty);
    expect(await db.hasAccountData('w'), isFalse);
  });

  test('вторая команда во время первой не теряется', () async {
    await _account('a', 'a@example.org');
    await _account('b', 'b@example.org');
    await _account('p', 'me@example.com', type: AccountType.imap);
    final c = await _start();
    final wipe = c.read(remoteWipeProvider);
    final first = wipe.handleRemoteWipe(accountId: 'a', kind: RemoteWipeKind.account);
    final second = wipe.handleRemoteWipe(accountId: 'b', kind: RemoteWipeKind.account);
    expect(await Future.wait([first, second]), [true, true]);
    expect(await _rows(), {'p'});
  });

  test('одинаковый адрес: по id — один ящик, по адресу — только Exchange', () async {
    await _account('eas', _work);
    await _account('ews', _work, type: AccountType.exchange);
    await _account('imap', _work, type: AccountType.imap);
    final c = await _start();
    final wipe = c.read(remoteWipeProvider);
    await wipe.handleRemoteWipe(accountId: 'eas', email: _work, kind: RemoteWipeKind.account);
    expect(await _rows(), {'ews', 'imap'});
    // Ключ неизвестен (проверка входа до сохранения ящика) — по адресу.
    await wipe.handleRemoteWipe(accountId: 'нет', email: _work, kind: RemoteWipeKind.account);
    expect(await _rows(), {'imap'});
  });

  test('повтор команды безвреден; ящика нет — выполнена', () async {
    await _account('w', _work);
    await _account('p', 'me@example.com', type: AccountType.imap);
    final c = await _start();
    final wipe = c.read(remoteWipeProvider);
    for (var i = 0; i < 2; i++) {
      expect(await wipe.handleRemoteWipe(accountId: 'w', email: _work, kind: RemoteWipeKind.account), isTrue);
      expect(await _rows(), {'p'});
    }
    // Задание осталось, а строк уже нет (прервано перед снятием).
    await RemoteWipeTasks.add(const RemoteWipeTask.account('w'));
    expect(await wipe.resume(), isTrue);
    expect(await _rows(), {'p'});
  });

  test('идущая синхронизация дописала данные после удаления — стираются и они', () async {
    await _account('w', _work);
    final c = await _start();
    expect(await db.tryAcquireSyncLease('w', 'p$pid:sync', const Duration(minutes: 1)), isTrue);
    final run = c.read(remoteWipeProvider).handleRemoteWipe(accountId: 'w', kind: RemoteWipeKind.account);
    while ((await _rows()).isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
        accountId: 'w', operationType: 'send', targetId: 'y', payloadJson: '{}', createdAt: DateTime(2026, 11, 2)));
    await db.releaseSyncLease('w', 'p$pid:sync');
    expect(await run, isTrue);
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test('задание не записать — команда не принята', () async {
    await _account('w', _work);
    final c = await _start();
    // На месте папки — файл.
    await File('${dir.path}/busy').writeAsString('');
    RemoteWipeTasks.debugRoot = Directory('${dir.path}/busy');
    expect(await c.read(remoteWipeProvider).accept((kind: RemoteWipeKind.account, email: _work, accountKey: 'w')),
        isFalse);
    expect(await _rows(), {'w'});
  });

  test('стираются ключи, настройки, файлы черновиков и поручений — только этого ящика', () async {
    await _account('w', _work);
    await _account('w2', 'b@example.org');
    for (final id in ['w', 'w2']) {
      await db.into(db.emails).insert(EmailsCompanion.insert(
            id: 'draft-$id',
            accountId: id,
            folderId: 'drafts',
            fromEmail: '',
            toRecipients: '[]',
            subject: '',
            receivedAt: DateTime(2026, 11, 2),
            attachmentsJson: Value('[{"draftFile":"draft-$id/1.txt"}]'),
          ));
      await File('${dir.path}/draft_files/draft-$id/1.txt').create(recursive: true);
    }
    final prefs = await SharedPreferences.getInstance();
    for (final k in ['widget_mail_f_acc_w', 'widget_mail_f_acc_w2', 'eassession_$_work', 'theme_w_x', 'window']) {
      await prefs.setString(k, '1');
    }
    await File('${dir.path}/assignment_files/new/1.txt').create(recursive: true);
    const storage = FlutterSecureStorage();
    await storage.write(key: 'davpw_contacts_w', value: '1');
    final c = await _start();
    await c.read(remoteWipeProvider).handleRemoteWipe(accountId: 'w', kind: RemoteWipeKind.account);

    expect(prefs.getKeys(), containsAll(['widget_mail_f_acc_w2', 'window']));
    for (final k in ['widget_mail_f_acc_w', 'eassession_$_work', 'theme_w_x']) {
      expect(prefs.containsKey(k), isFalse, reason: k);
    }
    expect(await storage.read(key: 'davpw_contacts_w'), isNull);
    expect(Directory('${dir.path}/draft_files/draft-w').existsSync(), isFalse);
    expect(Directory('${dir.path}/draft_files/draft-w2').existsSync(), isTrue);
    // Папка без строки, но свежая: её письмо может писаться прямо сейчас.
    expect(Directory('${dir.path}/assignment_files/new').existsSync(), isTrue);
  });

  test('всё, что код пишет в хранилище паролей по ящику, стирается', () async {
    // Имена ключей — из самого кода: новый ключ без стирания уронит тест.
    final names = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final text = f.readAsStringSync();
      if (!text.contains('SecureStorageService')) continue;
      // У S/MIME имена ключей — в отдельных функциях; у остальных так
      // называются обычные настройки, их стирает другой шаг.
      final named = f.path.endsWith('smime_service.dart') ? r'|Key\(String \w+\) =>' : '';
      for (final m in RegExp('(?:write|read$named)' r"\s*\(?'([a-z_]+_)\$\{?(?:accountId|a\.id|account\.id|id)\}?'")
          .allMatches(text)) {
        names.add(m[1]!);
      }
    }
    expect(names, containsAll(['pwd_', 'rt_', 'at_', 'gat_', 'proxy_', 'smime_pfx_', 'smime_pfx_pass_']));
    // Ключ архива — не ящика: без него сохранённый архив не открыть.
    names.remove('ogna_key_');
    await _account('w', _work);
    const storage = FlutterSecureStorage();
    for (final n in names) {
      await storage.write(key: '${n}w', value: '1');
      await storage.write(key: '${n}w2', value: '1');
    }
    final c = await _start();
    await c.read(remoteWipeProvider).handleRemoteWipe(accountId: 'w', kind: RemoteWipeKind.account);
    final left = (await storage.readAll()).keys.toSet();
    expect([for (final n in names) if (left.contains('${n}w')) n], isEmpty);
    expect([for (final n in names) if (!left.contains('${n}w2')) n], isEmpty, reason: 'чужие целы');
  });

  test('общие списки настроек: записи ящика убраны, чужие целы', () async {
    await _account('acc-1', _work);
    await _account('acc-10', 'b@example.org');
    final prefs = await SharedPreferences.getInstance();
    String entry(String id) => jsonEncode({'a': 'quick_reply', 'p': '$id|m1', 'i': 'Текст ответа'});
    await prefs.setStringList('pending_notification_actions', [entry('acc-1'), entry('acc-10')]);
    await prefs.setString('control_pending_v1', jsonEncode([{'a': 'acc-1', 's': 'Тема'}, {'a': 'acc-10', 's': 'Другая'}]));
    await prefs.setString('auto_responder', jsonEncode({'isEnabled': true, 'internalMessage': 'В отпуске', 'accountId': 'acc-1'}));
    await prefs.setStringList('auto_responder_replied', ['boss@example.org']);
    // Таблицы «ящик — значение».
    await prefs.setString('email_aliases', jsonEncode({'acc-1': ['office@work.example'], 'acc-10': ['me2@example.org']}));
    await prefs.setString('signature_choices', jsonEncode({'acc-1|new': 's1'}));
    await prefs.setString('some_state', jsonEncode({
      'on': true,
      'default': 'acc-1',
      'boxes': ['acc-1', 'acc-10'],
      'last': {'a': {'accountId': 'acc-1', 'to': 'x@work.example'}, 'b': {'accountId': 'acc-10'}},
    }));
    final c = await _start();
    await c.read(remoteWipeProvider).handleRemoteWipe(accountId: 'acc-1', kind: RemoteWipeKind.account);

    expect(prefs.getStringList('pending_notification_actions'), [entry('acc-10')]);
    expect(jsonDecode(prefs.getString('control_pending_v1')!), [{'a': 'acc-10', 's': 'Другая'}]);
    expect(prefs.containsKey('auto_responder'), isFalse);
    expect(jsonDecode(prefs.getString('email_aliases')!), {'acc-10': ['me2@example.org']});
    expect(prefs.containsKey('signature_choices'), isFalse);
    expect(jsonDecode(prefs.getString('some_state')!), {
      'on': true,
      'default': 'acc-1',
      'boxes': ['acc-10'],
      'last': {'b': {'accountId': 'acc-10'}},
    });
    expect(prefs.containsKey('auto_responder_replied'), isFalse);
  });

  test('полная очистка прервана — продолжается после перезапуска, закрепление не мешает', () async {
    await _account('w', _work);
    await _account('p', 'me@example.com', type: AccountType.imap);
    lock();
    final before = await _start();
    expect(
        await before.read(remoteWipeProvider).accept((kind: RemoteWipeKind.device, email: _work, accountKey: 'w')),
        isTrue);
    before.dispose();
    // Прервано уже после очистки настроек: признак задания — не в них.
    await (await SharedPreferences.getInstance()).clear();

    final after = await _start();
    expect(_shown(after), isEmpty);
    expect(await after.read(remoteWipeProvider).resume(), isTrue);
    expect(await _rows(), isEmpty);
    expect(await db.select(db.emails).get(), isEmpty);
    expect(RemoteWipeTasks.hasPending, isFalse);
  });

  test('полная очистка: база не отдаёт строку — задание остаётся', () async {
    await _account('w', _work);
    final c = await _start();
    await _failDelete('w');
    expect(await c.read(remoteWipeProvider).wipeAll(), isFalse);
    expect(RemoteWipeTasks.devicePending, isTrue);
    await db.customStatement('DROP TRIGGER no_del');
    expect(await c.read(remoteWipeProvider).resume(), isTrue);
    expect(await _rows(), isEmpty);
  });

  test('уведомление принадлежит ящику', () {
    for (final (payload, mine) in [
      ('{"type":"email","accountId":"w","emailId":"1"}', true),
      ('{"type":"email","accountId":"w2","emailId":"1"}', false),
      ('account:w', true),
      ('outbox:w:1', true),
      ('outbox:w2:1', false),
      (null, false),
      ('{', false),
    ]) {
      expect(NotificationService.payloadOfAccount(payload, 'w'), mine, reason: '$payload');
    }
  });

  group('отзыв ящика организацией (MDM wipe_account)', () {
    Future<void> policy(Map<String, Object?> m) async {
      await (await SharedPreferences.getInstance()).setString(ManagedPolicy.prefKey, jsonEncode(m));
      ManagedPolicy.current = ManagedPolicy.fromMap(m);
    }

    const order = {'account_email': _work, 'account_locked': true, 'wipe_account': true};

    test('стирается и ящик IMAP, и закреплённый, с общими; личный цел; снова не добавить', () async {
      await _account('w', _work, type: AccountType.imap);
      await _account('s', 'shared@example.org', parent: 'w');
      await _account('p', 'me@example.com', type: AccountType.imap);
      await policy(order);
      final c = await _start();
      expect(_shown(c), isNot(contains('w')));

      expect(await c.read(remoteWipeProvider).obeyPolicy(), isTrue);

      expect(await _rows(), {'p'});
      expect(RemoteWipeTasks.hasPending, isFalse);
      // Повтор при каждом запуске безвреден.
      expect(await c.read(remoteWipeProvider).obeyPolicy(), isTrue);
      final again = AccountModel(
          id: 'n', type: AccountType.imap, email: _work, displayName: '', username: _work, createdAt: DateTime(2027));
      await expectLater(c.read(accountsProvider.notifier).addAccount(again), throwsA(isA<AccountRevokedException>()));
      expect(await _rows(), {'p'});
    });

    test('база не отдаёт строку — не завершён, повтор доводит до конца', () async {
      await _account('w', _work);
      await _failDelete('w');
      await policy(order);
      final c = await _start();
      expect(await c.read(remoteWipeProvider).obeyPolicy(), isFalse);
      expect(RemoteWipeTasks.hasPending, isTrue);
      expect(await RemoteWipeService.revokedAccounts(db, ManagedPolicy.current), ['w']);
      await db.customStatement('DROP TRIGGER no_del');
      expect(await c.read(remoteWipeProvider).obeyPolicy(), isTrue);
      expect(await _rows(), isEmpty);
    });

    test('без адреса или без команды — ничего', () async {
      await _account('w', _work);
      for (final m in const [
        {'wipe_account': true},
        {'account_email': _work},
      ]) {
        await policy(m);
        expect(await (await _start()).read(remoteWipeProvider).obeyPolicy(), isTrue);
        expect(await _rows(), {'w'});
      }
    });
  });
}

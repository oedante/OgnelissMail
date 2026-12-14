// Отправка, прерванная падением приложения (14.12.2026, журнал владельца:
// при плохой связи приложение закрылось посреди отправки, и письмо 15 минут
// висело «отправляется» — «Удалить», «Редактировать» и «Отправить сейчас»
// были выключены). Теперь идущая отправка отмечается «жива», а прерванная
// (отметки нет дольше минуты) разбирается сразу: ActiveSync — повтор с тем
// же ClientId (сервер второй раз не отправит), остальные — «не отправлено»
// с просьбой проверить «Отправленные».
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/screens/outbox_screen.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/services/mail/transport/mail_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
}

class _Transport implements MailTransport {
  final sent = <({String subject, String? clientId})>[];

  /// Задержать отправку, пока не завершат.
  Completer<void>? hold;

  @override
  Future<bool> send(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    bool saveSentCopy = true,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    String? clientId,
    EmailAddress? from,
    bool requestDeliveryReport = false,
    bool requestReadReceipt = false,
  }) async {
    sent.add((subject: subject, clientId: clientId));
    await hold?.future;
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Factory extends MailTransportFactory {
  _Factory(super.ref, this.transport);
  final MailTransport transport;
  @override
  MailTransport forAccount(AccountModel account) => transport;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late ProviderContainer c;
  late _Transport transport;

  AccountModel account(AccountType type) => AccountModel(
        id: 'a1',
        type: type,
        email: 'me@example.com',
        displayName: 'Me',
        username: 'me@example.com',
        createdAt: DateTime(2026),
      );

  Future<void> start(AccountType type) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: type.index, email: 'me@example.com', displayName: 'Me', username: 'me', createdAt: DateTime(2026)));
    transport = _Transport();
    late _Accounts accounts;
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [account(type)])),
      mailTransportFactoryProvider.overrideWith((ref) => _Factory(ref, transport)),
    ]);
    c.read(accountsProvider);
    await accounts.loaded;
    accounts.put();
  }

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  /// Письмо с окном отмены, которое начало уходить [ago] назад: строка
  /// «Исходящих» и запись очереди «отправляется».
  Future<int> inflight(Duration ago) async {
    await db.into(db.emails).insert(EmailsCompanion.insert(
          id: 'undosend_1',
          accountId: 'a1',
          folderId: 'outbox',
          fromEmail: 'me@example.com',
          toRecipients: '[]',
          subject: 'Акт',
          receivedAt: DateTime.now(),
        ));
    return db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
          accountId: 'a1',
          operationType: 'send_inflight',
          targetId: 'undosend_1',
          payloadJson: jsonEncode({
            'to': [
              {'email': 'boss@example.com', 'displayName': 'Начальник'}
            ],
            'subject': 'Акт',
            'bodyHtml': '<p>Текст</p>',
          }),
          createdAt: DateTime.now().subtract(ago),
          lastAttemptAt: Value(DateTime.now().subtract(ago)),
        ));
  }

  Future<SyncQueueData?> row(int id) => (db.select(db.syncQueue)..where((q) => q.id.equals(id))).getSingleOrNull();
  Future<bool> outboxRow() async => (await db.getEmailById('undosend_1', accountId: 'a1')) != null;

  test('прерванная отправка ActiveSync — уходит снова с тем же ClientId', () async {
    await start(AccountType.activesync);
    final id = await inflight(const Duration(minutes: 2));
    expect(await c.read(offlineSendProvider).processQueue('a1'), 1);
    expect(transport.sent.single.subject, 'Акт');
    expect(transport.sent.single.clientId, 'q$id', reason: 'тот же ClientId — сервер узнает принятое письмо (Status 118)');
    expect(await row(id), isNull, reason: 'ушло — строка очереди удалена');
    expect(await outboxRow(), isFalse, reason: 'строка «Отправляется…» в ленте пропала');
  });

  test('прерванная отправка IMAP — «не отправлено», без повтора вслепую', () async {
    await start(AccountType.imap);
    final id = await inflight(const Duration(minutes: 2));
    expect(await c.read(offlineSendProvider).processQueue('a1'), 0);
    expect(transport.sent, isEmpty, reason: 'повтор SMTP мог бы дать получателю дубль');
    final r = (await row(id))!;
    expect(r.operationType, 'send_failed');
    expect(r.errorMessage, isNotEmpty, reason: 'просьба проверить «Отправленные»');
  });

  test('отправка, которая ещё отмечается «жива», — не трогаем', () async {
    await start(AccountType.activesync);
    final id = await inflight(const Duration(seconds: 10));
    expect(await c.read(offlineSendProvider).processQueue('a1'), 0);
    expect(transport.sent, isEmpty);
    expect((await row(id))!.operationType, 'send_inflight');
  });

  test('своя идущая отправка не считается прерванной, даже без отметки', () async {
    await start(AccountType.activesync);
    final id = await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
          accountId: 'a1',
          operationType: 'send_email',
          targetId: 'q_1',
          payloadJson: jsonEncode({'to': [], 'subject': 'Долгое', 'bodyHtml': ''}),
          createdAt: DateTime.now(),
        ));
    final service = c.read(offlineSendProvider);
    transport.hold = Completer<void>();
    final first = service.processQueue('a1');
    while (transport.sent.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    // Отметка «жива» будто устарела (не записалась) — второй проход того же
    // изолята письмо не трогает.
    await (db.update(db.syncQueue)..where((q) => q.id.equals(id)))
        .write(SyncQueueCompanion(lastAttemptAt: Value(DateTime.now().subtract(const Duration(minutes: 5)))));
    expect(await service.processQueue('a1'), 0);
    expect((await row(id))!.operationType, 'send_inflight');
    transport.hold!.complete();
    expect(await first, 1);
    expect(transport.sent, hasLength(1), reason: 'одно письмо — одна отправка');
  });

  test('«Исходящие»: прерванную можно отменить, идущую — нет', () async {
    await start(AccountType.imap);
    final id = await inflight(const Duration(minutes: 2));
    final now = DateTime.now();
    OutboxItem item(DateTime at) => OutboxItem(
          queueId: id,
          accountId: 'a1',
          targetId: 'undosend_1',
          type: 'send_inflight',
          subject: 'Акт',
          to: '',
          preview: '',
          createdAt: at,
          lastAttemptAt: at,
        );
    expect(item(now.subtract(const Duration(seconds: 10))).sending, isTrue);
    expect(item(now.subtract(const Duration(seconds: 10))).cancellable, isFalse);
    expect(item(now.subtract(const Duration(minutes: 2))).sending, isFalse);
    expect(item(now.subtract(const Duration(minutes: 2))).cancellable, isTrue);

    // «Отменить» прерванной — письмо в «Черновики».
    final op = (await row(id))!;
    final draft = await c.read(offlineSendProvider).cancelToDraft(op);
    expect(draft, 'undosend_1');
    expect(await row(id), isNull);
    final e = await db.getEmailById('undosend_1', accountId: 'a1');
    expect(e!.folderId, 'drafts');
  });
}

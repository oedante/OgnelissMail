// Отправка и копия в «Отправленных» — разные исходы (A4, 01.01.2027; U09, U10).
// Сервер принял письмо — больше оно не отправляется, что бы ни случилось с
// копией; ответа нет — без человека не повторяем, если письма нет в
// «Отправленных»; письмо точно не ушло — повтор с тем же Message-ID.
import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:enough_mail/enough_mail.dart' show SmtpClient, SmtpException, SmtpResponse;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart' show SendOutcomeUnknown, SmtpNotSentException;
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/services/mail/transport/mail_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
}

enum _Do { ok, copyFails, diesAfterAccept, unknown, notSent, busy }

class _Transport implements MailTransport, StagedTransport {
  final sent = <({String subject, String clientId, String? rowType})>[];
  final copies = <({String clientId, DateTime date, String subject})>[];
  late AppDatabase db;
  _Do next = _Do.ok;
  bool copyWorks = true;
  bool? inSent;

  @override
  Future<bool> sendStaged(AccountModel account, Letter letter,
      {required String clientId, required Future<void> Function() onAccepted}) async {
    final row = await db.select(db.syncQueue).getSingleOrNull();
    sent.add((subject: letter.subject, clientId: clientId, rowType: row?.operationType));
    switch (next) {
      case _Do.ok:
        await onAccepted();
        return true;
      case _Do.copyFails:
        await onAccepted();
        return false;
      case _Do.diesAfterAccept:
        await onAccepted();
        throw StateError('сбой после приёма');
      case _Do.unknown:
        throw const SendOutcomeUnknown('connection lost');
      case _Do.notSent:
        throw const SmtpNotSentException('connection lost');
      case _Do.busy:
        throw SmtpException(SmtpClient('example.com'), SmtpResponse(['451 4.7.1 greylisted']));
    }
  }

  @override
  Future<void> saveCopy(AccountModel account, Letter letter, {required String clientId, required DateTime date}) async {
    if (!copyWorks) throw StateError('ящик занят');
    copies.add((clientId: clientId, date: date, subject: letter.subject));
  }

  @override
  Future<bool?> sentHas(AccountModel account, Letter letter, {required String clientId}) async => inSent;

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
  late _Transport t;
  late OfflineSendService service;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me', username: 'me', createdAt: DateTime(2026)));
    t = _Transport()..db = db;
    late _Accounts accounts;
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [
            AccountModel(
                id: 'a1', type: AccountType.imap, email: 'me@example.com', displayName: 'Me',
                username: 'me@example.com', createdAt: DateTime(2026)),
          ])),
      mailTransportFactoryProvider.overrideWith((ref) => _Factory(ref, t)),
    ]);
    c.read(accountsProvider);
    await accounts.loaded;
    accounts.put();
    service = c.read(offlineSendProvider);
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<int> queued({String type = 'send_email', Duration ago = Duration.zero}) =>
      db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
            accountId: 'a1',
            operationType: type,
            targetId: 'q_1',
            payloadJson: jsonEncode({
              'to': [
                {'email': 'boss@example.com'}
              ],
              'subject': 'Акт',
              'bodyHtml': '<p>Текст</p>',
              'clientId': 'mabc123def456xyz',
            }),
            createdAt: DateTime.now().subtract(ago),
            lastAttemptAt: Value(type == 'send_email' ? null : DateTime.now().subtract(ago)),
          ));
  Future<SyncQueueData?> row() => db.select(db.syncQueue).getSingleOrNull();
  Future<void> ripen(Duration d) => db.update(db.syncQueue)
      .write(SyncQueueCompanion(lastAttemptAt: Value(DateTime.now().subtract(d))));

  test('принято и скопировано — строки нет', () async {
    await queued();
    expect(await service.processQueue('a1'), 1);
    expect(t.sent.single.clientId, 'mabc123def456xyz');
    expect(await row(), isNull);
  });

  for (final how in [_Do.copyFails, _Do.diesAfterAccept]) {
    test('${how.name}: письмо принято, дописывается только копия', () async {
      t
        ..next = how
        ..copyWorks = false;
      await queued();
      expect(await service.processQueue('a1'), 1, reason: 'письмо отправлено');
      expect((await row())!.operationType, OfflineSendService.sentCopyPending);

      // Раньше срока — не трогаем; в срок — только копия, письмо не уходит.
      await service.processQueue('a1');
      expect((await row())!.retryCount, 0);
      await ripen(const Duration(minutes: 3));
      final accepted = (await row())!.lastAttemptAt!;
      await service.processQueue('a1');
      expect((await row())!.retryCount, 1);
      await ripen(const Duration(minutes: 10));
      t.copyWorks = true;
      await service.processQueue('a1');
      expect(t.copies.single.clientId, 'mabc123def456xyz');
      expect(t.copies.single.date, accepted, reason: 'дата копии — когда сервер принял письмо, а не когда её сохранили');
      expect(await row(), isNull);
      expect(t.sent, hasLength(1), reason: 'одно письмо — одна отправка');
    });
  }

  test('ответа нет, в «Отправленных» пусто — «не отправлено», без повтора', () async {
    t.next = _Do.unknown;
    await queued();
    expect(await service.processQueue('a1'), 0);
    expect((await row())!.operationType, 'send_failed');
    await ripen(const Duration(hours: 1));
    await service.processQueue('a1');
    expect(t.sent, hasLength(1));
  });

  test('ответа нет, но письмо уже в «Отправленных» — отправлено', () async {
    t
      ..next = _Do.unknown
      ..inSent = true;
    await queued();
    expect(await service.processQueue('a1'), 1);
    expect(await row(), isNull);
  });

  test('приложение закрылось посреди отправки, письмо в «Отправленных» — отправлено', () async {
    t.inSent = true;
    await queued(type: 'send_inflight', ago: const Duration(minutes: 2));
    await service.processQueue('a1');
    expect(t.sent, isEmpty);
    expect(await row(), isNull);
  });

  for (final how in [_Do.notSent, _Do.busy]) {
    test('${how.name}: письмо не ушло — ждёт повтора с тем же id', () async {
      t.next = how;
      await queued();
      expect(await service.processQueue('a1'), 0);
      expect((await row())!.operationType, 'send_email');
      t.next = _Do.ok;
      await ripen(const Duration(hours: 2));
      expect(await service.processQueue('a1'), 1);
      expect({for (final s in t.sent) s.clientId}, {'mabc123def456xyz'});
    });
  }

  group('сразу, без очереди', () {
    Future<bool> send() => service.sendOrQueue(
        accountId: 'a1', to: const [EmailAddress(email: 'boss@example.com')], subject: 'Акт', bodyHtml: '<p>Текст</p>');

    test('на время отправки письмо записано на телефоне', () async {
      expect(await send(), isTrue);
      expect(t.sent.single.rowType, 'send_inflight');
      expect(await row(), isNull);
      expect(service.sendingNow.value, isEmpty);
    });

    test('копия не сохранилась — отправлено, копия ждёт', () async {
      t.next = _Do.copyFails;
      expect(await send(), isTrue);
      expect((await row())!.operationType, OfflineSendService.sentCopyPending);
    });

    test('ответа нет — одна строка «не отправлено»', () async {
      t.next = _Do.unknown;
      expect(await send(), isFalse);
      expect((await row())!.operationType, 'send_failed');
    });

    test('не ушло — та же строка ждёт повтора', () async {
      t.next = _Do.notSent;
      expect(await send(), isFalse);
      final r = (await row())!;
      expect(r.operationType, 'send_email');
      expect((jsonDecode(r.payloadJson) as Map)['clientId'], t.sent.single.clientId);
    });
  });
}

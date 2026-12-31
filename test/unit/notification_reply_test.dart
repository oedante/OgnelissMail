// Ответ из уведомления уходит туда же, куда ответ внизу письма: по письму из
// базы, с учётом «Ответить на». Раньше получателя брали из уведомления: при
// скрытом содержимом его там нет, а «Ответить на» не учитывался вовсе.
// Отправить нельзя (некому, чужой «Ответить на», «Защита данных») — набранное
// становится черновиком, в уведомлении текста нет.

import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/network/connectivity_service.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/draft_autosave_service.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/notifications/notification_action_handler.dart';
import 'package:ogneliss/services/notifications/notification_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
}

class _Offline extends ConnectivityNotifier {
  _Offline() {
    state = const ConnectivityState(isConnected: false);
  }
}

class _Notes extends NotificationService {
  _Notes(super.prefs);
  final shown = <({String emailId, bool blocked, bool saved})>[];
  @override
  Future<void> showReplyDraftNotification(
      {required String accountId,
      required String emailId,
      required String folderId,
      required bool blocked,
      required bool saved}) async {
    shown.add((emailId: emailId, blocked: blocked, saved: saved));
  }
}

/// Сервер EWS: «Кому» и «Ответить на» — только в полном письме.
class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs, this.full) : super(SecureStorageService(), prefs);
  final EmailModel? Function() full;
  @override
  Future<EmailModel?> fetchEmailDetailEws(AccountModel account, String emailId) async => full();
}

class _NoDrafts extends DraftAutosaveService {
  _NoDrafts(super.db);
  @override
  Future<bool> saveStandalone(DraftData draft) async => false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  const text = 'Согласен, приеду';
  late AppDatabase db;
  late ProviderContainer c;
  late _Notes notes;
  EmailModel? full;

  Future<void> start({AccountType type = AccountType.imap, bool draftsFail = false}) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: type.index,
        email: 'me@example.org',
        displayName: 'Иван',
        username: 'me',
        createdAt: DateTime(2026)));
    notes = _Notes(prefs);
    full = null;
    late _Accounts accounts;
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [
            AccountModel(
                id: 'a1',
                type: type,
                email: 'me@example.org',
                displayName: 'Иван',
                username: 'me',
                createdAt: DateTime(2026)),
          ])),
      connectivityServiceProvider.overrideWith((ref) => _Offline()),
      notificationServiceProvider.overrideWithValue(notes),
      mailEngineServiceProvider.overrideWithValue(_Engine(prefs, () => full)),
      if (draftsFail) draftAutosaveProvider.overrideWithValue(_NoDrafts(db)),
    ]);
    c.read(accountsProvider);
    await accounts.loaded;
    accounts.put();
  }

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<void> letter({String from = 'anna@example.org', String? replyTo, String? unsubscribe, bool opened = true}) =>
      db.into(db.emails).insert(EmailsCompanion.insert(
            id: 'm1',
            accountId: 'a1',
            folderId: 'INBOX',
            fromEmail: from,
            toRecipients: opened ? '[{"email":"me@example.org"}]' : '[]',
            replyToEmail: Value(replyTo == null ? null : jsonEncode([EmailAddress(email: replyTo).toMap()])),
            listUnsubscribe: Value(unsubscribe),
            subject: 'План',
            receivedAt: DateTime(2026, 12, 1),
          ));

  Future<bool> reply({String? from = 'anna@example.org', String body = text}) =>
      c.read(notificationActionHandlerProvider).handleAction(
          'quick_reply',
          jsonEncode({
            'type': 'email',
            'accountId': 'a1',
            'emailId': 'm1',
            'folderId': 'INBOX',
            'fromEmail': from,
            'subject': from == null ? '' : 'План',
          }),
          body);

  Future<Map<String, dynamic>> sent() async =>
      jsonDecode((await db.select(db.syncQueue).getSingle()).payloadJson) as Map<String, dynamic>;
  Future<List<SyncQueueData>> queue() => db.select(db.syncQueue).get();
  Future<Email?> draft() => (db.select(db.emails)..where((e) => e.isDraft.equals(true))).getSingleOrNull();

  /// Не отправлено: текст — в черновике, привязанном к письму.
  Future<void> expectDraft({bool blocked = false, String body = text}) async {
    expect(await queue(), isEmpty);
    final d = (await draft())!;
    expect(d.bodyPlain, contains(body));
    expect(d.parentId, 'r|a1|m1');
    expect(notes.shown, [(emailId: 'm1', blocked: blocked, saved: true)]);
  }

  test('«Ответить на» той же организации — ответ уходит туда', () async {
    await start();
    await letter(replyTo: 'team@example.org');
    expect(await reply(), isTrue);
    expect((await sent())['to'][0]['email'], 'team@example.org');
    expect(notes.shown, isEmpty);
  });

  test('скрытое содержимое: адрес и тема — из письма в базе', () async {
    await start();
    await letter();
    expect(await reply(from: null), isTrue);
    final p = await sent();
    expect(p['to'][0]['email'], 'anna@example.org');
    expect(p['subject'], contains('План'));
  });

  test('«Ответить на» другой организации — черновик вместо отправки', () async {
    await start();
    await letter(replyTo: 'anna@example.com');
    expect(await reply(), isTrue);
    await expectDraft();
  });

  test('у рассылки другой «Ответить на» — обычное дело, ответ уходит', () async {
    await start();
    await letter(replyTo: 'help@example.com', unsubscribe: '<mailto:off@example.org>');
    expect(await reply(), isTrue);
    expect((await sent())['to'][0]['email'], 'help@example.com');
  });

  test('письмо EWS ещё не открывали — «Ответить на» спрашивается у сервера', () async {
    await start(type: AccountType.exchange);
    await letter(opened: false);
    full = EmailModel(
        id: 'm1',
        accountId: 'a1',
        folderId: 'INBOX',
        from: const EmailAddress(email: 'anna@example.org'),
        to: const [EmailAddress(email: 'me@example.org')],
        replyTo: const [EmailAddress(email: 'anna@example.com')],
        subject: 'План',
        receivedAt: DateTime(2026));
    expect(await reply(), isTrue);
    await expectDraft();
  });

  test('письма в базе нет: по адресу из уведомления, без адреса — черновик', () async {
    await start();
    expect(await reply(), isTrue);
    expect((await sent())['to'][0]['email'], 'anna@example.org');
    await db.delete(db.syncQueue).go();
    expect(await reply(from: null), isTrue);
    await expectDraft();
  });

  test('«Защита данных» запретила — текст в черновике, а не в уведомлении', () async {
    await start(type: AccountType.exchange);
    await letter(replyTo: 'anna@firm.example', from: 'boss@firm.example');
    const secret = 'Секретно: смета во вложении';
    expect(await reply(body: secret), isTrue);
    await expectDraft(blocked: true, body: secret);
  });

  test('черновик не записался — действие остаётся в очереди вместе с текстом', () async {
    await start(draftsFail: true);
    expect(await reply(from: null), isFalse);
    expect(notes.shown.single.saved, isFalse);
  });
}

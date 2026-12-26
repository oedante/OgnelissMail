// Флажок со своей датой и временем и срок флажка в ящиках EWS (26.12.2026,
// просьба на форуме): что уходит на сервер, что читается с сервера, что
// остаётся при повторной синхронизации и без связи.

import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show Locale;
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show accountsProvider;
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/email_actions_service.dart';
import 'package:ogneliss/services/mail/ews/ews_service.dart';
import 'package:ogneliss/services/mail/ews/ews_xml_builder.dart';
import 'package:ogneliss/services/mail/ews/ews_xml_parser.dart';
import 'package:ogneliss/services/mail/flag_due.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Ews extends EwsService {
  _Ews() : super(secureStorage: SecureStorageService());
  final calls = <(bool, DateTime?, DateTime?)>[];
  bool offline = false;

  @override
  Future<void> flagEmail(AccountModel account,
      {required String emailId, required bool isFlagged, DateTime? start, DateTime? due}) async {
    if (offline) throw Exception('нет сети');
    calls.add((isFlagged, start, due));
  }
}

String _findItem(String flag) => '''
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/" xmlns:m="http://schemas.microsoft.com/exchange/services/2006/messages" xmlns:t="http://schemas.microsoft.com/exchange/services/2006/types"><s:Body>
<m:FindItemResponse><m:ResponseMessages><m:FindItemResponseMessage ResponseClass="Success"><m:ResponseCode>NoError</m:ResponseCode>
<m:RootFolder TotalItemsInView="1" IncludesLastItemInRange="true"><t:Items><t:Message>
<t:ItemId Id="A1" ChangeKey="CK"/><t:Subject>Смета</t:Subject><t:DateTimeReceived>2026-12-20T08:00:00Z</t:DateTimeReceived>
<t:From><t:Mailbox><t:Name>Иван</t:Name><t:EmailAddress>ivan@example.com</t:EmailAddress></t:Mailbox></t:From>
<t:Flag>$flag</t:Flag>
</t:Message></t:Items></m:RootFolder></m:FindItemResponseMessage></m:ResponseMessages></m:FindItemResponse></s:Body></s:Envelope>''';

void main() {
  test('срок в открытом письме: своё время или день позже сегодняшнего', () {
    final now = DateTime(2026, 12, 26, 12);
    bool show(DateTime? d) => FlagDues.worthShowing(d, now);
    expect(show(null), isFalse);
    expect(show(FlagDues.at(now)), isFalse, reason: 'быстрый флажок «Сегодня»');
    expect(show(FlagDues.at(DateTime(2026, 12, 20))), isFalse, reason: 'давно прошедший день');
    expect(show(FlagDues.at(DateTime(2026, 12, 27))), isTrue);
    expect(show(DateTime(2026, 12, 26, 15, 30)), isTrue);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  test('своя дата: день — в срок, время — напоминание; в очередь и обратно', () {
    final p = FlagPlan.of(FlagDue.none, at: DateTime(2026, 12, 28, 15, 30))!;
    expect((p.start, p.due, p.remindAt), (DateTime(2026, 12, 28), DateTime(2026, 12, 28), DateTime(2026, 12, 28, 15, 30)));
    expect(p.followUpAt, DateTime(2026, 12, 28, 15, 30));
    final back = FlagPlan.fromMap(jsonDecode(jsonEncode(p.toMap())))!;
    expect((back.start, back.due, back.remindAt), (p.start, p.due, p.remindAt));

    final today = FlagPlan.of(FlagDue.today, now: DateTime(2026, 12, 26, 9))!;
    expect(today.remindAt, isNull);
    expect(today.followUpAt, DateTime(2026, 12, 26, 18));
    expect(FlagPlan.of(FlagDue.none), isNull);
    expect(FlagPlan.fromMap(null), isNull, reason: 'очередь прежних версий — без дат');
  });

  test('подпись: время — только своё', () {
    final l10n = AppLocalizations(const Locale('ru'));
    final now = DateTime(2026, 12, 26, 9);
    expect(FlagDues.hasTime(DateTime(2026, 12, 27, 18)), isFalse);
    expect(FlagDues.label(DateTime(2026, 12, 27, 18), l10n, now), isNot(contains(':')));
    expect(FlagDues.label(DateTime(2026, 12, 27, 15, 30), l10n, now), endsWith(', 15:30'));
  });

  test('ActiveSync: напоминание в день срока — время срока', () {
    final due = DateTime.utc(2026, 12, 28);
    expect(FlagDues.fromServer(due, reminder: DateTime(2026, 12, 28, 15, 30)), DateTime(2026, 12, 28, 15, 30));
    expect(FlagDues.fromServer(due, reminder: DateTime(2026, 12, 27, 9)), DateTime(2026, 12, 28, 18));
  });

  test('EWS: даты флажка — парой, полночь дня; без срока и снятый — без дат', () {
    final xml = EwsXmlBuilder.buildUpdateItemFlag('A1', true, start: DateTime(2026, 12, 28), due: DateTime(2026, 12, 31));
    final status = xml.indexOf('<t:FlagStatus>Flagged</t:FlagStatus>');
    final start = xml.indexOf('<t:StartDate>2026-12-28T00:00:00Z</t:StartDate>');
    final due = xml.indexOf('<t:DueDate>2026-12-31T00:00:00Z</t:DueDate>');
    expect(status, greaterThan(0));
    expect(start, greaterThan(status), reason: 'порядок элементов задан схемой');
    expect(due, greaterThan(start));
    expect(EwsXmlBuilder.buildUpdateItemFlag('A1', true), isNot(contains('DueDate')));
    expect(EwsXmlBuilder.buildUpdateItemFlag('A1', true, due: DateTime(2026, 12, 31)), isNot(contains('DueDate')));
    expect(EwsXmlBuilder.buildUpdateItemFlag('A1', false, start: DateTime(2026, 12, 28), due: DateTime(2026, 12, 28)),
        isNot(contains('DueDate')));
  });

  test('EWS: срок из списка писем — тот же день при «плавающей» и местной полуночи', () {
    DateTime? at(String flag) =>
        EwsXmlParser.parseEmails(EwsXmlParser.parseResponse(_findItem(flag)), 'a', 'inbox').single.followUpAt;
    final local = DateTime(2026, 12, 28).toUtc().toIso8601String();
    expect(at('<t:FlagStatus>Flagged</t:FlagStatus><t:DueDate>2026-12-28T00:00:00Z</t:DueDate>'), DateTime(2026, 12, 28, 18));
    expect(at('<t:FlagStatus>Flagged</t:FlagStatus><t:DueDate>$local</t:DueDate>'), DateTime(2026, 12, 28, 18));
    expect(at('<t:FlagStatus>Flagged</t:FlagStatus>'), isNull);
    expect(at('<t:FlagStatus>Complete</t:FlagStatus><t:DueDate>2026-12-28T00:00:00Z</t:DueDate>'), isNull);
  });

  test('повторная синхронизация: время дня остаётся, другой день — с сервера, снятый — без срока', () {
    final mine = DateTime(2026, 12, 28, 15, 30);
    expect(FlagDues.merge(wasFlagged: true, was: mine, flagged: true, server: DateTime(2026, 12, 28, 18)), mine);
    expect(FlagDues.merge(wasFlagged: true, was: mine, flagged: true, server: DateTime(2026, 12, 30, 18)),
        DateTime(2026, 12, 30, 18));
    expect(FlagDues.merge(wasFlagged: true, was: mine, flagged: true), mine, reason: 'IMAP дат не присылает');
    expect(FlagDues.merge(wasFlagged: true, was: mine, flagged: false), isNull);
    expect(FlagDues.merge(wasFlagged: false, was: mine, flagged: false), mine, reason: 'срок не флажка');
  });

  group('EmailActionsService.setFlag, ящик EWS', () {
    late AppDatabase db;
    late ProviderContainer c;
    late _Ews ews;
    final acc = AccountModel(
        id: 'a', type: AccountType.exchange, email: 'me@example.com', displayName: 'Я', username: 'me@example.com', createdAt: DateTime(2026));

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a', type: AccountType.exchange.index, email: acc.email, displayName: 'Я', username: acc.email, createdAt: DateTime(2026)));
      for (final (id, control) in [('m1', 0), ('m2', 1)]) {
        await db.into(db.emails).insert(EmailsCompanion.insert(
            id: id,
            accountId: 'a',
            folderId: 'inbox',
            fromEmail: 'x@example.com',
            toRecipients: '[]',
            subject: id,
            receivedAt: DateTime(2026, 12, 1),
            controlState: Value(control)));
      }
      ews = _Ews();
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        ewsServiceProvider.overrideWithValue(ews),
      ]);
      c.read(accountsProvider);
      for (var i = 0; i < 50 && c.read(accountsProvider).isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });

    tearDown(() async {
      c.dispose();
      await db.close();
    });

    final at = DateTime(2030, 5, 14, 15, 30);

    test('своя дата — день на сервер, время — в срок письма; снятый — без срока', () async {
      final s = c.read(emailActionsProvider);
      await s.setFlag(acc, 'm1', 'inbox', true, due: FlagDue.none, at: at);
      expect(ews.calls, [(true, DateTime(2030, 5, 14), DateTime(2030, 5, 14))]);
      expect((await db.getEmailById('m1', accountId: 'a'))!.followUpAt!.toLocal(), at);
      await s.setFlag(acc, 'm1', 'inbox', false);
      expect(ews.calls.last, (false, null, null));
      expect((await db.getEmailById('m1', accountId: 'a'))!.followUpAt, isNull);
    });

    test('письмо «На контроле» — флажок без дат: срок у него свой', () async {
      await c.read(emailActionsProvider).setFlag(acc, 'm2', 'inbox', true, due: FlagDue.none, at: at);
      expect(ews.calls, [(true, null, null)]);
      expect((await db.getEmailById('m2', accountId: 'a'))!.followUpAt, isNull);
    });

    test('без связи — даты ждут в очереди', () async {
      ews.offline = true;
      await c.read(emailActionsProvider).setFlag(acc, 'm1', 'inbox', true, due: FlagDue.none, at: at);
      final op = (await db.select(db.syncQueue).get()).single;
      expect(FlagPlan.fromMap((jsonDecode(op.payloadJson) as Map)['plan'])!.remindAt, at);
    });
  });
}

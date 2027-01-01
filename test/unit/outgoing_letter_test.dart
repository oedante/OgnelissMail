// Письмо собирается к отправке в одном месте (01.01.2027): «Отправить» и
// «Отправить позже» кладут в очередь одно и то же; предел очереди — для обоих.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/platform/file_pick.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/outgoing_letter.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _letter = OutgoingLetter(
  accountId: 'a1',
  fromEmail: 'me@example.com',
  from: const EmailAddress(email: 'office@example.com', displayName: 'Приёмная'),
  to: const [EmailAddress(email: 'boss@example.com', displayName: 'Начальник')],
  cc: const [EmailAddress(email: 'copy@example.com')],
  bcc: const [EmailAddress(email: 'hidden@example.com')],
  subject: 'Отчёт',
  bodyHtml: '<table><tr><td>1</td></tr></table>',
  bodyPlain: '1',
  inReplyTo: '<one@example.com>',
  attachments: [(name: 'a.pdf', contentType: 'application/pdf', bytes: Uint8List.fromList([1, 2, 3]))],
  importance: 'High',
  sensitivity: 'Private',
  requestDeliveryReport: true,
  requestReadReceipt: true,
  quoteImages: (accountId: 'a1', emailId: 'src'),
  dropDraft: (accountId: 'a1', id: 'd1', folderId: 'drafts'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('очередь', () {
    late AppDatabase db;
    late ProviderContainer c;
    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      SharedPreferences.setMockInitialValues({});
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
      ]);
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me',
          username: 'me', createdAt: DateTime(2026)));
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    test('сейчас и позже — одно и то же письмо', () async {
      final q = c.read(offlineSendProvider);
      final at = DateTime.now().add(const Duration(days: 1));
      await _letter.queueAt(q, at);
      await _letter.queueWithUndo(q, const Duration(hours: 1));
      final rows = await db.select(db.syncQueue).get();
      final [later, now] = [for (final r in rows) jsonDecode(r.payloadJson) as Map<String, dynamic>];
      expect(DateTime.parse(later['scheduledAt'] as String), at);
      expect(later['clientId'], isNot(now['clientId']));
      for (final p in [later, now]) {
        p..remove('scheduledAt')..remove('clientId');
      }
      expect(later, now);
      expect(now.keys, containsAll(['from', 'bcc', 'inReplyTo', 'attachments', 'dsn', 'mdn', 'quoteImages', 'dropDraft']));
      expect((now['attachments'] as List).single, {'name': 'a.pdf', 'contentType': 'application/pdf', 'base64': 'AQID'});
    });

    test('очередь полна — письмо не принято ни сейчас, ни позже', () async {
      await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
          accountId: 'a1', operationType: 'send_email', targetId: 'big', createdAt: DateTime.now(),
          payloadJson: 'x' * OfflineSendService.maxQueueBytes, lastAttemptAt: const Value(null)));
      final q = c.read(offlineSendProvider);
      final full = throwsA(isA<StateError>().having((e) => e.message, 'message', 'offline_queue_full'));
      await expectLater(_letter.queueAt(q, DateTime.now().add(const Duration(days: 1))), full);
      await expectLater(_letter.queueWithUndo(q, Duration.zero), full);
      // И в «Исходящих» не осталось письма, которое никогда не уйдёт.
      expect(await db.select(db.emails).get(), isEmpty);
    });

    test('размер очереди считается по всем письмам', () async {
      expect(await db.queuePayloadBytes(), 0);
      for (final n in [10, 32]) {
        await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
            accountId: 'a1', operationType: 'send_email', targetId: '$n', createdAt: DateTime.now(), payloadJson: 'x' * n));
      }
      expect(await db.queuePayloadBytes(), 42);
    });
  });

  test('вложения: из памяти и с диска; пропавший файл останавливает отправку', () async {
    final dir = Directory.systemTemp.createTempSync('letter');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/план.xlsx')..writeAsBytesSync([7, 8]);
    final read = await readAttachments([
      ChosenFile(name: 'a.txt', size: 1, bytes: Uint8List.fromList([5])),
      ChosenFile(name: 'план.xlsx', size: 2, path: file.path),
    ]);
    expect([for (final f in read) (f.name, f.contentType, f.bytes.toList().toString())], [
      ('a.txt', 'text/plain', '[5]'),
      ('план.xlsx', 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', '[7, 8]'),
    ]);
    await expectLater(readAttachments([ChosenFile(name: 'нет.pdf', size: 1, path: '${dir.path}/нет.pdf')]),
        throwsA(isA<MissingFile>().having((e) => e.name, 'name', 'нет.pdf')));
  });

  test('тип файла; .eml — без типа', () {
    expect(mimeForName('Фото.HEIC'), 'image/heic');
    expect(mimeForName('письмо.eml'), isNull);
    expect(mimeForName('без расширения'), isNull);
  });

  test('вложения исходного письма: встроенная картинка — не вложение, встроенный PDF — вложение', () {
    expect(
        originalAttachmentNames(jsonEncode([
          {'id': '1', 'name': 'логотип.png', 'mimeType': 'image/png', 'isInline': true},
          {'id': '2', 'name': 'смета.pdf', 'mimeType': 'application/pdf', 'isInline': true},
          {'id': '3', 'name': 'акт.docx', 'isInline': false},
        ])),
        ['акт.docx', 'смета.pdf']);
    expect(originalAttachmentNames('не json'), isEmpty);
    expect(originalAttachmentNames(null), isEmpty);
  });
}

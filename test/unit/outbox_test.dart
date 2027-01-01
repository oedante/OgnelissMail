// «Исходящие», как в Outlook (21.11.2026): письмо с отсчётом — сразу в
// списке; «Отменить» возвращает его в «Черновики»; неотправленное остаётся
// с ошибкой; отправляемое отменить нельзя; отправленное пропадает.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/screens/outbox_screen.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/features/compose/minimized_compose.dart' show MinimizedLetter;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    SharedPreferences.setMockInitialValues({});
    container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
    ]);
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me',
        username: 'me', createdAt: DateTime(2026)));
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  /// Список «Исходящих», когда поток из базы его обновит.
  Future<List<OutboxItem>> items([bool Function(List<OutboxItem>)? until]) async {
    final sub = container.listen(outboxItemsProvider, (_, _) {});
    try {
      for (var i = 0; i < 50; i++) {
        final v = container.read(outboxItemsProvider).value;
        if (v != null && (until == null || until(v))) return v;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      return container.read(outboxItemsProvider).value ?? const [];
    } finally {
      sub.close();
    }
  }

  Future<int> failed(String subject, String error) => db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
        accountId: 'a1',
        operationType: 'send_failed',
        targetId: 'q_$subject',
        payloadJson: jsonEncode({
          'to': [{'email': 'boss@example.com', 'displayName': 'Начальник'}],
          'subject': subject,
          'bodyHtml': '<p>Текст <b>письма</b></p>',
        }),
        createdAt: DateTime.now(),
        errorMessage: Value(error),
      ));

  test('письмо с отсчётом — сразу в «Исходящих»; «Отменить» — в черновики', () async {
    final service = container.read(offlineSendProvider);
    final id = await service.scheduleUndoSend(
      accountId: 'a1',
      fromEmail: 'me@example.com',
      to: const [EmailAddress(email: 'boss@example.com', displayName: 'Начальник')],
      subject: 'Отчёт',
      bodyHtml: '<p>Привет</p>',
      window: const Duration(hours: 1),
    );
    final list = await items((l) => l.isNotEmpty);
    expect(list, hasLength(1));
    final item = list.single;
    expect(item.subject, 'Отчёт');
    expect(item.to, 'Начальник');
    expect(item.preview, 'Привет');
    expect(item.waiting(DateTime.now()), isTrue);
    expect(item.cancellable, isTrue);

    final op = await (db.select(db.syncQueue)..where((q) => q.id.equals(item.queueId))).getSingle();
    expect(await service.cancelToDraft(op), id);
    expect(await db.select(db.syncQueue).get(), isEmpty);
    final row = await (db.select(db.emails)..where((e) => e.id.equals(id))).getSingle();
    expect(row.folderId, 'drafts');
    expect(row.isDraft, isTrue);
  });

  test('не отправленное — с ошибкой; «Отменить» — в черновики', () async {
    await failed('Счёт', 'Сервер не принял письмо');
    final item = (await items((l) => l.isNotEmpty)).single;
    expect(item.failed, isTrue);
    expect(item.error, 'Сервер не принял письмо');
    expect(item.cancellable, isTrue);
    final op = await (db.select(db.syncQueue)..where((q) => q.id.equals(item.queueId))).getSingle();
    final draftId = await container.read(offlineSendProvider).cancelToDraft(op);
    expect(draftId, isNotNull);
    expect(await db.select(db.syncQueue).get(), isEmpty);
    final draft = await (db.select(db.emails)..where((e) => e.id.equals(draftId!))).getSingle();
    expect(draft.subject, 'Счёт');
  });

  test('отправляемое отменить нельзя; отправленное пропадает из списка', () async {
    final id = await failed('Акт', '');
    await (db.update(db.syncQueue)..where((q) => q.id.equals(id)))
        .write(SyncQueueCompanion(operationType: const Value('send_inflight'), lastAttemptAt: Value(DateTime.now())));
    final item = (await items((l) => l.isNotEmpty && l.single.sending)).single;
    expect(item.sending, isTrue);
    expect(item.cancellable, isFalse);
    final op = await (db.select(db.syncQueue)..where((q) => q.id.equals(id))).getSingle();
    expect(await container.read(offlineSendProvider).cancelToDraft(op), isNull);
    expect(await db.select(db.syncQueue).get(), hasLength(1), reason: 'письмо остаётся, пока отправляется');

    // Отправилось — строка очереди удалена, в списке пусто.
    await (db.delete(db.syncQueue)..where((q) => q.id.equals(id))).go();
    expect(await items((l) => l.isEmpty), isEmpty);
  });

  // Отзыв пользователя 27.12.2026: отложил письмо, вернулся добавить файл — и
  // не смог.
  group('запланированное письмо', () {
    Future<OutboxItem> plan() async {
      await container.read(offlineSendProvider).scheduleSend(
            accountId: 'a1',
            to: const [EmailAddress(email: 'boss@example.com', displayName: 'Начальник')],
            subject: 'Смета',
            bodyHtml: '<p>Смета</p>',
            inReplyTo: '<one@example.com> <two@example.com>',
            importance: 'High',
            requestReadReceipt: true,
            scheduledAt: DateTime.now().add(const Duration(days: 1)),
          );
      return (await items((l) => l.isNotEmpty)).single;
    }

    Future<SyncQueueData> row(OutboxItem i) =>
        (db.select(db.syncQueue)..where((q) => q.id.equals(i.queueId))).getSingle();

    test('в «Исходящих» отмечено; правка сохраняет переписку, важность и время', () async {
      final item = await plan();
      expect(item.planned(DateTime.now()), isTrue);
      final op = await row(item);
      final id = await container.read(offlineSendProvider).cancelToDraft(op);
      final draft = await (db.select(db.emails)..where((e) => e.id.equals(id!))).getSingle();
      expect(draft.referencesStr, '<one@example.com> <two@example.com>');
      final r = MinimizedLetter.fromJson(
          jsonDecode(jsonEncode(resumeOf(op, draftId: id!, sendAt: item.scheduledAt).toJson())))!;
      expect(r.draftId, id);
      expect(r.importance, 'High');
      expect(r.readReceipt, isTrue);
      expect(r.sendAt!.difference(item.scheduledAt!).inSeconds, 0);
    });

    test('другое время — видно в списке, даже если длина записи та же', () async {
      final item = await plan();
      final at = item.scheduledAt!.add(const Duration(days: 1));
      expect(await container.read(offlineSendProvider).rescheduleQueued(item.queueId, at), isTrue);
      final moved = (await items((l) => l.isNotEmpty && l.single.scheduledAt != item.scheduledAt)).single;
      expect(moved.scheduledAt, at);
    });

    test('«Удалить» — ни в очереди, ни в «Черновиках»; уходящее не удаляется', () async {
      final service = container.read(offlineSendProvider);
      final item = await plan();
      final op = await row(item);
      await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id)))
          .write(SyncQueueCompanion(operationType: const Value('send_inflight'), lastAttemptAt: Value(DateTime.now())));
      expect(await service.deleteQueued(op), isFalse);
      await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id)))
          .write(const SyncQueueCompanion(operationType: Value('send_email'), lastAttemptAt: Value(null)));
      expect(await service.deleteQueued(op), isTrue);
      expect(await db.select(db.syncQueue).get(), isEmpty);
      expect(await db.select(db.emails).get(), isEmpty);
    });
  });
}

// «Свернуть письмо» (2.7.18): список свёрнутых писем, его хранение, сверка
// с «Черновиками» и возврат цитаты ответа под редактор.

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/minimized_compose.dart';
import 'package:ogneliss/services/mail/draft_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

MinimizedLetter _letter(String id, {String kind = 'new', int? quote}) => MinimizedLetter(
      draftId: id,
      accountId: 'a1',
      subject: 'Тема $id',
      to: 'Анна',
      kind: kind,
      at: DateTime(2026, 12, 8, 10),
      quoteLength: quote,
    );

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  late ProviderContainer c;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    DraftSyncService.editing.clear();
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<void> draft(String id) => db.into(db.emails).insert(EmailsCompanion.insert(
        id: id,
        accountId: 'a1',
        folderId: 'drafts',
        fromEmail: 'me@corp.example',
        toRecipients: '[]',
        subject: 'Тема $id',
        bodyPlain: const Value('<p>Текст</p>'),
        receivedAt: DateTime(2026, 12, 8, 10),
      ));

  test('новое свёрнутое — первым; то же письмо заменяется; больше пяти — старое уходит', () async {
    final n = c.read(minimizedComposeProvider.notifier);
    for (var i = 1; i <= 3; i++) {
      await n.put(_letter('draft-$i'));
    }
    expect([for (final l in c.read(minimizedComposeProvider)) l.draftId], ['draft-3', 'draft-2', 'draft-1']);

    await n.put(_letter('draft-1', kind: 'reply'));
    expect([for (final l in c.read(minimizedComposeProvider)) l.draftId], ['draft-1', 'draft-3', 'draft-2']);
    expect(c.read(minimizedComposeProvider).first.kind, 'reply');

    // Свёрнутый черновик «ещё правится»; вытесненный из списка — снова
    // обычный (синхронизация выгрузит его).
    DraftSyncService.editing.addAll(['draft-2', 'draft-3']);
    for (var i = 4; i <= 6; i++) {
      await n.put(_letter('draft-$i'));
    }
    expect(c.read(minimizedComposeProvider), hasLength(MinimizedComposeNotifier.max));
    expect(c.read(minimizedComposeProvider).map((l) => l.draftId), isNot(contains('draft-2')));
    expect(DraftSyncService.editing, isNot(contains('draft-2')));
    expect(DraftSyncService.editing, contains('draft-3'));
  });

  test('список переживает перезапуск приложения', () async {
    await c.read(minimizedComposeProvider.notifier).put(_letter('draft-1', kind: 'forward', quote: 120));
    final raw = prefs.getString('minimized_compose_v1');
    expect(raw, isNotNull);
    expect((jsonDecode(raw!) as List).single['kind'], 'forward');

    final again = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    addTearDown(again.dispose);
    final l = again.read(minimizedComposeProvider).single;
    expect(l.draftId, 'draft-1');
    expect(l.kind, 'forward');
    expect(l.quoteLength, 120);
    expect(l.subject, 'Тема draft-1');
  });

  test('открыли черновик — из списка; «Убрать из списка» — отпускает черновики', () async {
    final n = c.read(minimizedComposeProvider.notifier);
    await n.put(_letter('draft-1'));
    await n.put(_letter('draft-2'));

    expect(n.take('draft-x'), isNull);
    final l = n.take('draft-1');
    expect(l?.draftId, 'draft-1');
    await pumpEventQueue();
    expect(c.read(minimizedComposeProvider).map((l) => l.draftId), ['draft-2']);

    DraftSyncService.editing.add('draft-2');
    await n.clear();
    expect(c.read(minimizedComposeProvider), isEmpty);
    expect(DraftSyncService.editing, isEmpty);
  });

  test('письмо, черновика которого больше нет, пропадает из списка', () async {
    final n = c.read(minimizedComposeProvider.notifier);
    await draft('draft-1');
    await n.put(_letter('draft-1'));
    await n.put(_letter('draft-2')); // отправлено с другого устройства
    await n.prune();
    expect(c.read(minimizedComposeProvider).map((l) => l.draftId), ['draft-1']);
  });

  test('возврат ждёт записи черновика', () async {
    var written = false;
    MinimizedComposeNotifier.saving(
        'draft-1', Future<void>.delayed(const Duration(milliseconds: 20), () => written = true));
    await MinimizedComposeNotifier.saved('draft-1');
    expect(written, isTrue);
    // Ничего не сохраняется — сразу.
    await MinimizedComposeNotifier.saved('draft-2');
  });

  group('цитата ответа', () {
    const quote = '<div id="divRplyFwdMsg" style="border:none"><p><b>От:</b> Анна</p></div><div><p>Исходное</p></div>';
    const text = '<p>Добрый день!</p><p>Согласовано.</p>';
    const body = '$text<div><br></div>$quote';

    test('отделяется от текста по длине', () {
      final s = MinimizedComposeNotifier.splitQuote(body, quote.length);
      expect(s, isNotNull);
      expect(s!.body, text);
      expect(s.quote, quote);
    });

    test('не на месте — черновик открывается целиком', () {
      // Черновик правили в другом месте: длина не совпадает.
      expect(MinimizedComposeNotifier.splitQuote('<p>Ещё</p>$body', quote.length + 3), isNull);
      expect(MinimizedComposeNotifier.splitQuote(body, null), isNull);
      expect(MinimizedComposeNotifier.splitQuote(body, 0), isNull);
      expect(MinimizedComposeNotifier.splitQuote('<p>x</p>', 500), isNull);
      // Без пустой строки перед цитатой.
      expect(MinimizedComposeNotifier.splitQuote('$text$quote', quote.length), isNull);
    });
  });

  test('запись с ошибками в настройках не мешает', () async {
    await prefs.setString('minimized_compose_v1', jsonEncode([
      {'id': 'draft-1', 'acc': 'a1', 'at': 1, 'kind': 'странный'},
      {'id': '', 'acc': 'a1', 'at': 1},
      'мусор',
      {'id': 'draft-1', 'acc': 'a1', 'at': 2},
    ]));
    final again = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    addTearDown(again.dispose);
    final list = again.read(minimizedComposeProvider);
    expect(list, hasLength(1));
    expect(list.single.kind, 'new');
  });
}

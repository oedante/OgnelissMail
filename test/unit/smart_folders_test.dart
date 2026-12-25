// Умные папки (29.11.2026): хранятся на устройстве, условия — фильтры ленты,
// категория, отправитель, слова, период, ящики.

import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show MailFilter;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/smart_folders.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/temp_dir.dart';

void main() {
  test('значок: выбранный сохраняется; «Авто» — по условию; незнакомый ключ — «Авто»', () {
    const f = SmartFolder(id: 's', name: 'Счета', words: 'счёт', icon: 'bills');
    final back = SmartFolder.fromJson(f.toJson())!;
    expect(back.icon, 'bills');
    expect(smartFolderIcon(back), smartFolderIcons['bills']);
    final auto = back.copyWith(clearIcon: true);
    expect(auto.icon, isNull);
    expect(auto.toJson().containsKey('icon'), isFalse);
    expect(smartFolderIcon(auto), smartFolderAutoIcon(auto));
    final odd = SmartFolder.fromJson({...f.toJson(), 'icon': 'нет-такого'})!;
    expect(odd.icon, isNull);
  });

  test('папка сохраняется и читается обратно', () {
    const f = SmartFolder(
      id: 'sf1',
      name: 'Сметы',
      flags: {MailFilter.unread, MailFilter.attachments},
      category: 'Проекты',
      from: 'corp.example, Иванов',
      words: 'смета договор',
      days: 30,
      accountIds: ['a1'],
    );
    final back = SmartFolder.fromJson(f.toJson())!;
    expect(back.name, 'Сметы');
    expect(back.flags, {MailFilter.unread, MailFilter.attachments});
    expect((back.category, back.from, back.words, back.days), ('Проекты', 'corp.example, Иванов', 'смета договор', 30));
    expect(back.accountIds, ['a1']);
    expect(back.senders, ['corp.example', 'Иванов']);
    expect(SmartFolder.fromJson({'id': 'x', 'name': ' '}), isNull, reason: 'без названия — нет папки');
    expect(const SmartFolder(id: 'e', name: 'Пусто').hasConditions, isFalse);
    expect(back.scope(['a1', 'a2']), ['a1']);
    expect(const SmartFolder(id: 'e', name: 'Все').scope(['a1', 'a2']), ['a1', 'a2']);
  });

  test('отборы «Избранного» до 2.7.6 — включёнными умными папками; удалённая не возвращается', () async {
    // В «Избранном» были включены «С флагом» и «На контроле» (остальные
    // отборы скрыты).
    SharedPreferences.setMockInitialValues({
      'drawer_quick_hidden': ['unread', 'vip', 'attachments', 'later', 'triage', 'calendar', 'contacts'],
    });
    final prefs = await SharedPreferences.getInstance();
    var c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    bool on(String id) => c.read(smartFoldersProvider).firstWhere((f) => f.id == id).enabled;
    expect(on('preset_flagged'), isTrue);
    expect(on('preset_control'), isTrue);
    expect(on('preset_vip'), isFalse);
    expect(on('preset_later'), isFalse);
    expect(on('preset_unread'), isTrue, reason: 'готовая папка — включена всегда');
    await c.read(smartFoldersProvider.notifier).remove('preset_vip');
    c.dispose();
    c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    expect(c.read(smartFoldersProvider).any((f) => f.id == 'preset_vip'), isFalse);
    expect(on('preset_control'), isTrue, reason: 'сохранено');
    c.dispose();
  });

  test('для каких ящиков: открытый, все, выбранные; в меню — по открытому ящику', () {
    const view = SmartFolder(id: 'v', name: 'v', flags: {MailFilter.unread}, followView: true);
    const all = SmartFolder(id: 'a', name: 'a', flags: {MailFilter.unread});
    const work = SmartFolder(id: 'w', name: 'w', flags: {MailFilter.unread}, accountIds: ['work']);
    const active = ['work', 'home', 'gmail'];
    expect(view.scope(active, view: ['home']), ['home'], reason: 'открыт личный — его письма');
    expect(view.scope(active, view: active), active, reason: 'хаб аккаунтов — все');
    expect(all.scope(active, view: ['home']), active);
    expect(work.scope(active, view: ['home']), ['work']);
    expect(work.visibleIn(['home']), isFalse, reason: 'рабочая папка не видна в личном ящике');
    expect(work.visibleIn(['work']), isTrue);
    expect(work.visibleIn(active), isTrue, reason: 'в хабе видны все');
    expect(view.visibleIn(['home']) && all.visibleIn(['home']), isTrue);
    expect(SmartFolder.fromJson(view.toJson())!.followView, isTrue);
    expect(SmartFolder.fromJson(all.toJson())!.followView, isFalse);
  });

  test('готовые папки 2.7.6 (все ящики) — для открытого ящика; свои — как были', () async {
    SharedPreferences.setMockInitialValues({
      SmartFoldersNotifier.prefsKey: '[{"id":"preset_unread","name":"","preset":"smartPresetUnread","flags":["unread"]},'
          '{"id":"preset_flagged","name":"Важное","preset":"smartPresetFlagged","flags":["flagged"]},'
          '{"id":"sf1","name":"Сметы","words":"смета"}]',
      'smart_presets_seen_v1': [for (final p in SmartFolder.presets) p.id],
    });
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    SmartFolder f(String id) => c.read(smartFoldersProvider).firstWhere((x) => x.id == id);
    expect(f('preset_unread').followView, isTrue);
    expect(f('preset_flagged').followView, isFalse, reason: 'переименованную не трогаем');
    expect(f('sf1').followView, isFalse);
    c.dispose();
  });

  test('период: сегодня и последние N дней', () {
    final now = DateTime(2026, 11, 29, 15, 30);
    expect(const SmartFolder(id: 'a', name: 'a', days: 1).since(now), DateTime(2026, 11, 29));
    expect(const SmartFolder(id: 'a', name: 'a', days: 7).since(now), DateTime(2026, 11, 23));
    expect(const SmartFolder(id: 'a', name: 'a').since(now), isNull);
  });

  test('запросы к индексу поиска: все слова, любой отправитель', () {
    expect(EmailListFilter.ftsAllWords('Смета, «договор»'), '"смета"* "договор"*');
    expect(EmailListFilter.ftsAllWords(' ,; '), isNull);
    expect(EmailListFilter.ftsSenders(['ivanov@corp.example', 'Петров']),
        'from_text : "ivanov corp example" * OR from_text : "петров" *');
  });

  group('отбор писем в базе', () {
    late Directory dir;
    late AppDatabase db;

    Future<void> mail(String id, String account,
        {required String subject,
        required String fromName,
        required String fromEmail,
        String body = '',
        bool read = true,
        bool files = false,
        String? categories,
        String? tags,
        String folder = 'INBOX',
        String? messageId,
        DateTime? at}) async {
      await db.into(db.emails).insert(EmailsCompanion.insert(
            id: id,
            accountId: account,
            folderId: folder,
            fromEmail: fromEmail,
            fromName: Value(fromName),
            toRecipients: '[]',
            subject: subject,
            bodyPreview: Value(body),
            receivedAt: at ?? DateTime(2026, 11, 28),
            isRead: Value(read),
            hasAttachments: Value(files),
            categoriesStr: Value(categories),
            tagsStr: Value(tags),
            internetMessageId: Value(messageId),
          ));
      await db.indexEmailFts(
          emailId: id, accountId: account, subject: subject, fromText: '$fromName $fromEmail', body: body);
    }

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('smart_folders');
      db = AppDatabase.forTesting(NativeDatabase(File('${dir.path}/t.db')));
      for (final a in ['a1', 'a2']) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: a, type: 7, email: '$a@example.com', displayName: a, username: a, createdAt: DateTime(2026)));
      }
      await db.into(db.folders).insert(FoldersCompanion.insert(
          id: 'Trash', accountId: 'a1', displayName: 'Удалённые', type: const Value(3)));
      await mail('m1', 'a1',
          subject: 'Смета по объекту', fromName: 'Иванов Пётр', fromEmail: 'ivanov@corp.example',
          body: 'Договор во вложении', read: false, files: true, categories: 'Проекты');
      await mail('m2', 'a1',
          subject: 'Обед', fromName: 'Иванов Пётр', fromEmail: 'ivanov@corp.example', read: false);
      await mail('m3', 'a2',
          subject: 'СМЕТА на ремонт', fromName: 'Сидорова', fromEmail: 'sid@home.example',
          read: false, tags: 'Проекты');
      await mail('m4', 'a1',
          subject: 'Смета старая', fromName: 'Иванов Пётр', fromEmail: 'ivanov@corp.example',
          read: false, folder: 'Trash');
      await mail('m5', 'a2',
          subject: 'Смета прошлогодняя', fromName: 'Петров', fromEmail: 'petrov@corp.example',
          at: DateTime(2025, 11, 1));
    });

    tearDown(() async {
      await db.close();
      await dir.remove();
    });

    Future<List<String>> ids(SmartFolder f, {List<String> accounts = const ['a1', 'a2'], bool unread = false}) async {
      final excluded = await db.excludedFolderIds();
      final rows = await db
          .watchAllAccountsUnifiedPage(
              accountIds: f.scope(accounts),
              limit: 50,
              offset: 0,
              filter: f.sqlFilter(now: DateTime(2026, 11, 29), excludedFolders: excluded, unreadOnly: unread))
          .first;
      return [for (final r in rows) r.id]..sort();
    }

    test('слова — без учёта регистра и для кириллицы; корзина не входит', () async {
      expect(await ids(const SmartFolder(id: 's', name: 's', words: 'смета')), ['m1', 'm3', 'm5']);
      expect(await ids(const SmartFolder(id: 's', name: 's', words: 'смета договор')), ['m1'],
          reason: 'все слова — в теме и тексте');
    });

    test('отправитель: имя, адрес или домен; несколько — любой', () async {
      expect(await ids(const SmartFolder(id: 's', name: 's', from: 'иванов')), ['m1', 'm2']);
      expect(await ids(const SmartFolder(id: 's', name: 's', from: 'corp.example')), ['m1', 'm2', 'm5']);
      expect(await ids(const SmartFolder(id: 's', name: 's', from: 'Сидорова; petrov@corp.example')), ['m3', 'm5']);
    });

    test('условия вместе: непрочитанные, вложения, категория, период, ящики', () async {
      expect(await ids(const SmartFolder(id: 's', name: 's', flags: {MailFilter.unread}, words: 'смета')),
          ['m1', 'm3']);
      expect(await ids(const SmartFolder(id: 's', name: 's', flags: {MailFilter.attachments})), ['m1']);
      expect(await ids(const SmartFolder(id: 's', name: 's', category: 'Проекты')), ['m1', 'm3'],
          reason: 'категория Exchange и тег на телефоне');
      expect(await ids(const SmartFolder(id: 's', name: 's', words: 'смета', days: 30)), ['m1', 'm3']);
      expect(await ids(const SmartFolder(id: 's', name: 's', words: 'смета', accountIds: ['a2'])), ['m3', 'm5']);
    });

    test('число непрочитанных для плитки', () async {
      final excluded = await db.excludedFolderIds();
      const f = SmartFolder(id: 's', name: 's', words: 'смета');
      final n = await db
          .watchAllAccountsCount(
              accountIds: const ['a1', 'a2'], filter: f.sqlFilter(excludedFolders: excluded, unreadOnly: true))
          .first;
      expect(n, 2);
    });

    test('умная папка — только отбор: копия письма в другой папке не считается и не показывается дважды', () async {
      // Gmail: одно письмо во «Входящих» и в папке ярлыка.
      await mail('g1', 'a2',
          subject: 'Смета Gmail', fromName: 'Орлов', fromEmail: 'orlov@corp.example', read: false,
          messageId: '<x1@corp.example>');
      await mail('g2', 'a2',
          subject: 'Смета Gmail', fromName: 'Орлов', fromEmail: 'orlov@corp.example', read: false,
          folder: 'Проект', messageId: '<x1@corp.example>');
      const f = SmartFolder(id: 's', name: 's', from: 'orlov');
      final n = await db
          .watchAllAccountsCount(accountIds: const ['a2'], filter: f.sqlFilter(unreadOnly: true))
          .first;
      expect(n, 1);
      final rows = await db
          .watchAllAccountsUnifiedPage(accountIds: const ['a2'], limit: 50, offset: 0, filter: f.sqlFilter())
          .first;
      expect(AppDatabase.dedupCopies(rows).length, 1, reason: 'лента склеивает копии по Message-ID');
    });
  });
}

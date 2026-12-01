// Метка папки у письма в ленте (01.12.2026, просьба владельца: «будем
// менять основные папки на значки. И для вложенных папок или не относящихся
// к стандартным сделаем в настройках выбор»): все имена / только свои /
// без имён — значки.

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/feed_folder_badge.dart';
import 'package:ogneliss/features/mail/widgets/email_list_tile.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.accounts).insert(AccountsCompanion.insert(
      id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
  for (final (id, name, type, parent) in [
    ('inbox', 'Входящие', FolderType.inbox, null),
    ('sent', 'Отправленные', FolderType.sent, null),
    ('toir', 'ТОиР', FolderType.custom, 'root'),
    ('sub', 'Заявки', FolderType.custom, 'toir'),
    ('conv', 'Журнал бесед', FolderType.custom, 'root'),
  ]) {
    await db.into(db.folders).insert(FoldersCompanion.insert(
        id: id, accountId: 'a1', displayName: name, type: Value(type.index), parentId: Value(parent)));
  }
  return db;
}

EmailModel _mail(String folderId, String folderName) => EmailModel(
      id: 'm-$folderId',
      accountId: 'a1',
      folderId: folderId,
      folderName: folderName,
      from: const EmailAddress(email: 'sender', displayName: 'Клинов Андрей Сергеевич'),
      to: const [],
      subject: 'Тест',
      bodyPreview: 'Доброе утро',
      receivedAt: DateTime.now(),
    );

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  group('какой папке — значок', () {
    FeedFolderBadge of(FolderBadgeMode m, String name, [FeedFolderShape? s]) => FeedFolderBadge.of(m, name, s);
    final sent = (type: FolderType.sent.index, nested: false);
    final own = (type: FolderType.custom.index, nested: false);
    final nested = (type: FolderType.custom.index, nested: true);

    test('«Названия всех папок» — названия, как раньше', () {
      expect(of(FolderBadgeMode.allNames, 'Отправленные', sent).icon, isNull);
      expect(of(FolderBadgeMode.allNames, 'ТОиР', own).icon, isNull);
    });

    test('«Только своих»: стандартные и служебные — значком, свои — названием', () {
      expect(of(FolderBadgeMode.ownNames, 'Отправленные', sent).icon, AppIcons.send);
      expect(of(FolderBadgeMode.ownNames, 'Журнал бесед', own).icon, AppIcons.chat_bubble);
      expect(of(FolderBadgeMode.ownNames, 'ТОиР', own).icon, isNull);
      expect(of(FolderBadgeMode.ownNames, 'Заявки', nested).icon, isNull);
      // Папки, которых нет в базе: по названию.
      expect(of(FolderBadgeMode.ownNames, 'Outbox').icon, AppIcons.outbox, reason: 'локальные «Исходящие»');
      expect(of(FolderBadgeMode.ownNames, 'Drafts').icon, AppIcons.drafts);
      expect(of(FolderBadgeMode.ownNames, 'INBOX').icon, AppIcons.inbox);
      expect(of(FolderBadgeMode.ownNames, '[Gmail]/Sent Mail').icon, AppIcons.send);
    });

    test('«Без названий»: своя — значок папки, вложенная — со стрелкой', () {
      expect(of(FolderBadgeMode.icons, 'Отправленные', sent).icon, AppIcons.send);
      final top = of(FolderBadgeMode.icons, 'ТОиР', own);
      expect(top.icon, AppIcons.folder);
      expect(top.nested, isFalse);
      final sub = of(FolderBadgeMode.icons, 'Заявки', nested);
      expect(sub.icon, AppIcons.folder);
      expect(sub.nested, isTrue);
    });
  });

  test('папки из базы: тип и вложенность (родитель — тоже папка ящика)', () async {
    final db = await _db();
    final c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
    addTearDown(() async {
      c.dispose();
      await db.close();
    });
    // Поток без слушателя приостановлен — слушаем, как строка ленты.
    final sub = c.listen(feedFolderShapesProvider, (_, _) {});
    addTearDown(sub.close);
    final shapes = await c.read(feedFolderShapesProvider.future);
    expect(shapes['a1|sent'], (type: FolderType.sent.index, nested: false));
    expect(shapes['a1|toir']!.nested, isFalse, reason: 'родитель — корень ящика, его нет среди папок');
    expect(shapes['a1|sub']!.nested, isTrue);
  });

  testWidgets('строка ленты: значок вместо «Отправленные», своя папка — по настройке', (tester) async {
    final semantics = tester.ensureSemantics();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    Future<void> pump(String folderId, String name) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
        child: MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
            body: ListView(children: [EmailListTile(email: _mail(folderId, name), showFolderBadge: true, onTap: () {})]),
          ),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // По умолчанию — «только свои»: стандартная — значком (название — для
    // чтения с экрана), своя — названием.
    await pump('sent', 'Отправленные');
    expect(find.text('Отправленные'), findsNothing);
    expect(find.byIcon(AppIcons.send), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Отправленные')), findsWidgets, reason: 'название читается с экрана');
    await pump('sub', 'Заявки');
    expect(find.textContaining('Заявки'), findsOneWidget);

    // «Без названий»: вложенная своя — стрелка и папка.
    await prefs.setString(FolderBadgeModeNotifier.prefKey, FolderBadgeMode.icons.name);
    await tester.pumpWidget(const SizedBox());
    await pump('sub', 'Заявки');
    expect(find.textContaining('Заявки'), findsNothing);
    expect(find.byIcon(AppIcons.subdirectory_arrow_right), findsOneWidget);

    // «Названия всех папок» — как раньше.
    await prefs.setString(FolderBadgeModeNotifier.prefKey, FolderBadgeMode.allNames.name);
    await tester.pumpWidget(const SizedBox());
    await pump('sent', 'Отправленные');
    expect(find.textContaining('Отправленные'), findsOneWidget);
    expect(find.byIcon(AppIcons.send), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
    semantics.dispose();
  });
}

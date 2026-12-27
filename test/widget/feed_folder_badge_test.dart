// Названия папок у писем в ленте (01.12.2026, 2.7.9, решение владельца):
// «показывать названия папок, не показывать названия папок»; значки папок
// вместо названий (2.7.8) убраны, прежняя настройка переносится.

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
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
  await db.into(db.folders).insert(FoldersCompanion.insert(
      id: 'sent', accountId: 'a1', displayName: 'Отправленные', type: Value(FolderType.sent.index)));
  // «Входящие» сервера на другом языке: узнаём по типу папки.
  await db.into(db.folders).insert(FoldersCompanion.insert(
      id: 'in', accountId: 'a1', displayName: 'Posteingang', type: Value(FolderType.inbox.index)));
  await db.into(db.folders).insert(FoldersCompanion.insert(
      id: 'work', accountId: 'a1', displayName: 'Проекты', type: Value(FolderType.custom.index)));
  return db;
}

EmailModel _mail({String folderId = 'sent', String folderName = 'Sent Items'}) => EmailModel(
      id: 'm1',
      accountId: 'a1',
      folderId: folderId,
      folderName: folderName,
      from: const EmailAddress(email: 'sender', displayName: 'Козлов Андрей Сергеевич'),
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

  test('прежние значения настройки (2.7.8) переносятся', () {
    expect(FolderBadgeModeNotifier.fromPref(null), FolderBadgeMode.show, reason: 'по умолчанию — показывать');
    expect(FolderBadgeModeNotifier.fromPref('allNames'), FolderBadgeMode.show);
    expect(FolderBadgeModeNotifier.fromPref('ownNames'), FolderBadgeMode.show);
    expect(FolderBadgeModeNotifier.fromPref('icons'), FolderBadgeMode.hide);
    expect(FolderBadgeModeNotifier.fromPref('hide'), FolderBadgeMode.hide);
    expect(FolderBadgeModeNotifier.fromPref('show'), FolderBadgeMode.show);
  });

  testWidgets('строка ленты: название папки — по настройке, значков нет', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    Future<void> pump() async {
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
          home: Scaffold(body: ListView(children: [EmailListTile(email: _mail(), showFolderBadge: true, onTap: () {})])),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // По умолчанию — название на языке приложения.
    await pump();
    expect(find.textContaining('Отправленные', findRichText: true), findsOneWidget);

    // «Не показывать» — без названия.
    await prefs.setString(FolderBadgeModeNotifier.prefKey, FolderBadgeMode.hide.name);
    await tester.pumpWidget(const SizedBox());
    await pump();
    expect(find.textContaining('Отправленные', findRichText: true), findsNothing);
    expect(find.text('Тест'), findsOneWidget, reason: 'строка письма на месте');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });
  testWidgets('«Входящие» не подписываются, остальные папки — да (27.12.2026)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    Future<void> pump(EmailModel mail) async {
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
          home: Scaffold(body: ListView(children: [EmailListTile(email: mail, showFolderBadge: true, onTap: () {})])),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    await pump(_mail(folderId: 'in', folderName: 'Posteingang'));
    expect(find.textContaining('Posteingang', findRichText: true), findsNothing, reason: 'по типу папки');
    // Папки в списке нет — по названию.
    await pump(_mail(folderId: 'other', folderName: 'INBOX'));
    expect(find.textContaining('Входящие', findRichText: true), findsNothing);
    await pump(_mail(folderId: 'work', folderName: 'Проекты'));
    expect(find.textContaining('Проекты', findRichText: true), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });
}

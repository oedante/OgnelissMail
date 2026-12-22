// Экран «Хранилище» (22.12.2026, снимки владельца и отзыв пользователя).
// Плитка «Хранилище» показывала базу и вложения, а экран — только кэш
// вложений «0 Б / 50.0 МБ» (порог читали как размер: «5.0 или 50.0?») и
// квоту без подписи, чья она. Теперь наверху — то же, что на плитке; у кэша
// только занятое; квота, размер и очистка — для выбранного ящика, с
// пояснением, что за место у Google.

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/utils/format_bytes.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart' show FolderType;
import 'package:ogneliss/data/models/mail_quota.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/storage/screens/storage_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/attachment_cache_service.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _mb = 1024 * 1024;
const _gb = 1024 * _mb;

class _FakeCache extends AttachmentCacheService {
  @override
  Future<int> reconcile() async => 0;
  @override
  int get currentBytes => (29.6 * _mb).round();
  @override
  int get fileCount => 548;
}

class _FakeImap extends ImapService {
  _FakeImap() : super(SecureStorageService());
  final asked = <String>[];
  @override
  Future<MailQuota?> getServerQuota(AccountModel account) async {
    asked.add(account.id);
    return MailQuota(usedBytes: (5.55 * _gb).round(), limitBytes: 15 * _gb);
  }
}

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
}

AccountModel _acc(String id, AccountType type, String name, String email) => AccountModel(
      id: id,
      type: type,
      email: email,
      displayName: name,
      username: email,
      createdAt: DateTime(2026),
    );

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('размеры: без «,0» в конце и с разделителем языка', () {
    final ru = AppLocalizations(const Locale('ru'));
    final en = AppLocalizations(const Locale('en'));
    expect(formatBytes(5 * _mb, ru), '5 МБ');
    expect(formatBytes(50 * _mb, ru), '50 МБ');
    expect(formatBytes((29.6 * _mb).round(), ru), '29,6 МБ');
    expect(formatBytes((5.25 * _gb).round(), ru), '5,25 ГБ');
    expect(formatBytes(15 * _gb, ru), '15 ГБ');
    expect(formatBytes(512, ru), '512 Б');
    expect(formatBytes((29.6 * _mb).round(), en), '29.6 MB');
    expect(formatDecimal(35.0, ru), '35');
    expect(formatDecimal(37.04, ru), '37');
    expect(formatDecimal(36.96, ru), '37');
  });

  test('Google и iCloud — по типу, серверу или адресу', () {
    expect(storageIsGoogle(_acc('g', AccountType.google, 'G', 'me@example.com')), isTrue);
    expect(storageIsGoogle(_acc('g', AccountType.imap, 'G', 'me@gmail.com')), isTrue);
    expect(storageIsGoogle(_acc('y', AccountType.yandex, 'Y', 'me@example.ru')), isFalse);
    expect(storageIsICloud(_acc('i', AccountType.imap, 'I', 'me@icloud.com')), isTrue);
    expect(storageIsICloud(_acc('w', AccountType.activesync, 'W', 'me@corp.example')), isFalse);
  });

  testWidgets('наверху — база и вложения, кэш без порога, квота выбранного ящика', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    final work = _acc('w', AccountType.activesync, 'Работа', 'me@corp.example');
    final gmail = _acc('g', AccountType.google, 'Google', 'me@gmail.com');
    final imap = _FakeImap();
    late _Accounts accounts;
    await tester.runAsync(() async {
      for (final a in [work, gmail]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: a.id, type: a.type.index, email: a.email, displayName: a.displayName, username: a.username, createdAt: a.createdAt));
      }
      await db.into(db.folders).insert(
          FoldersCompanion.insert(id: 'in', accountId: 'g', displayName: 'Входящие', type: Value(FolderType.inbox.index)));
      for (var i = 0; i < 3; i++) {
        await db.into(db.emails).insert(EmailsCompanion.insert(
              id: 'm$i',
              accountId: 'g',
              folderId: 'in',
              fromEmail: 'sender@example.com',
              toRecipients: '[]',
              subject: 'Письмо $i',
              receivedAt: DateTime(2026, 12, 20),
            ));
      }
    });
    final dbBytes = (await tester.runAsync(db.fileBytes))!;

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        attachmentCacheProvider.overrideWithValue(_FakeCache()),
        imapServiceProvider.overrideWithValue(imap),
        accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [work, gmail])),
        activeAccountProvider.overrideWith((ref) => gmail),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme(1.0),
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const StorageScreen(),
      ),
    ));
    // Строки грузятся из файлов — экран строится после них.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    accounts.put();
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }

    final ru = AppLocalizations(const Locale('ru'));
    // Наверху — то же, что на плитке «Хранилище»: база + вложения.
    final top = find.byKey(const ValueKey('storage_on_device'));
    expect(find.text('На этом устройстве'), findsOneWidget);
    expect(find.descendant(of: top, matching: find.text(formatBytes(dbBytes + (29.6 * _mb).round(), ru))), findsOneWidget);
    expect(find.descendant(of: top, matching: find.text('29,6 МБ')), findsOneWidget);
    expect(find.descendant(of: top, matching: find.text(formatBytes(dbBytes, ru))), findsOneWidget);
    expect(find.descendant(of: top, matching: find.text('Оптимизировать хранилище')), findsOneWidget);
    // Кэш: только занятое, порог — у ползунка.
    expect(tester.widget<Text>(find.byKey(const ValueKey('storage_cache_used'))).data, '29,6 МБ');
    expect(tester.widget<Text>(find.byKey(const ValueKey('storage_cache_threshold'))).data, '500 МБ');
    expect(find.textContaining(' / '), findsNothing);

    // Ящик выбран — открытый (Google); его квота и что она значит.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('storage_account_g')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('Ящик'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('storage_account_g'))).selected, isTrue);
    expect(imap.asked, ['g']);
    final quota = find.byKey(const ValueKey('storage_quota'));
    await tester.scrollUntilVisible(find.byKey(const ValueKey('storage_quota_hint')), 200,
        scrollable: find.byType(Scrollable).first);
    expect(find.descendant(of: quota, matching: find.text('5,55 ГБ из 15 ГБ')), findsOneWidget);
    expect(find.descendant(of: quota, matching: find.text('Занято 37% · свободно 9,45 ГБ')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const ValueKey('storage_quota_hint'))).data, ru.tr('quotaHintGoogle'));

    // Другой ящик (Exchange ActiveSync) — квоты сервер не сообщает.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('storage_account_w')), -200,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byKey(const ValueKey('storage_account_w')));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pump();
    }
    expect(tester.widget<ChoiceChip>(find.byKey(const ValueKey('storage_account_w'))).selected, isTrue);
    expect(find.byKey(const ValueKey('storage_quota')), findsNothing);
    expect(imap.asked, ['g']);
  });
}

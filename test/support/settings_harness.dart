// Настройки с настоящими маршрутами приложения (02.01.2027): для проверок
// перехода к строке, выбора ящика и «Почему нет уведомлений?». Данные
// вымышленные.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/navigation/app_router.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TestAccounts extends AccountsNotifier {
  TestAccounts(AppDatabase db, List<AccountModel> list) : super(db, SecureStorageService()) {
    state = list;
  }

  void drop(String id) => state = [for (final a in state) if (a.id != id) a];
}

AccountModel box(String id, String email, {AccountType type = AccountType.imap, String? name, bool primary = false,
        SyncInterval interval = SyncInterval.push}) =>
    AccountModel(
      id: id, type: type, email: email, displayName: name ?? 'Ящик $id', username: email,
      createdAt: DateTime(2026), isPrimary: primary, syncInterval: interval,
    );

typedef SettingsApp = ({GoRouter router, ProviderContainer container, AppDatabase db, TestAccounts accounts, SharedPreferences prefs});

Future<SettingsApp> pumpSettings(WidgetTester t, List<AccountModel> accounts,
    {String location = '/settings', Map<String, Object> saved = const {}, Size size = const Size(400, 800)}) async {
  SharedPreferences.setMockInitialValues(saved);
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await t.runAsync(() async {
    for (final a in accounts) {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: a.id, type: a.type.index, email: a.email, displayName: a.displayName, username: a.username, createdAt: a.createdAt,
          syncInterval: Value(a.syncInterval.index), isPrimary: Value(a.isPrimary)));
    }
  });
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  late TestAccounts notifier;
  final container = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    sharedPrefsProvider.overrideWithValue(prefs),
    accountsProvider.overrideWith((ref) => notifier = TestAccounts(db, accounts)),
  ]);
  container.read(accountsProvider);
  final router = container.read(appRouterProvider)..go(location);
  await t.pumpWidget(UncontrolledProviderScope(
    container: container,
    child: MaterialApp.router(
      theme: AppTheme.lightTheme(1.0),
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
    ),
  ));
  await settleSettings(t);
  return (router: router, container: container, db: db, accounts: notifier, prefs: prefs);
}

Future<void> settleSettings(WidgetTester t, {int frames = 6}) async {
  for (var i = 0; i < frames; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 10)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> doneSettings(WidgetTester t, SettingsApp app) async {
  await t.pumpWidget(const SizedBox());
  app.container.dispose();
  await t.pump(const Duration(seconds: 1));
  await t.runAsync(app.db.close);
}

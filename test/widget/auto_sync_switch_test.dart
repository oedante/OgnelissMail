// «Автоматическая синхронизация» (общий выключатель, «Синхронизация и фон»).
// Журнал пользователя (OPPO, ColorOS, два ящика Яндекса, 06.12.2026: «Не
// работает приложение в фоне. Ничего не приходит»): выключатель переключили
// и ушли с экрана, пока push останавливался (~10 с), — «Using "ref" when a
// widget … unmounted», остальное не выполнилось. Выключенный выключатель
// теперь и подписан иначе: в фоне почта не проверяется.

import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/features/settings/screens/sync_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/background_service.dart';
import 'package:ogneliss/services/background/foreground_sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Как настоящий: push (IMAP IDLE) останавливается секунды — экран успевают
/// закрыть.
class _FakeBg extends BackgroundService {
  _FakeBg(super.ref);
  static int applied = 0;

  @override
  Future<void> applySyncInterval() async {
    await Future<void>.delayed(const Duration(seconds: 3));
    applied++;
  }
}

class _FakeCtl extends ForegroundSyncController {
  static final log = <String>[];
  @override
  Future<void> start() async => log.add('start');
  @override
  Future<void> stop() async => log.add('stop');
}

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db) : super(db, SecureStorageService());
  void put(List<AccountModel> list) => state = list;
}

void main() {
  final ru = AppLocalizations(const Locale('ru'));
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() {
    _FakeBg.applied = 0;
    _FakeCtl.log.clear();
  });

  testWidgets('переключили и сразу ушли с экрана — выключение и включение доделываются', (t) async {
    t.view.physicalSize = const Size(800, 1600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({'s_locale': 'ru'});
    final sp = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    late _Accounts accounts;
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(sp),
        databaseProvider.overrideWithValue(db),
        accountsProvider.overrideWith((ref) => accounts = _Accounts(db)),
        backgroundServiceProvider.overrideWith(_FakeBg.new),
        foregroundSyncControllerProvider.overrideWith((ref) => _FakeCtl()),
      ],
      child: MaterialApp(
        navigatorKey: nav,
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: Text('ЛЕНТА')),
      ),
    ));
    await t.pumpAndSettle();
    final container = ProviderScope.containerOf(t.element(find.text('ЛЕНТА')));
    // Ящик Яндекса с мгновенной доставкой (push) — ему нужна служба.
    container.read(accountsProvider);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    accounts.put([
      AccountModel(
        id: 'ya',
        type: AccountType.yandex,
        email: 'me@yandex.ru',
        displayName: 'Я',
        username: 'me@yandex.ru',
        syncInterval: SyncInterval.push,
        createdAt: DateTime(2026),
      ),
    ]);

    Future<void> openToggleAndLeave() async {
      unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SyncSettingsScreen())));
      await t.pumpAndSettle();
      await t.tap(find.byType(Switch));
      await t.pump();
      // «Назад», не дожидаясь конца переключения: экран закрыт и удалён.
      nav.currentState!.pop();
      await t.pumpAndSettle();
      expect(find.byType(SyncSettingsScreen), findsNothing);
      await t.pump(const Duration(seconds: 4));
    }

    // Выключили — будильник, задача и push сняты, служба остановлена.
    await openToggleAndLeave();
    expect(container.read(settingsProvider).syncIntervalMinutes, -1);
    expect(_FakeBg.applied, 1);
    expect(_FakeCtl.log, ['stop']);

    // Выключенный — подписан: в фоне почта не проверяется.
    unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SyncSettingsScreen())));
    await t.pumpAndSettle();
    expect(find.text(ru.tr('autoSyncAllOff')), findsOneWidget);
    expect(find.text(ru.tr('autoSyncAllDesc')), findsNothing);
    nav.currentState!.pop();
    await t.pumpAndSettle();

    // Включили и ушли — всё поднимается, служба для push запускается.
    await openToggleAndLeave();
    expect(container.read(settingsProvider).syncIntervalMinutes, 15);
    expect(_FakeBg.applied, 2);
    expect(_FakeCtl.log, ['stop', 'start']);

    await t.pumpWidget(const SizedBox());
    await t.runAsync(db.close);
  });
}

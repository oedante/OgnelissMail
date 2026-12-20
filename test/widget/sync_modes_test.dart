// Проверка почты — только режимами ящиков (06.12.2026). Владелец: «Давай
// оставим пуш, по расписанию, по времени и вручную. Пользователи путаются»
// и «Все пользователи ожидают работу в фоне, кроме если выбрали ручное
// обновление». Общего выключателя «Автоматическая синхронизация» и раздела
// «Проверка почты в фоне» нет; прежние «выкл» не действуют. Повод — журнал
// пользователя (OPPO, ColorOS, два ящика Яндекса): при поисках причины
// выключили и то и другое, и почта в фоне не проверялась вовсе.

import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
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
import 'package:ogneliss/services/background/foreground_sync_controller.dart';
import 'package:ogneliss/services/push/push_wake_service.dart';
import 'package:ogneliss/services/sync/imap_push_service.dart';
import 'package:ogneliss/widgets/common/person_photo.dart' show personPhotosProvider;
import 'package:shared_preferences/shared_preferences.dart';

class _FakeCtl extends ForegroundSyncController {
  static final log = <String>[];
  @override
  Future<void> start() async => log.add('start');
  @override
  Future<void> stop() async => log.add('stop');
}

class _FakePush extends ImapPushService {
  _FakePush(super.ref);
  static final log = <String>[];
  @override
  Future<void> start() async => log.add('start');
  @override
  Future<void> stopForAccount(String accountId) async => log.add('stop $accountId');
}

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db) : super(db, SecureStorageService());
  void put(List<AccountModel> list) => state = list;

  // Без записи в базу: запрос drift в поддельном времени теста не дал бы
  // закрыть базу в конце.
  @override
  Future<void> updateAccount(AccountModel account) async =>
      state = [for (final a in state) a.id == account.id ? account : a];
}

AccountModel _acc(String id, SyncInterval i) => AccountModel(
      id: id,
      type: AccountType.yandex,
      email: '$id@example.org',
      displayName: id,
      username: '$id@example.org',
      syncInterval: i,
      createdAt: DateTime(2026),
    );

void main() {
  final ru = AppLocalizations(const Locale('ru'));
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() {
    _FakeCtl.log.clear();
    _FakePush.log.clear();
  });

  test('прежние «выкл» не действуют: проверка, служба и сигналы сервера включены', () async {
    SharedPreferences.setMockInitialValues({
      's_sync_interval': -1, // «Автоматическая синхронизация» выключена
      's_bg_keep_alive_v2': false, // «Работать в фоне» выключено
      'push_wake_enabled': false, // сигналы сервера выключены
      'push_wake_interval': 60,
    });
    final sp = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(sp)]);
    addTearDown(c.dispose);
    final st = c.read(settingsProvider);
    expect(st.syncIntervalMinutes, 15);
    expect(st.backgroundKeepAlive, isTrue);
    expect(c.read(pushWakePrefsProvider).enabled, isTrue);
    expect(c.read(pushWakePrefsProvider).interval, 15);
    // Служба мгновенной доставки — по ящикам: нужна «Мгновенно» и «По
    // расписанию», не нужна «Вручную» и по времени.
    bool svc(List<AccountModel> a) =>
        keepAliveNeeded(keepAliveSetting: st.backgroundKeepAlive, globalInterval: st.syncIntervalMinutes, accounts: a);
    expect(svc([_acc('a', SyncInterval.push)]), isTrue);
    expect(svc([_acc('a', SyncInterval.scheduled)]), isTrue);
    expect(svc([_acc('a', SyncInterval.manual), _acc('b', SyncInterval.hour1)]), isFalse);
  });

  test('сигналы сервера нужны, пока хоть один ящик проверяется сам', () {
    expect(PushWakePrefsNotifier.signalsNeeded(const []), isTrue, reason: 'список ещё не загружен');
    expect(PushWakePrefsNotifier.signalsNeeded([_acc('a', SyncInterval.manual)]), isFalse);
    expect(PushWakePrefsNotifier.signalsNeeded([_acc('a', SyncInterval.manual), _acc('b', SyncInterval.minutes30)]),
        isTrue);
  });

  testWidgets('«Синхронизация и фон»: режимы ящиков вместо выключателей; «Вручную» снимает фон', (t) async {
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
        imapPushServiceProvider.overrideWith(_FakePush.new),
        foregroundSyncControllerProvider.overrideWith((ref) => _FakeCtl()),
        personPhotosProvider.overrideWith((ref) => const Stream<Map<String, String>>.empty()),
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
    container.read(accountsProvider);
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    accounts.put([_acc('ya', SyncInterval.push)]);
    expect(container.read(pushWakePrefsProvider).enabled, isTrue);

    unawaited(nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const SyncSettingsScreen())));
    await t.pumpAndSettle();
    // Ни одного выключателя: ни «Автоматической синхронизации», ни
    // «Проверки почты в фоне».
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Автоматическая синхронизация'), findsNothing);
    expect(find.text('Проверка почты в фоне'), findsNothing);
    // Ящик и его режим; расписание, конфликты, разрешения — на месте.
    expect(find.text(ru.tr('checkMail')), findsOneWidget);
    expect(find.text('ya@example.org'), findsOneWidget);
    expect(find.text(ru.tr('checkInstant')), findsOneWidget);
    expect(find.text(ru.tr('scheduleTitle')), findsOneWidget);
    expect(find.byKey(const ValueKey('sync_conflicts')), findsOneWidget);
    expect(find.byKey(const ValueKey('sync_permissions')), findsOneWidget);

    // «Вручную» — push ящика снят, служба не нужна, сигналы сервера не нужны.
    await t.tap(find.byKey(const ValueKey('sync_mode_ya')));
    await t.pumpAndSettle();
    await t.tap(find.text(ru.tr('checkManual')));
    await t.pumpAndSettle();
    expect(container.read(accountsProvider).single.syncInterval, SyncInterval.manual);
    expect(_FakePush.log, ['stop ya']);
    expect(_FakeCtl.log, ['stop']);
    expect(container.read(pushWakePrefsProvider).enabled, isFalse);
    expect(find.text(ru.tr('checkManual')), findsOneWidget, reason: 'подпись строки ящика');

    // Снова «Мгновенно» — всё возвращается.
    await t.tap(find.byKey(const ValueKey('sync_mode_ya')));
    await t.pumpAndSettle();
    await t.tap(find.text(ru.tr('checkInstant')).last);
    await t.pumpAndSettle();
    expect(container.read(accountsProvider).single.syncInterval, SyncInterval.push);
    expect(_FakePush.log, ['stop ya', 'start']);
    expect(_FakeCtl.log, ['stop', 'start']);
    expect(container.read(pushWakePrefsProvider).enabled, isTrue);

    await t.pumpWidget(const SizedBox());
    await t.runAsync(db.close);
  });
}

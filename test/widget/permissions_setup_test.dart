// Разрешения при первой настройке (05.12.2026, владелец: «пользователь
// получил сразу полностью работающее надёжное приложение без необходимости
// разбираться в настройках и переключателях… приложение должно запрашивать и
// получать все разрешения для полноценной работы»): запросы идут сами, по
// очереди; отложенное предлагается снова, но не чаще раза в два дня и не
// больше двух раз.

import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/core/permissions/app_permissions.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/screens/permissions_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:permission_handler/permission_handler.dart' show Permission;
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('flutter.baseflow.com/permissions/methods');

/// Системные разрешения понарошку: всё не выдано, запрос — выдаёт.
class _FakeOs {
  final granted = <int>{};
  final requested = <int>[];

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'checkPermissionStatus':
        return granted.contains(call.arguments as int) ? 1 : 0;
      case 'requestPermissions':
        final ids = (call.arguments as List).cast<int>();
        requested.addAll(ids);
        granted.addAll(ids);
        return {for (final id in ids) id: 1};
      case 'shouldShowRequestPermissionRationale':
        return false;
    }
    return null;
  }
}

/// [open] false — остаёмся в ленте: экран разрешений должен открыться сам.
Future<(GoRouter, AppDatabase)> _pump(WidgetTester t, {required bool again, bool open = true}) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final router = GoRouter(initialLocation: '/mail', routes: [
    GoRoute(path: '/mail', builder: (_, _) => const Scaffold(body: Text('ЛЕНТА'))),
    GoRoute(
      path: '/perm',
      builder: (_, _) => PermissionsSettingsScreen(setup: true, again: again),
    ),
    GoRoute(
      path: '/settings/permissions',
      builder: (_, s) => PermissionsSettingsScreen(setup: s.uri.queryParameters['setup'] == '1'),
    ),
    GoRoute(path: '/setup/mailbox', builder: (_, _) => const Scaffold(body: Text('ШАГ ЯЩИКА'))),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
    child: MaterialApp.router(
      routerConfig: router,
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    ),
  ));
  await t.pump();
  if (open) unawaited(router.push('/perm'));
  return (router, db);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 8; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _done(WidgetTester t, AppDatabase db) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
  await t.runAsync(db.close);
}

void main() {
  final ru = AppLocalizations(const Locale('ru'));
  late _FakeOs os;

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  setUp(() {
    os = _FakeOs();
    AppPermissions.debugSupportedOverride = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, os.handle);
  });
  tearDown(() {
    AppPermissions.debugSupportedOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  testWidgets('первая настройка: уведомления запрашиваются сами, без нажатий', (t) async {
    final (_, db) = await _pump(t, again: false);
    await _settle(t);
    expect(os.requested, contains(Permission.notification.value),
        reason: 'системный вопрос — сразу, кнопку «Разрешить всё» нажимать не нужно');
    // Выдано — дальше «Продолжить» к шагу ящика.
    expect(find.text(ru.tr('permContinue')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('perm_setup_next')));
    await _settle(t);
    expect(find.text('ШАГ ЯЩИКА'), findsOneWidget);
    await _done(t, db);
  });

  testWidgets('после входа в первый ящик экран разрешений открывается сам, один раз', (t) async {
    final (router, db) = await _pump(t, again: false, open: false);
    await _settle(t);
    // Не ждём: ответ придёт, только когда экран закроют.
    unawaited(AppPermissions.maybeShowSetup(t.element(find.text('ЛЕНТА'))));
    await _settle(t);
    expect(find.byType(PermissionsSettingsScreen), findsOneWidget);
    expect(os.requested, contains(Permission.notification.value));
    router.go('/mail');
    await _settle(t);
    unawaited(AppPermissions.maybeShowSetup(t.element(find.text('ЛЕНТА'))));
    await _settle(t);
    expect(find.byType(PermissionsSettingsScreen), findsNothing);
    await _done(t, db);
  });

  testWidgets('повторное предложение: без самозапуска, «Позже» закрывает экран', (t) async {
    final (_, db) = await _pump(t, again: true);
    await _settle(t);
    expect(os.requested, isEmpty, reason: 'второй раз — только по нажатию');
    expect(find.text(ru.tr('permAllowAll')), findsOneWidget);
    expect(find.text(ru.tr('permLater')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('perm_setup_next')));
    await _settle(t);
    expect(find.text('ЛЕНТА'), findsOneWidget, reason: 'назад, а не к шагу ящика');
    expect(find.text('ШАГ ЯЩИКА'), findsNothing);
    await _done(t, db);
  });

  test('снова предложить: не раньше чем через два дня, не больше двух раз', () {
    final t0 = DateTime(2026, 12, 5, 10);
    final ms = t0.millisecondsSinceEpoch;
    expect(AppPermissions.reofferDue(count: 0, lastMs: null, now: t0), isFalse, reason: 'ещё не показывали');
    expect(AppPermissions.reofferDue(count: 0, lastMs: ms, now: t0.add(const Duration(days: 1))), isFalse);
    expect(AppPermissions.reofferDue(count: 0, lastMs: ms, now: t0.add(const Duration(days: 2))), isTrue);
    expect(AppPermissions.reofferDue(count: 1, lastMs: ms, now: t0.add(const Duration(days: 3))), isTrue);
    expect(AppPermissions.reofferDue(count: AppPermissions.reofferMax, lastMs: ms, now: t0.add(const Duration(days: 30))),
        isFalse, reason: '«Позже» — не «никогда», но и не надоедать');
  });
}

// Новое дерево настроек (разбор 05.12.2026, docs/plan/SETTINGS_REVIEW_2026-12.md;
// решение владельца: «Новая структура главного экрана подходит… поле поиска
// сверху — делаем… технические выключатели — в „Для опытных“… за один
// выпуск»). Главный экран — 5 групп и поле поиска; всё, что было, лежит на
// новых местах; поиск ведёт туда, где настройка теперь.

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/providers/widget_prefs.dart';
import 'package:ogneliss/features/settings/screens/appearance_screen.dart';
import 'package:ogneliss/features/settings/screens/data_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/general_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/notifications_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/privacy_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _ru = AppLocalizations(const Locale('ru'));

Widget _app(SharedPreferences prefs, AppDatabase db, {Widget? home, GoRouter? router}) {
  const delegates = [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ];
  return ProviderScope(
    overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
    child: router != null
        ? MaterialApp.router(
            routerConfig: router,
            locale: const Locale('ru'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: delegates,
          )
        : MaterialApp(
            home: home,
            locale: const Locale('ru'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: delegates,
          ),
  );
}

Future<(SharedPreferences, AppDatabase)> _setUp(WidgetTester t, {Size size = const Size(400, 4000)}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return (prefs, AppDatabase.forTesting(NativeDatabase.memory()));
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _done(WidgetTester t, AppDatabase db) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 1));
  await t.runAsync(db.close);
}

/// Строка списка (а не заголовок группы с тем же названием).
Finder _row(String title) => find.descendant(of: find.byType(ListTile), matching: find.text(title));

/// Строка результатов поиска с этим названием (не с этим экраном в подписи).
Finder _hit(String title) => find.byWidgetPredicate((w) => w is ListTile && w.title is Text && (w.title! as Text).data == title);

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('главный экран: поле поиска сверху, пять групп, новые строки', (t) async {
    final (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const SettingsScreen()));
    await _settle(t);

    expect(find.byKey(const ValueKey('settings_search_field')), findsOneWidget);
    expect(find.text(_ru.tr('settingsSearchField')), findsOneWidget);
    for (final g in ['mailboxesTitle', 'sectionGeneral', 'sectionMail', 'sectionApp', 'sectionHelp']) {
      expect(find.text(_ru.tr(g)), findsOneWidget, reason: 'группа $g');
    }
    for (final r in [
      'manageMailboxes',
      'appearanceTitle',
      'textScreenTitle',
      'notifications',
      'accessibility',
      'mailListSettings',
      'mailOpenSettings',
      'composeSignatures',
      'mailFilesSettings',
      'vipRulesTitle',
      'sectionModules',
      'syncBgTitle',
      'security',
      'sectionStorageData',
      'faqTitle',
      'about',
      'forExperts',
      'experimentalTitle',
    ]) {
      expect(_row(_ru.tr(r)), findsOneWidget, reason: 'строка $r');
    }
    // Строки, которые теперь внутри разделов.
    for (final r in [
      'advancedSettings',
      'swipeSettings',
      'templatesSignature',
      'accountGroups',
      'backupTitle',
      'storage',
      'ognaArchive',
      'pinLock',
      'mailReadingSettings',
    ]) {
      expect(_row(_ru.tr(r)), findsNothing, reason: '$r — не на главном');
    }
    expect(find.byType(Switch), findsNothing, reason: 'PIN — в «Безопасности»');
    await _done(t, db);
  });

  testWidgets('поиск: поле открывает поиск, найденное показывает новое место', (t) async {
    final (prefs, db) = await _setUp(t);
    final router = GoRouter(initialLocation: '/settings', routes: [
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/settings/:a', builder: (_, st) => Scaffold(body: Text('route:${st.uri.path}'))),
      GoRoute(path: '/settings/:a/:b', builder: (_, st) => Scaffold(body: Text('route:${st.uri.path}'))),
    ]);
    await t.pumpWidget(_app(prefs, db, router: router));
    await _settle(t);

    await t.tap(find.byKey(const ValueKey('settings_search_field')));
    await _settle(t);
    await t.enterText(find.byType(TextField).last, 'свайп');
    await t.pump();
    final tile = _hit(_ru.tr('swipeSettings'));
    expect(tile, findsOneWidget);
    expect(find.descendant(of: tile, matching: find.text(_ru.tr('mailListSettings'))), findsOneWidget,
        reason: 'свайпы — в «Списке писем»');

    await t.enterText(find.byType(TextField).last, 'PIN');
    await t.pump();
    final pin = _hit(_ru.tr('pinLock'));
    expect(pin, findsOneWidget);
    expect(find.descendant(of: pin, matching: find.text(_ru.tr('security'))), findsOneWidget);
    await t.tap(pin);
    await _settle(t);
    expect(find.text('route:/settings/privacy'), findsOneWidget);
    await _done(t, db);
  });

  // Письма в отдельном окне: Android — «Открытое письмо», компьютер —
  // «Написание и подписи» (владелец 08.12.2026).
  for (final (platform, screen) in const [
    (TargetPlatform.android, 'mailOpenSettings'),
    (TargetPlatform.windows, 'composeSignatures'),
  ]) {
    testWidgets('${platform.name}: поиск «отдельном окне» ведёт в ${_ru.tr(screen)}', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final (prefs, db) = await _setUp(t);
        final router = GoRouter(initialLocation: '/settings', routes: [
          GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
          GoRoute(path: '/settings/:a', builder: (_, st) => Scaffold(body: Text('route:${st.uri.path}'))),
          GoRoute(path: '/settings/:a/:b', builder: (_, st) => Scaffold(body: Text('route:${st.uri.path}'))),
        ]);
        await t.pumpWidget(_app(prefs, db, router: router));
        await _settle(t);
        await t.tap(find.byKey(const ValueKey('settings_search_field')));
        await _settle(t);
        await t.enterText(find.byType(TextField).last, 'отдельном окне');
        await t.pump();
        final hit = _hit(_ru.tr('composeWindowTitle'));
        expect(hit, findsOneWidget, reason: 'одна строка — место для этой платформы');
        expect(find.descendant(of: hit, matching: find.text(_ru.tr(screen))), findsOneWidget);
        await _done(t, db);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  testWidgets('«Безопасность»: PIN-код и защита писем', (t) async {
    final (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const PrivacySettingsScreen()));
    await _settle(t);
    expect(find.text(_ru.tr('security')), findsOneWidget);
    expect(find.byKey(const ValueKey('privacy_pin')), findsOneWidget);
    expect(find.byKey(const ValueKey('privacy_mail_protection')), findsOneWidget);
    await _done(t, db);
  });

  // 19.12.2026, владелец: «да» на «Хотите видеть названия событий в
  // виджетах и при включённом PIN-коде?». Переключатель — только с PIN-кодом.
  testWidgets('«Безопасность»: названия в виджетах — только с PIN-кодом', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    var (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const PrivacySettingsScreen()));
    await _settle(t);
    expect(find.byKey(const ValueKey('privacy_widget_titles')), findsNothing, reason: 'нет PIN-кода');
    await _done(t, db);

    FlutterSecureStorage.setMockInitialValues({'app_pin_hash': 'h', 'app_pin_salt': 's', 'app_pin_len': '4'});
    (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const PrivacySettingsScreen()));
    await _settle(t);
    final item = find.byKey(const ValueKey('privacy_widget_titles'));
    expect(item, findsOneWidget);
    expect(find.text(_ru.tr('pinWidgetTitles')), findsOneWidget);
    expect(prefs.getBool(WidgetTitlesWithPinNotifier.key), isNull, reason: 'по умолчанию — скрыты');
    await t.tap(item);
    await _settle(t);
    expect(prefs.getBool(WidgetTitlesWithPinNotifier.key), isTrue);
    await _done(t, db);
  });

  testWidgets('«Данные и место»: архив, резервная копия, хранилище', (t) async {
    final (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const DataSettingsScreen()));
    await _settle(t);
    expect(find.text(_ru.tr('sectionStorageData')), findsOneWidget);
    for (final k in ['data_archive', 'data_backup', 'data_storage']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    await _done(t, db);
  });

  testWidgets('«Текст и экран»: язык и шрифт; в «Оформлении» шрифта нет', (t) async {
    final (prefs, db) = await _setUp(t, size: const Size(400, 8000));
    await t.pumpWidget(_app(prefs, db, home: const GeneralSettingsScreen()));
    await _settle(t);
    expect(find.text(_ru.tr('textScreenTitle')), findsOneWidget);
    expect(find.text(_ru.tr('language')), findsWidgets);
    expect(find.text(_ru.tr('uiFontTitle')), findsOneWidget);
    expect(find.text(_ru.tr('uiScaleTitle')), findsOneWidget);
    expect(find.text(_ru.tr('widgetMailTitle')), findsNothing, reason: 'виджеты — своим экраном');

    await t.pumpWidget(_app(prefs, db, home: const AppearanceScreen()));
    await _settle(t);
    expect(find.text(_ru.tr('uiFontTitle')), findsNothing);
    expect(find.text(_ru.tr('uiScaleTitle')), findsNothing);
    expect(find.text(_ru.tr('widgetThemeTitle')), findsNothing);
    await _done(t, db);
  });

  for (final (platform, android) in const [(TargetPlatform.android, true), (TargetPlatform.windows, false)]) {
    testWidgets('${platform.name}: беседы в уведомлениях — в «Уведомлениях»', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final (prefs, db) = await _setUp(t, size: const Size(400, 8000));
        await t.pumpWidget(_app(prefs, db, home: const NotificationsSettingsScreen()));
        await _settle(t);
        expect(find.text(_ru.tr('notifyConversationsSection')), android ? findsOneWidget : findsNothing);
        expect(find.byKey(const ValueKey('notify_conv_vip')), android ? findsOneWidget : findsNothing);
        await _done(t, db);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  test('каждый адрес из поиска и вопросов есть в маршрутах', () {
    final router = File('lib/core/navigation/app_router.dart').readAsStringSync();
    final paths = RegExp(r"path: '([^']+)'").allMatches(router).map((m) => m.group(1)!).toSet();
    final sources = {
      'settings_search': File('lib/features/settings/settings_search.dart').readAsStringSync(),
      'faq_content': File('lib/features/help/faq_content.dart').readAsStringSync(),
    };
    for (final MapEntry(:key, :value) in sources.entries) {
      final routes = RegExp(r"'(/(?:settings|vip-settings|login)[^'?]*)").allMatches(value).map((m) => m.group(1)!);
      expect(routes, isNotEmpty);
      for (final r in routes) {
        expect(paths, contains(r), reason: '$key: нет маршрута $r');
      }
    }
  });
}

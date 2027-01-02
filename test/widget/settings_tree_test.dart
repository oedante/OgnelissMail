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
import 'package:ogneliss/features/settings/settings_sections.dart';
import 'package:ogneliss/widgets/ui/settings_group.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/providers/widget_prefs.dart';
import 'package:ogneliss/features/settings/screens/appearance_screen.dart';
import 'package:ogneliss/features/settings/screens/data_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/help_settings_screen.dart';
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
Finder _hit(String title) => find.byWidgetPredicate((w) => w is SettingsItem && w.title == title);

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('главный экран: поиск сверху, три группы, одиннадцать разделов', (t) async {
    final (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const SettingsScreen()));
    await _settle(t);

    expect(find.byKey(const ValueKey('settings_search_field')), findsOneWidget);
    expect(find.text(_ru.tr('settingsSearchField')), findsOneWidget);
    expect(find.byType(SettingsSectionTitle), findsNWidgets(3));
    for (final g in ['mailboxesTitle', 'sectionMail', 'sectionApp']) {
      expect(find.text(_ru.tr(g)), findsOneWidget, reason: 'группа $g');
    }
    for (final s in SettingsSection.values.skip(1)) {
      expect(_row(_ru.tr(s.titleKey)), findsOneWidget, reason: 'раздел ${s.name}');
    }
    // Ящиков нет — добавить, а «Управление» не нужно.
    expect(_row(_ru.tr('addAccount')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings_manage_mailboxes')), findsNothing);
    // Строки, которые теперь внутри разделов.
    for (final r in ['swipeSettings', 'mailOpenSettings', 'mailFilesSettings', 'vipRulesTitle', 'templatesSignature',
        'backupTitle', 'pinLock', 'faqTitle', 'about', 'forExperts', 'experimentalTitle', 'widgetsSettingsTitle']) {
      expect(_row(_ru.tr(r)), findsNothing, reason: '$r — не на главном');
    }
    expect(find.byType(Switch), findsNothing, reason: 'PIN — в «Безопасности»');
    await _done(t, db);
  });

  testWidgets('«Помощь и диагностика»: вопросы, проверка уведомлений, журнал, прежний экран', (t) async {
    final (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const HelpSettingsScreen()));
    await _settle(t);
    for (final r in ['faqTitle', 'ntfWhy', 'about', 'logsTitle', 'expertsMoved', 'experimentalTitle']) {
      expect(_row(_ru.tr(r)), findsOneWidget, reason: r);
    }
    await _done(t, db);
  });

  testWidgets('поиск в списке: найденное — с путём, «Назад» сначала убирает запрос', (t) async {
    final (prefs, db) = await _setUp(t);
    final router = GoRouter(initialLocation: '/settings', routes: [
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/settings/:a', builder: (_, st) => Scaffold(body: Text('route:${st.uri.path}'))),
      GoRoute(path: '/settings/:a/:b', builder: (_, st) => Scaffold(body: Text('route:${st.uri.path}'))),
    ]);
    await t.pumpWidget(_app(prefs, db, router: router));
    await _settle(t);

    await t.enterText(find.byType(TextField).last, 'свайп');
    await t.pump();
    expect(_row(_ru.tr('setHelp')), findsNothing, reason: 'найденное — вместо списка разделов');
    final tile = _hit(_ru.tr('swipeSettings'));
    expect(tile, findsOneWidget);
    expect(find.descendant(of: tile, matching: find.textContaining(_ru.tr('setList'))), findsOneWidget,
        reason: 'свайпы — в «Списке и чтении»');

    await t.enterText(find.byType(TextField).last, 'PIN');
    await t.pump();
    final pin = _hit(_ru.tr('pinLock'));
    expect(pin, findsOneWidget);
    expect(find.descendant(of: pin, matching: find.textContaining(_ru.tr('security'))), findsOneWidget);
    await t.tap(pin);
    await _settle(t);
    expect(find.text('route:/settings/privacy'), findsOneWidget);
    // Вернулись — найденное на месте; ещё раз «Назад» — список разделов.
    router.pop();
    await _settle(t);
    expect(_hit(_ru.tr('pinLock')), findsOneWidget);
    await t.binding.handlePopRoute();
    await _settle(t);
    expect(_row(_ru.tr('setHelp')), findsOneWidget);
    expect(find.text('PIN'), findsNothing);
    await _done(t, db);
  });

  // Письма в отдельном окне: Android — «Открытое письмо», компьютер —
  // «Написание и отправка» (владелец 08.12.2026).
  for (final (platform, screen) in const [
    (TargetPlatform.android, 'mailOpenSettings'),
    (TargetPlatform.windows, 'setCompose'),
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
        await t.enterText(find.byType(TextField).last, 'отдельном окне');
        await t.pump();
        final hit = _hit(_ru.tr('composeWindowTitle'));
        expect(hit, findsOneWidget, reason: 'одна строка — место для этой платформы');
        expect(find.descendant(of: hit, matching: find.textContaining(_ru.tr(screen))), findsOneWidget);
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

  testWidgets('«Данные и память»: архив, резервная копия, хранилище, сброс', (t) async {
    final (prefs, db) = await _setUp(t);
    await t.pumpWidget(_app(prefs, db, home: const DataSettingsScreen()));
    await _settle(t);
    expect(find.text(_ru.tr('setData')), findsOneWidget);
    for (final k in ['data_archive', 'data_backup', 'data_storage', 'data_reset']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    await _done(t, db);
  });

  testWidgets('«Оформление и текст»: тема, язык, шрифт и масштаб — одним экраном', (t) async {
    final (prefs, db) = await _setUp(t, size: const Size(400, 8000));
    await t.pumpWidget(_app(prefs, db, home: const AppearanceScreen()));
    await _settle(t);
    for (final k in ['setLook', 'theme', 'language', 'uiFontTitle', 'uiScaleTitle']) {
      expect(find.text(_ru.tr(k)), findsWidgets, reason: k);
    }
    expect(find.text(_ru.tr('widgetMailTitle')), findsNothing, reason: 'виджеты — своим экраном');
    expect(find.text(_ru.tr('warmPage')), findsNothing, reason: 'фон письма — в «Открытом письме»');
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
      'settings_sections': File('lib/features/settings/settings_sections.dart').readAsStringSync(),
      'faq_content': File('lib/features/help/faq_content.dart').readAsStringSync(),
    };
    for (final MapEntry(:key, :value) in sources.entries) {
      final routes = RegExp(r"'(/(?:settings|vip-settings|login)[^'?]*)")
          .allMatches(value)
          .map((m) => m.group(1)!.replaceAll('{id}', ':id'));
      expect(routes, isNotEmpty);
      for (final r in routes) {
        // Страницы ящика собраны в цикле: '/settings/account/:id/\${p.name}'.
        if (r.startsWith(RegExp(r'/settings/account/(:id|\$)'))) continue;
        expect(paths, contains(r), reason: '$key: нет маршрута $r');
      }
    }
  });
}

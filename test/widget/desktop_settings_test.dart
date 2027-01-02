// Настройки на компьютере (2.6.4, проход по интерфейсу компьютера): пункты
// только для телефона скрыты, вместо жестов — сочетания клавиш.

import 'package:drift/native.dart' show NativeDatabase;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart' show AppDatabase;
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/compose_window.dart';
import 'package:ogneliss/features/mail/message_window.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show accountsProvider;
import 'package:ogneliss/features/settings/screens/accessibility_screen.dart';
import 'package:ogneliss/features/settings/screens/advanced_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/mail_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/notifications_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/keyboard_shortcuts.dart';
import 'package:ogneliss/widgets/ui/settings_group.dart' show SettingsItem;
import 'package:shared_preferences/shared_preferences.dart';

import '../support/settings_harness.dart' show TestAccounts;

Future<void> _pump(WidgetTester t, Widget home,
    {Size size = const Size(1280, 3000), Map<String, Object> prefs = const {}}) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({'s_locale': 'ru', ...prefs});
  final sp = await SharedPreferences.getInstance();
  // «Уведомления» показывают и ящики: список пуст, база — в памяти.
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  addTearDown(db.close);
  await t.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [
      sharedPrefsProvider.overrideWithValue(sp),
      databaseProvider.overrideWithValue(db),
      accountsProvider.overrideWith((ref) => TestAccounts(db, const [])),
    ],
    child: MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
    ),
  ));
  await t.pumpAndSettle();
}

void main() {
  final ru = AppLocalizations(const Locale('ru'));

  for (final (platform, desktop) in const [(TargetPlatform.windows, true), (TargetPlatform.android, false)]) {
    testWidgets('${platform.name}: вибрация, листание свайпом, жесты или клавиши', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await _pump(t, const NotificationsSettingsScreen());
        expect(find.text(ru.tr('vibration')), desktop ? findsNothing : findsOneWidget);

        await _pump(t, const MailSettingsScreen(part: MailSettingsPart.open));
        expect(find.text(ru.tr('mailSwipePager')), desktop ? findsNothing : findsOneWidget);

        await _pump(t, const AccessibilityScreen());
        expect(find.text(ru.tr('kbdShortcuts')), desktop ? findsOneWidget : findsNothing);
        expect(find.text(ru.tr('gestureNav')), desktop ? findsNothing : findsOneWidget);
        if (desktop) {
          await t.tap(find.text(ru.tr('kbdShortcuts')));
          await t.pumpAndSettle();
          expect(find.textContaining('Ctrl+N — ${ru.compose}'), findsOneWidget);
          expect(find.textContaining('F4 — ${ru.tr('findInMail')}'), findsOneWidget);
        }
        await t.pumpWidget(const SizedBox());
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  test('клавиши на Mac — значками, без Insert', () {
    final mac = desktopKeyList(ru, mac: true);
    expect(mac.map((k) => k.$1), containsAll(['⌘N', '⌘K', '⌫']));
    expect(mac.any((k) => k.$1 == 'Insert'), isFalse);
    final win = desktopKeyList(ru, mac: false);
    expect(win.map((k) => k.$1), containsAll(['Ctrl+N', 'Ctrl+K', 'Insert']));
  });

  // Замечание владельца 18.11.2026: «что в настройках лежит не там»;
  // разбор настроек 05.12.2026: «Лента и письма» — двумя экранами; настройки
  // «Малахит» 02.01.2027: картинки — в «Защите писем», отсюда — ссылка.
  testWidgets('«Список и чтение» и «Открытое письмо»: что где (компьютер)', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    try {
      await _pump(t, const MailSettingsScreen());
      expect(find.text(ru.tr('setList')), findsOneWidget, reason: 'заголовок экрана');
      expect(find.byKey(const ValueKey('start_mail')), findsOneWidget, reason: 'начальный экран — здесь');
      expect(find.text(ru.tr('startupFolder')), findsOneWidget);
      expect(find.text(ru.tr('orgIcons')), findsOneWidget);
      expect(find.text(ru.tr('readingPane')), findsOneWidget);
      expect(find.byKey(const ValueKey('mail_list_swipes')), findsOneWidget);
      expect(find.text(ru.tr('loadRemoteImages')), findsNothing, reason: 'картинки — в «Защите писем»');
      expect(find.text(ru.tr('expSpareTitle')), findsNothing, reason: 'скорость — в «Открытом письме»');

      await _pump(t, const MailSettingsScreen(part: MailSettingsPart.open));
      expect(find.text(ru.tr('mailOpenSettings')), findsOneWidget);
      expect(find.byKey(const ValueKey('mail_open_images')), findsOneWidget);
      expect(find.text(ru.tr('loadRemoteImages')), findsNothing);
      expect(find.text(ru.tr('speedSection')), findsOneWidget);
      expect(find.text(ru.tr('expSpareTitle')), findsOneWidget);
      expect(find.text(ru.tr('quickReplyBar')), findsOneWidget);
      expect(find.text(ru.tr('mailBarOrder')), findsOneWidget);
      expect(find.text(ru.tr('readingPane')), findsNothing);
      await t.pumpWidget(const SizedBox());
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('телефон: области чтения в «Списке и чтении» нет', (t) async {
    // Высокое окно — вся страница построена (иначе «нет» могло бы значить
    // «ниже экрана»).
    await _pump(t, const MailSettingsScreen(), size: const Size(400, 12000));
    expect(find.text(ru.tr('threading')), findsOneWidget);
    expect(find.text(ru.tr('readingPane')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('«Написание и отправка»: шаблоны строкой', (t) async {
    await _pump(t, const MailSettingsScreen(part: MailSettingsPart.compose), size: const Size(400, 12000));
    expect(find.text(ru.tr('setCompose')), findsOneWidget);
    expect(find.text(ru.tr('undoSendWindow')), findsOneWidget);
    expect(find.byKey(const ValueKey('compose_templates')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  // «Синхронизация и фон» (ящики, расписание, разрешения, конфликты) —
  // test/widget/sync_modes_test.dart: экрану нужен список ящиков.

  // Перегруппировка 2.7.2 (замечание владельца 23.11.2026: «антифишинг и
  // блокировку можно объединить, размер фото — в "Загрузке и вложениях"»).
  testWidgets('«Защита писем»: антифишинг, трекеры, картинки и спам одним экраном', (t) async {
    await _pump(t, const MailSettingsScreen(part: MailSettingsPart.safety), size: const Size(400, 12000));
    expect(find.text(ru.tr('mailProtection')), findsOneWidget);
    expect(find.text(ru.tr('dangerOnly')), findsOneWidget);
    expect(find.byKey(const ValueKey('safety_trackers')), findsOneWidget);
    expect(find.byKey(const ValueKey('safety_trackers_log')), findsOneWidget);
    // Картинки — только здесь (02.01.2027).
    expect(find.text(ru.tr('loadRemoteImages')), findsOneWidget);
    // Спам (01.12.2026): запоминать отправителей, отметки сервера, список.
    expect(find.byKey(const ValueKey('safety_spam_learn')), findsOneWidget);
    expect(find.byKey(const ValueKey('safety_spam_server')), findsOneWidget);
    expect(find.byKey(const ValueKey('safety_spam_blocked')), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  // Письма в отдельном окне на Android (2.7.18, владелец 08.12.2026:
  // «Включаем по умолчанию для андроид, но размещаем настройку в "Открытое
  // письмо"»).
  testWidgets('Android: «Письма — в отдельном окне» в «Открытом письме», включено по умолчанию', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    MessageWindow.debugAndroid = true;
    try {
      await _pump(t, const MailSettingsScreen(part: MailSettingsPart.open), size: const Size(400, 12000));
      final item = find.byKey(const ValueKey('compose_window'));
      expect(item, findsOneWidget);
      expect(find.text(ru.tr('composeWindowDescAndroid')), findsOneWidget);
      Switch sw() => t.widget<Switch>(find.descendant(of: item, matching: find.byType(Switch)));
      expect(sw().value, isTrue, reason: 'по умолчанию включено');
      await t.tap(item);
      await t.pumpAndSettle();
      expect(sw().value, isFalse);
      final sp = await SharedPreferences.getInstance();
      expect(sp.getBool(ComposeWindow.prefKey), isFalse);

      // Выключено раньше — так и остаётся.
      await _pump(t, const MailSettingsScreen(part: MailSettingsPart.open),
          size: const Size(400, 12000), prefs: {ComposeWindow.prefKey: false});
      expect(sw().value, isFalse);

      // В «Написании и отправке» на Android её нет.
      await _pump(t, const MailSettingsScreen(part: MailSettingsPart.compose), size: const Size(400, 12000));
      expect(find.byKey(const ValueKey('compose_window')), findsNothing);
      await t.pumpWidget(const SizedBox());
    } finally {
      debugDefaultTargetPlatformOverride = null;
      MessageWindow.debugAndroid = null;
    }
  });

  // 02.01.2027: размер фото — про отправку; из вложений — ссылка.
  testWidgets('размер фото при отправке — в «Написании и отправке»', (t) async {
    await _pump(t, const MailSettingsScreen(part: MailSettingsPart.compose));
    expect(find.byKey(const ValueKey('compose_photo_size')), findsOneWidget);
    await _pump(t, const MailSettingsScreen(part: MailSettingsPart.files));
    expect(find.byKey(const ValueKey('compose_photo_size')), findsNothing);
    expect(find.widgetWithText(SettingsItem, ru.tr('photoSendSize')), findsOneWidget);
    expect(find.text(ru.tr('setCompose')), findsOneWidget, reason: 'куда ведёт строка');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('«Для опытных»: ссылки на новые места, сами настройки — не здесь', (t) async {
    await _pump(t, const AdvancedSettingsScreen());
    expect(find.text(ru.tr('forExperts')), findsOneWidget);
    for (final (key, _, _) in expertLinks) {
      expect(find.byKey(ValueKey('expert_$key')), findsOneWidget, reason: key);
    }
    expect(find.text(ru.tr('expSpareTitle')), findsNothing);
    expect(find.byType(Switch), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
}

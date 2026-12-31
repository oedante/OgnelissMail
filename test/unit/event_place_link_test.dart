// Встреча: «Место» со ссылкой (отзыв на форуме: нажатие всегда открывало
// карты). Ссылка открывается тем же окном, что ссылки писем, адрес — в картах.
// И ссылка в описании простым текстом.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/utils/linkify.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/calendar/screens/event_details_screen.dart';
import 'package:ogneliss/features/mail/widgets/meeting_invite_banner.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // Адреса, которые экран отдал системе (карты, браузер).
  final launched = <String>[];

  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  setUp(launched.clear);

  Future<void> onEvent(WidgetTester t,
      {String? location, String? description, Widget? home, required Future<void> Function() body}) async {
    t.view.physicalSize = const Size(1080, 4000);
    t.view.devicePixelRatio = 2.5;
    addTearDown(t.view.reset);
    const ch = MethodChannel('plugins.flutter.io/url_launcher');
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, (c) async {
      if (c.method == 'launch') launched.add('${(c.arguments as Map)['url']}');
      return true;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(ch, null));
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = (await t.runAsync(() async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1',
          type: AccountType.imap.index,
          email: 'me@example.com',
          displayName: 'Я',
          username: 'me',
          createdAt: DateTime(2026)));
      final start = DateTime.now().add(const Duration(days: 1));
      await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
          id: 'e1',
          accountId: 'a1',
          title: 'Встреча',
          startTime: start,
          endTime: start.add(const Duration(hours: 1)),
          location: Value(location),
          description: Value(description),
          createdAt: DateTime(2026)));
      return db;
    }))!;
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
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
        home: home ?? const EventDetailsScreen(eventId: 'e1', accountId: 'a1'),
      ),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await t.pump(const Duration(milliseconds: 100));
      }
    }

    await settle();
    await body();
    await settle();
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 1));
    await t.runAsync(db.close);
  }

  final l10n = AppLocalizations(const Locale('ru'));

  testWidgets('в месте только ссылка — открывается она, а не карты', (t) async {
    await onEvent(t, location: 'https://meet.example.org/room', body: () async {
      await t.tap(find.text('https://meet.example.org/room', findRichText: true));
      await t.pumpAndSettle();
      // То же окно с настоящим адресом, что у ссылок писем.
      expect(find.text(l10n.tr('openLinkTitle')), findsOneWidget);
      expect(launched, isEmpty);
      await t.tap(find.text(l10n.tr('openLink')));
      await t.pumpAndSettle();
    });
    expect(launched, ['https://meet.example.org/room']);
  });

  testWidgets('адрес и ссылка: ссылка — ссылкой, адрес — в картах', (t) async {
    const place = 'Ленина 5, https://meet.example.org/room.';
    await onEvent(t, location: place, body: () async {
      await t.tapOnText(find.textRange.ofSubstring('https://meet.example.org/room'));
      await t.pumpAndSettle();
      expect(find.text(l10n.tr('openLinkTitle')), findsOneWidget);
      await t.tap(find.text(l10n.cancel));
      await t.pumpAndSettle();
      expect(launched, isEmpty);
      await t.tapAt(t.getTopLeft(find.text(place, findRichText: true)) + const Offset(10, 8));
      await t.pumpAndSettle();
    });
    expect(launched, ['geo:0,0?q=${Uri.encodeComponent('Ленина 5')}']);
  });

  testWidgets('обычный адрес — как раньше, в картах', (t) async {
    await onEvent(t, location: 'Ленина 5', body: () => t.tap(find.text('Ленина 5')));
    expect(launched, ['geo:0,0?q=${Uri.encodeComponent('Ленина 5')}']);
  });

  testWidgets('описание простым текстом (EWS, CalDAV): ссылка нажимается', (t) async {
    await onEvent(t, description: 'Вход: https://meet.example.org/room.', body: () async {
      // Текст выделяется (поле только для чтения) — место знака у него.
      final field = t.state<EditableTextState>(find.byType(EditableText).last).renderEditable;
      final at = field.getLocalRectForCaret(const TextPosition(offset: 12)).center;
      await t.tapAt(field.localToGlobal(at));
      await t.pumpAndSettle();
      await t.tap(find.text(l10n.tr('openLink')));
      await t.pumpAndSettle();
    });
    expect(launched, ['https://meet.example.org/room']);
  });

  testWidgets('карточка приглашения в письме: ссылка в месте нажимается', (t) async {
    final banner = MeetingInviteBanner(
      account: AccountModel(
          id: 'a1',
          type: AccountType.activesync,
          email: 'me@example.com',
          displayName: 'Я',
          username: 'me',
          createdAt: DateTime(2026)),
      email: EmailModel(
          id: 'm1',
          accountId: 'a1',
          folderId: 'inbox',
          from: const EmailAddress(email: 'boss@example.com'),
          to: const [EmailAddress(email: 'me@example.com')],
          subject: 'Встреча',
          sentAt: DateTime(2026),
          receivedAt: DateTime(2026),
          meetingJson: '{"location": "Зал 3, https://meet.example.org/room"}'),
    );
    await onEvent(t, home: Scaffold(body: banner), body: () async {
      await t.tapOnText(find.textRange.ofSubstring('https://meet.example.org/room'));
      await t.pumpAndSettle();
      expect(find.text(l10n.tr('openLinkTitle')), findsOneWidget);
      await t.tap(find.text(l10n.cancel));
      await t.pumpAndSettle();
    });
  });

  test('что искать на карте', () {
    expect(Linkify.withoutWeb('https://meet.example.org/a'), isNull);
    expect(Linkify.withoutWeb('<https://meet.example.org/a>; www.example.org'), isNull);
    expect(Linkify.withoutWeb('Зал 3 (https://meet.example.org/a), Ленина 5'), 'Зал 3, Ленина 5');
    // Другие схемы ссылкой не считаются.
    expect(Linkify.withoutWeb('file:///etc/hosts'), 'file:///etc/hosts');
    expect(Linkify.withoutWeb('Ленина 5'), 'Ленина 5');
  });
}

// «Мои аккаунты» (2.7.4, до 30.11.2026 — «Сводка ящиков»; компоновка
// 01.12.2026 по образцу владельца): сводка — новых писем и событий сегодня;
// строка на ящик — непрочитанные во «Входящих», «N новых», события сегодня,
// когда обновлялось; выбранные папки и умные папки с числом непрочитанных —
// кнопками; нажатие на строку — «Входящие» ящика, на папку — эта папка этого
// ящика в ленте, на умную папку — она из этого ящика.
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/providers/smart_folders.dart' show smartFoldersProvider, selectedSmartFolderProvider;
import 'package:ogneliss/features/mail/providers/start_screen.dart';
import 'package:ogneliss/features/mail/screens/accounts_board_screen.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('карточки ящиков, письма, папки; папка — в ленте', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({
      BoardFoldersNotifier.prefKey: jsonEncode({
        'a1': ['a1proj', 'smart:preset_unread'],
      }),
    });
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final now = DateTime.now();
    await tester.runAsync(() async {
      for (final (id, name, mail) in [('a1', 'Работа', 'ivan@corp.example'), ('a2', 'Дом', 'ivan@home.example')]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, type: AccountType.imap.index, email: mail, displayName: name, username: mail, createdAt: DateTime(2026)));
      }
      for (final (id, acc, name, type) in [
        ('a1in', 'a1', 'INBOX', FolderType.inbox),
        ('a1proj', 'a1', 'Проекты', FolderType.custom),
        ('a2in', 'a2', 'INBOX', FolderType.inbox),
      ]) {
        await db.into(db.folders).insert(FoldersCompanion.insert(
            id: id, accountId: acc, displayName: name, type: Value(type.index)));
      }
      for (var i = 1; i <= 4; i++) {
        await db.into(db.emails).insert(EmailsCompanion.insert(
              id: 'm$i',
              accountId: 'a1',
              folderId: 'a1in',
              fromEmail: 'anna$i@partner.example',
              fromName: Value('Анна $i'),
              toRecipients: '[]',
              subject: 'Смета $i',
              receivedAt: now.subtract(Duration(minutes: 10 * (5 - i))),
            ));
      }
      await db.into(db.emails).insert(EmailsCompanion.insert(
            id: 'p1',
            accountId: 'a1',
            folderId: 'a1proj',
            fromEmail: 'pm@corp.example',
            toRecipients: '[]',
            subject: 'План',
            receivedAt: now,
          ));
      // События сегодня у первого ящика: две встречи и одна отменённая.
      final day = DateTime(now.year, now.month, now.day, 10);
      for (final (id, cancelled) in [('e1', false), ('e2', false), ('e3', true)]) {
        await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
              id: id,
              accountId: 'a1',
              title: 'Встреча $id',
              startTime: day,
              endTime: day.add(const Duration(hours: 1)),
              isCancelled: Value(cancelled),
              createdAt: now,
            ));
      }
    });

    final router = GoRouter(initialLocation: '/accounts', routes: [
      GoRoute(path: '/accounts', builder: (_, _) => const AccountsBoardScreen()),
      GoRoute(path: '/mail', builder: (_, _) => const Scaffold(body: Text('ЛЕНТА'))),
    ]);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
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
    Future<void> settle(Finder f) async {
      for (var i = 0; i < 40 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump();
      }
    }

    await settle(find.byKey(const ValueKey('board_events_a1')));
    await settle(find.descendant(of: find.byKey(const ValueKey('board_new_a1')), matching: find.text('4 новых')));
    expect(find.text('Мои аккаунты'), findsOneWidget);
    expect(find.text('Работа'), findsOneWidget);
    expect(find.text('Дом'), findsOneWidget);
    // Сводка: новых писем во «Входящих» всех ящиков и событий сегодня.
    final mailHalf = find.byKey(const ValueKey('board_summary_mail'));
    expect(find.descendant(of: mailHalf, matching: find.text('4')), findsOneWidget);
    expect(find.descendant(of: mailHalf, matching: find.text('новых письма')), findsOneWidget);
    final eventsHalf = find.byKey(const ValueKey('board_summary_events'));
    expect(find.descendant(of: eventsHalf, matching: find.text('2')), findsOneWidget, reason: 'отменённая не считается');
    expect(find.descendant(of: eventsHalf, matching: find.text('события сегодня')), findsOneWidget);
    // Строки ящиков: «N новых», события сегодня (нет — прочерк).
    expect(find.descendant(of: find.byKey(const ValueKey('board_new_a1')), matching: find.text('4 новых')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('board_events_a1')), matching: find.text('2 события')),
        findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('board_new_a2')), matching: find.text('0 новых')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('board_events_a2')), matching: find.text('—')), findsOneWidget);
    // Внизу — сегодня в календаре, задачи и кэш вложений.
    final today = find.byKey(const ValueKey('board_tile_today'));
    await tester.ensureVisible(today);
    expect(find.descendant(of: today, matching: find.text('2 события')), findsOneWidget);
    expect(find.byKey(const ValueKey('board_tile_tasks')), findsOneWidget);
    // Хранилище: вложения и база писем.
    final storage = find.byKey(const ValueKey('board_tile_cache'));
    expect(find.descendant(of: storage, matching: find.textContaining('Вложения')), findsOneWidget);
    expect(find.descendant(of: storage, matching: find.textContaining('База')), findsOneWidget);
    // Писем строками больше нет; «Входящие» — нажатием на строку.
    expect(find.textContaining('Смета 4', findRichText: true), findsNothing);
    expect(find.byKey(const ValueKey('board_folder_a1in')), findsNothing);
    expect(find.descendant(of: find.byKey(const ValueKey('board_folder_a1proj')), matching: find.text('Проекты  1')),
        findsOneWidget);
    // Умная папка «Непрочитанные» у первого ящика — его 5 писем.
    final smartChip = find.byKey(const ValueKey('board_smart_a1_preset_unread'));
    await settle(find.descendant(of: smartChip, matching: find.textContaining('5')));
    expect(find.descendant(of: smartChip, matching: find.textContaining('5')), findsOneWidget);
    expect(find.byKey(const ValueKey('board_smart_a2_preset_unread')), findsNothing, reason: 'у второго не выбрана');

    // Строка второго ящика — его «Входящие», он становится текущим.
    await tester.tap(find.byKey(const ValueKey('board_a2')));
    await settle(find.text('ЛЕНТА'));
    expect(find.text('ЛЕНТА'), findsOneWidget);
    expect(container.read(activeAccountProvider)?.id, 'a2');
    expect(container.read(selectedFolderIdProvider), 'a2in');

    // Сводка — все ящики.
    router.go('/accounts');
    await settle(mailHalf);
    await tester.tap(mailHalf);
    await settle(find.text('ЛЕНТА'));
    expect(container.read(allAccountsModeProvider), isTrue);

    // Снова сводка — папка «Проекты» первого ящика.
    router.go('/accounts');
    await settle(find.byKey(const ValueKey('board_folder_a1proj')));
    await tester.tap(find.byKey(const ValueKey('board_folder_a1proj')));
    await settle(find.text('ЛЕНТА'));
    expect(container.read(activeAccountProvider)?.id, 'a1');
    expect(container.read(settingsProvider).activeAccountId, 'a1');
    expect(container.read(selectedFolderIdProvider), 'a1proj');
    expect(container.read(unifiedModeProvider), isFalse);
    expect(container.read(allAccountsModeProvider), isFalse);

    // Умная папка с карточки — открыта в ленте первого ящика.
    router.go('/accounts');
    await settle(smartChip);
    await tester.tap(smartChip);
    await settle(find.text('ЛЕНТА'));
    await tester.pump();
    expect(container.read(activeAccountProvider)?.id, 'a1');
    expect(container.read(selectedSmartFolderProvider), 'preset_unread');

    // Скрыли её в меню — лента закрылась, а кнопка на карточке работает.
    await container.read(smartFoldersProvider.notifier).setEnabled('preset_unread', false);
    await tester.pump();
    expect(container.read(selectedSmartFolderProvider), isNull);
    router.go('/accounts');
    await settle(smartChip);
    await tester.tap(smartChip);
    await settle(find.text('ЛЕНТА'));
    await tester.pump();
    expect(container.read(selectedSmartFolderProvider), 'preset_unread');

    // Долгое нажатие — «Папки на карточке»: «Входящие» тоже на выбор, первыми
    // (2.7.23, отзыв пользователя на форуме). Отмечены — кнопка с числом
    // непрочитанных, нажатие открывает «Входящие» ящика.
    router.go('/accounts');
    await settle(find.byKey(const ValueKey('board_a1')));
    await tester.longPress(find.byKey(const ValueKey('board_a1')));
    await tester.pumpAndSettle();
    final pickInbox = find.byKey(const ValueKey('board_pick_a1in'));
    expect(pickInbox, findsOneWidget);
    final folderPicks = [
      for (final w in tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)))
        if ((w.key as ValueKey<String>).value case final k when !k.startsWith('board_pick_smart_')) k,
    ];
    expect(folderPicks.first, 'board_pick_a1in', reason: '«Входящие» — первыми среди папок');
    await tester.tap(pickInbox);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Готово'));
    await tester.pumpAndSettle();
    expect(container.read(boardFoldersProvider)['a1'], containsAll(['a1in', 'a1proj']));
    final inboxChip = find.byKey(const ValueKey('board_folder_a1in'));
    await settle(inboxChip);
    expect(find.descendant(of: inboxChip, matching: find.text('Входящие  4')), findsOneWidget);
    await tester.tap(inboxChip);
    await settle(find.text('ЛЕНТА'));
    expect(container.read(activeAccountProvider)?.id, 'a1');
    expect(container.read(selectedFolderIdProvider), 'a1in');

    // Потоки базы держит контейнер: сначала он (отписка потоков drift —
    // таймерами в поддельном времени теста, их прокручивает pump), потом база.
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  testWidgets('узкий экран и крупный шрифт — строки без переполнения', (tester) async {
    tester.view.physicalSize = const Size(320 * 3, 1800);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1',
          type: AccountType.imap.index,
          email: 'very.long.address.of.someone@corporation-example.example',
          displayName: 'Рабочий ящик с длинным названием',
          username: 'u',
          createdAt: DateTime(2026)));
      await db.into(db.folders).insert(FoldersCompanion.insert(
          id: 'in', accountId: 'a1', displayName: 'INBOX', type: Value(FolderType.inbox.index)));
    });
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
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
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.6)),
          child: child!,
        ),
        home: const AccountsBoardScreen(),
      ),
    ));
    for (var i = 0; i < 20 && find.byKey(const ValueKey('board_new_a1')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('board_new_a1')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  testWidgets('«Мой день»: ящики кружками — число новых, нажатие — «Входящие» ящика', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      for (final (id, name) in [('a1', 'Работа'), ('a2', 'Дом')]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, type: AccountType.imap.index, email: '$id@example.com', displayName: name,
            username: id, createdAt: DateTime(2026)));
        await db.into(db.folders).insert(FoldersCompanion.insert(
            id: '${id}in', accountId: id, displayName: 'INBOX', type: Value(FolderType.inbox.index)));
      }
      for (var i = 0; i < 2; i++) {
        await db.into(db.emails).insert(EmailsCompanion.insert(
              id: 'd$i', accountId: 'a2', folderId: 'a2in', fromEmail: 'x@example.com',
              toRecipients: '[]', subject: 'Письмо $i', receivedAt: DateTime.now()));
      }
    });
    final router = GoRouter(initialLocation: '/my-day', routes: [
      GoRoute(path: '/my-day', builder: (_, _) => const Scaffold(bottomNavigationBar: AccountsStrip())),
      GoRoute(path: '/mail', builder: (_, _) => const Scaffold(body: Text('ЛЕНТА'))),
      GoRoute(path: '/accounts', builder: (_, _) => const Scaffold(body: Text('СВОДКА'))),
    ]);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        routerConfig: router,
      ),
    ));
    final a2Badge = find.descendant(of: find.byKey(const ValueKey('strip_a2')), matching: find.text('2'));
    for (var i = 0; i < 40 && a2Badge.evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(find.byKey(const ValueKey('strip_all')), findsOneWidget);
    expect(a2Badge, findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('strip_a1')), matching: find.text('Работа')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('strip_a2')));
    for (var i = 0; i < 40 && find.text('ЛЕНТА').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(container.read(activeAccountProvider)?.id, 'a2');
    expect(container.read(selectedFolderIdProvider), 'a2in');

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  test('начальный экран: адрес; «Мой день» выключен — почта', () {
    expect(startScreenRoute(StartScreen.mail, myDayOn: true), '/mail');
    expect(startScreenRoute(StartScreen.myDay, myDayOn: true), '/my-day');
    expect(startScreenRoute(StartScreen.myDay, myDayOn: false), '/mail');
    expect(startScreenRoute(StartScreen.board, myDayOn: false), '/accounts');
  });
}

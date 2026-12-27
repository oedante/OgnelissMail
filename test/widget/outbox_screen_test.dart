// Экран «Исходящие» (21.11.2026): письмо с отсчётом и не отправленное с
// ошибкой; полный свайп влево — «Отменить», письмо уходит в «Черновики».
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/screens/outbox_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/features/compose/minimized_compose.dart' show MinimizedLetter;

/// Сервера в проверке нет.
class _NoSyncEmails extends EmailsNotifier {
  _NoSyncEmails(Ref ref)
      : super(
          ref: ref,
          db: ref.watch(databaseProvider),
          account: ref.watch(activeAccountProvider),
          accounts: ref.watch(accountsProvider),
          folderId: ref.watch(selectedFolderIdProvider),
          isUnified: ref.watch(unifiedModeProvider),
          allAccountsMode: ref.watch(allAccountsModeProvider),
          groupByConversation: false,
        );

  @override
  Future<void> refresh() async {}
}

void main() {
  testWidgets('отсчёт, ошибка и «Отменить» свайпом', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me',
          username: 'me', createdAt: DateTime(2026)));
      await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
            accountId: 'a1',
            operationType: 'send_email',
            targetId: 'q1',
            payloadJson: jsonEncode({
              'to': [{'email': 'boss@example.com'}],
              'subject': 'Отчёт',
              'bodyHtml': '<p>Текст</p>',
              'scheduledAt': DateTime.now().add(const Duration(seconds: 30)).toIso8601String(),
            }),
            createdAt: DateTime.now(),
          ));
      await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
            accountId: 'a1',
            operationType: 'send_failed',
            targetId: 'q2',
            payloadJson: jsonEncode({'to': [{'email': 'x@example.com'}], 'subject': 'Счёт', 'bodyHtml': ''}),
            createdAt: DateTime.now(),
            errorMessage: const Value('Сервер не принял письмо'),
          ));
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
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
        home: const OutboxScreen(),
      ),
    ));
    for (var i = 0; i < 20 && find.text('Отчёт').evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(find.text('Отчёт'), findsOneWidget);
    expect(find.text('Счёт'), findsOneWidget);
    expect(find.textContaining('Отправка через'), findsOneWidget);
    expect(find.text('Сервер не принял письмо'), findsOneWidget);
    expect(find.text('Отправить снова'), findsOneWidget);

    // Свайп влево по письму — под ним «Отменить» (сама отмена — в
    // test/unit/outbox_test.dart).
    expect(find.text('Отменить'), findsNWidgets(2), reason: 'кнопки у двух писем');
    await tester.drag(find.text('Отчёт'), const Offset(-200, 0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('Отменить'), findsNWidgets(3), reason: 'и действие свайпа');

    // Таймер отсчёта остановить: экран закрыть; потоки базы — дождаться.
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(db.close);
  });

  // Своя папка «Исходящие» на сервере ящика (Exchange, снимок владельца
  // 22.11.2026): в меню она и есть «Исходящие», без второй строки; письма,
  // которые лежат в ней на сервере, — по строке внизу списка.
  testWidgets('письма в серверной папке «Исходящие» — строкой, открывается папка', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        foldersProvider.overrideWith((ref) => Stream.value(const [
              FolderModel(id: 'AAMkOutbox', accountId: 'a1', displayName: 'Исходящие', type: FolderType.outbox, totalCount: 2),
            ])),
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
        home: const Scaffold(body: OutboxList()),
      ),
    ));
    for (var i = 0; i < 20 && find.byKey(const ValueKey('outbox_server_folder')).evaluate().isEmpty; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    expect(find.text('Письма в этой папке на сервере: 2'), findsOneWidget);
    expect(find.text('Все письма отправлены'), findsNothing, reason: 'в папке на сервере письма есть');
    await tester.tap(find.byKey(const ValueKey('outbox_server_folder')));
    final c = ProviderScope.containerOf(tester.element(find.byType(OutboxList)));
    expect(c.read(selectedFolderIdProvider), 'AAMkOutbox');

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    await tester.runAsync(db.close);
  });

  testWidgets('запланированное: плашка, «Другое время» и «Удалить» в меню, нажатие — в редактор', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final at = DateTime.now().add(const Duration(days: 1));
    await tester.runAsync(() => db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me',
        username: 'me', createdAt: DateTime(2026))));
    await tester.runAsync(() => db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
          accountId: 'a1',
          operationType: 'send_email',
          targetId: 'scheduled_1',
          payloadJson: jsonEncode({
            'to': [{'email': 'boss@example.com'}],
            'subject': 'Смета',
            'bodyHtml': '<p>Текст</p>',
            'scheduledAt': at.toIso8601String(),
          }),
          createdAt: DateTime.now(),
        )));
    Uri? opened;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        emailsProvider.overrideWith(_NoSyncEmails.new),
      ],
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
        routerConfig: GoRouter(routes: [
          GoRoute(path: '/', builder: (_, _) => const OutboxScreen()),
          GoRoute(
              path: '/compose',
              builder: (_, s) {
                opened = s.uri;
                return const Scaffold(body: Text('РЕДАКТОР'));
              }),
        ]),
      ),
    ));
    Future<void> until(bool Function() ok) async {
      for (var i = 0; i < 40 && !ok(); i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await until(() => find.text('Смета').evaluate().isNotEmpty);
    expect(find.textContaining('Запланированная отправка · завтра'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('outbox_more_1')));
    await tester.pumpAndSettle();
    expect(find.text('Отправить сейчас'), findsOneWidget);
    expect(find.text('Другое время'), findsOneWidget);
    expect(find.text('Удалить'), findsOneWidget);
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Смета'));
    await until(() => opened != null);
    final resume = MinimizedLetter.fromJson(jsonDecode(opened!.queryParameters['resume']!))!;
    expect(resume.draftId, opened!.queryParameters['draftId']);
    expect(resume.sendAt!.difference(at).inSeconds, 0);
    expect(await tester.runAsync(() => db.select(db.syncQueue).get()), isEmpty);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 6));
    await tester.runAsync(db.close);
  });
}

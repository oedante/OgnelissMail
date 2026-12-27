// Карточка письма по удержанию (12.12.2026): в «Ещё» нет кнопок, которые уже
// под карточкой; ряд — из настройки «Кнопки карточки письма»; «Настроить
// кнопки» внизу «Ещё» ведёт в эту настройку. Пользователь на форуме: «много
// места занимают».

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/providers/peek_buttons.dart';
import 'package:ogneliss/features/mail/screens/mail_list_screen.dart';
import 'package:ogneliss/features/mail/widgets/email_list_tile.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _ru = AppLocalizations(const Locale('ru'));

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.accounts).insert(AccountsCompanion.insert(
      id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
  await db.into(db.folders).insert(FoldersCompanion.insert(
      id: 'inbox', accountId: 'a1', displayName: 'Входящие', type: Value(FolderType.inbox.index)));
  final now = DateTime.now();
  for (var i = 1; i <= 3; i++) {
    await db.into(db.emails).insert(EmailsCompanion.insert(
          id: 'm$i',
          accountId: 'a1',
          folderId: 'inbox',
          fromEmail: 'sender$i@example.com',
          fromName: Value('Отправитель $i'),
          // Второе письмо — ещё и коллеге: под карточкой «Ответить всем».
          toRecipients: i == 2
              ? '[{"email":"me@corp.example","name":"Я"},{"email":"colleague@example.com","name":"К"}]'
              : '[{"email":"me@corp.example","name":"Я"}]',
          subject: 'Тема $i',
          bodyPlain: const Value('Текст'),
          bodyPreview: const Value('Текст'),
          conversationId: Value('c$i'),
          receivedAt: now.subtract(Duration(minutes: 7 * i)),
          isRead: const Value(false),
        ));
  }
  return db;
}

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

Future<void> _settle(WidgetTester t, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

/// Открыть список, удержать письмо [id] и развернуть «Ещё».
Future<AppDatabase> _openCard(WidgetTester t, String id, {Map<String, Object> prefs = const {}}) async {
  SharedPreferences.setMockInitialValues({
    'perm_setup_shown_v2': true,
    'start_screen_offered_v1': true,
    'mail_swipe_pager': false,
    'reading_pane': 'right',
    ...prefs,
  });
  final sp = await SharedPreferences.getInstance();
  final db = (await t.runAsync(_db))!;
  t.view.physicalSize = const Size(390, 844) * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final router = GoRouter(initialLocation: '/mail', routes: [
    GoRoute(path: '/mail', builder: (_, _) => const MailListScreen()),
    GoRoute(path: '/settings/peek-buttons', builder: (_, _) => const Scaffold(body: Text('настройка кнопок'))),
  ]);
  await t.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(sp),
      emailsProvider.overrideWith(_NoSyncEmails.new),
    ],
    child: MaterialApp.router(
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
  await _settle(t);
  final row = find.byWidgetPredicate((w) => w is EmailListTile && w.email.id == id);
  final g = await t.startGesture(t.getCenter(row) + const Offset(60, 0));
  await t.pump(const Duration(milliseconds: 400));
  await g.up();
  await _settle(t, rounds: 5);
  await t.tap(find.text(_ru.tr('peekMore')).last);
  await _settle(t, rounds: 6);
  return db;
}

Future<void> _close(WidgetTester t, AppDatabase db) async {
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 3));
  WorkScheduler.instance.releaseHold();
  await t.runAsync(db.close);
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  testWidgets('по умолчанию: под карточкой — прежние кнопки, в «Ещё» их нет', (t) async {
    final db = await _openCard(t, 'm2');
    // Каждая кнопка ряда — один раз на всю карточку.
    for (final a in [MailCardAction.replyAll, MailCardAction.forward, MailCardAction.control]) {
      expect(find.byIcon(mailCardIcon(a)), findsOneWidget, reason: a.name);
    }
    expect(find.text(_ru.tr('replyAll')), findsOneWidget);
    expect(find.text(_ru.tr('forward')), findsOneWidget);
    expect(find.text(_ru.tr('peekRead')), findsOneWidget);
    // Остальное — в «Ещё»; внизу — «Настроить кнопки».
    expect(find.text(_ru.tr('reply')), findsOneWidget);
    expect(find.text(_ru.tr('archiveLbl')), findsOneWidget);
    expect(find.byKey(const ValueKey('peek_customize')), findsOneWidget);

    await t.ensureVisible(find.byKey(const ValueKey('peek_customize')));
    await t.tap(find.byKey(const ValueKey('peek_customize')));
    await _settle(t, rounds: 6);
    expect(find.text('настройка кнопок'), findsOneWidget);
    await _close(t, db);
  });

  // Владелец 27.12.2026: «в Ещё кнопки разные по уровню из-за подписи».
  testWidgets('кружки ряда — на одной высоте, подписи — с одной строки', (t) async {
    final db = await _openCard(t, 'm2');
    double iconTop(MailCardAction a) => t.getCenter(find.byIcon(mailCardIcon(a))).dy;
    double baseline(String key) {
      final box = t.renderObject<RenderParagraph>(
          find.descendant(of: find.text(_ru.tr(key)), matching: find.byType(RichText)).first);
      return box.localToGlobal(Offset(0, box.getDryBaseline(box.constraints, TextBaseline.alphabetic)!)).dy;
    }

    // «Ответить всем» и «На контроль» — в две строки, «Переслать» — в одну.
    for (final a in [MailCardAction.forward, MailCardAction.control]) {
      expect(iconTop(a), moreOrLessEquals(iconTop(MailCardAction.replyAll)), reason: a.name);
    }
    expect(baseline('forward'), moreOrLessEquals(baseline('replyAll'), epsilon: 0.5));
    // «Ещё»: «Переместить» и «Заблокировать отправителя» — в одном ряду.
    expect(iconTop(MailCardAction.move), moreOrLessEquals(iconTop(MailCardAction.archive)));
    expect(baseline('moveTo'), moreOrLessEquals(baseline('archiveLbl'), epsilon: 0.5));
    await _close(t, db);
  });

  testWidgets('свой ряд и выключенное в «Ещё»', (t) async {
    final db = await _openCard(t, 'm3', prefs: {
      PeekButtonsNotifier.rowKey: ['archive', 'delete', 'replyAll'],
      PeekButtonsNotifier.hiddenKey: ['sweep', 'forward'],
    });
    expect(find.text(_ru.tr('archiveLbl')), findsOneWidget);
    expect(find.text(_ru.tr('delete')), findsOneWidget);
    // Письмо лично мне — вместо «Ответить всем» под карточкой «Ответить».
    expect(find.text(_ru.tr('replyAll')), findsNothing);
    expect(find.text(_ru.tr('reply')), findsOneWidget);
    // Выключенное в «Ещё» не показывается.
    expect(find.text(_ru.tr('forward')), findsNothing);
    expect(find.text(_ru.tr('sweepShort')), findsNothing);
    // Прежние кнопки ряда теперь в «Ещё».
    expect(find.byIcon(mailCardIcon(MailCardAction.control)), findsOneWidget);
    await _close(t, db);
  });
}

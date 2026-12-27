// Настройки ящика (26.12.2026): «Получение» и «Отправка» отдельно, автоответ
// другого ящика не выдаётся за свой, не прочитанный — не выключается; поиск
// по настройкам обычными словами.

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/settings/screens/account_screen.dart';
import 'package:ogneliss/features/settings/screens/auto_reply_screen.dart';
import 'package:ogneliss/features/settings/settings_search.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/auto_responder_service.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/mail/ews/ews_service.dart' show OofSettings;
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, List<AccountModel> list) : super(db, SecureStorageService()) {
    state = list;
  }
}

/// Сервер, который не ответил на вопрос об автоответе.
class _DeadEngine implements MailEngineService {
  int saves = 0;
  @override
  dynamic noSuchMethod(Invocation i) {
    if (i.memberName == #getOof) return Future<OofSettings?>.value();
    if (i.memberName == #setOof) {
      saves++;
      return Future<bool>.value(true);
    }
    return super.noSuchMethod(i);
  }
}

AccountModel _acc(String id, AccountType type, String email) => AccountModel(
    id: id, type: type, email: email, displayName: 'Ящик $id', username: email, createdAt: DateTime(2026));

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late SharedPreferences prefs;
  final engine = _DeadEngine();

  Future<ProviderContainer> pump(WidgetTester tester, Widget home, List<AccountModel> accounts,
      {Map<String, Object> saved = const {}}) async {
    SharedPreferences.setMockInitialValues(saved);
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      for (final a in accounts) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: a.id, type: a.type.index, email: a.email, displayName: a.displayName, username: a.username, createdAt: a.createdAt));
      }
    });
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      for (final p in AccountPage.values)
        GoRoute(path: '/settings/account/:id/${p.name}', builder: (_, st) => AccountScreen(accountId: st.pathParameters['id']!, page: p)),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        accountsProvider.overrideWith((ref) => _Accounts(db, accounts)),
        mailEngineServiceProvider.overrideWithValue(engine),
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
        routerConfig: router,
      ),
    ));
    await _settle(tester);
    return ProviderScope.containerOf(tester.element(find.byWidget(home)));
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  final mail = _acc('a', AccountType.imap, 'ivan@example.com');
  final other = _acc('b', AccountType.imap, 'office@example.org');

  testWidgets('главный экран ящика короткий; «Получение» и «Отправка» — внутри', (tester) async {
    await pump(tester, const AccountScreen(accountId: 'a'), [mail, other]);
    expect(find.byKey(const ValueKey('account_receiving')), findsOneWidget);
    expect(find.byKey(const ValueKey('account_sending')), findsOneWidget);
    expect(find.text('Имя отправителя'), findsNothing);
    expect(find.text('Папки ящика'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('account_receiving')));
    await _settle(tester);
    expect(find.text('Проверка почты'), findsOneWidget);
    expect(find.text('Уведомления о письмах'), findsOneWidget);
    expect(find.byKey(const ValueKey('account_switch_b')), findsNothing, reason: 'переключатель — на главном экране ящика');
    await tester.tap(find.byType(BackButton).last);
    await _settle(tester);

    await tester.tap(find.byKey(const ValueKey('account_sending')));
    await _settle(tester);
    expect(find.text('Имя отправителя'), findsOneWidget);
    expect(find.text('Подписи'), findsOneWidget);
    expect(find.text('Автоответ'), findsOneWidget);
    await done(tester);
  });

  testWidgets('у онлайн-архива нет отправки и «Сделать основным»', (tester) async {
    await pump(tester, const AccountScreen(accountId: 'archive_a'), [mail, _acc('archive_a', AccountType.exchange, 'ivan@example.com')]);
    expect(find.byKey(const ValueKey('account_receiving')), findsOneWidget);
    expect(find.byKey(const ValueKey('account_sending')), findsNothing);
    expect(find.text('Сделать основным'), findsNothing);
    await done(tester);
  });

  testWidgets('автоответ другого ящика: сказано, у какого; «Сохранить» его не выключает', (tester) async {
    final c = await pump(tester, const AutoReplyScreen(accountId: 'a'), [mail, other], saved: {
      'auto_responder': jsonEncode({'isEnabled': true, 'internalMessage': 'Я в отпуске', 'externalMessage': 'Я в отпуске', 'accountId': 'b'}),
    });
    expect(find.textContaining('office@example.org'), findsOneWidget);
    expect(find.text('Я в отпуске'), findsNothing);
    await tester.tap(find.text('Сохранить'));
    await _settle(tester);
    expect(c.read(autoResponderProvider).isEnabled, isTrue);
    expect(c.read(autoResponderProvider).accountId, 'b');
    await done(tester);
  });

  testWidgets('обычная почта: отвечаем всем, вопроса про внешних нет', (tester) async {
    final c = await pump(tester, const AutoReplyScreen(accountId: 'g'), [_acc('g', AccountType.google, 'ivan@gmail.com')]);
    await tester.tap(find.byType(Switch).first);
    await _settle(tester);
    expect(find.text('Тем, кто пишет не из вашей организации'), findsNothing);
    await tester.ensureVisible(find.text('Сохранить'));
    await tester.tap(find.text('Сохранить'));
    await _settle(tester);
    expect(c.read(autoResponderProvider.notifier).getAutoReplyFor('someone@example.com', isInternal: false), isNotNull);
    await done(tester);
  });

  testWidgets('сервер не ответил — ни формы, ни «Сохранить»', (tester) async {
    await pump(tester, const AutoReplyScreen(accountId: 'e'), [_acc('e', AccountType.exchange, 'ivan@example.com')]);
    expect(find.text('Повторить'), findsOneWidget);
    expect(find.text('Сохранить'), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(engine.saves, 0);
    await done(tester);
  });

  testWidgets('поиск по настройкам понимает обычные слова', (tester) async {
    await pump(tester, const _SearchHome(), [mail]);
    await tester.tap(find.byType(IconButton));
    await _settle(tester);
    for (final (q, hit) in [
      ('тёмная тема', 'Тема'),
      ('темная', 'Тема'),
      ('пароль', 'PIN-блокировка'),
      ('отпечаток', 'PIN-блокировка'),
      ('не беспокоить', 'Тихие часы'),
      ('отпуск', 'Автоответы'),
      ('удалить ящик', 'Управление ящиками'),
      ('свайпы', 'Настройка свайпов'),
      ('кэш', 'Хранилище'),
      ('чёрный список', 'Заблокированные отправители и чистка'),
      ('dark mode', 'Тема'),
    ]) {
      await tester.enterText(find.byType(TextField), q);
      await _settle(tester);
      expect(find.text(hit, skipOffstage: false), findsWidgets, reason: q);
    }
    await tester.enterText(find.byType(TextField), 'щщщщ');
    await _settle(tester);
    expect(find.byType(ListTile), findsNothing);
    await done(tester);
  });
}

class _SearchHome extends StatelessWidget {
  const _SearchHome();
  @override
  Widget build(BuildContext context) => Scaffold(
        body: IconButton(
          icon: const Icon(Icons.search),
          onPressed: () => showSearch<void>(context: context, delegate: SettingsSearchDelegate(AppLocalizations.of(context))),
        ),
      );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

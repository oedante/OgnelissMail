// Письмо в отдельном окне на Android (2.7.18, ComposeActivity.kt): то же
// окно письма, но «Назад» и стрелка вниз не закрывают его, а выводят вперёд
// список (window.hide); ушло с экрана — письмо черновиком и в свёрнутые
// главного окна (composeMinimized); снова на экране — из них
// (composeRestored). Пустое новое письмо окно просто закрывает.

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/compose_window.dart';
import 'package:ogneliss/features/compose/minimized_compose.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/features/mail/message_window.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/draft_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/temp_dir.dart';

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: 7,
        email: 'me@corp.example',
        displayName: 'Я',
        username: 'me',
        createdAt: DateTime(2026),
      ));
  return db;
}

/// Черновики без сервера: выгрузки и удаления серверных копий — не здесь.
class _NoServerDrafts extends DraftSyncService {
  _NoServerDrafts(super.ref);

  @override
  Future<bool> upload(String localId, String accountId) async => false;

  @override
  Future<String?> uploadWhileEditing(String localId, String accountId, {bool force = false}) async => null;

  @override
  Future<void> dropServerCopy(AccountModel account, String localId,
          {({String id, String folderId})? original, Set<String> keep = const {}, bool hard = true}) async {}

  @override
  Future<void> forget(String localId) async {}
}

Future<void> _settle(WidgetTester tester, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Главная страница окна (ComposeWindowHome) — здесь кнопка нового письма.
class _Home extends ConsumerWidget {
  const _Home();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Scaffold(
        floatingActionButton: const MinimizedComposeButton(),
        body: Column(children: [
          TextButton(
            onPressed: () => context.push('/compose?accountId=a1'),
            child: const Text('НАПИСАТЬ'),
          ),
          Text('СВЁРНУТО ${ref.watch(minimizedComposeProvider).length}'),
        ]),
      );
}

Future<void> _pump(WidgetTester tester, AppDatabase db, SharedPreferences prefs, {String initial = '/'}) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: initial, routes: [
    GoRoute(path: '/', builder: (_, _) => const _Home()),
    GoRoute(
      path: '/compose',
      pageBuilder: (_, s) => MaterialPage(fullscreenDialog: true, child: ComposeScreen.fromQuery(s.uri.queryParameters)),
    ),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      draftSyncServiceProvider.overrideWith(_NoServerDrafts.new),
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
}

Future<void> _done(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 3));
  await tester.runAsync(db.close);
}

Finder _field(String hint) =>
    find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

/// Открыть новое письмо и набрать тему и текст.
Future<void> _write(WidgetTester tester, String subject, String text) async {
  await tester.tap(find.text('НАПИСАТЬ'));
  await _settle(tester);
  expect(find.byType(ComposeScreen), findsOneWidget);
  await tester.enterText(_field('Тема'), subject);
  await tester.enterText(_field(AppLocalizations(const Locale('ru')).tr('messageBodyHint')), text);
  await tester.pump();
}

/// Черновик на телефоне с темой [subject].
Future<Email?> _draft(AppDatabase db, String subject) async {
  final rows = await (db.select(db.emails)..where((e) => e.folderId.equals('drafts'))).get();
  return rows.where((r) => r.subject == subject).firstOrNull;
}


/// Ушло с экрана и вернулось (переключение на список и обратно).
Future<void> _lifecycle(WidgetTester tester, List<AppLifecycleState> states) async {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
    await tester.pump();
  }
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => initializeDateFormatting('ru'));
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  setUp(() {
    DraftSyncService.editing.clear();
    FlutterSecureStorage.setMockInitialValues({});
    final dir = Directory.systemTemp.createTempSync('ogn_window_');
    addTearDown(() => dir.removeSync());
    messenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
    // Это движок окна письма на Android.
    MessageWindow.debugAndroid = true;
    ComposeWindow.inWindow = true;
    calls = [];
    messenger.setMockMethodCallHandler(MessageWindow.androidChannel, (c) async {
      calls.add(c);
      return true;
    });
  });
  tearDown(() {
    MessageWindow.debugAndroid = null;
    ComposeWindow.inWindow = false;
    messenger.setMockMethodCallHandler(MessageWindow.androidChannel, null);
  });

  List<String> methods() => [for (final c in calls) c.method];

  // Ревью 01.01.2027, UI-02.
  for (final two in [false, true]) {
    testWidgets(two ? 'два ящика с одним именем: адрес отправки виден сразу' : 'один ящик: «От» — только имя', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(() async {
        final db = await _db();
        if (two) {
          await db.into(db.accounts).insert(AccountsCompanion.insert(
              id: 'a2', type: 7, email: 'me@home.example', displayName: 'Я', username: 'me2', createdAt: DateTime(2026)));
        }
        return db;
      }))!;
      await _pump(tester, db, prefs);
      await tester.tap(find.text('НАПИСАТЬ'));
      await _settle(tester);
      expect(find.text('Я'), findsWidgets);
      expect(find.text('me@corp.example'), two ? findsOneWidget : findsNothing);
      await _done(tester, db);
    });
  }

  testWidgets('«Назад» прячет окно за список; ушло с экрана — черновик и свёрнутые; вернулось — из них',
      (tester) async {
    final db = await tester.runAsync(_db);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await _pump(tester, db!, prefs);

    await _write(tester, 'Смета участка', 'Сумму уточню у бухгалтерии');
    calls.clear();
    await tester.binding.handlePopRoute();
    await _settle(tester);
    // Окно не закрылось и ни о чём не спросило — вперёд список.
    expect(find.byType(ComposeScreen), findsOneWidget);
    expect(methods(), ['window.hide']);

    // Система убрала окно с экрана.
    await _lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
    final row = await tester.runAsync(() => _draft(db, 'Смета участка'));
    expect(row, isNotNull, reason: 'письмо — черновиком на телефоне');
    expect(row!.bodyPlain, contains('Сумму уточню'));
    final minimized = calls.where((c) => c.method == 'composeMinimized').single;
    final l = MinimizedLetter.fromJson((minimized.arguments as Map)['letter'])!;
    expect(l.draftId, row.id);
    expect(l.subject, 'Смета участка');
    expect(calls.where((c) => c.method == 'window.draft').single.arguments, {'id': row.id, 'accountId': 'a1'});
    // В «Недавних» — тема письма.
    expect(calls.where((c) => c.method == 'window.title').single.arguments, {'title': 'Смета участка'});

    calls.clear();
    await _lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    expect(methods(), contains('composeRestored'));
    expect(calls.firstWhere((c) => c.method == 'composeRestored').arguments, {'id': row.id});

    await _done(tester, db);
  });

  testWidgets('стрелка вниз — то же; пустое письмо окно просто закрывает', (tester) async {
    final db = await tester.runAsync(_db);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await _pump(tester, db!, prefs);

    await tester.tap(find.text('НАПИСАТЬ'));
    await _settle(tester);
    calls.clear();
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(ComposeScreen), findsNothing);
    expect(methods(), isNot(contains('window.hide')));

    await _write(tester, 'Акт сверки', 'Пришлю завтра');
    calls.clear();
    await tester.tap(find.byKey(const ValueKey('compose_minimize')));
    await _settle(tester);
    expect(find.byType(ComposeScreen), findsOneWidget);
    expect(methods(), ['window.hide']);

    await _done(tester, db);
  });

  testWidgets('черновик из свёрнутых главного окна открыт в окне — главное окно убирает его из списка',
      (tester) async {
    final db = await tester.runAsync(_db);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await _pump(tester, db!, prefs);
    await _write(tester, 'Счёт за декабрь', 'Оплатим в пятницу');
    await _lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden]);
    final row = await tester.runAsync(() => _draft(db, 'Счёт за декабрь'));
    await _lifecycle(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    // Закрыть это окно («Сохранить» в вопросе крестика — как закрытие).
    await tester.pumpWidget(const SizedBox());
    await _settle(tester);

    calls.clear();
    await _pump(tester, db, prefs, initial: '/compose?draftId=${row!.id}&accountId=a1');
    expect(find.text('Оплатим в пятницу'), findsOneWidget);
    expect(calls.where((c) => c.method == 'composeRestored').map((c) => c.arguments), contains(equals({'id': row.id})));

    await _done(tester, db);
  });
}

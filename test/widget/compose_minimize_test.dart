// «Свернуть письмо» (2.7.18, просьба пользователя: «переключиться назад на
// список писем и не потерять окно редактирования»): настоящее окно письма на
// базе в памяти. «Свернуть» и «Назад» сохраняют письмо черновиком и кладут в
// свёрнутые; кнопка «Вернуться к письму» открывает его с тем же текстом.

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
import 'package:ogneliss/features/compose/minimized_compose.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/draft_sync_service.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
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

/// Экран вместо ленты: «Написать», число свёрнутых и «Вернуться к письму».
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

Future<void> _pump(WidgetTester tester, AppDatabase db, SharedPreferences prefs) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: '/', routes: [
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

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  setUpAll(() => initializeDateFormatting('ru'));
  setUp(() {
    DraftSyncService.editing.clear();
    FlutterSecureStorage.setMockInitialValues({});
    // Файлы черновика — во временную папку.
    final dir = Directory.systemTemp.createTempSync('ogn_minimize_');
    addTearDown(() => dir.removeSync());
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
  });

  testWidgets('«Свернуть» — письмо в свёрнутых и в «Черновиках»; «Вернуться к письму» открывает его', (tester) async {
    final db = await tester.runAsync(_db);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await _pump(tester, db!, prefs);
    expect(find.text('СВЁРНУТО 0'), findsOneWidget);
    expect(find.byKey(const ValueKey('minimized_compose_button')), findsNothing);

    await _write(tester, 'Смета участка', 'Сумму уточню у бухгалтерии');
    await tester.tap(find.byKey(const ValueKey('compose_minimize')));
    await _settle(tester);

    // Окно закрыто, письмо — в свёрнутых и черновиком на телефоне.
    expect(find.byType(ComposeScreen), findsNothing);
    expect(find.text('СВЁРНУТО 1'), findsOneWidget);
    final row = await tester.runAsync(() => _draft(db, 'Смета участка'));
    expect(row, isNotNull);
    expect(row!.bodyPlain, contains('Сумму уточню'));
    final l = ProviderScope.containerOf(tester.element(find.byType(_Home))).read(minimizedComposeProvider).single;
    expect(l.draftId, row.id);
    expect(l.subject, 'Смета участка');
    // Черновик «ещё правится»: окончательная выгрузка не удалит его с телефона.
    expect(DraftSyncService.editing, contains(row.id));

    // «Вернуться к письму» — то же письмо; из свёрнутых убирается.
    await tester.tap(find.byKey(const ValueKey('minimized_compose_button')));
    await _settle(tester);
    expect(find.byType(ComposeScreen), findsOneWidget);
    expect(find.text('Смета участка'), findsOneWidget);
    expect(find.text('Сумму уточню у бухгалтерии'), findsOneWidget);
    // Заголовок — как до сворачивания, а не «Черновик».
    expect(find.text('Новое сообщение'), findsOneWidget);
    await _settle(tester, rounds: 2);
    final container = ProviderScope.containerOf(tester.element(find.byType(ComposeScreen)));
    expect(container.read(minimizedComposeProvider), isEmpty);

    // Снова свернуть, ничего не меняя (заглянуть в другое письмо ещё раз), —
    // письмо остаётся в свёрнутых, а не пропадает.
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(ComposeScreen), findsNothing);
    expect(find.text('СВЁРНУТО 1'), findsOneWidget);
    expect(container.read(minimizedComposeProvider).single.draftId, row.id);
    expect(await tester.runAsync(() => _draft(db, 'Смета участка')), isNotNull);

    await _done(tester, db);
  });

  testWidgets('«Назад» сворачивает письмо; пустое — просто закрывается', (tester) async {
    final db = await tester.runAsync(_db);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await _pump(tester, db!, prefs);

    // Пустое письмо: возвращаться не к чему.
    await tester.tap(find.text('НАПИСАТЬ'));
    await _settle(tester);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(ComposeScreen), findsNothing);
    expect(find.text('СВЁРНУТО 0'), findsOneWidget);

    await _write(tester, 'Акт сверки', 'Пришлю завтра');
    await tester.binding.handlePopRoute();
    await _settle(tester);
    expect(find.byType(ComposeScreen), findsNothing, reason: 'без вопроса о черновике');
    expect(find.text('СВЁРНУТО 1'), findsOneWidget);
    expect(await tester.runAsync(() => _draft(db, 'Акт сверки')), isNotNull);

    // Второе письмо: «Вернуться к письму» предлагает выбрать.
    await _write(tester, 'Счёт за декабрь', 'Оплатим в пятницу');
    await tester.tap(find.byKey(const ValueKey('compose_minimize')));
    await _settle(tester);
    expect(find.text('СВЁРНУТО 2'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('minimized_compose_button')));
    await _settle(tester);
    expect(find.text('Свёрнутые письма'), findsOneWidget);
    expect(find.text('Акт сверки'), findsOneWidget);
    await tester.tap(find.text('Счёт за декабрь'));
    await _settle(tester);
    expect(find.byType(ComposeScreen), findsOneWidget);
    expect(find.text('Оплатим в пятницу'), findsOneWidget);

    await _done(tester, db);
  });

  testWidgets('число свёрнутых — на кнопке «Создать»', (tester) async {
    Widget bar(int n) => MaterialApp(
          home: Scaffold(
            bottomNavigationBar: AppBottomBar(
              selectedIndex: 0,
              onSelected: (_) {},
              destinations: const [
                NavigationDestination(icon: Icon(Icons.mail), label: 'Почта'),
                NavigationDestination(icon: Icon(Icons.event), label: 'Календарь'),
              ],
              center: PanelAction(icon: Icons.edit, label: 'Написать', onPressed: () {}, badge: n),
            ),
          ),
        );
    await tester.pumpWidget(bar(0));
    expect(find.descendant(of: find.byType(Badge), matching: find.text('0')), findsNothing);
    await tester.pumpWidget(bar(2));
    expect(find.text('2'), findsOneWidget);
    expect(tester.getSemantics(find.bySemanticsLabel('Написать')).value, '2');
  });
}

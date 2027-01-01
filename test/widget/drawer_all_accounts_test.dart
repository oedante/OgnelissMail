// Меню в «Все ящики» (отзыв с форума 28.12.2026: «при включённом виде всех
// ящиков отображаются папки только одной почты») — папки каждого ящика своей
// веткой; открыть, создать, удалить — у того ящика, чья папка.
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine implements MailEngineService {
  final calls = <String>[];
  @override
  dynamic noSuchMethod(Invocation i) {
    final a = i.positionalArguments.firstOrNull;
    switch (i.memberName) {
      case #deleteFolder:
        calls.add('delete ${(a as AccountModel).id} ${i.namedArguments[#folderId]}');
        return Future.value(true);
      case #createFolder:
        calls.add('create ${(a as AccountModel).id} ${i.positionalArguments[1]}');
        return Future.value(true);
    }
    return super.noSuchMethod(i);
  }
}

class _Sync implements SyncService {
  @override
  dynamic noSuchMethod(Invocation i) =>
      i.memberName == #refreshFolders ? Future<void>.value() : super.noSuchMethod(i);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final l10n = AppLocalizations(const Locale('ru'));

  Future<void> run(
      WidgetTester tester, Future<void> Function(ProviderContainer c, _Engine e, AppDatabase db, Future<void> Function()) body) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      for (final (id, own) in [('work', 'Сметы'), ('home', 'Дача')]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, type: 1, email: '$id@corp.example', displayName: id, username: id, createdAt: DateTime(2026)));
        // Id папок у ящиков одинаковые — как бывает на деле.
        for (final (f, name, type) in [('1', 'Входящие', FolderType.inbox), ('2', own, FolderType.custom)]) {
          await db.into(db.folders).insert(FoldersCompanion.insert(
              id: f, accountId: id, displayName: name, type: Value(type.index), isSynced: const Value(true)));
        }
      }
    });
    final engine = _Engine();
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      mailEngineServiceProvider.overrideWithValue(engine),
      syncServiceProvider.overrideWithValue(_Sync()),
    ]);
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: Row(children: [SizedBox(width: 360, child: MailDrawer(docked: true))]))),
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
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    await tester.runAsync(() => container.read(accountsProvider.notifier).reload());
    await container.read(settingsProvider.notifier).setActiveAccountId('work');
    await settle();
    await body(container, engine, db, settle);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  }

  testWidgets('один ящик — его дерево; все — ветки, ветка сворачивается, «Исходящие» одни', (tester) async {
    await run(tester, (c, e, db, settle) async {
      expect(find.text('Сметы'), findsOneWidget);
      expect(find.text('Дача'), findsNothing);
      expect(find.byKey(const Key('drawer_account_work')), findsNothing);

      c.read(allAccountsModeProvider.notifier).state = true;
      await settle();
      expect(find.text('Сметы'), findsOneWidget);
      expect(find.text('Дача'), findsOneWidget);
      expect(find.text(l10n.tr('outbox')), findsOneWidget);

      await tester.tap(find.byKey(const Key('drawer_account_work')));
      await settle();
      expect(find.text('Сметы'), findsNothing);
      expect(find.text('Дача'), findsOneWidget);
    });
  });

  testWidgets('папка другого ящика открывается у него', (tester) async {
    await run(tester, (c, e, db, settle) async {
      c.read(allAccountsModeProvider.notifier).state = true;
      await settle();
      await tester.tap(find.text('Дача'));
      await settle();
      expect(c.read(activeAccountProvider)?.id, 'home');
      expect(c.read(selectedFolderIdProvider), '2');
      expect(c.read(unifiedModeProvider), isFalse);
      expect(c.read(allAccountsModeProvider), isFalse);
      expect(find.text('Сметы'), findsNothing);
    });
  });

  testWidgets('удаление и новая папка — в ящике ветки, а не в открытом', (tester) async {
    await run(tester, (c, e, db, settle) async {
      c.read(allAccountsModeProvider.notifier).state = true;
      await settle();
      await tester.tap(find.descendant(
          of: find.byKey(const Key('drawer_account_home')), matching: find.byTooltip(l10n.tr('newFolder'))));
      await settle();
      await tester.enterText(find.byType(TextField).last, 'Новая');
      await tester.tap(find.text(l10n.tr('create')));
      await settle();
      expect(e.calls, ['create home Новая']);

      await tester.longPress(find.text('Дача'));
      await settle();
      await tester.tap(find.text(l10n.tr('peekMore')));
      await settle();
      await tester.ensureVisible(find.text(l10n.delete).last);
      await settle();
      await tester.tap(find.text(l10n.delete).last);
      await settle();
      await tester.tap(find.text(l10n.delete).last);
      await settle();
      expect(e.calls.last, 'delete home 2');
      final left = (await tester.runAsync(() => db.select(db.folders).get()))!;
      expect({for (final f in left) '${f.accountId} ${f.displayName}'}, {'work Входящие', 'work Сметы', 'home Входящие'});
    });
  });
}

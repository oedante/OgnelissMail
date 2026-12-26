// Меню: скрытые выключенные папки — строкой с их числом (отзыв пользователя
// 26.12.2026: новые папки ящика пришли выключенными, выключенные скрыты —
// казалось, что папки удалились).
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/folder_order.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('выключенные папки скрыты — их число видно, нажатие открывает «Синхронизацию папок»', (tester) async {
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() async {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'work', type: 1, email: 'oleg@corp.example', displayName: 'Олег', username: 'oleg', createdAt: DateTime(2026)));
      for (final (id, name, type, on) in [
        ('1', 'Входящие', FolderType.inbox, true),
        ('2', 'Проекты', FolderType.custom, true),
        ('3', 'Сметы', FolderType.custom, false),
        ('4', 'Стройка', FolderType.custom, false),
      ]) {
        await db.into(db.folders).insert(FoldersCompanion.insert(
            id: id, accountId: 'work', displayName: name, type: Value(type.index), isSynced: Value(on)));
      }
    });
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    String? opened;
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, _) =>
              const Scaffold(body: Row(children: [SizedBox(width: 360, child: MailDrawer(docked: true))]))),
      GoRoute(
          path: '/settings/folder-sync',
          builder: (_, s) {
            opened = s.uri.queryParameters['accountId'];
            return const Scaffold(body: SizedBox());
          }),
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
    await settle();
    expect(find.text('Сметы'), findsOneWidget, reason: 'по умолчанию видны все папки');
    expect(find.byKey(const Key('drawer_hidden_folders')), findsNothing);

    await container.read(hideUnsyncedFoldersProvider.notifier).set('work', true);
    await settle();
    expect(find.text('Проекты'), findsOneWidget);
    expect(find.text('Сметы'), findsNothing);
    expect(find.text('Скрыто папок: 2'), findsOneWidget);

    await tester.tap(find.text('Скрыто папок: 2'));
    await settle();
    expect(opened, 'work');

    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });
}

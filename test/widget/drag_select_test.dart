// Выбор писем проведением пальца (08.12.2026, замечание владельца:
// «выделение проведением пересекается с другими жестами — перемотка,
// обновление»). В режиме выбора палец, проведённый по флажкам, отмечает
// письма подряд и не прокручивает ленту; «потянуть — обновить» в режиме
// выбора не действует; удержание портрета и проведение, не отпуская палец,
// снова отмечает письма подряд (строка письма перестраивалась при входе в
// режим выбора — RowHoverActions).
//
// Лента — настоящая (MailListScreen) на базе в памяти, как в
// outlook_d2_test.dart; синхронизация с сервером подменена.

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/screens/mail_list_screen.dart';
import 'package:ogneliss/features/mail/widgets/email_list_tile.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _n = 8;

String _subject(int i) => 'Смета участка $i';

Future<AppDatabase> _db({int n = _n}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: 7,
        email: 'me@corp.example',
        displayName: 'Я',
        username: 'me',
        createdAt: DateTime(2026),
      ));
  await db.into(db.folders).insert(FoldersCompanion.insert(
        id: 'inbox',
        accountId: 'a1',
        displayName: 'Входящие',
        type: Value(FolderType.inbox.index),
      ));
  final now = DateTime.now();
  for (var i = 1; i <= n; i++) {
    await db.into(db.emails).insert(EmailsCompanion.insert(
          id: 'm$i',
          accountId: 'a1',
          folderId: 'inbox',
          // Без «@»: строка не просит фото у адресной книги.
          fromEmail: 'sender-$i',
          fromName: Value('Отправитель $i'),
          toRecipients: '[]',
          subject: _subject(i),
          // m1 — самое новое, вверху ленты.
          receivedAt: now.subtract(Duration(minutes: i)),
          isRead: const Value(true),
        ));
  }
  return db;
}

/// Лента без сервера: письма — из базы, «Обновить» ничего не делает.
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

Future<SharedPreferences> _prefs({String pane = 'right'}) async {
  SharedPreferences.setMockInitialValues({
    // Экран разрешений после входа и листание соседних писем — не здесь.
    'perm_setup_shown_v2': true,
    'start_screen_offered_v1': true,
    'mail_swipe_pager': false,
    'reading_pane': pane,
  });
  return SharedPreferences.getInstance();
}

Future<void> _settle(WidgetTester tester, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _pumpList(WidgetTester tester, AppDatabase db, SharedPreferences prefs,
    {Size size = const Size(1280, 800)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(initialLocation: '/mail', routes: [
    GoRoute(
      path: '/mail',
      builder: (_, _) => const MailListScreen(),
      routes: [
        GoRoute(
          path: 'detail/:id',
          builder: (_, s) => Scaffold(body: Text('ЭКРАН ПИСЬМА ${s.pathParameters['id']}')),
        ),
      ],
    ),
  ]);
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
      routerConfig: router,
    ),
  ));
  await _settle(tester);
  expect(find.text(_subject(1)), findsOneWidget);
}

Future<void> _done(WidgetTester tester, AppDatabase db) async {
  await tester.pumpWidget(const SizedBox());
  // Отложенный прогрев (движок письма, редактор) — после ухода экрана.
  await tester.pump(const Duration(seconds: 3));
  await tester.runAsync(db.close);
}

/// Отмеченные строки ленты (флажки режима выбора).
Set<int> _checked(WidgetTester tester) => {
      for (var i = 1; i <= _n; i++)
        if (tester
            .widgetList<EmailListTile>(find.byType(EmailListTile))
            .any((t) => t.email.id == 'm$i' && t.isChecked))
          i,
    };

bool _selecting(WidgetTester tester) =>
    tester.widgetList<EmailListTile>(find.byType(EmailListTile)).any((t) => t.isInSelectionMode);


const _phone = Size(420, 900);

/// Флажок строки письма [i] (режим выбора).
Finder _check(int i) => find.descendant(
    of: find.byWidgetPredicate((w) => w is EmailListTile && w.email.id == 'm$i'),
    matching: find.byType(Checkbox));

/// Включить выбор удержанием портрета письма [i].
Future<void> _startSelection(WidgetTester tester, int i) async {
  final avatar = find.descendant(
      of: find.byWidgetPredicate((w) => w is EmailListTile && w.email.id == 'm$i'),
      matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'HeroEmailAvatar'));
  await tester.longPress(avatar);
  await tester.pump(const Duration(milliseconds: 300));
}

/// Провести пальцем от флажка письма [from] до флажка письма [to].
Future<void> _dragChecks(WidgetTester tester, int from, int to) async {
  final a = tester.getCenter(_check(from));
  final b = tester.getCenter(_check(to));
  final g = await tester.startGesture(a);
  await g.moveBy(Offset(0, b.dy > a.dy ? 24 : -24));
  await tester.pump();
  for (var k = 1; k <= 6; k++) {
    await g.moveTo(Offset.lerp(a, b, k / 6)!);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await g.up();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  setUpAll(() async {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    await initializeDateFormatting('ru');
  });

  testWidgets('в режиме выбора провести по флажкам — письма подряд, лента стоит на месте', (tester) async {
    final db = (await tester.runAsync(_db))!;
    await _pumpList(tester, db, await _prefs(), size: _phone);
    await _startSelection(tester, 2);
    expect(_selecting(tester), isTrue);
    expect(_checked(tester), {2});

    final top = tester.getTopLeft(find.text(_subject(1)));
    await _dragChecks(tester, 3, 6);
    expect(_checked(tester), {2, 3, 4, 5, 6});
    // Лента не прокрутилась, обновление не запускалось.
    expect(tester.getTopLeft(find.text(_subject(1))), top);
    expect(find.byType(RefreshProgressIndicator), findsNothing);

    // Обратно по отмеченным — снимаются.
    await _dragChecks(tester, 6, 5);
    expect(_checked(tester), {2, 3, 4});
    await _done(tester, db);
  });

  testWidgets('удержать портрет и, не отпуская, вести палец — письма подряд (не работало с 1.10.5)', (tester) async {
    final db = (await tester.runAsync(_db))!;
    await _pumpList(tester, db, await _prefs(), size: _phone);
    final avatar = find.descendant(
        of: find.byWidgetPredicate((w) => w is EmailListTile && w.email.id == 'm2'),
        matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'HeroEmailAvatar'));
    final a = tester.getCenter(avatar);
    final b = Offset(a.dx, tester.getCenter(find.text(_subject(5))).dy);
    final g = await tester.startGesture(a);
    // Удержание включает выбор — флажки появляются под пальцем.
    await tester.pump(const Duration(milliseconds: 400));
    expect(_selecting(tester), isTrue);
    for (var k = 1; k <= 6; k++) {
      await g.moveTo(Offset.lerp(a, b, k / 6)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_checked(tester), {2, 3, 4, 5});
    await _done(tester, db);
  });

  testWidgets('проведением сняли все отметки — выбор закрывается', (tester) async {
    final db = (await tester.runAsync(_db))!;
    await _pumpList(tester, db, await _prefs(), size: _phone);
    await _startSelection(tester, 2);
    await _dragChecks(tester, 2, 3);
    expect(_checked(tester), isEmpty);
    expect(_selecting(tester), isFalse);
    await _done(tester, db);
  });

  testWidgets('в режиме выбора «потянуть — обновить» не действует', (tester) async {
    final db = (await tester.runAsync(_db))!;
    await _pumpList(tester, db, await _prefs(), size: _phone);

    Future<bool> pullShowsRefresh() async {
      final g = await tester.startGesture(tester.getCenter(find.text(_subject(2))));
      for (var k = 0; k < 12; k++) {
        await g.moveBy(const Offset(0, 20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final shown = find.byType(RefreshProgressIndicator).evaluate().isNotEmpty;
      await g.up();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      return shown;
    }

    // Без выбора жест обновления работает (проверка самой проверки).
    expect(await pullShowsRefresh(), isTrue);
    await _startSelection(tester, 3);
    expect(await pullShowsRefresh(), isFalse);
    expect(_checked(tester), {3});
    await _done(tester, db);
  });

  // 12.12.2026, пользователь (видео): «Выделить более 30 писем не даёт,
  // плюс залипает на вечную прокрутку вниз. Выгрузка приложения и повторный
  // вход не помогает». Лента подгружает письма страницами по 30: список для
  // выбора запоминался в начале жеста — подгруженные письма не отмечались. А
  // строка, с которой начали, уезжала с экрана вместе с распознавателем
  // жеста — «палец отпущен» не доходил, лента катилась сама без конца.
  testWidgets('вести палец к нижнему краю: отмечаются и подгруженные письма, отпустил — лента стоит', (tester) async {
    final db = (await tester.runAsync(() => _db(n: 70)))!;
    await _pumpList(tester, db, await _prefs(), size: _phone);
    final avatar = find.descendant(
        of: find.byWidgetPredicate((w) => w is EmailListTile && w.email.id == 'm1'),
        matching: find.byWidgetPredicate((w) => w.runtimeType.toString() == 'HeroEmailAvatar'));
    final a = tester.getCenter(avatar);
    final scroll = find.ancestor(of: find.byType(EmailListTile).first, matching: find.byType(Scrollable)).first;
    final g = await tester.startGesture(a);
    await tester.pump(const Duration(milliseconds: 400));
    expect(_selecting(tester), isTrue);
    // Лента — над панелью действий выбора (она появилась внизу).
    final list = tester.getRect(scroll);
    // К нижнему краю ленты — она катится сама, подгружая страницы.
    final edge = Offset(a.dx, list.bottom - 8);
    for (var k = 1; k <= 8; k++) {
      await g.moveTo(Offset.lerp(a, edge, k / 8)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    int selected() => int.tryParse(
            tester.widgetList<Text>(find.byType(Text)).map((t) => t.data ?? '').firstWhere(
                  (s) => RegExp(r'^\d+$').hasMatch(s),
                  orElse: () => '',
                )) ??
        0;
    for (var k = 0; k < 120 && selected() <= 40; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(selected(), greaterThan(40), reason: 'подгруженные письма тоже отмечаются');
    await g.up();
    await tester.pump(const Duration(milliseconds: 100));
    final ctrl = tester.state<ScrollableState>(scroll).position;
    final at = ctrl.pixels;
    for (var k = 0; k < 20; k++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(ctrl.pixels, at, reason: 'палец отпущен — лента больше не катится');
    // Прокрутка ставит паузу фоновой работе (WorkScheduler.hold) — снять.
    WorkScheduler.instance.releaseHold();
    await _done(tester, db);
  });
}

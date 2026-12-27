// Настоящая оболочка (MainShell, лента, боковое меню) на базе в памяти —
// для проверок и снимков бокового меню (26.12.2026). Данные вымышленные.

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/calendar/screens/calendar_screen.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/screens/mail_list_screen.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/widgets/common/text_scale_cap.dart';
import 'package:ogneliss/widgets/common/ui_zoom.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/main_shell.dart';
import 'package:ogneliss/widgets/navigation/system_strip.dart';
import 'package:shared_preferences/shared_preferences.dart';

const names = [
  ('Иван Петров', 'i.petrov@corp.example', 0xFF1D4F91),
  ('Отдел снабжения и логистики Северо-Западного филиала', 'supply-logistics.north-west@very-long-domain.example', 0xFF2E7D32),
  ('Личный', 'ivan@home.example', 0xFFB4501E),
  ('Склад', 'sklad@corp.example', 0xFF8E3FB5),
  ('Бухгалтерия', 'buh@corp.example', 0xFF00838F),
  ('Архив 2024', 'archive2024@corp.example', 0xFF546E7A),
  ('Приёмная', 'office@corp.example', 0xFFC2185B),
];

Future<AppDatabase> seed({int accounts = 1, int custom = 5, bool favorites = false, bool longNames = false,
    List<int> unread = const [7], bool emptyBox = false, bool server = false, int unsynced = 0}) async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  for (var i = 0; i < accounts; i++) {
    final (n, e, c) = names[i];
    await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a${i + 1}', type: 1, email: e, displayName: n, username: e, createdAt: DateTime(2026),
          colorValue: Value(c), sortOrder: Value(i),
        ));
    if (emptyBox) continue;
    var s = 0;
    Future<void> f(String id, String name, FolderType t, {String? parent, bool fav = false, bool on = true, int server = 0, int total = 0}) =>
        db.into(db.folders).insert(FoldersCompanion.insert(
              id: id, accountId: 'a${i + 1}', displayName: name, type: Value(t.index), sortOrder: Value(s++),
              parentId: Value(parent), isFavorite: Value(fav), isSynced: Value(on), unreadCount: Value(server), totalCount: Value(total),
            ));
    await f('INBOX', 'INBOX', FolderType.inbox);
    await f('Drafts', 'Drafts', FolderType.drafts);
    await f('Sent', 'Sent', FolderType.sent);
    await f('Archive', 'Archive', FolderType.archive);
    await f('Junk', 'Junk', FolderType.junk);
    await f('Trash', 'Trash', FolderType.trash, total: 1234);
    final base = ['Договоры', 'Насосная станция', 'Отпуска', 'Поставщики', 'Счета'];
    for (var k = 0; k < custom; k++) {
      final name = k < base.length ? base[k] : 'Папка ${k + 1}';
      final parent = k >= 5 && k % 3 != 0 ? 'c${k - (k % 3)}' : null;
      await f('c$k', longNames && k == 1 ? 'Насосная станция № 3 — реконструкция и капитальный ремонт 2026–2027' : name,
          FolderType.custom, parent: parent, fav: favorites && k < 3, on: k < custom - unsynced);
    }
    if (custom >= 20) {
      var p = 'c0';
      for (var d = 1; d <= 6; d++) {
        await f('deep$d', 'Уровень $d — согласование', FolderType.custom, parent: p);
        p = 'deep$d';
      }
    }
  }
  final now = DateTime.now();
  if (!emptyBox) {
    await db.batch((b) {
      for (var i = 0; i < accounts; i++) {
        final n = unread[i % unread.length];
        for (var k = 0; k < n + 6; k++) {
          b.insert(db.emails, EmailsCompanion.insert(
                id: 'e$i-$k', accountId: 'a${i + 1}', folderId: k < n && k % 5 == 4 ? 'c1' : 'INBOX',
                fromEmail: 'anna.smirnova@corp.example', fromName: const Value('Анна Смирнова'),
                toRecipients: '[]', subject: 'Смета по ремонту № $k',
                bodyPreview: const Value('Направляю смету, прошу согласовать.'),
                receivedAt: now.subtract(Duration(hours: k)), isRead: Value(k >= n),
              ));
        }
      }
    });
  }
  return db;
}

Future<void> settle(WidgetTester tester, [int n = 12]) async {
  for (var i = 0; i < n; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

late GoRouter router;
late List<String> errors;

Future<void> pumpShell(WidgetTester tester, {
  required AppDatabase db, required SharedPreferences prefs, required Size size, double dpr = 2,
  bool desktop = false, String lang = 'ru', double textScale = 1.0, ThemeData? theme, String location = '/mail',
  double top = 28, double bottom = 24, List<dynamic> extra = const [],
}) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  if (!desktop) {
    tester.view.padding = FakeViewPadding(top: top * dpr, bottom: bottom * dpr);
    tester.view.viewPadding = FakeViewPadding(top: top * dpr, bottom: bottom * dpr);
  }
  addTearDown(tester.view.reset);
  AppBottomBar.debugIgnoreDesktopPlatform = !desktop;
  addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
  debugDisableShadows = false;
  Widget stub(String t) => Scaffold(appBar: AppBar(title: Text(t)), body: Center(child: Text(t)));
  router = GoRouter(initialLocation: location, routes: [
    ShellRoute(
      builder: (_, _, child) => MainShell(child: child),
      routes: [
        GoRoute(path: '/mail', builder: (_, _) => const MailListScreen()),
        GoRoute(path: '/calendar', builder: (_, _) => const CalendarScreen()),
        for (final p in ['/contacts', '/tasks', '/notes', '/my-day', '/assignments', '/files', '/accounts', '/subscriptions', '/triage'])
          GoRoute(path: p, builder: (_, _) => stub(p)),
      ],
    ),
    for (final p in ['/settings', '/settings/accounts', '/settings/folder-sync', '/settings/account/:id', '/compose', '/archive'])
      GoRoute(path: p, builder: (_, _) => stub(p)),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      ...extra.cast(),
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.lightTheme(1.0),
      locale: Locale(lang),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      // Как main.dart: масштаб, предел шрифта, системные отступы.
      builder: (context, child) {
        final mq = MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale));
        final eff = textScale.clamp(0.8, TextScaleLimits.app).toDouble();
        final zoom = UiZoom.auto(mq.size, eff);
        UiZoom.current = zoom;
        final z = UiZoom.scaleData(mq, zoom);
        Widget app = MediaQuery(
          data: z.removePadding(removeLeft: true, removeRight: true, removeBottom: true)
              .copyWith(textScaler: TextScaler.linear(textScale).clamp(maxScaleFactor: TextScaleLimits.app)),
          child: child!,
        );
        app = UiZoomBox(zoom: zoom, child: app);
        final t = Theme.of(context);
        return ValueListenableBuilder<Color?>(
          valueListenable: SystemStrip.color,
          builder: (_, strip, safe) => ColoredBox(
              color: strip ?? t.navigationBarTheme.backgroundColor ?? t.scaffoldBackgroundColor, child: safe),
          child: SafeArea(top: false, child: app),
        );
      },
    ),
  ));
  await settle(tester);
}

Future<void> done(WidgetTester tester, AppDatabase db) async {
  debugDisableShadows = true;
  await tester.pumpWidget(const SizedBox());
  WorkScheduler.instance.releaseHold();
  await tester.pump(const Duration(minutes: 2));
  router.dispose();
  await tester.runAsync(db.close);
}

ProviderContainer box(WidgetTester tester) => ProviderScope.containerOf(tester.element(find.byType(MainShell)));

Future<void> openMenu(WidgetTester tester) async {
  box(tester).read(mailDrawerRequestProvider.notifier).state++;
  await settle(tester);
}

/// Сколько строк папок видно в меню целиком.
int fullFolderRows(WidgetTester tester) {
  final list = find.descendant(of: find.byType(MailDrawer), matching: find.byType(ListView)).first;
  final rect = tester.getRect(list);
  final rows = find.descendant(of: list, matching: find.byType(ListTile));
  var n = 0;
  for (var k = 0; k < rows.evaluate().length; k++) {
    final t = tester.getRect(rows.at(k));
    if (t.top >= rect.top - 1 && t.bottom <= rect.bottom + 1) n++;
  }
  return n;
}

/// Переполнения — в журнал, а не провалом теста.
void catchOverflow(String tag) {
  errors = [];
  final old = FlutterError.onError;
  FlutterError.onError = (d) {
    final s = d.exceptionAsString();
    if (s.contains('overflowed') || s.contains('OVERFLOW')) {
      errors.add('$s ${d.informationCollector?.call().take(3).join(' ')}');
      debugPrint('[$tag] ПЕРЕПОЛНЕНИЕ: ${errors.last}');
      return;
    }
    old?.call(d);
  };
  addTearDown(() => FlutterError.onError = old);
}

Future<SharedPreferences> prefsOf([Map<String, Object> v = const {}]) async {
  SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true, ...v});
  return SharedPreferences.getInstance();
}

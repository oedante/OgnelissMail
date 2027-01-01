// «Ответить» и «Ответить всем» под темой беседы (просьба владельца
// 02.01.2027): отвечают на последнее письмо, а не на черновик и не на то, что
// сейчас на экране; «Ответить всем» — только когда есть кому ещё.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/screens/conversation_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/person_photo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  final opened = <Uri>[];
  const reply = ValueKey('conv_reply'), replyAll = ValueKey('conv_reply_all');

  setUpAll(() async {
    await initializeDateFormatting('ru');
    await initializeDateFormatting('fi');
  });

  Future<void> mail(int n, {String to = '[{"email":"me@corp.example"}]', bool draft = false}) =>
      db.into(db.emails).insert(EmailsCompanion.insert(
            id: 'INBOX:$n',
            accountId: 'a1',
            folderId: draft ? 'drafts' : 'INBOX',
            conversationId: const Value('c1'),
            fromEmail: draft ? 'me@corp.example' : 'anna@corp.example',
            fromName: const Value('Анна Петрова'),
            toRecipients: to,
            subject: 'Отчёт',
            bodyPreview: Value('Письмо $n'),
            receivedAt: DateTime(2026, 11, 1).add(Duration(hours: n)),
            isRead: const Value(true),
            isDraft: Value(draft),
          ));

  setUp(() async {
    opened.clear();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
    await db.into(db.folders).insert(FoldersCompanion.insert(id: 'INBOX', accountId: 'a1', displayName: 'Входящие'));
  });

  tearDown(() => db.close());

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
      await t.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> open(WidgetTester t, {String lang = 'ru', Size size = const Size(400, 800), double textScale = 1}) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    final router = GoRouter(initialLocation: '/', routes: [
      GoRoute(path: '/', builder: (_, _) => const ConversationScreen(conversationId: 'c1', accountId: 'a1')),
      GoRoute(
          path: '/compose',
          builder: (_, s) {
            if (opened.lastOrNull != s.uri) opened.add(s.uri);
            return const Scaffold(body: Text('редактор'));
          }),
    ]);
    addTearDown(router.dispose);
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        personPhotosProvider.overrideWith((ref) => const Stream<Map<String, String>>.empty()),
      ],
      child: MaterialApp.router(
        routerConfig: router,
        theme: AppTheme.lightTheme(1.0),
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)), child: child!),
      ),
    ));
    await settle(t);
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(minutes: 2));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  }

  const many = '[{"email":"me@corp.example"},{"email":"boris@corp.example"}]';

  testWidgets('обе кнопки отвечают на последнее письмо, черновик не в счёт', (t) async {
    await t.runAsync(() async {
      for (var i = 1; i <= 20; i++) {
        await mail(i, to: many);
      }
      await mail(21, draft: true);
    });
    await open(t);

    // Прокрутка кнопки не уводит и цель ответа не меняет.
    final list = find.byType(ListView);
    final top = t.getRect(find.byKey(reply));
    await t.drag(list, Offset(0, t.widget<ListView>(list).reverse ? 1200 : -1200));
    await t.pumpAndSettle();
    expect(t.getRect(find.byKey(reply)), top);

    await t.tap(find.byKey(reply));
    await settle(t);
    expect(opened.single.queryParameters, {'replyToId': 'INBOX:20', 'accountId': 'a1'});

    await close(t);
  });

  testWidgets('«Ответить всем» — с признаком всем', (t) async {
    await t.runAsync(() async {
      await mail(1, to: many);
      await mail(2, to: many);
    });
    await open(t);
    await t.tap(find.byKey(replyAll));
    await settle(t);
    expect(opened.single.queryParameters, {'replyToId': 'INBOX:2', 'accountId': 'a1', 'replyAll': 'true'});
    await close(t);
  });

  testWidgets('письмо только мне — «Ответить всем» нет; одни черновики — кнопок нет', (t) async {
    await t.runAsync(() => mail(1));
    await open(t);
    expect(find.byKey(reply), findsOneWidget);
    expect(find.byKey(replyAll), findsNothing);
    await close(t);

    await t.runAsync(() async {
      await db.delete(db.emails).go();
      await mail(2, draft: true);
    });
    await open(t);
    expect(find.byKey(reply), findsNothing);
    await close(t);
  });

  for (final lang in ['ru', 'de', 'fi', 'uk', 'pl']) {
    testWidgets('узкий экран и крупный шрифт: подписи в кнопках целиком — $lang', (t) async {
      await t.runAsync(() => mail(1, to: many));
      await open(t, lang: lang, size: const Size(320, 640), textScale: 2);
      for (final k in [reply, replyAll]) {
        final box = t.getRect(find.byKey(k));
        final text = t.getRect(find.descendant(of: find.byKey(k), matching: find.byType(RichText)).last);
        expect(box.height, greaterThanOrEqualTo(44));
        expect(box.left, greaterThanOrEqualTo(0));
        expect(box.right, lessThanOrEqualTo(320));
        expect(box.contains(text.topLeft) && box.contains(text.bottomRight - const Offset(0.1, 0.1)), isTrue);
        final label = find.descendant(of: find.byKey(k), matching: find.byType(RichText)).last;
        expect(t.renderObject<RenderParagraph>(label).didExceedMaxLines, isFalse);
      }
      expect(t.takeException(), isNull);
      await close(t);
    });
  }
}

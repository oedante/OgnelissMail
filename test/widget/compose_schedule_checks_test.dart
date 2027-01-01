// «Отправить позже» проходит те же проверки, что и «Отправить» (26.12.2026):
// раньше отложенное письмо уходило без вопроса о забытом вложении и мимо
// «Защиты данных», даже когда она запрещает отправку.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/speech/dictation.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/draft_sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'package:drift/drift.dart' show Value;
import 'package:ogneliss/features/compose/minimized_compose.dart' show MinimizedLetter;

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

Future<void> _settle(WidgetTester t, {int rounds = 8}) async {
  for (var i = 0; i < rounds; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await t.pump(const Duration(milliseconds: 100));
  }
}

final _ru = AppLocalizations(const Locale('ru'));

Finder _field(String hint) => find.byWidgetPredicate((w) => w is TextField && w.decoration?.hintText == hint);

void main() {
  late AppDatabase db;

  /// Ящик вида [type] (0 — Exchange, 7 — IMAP) и открытое письмо.
  Future<void> open(WidgetTester t,
      {required int type, required String to, required String body, DateTime? planned, bool reply = false}) async {
    await initializeDateFormatting('ru');
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await t.runAsync(() => db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: type, email: 'me@corp.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026))));
    if (planned != null) {
      await t.runAsync(() => db.into(db.emails).insert(EmailsCompanion.insert(
          id: 'draft-1', accountId: 'a1', folderId: 'drafts', fromEmail: '', isDraft: const Value(true),
          toRecipients: '[{"email":"$to"}]', subject: 'Смета', bodyPlain: Value(body), receivedAt: DateTime.now())));
    }
    if (reply) {
      await t.runAsync(() => db.into(db.emails).insert(EmailsCompanion.insert(
          id: 'orig', accountId: 'a1', folderId: 'inbox', fromEmail: to, toRecipients: '[]',
          subject: 'Документы', bodyPlain: const Value('Жду ответа'), receivedAt: DateTime.now())));
    }
    final path = planned == null
        ? '/compose?accountId=a1&to=${Uri.encodeQueryComponent(to)}${reply ? '&replyToId=orig' : ''}'
        : Uri(path: '/compose', queryParameters: {
            'draftId': 'draft-1',
            'accountId': 'a1',
            'resume': jsonEncode(MinimizedLetter(
                    draftId: 'draft-1', accountId: 'a1', subject: '', to: '', kind: 'new', at: DateTime.now(),
                    importance: 'High', sendAt: planned)
                .toJson()),
          }).toString();
    t.view.physicalSize = const Size(420, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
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
        routerConfig: GoRouter(initialLocation: planned == null && !reply ? path : '/', routes: [
          GoRoute(path: '/', builder: (_, _) => const Scaffold(body: Text('ЛЕНТА'))),
          GoRoute(path: '/compose', builder: (_, s) => ComposeScreen.fromQuery(s.uri.queryParameters)),
        ]),
      ),
    ));
    await _settle(t);
    if (planned != null) {
      unawaited(GoRouter.of(t.element(find.text('ЛЕНТА'))).push(path));
      await _settle(t, rounds: 12);
      return;
    }
    // Ответ — поверх ленты: отправив, окно закрывается.
    if (reply) {
      unawaited(GoRouter.of(t.element(find.text('ЛЕНТА'))).push(path));
      await _settle(t, rounds: 12);
    }
    await t.enterText(_field('Тема'), 'Документы');
    await t.enterText(_field(_ru.tr('messageBodyHint')), body);
    await _settle(t, rounds: 3);
  }

  /// Удержать «Отправить» → «Через час».
  Future<void> sendInHour(WidgetTester t) async {
    await t.longPress(find.byIcon(AppIcons.send));
    await _settle(t);
    await t.tap(find.textContaining(_ru.tr('schedInHour').split('{').first.trim()).first);
    await _settle(t);
  }

  Future<List<SyncQueueData>> queue(WidgetTester t) async =>
      (await t.runAsync(() => db.select(db.syncQueue).get()))!;

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
    await t.runAsync(db.close);
  }

  testWidgets('Забытое вложение — вопрос и у отложенного письма', (t) async {
    await open(t, type: 7, to: 'anna@corp.example', body: 'Добрый день! Отчёт во вложении.');
    await sendInHour(t);
    expect(find.text(_ru.tr('attachmentMissingTitle')), findsOneWidget);
    expect(await queue(t), isEmpty);
    await done(t);
  });

  testWidgets('Отложенный ответ отмечает исходное письмо отвеченным, как и обычный', (t) async {
    await open(t, type: 7, to: 'anna@corp.example', body: 'Добрый день! Согласен.', reply: true);
    await sendInHour(t);
    await _settle(t);
    expect(await queue(t), hasLength(1));
    final orig = await t.runAsync(() => (db.select(db.emails)..where((e) => e.id.equals('orig'))).getSingle());
    expect(orig!.isReplied, isTrue);
    await done(t);
  });

  testWidgets('«Защита данных» останавливает и отложенное письмо', (t) async {
    await open(t, type: 0, to: 'someone@outside.example', body: 'Карта: 4111 1111 1111 1111');
    await sendInHour(t);
    expect(find.textContaining(_ru.tr('dlpVioCard')), findsOneWidget);
    expect(await queue(t), isEmpty);
    await done(t);
  });

  testWidgets('Диктовка: кнопка в панели, фраза — на место курсора', (t) async {
    Dictation.debugSupported = true;
    addTearDown(() => Dictation.debugSupported = null);
    const channel = MethodChannel('ogneliss/speech');
    Map? started;
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'start') started = c.arguments as Map;
      return c.method == 'support' ? {'available': true, 'onDevice': true} : null;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    await open(t, type: 7, to: 'anna@corp.example', body: 'Добрый день!');
    await t.tap(find.byTooltip(_ru.tr('dictate')));
    await _settle(t);
    expect(find.byKey(const ValueKey('dictation_strip')), findsOneWidget);
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(
            MethodCall('phrase', {'id': started!['id'], 'text': 'отчёт готов точка новый абзац спасибо'})),
        (_) {});
    await _settle(t);
    final field = t.widget<TextField>(_field(_ru.tr('messageBodyHint')));
    expect(field.controller!.text, 'Добрый день! Отчёт готов.\n\nСпасибо');
    await t.tap(find.text(_ru.tr('done')));
    await _settle(t);
    // Закончили — последнее предложение закрыто точкой, тема — из текста.
    expect(field.controller!.text, 'Добрый день! Отчёт готов.\n\nСпасибо.');
    expect(find.byKey(const ValueKey('dictation_strip')), findsNothing);
    await done(t);
  });

  // Отзыв пользователя 27.12.2026: к отложенному письму нельзя было вернуться
  // и добавить файл.
  group('правка запланированного письма', () {
    final at = DateTime.now().add(const Duration(days: 1));
    final chip = find.byKey(const ValueKey('compose_planned'));

    void sameTime(SyncQueueData op, {required String subject}) {
      final p = jsonDecode(op.payloadJson) as Map;
      expect(op.targetId, startsWith('scheduled_'));
      expect(DateTime.parse(p['scheduledAt'] as String).difference(at).inSeconds, 0);
      expect(p['subject'], subject);
      expect(p['importance'], 'High');
    }

    testWidgets('«Отправить» после правки — на то же время', (t) async {
      await open(t, type: 7, to: 'anna@corp.example', body: 'Смета готова.', planned: at);
      expect(chip, findsOneWidget);
      await t.enterText(_field('Тема'), 'Смета, исправлено');
      await _settle(t, rounds: 3);
      await t.tap(find.byIcon(AppIcons.schedule_send).last);
      await _settle(t, rounds: 12);
      sameTime((await queue(t)).single, subject: 'Смета, исправлено');
      expect(find.text('ЛЕНТА'), findsOneWidget);
      await done(t);
    });

    testWidgets('закрыли без правок — письмо снова ждёт своего времени', (t) async {
      await open(t, type: 7, to: 'anna@corp.example', body: 'Смета готова.', planned: at);
      await t.tap(find.byIcon(AppIcons.close).first);
      await _settle(t, rounds: 12);
      sameTime((await queue(t)).single, subject: 'Смета');
      expect(await t.runAsync(() => db.select(db.emails).get()), isEmpty, reason: 'черновика не остаётся');
      await done(t);
    });

    testWidgets('«Назад» после правки — вопрос: запланировать или в черновики', (t) async {
      await open(t, type: 7, to: 'anna@corp.example', body: 'Смета готова.', planned: at);
      await t.enterText(_field('Тема'), 'Смета, исправлено');
      await _settle(t, rounds: 3);
      await t.binding.handlePopRoute();
      await _settle(t);
      expect(find.textContaining('Запланировать: завтра'), findsOneWidget);
      expect(await queue(t), isEmpty);
      await t.tap(find.text(_ru.tr('saveDraft')));
      await _settle(t, rounds: 12);
      expect(await queue(t), isEmpty);
      expect((await t.runAsync(() => db.select(db.emails).get()))!.single.subject, 'Смета, исправлено');
      await done(t);
    });
  });
}

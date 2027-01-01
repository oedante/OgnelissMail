// «+» в строке быстрого ответа (2.2.0, план 08.11.2026 «из мессенджеров»):
// фото, файл или шаблон. Шаблон — в поле, на место курсора; выбор файлов —
// системный, здесь не проверяется.

import 'dart:async' show unawaited;

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/providers/templates_provider.dart';
import 'package:ogneliss/features/mail/widgets/quick_reply_bar.dart';
import 'package:ogneliss/features/settings/providers/feature_flags_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ogneliss/core/theme/ui_fonts.dart';
import 'package:ogneliss/services/mail/compose_style_service.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/services/mail/quick_reply_service.dart';
import 'package:ogneliss/data/models/account_model.dart';

final _email = EmailModel(
  id: 'INBOX:1',
  accountId: 'a1',
  folderId: 'INBOX',
  from: const EmailAddress(email: 'anna@corp.example', displayName: 'Анна Петрова'),
  to: const [EmailAddress(email: 'me@corp.example', displayName: 'Я')],
  subject: 'Отчёт',
  receivedAt: DateTime(2026, 11, 8),
);

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({
      // Только свой шаблон: готовые уже «добавлены».
      'reply_templates_builtin_v1': true,
      'reply_templates_builtin_v2': true,
      'reply_templates_v1': '[{"title":"Принято","body":"Принято, {имя}."}]',
    });
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Иван', username: 'me', createdAt: DateTime(2026)));
  });

  tearDown(() => db.close());

  Future<void> pump(WidgetTester t, {EmailModel? email, QuickReplyController? controller}) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
      ],
      child: MaterialApp(
        theme: AppTheme.lightTheme(1.0),
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: QuickReplyBar(email: email ?? _email, controller: controller))),
      ),
    ));
    await t.pumpAndSettle();
  }

  // 27.12.2026, отзыв пользователя: в новом письме один шрифт, в ответе —
  // другой. Поле показывало шрифт интерфейса, письмо уходило без шрифта.
  group('шрифт писем ящика', () {
    String? field(WidgetTester t) => t.widget<TextField>(find.byType(TextField)).style?.fontFamily;

    testWidgets('в поле ответа — он же', (t) async {
      await pump(t);
      expect(field(t), isNull, reason: 'Calibri — шрифтом интерфейса');
      final c = ProviderScope.containerOf(t.element(find.byType(QuickReplyBar)));
      await c.read(composeStylesProvider.notifier).set('a1', const ComposeStyle(font: 'Georgia'));
      await t.pumpAndSettle();
      expect(field(t), 'serif');
    });

    testWidgets('интерфейс — своим шрифтом, письма — нет: в поле Roboto, как в редакторе', (t) async {
      await prefs.setString('s_ui_font', UiFonts.customId);
      await pump(t);
      expect(field(t), UiFonts.robotoFamily);
    });

    testWidgets('ответ уходит в стиле ящика', (t) async {
      final sent = _Sent();
      final c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        offlineSendProvider.overrideWithValue(sent),
      ]);
      addTearDown(c.dispose);
      await t.runAsync(() async {
        await c.read(composeStylesProvider.notifier).set('a1', const ComposeStyle(font: 'Times New Roman', sizePt: 12));
        await c.read(quickReplyServiceProvider).send(
              account: AccountModel(
                  id: 'a1',
                  type: AccountType.imap,
                  email: 'me@corp.example',
                  displayName: 'Иван',
                  username: 'me',
                  createdAt: DateTime(2026)),
              to: _email.to,
              subject: 'Отчёт',
              text: 'Принято',
            );
      });
      expect(
          sent.html,
          startsWith("<html><body><div style=\"font-family:'Times New Roman', Times, 'Noto Serif', serif;"
              'font-size:12pt">'));
      expect(sent.html, contains('<div>Принято</div>'));
    });
  });

  testWidgets('«+» — фото, файл или шаблон', (t) async {
    await pump(t);
    expect(find.byTooltip('Фото, файл или шаблон'), findsOneWidget);
    await t.tap(find.byIcon(AppIcons.add));
    await t.pumpAndSettle();
    expect(find.text('Фото'), findsOneWidget);
    expect(find.text('Прикрепить файл'), findsOneWidget);
    expect(find.text('Вставить шаблон'), findsOneWidget);
  });

  testWidgets('шаблон — в поле, с подстановкой имени', (t) async {
    await pump(t);
    expect(ProviderScope.containerOf(t.element(find.byType(QuickReplyBar))).read(templatesProvider), hasLength(1));
    await t.tap(find.byIcon(AppIcons.add));
    await t.pumpAndSettle();
    await t.tap(find.text('Вставить шаблон'));
    await t.pumpAndSettle();
    await t.tap(find.text('Принято'));
    await t.pumpAndSettle();
    final field = t.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'Принято, Иван.');
    // Есть текст — круглая кнопка отправляет, а не открывает редактор.
    expect(find.byIcon(AppIcons.send), findsOneWidget);
  });

  // 26.12.2026: письмо с номером карты уходило через «Ответить…» без вопроса,
  // хотя обычное «Отправить» о нём предупреждало.
  testWidgets('Быстрый ответ рабочего ящика: «Защита данных» спрашивает', (t) async {
    await db.into(db.accounts).insertOnConflictUpdate(AccountsCompanion.insert(
        id: 'a1', type: 1, email: 'me@corp.example', displayName: 'Иван', username: 'me', createdAt: DateTime(2026)));
    await pump(t);
    await t.enterText(find.byType(TextField), 'Карта: 4111 1111 1111 1111');
    await t.pumpAndSettle();
    await t.tap(find.byIcon(AppIcons.send).first);
    await t.pumpAndSettle();
    expect(find.textContaining('номер банковской карты'), findsOneWidget);
    // Передумал — текст на месте, письмо не ушло.
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(find.text('Карта: 4111 1111 1111 1111'), findsOneWidget);
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  // 01.01.2027 (ревью, «Взгляд пользователя»): видно, что ответ уходит наружу
  // и от чьего имени.
  group('кому и от чьего имени', () {
    EmailModel letter(String from, {List<String> to = const ['me@corp.example']}) => EmailModel(
          id: 'INBOX:1',
          accountId: 'a1',
          folderId: 'INBOX',
          from: EmailAddress(email: from, displayName: 'Анна'),
          to: [for (final x in to) EmailAddress(email: x)],
          subject: 'Отчёт',
          receivedAt: DateTime(2026, 11, 8),
        );

    Future<void> exchange({String? shared}) => db.into(db.accounts).insertOnConflictUpdate(AccountsCompanion.insert(
        id: 'a1',
        type: 1,
        email: shared ?? 'me@corp.example',
        displayName: 'Иван',
        username: 'me',
        sharedMailboxEmail: Value(shared),
        createdAt: DateTime(2026)));

    testWidgets('адрес вне организации — строка, пока отвечают', (t) async {
      await exchange();
      await pump(t, email: letter('anna@other.example'));
      expect(find.textContaining('за пределы организации'), findsNothing, reason: 'письмо только читают');
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      expect(find.text('Ответ уйдёт за пределы организации: anna@other.example'), findsOneWidget);
    });

    testWidgets('коллега — строки нет', (t) async {
      await exchange();
      await pump(t, email: letter('anna@corp.example'));
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      expect(find.textContaining('за пределы организации'), findsNothing);
    });

    testWidgets('личный ящик — строки нет: там все адреса чужие', (t) async {
      await pump(t, email: letter('anna@other.example'));
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      expect(find.textContaining('за пределы организации'), findsNothing);
    });

    testWidgets('проверка получателей выключена — строки нет', (t) async {
      await exchange();
      await pump(t, email: letter('anna@other.example'));
      final c = ProviderScope.containerOf(t.element(find.byType(QuickReplyBar)));
      await c.read(featureFlagsProvider.notifier).setConfirmRecipients(false);
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      expect(find.textContaining('за пределы организации'), findsNothing);
    });

    testWidgets('общий ящик — от его имени', (t) async {
      await exchange(shared: 'sklad@corp.example');
      await pump(t, email: letter('anna@corp.example'));
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      expect(find.textContaining('от имени общего ящика sklad@corp.example'), findsOneWidget);
    });

    testWidgets('«Ответить всем» под письмом: внешний адрес, которого не было в строке, — вопрос', (t) async {
      await exchange();
      final c = QuickReplyController();
      addTearDown(c.dispose);
      await pump(t, controller: c, email: letter('anna@corp.example', to: ['me@corp.example', 'x@other.example']));
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      expect(find.textContaining('за пределы организации'), findsNothing);
      unawaited(c.send(all: true));
      await t.pumpAndSettle();
      expect(find.text('Проверьте получателей'), findsOneWidget);
      expect(find.textContaining('other.example'), findsWidgets);
      await t.tap(find.text('Отмена'));
      await t.pumpAndSettle();
      expect(find.text('Да'), findsOneWidget);
      expect(await db.select(db.syncQueue).get(), isEmpty);
    });
  });
}

class _Sent implements OfflineSendService {
  String html = '';

  @override
  dynamic noSuchMethod(Invocation i) {
    html = i.namedArguments[#bodyHtml] as String;
    return Future<bool>.value(false);
  }
}

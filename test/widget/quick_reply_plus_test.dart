// «+» в строке быстрого ответа (2.2.0, план 08.11.2026 «из мессенджеров»):
// фото, файл или шаблон. Шаблон — в поле, на место курсора; выбор файлов —
// системный, здесь не проверяется.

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

  Future<void> pump(WidgetTester t, {EmailModel? email, QuickReplyController? controller, OfflineSendService? sent}) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        if (sent != null) offlineSendProvider.overrideWithValue(sent),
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
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: ValueListenableBuilder(valueListenable: shown, builder: (_, on, _) => on ? QuickReplyBar(email: email ?? _email, controller: controller) : const SizedBox()))),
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
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('quick_reply_send'))).onPressed, isNotNull);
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

    testWidgets('«Всем» с внешним адресом — виден до отправки', (t) async {
      await exchange();
      await pump(t, email: letter('anna@corp.example', to: ['me@corp.example', 'x@other.example']));
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      expect(find.textContaining('за пределы организации'), findsNothing);
      await who(t, 'Всем · 2');
      expect(find.text('Ответ уйдёт за пределы организации: x@other.example'), findsOneWidget);
      expect(await db.select(db.syncQueue).get(), isEmpty);
    });
  });

  // 01.01.2027 (ревью, UI-03): выбор адресатов отдельно от отправки.
  group('кому и «Отправить»', () {
    final letter = _email.copyWith(
      to: const [EmailAddress(email: 'me@corp.example'), EmailAddress(email: 'boris@corp.example', displayName: 'Борис')],
      cc: const [EmailAddress(email: 'vera@corp.example', displayName: 'Вера')],
      replyTo: const [EmailAddress(email: 'desk@corp.example', displayName: 'Приёмная')],
    );

    Future<void> send(WidgetTester t) async {
      await t.tap(find.byKey(const ValueKey('quick_reply_send')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await t.pump(const Duration(milliseconds: 300));
    }

    testWidgets('выбор меняет только адресатов; отправка — одна, выбранным', (t) async {
      final c = QuickReplyController();
      addTearDown(c.dispose);
      final sent = _Sent();
      await pump(t, controller: c, email: letter, sent: sent);
      expect(find.byKey(const ValueKey('quick_reply_send')), findsNothing, reason: 'письмо только читают');
      expect(c.active, isFalse);
      await t.enterText(find.byType(TextField), 'Согласовано. Спасибо!');
      await t.pumpAndSettle();
      expect(c.active, isTrue);
      expect(find.text('desk@corp.example'), findsOneWidget, reason: 'настоящий адрес ответа');
      await t.tap(find.byKey(const ValueKey('quick_reply_who')));
      await t.pumpAndSettle();
      expect(find.textContaining('Борис · boris@corp.example'), findsOneWidget);
      expect(find.textContaining('Вера · vera@corp.example'), findsOneWidget);
      await t.tap(find.text('Всем · 3'));
      await t.pumpAndSettle();
      await who(t, 'Приёмная');
      await who(t, 'Всем · 3');
      expect(sent.calls, isEmpty);
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, 'Согласовано. Спасибо!');
      await send(t);
      expect(sent.calls, hasLength(1));
      expect([for (final a in sent.calls.single[#to] as List<EmailAddress>) a.email], ['desk@corp.example', 'boris@corp.example']);
      expect([for (final a in sent.calls.single[#cc] as List<EmailAddress>) a.email], ['vera@corp.example']);
      expect(sent.calls.single[#window], const Duration(seconds: 5), reason: 'есть «Отменить отправку»');
      expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      expect(c.active, isFalse);
    });

    testWidgets('отвечать больше некому — второго варианта нет', (t) async {
      await pump(t);
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('quick_reply_who')));
      await t.pumpAndSettle();
      expect(find.text('Кому ответить'), findsOneWidget);
      expect(find.textContaining('Всем'), findsNothing);
    });

    testWidgets('письмо закрыли и открыли — текст и «Всем» на месте', (t) async {
      await pump(t, email: letter);
      await t.enterText(find.byType(TextField), 'Недописанный');
      await t.pumpAndSettle();
      await who(t, 'Всем · 3');
      shown.value = false;
      await t.pumpAndSettle();
      expect(find.byType(QuickReplyBar), findsNothing);
      shown.value = true;
      await t.pumpAndSettle();
      expect(find.text('Недописанный'), findsOneWidget);
      expect(find.text('Всем · 3'), findsOneWidget);
    });

    testWidgets('поле опустело и фокус ушёл — обычный вид, ничего не отправлено', (t) async {
      final sent = _Sent();
      await pump(t, email: letter, sent: sent);
      await t.enterText(find.byType(TextField), 'Да');
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Очистить'));
      FocusManager.instance.primaryFocus?.unfocus();
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('quick_reply_who')), findsNothing);
      expect(sent.calls, isEmpty);
    });
  });
}

/// Сменить адресатов выбором над полем.
Future<void> who(WidgetTester t, String label) async {
  await t.tap(find.byKey(const ValueKey('quick_reply_who')));
  await t.pumpAndSettle();
  await t.tap(find.text(label).last);
  await t.pumpAndSettle();
}

final shown = ValueNotifier(true);

class _Sent implements OfflineSendService {
  String html = '';
  final calls = <Map<Symbol, dynamic>>[];

  @override
  dynamic noSuchMethod(Invocation i) {
    html = i.namedArguments[#bodyHtml] as String;
    calls.add(i.namedArguments);
    return i.memberName == #scheduleUndoSend ? Future<String>.value('undosend_1') : Future<bool>.value(false);
  }
}

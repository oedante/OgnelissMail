// Шаблоны в письме (28.12.2026, замечание владельца: два похожих списка, а
// вставленный текст вставал перед приветствием и слипался с ним): один список,
// текст — под приветствием и над подписью, поля — по получателю письма.
import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/features/settings/screens/templates_settings_screen.dart';
import 'package:ogneliss/features/settings/widgets/mail_tag_chips.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/services/mail/reply_drafts.dart';

import '../support/menu_harness.dart' show prefsOf, seed, settle;

final _ru = AppLocalizations(const Locale('ru'));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;

  Future<void> open(WidgetTester t, Widget home, {String own = ''}) async {
    FlutterSecureStorage.setMockInitialValues({});
    db = await seed(accounts: 1);
    await db.update(db.accounts).write(const AccountsCompanion(type: Value(7)));
    await db.into(db.signatures).insert(SignaturesCompanion.insert(
        id: 's1', name: 'Рабочая', htmlContent: '<div>С уважением,<br>Лесной Иван</div>',
        plainContent: 'С уважением,\nЛесной Иван',
        accountId: const Value('a1'), isDefault: const Value(true)));
    t.view.physicalSize = const Size(400, 900) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final prefs = await prefsOf({'s_locale': 'ru'});
    if (own.isNotEmpty) await prefs.setString('reply_templates_v1', own);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        certPinningProvider.overrideWithValue(CertificatePinningService(prefs)),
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
        home: home,
      ),
    ));
    await settle(t, 10);
  }

  Future<void> close(WidgetTester t) async {
    debugDisableShadows = true;
    await t.pumpWidget(const SizedBox());
    WorkScheduler.instance.releaseHold();
    await t.pump(const Duration(minutes: 2));
    await t.runAsync(db.close);
  }

  TextEditingController body(WidgetTester t) => t
      .widgetList<TextField>(find.byType(TextField))
      .firstWhere((f) => f.decoration?.hintText == _ru.tr('messageBodyHint'))
      .controller!;

  Future<void> pick(WidgetTester t, String label) async {
    await t.tap(find.byTooltip(_ru.tr('templates')));
    await settle(t, 6);
    await t.scrollUntilVisible(find.text(label), 100, scrollable: find.byType(Scrollable).last);
    await t.tap(find.text(label).last);
    await settle(t, 6);
  }

  testWidgets('новое письмо: под приветствием и над подписью; ответов в списке нет', (t) async {
    await open(t, const ComposeScreen(accountId: 'a1'));
    expect(find.byIcon(AppIcons.quickreply), findsNothing, reason: 'второй кнопки с фразами нет');
    final before = body(t).text;
    expect(before, contains('С уважением,\nЛесной Иван'));
    final hello = before.split('\n').first;
    expect(hello, startsWith('Добр'));
    // Курсор — в самом начале, перед приветствием.
    body(t).selection = const TextSelection.collapsed(offset: 0);
    await t.tap(find.byTooltip(_ru.tr('templates')));
    await settle(t, 6);
    expect(find.text(_ru.tr('templateApproved')), findsNothing);
    await t.tap(find.text(_ru.tr('tmplNoteT')));
    await settle(t, 6);
    final text = _ru.tr('tmplNoteB');
    expect(body(t).text.replaceAll(RegExp(r'\n+'), '\n'), '$hello\n$text\nС уважением,\nЛесной Иван');
    // Ещё один — рядом, через пробел.
    await pick(t, _ru.tr('tmplFyiT'));
    expect(body(t).text, contains('$text ${_ru.tr('tmplFyiB')}'));
    await close(t);
  });

  testWidgets('курсор в подписи — текст всё равно над ней', (t) async {
    await open(t, const ComposeScreen(accountId: 'a1'));
    body(t).selection = TextSelection.collapsed(offset: body(t).text.length);
    await pick(t, _ru.tr('tmplNoteT'));
    expect(body(t).text.trimRight(), endsWith('Лесной Иван'));
    body(t).selection = TextSelection.collapsed(offset: body(t).text.length);
    await pick(t, _ru.tr('tmplFyiT'));
    expect(body(t).text, contains('${_ru.tr('tmplNoteB')}\n${_ru.tr('tmplFyiB')}\n'));
    expect(body(t).text.trimRight(), endsWith('Лесной Иван'));
    await close(t);
  });

  testWidgets('ответ: ответы первыми; приветствие шаблона — по получателю, подпись одна', (t) async {
    await open(t, const ComposeScreen(accountId: 'a1', replyToId: 'e0-0'),
        own: '[{"title":"Отчёт","body":"Здравствуйте, {имя_адресата}!\\n\\nОтчёт для {имя_адресата} готов.\\n\\nС уважением,\\n{имя}"}]');
    expect(body(t).text, contains('Анна'));
    await t.tap(find.byTooltip(_ru.tr('templates')));
    await settle(t, 6);
    expect(find.text(_ru.tr('templateApproved')), findsOneWidget);
    expect(t.getTopLeft(find.text(_ru.tr('templateApproved'))).dy,
        greaterThan(t.getTopLeft(find.text('Отчёт')).dy));
    await t.tap(find.text('Отчёт'));
    await settle(t, 6);
    final text = body(t).text;
    expect(text, startsWith('Здравствуйте, Анна!\n'));
    expect(text, contains('Отчёт для Анна готов.'));
    expect('С уважением'.allMatches(text.split('Лесной Иван').first).length, 1);
    expect('Здравствуйте'.allMatches(text).length, 1);
    // Закрыли начатый ответ — в ленте «Черновик: …», без приветствия и подписи.
    final page = t.element(find.byType(ComposeScreen));
    final c = ProviderScope.containerOf(page);
    unawaited(Navigator.of(page).pushReplacement(MaterialPageRoute<void>(builder: (_) => const SizedBox())));
    await settle(t, 10);
    expect(t.takeException(), isNull);
    expect(c.read(replyDraftsProvider).values.single.text, contains('Отчёт для Анна готов.'));
    expect(c.read(replyDraftsProvider).values.single.text, isNot(contains('уважением')));
    await close(t);
  });

  testWidgets('настройки: ответы — фразой, в редакторе — кнопки полей', (t) async {
    await open(t, const TemplatesSettingsScreen());
    expect(find.text(_ru.tr('tmplFyiT')), findsOneWidget);
    await t.tap(find.text(_ru.tr('tmplFyiT')));
    await settle(t, 6);
    expect(find.byType(MailTagChips), findsOneWidget);
    await t.ensureVisible(find.text(_ru.tr('tagToAddress')));
    await t.tap(find.text(_ru.tr('tagToAddress')));
    await settle(t, 4);
    expect(find.textContaining('{обращение}'), findsOneWidget);
    await close(t);
  });
}

// «Завтра надо…» в письме — строка «Задача / Встреча» над нижней панелью,
// шторка, метка под темой и очередь отправки (01.01.2027, letter_plan.dart).
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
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
import 'package:ogneliss/features/compose/widgets/letter_plan_sheet.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/services/mail/letter_plan.dart';

import '../support/menu_harness.dart' show prefsOf, seed, settle;

final _shot = GlobalKey();

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;

  /// Снимок экрана — только по просьбе (SHOTS=папка).
  Future<void> shot(WidgetTester t, String name) async {
    final dir = Platform.environment['SHOTS'];
    if (dir == null) return;
    await t.runAsync(() async {
      final b = _shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await b.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      File('$dir/$name.png').writeAsBytesSync(png!.buffer.asUint8List());
    });
  }

  Future<void> open(WidgetTester t, {Map<String, Object> prefs = const {}, String lang = 'ru', double text = 1}) async {
    FlutterSecureStorage.setMockInitialValues({});
    db = await seed(accounts: 1);
    t.view.physicalSize = const Size(393, 852) * 2;
    t.view.devicePixelRatio = 2;
    t.platformDispatcher.textScaleFactorTestValue = text;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final nav = GlobalKey<NavigatorState>();
    final p = await prefsOf({'s_locale': lang, ...prefs});
    await t.pumpWidget(RepaintBoundary(
      key: _shot,
      child: ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(p),
          databaseProvider.overrideWithValue(db),
          certPinningProvider.overrideWithValue(CertificatePinningService(p)),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.lightTheme(1.0),
          locale: Locale(lang),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          navigatorKey: nav,
          home: const Scaffold(),
        ),
      ),
    ));
    await settle(t, 3);
    nav.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const ComposeScreen(accountId: 'a1', to: 'anna@corp.example')));
    await settle(t, 10);
    await t.enterText(find.byWidgetPredicate((w) => w is TextField && w.style == Theme.of(t.element(find.byType(ComposeScreen))).textTheme.titleMedium), 'Смета на ремонт');
    await settle(t, 2);
  }

  Finder body() => find.byWidgetPredicate((w) => w is TextField && w.minLines == 10);

  Future<void> write(WidgetTester t, String text) async {
    await t.enterText(body(), text);
    await t.pump(const Duration(milliseconds: 800));
    await settle(t, 3);
  }

  Future<void> close(WidgetTester t) async {
    debugDisableShadows = true;
    await t.pumpWidget(const SizedBox());
    WorkScheduler.instance.releaseHold();
    await t.pump(const Duration(minutes: 2));
    await t.runAsync(db.close);
  }

  final strip = find.byKey(const ValueKey('plan_strip'));
  final chip = find.byKey(const ValueKey('compose_plan'));

  testWidgets('дата в тексте — предложение; задача прикрепляется и уходит с письмом', (t) async {
    await open(t);
    expect(strip, findsNothing);
    await write(t, 'Анна, добрый день!\nНаправляю смету.');
    expect(strip, findsNothing);
    await write(t, 'Анна, добрый день!\nЗавтра надо согласовать смету.');
    expect(strip, findsOneWidget);
    expect(find.descendant(of: strip, matching: find.text('Завтра')), findsOneWidget);
    await shot(t, 'plan_strip');

    await t.tap(find.byKey(const ValueKey('plan_task')));
    await settle(t, 8);
    expect(find.text('Согласовать смету'), findsOneWidget);
    await shot(t, 'plan_sheet');
    await t.tap(find.byKey(const ValueKey('plan_save')));
    await settle(t, 8);
    expect(strip, findsNothing);
    expect(chip, findsOneWidget);
    expect(find.text('Задача · Завтра · с получателями'), findsOneWidget);
    await shot(t, 'plan_chip');

    // Правка текста второй раз не предлагает.
    await write(t, 'Анна, добрый день!\nЗавтра надо согласовать смету и акт.');
    expect(strip, findsNothing);
    await close(t);
  });

  testWidgets('встреча — с темой письма; «Убрать» и крестик больше не предлагают', (t) async {
    await open(t);
    await write(t, 'Давайте созвонимся завтра в 15:00.');
    expect(find.descendant(of: strip, matching: find.text('Завтра, 15:00')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('plan_event')));
    await settle(t, 8);
    expect(find.descendant(of: find.byType(BottomSheet), matching: find.text('Смета на ремонт')), findsOneWidget);
    expect(find.text('Завтра, 15:00–16:00'), findsOneWidget);
    expect(find.text('Пригласить получателей'), findsOneWidget);
    await shot(t, 'plan_sheet_event');
    await t.tap(find.byKey(const ValueKey('plan_shared')));
    await settle(t, 2);
    await t.tap(find.byKey(const ValueKey('plan_save')));
    await settle(t, 8);
    expect(find.text('Встреча · Завтра, 15:00–16:00'), findsOneWidget);
    await t.tap(chip);
    await settle(t, 8);
    await t.tap(find.byKey(const ValueKey('plan_remove')));
    await settle(t, 8);
    expect(chip, findsNothing);
    await write(t, 'Давайте созвонимся завтра в 16:00.');
    expect(strip, findsNothing);
    await close(t);
  });

  testWidgets('крестик — в этом письме больше не предлагать; из «⋮» — по-прежнему можно', (t) async {
    await open(t);
    await write(t, 'Завтра надо согласовать смету.');
    await t.tap(find.byKey(const ValueKey('plan_hide')));
    await settle(t, 3);
    expect(strip, findsNothing);
    await write(t, 'Завтра надо согласовать смету. В понедельник — акт.');
    expect(strip, findsNothing);
    await t.tap(find.byTooltip('Ещё').first);
    await settle(t, 6);
    await t.tap(find.text('Задача или встреча').last);
    await settle(t, 8);
    expect(find.byKey(const ValueKey('plan_save')), findsOneWidget);
    expect(find.text('Акт'), findsOneWidget, reason: 'слова — из письма');
    await close(t);
  });

  testWidgets('выключено в настройках — не предлагать', (t) async {
    await open(t, prefs: {'ff_plan_offers': false});
    await write(t, 'Завтра надо согласовать смету.');
    expect(strip, findsNothing);
    await close(t);
  });

  testWidgets('«Отправить» — в «Исходящих» письмо со строкой задачи и задачей при нём', (t) async {
    await open(t);
    await write(t, 'Завтра надо согласовать смету.');
    await t.tap(find.byKey(const ValueKey('plan_task')));
    await settle(t, 8);
    await t.tap(find.byKey(const ValueKey('plan_save')));
    await settle(t, 8);
    await t.tap(find.byIcon(AppIcons.send));
    for (var i = 0; i < 40; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await t.pump(const Duration(milliseconds: 50));
    }
    final rows = (await t.runAsync(() => db.select(db.syncQueue).get()))!;
    final p = jsonDecode(rows.single.payloadJson) as Map<String, dynamic>;
    final plan = LetterPlan.fromJson(p['plan'])!;
    expect(plan.title, 'Согласовать смету');
    expect(plan.people.single.email, 'anna@corp.example');
    expect(plan.taskId, isNotNull);
    expect(p['bodyHtml'], allOf(contains('Поручение:'), contains(plan.taskId!)));
    await close(t);
  });

  // Длинные языки и крупный шрифт: строка и шторка помещаются.
  for (final (lang, text) in [('de', 1.0), ('ru', 1.6), ('fi', 1.3)]) {
    testWidgets('помещается: $lang, шрифт ×$text', (t) async {
      await open(t, lang: lang, text: text);
      await write(t, '12.12.${DateTime.now().year + 1} 15:00 Abstimmung');
      expect(strip, findsOneWidget);
      await shot(t, 'plan_strip_$lang');
      await t.tap(find.byKey(const ValueKey('plan_event')));
      await settle(t, 8);
      await shot(t, 'plan_sheet_$lang');
      expect(t.takeException(), isNull);
      await close(t);
    });
  }

  testWidgets('когда: сегодня, завтра, дата, несколько дней', (t) async {
    final l10n = (await t.runAsync(() => AppLocalizations.load('ru')))!;
    final now = DateTime(2027, 1, 1, 10);
    expect(planWhen(l10n, DateTime(2027, 1, 1, 18), now: now), 'Сегодня, 18:00');
    expect(planWhen(l10n, DateTime(2027, 1, 2), allDay: true, now: now), 'Завтра');
    expect(planWhen(l10n, DateTime(2027, 1, 8, 9), end: DateTime(2027, 1, 8, 10), now: now), endsWith('09:00–10:00'));
  });
}

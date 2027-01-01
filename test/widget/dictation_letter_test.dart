// Диктовка нового письма (28.12.2026, замечания владельца): получатели, тема,
// текст и перевод — шагами в одной полоске; «Деловой стиль» меняет уже
// сказанное; руками поправленное не трогается.
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter/services.dart';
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
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/services/speech/dictation.dart';
import 'package:ogneliss/services/speech/dictation_doc.dart';
import 'package:ogneliss/widgets/common/dictation_strip.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/menu_harness.dart' show prefsOf, seed, settle;

const _channel = MethodChannel('ogneliss/speech');
final _ru = AppLocalizations(const Locale('ru'));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  int? id;

  setUp(() {
    id = null;
    Dictation.debugSupported = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (c) async {
      if (c.method == 'start') id = (c.arguments as Map)['id'] as int;
      return c.method == 'support' ? {'available': true, 'onDevice': true, 'downloadable': false} : null;
    });
  });
  tearDown(() {
    Dictation.debugSupported = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
  });

  Future<void> phrase(WidgetTester t, String text) async {
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name, _channel.codec.encodeMethodCall(MethodCall('phrase', {'id': id, 'text': text})), (_) {});
    await settle(t, 4);
  }

  Widget app(Widget home, SharedPreferences prefs, [AppDatabase? db]) => ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          if (db != null) databaseProvider.overrideWithValue(db),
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
      );

  bool selected(WidgetTester t, DictationStep s) =>
      t.widget<ChoiceChip>(find.byKey(ValueKey('dictation_step_${s.name}'))).selected;

  group('экран письма', () {
    late AppDatabase db;

    Future<void> open(WidgetTester t) async {
      FlutterSecureStorage.setMockInitialValues({});
      db = await seed(accounts: 1);
      await db.update(db.accounts).write(const AccountsCompanion(type: Value(7)));
      for (final (email, name) in const [
        ('vetrov@corp.example', 'Ветров Антон'),
        ('vetrova@corp.example', 'Ветрова Мария'),
        ('orlov.p@corp.example', 'Орлов Пётр'),
        ('orlov.s@corp.example', 'Орлов Семён'),
      ]) {
        await db.into(db.contacts).insert(ContactsCompanion.insert(
            id: email, accountId: const Value('a1'), email: email, displayName: name));
      }
      t.view.physicalSize = const Size(400, 900) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      await t.pumpWidget(app(const ComposeScreen(accountId: 'a1'), await prefsOf(), db));
      await settle(t, 6);
      await t.tap(find.byTooltip(_ru.tr('dictate')));
      await settle(t, 6);
    }

    Future<void> close(WidgetTester t) async {
      debugDisableShadows = true;
      await t.pumpWidget(const SizedBox());
      WorkScheduler.instance.releaseHold();
      await t.pump(const Duration(minutes: 2));
      await t.runAsync(db.close);
    }

    String subject(WidgetTester t) => t
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere((f) => f.decoration?.hintText == _ru.tr('subject'))
        .controller!
        .text;
    String body(WidgetTester t) => t
        .widgetList<TextField>(find.byType(TextField))
        .firstWhere((f) => f.decoration?.hintText == _ru.tr('messageBodyHint'))
        .controller!
        .text;

    testWidgets('получатель → тема → текст', (t) async {
      await open(t);
      expect(selected(t, DictationStep.to), isTrue);
      expect(find.text(_ru.tr('dictationSayTo')), findsOneWidget);
      await phrase(t, 'Ветрову Антону');
      expect(find.textContaining('Ветров Антон'), findsWidgets);
      expect(selected(t, DictationStep.subject), isTrue);
      expect(find.text(_ru.tr('dictationSaySubject')), findsOneWidget);
      await phrase(t, 'договор поставки');
      expect(subject(t), 'Договор поставки');
      expect(selected(t, DictationStep.text), isTrue);
      await phrase(t, 'высылаю договор');
      await phrase(t, 'Когда вы его подпишете');
      await t.tap(find.text(_ru.tr('done')));
      await settle(t, 6);
      expect(body(t), contains('Высылаю договор. Когда вы его подпишете?'));
      expect(body(t), isNot(contains('Ветров')));
      await close(t);
    });

    testWidgets('похожих двое — список; выбрали — дальше тема', (t) async {
      await open(t);
      await phrase(t, 'Орлову');
      expect(selected(t, DictationStep.to), isTrue, reason: 'получателя ещё нет');
      expect(find.textContaining('orlov.p@corp.example'), findsOneWidget);
      expect(find.textContaining('orlov.s@corp.example'), findsOneWidget);
      await t.tap(find.textContaining('orlov.s@corp.example'));
      await settle(t, 6);
      expect(selected(t, DictationStep.subject), isTrue);
      expect(find.textContaining('orlov.p@corp.example'), findsNothing);
      await close(t);
    });

    for (final (spoken, asked) in [('zotov собака partner точка ru', true), ('vetrov собака corp точка example', false)]) {
      testWidgets('адрес по буквам: $spoken — ${asked ? 'виден до отправки' : 'есть в контактах'}', (t) async {
        await open(t);
        await phrase(t, spoken);
        await phrase(t, 'договор');
        await phrase(t, 'Высылаю договор');
        await t.tap(find.byIcon(AppIcons.send));
        await settle(t, 10);
        expect(find.textContaining('продиктован'), asked ? findsOneWidget : findsNothing);
        await close(t);
      });
    }

    testWidgets('тему не назвали — из текста', (t) async {
      await open(t);
      await t.tap(find.byKey(const ValueKey('dictation_step_text')));
      await settle(t);
      await phrase(t, 'Отчёт за декабрь готов');
      expect(subject(t), isEmpty, reason: 'пока диктуют — тему не трогаем');
      await t.tap(find.text(_ru.tr('done')));
      await settle(t, 6);
      expect(subject(t), 'Отчёт за декабрь готов');
      await close(t);
    });
  });

  group('поле', () {
    late TextEditingController c;
    late DictationField field;
    final translated = <(String?, bool)>[];
    var theme = '';

    Future<SharedPreferences> open(WidgetTester t) async {
      translated.clear();
      theme = 'Есть';
      c = TextEditingController();
      field = DictationField(
        place: () => DictationField.text(c).place(),
        insert: (text, cut, live) => DictationField.text(c).insert(text, cut, live),
        letter: DictationLetter(
          hasPeople: () => true,
          hasSubject: () => theme.isNotEmpty,
          people: (names, {required copy}) async => true,
          subject: (text, {required auto}) => theme = text,
          translate: ({to, both = false}) async => translated.add((to, both)),
        ),
      );
      addTearDown(field.dispose);
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await t.pumpWidget(app(
          Scaffold(
              body: Column(children: [
            TextField(controller: c),
            const Spacer(),
            DictationStrip(field: field),
            DictationButton(field: field, enabled: true),
          ])),
          prefs));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip(_ru.tr('dictate')));
      await t.pumpAndSettle();
      return prefs;
    }

    testWidgets('«Деловой стиль» меняет уже сказанное — туда и обратно', (t) async {
      final prefs = await open(t);
      await phrase(t, 'ты отправил договор');
      expect(c.text, 'Ты отправил договор');
      final chip = find.byKey(const ValueKey('dictation_business'));
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(c.text, 'Вы отправили договор');
      expect(prefs.getBool('dictation_business'), isTrue);
      await t.tap(chip);
      await t.pumpAndSettle();
      expect(c.text, 'Ты отправил договор');
    });

    testWidgets('поправили руками — прежнее не трогается', (t) async {
      await open(t);
      await phrase(t, 'смета готова');
      c.value = const TextEditingValue(text: 'Калькуляция!', selection: TextSelection.collapsed(offset: 12));
      await phrase(t, 'можно подписывать');
      expect(c.text, 'Калькуляция! Можно подписывать');
      // Прежнее предложение уже не наше: команда его не удалит.
      await phrase(t, 'удали последнее предложение');
      expect(c.text, 'Калькуляция!');
    });

    testWidgets('«Переведи на английский» — запись закончена, перевод запущен', (t) async {
      await open(t);
      await phrase(t, 'смета готова');
      await phrase(t, 'переведи на английский');
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('dictation_strip')), findsNothing);
      expect(c.text, 'Смета готова.');
      expect(translated, [('en', false)]);
    });

    testWidgets('кнопка «Перевести» — язык спросит экран', (t) async {
      await open(t);
      await phrase(t, 'смета готова');
      await t.tap(find.byKey(const ValueKey('dictation_translate')));
      await t.pumpAndSettle();
      expect(translated, [(null, false)]);
    });

    testWidgets('тему сказали заново — заменяется', (t) async {
      await open(t);
      await t.tap(find.byKey(const ValueKey('dictation_step_subject')));
      await t.pumpAndSettle();
      await phrase(t, 'смета на январь');
      expect(theme, 'Смета на январь');
      expect(c.text, isEmpty);
    });
  });
}

// Диктовка письма (27.12.2026): кнопка с микрофоном в быстром ответе и в новом
// письме. Распознаватель телефона подменён каналом 'ogneliss/speech'.

import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/widgets/quick_reply_bar.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:ogneliss/services/speech/dictation.dart';
import 'package:ogneliss/services/speech/dictation_doc.dart';
import 'package:ogneliss/widgets/common/dictation_strip.dart';
import 'package:ogneliss/widgets/common/inline_notice.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('ogneliss/speech');
final _ru = AppLocalizations(const Locale('ru'));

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
  final calls = <MethodCall>[];
  var support = <String, Object>{};
  final reply = QuickReplyController();

  setUp(() async {
    calls.clear();
    support = {'available': true, 'onDevice': true, 'downloadable': false};
    Dictation.debugSupported = true;
    hideInlineError();
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Иван', username: 'me', createdAt: DateTime(2026)));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (c) async {
      calls.add(c);
      return c.method == 'support' ? support : null;
    });
  });

  tearDown(() async {
    Dictation.debugSupported = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    await db.close();
  });

  Future<void> pump(WidgetTester t, {QuickReplyController? controller}) async {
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
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: QuickReplyBar(email: _email, controller: controller),
          ),
        ),
      ),
    ));
    await t.pumpAndSettle();
  }

  /// Сообщение распознавателя о последней начатой диктовке.
  Future<void> native(WidgetTester t, String method, [Map<String, Object?> extra = const {}]) async {
    final start = calls.lastWhere((c) => c.method == 'start');
    final id = (start.arguments as Map)['id'];
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall(method, {'id': id, ...extra})),
      (_) {},
    );
    await t.pumpAndSettle();
  }

  Future<void> mic(WidgetTester t) async {
    await t.tap(find.byTooltip(_ru.tr('dictate')));
    await t.pumpAndSettle();
  }

  String text(WidgetTester t) => t.widget<TextField>(find.byType(TextField)).controller!.text;
  final strip = find.byKey(const ValueKey('dictation_strip'));

  testWidgets('Фразы встают в поле по порядку, «Готово» забирает недоговорённую', (t) async {
    await pump(t);
    expect(strip, findsNothing);
    await mic(t);
    expect(strip, findsOneWidget);
    expect((calls.last.arguments as Map)['locale'], 'ru-RU');
    expect((calls.last.arguments as Map)['onDevice'], isTrue);

    await native(t, 'partial', {'text': 'смету посмотрел'});
    expect(find.text('смету посмотрел'), findsOneWidget, reason: 'в полоске');
    expect(text(t), 'Смету посмотрел', reason: 'и сразу в письме, не дожидаясь паузы');
    await native(t, 'phrase', {'text': 'смету посмотрел точка'});
    await native(t, 'phrase', {'text': 'Замечаний нет'});
    expect(text(t), 'Смету посмотрел. Замечаний нет', reason: 'предложение ещё не закончено');

    await native(t, 'partial', {'text': 'запятая можно отправлять'});
    await t.tap(find.text(_ru.tr('done')));
    await t.pumpAndSettle();
    expect(text(t), 'Смету посмотрел. Замечаний нет, можно отправлять.', reason: 'закончили — точка сама');
    expect(calls.last.method, 'stop');
    expect(strip, findsNothing);
  });

  testWidgets('Слова встают, пока говорят; уточнение их заменяет, команда в письмо не попадает', (t) async {
    await pump(t);
    await mic(t);
    await native(t, 'partial', {'text': 'акт'});
    expect(text(t), 'Акт');
    await native(t, 'partial', {'text': 'акт готовь'});
    await native(t, 'partial', {'text': 'акт готов отправил вчера'});
    expect(text(t), startsWith('Акт готов'));
    await native(t, 'phrase', {'text': 'Акт готов точка отправил вчера'});
    expect(text(t), 'Акт готов. Отправил вчера');
    for (final said in ['удали', 'удали последнее', 'удали последнее предложение']) {
      await native(t, 'partial', {'text': said});
      expect(text(t), 'Акт готов. Отправил вчера');
    }
    await native(t, 'phrase', {'text': 'удали последнее предложение'});
    expect(text(t), 'Акт готов.');
  });

  testWidgets('Курсор увели посреди фразы: сказанное не теряется и не повторяется', (t) async {
    await pump(t);
    await mic(t);
    await native(t, 'phrase', {'text': 'Акт готов'});
    await native(t, 'partial', {'text': 'счёт отправили'});
    expect(text(t), 'Акт готов. Счёт отправили');
    final c = t.widget<TextField>(find.byType(TextField)).controller!;
    c.selection = const TextSelection.collapsed(offset: 0);
    await native(t, 'partial', {'text': 'счёт отправили вчера'});
    expect(text(t), 'Акт готов. Счёт отправили', reason: 'половину фразы на новое место не пишем');
    await native(t, 'phrase', {'text': 'счёт отправили вчера'});
    expect(text(t).toLowerCase(), contains('вчера'));
    expect('отправили'.allMatches(text(t)), hasLength(1));
  });

  testWidgets('Поле медленное: недоговорённые фразы не копятся', (t) async {
    var got = '';
    var times = 0;
    final d = Dictation();
    final gate = <Completer<void>>[];
    await d.start(
      locale: 'ru-RU',
      onDevice: true,
      onPhrase: (s, _) async => got = s,
      onPartial: (s) async {
        times++;
        got = s;
        final c = Completer<void>();
        gate.add(c);
        await c.future;
      },
      onFailed: (_) {},
    );
    for (final s in ['а', 'аб', 'абв', 'абвг', 'абвгд']) {
      await native(t, 'partial', {'text': s});
    }
    expect(times, 1);
    gate.removeLast().complete();
    await t.pumpAndSettle();
    expect((times, got), (2, 'абвгд'));
    gate.removeLast().complete();
    await native(t, 'phrase', {'text': 'Абвгд'});
    expect((times, got), (2, 'Абвгд'));
    await d.stop();
    d.dispose();
  });

  testWidgets('Связь оборвалась посреди фразы: текст остаётся, человека просят проверить', (t) async {
    await pump(t);
    await mic(t);
    await native(t, 'phrase', {'text': 'Акт готов'});
    await native(t, 'partial', {'text': 'Счёт отправили вчера'});
    await native(t, 'failed', {'reason': 'network'});
    expect(text(t), 'Акт готов. Счёт отправили вчера.');
    expect(appNotice.value!.text, _ru.tr('dictationUnsure').replaceAll('{text}', 'Счёт отправили вчера'));
    hideInlineError();
  });

  testWidgets('«Деловой стиль»: правки видны и возвращаются — во время записи и после', (t) async {
    await prefs.setBool('dictation_business', true);
    await pump(t);
    await mic(t);
    await native(t, 'phrase', {'text': 'Это наш косяк'});
    expect(text(t).toLowerCase(), isNot(contains('косяк')));
    final chip = find.byKey(const ValueKey('dictation_edits'));
    await t.tap(chip);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('косяк'));
    await t.pumpAndSettle();
    expect(text(t), contains('косяк'));
    expect(chip, findsNothing);

    await native(t, 'phrase', {'text': 'Там тоже наш косяк'});
    await t.tap(find.text(_ru.tr('done')));
    await t.pumpAndSettle();
    expect('косяк'.allMatches(text(t)), hasLength(1));
    expect(appNotice.value!.actionLabel, _ru.tr('dictationAsSaid'));
    appNotice.value!.onAction!();
    await t.pumpAndSettle();
    expect('косяк'.allMatches(text(t)), hasLength(2));
    hideInlineError();
  });

  testWidgets('Письмо закрыли — строки о правках больше нет', (t) async {
    await prefs.setBool('dictation_business', true);
    await pump(t);
    await mic(t);
    await native(t, 'phrase', {'text': 'Это наш косяк'});
    await t.tap(find.text(_ru.tr('done')));
    await t.pumpAndSettle();
    expect(appNotice.value, isNotNull);
    await t.pumpWidget(const SizedBox());
    await t.pumpAndSettle();
    expect(appNotice.value, isNull);
  });

  testWidgets('Поле не приняло текст — «Вставить снова»', (t) async {
    var broken = true;
    var got = '';
    final field = DictationField(
      place: () async => DictationPlace(before: got),
      insert: (text, cut, _) async {
        if (broken) throw StateError('редактор не отвечает');
        got = got.substring(0, got.length - cut.length) + text;
        return true;
      },
    );
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(body: DictationButton(field: field)),
      ),
    ));
    await t.pumpAndSettle();
    await mic(t);
    await native(t, 'phrase', {'text': 'Акт готов'});
    expect(got, isEmpty);
    expect(appNotice.value!.text, _ru.tr('dictationNotInserted'));
    final again = appNotice.value!.onAction!;
    broken = false;
    again();
    await t.pumpAndSettle();
    expect(got, 'Акт готов');
    await native(t, 'phrase', {'text': 'Счёт отправили'});
    expect(got, 'Акт готов. Счёт отправили', reason: 'без повторов');
    await t.pumpWidget(const SizedBox());
    field.dispose();
    hideInlineError();
  });

  testWidgets('«Деловой стиль» выключен, пока не включили; посреди записи — туда и обратно', (t) async {
    await pump(t);
    await mic(t);
    await native(t, 'phrase', {'text': 'ты отправил договор вопросительный знак'});
    expect(text(t), 'Ты отправил договор?', reason: 'сказанное само не меняется');
    final chip = find.byKey(const ValueKey('dictation_business'));
    await t.tap(chip);
    await t.pumpAndSettle();
    expect(strip, findsOneWidget, reason: 'запись не прерывается');
    expect(text(t), 'Вы отправили договор?');
    expect(prefs.getBool('dictation_business'), isTrue);
    await t.tap(chip);
    await t.pumpAndSettle();
    await native(t, 'phrase', {'text': 'ты молодец'});
    expect(text(t), 'Ты отправил договор? Ты молодец');
    expect(prefs.getBool('dictation_business'), isFalse);
  });

  testWidgets('В быстром ответе шагов письма нет', (t) async {
    await pump(t);
    await mic(t);
    expect(find.byKey(const ValueKey('dictation_step_to')), findsNothing);
    expect(find.byKey(const ValueKey('dictation_translate')), findsNothing);
  });

  testWidgets('«Скачать язык» — один раз: дальше в вопросе его нет', (t) async {
    support = {'available': true, 'onDevice': false, 'downloadable': true};
    await pump(t);
    await mic(t);
    await t.tap(find.text(_ru.tr('dictationDownload')));
    await t.pumpAndSettle();
    expect(calls.any((c) => c.method == 'download'), isTrue);
    await mic(t);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(_ru.tr('dictationDownload')), findsNothing);
  });

  testWidgets('Телефон сам не умеет — сначала согласие, и только один раз', (t) async {
    support = {'available': true, 'onDevice': false, 'downloadable': false};
    await pump(t);
    await mic(t);
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text(_ru.cancel));
    await t.pumpAndSettle();
    expect(calls.where((c) => c.method == 'start'), isEmpty, reason: 'без согласия звук не уходит');

    await mic(t);
    await t.tap(find.text(_ru.tr('permAllow')));
    await t.pumpAndSettle();
    expect((calls.last.arguments as Map)['onDevice'], isFalse);
    expect(prefs.getStringList('dictation_cloud_accounts'), ['a1|']);

    await mic(t); // выключить
    await mic(t); // снова включить
    expect(find.byType(AlertDialog), findsNothing);
    expect(strip, findsOneWidget);
    await mic(t);
  });

  testWidgets('Согласие — для ящика и службы; прежнее, общее, действует для Google', (t) async {
    support = {'available': true, 'onDevice': false, 'downloadable': false, 'service': 'Google'};
    await prefs.setBool('dictation_cloud_ok', true);
    await pump(t);
    await mic(t);
    expect(strip, findsOneWidget, reason: 'раньше уже разрешили');
    await mic(t);

    // В телефоне выбрали другую службу — ей ещё не разрешали.
    support = {...support, 'service': 'Другая служба'};
    await mic(t);
    expect(find.textContaining('Другая служба'), findsWidgets);
    await t.tap(find.text(_ru.cancel));
    await t.pumpAndSettle();

    // Согласие другого ящика — не для этого.
    final c = ProviderScope.containerOf(t.element(find.byType(QuickReplyBar)));
    await c.read(dictationCloudProvider.notifier).save(['a2|Google']);
    support = {...support, 'service': 'Google'};
    await mic(t);
    expect(find.byType(AlertDialog), findsOneWidget);
    await t.tap(find.text(_ru.tr('permAllow')));
    await t.pumpAndSettle();
    expect(prefs.getStringList('dictation_cloud_accounts'), ['a2|Google', 'a1|Google']);
    await mic(t);
  });

  testWidgets('Организация: только на телефоне — звук не уходит, язык можно скачать; выключено — не начинается', (t) async {
    support = {'available': true, 'onDevice': false, 'downloadable': true, 'service': 'Google'};
    await prefs.setStringList('dictation_cloud_accounts', ['a1|Google']);
    await prefs.setString(ManagedPolicy.prefKey, '{"block_external_services":true}');
    addTearDown(() => ManagedPolicy.current = ManagedPolicy.none);
    await pump(t);
    await mic(t);
    expect(find.text(_ru.tr('dictationDeviceOnly')), findsOneWidget);
    expect(find.text(_ru.tr('permAllow')), findsNothing);
    await t.tap(find.text(_ru.tr('dictationDownload')));
    await t.pumpAndSettle();
    expect(calls.any((c) => c.method == 'start'), isFalse);

    support = {...support, 'onDevice': true};
    await mic(t);
    expect((calls.last.arguments as Map)['onDevice'], isTrue);
    await mic(t);
  });

  testWidgets('Сбой: сказанное остаётся, сообщение — одно', (t) async {
    await pump(t);
    await mic(t);
    await native(t, 'partial', {'text': 'добрый день'});
    await native(t, 'failed', {'reason': 'network', 'code': 2});
    expect(text(t), 'Добрый день!');
    expect(strip, findsNothing);
    expect(appNotice.value?.text, _ru.tr('dictationUnsure').replaceAll('{text}', 'добрый день'));
    hideInlineError();
  });

  testWidgets('Язык не поддерживается — диктовка не начинается', (t) async {
    support = {'available': false, 'onDevice': false, 'downloadable': false};
    await pump(t);
    await mic(t);
    expect(strip, findsNothing);
    expect(appNotice.value?.text, contains('Русский'));
    hideInlineError();
  });

  testWidgets('Полный редактор забирает текст вместе с последней фразой', (t) async {
    await pump(t, controller: reply);
    await mic(t);
    await native(t, 'phrase', {'text': 'добрый день точка'});
    await native(t, 'partial', {'text': 'отчёт готов'});
    expect(reply.take(), 'Добрый день. Отчёт готов.');
    await t.pumpAndSettle();
    expect(text(t), isEmpty);
    expect(calls.last.method, 'stop');
  });

  testWidgets('Свернули приложение — микрофон выключен', (t) async {
    await pump(t);
    await mic(t);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await t.pump();
    expect(calls.last.method, 'stop');
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(strip, findsNothing);
  });

  testWidgets('Язык диктовки выбирается в полоске', (t) async {
    await pump(t);
    await mic(t);
    await t.tap(find.text('RU'));
    await t.pumpAndSettle();
    await t.tap(find.text('English').last);
    await t.pumpAndSettle();
    expect((calls.last.arguments as Map)['locale'], startsWith('en-'));
    expect(prefs.getString('dictation_lang'), startsWith('en-'));
    await mic(t);
  });

  testWidgets('На компьютере кнопки нет', (t) async {
    Dictation.debugSupported = false;
    await pump(t);
    expect(find.byIcon(AppIcons.mic), findsNothing);
  });
}

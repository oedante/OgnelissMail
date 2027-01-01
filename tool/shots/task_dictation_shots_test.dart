// ignore_for_file: invalid_use_of_visible_for_testing_member

// Снимки голосового ввода в задачах (01.01.2027). Запуск:
//   flutter test --no-pub tool/shots/task_dictation_shots_test.dart --update-goldens

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/tasks/screens/tasks_screen.dart';
import 'package:ogneliss/features/tasks/widgets/quick_task_sheet.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/speech/dictation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('ogneliss/speech');

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  final calls = <MethodCall>[];

  setUp(() async {
    calls.clear();
    Dictation.debugSupported = true;
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Иван', username: 'me', createdAt: DateTime(2026)));
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (c) async {
      calls.add(c);
      return c.method == 'support' ? {'available': true, 'onDevice': true, 'downloadable': false} : null;
    });
  });

  tearDown(() async {
    Dictation.debugSupported = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(_channel, null);
    await db.close();
  });

  Future<void> pump(WidgetTester t, Widget child, {double width = 360, double scale = 1, String lang = 'ru', bool dark = false}) async {
    t.view.physicalSize = Size(width, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: dark ? AppTheme.darkTheme(1.0) : AppTheme.lightTheme(1.0),
        builder: (c, w) => MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: w!),
        locale: Locale(lang),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: child,
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> native(WidgetTester t, String method, String text) async {
    final id = (calls.lastWhere((c) => c.method == 'start').arguments as Map)['id'];
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        _channel.name, _channel.codec.encodeMethodCall(MethodCall(method, {'id': id, 'text': text})), (_) {});
    await t.pumpAndSettle();
  }

  Future<void> mic(WidgetTester t, String lang) async {
    final b = find.byTooltip(AppLocalizations(Locale(lang)).tr('dictate')).first;
    await t.ensureVisible(b);
    await t.pumpAndSettle();
    await t.tap(b);
    await t.pumpAndSettle();
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 15));
  }

  for (final (tag, width, scale, lang, dark) in const [
    ('360', 360.0, 1.0, 'ru', false),
    ('411_dark', 411.0, 1.0, 'ru', true),
    ('320_x16', 320.0, 1.6, 'ru', false),
    ('411_ar', 411.0, 1.0, 'ar', false),
  ]) {
    for (final (name, page) in <(String, Widget Function())>[
      ('list', () => const TasksScreen()),
      ('quick', () => Scaffold(body: Align(alignment: Alignment.bottomCenter, child: QuickTaskPanel(onNext: (_) {})))),
      ('editor', () => const Scaffold(body: TaskEditor(accountId: 'a1'))),
    ]) {
      testWidgets('$name $tag', (t) async {
        await pump(t, page(), width: width, scale: scale, lang: lang, dark: dark);
        await mic(t, lang);
        await native(t, 'phrase', 'Позвонить Анне завтра в пятнадцать тридцать');
        if (tag != '360') await native(t, 'partial', 'это важно');
        await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/task_say_${name}_$tag.png'));
        expect(t.takeException(), isNull);
        await close(t);
      });
    }
  }
}

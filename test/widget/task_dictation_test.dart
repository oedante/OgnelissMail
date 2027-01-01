// Голосовой ввод в задачах (01.01.2027, просьба владельца): задача одной
// фразой и карточка задачи. Распознаватель телефона подменён каналом.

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
import 'package:ogneliss/features/tasks/task_quick_parser.dart';
import 'package:ogneliss/features/tasks/widgets/quick_task_sheet.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/speech/dictation.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MethodChannel('ogneliss/speech');
final _ru = AppLocalizations(const Locale('ru'));

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  final calls = <MethodCall>[];
  final strip = find.byKey(const ValueKey('dictation_strip'));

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

  Future<void> pump(WidgetTester t, Widget child, {double width = 360}) async {
    t.view.physicalSize = Size(width, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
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

  Future<void> mic(WidgetTester t, {int at = 0}) async {
    final b = find.byTooltip(_ru.tr('dictate')).at(at);
    await t.ensureVisible(b);
    await t.pumpAndSettle();
    await t.tap(b);
    await t.pumpAndSettle();
  }

  Future<void> close(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 15));
  }

  testWidgets('Одной фразой: сказанное — в строке и в предпросмотре, «Далее» забирает недоговорённое', (t) async {
    ParsedTask? got;
    await pump(t, Scaffold(body: QuickTaskPanel(onNext: (d) => got = d)));
    await mic(t);
    expect(strip, findsOneWidget);
    expect(find.byKey(const ValueKey('dictation_business')), findsNothing, reason: 'стиль письма — не для задачи');
    await native(t, 'phrase', 'позвонить Анне');
    expect(find.byKey(const ValueKey('quickTaskPreview')), findsOneWidget);
    await native(t, 'partial', 'Завтра в пятнадцать тридцать');
    await t.tap(find.text(_ru.tr('next')));
    await t.pumpAndSettle();
    final day = DateTime.now();
    expect(got!.title, 'Позвонить Анне');
    expect(got!.due, DateTime(day.year, day.month, day.day + 1, 15, 30));
    expect(calls.last.method, 'stop', reason: 'микрофон выключен');
    await close(t);
  });

  testWidgets('Новая задача: срок из названия — в своих полях; выбранный человеком не меняется', (t) async {
    await pump(t, const Scaffold(body: TaskEditor(accountId: 'a1')));
    await mic(t);
    await native(t, 'phrase', 'Сдать отчёт завтра в десять утра это важно');
    await t.tap(find.text(_ru.tr('done')));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Сдать отчёт'), findsOneWidget);
    expect(find.textContaining(_ru.tr('tomorrow')), findsWidgets);

    await mic(t);
    await native(t, 'phrase', 'послезавтра');
    await t.tap(find.text(_ru.tr('done')));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Сдать отчёт послезавтра'), findsOneWidget);
    await close(t);
  });

  testWidgets('Заметки — обычным текстом, с точками', (t) async {
    await pump(t, const Scaffold(body: TaskEditor(accountId: 'a1')));
    await t.scrollUntilVisible(find.text(_ru.tr('taskNotesHint')), 200,
        scrollable: find.byType(Scrollable).first);
    final notes = find.ancestor(of: find.text(_ru.tr('taskNotesHint')), matching: find.byType(TextField));
    await t.tap(find.descendant(of: notes, matching: find.byTooltip(_ru.tr('dictate'))));
    await t.pumpAndSettle();
    await native(t, 'phrase', 'смету посмотрел точка замечаний нет');
    await t.tap(find.text(_ru.tr('done')));
    await t.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Смету посмотрел. Замечаний нет.'), findsOneWidget);
    await close(t);
  });

  testWidgets('Строка «Добавить» на экране задач: кнопка добавляет сказанное', (t) async {
    await pump(t, const TasksScreen());
    await mic(t);
    await native(t, 'phrase', 'оплатить счёт завтра в двенадцать ноль ноль');
    expect(t.takeException(), isNull);
    await t.tap(find.byTooltip(_ru.tr('add')));
    await t.pumpAndSettle();
    final rows = await t.runAsync(() => db.select(db.tasks).get());
    expect(rows!.single.title, 'Оплатить счёт');
    expect(rows.single.dueDate!.toLocal().hour, 12);
    expect(strip, findsNothing);
    await close(t);
  });

  testWidgets('На компьютере микрофона нет', (t) async {
    Dictation.debugSupported = false;
    await pump(t, Scaffold(body: QuickTaskPanel(onNext: (_) {})));
    expect(find.byTooltip(_ru.tr('dictate')), findsNothing);
    await close(t);
  });
}

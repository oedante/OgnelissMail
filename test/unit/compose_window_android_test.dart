// Письмо в отдельном окне на Android (2.7.18, ComposeActivity.kt): канал
// окна, с чем окно запускается, свёрнутые окна в главном движке, отметка
// «правится» после закрытия окна, PIN-код между окном и списком.

import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/compose_window.dart';
import 'package:ogneliss/features/compose/minimized_compose.dart';
import 'package:ogneliss/features/mail/message_window.dart';
import 'package:ogneliss/services/mail/draft_sync_service.dart';
import 'package:ogneliss/services/security/pin_lock_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _channel = MessageWindow.androidChannel;

MinimizedLetter _letter(String id, {String subject = 'Тема'}) =>
    MinimizedLetter(draftId: id, accountId: 'a1', subject: subject, to: 'Анна', kind: 'reply', at: DateTime(2026, 12, 8));

Future<ProviderContainer> _container() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final c = ProviderContainer(overrides: [
    sharedPrefsProvider.overrideWithValue(prefs),
    databaseProvider.overrideWithValue(db),
  ]);
  addTearDown(() async {
    c.dispose();
    await db.close();
  });
  return c;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  setUp(() {
    MessageWindow.debugAndroid = true;
    ComposeWindow.inWindow = false;
    ComposeWindow.editing.clear();
    ComposeWindowHost.windowLetters.clear();
    DraftSyncService.editing.clear();
    FlutterSecureStorage.setMockInitialValues({});
  });
  tearDown(() {
    MessageWindow.debugAndroid = null;
    ComposeWindow.inWindow = false;
    messenger.setMockMethodCallHandler(_channel, null);
  });

  // Владелец 08.12.2026: «Включаем по умолчанию для андроид».
  group('настройка', () {
    test('Android: по умолчанию включено; выключенное — выключено', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(ComposeWindow.onByDefault, isTrue);
      expect(ComposeWindow.enabled(prefs), isTrue);
      await prefs.setBool(ComposeWindow.prefKey, false);
      expect(ComposeWindow.enabled(prefs), isFalse);
      await prefs.setBool(ComposeWindow.prefKey, true);
      expect(ComposeWindow.enabled(prefs), isTrue);
    });

    test('в самом окне редактора — не открывать окно из окна', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      ComposeWindow.inWindow = true;
      expect(ComposeWindow.enabled(prefs), isFalse);
    });

    test('не Android — по умолчанию выключено (компьютер: пробная возможность)', () async {
      MessageWindow.debugAndroid = false;
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(ComposeWindow.onByDefault, isFalse);
      expect(ComposeWindow.enabled(prefs), isFalse);
    });
  });

  group('запуск окна (window.args)', () {
    test('адрес письма — от главного движка', () {
      final s = AndroidWindowStart.parse({
        'args': jsonEncode(const ComposeWindowArgs({'replyToId': 'm1', 'accountId': 'a1'}).toJson()),
        'windowId': 'w1',
        'restored': false,
      })!;
      expect(s.args.query, {'replyToId': 'm1', 'accountId': 'a1'});
      expect(s.windowId, 'w1');
      expect(s.restored, isFalse);
    });

    test('после выгрузки процесса — черновик, который окно правило, а не ответ заново', () {
      final s = AndroidWindowStart.parse({
        'args': jsonEncode(const ComposeWindowArgs({'replyToId': 'm1', 'accountId': 'a1'}).toJson()),
        'windowId': 'w1',
        'restored': true,
        'draftId': 'draft-7',
        'accountId': 'a1',
      })!;
      expect(s.args.query, {'draftId': 'draft-7', 'accountId': 'a1'});
      expect(s.restored, isTrue);
    });

    test('черновик без ящика (ещё не сохранялся) — исходный адрес', () {
      final s = AndroidWindowStart.parse({
        'args': jsonEncode(const ComposeWindowArgs({'accountId': 'a1'}).toJson()),
        'restored': true,
        'draftId': 'draft-7',
      })!;
      expect(s.args.query, {'accountId': 'a1'});
      expect(s.windowId, isNull);
    });

    test('испорченные данные — пустой адрес, не падение', () {
      expect(AndroidWindowStart.parse(null), isNull);
      expect(AndroidWindowStart.parse({'args': '{не json'})!.args.query, isEmpty);
    });
  });

  group('канал окна', () {
    test('просьбы окна идут в ogneliss/compose_window', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (c) async {
        calls.add(c);
        return {'dbPath': '/data/ogneliss.db', 'prefs': {'a': 1}};
      });
      final init = await ComposeWindow.init();
      expect(calls.single.method, 'composeInit');
      expect(init.dbPath, '/data/ogneliss.db');
      expect(init.prefs, {'a': 1});
    });

    test('главный движок ещё не готов (окно пересоздано системой) — окно ждёт', () async {
      var n = 0;
      messenger.setMockMethodCallHandler(_channel, (c) async {
        if (++n < 3) throw PlatformException(code: 'no_main');
        return {'dbPath': '/data/ogneliss.db'};
      });
      final init = await ComposeWindow.init(wait: const Duration(seconds: 5));
      expect(n, 3);
      expect(init.dbPath, '/data/ogneliss.db');
    });

    test('главный движок принимает просьбы окон через тот же канал', () async {
      final got = <String>[];
      await MessageWindow.serve((method, args) async {
        got.add('$method ${args['_window']}');
        return 'ok';
      });
      final reply = await messenger.handlePlatformMessage(
        _channel.name,
        const StandardMethodCodec().encodeMethodCall(const MethodCall('composeReady', {'_window': 'w1'})),
        (_) {},
      );
      expect(got, ['composeReady w1']);
      expect(const StandardMethodCodec().decodeEnvelope(reply!), 'ok');
    });

    test('открыть: окно с этим черновиком уже есть — поднять его, второго не открывать', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (c) async {
        calls.add(c);
        return c.method == 'focusDraft' ? true : 'w2';
      });
      expect(await ComposeWindow.open({'draftId': 'd1', 'accountId': 'a1'}), isTrue);
      expect(calls.map((c) => c.method), ['focusDraft']);

      calls.clear();
      messenger.setMockMethodCallHandler(_channel, (c) async {
        calls.add(c);
        return c.method == 'focusDraft' ? false : 'w2';
      });
      expect(await ComposeWindow.open({'replyToId': 'm1', 'accountId': 'a1'}), isTrue);
      expect(calls.map((c) => c.method), ['open']);
      final args = jsonDecode((calls.single.arguments as Map)['args'] as String);
      expect(ComposeWindowArgs.fromJson(args)!.query, {'replyToId': 'm1', 'accountId': 'a1'});
    });

    test('окно не открылось — редактор в главном окне', () async {
      messenger.setMockMethodCallHandler(_channel, (c) async => null);
      expect(await ComposeWindow.open(const {'accountId': 'a1'}), isFalse);
      messenger.setMockMethodCallHandler(_channel, (c) async => throw PlatformException(code: 'x'));
      expect(await ComposeWindow.open(const {'accountId': 'a1'}), isFalse);
    });

    test('окно ушло с экрана — черновик окна и письмо в свёрнутые', () async {
      ComposeWindow.inWindow = true;
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (c) async {
        calls.add(c);
        return true;
      });
      await ComposeWindow.hidden(_letter('d1').toJson());
      await ComposeWindow.shown('d1');
      expect(calls.map((c) => c.method), ['window.draft', 'composeMinimized', 'composeRestored']);
      expect(calls[0].arguments, {'id': 'd1', 'accountId': 'a1'});
      expect(MinimizedLetter.fromJson((calls[1].arguments as Map)['letter'])!.draftId, 'd1');
      expect(calls[2].arguments, {'id': 'd1'});
    });

    test('в главном окне просьбы окна не отправляются', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(_channel, (c) async {
        calls.add(c);
        return true;
      });
      await ComposeWindow.hidden(_letter('d1').toJson());
      await ComposeWindow.shown('d1');
      await ComposeWindow.rememberDraft('d1');
      expect(calls, isEmpty);
    });
  });

  group('главный движок: свёрнутые окна', () {
    test('окно за списком — в свёрнутых; на экране — нет; закрыто — нет и отметки «правится»', () async {
      final c = await _container();
      expect(c.read(minimizedComposeProvider), isEmpty);
      // Окно правит черновик d1 (просьба окна «begin»).
      await ComposeWindowHost.draft(c, {'op': 'begin', 'id': 'd1', 'window': 'w1'});
      expect(DraftSyncService.editing, contains('d1'));
      expect(ComposeWindow.editing['d1'], 'w1');

      await ComposeWindowHost.handle(c, 'composeMinimized', {'letter': _letter('d1').toJson(), '_window': 'w1'});
      expect(c.read(minimizedComposeProvider).single.draftId, 'd1');
      await ComposeWindowHost.handle(c, 'composeRestored', {'id': 'd1', '_window': 'w1'});
      expect(c.read(minimizedComposeProvider), isEmpty);
      // Отметка «правится» остаётся: окно открыто.
      expect(DraftSyncService.editing, contains('d1'));

      await ComposeWindowHost.handle(c, 'composeMinimized', {'letter': _letter('d1').toJson(), '_window': 'w1'});
      // Смахнули из «Недавних»: из свёрнутых, отметка снята.
      await ComposeWindowHost.handle(c, 'composeClosed', {'_window': 'w1'});
      expect(c.read(minimizedComposeProvider), isEmpty);
      expect(DraftSyncService.editing, isNot(contains('d1')));
      expect(ComposeWindow.editing, isEmpty);
    });

    test('окно сменило черновик (серверный стал своим) — прежний из свёрнутых', () async {
      final c = await _container();
      await ComposeWindowHost.handle(c, 'composeMinimized', {'letter': _letter('srv-1').toJson(), '_window': 'w1'});
      await ComposeWindowHost.handle(c, 'composeMinimized', {'letter': _letter('draft-2').toJson(), '_window': 'w1'});
      expect(c.read(minimizedComposeProvider).map((l) => l.draftId), ['draft-2']);
    });

    test('лишнее из свёрнутых не снимает отметку с черновика, открытого в окне', () async {
      final c = await _container();
      final list = c.read(minimizedComposeProvider.notifier);
      await ComposeWindowHost.draft(c, {'op': 'begin', 'id': 'd0', 'window': 'w1'});
      await list.put(_letter('d0'));
      for (var i = 1; i <= MinimizedComposeNotifier.max; i++) {
        await list.put(_letter('d$i'));
      }
      expect(c.read(minimizedComposeProvider).map((l) => l.draftId), isNot(contains('d0')));
      expect(DraftSyncService.editing, contains('d0'));
      await list.clear();
      expect(DraftSyncService.editing, contains('d0'));
    });
  });

  group('PIN-код: окно и список', () {
    Future<PinLockNotifier> pin({bool startUnlocked = false}) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      FlutterSecureStorage.setMockInitialValues({'app_pin_hash': 'h', 'app_pin_salt': 's', 'app_pin_len': '4'});
      final c = ProviderContainer(overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        pinLockProvider.overrideWith((ref) => PinLockNotifier(ref.watch(secureStorageProvider), prefs, startUnlocked)),
      ]);
      addTearDown(c.dispose);
      final n = c.read(pinLockProvider.notifier);
      await n.ready;
      return n;
    }

    test('без PIN окну всегда можно', () async {
      final c = await _container();
      expect(await ComposeWindowHost.handle(c, 'composeActive', const {}), isTrue);
    });

    test('окно, открытое из списка, — без PIN; пересозданное системой — с PIN', () async {
      expect((await pin(startUnlocked: true)).state.isLocked, isFalse);
      expect((await pin()).state.isLocked, isTrue);
    });

    test('список ушёл с экрана только что — работа продолжается; заблокирован — нет', () async {
      final n = await pin(startUnlocked: true);
      n.onBackground();
      expect(n.windowShown(), isTrue);
      n.lock();
      expect(n.windowShown(), isFalse);
    });
  });
}

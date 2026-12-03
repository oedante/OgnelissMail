// test/unit/startup_system_ui_test.dart
// 2.7.11: движок без окна (восстановление push) не отвечает на вызовы канала
// flutter/platform. Запуск не должен их ждать, а когда окно появится —
// вызовы повторяются один раз.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/platform/startup_system_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<MethodCall> calls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
  });

  tearDown(StartupSystemUi.resetForTest);

  // Как в движке без окна: вызов принят, ответа нет никогда.
  void silentPlatform(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) {
        calls.add(call);
        return Completer<Object?>().future;
      },
    );
    addTearDown(() => tester.binding.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));
  }

  int uiModeCalls() =>
      calls.where((c) => c.method == 'SystemChrome.setEnabledSystemUIMode').length;

  testWidgets('без окна: start не ждёт ответа, с окном — повтор один раз', (tester) async {
    silentPlatform(tester);
    tester.view.physicalSize = Size.zero;
    addTearDown(tester.view.reset);

    // Синхронный вызов: если бы start ждал канал, тест бы здесь завис.
    StartupSystemUi.start(mobile: true);
    expect(StartupSystemUi.hasWindow, isFalse);
    expect(uiModeCalls(), 1);

    // Окно подключилось к движку — первые размеры.
    tester.view.physicalSize = const Size(1080, 2400);
    await tester.pump();
    expect(StartupSystemUi.hasWindow, isTrue);
    expect(uiModeCalls(), 2);

    // Дальше — не повторяет (поворот, складывание — это MainShell).
    tester.view.physicalSize = const Size(2400, 1080);
    await tester.pump();
    expect(uiModeCalls(), 2);
  });

  testWidgets('обычный запуск с окном — один вызов, без повторов', (tester) async {
    silentPlatform(tester);
    addTearDown(tester.view.reset);

    StartupSystemUi.start(mobile: true);
    expect(StartupSystemUi.hasWindow, isTrue);
    expect(uiModeCalls(), 1);

    tester.view.physicalSize = const Size(1000, 2000);
    await tester.pump();
    expect(uiModeCalls(), 1);
  });

  testWidgets('компьютер — ничего не вызывает', (tester) async {
    silentPlatform(tester);
    StartupSystemUi.start(mobile: false);
    expect(uiModeCalls(), 0);
  });
}

// integration_test/compose_window_test.dart
// Письмо в отдельном окне на Android (2.7.18, docs/HANDOFF.md, 4.23) —
// настоящая ComposeActivity на эмуляторе: окно запускается своим движком
// (composeWindowMain), его просьбы доходят до главного движка через
// нативную часть (composeInit — база и настройки, composeReady — окно
// построено), closeAll закрывает окно, и главный движок узнаёт об этом
// (composeClosed из onDestroy).
//
// Только после appStartTests (emulator_test.dart): главному движку нужны
// открытая база и MessageWindowHost — их ставит app.main().
//
// Ждём без tester.pump: пока окно письма впереди, активность списка в фоне,
// и кадры главного движка не рисуются — pump ждал бы кадра вечно.

import 'dart:io' show Platform;

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/compose/compose_window.dart';
import 'package:ogneliss/features/mail/message_window.dart';
import 'package:ogneliss/features/mail/message_window_host.dart';
import 'package:ogneliss/main.dart' as app;

Future<void> _waitFor(bool Function() ok, String what, List<String> calls,
    {Duration timeout = const Duration(seconds: 90)}) async {
  final sw = Stopwatch()..start();
  while (!ok()) {
    if (sw.elapsed > timeout) {
      throw TestFailure('Не дождались за ${timeout.inSeconds} с: $what (просьбы окна: $calls)');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

void composeWindowTests() {
  testWidgets(
    'Android: письмо в отдельном окне — запуск, связь с главным движком, закрытие',
    (tester) async {
      final calls = <String>[];
      await MessageWindow.serve((method, args) {
        calls.add(method);
        return MessageWindowHost.handle(app.globalContainer, method, args);
      });
      addTearDown(() => MessageWindowHost.start(app.globalContainer));

      expect(await ComposeWindow.open(const {}), isTrue, reason: 'ComposeActivity не запустилась');
      await _waitFor(() => calls.contains('composeReady'), 'окно письма построено и сообщило о себе', calls);
      expect(calls, contains('composeInit'), reason: 'окно не спросило у главного движка базу и настройки');

      await ComposeWindow.closeAll();
      await _waitFor(() => calls.contains('composeClosed'), 'главный движок узнал о закрытии окна', calls);
    },
    skip: !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

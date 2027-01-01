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

import 'dart:io' show Platform, Process, pid;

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
      throw TestFailure('Не дождались за ${timeout.inSeconds} с: $what (просьбы окна: $calls)\n'
          'Журнал Android процесса (ошибки, flutter, окно письма):\n${await _logcat()}');
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

/// Последние строки журнала Android этого процесса — оба движка пишут в
/// него (журнал всего эмулятора — в артефакте задачи, но его так не видно в
/// отчёте): ошибки, вывод Flutter, активность окна.
Future<String> _logcat() async {
  try {
    final r = await Process.run('/system/bin/logcat', ['-d', '-v', 'brief', '--pid=$pid', '-t', '2000']);
    final lines = '${r.stdout}'
        .split('\n')
        .where((l) => l.startsWith('E/') || l.startsWith('F/') || l.contains('flutter') || l.contains('Compose'))
        .toList();
    return lines.skip(lines.length > 60 ? lines.length - 60 : 0).join('\n');
  } catch (e) {
    return 'журнал не прочитан: $e';
  }
}

void composeWindowTests() {
  testWidgets(
    'Android: письмо в отдельном окне — запуск, связь с главным движком, закрытие',
    (tester) async {
      final calls = <String>[];
      Map<String, Object?>? ready;
      Map<String, Object?>? closed;
      await MessageWindow.serve((method, args) {
        calls.add(method);
        if (method == 'composeReady') ready = args;
        if (method == 'composeClosed') closed = args;
        return MessageWindowHost.handle(app.globalContainer, method, args);
      });
      addTearDown(() => MessageWindowHost.start(app.globalContainer));

      expect(await ComposeWindow.open(const {}), isTrue, reason: 'ComposeActivity не запустилась');
      await _waitFor(() => calls.contains('composeReady'), 'окно письма построено и сообщило о себе', calls);
      expect(calls, contains('composeInit'), reason: 'окно не спросило у главного движка базу и настройки');
      // Окно запустилось целиком (база, настройки, редактор), а не показывает
      // экран «Окно письма не запустилось».
      if (ready?['error'] != null) {
        fail('Окно письма не запустилось: ${ready!['error']}\n${await _logcat()}');
      }

      await ComposeWindow.closeAll();
      await _waitFor(() => calls.contains('composeClosed'), 'главный движок узнал о закрытии окна', calls);
      // Движок живёт дольше окна: последний кадр окна система отпускает
      // позже, и без отрисовщика процесс падал (19.12.2026 и 01.01.2027).
      expect(closed?['engineAlive'], isTrue, reason: 'Flutter уничтожил движок вместе с окном');
    },
    skip: !Platform.isAndroid,
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

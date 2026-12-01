// test/unit/push_pause_test.dart
// Пауза цикла push ActiveSync — по часам, а не по числу шагов (журнал
// владельца 01.12.2026: с погасшим экраном процессор спал, таймеры стояли,
// и пауза «120 шагов по секунде» между короткими запросами растягивалась на
// 12–16 минут без проверок почты). Шаг паузы — секунда настоящего таймера,
// часы — подставные.

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';

void main() {
  final start = DateTime(2026, 12, 1, 18, 7);
  final until = start.add(const Duration(seconds: 120));

  test('телефон проспал паузу — после пробуждения она сразу заканчивается', () async {
    var calls = 0;
    // Первый шаг пришёлся на сон: к его концу часы ушли на 10 минут.
    await MailEngineService.pauseUntil(until, () => false,
        now: () => calls++ == 0 ? start : start.add(const Duration(minutes: 10)));
    expect(calls, 2, reason: 'один шаг вместо 120: срок по часам уже вышел');
  });

  test('без сна — шагает, пока срок не вышел', () async {
    var calls = 0;
    await MailEngineService.pauseUntil(until, () => false,
        now: () => calls++ < 2 ? start : until);
    expect(calls, 3);
  });

  test('остановка прерывает паузу', () async {
    var stopped = false;
    var calls = 0;
    await MailEngineService.pauseUntil(start.add(const Duration(hours: 1)), () => stopped, now: () {
      if (++calls == 2) stopped = true;
      return start;
    });
    expect(calls, 2);
  });
}

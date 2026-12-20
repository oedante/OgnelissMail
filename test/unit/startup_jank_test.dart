// Фризы при запуске и после долгого простоя (журнал владельца 12.12.2026):
// тихий момент для окон браузера, итог первых секунд в журнале, лента не
// перестраивается на те же строки.

import 'dart:ui' show FrameTiming;

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/logging/jank_monitor.dart';
import 'package:ogneliss/core/utils/ui_quiet.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';

void main() {
  group('тихий момент', () {
    setUp(UiQuiet.resetForTest);

    testWidgets('палец на экране и сразу после касания — не тихо', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
      expect(UiQuiet.isQuiet(), isTrue);
      final g = await tester.startGesture(const Offset(10, 10));
      expect(UiQuiet.isQuiet(), isFalse);
      // Палец держат дольше паузы — всё равно не тихо.
      expect(UiQuiet.isQuiet(now: DateTime.now().add(const Duration(seconds: 5))), isFalse);
      await g.up();
      expect(UiQuiet.isQuiet(), isFalse);
      expect(UiQuiet.isQuiet(now: DateTime.now().add(UiQuiet.quietFor)), isTrue);
    });

    testWidgets('идёт анимация — не тихо, закончилась — тихо', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(seconds: 1),
          builder: (_, v, _) => Opacity(opacity: v, child: const SizedBox.expand()),
        ),
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(UiQuiet.isQuiet(), isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(UiQuiet.isQuiet(), isTrue);
    });

    testWidgets('приложение свернули — ждать нечего', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: SizedBox.expand()));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(await UiQuiet.settle(), isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(await UiQuiet.settle(), isTrue);
    });
  });

  group('кадры после возврата в приложение', () {
    FrameTiming frame(int start, int ms) => FrameTiming(
          vsyncStart: start,
          buildStart: start + 1000,
          buildFinish: start + 2000,
          rasterStart: start + 3000,
          rasterFinish: start + ms * 1000,
          rasterFinishWallTime: 0,
        );

    test('начат до возврата — не в счёт, после — в счёт', () {
      const change = 50000000;
      expect(JankMonitor.startedBefore(frame(change - 5000, 300), changeUs: change, nowUs: change + 400000), isTrue);
      expect(JankMonitor.startedBefore(frame(change + 5000, 200), changeUs: change, nowUs: change + 400000), isFalse);
    });

    test('часы кадра не совпали с Timeline — судить нельзя', () {
      expect(JankMonitor.startedBefore(frame(5000, 300), changeUs: 50000000, nowUs: 90000000000), isNull);
    });

    test('итог первых секунд — одной строкой', () {
      final at = DateTime(2026, 12, 12, 22, 23, 18);
      final o = OpenStats('После возврата (в фоне ${JankMonitor.awayText(const Duration(minutes: 222))})', at: at);
      for (var i = 0; i < 595; i++) {
        o.add(const Duration(milliseconds: 8));
      }
      for (final ms in [129, 234, 157, 100, 168]) {
        o.add(Duration(milliseconds: ms));
      }
      expect(o.describe(at.add(const Duration(seconds: 12))),
          'После возврата (в фоне 3 ч 42 мин): за 10 с кадров 600, с задержкой 5, худший 234 мс, интерфейс стоял 0,7 с');
      final calm = OpenStats('После запуска', at: at)..add(const Duration(milliseconds: 8));
      expect(calm.describe(at.add(const Duration(seconds: 4))), 'После запуска: за 4 с кадров 1, без задержек');
    });

    test('сколько в фоне — по-человечески', () {
      expect(JankMonitor.awayText(const Duration(seconds: 45)), '45 с');
      expect(JankMonitor.awayText(const Duration(minutes: 40)), '40 мин');
      expect(JankMonitor.awayText(const Duration(minutes: 180)), '3 ч');
    });
  });

  test('лента: те же строки — без перестройки, изменилась отметка — с перестройкой', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    // Ящик и папка не нужны — только строки писем.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    for (var i = 0; i < 3; i++) {
      await db.into(db.emails).insert(EmailsCompanion.insert(
            id: 'm$i',
            accountId: 'a',
            folderId: 'inbox',
            fromEmail: 'x$i@example.com',
            toRecipients: '[]',
            subject: 'Письмо $i',
            bodyHtml: const Value('<p>текст</p>'),
            receivedAt: DateTime(2026, 12, 12, 10, i),
          ));
    }
    Future<List<Email>> rows() => (db.select(db.emails)..orderBy([(e) => OrderingTerm.asc(e.id)])).get();
    final a = await rows();
    final b = await rows();
    expect(identical(a, b), isFalse);
    expect(EmailsNotifier.sameRows(a, b), isTrue);
    await (db.update(db.emails)..where((e) => e.id.equals('m1'))).write(const EmailsCompanion(isRead: Value(true)));
    expect(EmailsNotifier.sameRows(a, await rows()), isFalse);
    expect(EmailsNotifier.sameRows(a, a.sublist(0, 2)), isFalse);
  });
}

// Письмо из «Исходящих» в ленте (01.12.2026, предложение владельца: «может
// добавим на это письмо кнопку „Отменить“ и сделаем анимацию отправки
// (волна по письму)»): состояние и «Отменить» под строкой, волна — пока
// письмо ждёт отправки и уходит.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/features/mail/screens/outbox_screen.dart' show OutboxItem, outboxItemsProvider;
import 'package:ogneliss/features/mail/widgets/outbox_feed_row.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

void main() {
  EmailModel mail(DateTime sendAt) => EmailModel(
        id: 'undosend_1',
        accountId: 'a',
        folderId: 'outbox',
        folderName: 'Outbox',
        from: const EmailAddress(email: 'me@corp.example'),
        to: const [EmailAddress(email: 'boss@corp.example')],
        subject: 'Тест 2',
        receivedAt: DateTime.now(),
        sentAt: sendAt,
      );

  OutboxItem queued(String type, {DateTime? at, int retries = 0}) => OutboxItem(
        queueId: 1,
        accountId: 'a',
        targetId: 'undosend_1',
        type: type,
        subject: 'Тест 2',
        to: 'boss@corp.example',
        preview: '',
        createdAt: DateTime.now(),
        scheduledAt: at,
        retryCount: retries,
        // Отправка идёт — отметка «жива» свежая (прерванную проверяет
        // send_interrupted_test).
        lastAttemptAt: type == 'send_inflight' ? DateTime.now() : null,
      );

  Future<List<String>> pump(WidgetTester tester, EmailModel e, List<OutboxItem> items,
      {bool reduceMotion = false}) async {
    final cancelled = <String>[];
    await tester.pumpWidget(ProviderScope(
      overrides: [outboxItemsProvider.overrideWith((ref) => Stream.value(items))],
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduceMotion),
          child: Scaffold(
            body: OutboxFeedRow(
              email: e,
              onCancel: () async => cancelled.add(e.id),
              child: const SizedBox(height: 72, child: Text('СТРОКА')),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    await tester.pump();
    return cancelled;
  }

  Finder status() => find.byKey(const ValueKey('outbox_row_status_undosend_1'));
  Finder cancel() => find.byKey(const ValueKey('outbox_row_cancel_undosend_1'));
  String statusText(WidgetTester tester) => tester.widget<Text>(status()).data!;

  testWidgets('отсчёт: «Отправка через N с», «Отменить», волна бежит', (tester) async {
    final at = DateTime.now().add(const Duration(seconds: 7));
    final cancelled = await pump(tester, mail(at), [queued('send_email', at: at)]);
    expect(find.text('СТРОКА'), findsOneWidget);
    expect(statusText(tester), matches(RegExp(r'^Отправка через [67] с$')));
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'волна');
    await tester.tap(cancel());
    await tester.pump();
    expect(cancelled, ['undosend_1']);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('уходит — без «Отменить»; не отправлено — «Отменить», без волны', (tester) async {
    final at = DateTime.now().add(const Duration(seconds: 3));
    await pump(tester, mail(at), [queued('send_inflight', at: at)]);
    expect(statusText(tester), 'Отправляется…');
    expect(cancel(), findsNothing);
    await tester.pumpWidget(const SizedBox());

    await pump(tester, mail(at), [queued('send_failed', at: at)]);
    expect(statusText(tester), 'Не отправлено');
    expect(cancel(), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('отложено на часы и «Уменьшить движение» — без волны', (tester) async {
    final later = DateTime.now().add(const Duration(hours: 5));
    await pump(tester, mail(later), [queued('send_email', at: later)]);
    expect(statusText(tester), startsWith('Отправка '));
    expect(cancel(), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());

    final soon = DateTime.now().add(const Duration(seconds: 7));
    await pump(tester, mail(soon), [queued('send_email', at: soon)], reduceMotion: true);
    expect(statusText(tester), startsWith('Отправка через'));
    expect(tester.binding.hasScheduledFrame, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  test('состояние по очереди и времени', () {
    final now = DateTime(2026, 12, 1, 12);
    OutboxRowState st(OutboxItem? i, DateTime? at) => OutboxFeedRow.stateOf(i, at, now);
    final soon = now.add(const Duration(seconds: 5));
    expect(st(null, soon), OutboxRowState.waiting, reason: 'очередь ещё не прочитана');
    expect(st(queued('send_email', at: soon), soon), OutboxRowState.waiting);
    expect(st(queued('send_email', at: now.add(const Duration(hours: 2))), null), OutboxRowState.scheduled);
    expect(st(queued('send_inflight', at: soon), soon), OutboxRowState.sending);
    // Прервана падением приложения (отметки «жива» нет больше минуты) — не
    // «Отправляется…», а ждёт: «Отменить» доступно (14.12.2026).
    final stale = OutboxItem(
      queueId: 1,
      accountId: 'a',
      targetId: 'undosend_1',
      type: 'send_inflight',
      subject: 'Тест 2',
      to: '',
      preview: '',
      createdAt: now,
      scheduledAt: now.subtract(const Duration(minutes: 3)),
      lastAttemptAt: now.subtract(const Duration(minutes: 2)),
    );
    expect(st(stale, stale.scheduledAt), OutboxRowState.queued);
    expect(st(queued('send_failed'), soon), OutboxRowState.failed);
    final past = now.subtract(const Duration(seconds: 2));
    expect(st(queued('send_email', at: past), past), OutboxRowState.sending, reason: 'очередь вот-вот возьмёт');
    final long = now.subtract(const Duration(minutes: 3));
    expect(st(queued('send_email', at: long, retries: 2), long), OutboxRowState.queued, reason: 'ждёт сети');
    expect(st(null, long), OutboxRowState.sending);
  });
}

// test/unit/imap_blackhole_test.dart
// «Чёрная дыра» (2.7.16, разбор работы в фоне 06.12.2026, раздел 5): при
// белых списках оператора и в части сетей пакеты просто пропадают —
// соединение принято (или «живо»), а ответов нет. Сервер — поддельный
// (fake_imap_server.dart): [FakeImapServer.blackhole] — новые соединения
// без приветствия, [FakeImapServer.deafen] — открытые соединения замолкают.
//
// Проверяется: отказ за срок подключения, а не за общий срок ответа, и без
// оставленных открытыми сокетов; второй ящик не ждёт первого; замолчавший
// IDLE замечается на «толчке» (пульс, будильник, смена сети) за срок ответа;
// без серии подключений к молчащему серверу; ящик, где IDLE не держится и
// 3 минут, не подключается; пауза недоступного сервера снимается сменой сети.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/imap/idle_tuner.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_imap_server.dart';

AccountModel _account(String id, int port) => AccountModel(
      id: id,
      type: AccountType.imap,
      email: '$id@example.com',
      displayName: id,
      username: '$id@example.com',
      imapServer: '127.0.0.1',
      imapPort: port,
      imapEncryption: EncryptionType.none,
      createdAt: DateTime(2026),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeImapServer srv;
  late ImapService imap;
  final connect0 = ImapService.connectTimeout;
  final step0 = ImapService.idleStep;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret', 'pwd_b1': 'secret'});
    SharedPreferences.setMockInitialValues({});
    IdleTuner.reset();
    ImapService.connectTimeout = const Duration(milliseconds: 400);
    ImapService.idleStep = const Duration(milliseconds: 400);
    srv = FakeImapServer();
    srv.box('INBOX');
    await srv.start();
    imap = ImapService(SecureStorageService());
  });

  tearDown(() async {
    ImapService.connectTimeout = connect0;
    ImapService.idleStep = step0;
    IdleTuner.reset();
    imap.dispose();
    await srv.close();
  });

  group('подключение', () {
    test('соединение принято, приветствия нет — отказ за срок подключения, сокеты закрыты', () async {
      srv.blackhole = true;
      final sw = Stopwatch()..start();
      await expectLater(imap.getFolders(_account('a1', srv.port)), throwsA(anything));
      expect(sw.elapsed, lessThan(const Duration(seconds: 5)), reason: 'не общий срок ответа (45 с и больше)');
      expect(srv.connectionCount, greaterThanOrEqualTo(1));
      // Раньше каждая попытка оставляла сокет открытым.
      await waitFor(() => srv.openConnections == 0);
    });

    test('сервер одного ящика молчит — второй ящик не ждёт', () async {
      final bad = FakeImapServer()..blackhole = true;
      bad.box('INBOX');
      await bad.start();
      addTearDown(bad.close);
      ImapService.connectTimeout = const Duration(seconds: 3);
      final stuck = imap.getFolders(_account('b1', bad.port)).then((_) => false, onError: (Object _) => true);
      await waitFor(() => bad.connectionCount == 1);
      final sw = Stopwatch()..start();
      final folders = await imap.getFolders(_account('a1', srv.port));
      expect(folders, isNotEmpty);
      expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
      expect(await stuck, isTrue);
    });
  });

  group('IDLE', () {
    late List<ImapPushEvent> events;
    late List<Object> errors;
    StreamSubscription<ImapPushEvent>? sub;

    void listen() {
      events = [];
      errors = [];
      sub = imap.startIdle(_account('a1', srv.port), 'INBOX').listen(events.add, onError: errors.add);
    }

    tearDown(() async {
      await imap.stopIdle('a1').timeout(const Duration(seconds: 5));
      await sub?.cancel();
      sub = null;
    });

    /// «Толкать» цикл (пульс, будильник), пока [ok] не выполнится: толчок
    /// прерывает и ожидание, и паузу после обрыва.
    Future<void> pokeUntil(bool Function() ok) => waitFor(() {
          if (!ok()) imap.pokeIdle('a1');
          return ok();
        });

    test('соединение замолчало (оператор забыл его) — толчок замечает за срок ответа, новое соединение', () async {
      listen();
      await srv.waitIdle();
      expect(srv.connectionCount, 1);
      srv.deafen();
      final sw = Stopwatch()..start();
      imap.pokeIdle('a1');
      // DONE без ответа: соединение закрыто за срок ответа, не за 9 минут.
      await waitFor(() => srv.openConnections == 0);
      expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
      await pokeUntil(() => srv.connectionCount == 2);
      await srv.waitIdle();
      await waitFor(() => events.isNotEmpty);
      expect(events.first.count, ImapPushEvent.reconnected, reason: '«догоняем пропущенное»');
      srv.pushToIdle('* 1 EXISTS');
      await waitFor(() => events.any((e) => e.count == 1));
      expect(errors, isEmpty);
    });

    test('сервер стал чёрной дырой — без серии подключений, сокеты не копятся, остановка не ждёт', () async {
      listen();
      await srv.waitIdle();
      srv
        ..deafen()
        ..blackhole = true;
      imap.pokeIdle('a1');
      await waitFor(() => srv.openConnections == 0);
      // Пауза после обрыва (15 с и больше): сам цикл к серверу не ломится.
      await Future<void>.delayed(const Duration(seconds: 2));
      expect(srv.connectionCount, 1);
      // Толчок (смена сети) — одна попытка; молчащий сервер — отказ за срок
      // подключения, сокет закрыт.
      imap.pokeIdle('a1');
      await waitFor(() => srv.connectionCount == 2);
      await waitFor(() => srv.openConnections == 0);
      await Future<void>.delayed(const Duration(seconds: 1));
      expect(srv.connectionCount, 2);
      final sw = Stopwatch()..start();
      await imap.stopIdle('a1');
      await sub!.cancel().timeout(const Duration(seconds: 5));
      sub = null;
      expect(sw.elapsed, lessThan(const Duration(seconds: 6)));
    });

    // Журнал OPPO, два ящика Яндекса через VPN (07.12.2026): соединение
    // закрывали каждые 2–3 минуты.
    group('сервер или сеть раз за разом закрывают IDLE', () {
      setUp(() => ImapService.idleMinLife = Duration.zero);
      tearDown(() => ImapService.idleMinLife = const Duration(seconds: 20));

      Future<void> dropAndWait(int connections) async {
        srv.dropIdle();
        await waitFor(() => srv.connectionCount == connections && srv.anyIdle);
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }

      test('в папке ничего не изменилось — переподключение без синхронизации; письмо — догоняем', () async {
        listen();
        await srv.waitIdle();
        await dropAndWait(2);
        expect(events.map((e) => e.count), [ImapPushEvent.reconnected], reason: 'первое — догоняем, как раньше');
        await dropAndWait(3);
        await dropAndWait(4);
        expect(events, hasLength(1), reason: 'UIDNEXT и EXISTS те же — догонять нечего');
        srv.boxes['INBOX']!.add('пришло, пока соединения не было');
        await dropAndWait(5);
        expect(events.map((e) => e.count), [ImapPushEvent.reconnected, ImapPushEvent.reconnected]);
        // После события в IDLE состояние неизвестно — следующее
        // переподключение снова догоняет.
        srv.pushToIdle('* 2 EXISTS');
        await waitFor(() => events.length == 3);
        await dropAndWait(6);
        expect(events.last.count, ImapPushEvent.reconnected);
        expect(errors, isEmpty);
      });

      test('письмо между циклами, без события — синхронизация на следующем цикле', () async {
        listen();
        await srv.waitIdle();
        await dropAndWait(2);
        expect(events, hasLength(1));
        srv.boxes['INBOX']!.add('пришло между DONE и IDLE');
        imap.pokeIdle('a1');
        await waitFor(() => events.length == 2);
        expect(events.last.count, ImapPushEvent.changed);
        expect(srv.connectionCount, 2, reason: 'то же соединение');
      });

      test('закрытия push не выключают: цикл короче, паузы нет', () async {
        IdleTuner.network = () => (kind: 'vpn', id: 5);
        void closed(int seconds, int times) {
          for (var i = 0; i < times; i++) {
            IdleTuner.died('a1', Duration(seconds: seconds), kind: 'vpn', closed: true);
          }
        }

        closed(160, 2);
        expect(IdleTuner.cycleFor('a1'), const Duration(seconds: 128), reason: '80% от 2 мин 40 с');
        closed(100, 6);
        expect(IdleTuner.cycleFor('a1'), IdleTuner.minKeepAlive, reason: 'не меньше 1,5 минуты');
        expect(IdleTuner.pausedUntil('a1'), isNull);
        listen();
        await srv.waitIdle();
        expect(errors, isEmpty);
      });

      test('обрыв после проработавшего IDLE — пауза с начала (15 с), не растёт до 10 минут', () async {
        final lines = <String>[];
        final print0 = debugPrint;
        debugPrint = (String? m, {int? wrapWidth}) {
          if (m != null && m.contains('повтор через')) lines.add(m);
        };
        addTearDown(() => debugPrint = print0);
        listen();
        for (var i = 1; i <= 3; i++) {
          await srv.waitIdle();
          srv.deafen();
          imap.pokeIdle('a1');
          await waitFor(() => lines.length == i);
          await pokeUntil(() => srv.connectionCount == i + 1 && srv.anyIdle);
        }
        expect(lines.map((l) => RegExp(r'повтор через (\d+) с').firstMatch(l)!.group(1)), ['15', '15', '15']);
      });
    });

    test('IDLE в этой сети не держится и 3 минут — ящик не подключается, проверка по расписанию', () async {
      IdleTuner.network = () => (kind: 'mobile', id: 5);
      for (var i = 0; i < 4; i++) {
        IdleTuner.died('a1', const Duration(minutes: 2), kind: 'mobile');
      }
      expect(IdleTuner.pausedUntil('a1'), isNotNull);
      listen();
      await waitFor(() => errors.isNotEmpty);
      expect(errors.single, isA<IdleUnsuitable>());
      expect(srv.connectionCount, 0);
      // Другая сеть — IDLE снова.
      IdleTuner.network = () => (kind: 'mobile', id: 6);
      await sub!.cancel();
      listen();
      await srv.waitIdle();
      expect(errors, isEmpty);
    });
  });

  test('пауза недоступного сервера: 1, затем 2 минуты; смена сети снимает', () {
    final c = ProviderContainer();
    addTearDown(c.dispose);
    final sync = c.read(Provider((ref) => SyncService(ref)));
    final a = _account('a1', 1);
    expect(sync.unreachableUntil('a1'), isNull);
    final t0 = DateTime.now();
    sync.noteUnreachableForTest(a, ImapService.connectTimedOut('127.0.0.1', 1));
    expect(sync.unreachableUntil('a1')!.difference(t0).inSeconds, closeTo(60, 2));
    sync.noteUnreachableForTest(a, ImapService.connectTimedOut('127.0.0.1', 1));
    expect(sync.unreachableUntil('a1')!.difference(t0).inSeconds, closeTo(120, 2));
    expect(sync.unreachableUntil('b1'), isNull, reason: 'другой ящик проверяется');
    sync.networkChanged('другая сеть');
    expect(sync.unreachableUntil('a1'), isNull);
  });
}

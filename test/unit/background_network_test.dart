// test/unit/background_network_test.dart
// Работа в фоне при сбоях сети (2.7.16, разбор 06.12.2026): «Входящие»
// первыми, ящики параллельно (до трёх), пауза для недоступного сервера,
// тайм-аут подключения IMAP — как отказ подключения, отпечаток адресной
// книги без общей метки, сон компьютера.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/network/network_watch.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/services/background/background_service.dart';
import 'package:ogneliss/services/mail/dav/dav_client.dart';
import 'package:ogneliss/services/mail/imap/idle_tuner.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

FolderModel _f(String id, FolderType type) =>
    FolderModel(id: id, accountId: 'a', displayName: id, type: type);

String _props(Map<String, String> etags) => '''<?xml version="1.0"?>
<d:multistatus xmlns:d="DAV:">
${etags.entries.map((e) => ' <d:response><d:href>${e.key}</d:href><d:propstat><d:prop>'
    '<d:getetag>${e.value}</d:getetag></d:prop></d:propstat></d:response>').join('\n')}
</d:multistatus>''';

void main() {
  group('syncOrder: «Входящие» первыми', () {
    test('Входящие — первыми, служебные и без уведомлений — последними, порядок внутри сохранён', () {
      final folders = [
        _f('Sent', FolderType.sent),
        _f('Работа', FolderType.custom),
        _f('Trash', FolderType.trash),
        _f('INBOX', FolderType.inbox),
        _f('Рассылки', FolderType.custom),
        _f('Drafts', FolderType.drafts),
      ];
      final order = SyncService.syncOrder(folders, muted: (f) => f.id == 'Рассылки');
      expect(order.map((f) => f.id).toList(),
          ['INBOX', 'Работа', 'Sent', 'Trash', 'Рассылки', 'Drafts']);
    });

    test('INBOX без типа (папка ещё не размечена) — тоже первой', () {
      final order = SyncService.syncOrder([_f('Архив', FolderType.custom), _f('inbox', FolderType.custom)]);
      expect(order.first.id, 'inbox');
    });
  });

  group('runLimited: ящики параллельно', () {
    test('не больше трёх разом, все обработаны', () async {
      var running = 0;
      var peak = 0;
      final done = <int>[];
      await SyncService.runLimited<int>(List.generate(8, (i) => i), 3, (i) async {
        running++;
        if (running > peak) peak = running;
        await Future<void>.delayed(Duration(milliseconds: 5 + (i % 3) * 3));
        running--;
        done.add(i);
      });
      expect(peak, 3);
      expect(done..sort(), List.generate(8, (i) => i));
    });

    test('медленный ящик не задерживает остальные', () async {
      final slow = Completer<void>();
      final done = <String>[];
      final run = SyncService.runLimited<String>(['медленный', 'б', 'в', 'г'], 3, (s) async {
        if (s == 'медленный') await slow.future;
        done.add(s);
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(done, ['б', 'в', 'г']);
      slow.complete();
      await run;
      expect(done.last, 'медленный');
    });

    test('ошибка одной работы не останавливает остальные', () async {
      final done = <int>[];
      await SyncService.runLimited<int>([1, 2, 3, 4, 5], 2, (i) async {
        if (i == 2) throw StateError('сбой');
        done.add(i);
      });
      expect(done..sort(), [1, 3, 4, 5]);
    });

    test('пустой список и список меньше предела', () async {
      await SyncService.runLimited<int>(const [], 3, (_) async => fail('не должно вызываться'));
      final seen = <int>[];
      await SyncService.runLimited<int>([1, 2], 3, (i) async => seen.add(i));
      expect(seen, [1, 2]);
    });
  });

  test('unreachablePause: 1, 2, 5, 10, затем 15 минут', () {
    expect([for (var s = 1; s <= 7; s++) SyncService.unreachablePause(s).inMinutes],
        [1, 2, 5, 10, 15, 15, 15]);
  });

  test('тайм-аут подключения IMAP — отказ подключения (остальные папки не ждут)', () {
    final e = ImapService.connectTimedOut('imap.example.org', 993);
    expect(SyncService.isConnectFailure(e), isTrue);
    expect('$e', contains('imap.example.org:993'));
  });

  group('отпечаток адресной книги без общей метки', () {
    test('не зависит от порядка ответа, меняется при изменении карточки', () {
      final a = DavClient.fingerprintOf(XmlDocument.parse(_props({'/ab/1.vcf': '"e1"', '/ab/2.vcf': '"e2"'})));
      final b = DavClient.fingerprintOf(XmlDocument.parse(_props({'/ab/2.vcf': '"e2"', '/ab/1.vcf': '"e1"'})));
      final changed = DavClient.fingerprintOf(XmlDocument.parse(_props({'/ab/1.vcf': '"e1"', '/ab/2.vcf': '"e3"'})));
      final added = DavClient.fingerprintOf(
          XmlDocument.parse(_props({'/ab/1.vcf': '"e1"', '/ab/2.vcf': '"e2"', '/ab/3.vcf': '"e4"'})));
      expect(a, b);
      expect(a, startsWith('etags:2:'));
      expect(changed, isNot(a));
      expect(added, startsWith('etags:3:'));
    });
  });

  group('события сети Android', () {
    const wifi = NetworkSnapshot(id: 100, validated: true, transport: 'wifi');

    test('первое состояние — без событий; та же сеть — без событий', () {
      expect(NetworkWatch.diff(null, wifi), isEmpty);
      expect(NetworkWatch.diff(wifi, wifi), isEmpty);
    });

    test('другая сеть того же типа — новая сеть (connectivity_plus её не видит)', () {
      expect(NetworkWatch.diff(wifi, const NetworkSnapshot(id: 101, validated: true, transport: 'wifi')),
          [NetworkChange.newNetwork]);
    });

    test('пропал адрес, интернет проверен, сеть закрыта и открыта', () {
      expect(NetworkWatch.diff(wifi, const NetworkSnapshot(id: 100, validated: true, transport: 'wifi', addrEpoch: 1)),
          [NetworkChange.addressChanged]);
      const portal = NetworkSnapshot(id: 100, captive: true, transport: 'wifi');
      expect(NetworkWatch.diff(portal, wifi), [NetworkChange.validated]);
      expect(NetworkWatch.diff(wifi, portal), [NetworkChange.unvalidated]);
      const closed = NetworkSnapshot(id: 100, validated: true, blocked: true, transport: 'wifi');
      expect(NetworkWatch.diff(wifi, closed), [NetworkChange.blocked]);
      expect(NetworkWatch.diff(closed, wifi), [NetworkChange.unblocked]);
    });

    test('сеть пропала', () {
      expect(NetworkWatch.diff(wifi, const NetworkSnapshot(id: 0)), [NetworkChange.lost]);
      expect(NetworkWatch.diff(const NetworkSnapshot(id: 0), const NetworkSnapshot(id: 0)), isEmpty);
    });

    test('из канала Android; ограниченная сеть; описание без адресов', () {
      final s = NetworkSnapshot.fromMap(
          {'id': 7, 'validated': false, 'captive': false, 'blocked': false, 'transport': 'mobile', 'addrEpoch': 2});
      expect(s.restricted, isTrue);
      expect(s.addrEpoch, 2);
      expect(s.describe(), 'мобильная, интернет НЕ проверен');
      expect(wifi.restricted, isFalse);
      expect(const NetworkSnapshot(id: 0).restricted, isFalse);
    });
  });

  test('одна пауза на пачку событий сети, самое сильное действие', () async {
    final runs = <(Set<NetworkReaction>, String)>[];
    final settle = NetworkSettle((what, why) => runs.add((what, why)),
        delay: const Duration(milliseconds: 30));
    settle.report(NetworkReaction.back, 'связь восстановлена');
    settle.report(NetworkReaction.restart, 'смена сети');
    settle.report(NetworkReaction.restart, 'другая сеть');
    settle.report(NetworkReaction.restart, 'смена сети');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(runs, hasLength(1));
    expect(runs.single.$1, {NetworkReaction.back, NetworkReaction.restart});
    expect(runs.single.$2, 'связь восстановлена, смена сети, другая сеть');
    settle.report(NetworkReaction.back, 'интернет в сети проверен');
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(runs.last.$1, {NetworkReaction.back});
    settle.dispose();
  });

  group('цикл IDLE по ящику и сети', () {
    const m = Duration(minutes: 1);
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      IdleTuner.reset();
      IdleTuner.network = () => (kind: 'mobile', id: 5);
    });

    test('по умолчанию 9 минут', () {
      expect(IdleTuner.cycleFor('a'), const Duration(minutes: 9));
      expect(IdleTuner.describe('a'), '9 мин');
    });

    test('один обрыв — случайность; два подряд — цикл 80% от прожитого', () {
      IdleTuner.died('a', m * 6, kind: 'mobile');
      expect(IdleTuner.cycleFor('a'), m * 9);
      IdleTuner.died('a', m * 5, kind: 'mobile');
      // худшее из двух — 6 мин (соединение прожило не меньше), 80% — 4,8
      expect(IdleTuner.cycleFor('a'), const Duration(seconds: 288));
      expect(IdleTuner.describe('a'), 'mobile 4.8 мин');
    });

    test('не меньше 3 минут; полный цикл между обрывами сбрасывает счёт', () {
      for (var i = 0; i < 10; i++) {
        IdleTuner.died('a', IdleTuner.cycleFor('a'), kind: 'mobile');
      }
      expect(IdleTuner.cycleFor('a'), IdleTuner.minCycle);
      IdleTuner.reset();
      IdleTuner.network = () => (kind: 'mobile', id: 5);
      IdleTuner.died('a', m * 4, kind: 'mobile');
      IdleTuner.survived('a', m * 9, kind: 'mobile');
      IdleTuner.died('a', m * 4, kind: 'mobile');
      expect(IdleTuner.cycleFor('a'), m * 9);
    });

    test('обрыв в первую минуту и опоздавший таймер (сон) — не в счёт', () {
      IdleTuner.died('a', const Duration(seconds: 30), kind: 'mobile');
      IdleTuner.died('a', const Duration(seconds: 40), kind: 'mobile');
      IdleTuner.died('a', m * 40, kind: 'mobile');
      IdleTuner.died('a', m * 45, kind: 'mobile');
      expect(IdleTuner.cycleFor('a'), m * 9);
    });

    test('шесть полных циклов — длиннее на 2 минуты, но не выше 80% потолка', () {
      for (var i = 0; i < 6; i++) {
        IdleTuner.survived('a', m * 9, kind: 'mobile');
      }
      expect(IdleTuner.cycleFor('a'), m * 11);
      // «толчок» раньше конца цикла — не наблюдение
      for (var i = 0; i < 12; i++) {
        IdleTuner.survived('a', m * 4, kind: 'mobile');
      }
      expect(IdleTuner.cycleFor('a'), m * 11);
      IdleTuner.died('a', m * 10, kind: 'mobile');
      IdleTuner.died('a', m * 10, kind: 'mobile');
      expect(IdleTuner.cycleFor('a'), m * 8);
      for (var i = 0; i < 24; i++) {
        IdleTuner.survived('a', IdleTuner.cycleFor('a'), kind: 'mobile');
      }
      expect(IdleTuner.cycleFor('a'), m * 8); // потолок 10 мин → не выше 8
    });

    test('сети учатся отдельно; выученное переживает перезапуск', () async {
      IdleTuner.died('a', m * 5, kind: 'mobile');
      IdleTuner.died('a', m * 5, kind: 'mobile');
      expect(IdleTuner.cycleFor('a'), m * 4);
      IdleTuner.network = () => (kind: 'wifi', id: 6);
      expect(IdleTuner.cycleFor('a'), m * 9);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final saved = (await SharedPreferences.getInstance()).getString('imap_idle_tuner_v1');
      expect(saved, isNotNull);
      IdleTuner.reset();
      SharedPreferences.setMockInitialValues({'imap_idle_tuner_v1': saved!});
      await IdleTuner.loadForTest();
      IdleTuner.network = () => (kind: 'mobile', id: 9);
      expect(IdleTuner.cycleFor('a'), m * 4);
    });

    // 07.12.2026 (решение владельца): через VPN соединение рвётся за минуты —
    // совет «исключить приложение из VPN» в отчёте диагностики.
    test('VPN: соединение живёт меньше 5 минут — совет в отчёте; в других сетях — нет', () async {
      expect(IdleTuner.vpnHint('a'), isNull);
      // Мобильная сеть рвёт за 2 минуты — это не VPN, совета нет.
      IdleTuner.died('a', m * 2, kind: 'mobile', closed: true);
      IdleTuner.died('a', m * 2, kind: 'mobile', closed: true);
      expect(IdleTuner.vpnHint('a'), isNull);
      // VPN держит 6 минут — тоже без совета.
      IdleTuner.died('b', m * 6, kind: 'vpn', closed: true);
      IdleTuner.died('b', m * 6, kind: 'vpn', closed: true);
      expect(IdleTuner.vpnHint('b'), isNull);
      // VPN закрывает через 2,5 минуты — совет.
      IdleTuner.died('a', const Duration(seconds: 150), kind: 'vpn', closed: true);
      IdleTuner.died('a', const Duration(seconds: 150), kind: 'vpn', closed: true);
      final hint = IdleTuner.vpnHint('a');
      expect(hint, contains('2.5 мин'));
      expect(hint, contains('исключения VPN'));
      // Потолок хранится — совет есть и после перезапуска процесса.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final saved = (await SharedPreferences.getInstance()).getString('imap_idle_tuner_v1');
      IdleTuner.reset();
      SharedPreferences.setMockInitialValues({'imap_idle_tuner_v1': saved!});
      await IdleTuner.loadForTest();
      expect(IdleTuner.vpnHint('a'), hint);
    });

    group('и 3 минуты не держится — проверка по расписанию', () {
      var t = DateTime(2026, 12, 6, 10);
      setUp(() {
        t = DateTime(2026, 12, 6, 10);
        IdleTuner.now = () => t;
      });

      void twoDeaths(Duration lived) {
        IdleTuner.died('a', lived, kind: 'mobile', who: 'me@example.com');
        IdleTuner.died('a', lived, kind: 'mobile', who: 'me@example.com');
      }

      test('сначала цикл 3 минуты, затем пауза 1, 3 и 6 часов', () {
        twoDeaths(m * 2);
        expect(IdleTuner.cycleFor('a'), IdleTuner.minCycle);
        expect(IdleTuner.pausedUntil('a'), isNull, reason: 'короткий цикл ещё не пробовали');
        twoDeaths(m * 2);
        expect(IdleTuner.pausedUntil('a'), t.add(const Duration(hours: 1)));
        expect(IdleTuner.describe('a'), contains('по расписанию до 11:00'));
        t = t.add(const Duration(hours: 1));
        expect(IdleTuner.pausedUntil('a'), isNull);
        twoDeaths(m * 2);
        expect(IdleTuner.pausedUntil('a'), t.add(const Duration(hours: 3)));
        t = t.add(const Duration(hours: 3));
        twoDeaths(m * 2);
        expect(IdleTuner.pausedUntil('a'), t.add(const Duration(hours: 6)));
        t = t.add(const Duration(hours: 6));
        twoDeaths(m * 2);
        expect(IdleTuner.pausedUntil('a'), t.add(const Duration(hours: 6)), reason: 'не длиннее 6 часов');
      });

      test('другая сеть — IDLE снова; другой тип сети — свой счёт', () {
        twoDeaths(m * 2);
        twoDeaths(m * 2);
        expect(IdleTuner.pausedUntil('a'), isNotNull);
        expect(IdleTuner.pausedUntil('b'), isNull, reason: 'другой ящик');
        IdleTuner.network = () => (kind: 'mobile', id: 7);
        expect(IdleTuner.pausedUntil('a'), isNull);
        IdleTuner.network = () => (kind: 'wifi', id: 5);
        expect(IdleTuner.pausedUntil('a'), isNull);
      });

      test('соединение, живущее 3 минуты, — не пауза; полный цикл снимает счёт', () {
        twoDeaths(m * 4); // 80% — 3,2 мин
        twoDeaths(const Duration(seconds: 200));
        expect(IdleTuner.pausedUntil('a'), isNull);
        twoDeaths(m * 2);
        twoDeaths(m * 2);
        expect(IdleTuner.pausedUntil('a'), isNotNull);
        t = t.add(const Duration(hours: 2));
        IdleTuner.survived('a', IdleTuner.minCycle, kind: 'mobile');
        twoDeaths(m * 2);
        expect(IdleTuner.pausedUntil('a'), t.add(const Duration(hours: 1)), reason: 'счёт с начала');
      });

      // Журнал OPPO, Яндекс через VPN (07.12.2026): закрытия видны сразу,
      // push работал — а 2.7.16 выключал его на часы.
      test('закрывают сервер или сеть — паузы нет, цикл до 1,5 минуты', () {
        void closed(Duration lived) {
          IdleTuner.died('a', lived, kind: 'mobile', closed: true);
          IdleTuner.died('a', lived, kind: 'mobile', closed: true);
        }

        closed(m * 2);
        expect(IdleTuner.cycleFor('a'), const Duration(seconds: 96));
        for (var i = 0; i < 4; i++) {
          closed(const Duration(seconds: 70));
        }
        expect(IdleTuner.cycleFor('a'), IdleTuner.minKeepAlive);
        expect(IdleTuner.pausedUntil('a'), isNull);
        expect(IdleTuner.describe('a'), 'mobile 1.5 мин');
      });

      test('среди двух обрывов молчаливый — правила молчаливых (3 минуты, пауза)', () {
        for (var i = 0; i < 2; i++) {
          IdleTuner.died('a', m * 2, kind: 'mobile', closed: true);
          IdleTuner.died('a', m * 2, kind: 'mobile');
        }
        expect(IdleTuner.cycleFor('a'), IdleTuner.minCycle);
        expect(IdleTuner.pausedUntil('a'), t.add(const Duration(hours: 1)));
      });

      test('короткий цикл переживает перезапуск; пауза 2.7.16 (без отметки) — нет', () async {
        IdleTuner.died('a', m * 2, kind: 'mobile', closed: true);
        IdleTuner.died('a', m * 2, kind: 'mobile', closed: true);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final saved = (await SharedPreferences.getInstance()).getString('imap_idle_tuner_v1')!;
        IdleTuner.reset();
        IdleTuner.now = () => t;
        IdleTuner.network = () => (kind: 'mobile', id: 5);
        SharedPreferences.setMockInitialValues({'imap_idle_tuner_v1': saved});
        await IdleTuner.loadForTest();
        expect(IdleTuner.cycleFor('a'), const Duration(seconds: 96));
        // Так сохранял 2.7.16: пауза без «w» — её не продолжаем.
        final old = jsonEncode({
          'a|mobile': {'c': 180, 'x': 130, 'p': t.add(const Duration(hours: 6)).millisecondsSinceEpoch, 'n': 5, 's': 3},
        });
        IdleTuner.reset();
        IdleTuner.now = () => t;
        IdleTuner.network = () => (kind: 'mobile', id: 5);
        SharedPreferences.setMockInitialValues({'imap_idle_tuner_v1': old});
        await IdleTuner.loadForTest();
        expect(IdleTuner.pausedUntil('a'), isNull);
        expect(IdleTuner.cycleFor('a'), IdleTuner.minCycle);
      });

      test('пауза переживает перезапуск процесса', () async {
        twoDeaths(m * 2);
        twoDeaths(m * 2);
        await Future<void>.delayed(const Duration(milliseconds: 20));
        final saved = (await SharedPreferences.getInstance()).getString('imap_idle_tuner_v1');
        IdleTuner.reset();
        IdleTuner.now = () => t;
        IdleTuner.network = () => (kind: 'mobile', id: 5);
        SharedPreferences.setMockInitialValues({'imap_idle_tuner_v1': saved!});
        await IdleTuner.loadForTest();
        expect(IdleTuner.pausedUntil('a'), t.add(const Duration(hours: 1)));
      });
    });
  });

  test('сон компьютера: между минутными тиками больше 3 минут', () {
    expect(BackgroundService.sleptBetweenTicks(const Duration(seconds: 70)), isFalse);
    expect(BackgroundService.sleptBetweenTicks(const Duration(minutes: 3)), isFalse);
    expect(BackgroundService.sleptBetweenTicks(const Duration(minutes: 12)), isTrue);
  });
}

// B3 (ТЗ 7.2, I11): фильтры на сервере — скрипт перед записью сравнивается с
// открытым, чужие правки не пропадают, прежний текст можно вернуть. Сервер
// ManageSieve — на localhost, с настоящим STARTTLS.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/network/certificate_pinning_bridge.dart';
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/backup/backup_service.dart';
import 'package:ogneliss/services/mail/sieve/managesieve_client.dart';
import 'package:ogneliss/services/mail/sieve/sieve_rules.dart';
import 'package:ogneliss/services/mail/sieve/sieve_service.dart';
import 'package:ogneliss/services/net/system_dns.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/untrusted_tls.dart';

/// Сертификат стенда принят человеком.
class _Accept implements CertificatePinningService {
  @override
  bool evaluate(X509Certificate cert, String host, int port) => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Sieve {
  _Sieve({this.version = true});
  final bool version;
  final scripts = <String, String>{};
  String? active;
  final log = <String>[];
  late final ServerSocket _s;
  int get port => _s.port;

  String get _caps => '"IMPLEMENTATION" "test"\r\n"SIEVE" "fileinto imap4flags copy"\r\n"SASL" "PLAIN"\r\n'
      '${version ? '"VERSION" "1.0"\r\n' : ''}';

  Future<void> start() async {
    _s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _s.listen((s) {
      unawaited(s.done.catchError((Object _) => null));
      s.write('$_caps"STARTTLS"\r\nOK\r\n');
      late StreamSubscription<Uint8List> sub;
      sub = s.listen((d) async {
        if (!latin1.decode(d).startsWith('STARTTLS')) return;
        s.write('OK\r\n');
        await s.flush();
        sub.pause();
        final t = await SecureSocket.secureServer(s, untrustedTls());
        unawaited(t.done.catchError((Object _) => null));
        t.write('${_caps}OK\r\n');
        unawaited(_serve(t));
      }, onError: (Object _) {});
    });
  }

  Future<void> _serve(SecureSocket t) async {
    final r = SieveResponseReader();
    t.listen(r.add, onDone: r.close, onError: (Object _) => r.close());
    try {
      while (true) {
        final l = await r.readLine();
        if (l.isEmpty) continue;
        final cmd = l.first.value.toUpperCase();
        String arg(int i) => l[i].value;
        log.add(cmd);
        switch (cmd) {
          case 'LISTSCRIPTS':
            for (final n in scripts.keys) {
              t.write('"$n"${n == active ? ' ACTIVE' : ''}\r\n');
            }
            t.write('OK\r\n');
          case 'GETSCRIPT':
            // Переводы строк — как у сервера, который хранит CRLF.
            final b = utf8.encode(scripts[arg(1)]!.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n'));
            t
              ..write('{${b.length}}\r\n')
              ..add(b)
              ..write('\r\nOK\r\n');
          case 'CHECKSCRIPT' || 'PUTSCRIPT':
            final text = arg(l.length - 1);
            if (text.contains('oops')) {
              t.write('NO "line 2: unknown command oops"\r\n');
            } else {
              if (cmd == 'PUTSCRIPT') scripts[arg(1)] = text;
              t.write('OK\r\n');
            }
          case 'SETACTIVE':
            active = arg(1);
            t.write('OK\r\n');
          default:
            t.write('OK\r\n');
        }
      }
    } catch (_) {}
  }

  Future<void> close() async => _s.close();
}

SieveRule _r(String v, {bool on = true}) =>
    SieveRule(name: v, enabled: on, field: SieveField.from, value: v, action: SieveAction.markRead);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final acc = AccountModel(
      id: 'a1', type: AccountType.imap, email: 'me@example.com', displayName: '', username: 'me', createdAt: DateTime(2027));
  late SharedPreferences prefs;
  late SieveService svc;
  late _Sieve srv;

  Future<void> up({bool version = true}) async {
    srv = _Sieve(version: version);
    await srv.start();
    addTearDown(srv.close);
    await svc.setServer(acc, 'localhost', srv.port);
  }

  setUp(() async {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret'});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    svc = SieveService(SecureStorageService(), prefs);
    CertificatePinningBridge.instance = _Accept();
  });
  tearDown(() {
    CertificatePinningBridge.instance = null;
    SieveService.lookup = SystemDns.lookup;
  });

  List<String> values() => [for (final r in SieveRules.parse(srv.scripts[srv.active]!).rules) r.value];

  group('слияние правил', () {
    final (a, b, c, d) = (_r('a'), _r('b'), _r('c'), _r('d'));
    List<String>? merge(List<SieveRule> base, List<SieveRule> mine, List<SieveRule> theirs) =>
        SieveRules.merge(base, mine, theirs)?.map((r) => '${r.value}${r.enabled ? '' : '-'}').toList();

    test('там не меняли — моё', () => expect(merge([a, b], [b, a], [a, b]), ['b', 'a']));
    test('добавили и там, и здесь', () => expect(merge([a], [a, b], [a, c]), ['a', 'c', 'b']));
    test('одинаковое правило не дублируется', () => expect(merge([a], [a, b], [a, b]), ['a', 'b']));
    test('правка — на своём месте', () {
      expect(merge([a, b], [_r('a', on: false), b], [d, a, b]), ['d', 'a-', 'b']);
    });
    test('удалили здесь, добавили там', () => expect(merge([a, b], [b], [a, b, c]), ['b', 'c']));
    test('удалили и там, и здесь', () => expect(merge([a, b], [b], [b, c]), ['b', 'c']));
    test('то же правило изменили и там — решать человеку', () {
      expect(merge([a, b], [_r('a', on: false), b], [_r('a2'), b]), isNull);
    });
  });

  test('правила из веб-почты и с другого устройства остаются, новое — добавляется', () async {
    await up();
    srv
      ..scripts['main'] = 'require ["fileinto"];\nif true { fileinto "Work"; }\n'
      ..active = 'main';
    final st = await svc.load(acc);
    // Пока открыт экран: другое устройство добавило правило, веб-почта — своё.
    srv.scripts['main'] =
        SieveRules.build([_r('other@x.ru')], 'require ["fileinto"];\nif true { fileinto "New"; }', {'imap4flags'});
    await svc.saveRules(acc, st, [_r('mine@x.ru')]);
    expect(values(), ['other@x.ru', 'mine@x.ru']);
    expect(srv.scripts['main'], contains('fileinto "New"'));
    expect(srv.log.indexOf('CHECKSCRIPT'), allOf(greaterThan(0), lessThan(srv.log.indexOf('PUTSCRIPT'))));
  });

  test('то же правило изменили в другом месте — на сервер ничего не записано', () async {
    await up();
    srv
      ..scripts['main'] = SieveRules.build([_r('a@x.ru')], '', {'imap4flags'})
      ..active = 'main';
    final st = await svc.load(acc);
    srv.scripts['main'] = SieveRules.build([_r('b@x.ru')], '', {'imap4flags'});
    await expectLater(svc.saveRules(acc, st, [_r('a@x.ru', on: false)]),
        throwsA(isA<SieveException>().having((e) => e.code, 'code', SieveService.changed)));
    expect(srv.log, isNot(contains('PUTSCRIPT')));
    expect(values(), ['b@x.ru']);
  });

  test('скрипт целиком: изменён извне — спросить; прежний текст сохраняется', () async {
    await up();
    srv
      ..scripts['main'] = 'keep;\n'
      ..active = 'main';
    final st = await svc.load(acc);
    // Только переводы строк (сервер отдаёт CRLF) — не изменение.
    await svc.saveRaw(acc, st, 'stop;\n');
    expect(srv.scripts['main'], 'stop;\n');
    final changed = throwsA(isA<SieveException>().having((e) => e.code, 'code', SieveService.changed));
    await expectLater(svc.saveRaw(acc, st, 'discard;\n'), changed);
    await svc.saveRaw(acc, st, 'discard;\n', force: true);
    expect(srv.scripts['main'], 'discard;\n');
    expect([for (final v in svc.previous('a1')) v.text.trim()], ['stop;', 'keep;']);
  });

  test('активным стал другой скрипт — он цел, даже если записать свой', () async {
    await up();
    srv
      ..scripts.addAll({'main': 'keep;', 'vacation': 'stop;'})
      ..active = 'main';
    final st = await svc.load(acc);
    srv.active = 'vacation';
    await expectLater(svc.saveRaw(acc, st, 'discard;'), throwsA(isA<SieveException>()));
    await svc.saveRaw(acc, st, 'discard;', force: true);
    expect(srv.scripts, {'main': 'discard;', 'vacation': 'stop;'});
    expect(srv.active, 'main');
  });

  test('ошибка в скрипте — причина от сервера, скрипт прежний', () async {
    for (final version in [true, false]) {
      await up(version: version);
      srv
        ..scripts['main'] = 'keep;'
        ..active = 'main';
      final st = await svc.load(acc);
      await expectLater(svc.saveRaw(acc, st, 'keep;\noops;'),
          throwsA(isA<SieveException>().having((e) => e.message, 'message', contains('line 2'))));
      expect(srv.scripts['main'], 'keep;');
      expect(srv.log.contains('CHECKSCRIPT'), version, reason: 'без VERSION команды нет — проверяет сама запись');
    }
  });

  test('первое правило: скрипта нет — создаётся и включается', () async {
    await up();
    await svc.saveRules(acc, await svc.load(acc), [_r('a@x.ru')]);
    expect(srv.active, SieveRules.defaultScriptName);
    expect(svc.previous('a1'), isEmpty);
  });

  test('прежних версий — не больше пяти, в резервную копию не попадают', () async {
    await up();
    srv
      ..scripts['main'] = 'keep; # 0'
      ..active = 'main';
    for (var i = 1; i < 8; i++) {
      await svc.saveRaw(acc, await svc.load(acc), 'keep; # $i');
    }
    expect([for (final v in svc.previous('a1')) v.text], [for (var i = 6; i > 1; i--) 'keep; # $i']);
    expect(BackupService.isServiceKey('${SieveService.prevPrefix}a1'), isTrue);
  });

  test('адрес из DNS — только подсказка', () async {
    SieveService.lookup = (q) async {
      expect(q.single.name, '_sieve._tcp.example.com');
      return [
        [const DnsRecord(DnsType.srv, 'filters.example.net', port: 4190)]
      ];
    };
    expect(await svc.suggest(acc), (host: 'filters.example.net', port: 4190));
    expect(svc.hostOf(acc), 'imap.example.com');
    expect(svc.hasOwnServer(acc), isFalse);
    SieveService.lookup = (_) async => throw const SocketException('x');
    expect(await svc.suggest(acc), isNull);
  });
}

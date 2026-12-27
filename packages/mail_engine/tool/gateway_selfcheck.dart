// Проверка самой проверки шлюза (bin/connect_test.dart) на поддельном шлюзе
// в этом компьютере: каждый способ соединения, распаковка сжатого отказа,
// понятная ошибка сертификата. WinHTTP и русская Windows PowerShell есть
// только на Windows — поэтому запускается там
// (.github/workflows/gateway-check.yml). Заодно печатает приветствие TLS
// каждого способа: по нему анти-бот шлюз и различает программы.
//
//   cd packages/mail_engine
//   dart run tool/gateway_selfcheck.dart
//
// Нужен openssl в PATH (сертификат создаётся на время проверки).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mail_engine/mail_engine.dart';

const _page = '<!DOCTYPE html><html><body><h1>Forbidden</h1><p>IP: 192.0.2.7</p>'
    '<p>If you are not a bot, please copy the report and send it to our support team.</p></body></html>';

final _hello = <String, Set<String>>{};
var _failed = 0;

Future<void> main() async {
  final dir = await Directory.systemTemp.createTemp('ogn_gw');
  try {
    final ctx = await _certificate(dir);
    final ways = [
      if (Platform.isWindows) ...['winhttp', 'winhttp-h2', 'winhttp-tls12'],
      'curl',
      'dart-case',
      'dart',
    ];
    // Способы независимы (у каждого свой шлюз) — проверяются одновременно.
    await Future.wait([for (final way in ways) _checkWay(way, await _gateway(ctx, way))]);
    stdout.writeln('\nПриветствие TLS (ClientHello):');
    _hello.forEach((way, hellos) {
      for (final h in hellos) {
        stdout.writeln('$way\n$h');
      }
    });
    if (Platform.isWindows) await _script(await _gateway(ctx, 'script'));
  } finally {
    try {
      dir.deleteSync(recursive: true);
    } catch (_) {}
  }
  stdout.writeln(_failed == 0 ? '\nВсё верно.' : '\nОшибок: $_failed');
  exit(_failed == 0 ? 0 : 1);
}

Future<void> _checkWay(String way, int port) async {
  final [pass, refused, cert] = await Future.wait([
    _run(port, ['--as', 'iphone', '--via', way, '--insecure']),
    _run(port, ['--as', 'windows', '--via', way, '--insecure']),
    _run(port, ['--as', 'iphone', '--via', way]),
  ]);
  _expect('$way: шлюз пропустил — папки получены', pass.exitCode == 0 && pass.out.contains('(inbox, id 5)'), pass);
  _expect('$way: отказ читается, хотя пришёл сжатым',
      refused.exitCode == 1 && refused.out.contains('If you are not a bot') && refused.out.contains('403 POST'), refused);
  _expect('$way: сертификат назван причиной', cert.exitCode == 1 && cert.out.contains('не подтверждён'), cert);
  for (final r in [pass, refused, cert]) {
    _expect('$way: без управляющих символов', !RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f]').hasMatch(r.out), r);
  }
}

typedef _Result = ({int exitCode, String out});

Future<_Result> _run(int port, List<String> args) async {
  final r = await Process.run(
    Platform.resolvedExecutable,
    ['run', 'bin/connect_test.dart', '--email', 'ivanov@corp.example', '--server', '127.0.0.1:$port', '--quiet', ...args],
    environment: {'OGN_PASSWORD': 'secret', 'NO_PROXY': '127.0.0.1', 'no_proxy': '127.0.0.1'},
    stdoutEncoding: utf8,
    stderrEncoding: utf8,
  );
  return (exitCode: r.exitCode, out: '${r.stdout}\n${r.stderr}');
}

/// Скрипт владельца — в Windows PowerShell 5.1, как у него.
Future<void> _script(int port) async {
  Future<_Result> ps(List<String> extra) async {
    final r = await Process.run(
      'powershell',
      [
        ...['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', r'..\..\scripts\check_gateway.ps1'],
        ...['-Email', 'ivanov@corp.example', '-Server', '127.0.0.1:$port', '-Domain', 'CORP', '-Pause', '0'],
        ...extra,
      ],
      environment: {'OGN_PASSWORD': 'secret'},
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
    return (exitCode: r.exitCode, out: '${r.stdout}\n${r.stderr}');
  }

  final [all, cert] = await Future.wait([ps(['-Insecure']), ps(const [])]);
  stdout.writeln(all.out.substring(all.out.indexOf('===== Итог').clamp(0, all.out.length)));
  _expect('скрипт: таблица и вывод', RegExp(r'Почта iPhone\s+winhttp\s+ПОДКЛЮЧИЛОСЬ').hasMatch(all.out) &&
      RegExp(r'Почта Windows\s+winhttp\s+отказ 403').hasMatch(all.out), all);
  _expect('скрипт: без -Insecure останавливается сразу и говорит, что делать',
      cert.out.contains('-Insecure') && '===== Почта'.allMatches(cert.out).length == 1, cert);
}

void _expect(String what, bool ok, _Result r) {
  stdout.writeln('${ok ? '✓' : '✗'} $what');
  if (ok) return;
  _failed++;
  stdout.writeln('--- код ${r.exitCode}\n${r.out}\n---');
}

Future<SecurityContext> _certificate(Directory dir) async {
  final key = '${dir.path}${Platform.pathSeparator}k.pem', crt = '${dir.path}${Platform.pathSeparator}c.pem';
  final made = await Process.run('openssl', [
    ...['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '2', '-keyout', key, '-out', crt],
    ...['-subj', '/CN=127.0.0.1', '-addext', 'subjectAltName=IP:127.0.0.1'],
  ], environment: {
    'MSYS_NO_PATHCONV': '1',
  });
  if (made.exitCode != 0) throw StateError('openssl: ${made.stderr}');
  return SecurityContext()
    ..useCertificateChain(crt)
    ..usePrivateKey(key);
}

/// Поддельный шлюз: OPTIONS пропускает всем, команды — только «iPhone»,
/// остальным — сжатая страница 403. Перед ним — посредник, который
/// записывает приветствие TLS и передаёт байты дальше.
Future<int> _gateway(SecurityContext ctx, String way) async {
  final server = await HttpServer.bindSecure('127.0.0.1', 0, ctx);
  server.listen((rq) async {
    await rq.drain<void>();
    final rs = rq.response..headers.removeAll('x-frame-options');
    rs.headers.set('server', 'nginx');
    if (rq.method == 'OPTIONS') {
      rs.headers.set('MS-ASProtocolVersions', '14.1,16.0,16.1');
      await rs.close();
      return;
    }
    final iphone = (rq.headers.value('user-agent') ?? '').startsWith('Apple-iPhone');
    var body = iphone
        ? _wbxml(provision: (rq.uri.queryParameters['Cmd'] ?? '') == 'Provision')
        : Uint8List.fromList(utf8.encode(_page));
    if ((rq.headers.value('accept-encoding') ?? '').contains('gzip')) {
      body = Uint8List.fromList(gzip.encode(body));
      rs.headers.set('content-encoding', 'gzip');
    }
    rs.statusCode = iphone ? 200 : 403;
    rs.headers.set('content-type', iphone ? 'application/vnd.ms-sync.wbxml' : 'text/html');
    rs.contentLength = body.length;
    rs.add(body);
    await rs.close();
  });
  final relay = await ServerSocket.bind('127.0.0.1', 0);
  relay.listen((client) async {
    final upstream = await Socket.connect('127.0.0.1', server.port);
    var first = true;
    client.listen((data) {
      if (first) {
        first = false;
        (_hello[way] ??= {}).add(_describeHello(data));
      }
      upstream.add(data);
    }, onDone: upstream.destroy, onError: (_) => upstream.destroy());
    upstream.listen(client.add, onDone: client.destroy, onError: (_) => client.destroy());
    for (final s in [client, upstream]) {
      unawaited(s.done.catchError((_) => null));
    }
  });
  return relay.port;
}

Uint8List _wbxml({required bool provision}) {
  final WbxmlElement root;
  if (provision) {
    root = WbxmlElement(name: 'Provision', namespace: 'Provision')..addChild('Status', text: '1');
    root.addChild('Policies').addChild('Policy')
      ..addChild('PolicyType', text: 'MS-EAS-Provisioning-WBXML')
      ..addChild('Status', text: '1')
      ..addChild('PolicyKey', text: '1234567');
  } else {
    root = WbxmlElement(name: 'FolderSync', namespace: 'FolderHierarchy')
      ..addChild('Status', text: '1')
      ..addChild('SyncKey', text: '1');
    root.addChild('Changes')
      ..addChild('Count', text: '1')
      ..addChild('Add').children.addAll([
        for (final (k, v) in const [('ServerId', '5'), ('ParentId', '0'), ('DisplayName', 'Inbox'), ('Type', '2')])
          WbxmlElement(name: k, namespace: 'FolderHierarchy', text: v),
      ]);
  }
  return WbxmlEncoder().encode(WbxmlDocument(root: root));
}

/// Версии, шифры, расширения и ALPN из ClientHello — то, из чего
/// складываются отпечатки JA3 и JA4. GREASE (0x?a?a) отмечен «G».
String _describeHello(Uint8List d) {
  try {
    final b = ByteData.sublistView(d);
    String hex(int v) => (v & 0x0f0f) == 0x0a0a ? 'G' : v.toRadixString(16).padLeft(4, '0');
    var p = 5 + 4 + 2 + 32;
    p += 1 + d[p];
    final cl = b.getUint16(p);
    final ciphers = [for (var i = p + 2; i < p + 2 + cl; i += 2) hex(b.getUint16(i))];
    p += 2 + cl;
    p += 1 + d[p];
    final end = p + 2 + b.getUint16(p);
    p += 2;
    final ext = <String>[], alpn = <String>[], versions = <String>[];
    while (p + 4 <= end) {
      final type = b.getUint16(p), len = b.getUint16(p + 2), at = p + 4;
      ext.add(hex(type));
      if (type == 16) {
        for (var i = at + 2; i < at + len; i += 1 + d[i]) {
          alpn.add(ascii.decode(d.sublist(i + 1, i + 1 + d[i])));
        }
      }
      if (type == 43) {
        for (var i = at + 1; i < at + len; i += 2) {
          versions.add(hex(b.getUint16(i)));
        }
      }
      p = at + len;
    }
    return '  версии: ${versions.isEmpty ? hex(b.getUint16(9)) : versions.join(' ')}; ALPN: ${alpn.isEmpty ? 'нет' : alpn.join(' ')}\n'
        '  шифры: ${ciphers.join(' ')}\n'
        '  расширения: ${ext.join(' ')}';
  } catch (e) {
    return '  не разобрано: $e';
  }
}

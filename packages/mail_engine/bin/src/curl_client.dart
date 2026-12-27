// HTTP-клиент для connect_test через curl из системы (12.12.2026): тот же
// движок и те же запросы, но соединение и TLS — не Dart.
//
// Зачем: анти-бот шлюз перед Exchange различает клиентов по отпечатку TLS.
// В Windows 10 и 11 встроенный curl.exe работает через Schannel — тот же
// TLS, что у Почты Windows и Outlook, но с другим приветствием (ALPN), чем у
// WinHTTP — её проверяет winhttp_client.dart. Шлюз пропускает curl и не
// пропускает Dart с теми же заголовками — значит, дело в сетевом стеке, а не
// в том, кем приложение представляется.
//
// Заголовки (с паролем) передаются curl файлом (-H @файл), а не в командной
// строке; временная папка удаляется после каждого запроса.

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'body_decoder.dart';

class CurlClient extends http.BaseClient {
  CurlClient(this.exe, {this.insecure = false});

  final String exe;
  final bool insecure;

  /// Первая строка `curl --version`: какой TLS у этого curl (Schannel,
  /// SecureTransport, OpenSSL…). null — curl не запускается.
  static Future<String?> version(String exe) async {
    try {
      final r = await Process.run(exe, const ['--version']);
      if (r.exitCode != 0) return null;
      return (r.stdout as String).split('\n').first.trim();
    } catch (_) {
      return null;
    }
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().toBytes();
    final dir = await Directory.systemTemp.createTemp('ogn_curl');
    try {
      final sep = Platform.pathSeparator;
      final hdrIn = File('${dir.path}${sep}h.txt');
      final bodyIn = File('${dir.path}${sep}in.bin');
      final out = File('${dir.path}${sep}out.bin');
      final hdrOut = File('${dir.path}${sep}hout.txt');
      final lines = <String>[
        for (final e in request.headers.entries)
          if (e.value.isNotEmpty) '${e.key}: ${e.value}',
        // Своих заголовков curl не добавляет: Accept и Expect у Почты
        // Windows не такие, а без User-Agent запрос уходит совсем без него.
        if (!request.headers.keys.any((k) => k.toLowerCase() == 'user-agent') ||
            request.headers.entries.any((e) => e.key.toLowerCase() == 'user-agent' && e.value.isEmpty))
          'User-Agent:',
        if (!request.headers.keys.any((k) => k.toLowerCase() == 'accept')) 'Accept:',
        'Expect:',
      ];
      await hdrIn.writeAsString('${lines.join('\r\n')}\r\n');
      final args = <String>[
        '-sS',
        '--http1.1',
        '-X', request.method,
        '-H', '@${hdrIn.path}',
        '-o', out.path,
        '-D', hdrOut.path,
        '--max-time', '120',
        if (insecure) '-k',
      ];
      if (body.isNotEmpty) {
        await bodyIn.writeAsBytes(body);
        args.addAll(['--data-binary', '@${bodyIn.path}']);
      }
      args.add(request.url.toString());
      final r = await Process.run(exe, args, stdoutEncoding: null, stderrEncoding: null);
      if (r.exitCode != 0) {
        final err = printable(decodeConsole(r.stderr as List<int>)).trim();
        // 60 — сертификат; Schannel на неизвестный ЦС отвечает и кодом 35.
        if (r.exitCode == 60 || RegExp(r'SEC_E_(UNTRUSTED_ROOT|CERT_|WRONG_PRINCIPAL)|CERT_TRUST|0x800B01').hasMatch(err)) {
          throw http.ClientException('$certificateRefused (curl ${r.exitCode}: $err)', request.url);
        }
        throw http.ClientException('curl ($exe), код ${r.exitCode}: ${err.isEmpty ? 'без текста' : err}', request.url);
      }
      // В файле заголовков может быть несколько ответов (100 Continue,
      // CONNECT прокси) — берём последний.
      final raw = hdrOut.existsSync() ? latin1.decode(await hdrOut.readAsBytes()) : '';
      final blocks = raw.split(RegExp(r'\r?\n\r?\n')).where((b) => b.trimLeft().startsWith('HTTP/')).toList();
      if (blocks.isEmpty) throw http.ClientException('curl: нет ответа сервера', request.url);
      final head = blocks.last.trim().split(RegExp(r'\r?\n'));
      final status = RegExp(r'^HTTP/\S+\s+(\d{3})\s*(.*)$').firstMatch(head.first);
      if (status == null) throw http.ClientException('curl: непонятный ответ «${head.first}»', request.url);
      final headers = parseHeaderLines(head.skip(1));
      final bytes = decodeBody(headers, out.existsSync() ? await out.readAsBytes() : <int>[]);
      return http.StreamedResponse(
        Stream.value(bytes),
        int.parse(status.group(1)!),
        contentLength: bytes.length,
        request: request,
        headers: headers,
        reasonPhrase: status.group(2),
      );
    } finally {
      try {
        await dir.delete(recursive: true);
      } catch (_) {}
    }
  }
}

/// Запоминает последний отказ сервера (код, Server, начало текста) — чтобы
/// отличить страницу шлюза («If you are not a bot») от ответа Exchange.
/// Пустой User-Agent убирает из запроса совсем (--ua none).
class RecordingClient extends http.BaseClient {
  RecordingClient(this.inner);

  final http.Client inner;
  String? lastRefusal;

  /// Последняя ошибка соединения (сертификат, нет сети).
  String? lastFailure;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final ua = request.headers.entries.where((e) => e.key.toLowerCase() == 'user-agent').toList();
    if (ua.isNotEmpty && ua.first.value.isEmpty && inner is! CurlClient) request.headers.remove(ua.first.key);
    final http.StreamedResponse resp;
    try {
      resp = await inner.send(request);
    } catch (e) {
      lastFailure = '$e';
      rethrow;
    }
    if (resp.statusCode < 400) return resp;
    final bytes = await resp.stream.toBytes();
    final text = printable(utf8.decode(bytes.take(4000).toList(), allowMalformed: true))
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final server = resp.headers['server'];
    lastRefusal = '${resp.statusCode} ${request.method} ${request.url.path}'
        '${server == null ? '' : ', Server: $server'}'
        '${text.isEmpty ? '' : ', текст: «${text.length > 160 ? '${text.substring(0, 160)}…' : text}»'}';
    return http.StreamedResponse(Stream.value(bytes), resp.statusCode,
        contentLength: bytes.length, request: request, headers: resp.headers, reasonPhrase: resp.reasonPhrase);
  }

  @override
  void close() => inner.close();
}

/// TLS Dart, но имена заголовков — как их задал движок («User-Agent»,
/// «MS-ASProtocolVersion»): IOClient пишет их строчными («user-agent»), а
/// почтовые программы и curl — как есть. Если шлюз пропускает этот режим и
/// не пропускает обычный Dart — ему важен регистр заголовков, а не TLS.
class PreserveCaseClient extends http.BaseClient {
  PreserveCaseClient(this.hc);

  final HttpClient hc;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().toBytes();
    final rq = await hc.openUrl(request.method, request.url);
    rq
      ..followRedirects = request.followRedirects
      ..maxRedirects = request.maxRedirects
      ..persistentConnection = request.persistentConnection;
    request.headers.forEach((k, v) => rq.headers.set(k, v, preserveHeaderCase: true));
    if (body.isNotEmpty) {
      rq.contentLength = body.length;
      rq.add(body);
    }
    final rs = await rq.close();
    final headers = <String, String>{};
    rs.headers.forEach((k, v) => headers[k] = v.join(','));
    return http.StreamedResponse(
      rs,
      rs.statusCode,
      contentLength: rs.contentLength < 0 ? null : rs.contentLength,
      request: request,
      headers: headers,
      isRedirect: rs.isRedirect,
      persistentConnection: rs.persistentConnection,
      reasonPhrase: rs.reasonPhrase,
    );
  }

  @override
  void close() => hc.close();
}

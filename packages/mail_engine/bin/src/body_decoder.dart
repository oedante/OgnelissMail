// Общее для CurlClient и WinHttpClient (connect_test): разбор заголовков и
// распаковка ответа. HttpClient из dart:io распаковывает gzip сам, а curl и
// WinHTTP отдают байты как есть: страница отказа шлюза приходила сжатой, и в
// консоль Windows вместо текста шли двоичные символы (27.12.2026).

import 'dart:convert';
import 'dart:io';

/// Начало текста ошибки, когда Windows не доверяет сертификату сервера.
/// По нему check_gateway.ps1 отличает сертификат от ответа шлюза.
const certificateRefused = 'Сертификат сервера не подтверждён';

/// «Имя: значение» построчно; повторы (Set-Cookie) — через запятую.
Map<String, String> parseHeaderLines(Iterable<String> lines) {
  final headers = <String, String>{};
  for (final l in lines) {
    final i = l.indexOf(':');
    if (i <= 0) continue;
    final k = l.substring(0, i).trim().toLowerCase();
    final v = l.substring(i + 1).trim();
    headers[k] = headers.containsKey(k) ? '${headers[k]}, $v' : v;
  }
  return headers;
}

/// Снимает Content-Encoding. Не распаковалось — байты как пришли.
List<int> decodeBody(Map<String, String> headers, List<int> bytes) {
  final encoding = (headers['content-encoding'] ?? '').toLowerCase().trim();
  if (bytes.isEmpty || encoding.isEmpty || encoding == 'identity') return bytes;
  List<int>? out;
  try {
    if (encoding.contains('gzip')) out = gzip.decode(bytes);
  } catch (_) {}
  if (encoding == 'deflate') {
    // «deflate» серверы шлют и с заголовком zlib, и без него.
    for (final raw in const [false, true]) {
      try {
        out = ZLibCodec(raw: raw).decode(bytes);
        break;
      } catch (_) {}
    }
  }
  if (out == null) return bytes;
  headers.remove('content-encoding');
  headers['content-length'] = '${out.length}';
  return out;
}

/// Текст для консоли: управляющие символы портят окно Windows.
String printable(String text) => text.replaceAll(RegExp(r'[\x00-\x1f\x7f-\x9f]+'), ' ');

/// Сообщение программы Windows: UTF-8 или кодовая страница системы. Русский
/// текст curl о сертификате не в UTF-8 обрывал проверку ошибкой
/// «FormatException: Missing extension byte» (27.12.2026).
String decodeConsole(List<int> bytes) {
  try {
    return utf8.decode(bytes);
  } on FormatException {
    try {
      return systemEncoding.decode(bytes);
    } catch (_) {
      return String.fromCharCodes(bytes.where((b) => b >= 32 && b < 127));
    }
  }
}

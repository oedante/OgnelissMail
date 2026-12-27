// lib/core/utils/encoded_words.dart
// Имена и темы из заголовков, в которых почтовый шлюз разрезал
// закодированное слово RFC 2047 переносом строки (замечание владельца
// 12.11.2026: получатель «Олег Рябини? ?utf8?QD0=BD?=» вместо «Олег
// Рябинин»).
//
// Шлюз переносит длинный заголовок по ширине, не глядя на слова:
//   To: "=?utf8?Q?=D0=9E=D0=BB…=D0=B8?
//   \t= =?utf8?Q?=D0=BD?=" <o@example.ru>
// Конец слова «?=» оказался на двух строках. Сервер IMAP отдаёт имя одной
// строкой («…=D0=B8? = =?utf8?Q?=D0=BD?=»), а разбор почты принимает за конец
// первого слова «?=» внутри начала второго («Q?=D0») — выходит «Олег
// Рябини?  =?utf8?QD0=BD?=» (enough_mail 3: «Олег Рябини? = =?utf8?QD0=BD?=»).
// Для файлов .eml то же чинит
// EmlReader.repairEncodedWords по сырым заголовкам; здесь — по уже
// разобранной строке: из конверта IMAP сырого заголовка нет, и такие имена
// уже лежат в базе.

import 'dart:convert';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' show MailCodec;

import 'charset_handler.dart';

/// След разрезанного слова в кодировке Q: «?», пробелы и остаток второго
/// слова без «?=» после «Q» («=?utf8?QD0=BD?=»; знак «=» в начале мог
/// потеряться при чистке имени). enough_mail 3 оставляет и «=» конца
/// первого слова: «…? = =?utf8?QD0=BD?=» (2.1 — «…?  =?utf8?QD0=BD?=»).
final _brokenQ = RegExp(r'\?(?:\s*=)?\s+=?\?([A-Za-z0-9_\-]+)\?[Qq]([0-9A-Fa-f]{2}[^?\s]*)\?=');

/// Конец слова, разорванный пробелами: «…? =» перед следующим словом или
/// концом строки.
final _splitEnd = RegExp(r'\?\s+=(?=\s*(?:=\?|$))');

Uint8List _qBytes(String text) {
  final out = BytesBuilder();
  var i = 0;
  while (i < text.length) {
    final c = text[i];
    if (c == '=' && i + 2 < text.length) {
      final v = int.tryParse(text.substring(i + 1, i + 3), radix: 16);
      if (v != null) {
        out.addByte(v);
        i += 3;
        continue;
      }
    }
    out.addByte(c == '_' ? 0x20 : (c.codeUnitAt(0) & 0xFF));
    i++;
  }
  return out.takeBytes();
}

/// Закодированное слово RFC 2047.
final _word = RegExp(r'=\?([^?\s*]+)(?:\*[^?\s]*)?\?([bBqQ])\?([^?]*)\?=');

/// Заголовок с закодированными словами → текст. Пробел между двумя такими
/// словами — не часть текста (RFC 2047, 6.2), в том числе когда одно в B, а
/// другое в Q: enough_mail склеивает только одинаковые, и в теме появлялся
/// лишний пробел. Соседние слова одной кодировки раскодируются вместе:
/// буква, разрезанная между ними, не портится.
String decodeEncodedWords(String v) {
  final words = _word.allMatches(v).toList();
  if (words.isEmpty) return v;
  final out = StringBuffer();
  final bytes = BytesBuilder();
  var charset = '';
  void flush() {
    if (bytes.isNotEmpty) out.write(CharsetHandler.decode(bytes.takeBytes(), charset));
  }

  var end = 0;
  try {
    for (final (i, m) in words.indexed) {
      final gap = v.substring(end, m.start);
      final joined = i > 0 && gap.trim().isEmpty;
      final cs = m.group(1)!.toLowerCase();
      if (!joined || cs != charset) flush();
      if (!joined) out.write(gap);
      charset = cs;
      final text = m.group(3)!;
      bytes.add(m.group(2)!.toLowerCase() == 'q' ? _qBytes(text) : base64Decode(base64.normalize(text.trim())));
      end = m.end;
    }
    flush();
    out.write(v.substring(end));
    final text = out.toString();
    if (!text.contains('\uFFFD')) return text;
  } catch (_) {
    // Непонятная запись — как умеет библиотека почты.
  }
  return MailCodec.decodeHeader(v) ?? v;
}

/// Текст заголовка (имя, тема) с восстановленными разрезанными словами.
/// Строка без их следов возвращается как есть.
String repairEncodedWordText(String s) {
  if (!s.contains('?=')) return s;
  var out = s;
  for (var n = 0; n < 8; n++) {
    final m = _brokenQ.firstMatch(out);
    if (m == null) break;
    String tail;
    try {
      tail = CharsetHandler.decode(_qBytes('=${m.group(2)}'), m.group(1)!.toLowerCase());
    } catch (_) {
      break;
    }
    if (tail.contains('�')) break;
    out = out.replaceRange(m.start, m.end, tail);
  }
  // Слово осталось нераскодированным (кодировка B: конец слова разорван, а
  // второго «?=» внутри нет) — собрать конец и раскодировать заново.
  // Только если конец действительно собран: enough_mail 3 раскодирует и
  // несобранную строку, молча теряя её конец («Оле» вместо имени).
  if (out.contains('=?') && out.contains('?=')) {
    final joined = out.replaceAll(_splitEnd, '?=');
    if (joined != out) {
      try {
        final d = MailCodec.decodeHeader(joined);
        if (d != null && d.isNotEmpty && !d.contains('�') && !d.contains('=?')) out = d;
      } catch (_) {}
    }
  }
  return out;
}

/// Имя из заголовка для показа и хранения: восстановленное; с остатками
/// закодированных слов или битыми буквами — null (подставится имя из
/// контактов или адрес).
String? repairedDisplayName(String? name) {
  if (name == null) return null;
  final r = repairEncodedWordText(name);
  if (r.contains('�') || hasEncodedWordLeftovers(r)) return null;
  return r;
}

/// В тексте остались куски закодированных слов («=?utf8?Q», «?utf8?QD0=BD?=»).
bool hasEncodedWordLeftovers(String s) =>
    s.contains('?=') && RegExp(r'\?[A-Za-z0-9_\-]+\?[QqBb]').hasMatch(s);

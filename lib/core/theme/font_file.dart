// lib/core/theme/font_file.dart
//
// Файл шрифта TTF или OTF: проверка до загрузки и название (26.12.2026,
// «Свой шрифт»). Проверяется, что таблицы лежат внутри файла и есть
// обязательные: обрезанный или чужой файл в интерфейс не попадает.

import 'dart:convert';
import 'dart:typed_data';

class FontFile {
  /// Название из файла («PT Sans Caption»); null — не записано.
  final String? name;

  /// Семейство («PT Sans») — под этим именем шрифт знают письма, Outlook и
  /// браузеры; null — не записано.
  final String? family;
  const FontFile._(this.name, this.family);

  static const _required = {'cmap', 'head', 'hhea', 'hmtx', 'maxp'};

  /// null — не шрифт TTF или OTF либо файл повреждён.
  static FontFile? parse(Uint8List bytes) {
    try {
      final d = ByteData.sublistView(bytes);
      final version = d.getUint32(0);
      // TrueType, «true» (Apple) и OpenType с контурами CFF.
      if (version != 0x00010000 && version != 0x74727565 && version != 0x4F54544F) return null;
      final count = d.getUint16(4);
      final tables = <String, (int, int)>{};
      for (var i = 0; i < count; i++) {
        final at = 12 + i * 16;
        final offset = d.getUint32(at + 8), length = d.getUint32(at + 12);
        if (offset + length > bytes.length) return null;
        tables[latin1.decode(bytes.sublist(at, at + 4))] = (offset, length);
      }
      if (!_required.every(tables.containsKey)) return null;
      if (!const ['glyf', 'CFF ', 'CFF2'].any(tables.containsKey)) return null;
      final n = tables['name'];
      final names = n == null ? const <int, String>{} : _names(bytes, d, n.$1);
      return FontFile._(names[4] ?? names[1], names[1] ?? names[4]);
    } catch (_) {
      return null;
    }
  }

  /// Полное название (4) и семейство (1): Windows — UTF-16, старые шрифты
  /// Mac — однобайтное.
  static Map<int, String> _names(Uint8List bytes, ByteData d, int at) {
    try {
      final count = d.getUint16(at + 2);
      final strings = at + d.getUint16(at + 4);
      final found = <int, String>{};
      for (var i = 0; i < count; i++) {
        final r = at + 6 + i * 12;
        final platform = d.getUint16(r), language = d.getUint16(r + 4), id = d.getUint16(r + 6);
        if (id != 1 && id != 4) continue;
        final from = strings + d.getUint16(r + 10), length = d.getUint16(r + 8);
        final text = platform == 1
            ? latin1.decode(bytes.sublist(from, from + length))
            : String.fromCharCodes([for (var j = 0; j + 1 < length; j += 2) d.getUint16(from + j)]);
        // Английское название Windows — важнее остальных.
        if (platform == 3 && language == 0x409) {
          found[id] = text;
        } else {
          found.putIfAbsent(id, () => text);
        }
      }
      return {
        for (final e in found.entries)
          if (e.value.trim().isNotEmpty) e.key: e.value.trim(),
      };
    } catch (_) {
      return const {};
    }
  }
}

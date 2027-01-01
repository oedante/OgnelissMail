// Поля паролей (ревизия 2027, этап 2, MASVS): открытый «глазом» пароль —
// обычный текст для клавиатуры, и без enableSuggestions: false она запоминала
// бы его в своём словаре.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('поле, где пароль можно показать, не отдаёт его словарю клавиатуры', () {
    final bad = <String>[];
    var seen = 0;
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final m = RegExp(r'obscureText:\s*([^,)]+)').firstMatch(lines[i]);
        if (m == null || m[1]!.trim() == 'true') continue;
        seen++;
        final near = lines.sublist(i < 8 ? 0 : i - 8, i + 9 > lines.length ? lines.length : i + 9).join(' ');
        if (!near.contains('enableSuggestions: false') || !near.contains('autocorrect: false')) {
          bad.add('${f.path}:${i + 1}');
        }
      }
    }
    expect(seen, greaterThanOrEqualTo(6));
    expect(bad, isEmpty);
  });
}

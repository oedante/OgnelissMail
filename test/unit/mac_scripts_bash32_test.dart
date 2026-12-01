// Скрипты, которые владелец запускает на Mac (scripts/*.sh, tool/dev/*.sh),
// исполняет /bin/bash 3.2. Он считает не-ASCII знак сразу после $имя частью
// имени: «$ver»» → «ver?: unbound variable» (scripts/build_ios.sh,
// 01.12.2026). Перед кириллицей, «», — и т. п. имя пишется в скобках: ${ver}.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('в скриптах для Mac нет \$имя вплотную перед не-ASCII знаком', () {
    final bad = <String>[];
    final pattern = RegExp(r'\$[A-Za-z_][A-Za-z0-9_]*[^\x00-\x7F]');
    for (final dir in ['scripts', 'tool/dev']) {
      for (final f in Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.sh'))) {
        final lines = f.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final m = pattern.firstMatch(lines[i]);
          if (m != null) bad.add('${f.path}:${i + 1}: ${m.group(0)}');
        }
      }
    }
    expect(bad, isEmpty, reason: 'заключите имя в фигурные скобки: \${имя}');
  });
}

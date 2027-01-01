// Сборка на GitHub (ревизия 02.01.2027, этап 2): чужой код — только по точному
// коммиту, права заданий — явно, текст из событий не подставляется в команды.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final files = Directory('.github/workflows').listSync().whereType<File>().where((f) => f.path.endsWith('.yml')).toList();

  test('файлы заданий найдены', () => expect(files, hasLength(greaterThanOrEqualTo(3))));

  for (final f in files) {
    final name = f.uri.pathSegments.last;
    final text = f.readAsStringSync();

    test('$name: действия — по точному коммиту, версия рядом', () {
      final uses = RegExp(r'^\s*(?:- )?uses: (.+)$', multiLine: true).allMatches(text).map((m) => m[1]!.trim());
      expect(uses.where((u) => !RegExp(r'^[\w./-]+@[0-9a-f]{40} # v\d').hasMatch(u)), isEmpty);
    });

    test('$name: права заданы явно, общие — только чтение', () {
      expect(text, contains(RegExp(r'^permissions:\n  contents: read$', multiLine: true)));
      expect(text, isNot(contains('write-all')));
    });

    test('$name: нет запуска чужого кода с нашими секретами', () {
      expect(text, isNot(contains('pull_request_target')));
      // Имя ветки, текст запроса и поля запуска в команду не подставляются:
      // их читают через переменную окружения.
      expect(RegExp(r'\$\{\{\s*(github\.(event\.|head_ref|ref_name)|inputs\.)').allMatches(
          [for (final l in text.split('\n')) if (!RegExp(r'^\s*(if|name):').hasMatch(l)) l].join('\n')), isEmpty);
    });
  }
}

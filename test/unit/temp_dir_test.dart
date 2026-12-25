// Удаление временных папок тестов с повтором (test/support/temp_dir.dart).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../support/temp_dir.dart';

void main() {
  const busy = FileSystemException('Deletion failed', 'x', OSError('Папка не пуста', 145));

  test('папка занята недолго — удаляется со следующей попытки', () async {
    var n = 0;
    await retryDelete(() async => ++n < 3 ? throw busy : null, gone: () => false, pause: Duration.zero);
    expect(n, 3);
  });

  test('папка пропала между попытками — готово', () async {
    var n = 0;
    await retryDelete(() async {
      n++;
      throw busy;
    }, gone: () => true, pause: Duration.zero);
    expect(n, 1);
  });

  test('занята всё время — ошибка не прячется', () async {
    var n = 0;
    await expectLater(
        retryDelete(() async {
          n++;
          throw busy;
        }, gone: () => false, attempts: 4, pause: Duration.zero),
        throwsA(isA<FileSystemException>()));
    expect(n, 4);
  });

  test('папка с файлами удаляется', () async {
    for (final sync in [false, true]) {
      final dir = await Directory.systemTemp.createTemp('ogn_tmp');
      File('${dir.path}/a/b.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync('1');
      sync ? dir.removeSync() : await dir.remove();
      expect(dir.existsSync(), isFalse);
      // Папки уже нет — не ошибка.
      sync ? dir.removeSync() : await dir.remove();
    }
  });
}

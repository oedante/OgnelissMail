// Временные папки тестов (25.12.2026, прогон владельца на Windows: «Deletion
// failed … Папка не пуста, errno = 145» в archive_test).
//
// В Windows удалённый файл пропадает из папки, только когда его закроют все.
// Антивирус и индексатор открывают свежие файлы на мгновение, и папка с уже
// удалённой базой ещё «не пуста». Удаление повторяется до трёх секунд; не
// вышло — ошибка остаётся ошибкой (например, тест не закрыл базу).

import 'dart:io';

const _attempts = 15;
const _pause = Duration(milliseconds: 200);

extension TempDir on Directory {
  /// Удалить папку теста со всем содержимым.
  Future<void> remove() => retryDelete(() => delete(recursive: true), gone: () => !existsSync());

  /// То же без ожидания в коде теста (уборка в widget-тестах).
  void removeSync() {
    for (var i = 1;; i++) {
      try {
        return deleteSync(recursive: true);
      } on FileSystemException {
        if (!existsSync()) return;
        if (i >= _attempts) rethrow;
        sleep(_pause);
      }
    }
  }
}

Future<void> retryDelete(Future<Object?> Function() delete,
    {required bool Function() gone, int attempts = _attempts, Duration pause = _pause}) async {
  for (var i = 1;; i++) {
    try {
      await delete();
      return;
    } on FileSystemException {
      // Между попытками папка удалилась сама — готово.
      if (gone()) return;
      if (i >= attempts) rethrow;
      await Future<void>.delayed(pause);
    }
  }
}

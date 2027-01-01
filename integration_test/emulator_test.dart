// integration_test/emulator_test.dart
// Все тесты для эмулятора Android одним запуском (задача «emulator» в
// .github/workflows/ci.yml; 1.9.x, просьба владельца 31.10.2026): каждый
// файл integration_test собирается в отдельный APK, а сборка — самая долгая
// часть задачи (минуты Actions).
//
// Порядок: замеры скорости первыми — первое открытие письма идёт при ещё
// не загруженном движке браузера, как после запуска приложения; затем окно
// письма и редактор, перевод без Google; запуск приложения — после них (main() ставит свои
// обработчики ошибок и службы на весь процесс); последним — письмо в
// отдельном окне (2.7.18): ему нужны база и службы, поставленные main().
//
//   flutter test integration_test/emulator_test.dart -d emulator

import 'bergamot_test.dart' as bergamot;
import 'compose_window_test.dart' as compose_window;
import 'mail_editor_test.dart' as editor;
import 'mail_view_test.dart' as mail_view;
import 'perf_test.dart' as perf;
import 'support/harness.dart';

void main() {
  ensureBinding();
  perf.perfTests();
  mail_view.mailViewTests();
  editor.mailEditorTests();
  bergamot.bergamotTests();
  perf.appStartTests();
  compose_window.composeWindowTests();
}

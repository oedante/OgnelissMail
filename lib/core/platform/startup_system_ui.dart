// lib/core/platform/startup_system_ui.dart
// Режим окна при запуске: рисуем под системными панелями (edge-to-edge) и
// применяем правило поворота (OrientationPolicy).
//
// 2.7.11 (03.12.2026): восстановление push (SyncForegroundService.restorePush,
// 2.7.10) поднимает движок приложения без окна. Без окна Flutter молча
// пропускает вызовы канала flutter/platform — ответа нет вовсе
// (PlatformChannel: «platformMessageHandler == null → return»). main() ждал
// `SystemChrome.setEnabledSystemUIMode` и висел вечно: до журнала и runApp
// дело не доходило, почту проверяла только фоновая задача, а окно, открытое
// потом, было белым (диагностика владельца 03.12.2026, 09:28–09:29: push
// восстановлен, приложение ни строки в журнал, затем «Остановить»).
//
// Поэтому при запуске — без ожидания ответа, а когда окно появилось (первые
// размеры окна) — ещё раз: потерянные без окна вызовы до системы не дошли.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'orientation_policy.dart';

class StartupSystemUi with WidgetsBindingObserver {
  StartupSystemUi._();

  static StartupSystemUi? _instance;

  /// Из main(): ничего не ждёт — движок без окна на эти вызовы не отвечает.
  /// [mobile] — только для тестов (на компьютере режим окна не нужен).
  static void start({@visibleForTesting bool? mobile}) {
    final isMobile = mobile ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));
    if (!isMobile) return;
    final ui = _instance ??= StartupSystemUi._();
    WidgetsBinding.instance.addObserver(ui);
    ui._apply();
  }

  /// Окно уже есть: у первого представления ненулевой размер.
  static bool get hasWindow {
    final views = WidgetsBinding.instance.platformDispatcher.views;
    return views.isNotEmpty && !views.first.physicalSize.isEmpty;
  }

  bool _appliedWithWindow = false;

  void _apply() {
    if (hasWindow) _appliedWithWindow = true;
    // Ориентация: телефон — портрет; планшет и складной — любая. С
    // targetSdk 36 Android сам не держит блокировку на экранах от 600 dp.
    // Дальше пересчитывается при раскрытии/складывании (MainShell).
    unawaited(OrientationPolicy.apply(force: true));
    // Под системными панелями на всех версиях Android, а не только с 15-й,
    // где это обязательно: одинаковый вид везде.
    unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    if (_appliedWithWindow) WidgetsBinding.instance.removeObserver(this);
  }

  @override
  void didChangeMetrics() {
    // Окно подключилось к движку, запущенному без окна, — повторить один раз.
    if (!_appliedWithWindow && hasWindow) _apply();
  }

  @visibleForTesting
  static void resetForTest() {
    final ui = _instance;
    if (ui != null) WidgetsBinding.instance.removeObserver(ui);
    _instance = null;
  }
}

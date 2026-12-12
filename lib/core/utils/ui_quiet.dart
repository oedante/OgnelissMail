// lib/core/utils/ui_quiet.dart
// Тихий момент интерфейса (2.7.19, журнал владельца 12.12.2026: «при первом
// запуске UI немного подтормаживает; и если долго не открывал приложение»).
//
// Окна браузера заранее (запасное окно письма, окно редактора) создаются на
// главном потоке системы, а на Android он же — поток интерфейса Flutter
// (потоки объединены). Первое окно в процессе загружает Chromium (0,2–0,5 с),
// следующие — 50–250 мс; после долгого простоя дольше: система выгрузила
// страницы памяти. В журнале: «Окно письма заранее готово за 224 мс» — и
// сразу три кадра по 130–230 мс. Пока ничего не движется и палец не на
// экране, такая пауза не видна; во время прокрутки, анимации или касания —
// это рывок. Здесь — дождаться, пока экран не трогают и нет анимаций.

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;

class UiQuiet {
  UiQuiet._();

  /// Сколько без касаний, чтобы считать момент тихим.
  static const quietFor = Duration(milliseconds: 1200);

  /// Дольше не ждём: бесконечная анимация не должна навсегда оставить
  /// приложение без подготовленного окна.
  static const maxWait = Duration(seconds: 30);

  static const _step = Duration(milliseconds: 250);

  /// Интеграционные тесты: окна нужны сразу (замер ждёт их не дольше 20 с,
  /// а касания теста и анимации экранов откладывали бы создание).
  @visibleForTesting
  static bool skip = false;

  static bool _listening = false;
  static DateTime _lastInput = DateTime.fromMillisecondsSinceEpoch(0);
  static final Set<int> _down = {};

  /// Следить за касаниями с запуска (main.dart): иначе касание до первого
  /// вопроса «тихо ли» осталось бы незамеченным.
  static void start() => _ensureListening();

  static void _ensureListening() {
    if (_listening) return;
    _listening = true;
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
  }

  static void _onPointer(PointerEvent e) {
    if (e is PointerHoverEvent) return; // мышь просто над окном — не касание
    _lastInput = DateTime.now();
    if (e is PointerDownEvent) _down.add(e.pointer);
    if (e is PointerUpEvent || e is PointerCancelEvent) _down.remove(e.pointer);
  }

  /// Приложение на экране (свёрнутое — ждать нечего).
  static bool get _foreground {
    final s = WidgetsBinding.instance.lifecycleState;
    return s == null || s == AppLifecycleState.resumed || s == AppLifecycleState.inactive;
  }

  /// Сейчас тихо: палец не на экране, [quiet] без касаний, нет анимаций
  /// (прокрутка по инерции, переходы экранов, индикаторы — тоже анимации).
  static bool isQuiet({Duration quiet = quietFor, DateTime? now}) {
    _ensureListening();
    if (_down.isNotEmpty) return false;
    if ((now ?? DateTime.now()).difference(_lastInput) < quiet) return false;
    return SchedulerBinding.instance.transientCallbackCount == 0;
  }

  /// Дождаться тихого момента. false — приложение ушло с экрана, делать
  /// ничего не нужно; после [max] — true в любом случае.
  static Future<bool> settle({Duration quiet = quietFor, Duration max = maxWait}) async {
    _ensureListening();
    if (skip) return _foreground;
    final until = DateTime.now().add(max);
    while (true) {
      if (!_foreground) return false;
      if (isQuiet(quiet: quiet)) return true;
      if (DateTime.now().isAfter(until)) return true;
      await Future<void>.delayed(_step);
    }
  }

  @visibleForTesting
  static void resetForTest() {
    _lastInput = DateTime.fromMillisecondsSinceEpoch(0);
    _down.clear();
  }
}

// lib/core/utils/action_time.dart
// Сколько держать на экране то, на что нужно успеть нажать: «Вернуть»,
// строка с кнопкой (проверка доступности 27.12.2026). С экранным диктором до
// кнопки идут по одному элементу, и семи секунд не хватает.
//
// Android: «Время на выполнение действия» из «Спец. возможностей» тоже
// учитывается — человек уже сказал системе, сколько ему нужно. На iPhone
// такой настройки нет, поэтому есть своя: «Спец. возможности → Время на отмену
// действия».

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:shared_preferences/shared_preferences.dart' show SharedPreferences;

abstract final class ActionTime {
  /// С экранным диктором — не меньше этого.
  static const reader = Duration(seconds: 30);

  static Duration _system = Duration.zero;

  static const prefsKey = 's_action_seconds';

  /// Свои варианты, секунды; 0 — обычное время.
  static const choices = [0, 15, 30, 60];

  static Duration _own = Duration.zero;

  static void restore(SharedPreferences prefs) => _own = Duration(seconds: prefs.getInt(prefsKey) ?? 0);

  static int get seconds => _own.inSeconds;

  static Future<void> set(SharedPreferences prefs, int seconds) async {
    _own = Duration(seconds: seconds);
    await prefs.setInt(prefsKey, seconds);
  }

  /// При запуске: время из специальных возможностей Android.
  static Future<void> init() async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final ms = await const MethodChannel('ogneliss/foreground_sync').invokeMethod<int>('actionTimeout');
      if (ms != null) _system = Duration(milliseconds: ms);
    } catch (_) {
      // Старая нативная часть — обычное время.
    }
  }

  @visibleForTesting
  static set debugSystem(Duration d) => _system = d;

  /// [base] — обычное время; дольше — если так просит система.
  static Duration of(Duration base) {
    final speaking = WidgetsBinding.instance.platformDispatcher.accessibilityFeatures.accessibleNavigation;
    var d = base;
    if (_own > d) d = _own;
    if (_system > d) d = _system;
    if (speaking && reader > d) d = reader;
    return d;
  }
}

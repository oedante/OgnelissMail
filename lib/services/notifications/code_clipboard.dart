// lib/services/notifications/code_clipboard.dart
// «Копировать код» (19.12.2026): одноразовый код из письма — в буфер обмена.
//
// Android: кнопка уведомления выполняется в фоновом движке без окна, где
// буфер обмена Flutter не работает, — поэтому канал плагина
// ogneliss_native_http (CodeClipboard.java), он есть в каждом движке.
// iPhone, Mac, компьютер: кнопка открывает приложение, копирует Flutter.
// Политика организации «Запретить копирование» (MDM) — не копируем.
// Сам код в журнал не пишется.

import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../security/managed_config.dart';

class CodeClipboard {
  CodeClipboard._();

  static const _channel = MethodChannel('ogneliss/code_clipboard');

  /// Подставляется в тестах вместо платформы.
  static Future<bool> Function(String code, String? confirm)? debugCopy;

  /// Скопировать секрет самого приложения (код восстановления архива): с той
  /// же пометкой «чувствительное» — без показа в подтверждении копирования и
  /// в истории буфера клавиатуры. Запрет копирования организации касается
  /// писем, а без этого кода архив не открыть, — он здесь не действует.
  static Future<void> copySecret(String text) async {
    final test = debugCopy;
    if (test != null) {
      await test(text, null);
      return;
    }
    if (Platform.isAndroid) {
      try {
        if (await _channel.invokeMethod<bool>('copy', {'text': text, 'toast': null}) ?? false) return;
      } catch (_) {/* обычным способом */}
    }
    await Clipboard.setData(ClipboardData(text: text));
  }

  /// Скопировать [code]; [confirm] — подпись подтверждения (Android до 13:
  /// тост; на Android 13+ подтверждение показывает система).
  static Future<bool> copy(String code, {String? confirm, SharedPreferences? prefs}) async {
    final c = code.trim();
    if (c.isEmpty) return false;
    try {
      final p = prefs ?? await SharedPreferences.getInstance();
      if (ManagedPolicy.fromPrefs(p).blockCopy) {
        AppLogger.info('Код из письма не скопирован: копирование запрещено политикой организации');
        return false;
      }
    } catch (_) {}
    try {
      final test = debugCopy;
      final ok = test != null
          ? await test(c, confirm)
          : Platform.isAndroid
          ? await _channel.invokeMethod<bool>('copy', {'text': c, 'toast': confirm}) ?? false
          : await Clipboard.setData(ClipboardData(text: c)).then((_) => true);
      AppLogger.info(ok ? 'Код из письма скопирован' : 'Код из письма не скопирован');
      return ok;
    } catch (e) {
      AppLogger.warning('Код из письма не скопирован: $e');
      return false;
    }
  }
}

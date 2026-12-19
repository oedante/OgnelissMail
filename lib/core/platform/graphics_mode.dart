// lib/core/platform/graphics_mode.dart
// Движок рисования на Android и Mac: Impeller или Skia (совместимость).
// Нативная часть и причины — GraphicsMode.kt (Android) и GraphicsBridge в
// tool/desktop/macos/MainFlutterWindow.swift (Mac, 14.11.2026: на Mac с Intel
// и Flutter 3.47 Impeller рассыпал буквы в шум; «Автоматически» — Skia на
// Intel, Impeller на Apple Silicon).
//
// Коротко (диагностика владельца 08.11.2026, HUAWEI DEL-LX9): Impeller на
// OpenGL ES падал при передаче картинки в видеопамять — чёрный экран до
// перезагрузки. После такого падения приложение само переходит на Skia;
// здесь — чтение состояния, ручной выбор и перезапуск для настроек,
// журнала и диагностики.

import 'dart:io';

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart' show InAppWebViewController;
import 'package:shared_preferences/shared_preferences.dart';

import '../logging/app_logger.dart';

/// Состояние движка рисования (Android и Mac).
class GraphicsState {
  /// Выбор в настройках: auto | skia | impeller.
  final String mode;

  /// Чем рисует этот процесс: skia | impeller.
  final String active;

  /// Чем будет рисовать после перезапуска.
  final String next;

  /// Путь Impeller из журнала движка: «OpenGLES», «Vulkan» (если известен).
  final String? backend;

  /// Почему Impeller здесь рисовал бы через OpenGL ES («Huawei», «нет
  /// Vulkan 1.1»…); null — Vulkan. В режиме «Автоматически» тогда — Skia.
  final String? glesReason;

  /// «Автоматически» перешло на Skia после падения Impeller.
  final bool autoSkia;
  final DateTime? autoAt;
  final String? autoReason;

  /// Память телефона и приложения (МБ): totalMb, availMb, thresholdMb, low,
  /// lowRamDevice, appLimitMb, appPssMb.
  final Map<String, Object?> memory;

  /// Чип, драйвер EGL и Vulkan: «чип mt6765, EGL mali, Vulkan 1.1+».
  final String? gpu;

  /// HCPP — новое встраивание окна письма и редактора (Hybrid Composition++,
  /// 12.11.2026; GraphicsMode.kt): выключатель в настройках.
  final bool hcpp;

  /// Этот процесс запущен с HCPP.
  final bool hcppActive;

  /// Будет ли HCPP после перезапуска (выключатель, Android 14+, Vulkan, не Skia).
  final bool hcppNext;

  /// Телефон подходит: Android 14+ и Impeller на Vulkan.
  final bool hcppSupported;

  /// HCPP выключился сам после падения в встраивании окон.
  final DateTime? hcppCrashAt;

  /// Версия Android System WebView сейчас («160.0.8195.6»; не стандартный
  /// пакет — с его именем в скобках). null — неизвестна или не Android.
  final String? webView;

  /// Версия WebView, с которой упал HCPP (2.7.12: падение с HCPP вызывала
  /// бета WebView 160, с заводской 137 работал). null — неизвестна.
  final String? hcppCrashWebView;

  /// Mac: процессор — intel | arm (для «Автоматически»); null — не Mac.
  final String? cpu;

  const GraphicsState({
    required this.mode,
    required this.active,
    required this.next,
    this.backend,
    this.glesReason,
    this.autoSkia = false,
    this.autoAt,
    this.autoReason,
    this.memory = const {},
    this.gpu,
    this.hcpp = false,
    this.hcppActive = false,
    this.hcppNext = false,
    this.hcppSupported = false,
    this.hcppCrashAt,
    this.webView,
    this.hcppCrashWebView,
    this.cpu,
  });

  factory GraphicsState.fromMap(Map<Object?, Object?> m) {
    final at = (m['autoAt'] as num?)?.toInt() ?? 0;
    final mem = m['memory'];
    final gpu = (m['gpu'] as String?)?.trim();
    final gles = (m['glesReason'] as String?)?.trim();
    return GraphicsState(
      mode: m['mode'] as String? ?? 'auto',
      active: m['active'] as String? ?? 'impeller',
      next: m['next'] as String? ?? 'impeller',
      backend: m['backend'] as String?,
      glesReason: gles == null || gles.isEmpty ? null : gles,
      autoSkia: m['autoSkia'] == true,
      autoAt: at > 0 ? DateTime.fromMillisecondsSinceEpoch(at) : null,
      autoReason: m['autoReason'] as String?,
      memory: mem is Map ? {for (final e in mem.entries) '${e.key}': e.value} : const {},
      gpu: gpu == null || gpu.isEmpty ? null : gpu,
      hcpp: m['hcpp'] == true,
      hcppActive: m['hcppActive'] == true,
      hcppNext: m['hcppNext'] == true,
      hcppSupported: m['hcppSupported'] == true,
      hcppCrashAt: ((m['hcppCrashAt'] as num?)?.toInt() ?? 0) > 0
          ? DateTime.fromMillisecondsSinceEpoch((m['hcppCrashAt'] as num).toInt())
          : null,
      webView: _text(m['webView']),
      hcppCrashWebView: _text(m['hcppCrashWebView']),
      cpu: m['cpu'] as String?,
    );
  }

  static String? _text(Object? v) {
    final t = (v as String?)?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  /// HCPP падал с той же версией WebView, что стоит сейчас.
  bool get hcppCrashSameWebView =>
      hcppCrashAt != null && hcppCrashWebView != null && hcppCrashWebView == webView;

  /// Нужен перезапуск, чтобы выбор вступил в силу.
  bool get restartNeeded => next != active || hcppNext != hcppActive;

  /// Для журнала и диагностики (по-русски, как весь журнал).
  String get summary {
    final b = StringBuffer(active == 'skia' ? 'Skia (совместимость)' : 'Impeller');
    if (active != 'skia' && backend != null) b.write(' ($backend)');
    b.write(switch (mode) {
      'skia' => ', выбрано вручную',
      'impeller' => ', Impeller выбран вручную',
      _ when cpu != null => ', автоматически (Mac с ${cpu == 'intel' ? 'Intel' : 'Apple Silicon'})',
      _ => autoSkia
          ? ', автоматически после сбоя Impeller'
          : glesReason != null
              ? ', автоматически: Impeller здесь работал бы через OpenGL ES ($glesReason)'
              : ', автоматически',
    });
    if (autoSkia && autoAt != null) b.write(' ${autoAt!.toIso8601String().substring(0, 16)}');
    if (hcppActive) b.write('; встроенные окна — HCPP');
    if (!hcpp && hcppCrashAt != null) {
      b.write('; HCPP выключен после сбоя ${hcppCrashAt!.toIso8601String().substring(0, 16)}');
      if (hcppCrashWebView != null) b.write(' (WebView $hcppCrashWebView)');
    }
    if (next != active) b.write('; после перезапуска — ${next == 'skia' ? 'Skia' : 'Impeller'}');
    if (hcppNext != hcppActive) b.write('; после перезапуска HCPP ${hcppNext ? 'включится' : 'выключится'}');
    if (webView != null) b.write('; WebView $webView');
    return b.toString();
  }

  /// «Память: всего 3700 МБ, свободно 900 МБ (порог 220), мало: нет; приложению до 256 МБ, занято 180 МБ».
  String get memorySummary {
    if (memory.isEmpty) return '';
    String n(String k) => '${(memory[k] as num?)?.toInt() ?? '?'}';
    return 'всего ${n('totalMb')} МБ, свободно ${n('availMb')} МБ (порог ${n('thresholdMb')}), '
        'мало: ${memory['low'] == true ? 'да' : 'нет'}'
        '${memory['lowRamDevice'] == true ? ', слабый телефон (low RAM)' : ''}; '
        'приложению до ${n('appLimitMb')} МБ, занято ${n('appPssMb')} МБ';
  }
}

class GraphicsMode {
  static const _ch = MethodChannel('ogneliss/graphics');

  static bool get supported => !kIsWeb && (Platform.isAndroid || Platform.isMacOS);

  /// null — не Android и не Mac или канал не ответил.
  static Future<GraphicsState?> state() async {
    if (!supported) return null;
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('state');
      return m == null ? null : GraphicsState.fromMap(await withWebView(m));
    } catch (e) {
      AppLogger.debug('Графика: $e');
      return null;
    }
  }

  /// Тема приложения — системе (Android 12+, 2.7.23): системная заставка
  /// при запуске берёт её, а не тему телефона. Иначе при тёмной теме
  /// приложения и светлой телефона запуск начинался с белого экрана
  /// (отзыв пользователя на форуме: «вспышка белым цветом, в результате бьёт
  /// по глазам»). [mode]: 'dark', 'light' или 'system'. Система запоминает
  /// выбор сама; повторный вызов с тем же — ничего не делает.
  static Future<void> setNightMode(String mode) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      await _ch.invokeMethod<void>('nightMode', mode);
    } catch (e) {
      AppLogger.debug('Тема для заставки: $e');
    }
  }

  static String? _webView;

  /// Версия Android System WebView (2.7.12): «160.0.8195.6»; пакет не
  /// стандартный (Beta, Dev, Chrome) — с именем в скобках. Без окна
  /// тоже отвечает (контекст приложения). Обновление WebView завершает
  /// процесс — версия за время его жизни не меняется.
  static Future<String?> webViewVersion() async {
    if (kIsWeb || !Platform.isAndroid) return null;
    if (_webView != null) return _webView;
    try {
      final p = await InAppWebViewController.getCurrentWebViewPackage().timeout(const Duration(seconds: 3));
      final v = p?.versionName?.trim() ?? '';
      if (v.isEmpty) return null;
      final pkg = p?.packageName ?? '';
      return _webView = pkg.isEmpty || pkg == 'com.google.android.webview' ? v : '$v ($pkg)';
    } catch (e) {
      AppLogger.debug('WebView: версия неизвестна: $e');
      return null;
    }
  }

  static const _kCrashAt = 'g_hcpp_crash_at';
  static const _kCrashWebView = 'g_hcpp_crash_webview';

  /// Состояние из Android + версия WebView и версия, с которой упал HCPP.
  /// Сбой HCPP записывает Android (GraphicsMode.scanCrashes) при следующем
  /// запуске — версию WebView к нему привязываем здесь, при первом чтении.
  /// Сбой старше суток при первом чтении — версию не угадываем (WebView
  /// могли обновить или откатить).
  @visibleForTesting
  static Future<Map<Object?, Object?>> withWebView(Map<Object?, Object?> m,
      {Future<String?> Function()? version, DateTime? now}) async {
    if (version == null && (kIsWeb || !Platform.isAndroid)) return m;
    final out = Map<Object?, Object?>.of(m);
    final wv = await (version ?? webViewVersion)();
    if (wv != null) out['webView'] = wv;
    final at = (m['hcppCrashAt'] as num?)?.toInt() ?? 0;
    if (at <= 0) return out;
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getInt(_kCrashAt) != at) {
        final fresh = (now ?? DateTime.now()).millisecondsSinceEpoch - at < const Duration(days: 1).inMilliseconds;
        if (wv == null && fresh) return out; // версию узнаем при следующем чтении
        await p.setInt(_kCrashAt, at);
        if (fresh) {
          await p.setString(_kCrashWebView, wv!);
          AppLogger.info('Графика: сбой HCPP — WebView $wv');
        } else {
          await p.remove(_kCrashWebView);
        }
      }
      final crashWv = p.getString(_kCrashWebView);
      if (crashWv != null) out['hcppCrashWebView'] = crashWv;
    } catch (e) {
      AppLogger.debug('Графика: версия WebView при сбое HCPP: $e');
    }
    return out;
  }

  static Future<GraphicsState?> setMode(String mode) async {
    if (!supported) return null;
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('setMode', mode);
      AppLogger.info('Графика: выбрано «$mode»');
      return m == null ? null : GraphicsState.fromMap(await withWebView(m));
    } catch (e) {
      AppLogger.warning('Графика: не сохранено: $e');
      return null;
    }
  }

  /// Новое встраивание окна письма (HCPP) — со следующего запуска.
  static Future<GraphicsState?> setHcpp(bool on) async {
    if (!supported) return null;
    try {
      final m = await _ch.invokeMethod<Map<Object?, Object?>>('setHcpp', on);
      AppLogger.info('Графика: HCPP ${on ? 'включён' : 'выключен'}');
      return m == null ? null : GraphicsState.fromMap(await withWebView(m));
    } catch (e) {
      AppLogger.warning('Графика: HCPP не сохранён: $e');
      return null;
    }
  }

  /// Перезапустить приложение (новый процесс — новый движок рисования).
  static Future<void> restart() async {
    if (!supported) return;
    AppLogger.info('Графика: перезапуск приложения');
    AppLogger.flushNow();
    try {
      await _ch.invokeMethod<void>('restart');
    } catch (e) {
      AppLogger.warning('Перезапуск: $e');
    }
  }

  /// При запуске — в журнал: чем рисуем и сколько памяти.
  static Future<void> logStartup() async {
    final s = await state();
    if (s == null) return;
    AppLogger.info('Графика: ${s.summary}');
    if (s.autoSkia && s.active == 'skia' && s.autoReason != null) {
      AppLogger.info('Графика: причина перехода на Skia — ${s.autoReason}');
    }
    if (s.gpu != null) AppLogger.info('Видео: ${s.gpu}');
    final mem = s.memorySummary;
    if (mem.isNotEmpty) AppLogger.info('Память: $mem');
  }
}

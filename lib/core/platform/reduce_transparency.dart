// lib/core/platform/reduce_transparency.dart
// «Понижение прозрачности» iPhone (27.12.2026, доступность): острова панелей —
// плотные, без стекла. Flutter этот признак не передаёт, спрашивает свой канал
// (AppDelegate.registerPlatformChannel) — при запуске и при возврате в
// приложение. На Android такой настройки нет: там плотная панель — в высоком
// контрасте.

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;

abstract final class ReduceTransparency {
  static final ValueNotifier<bool> on = ValueNotifier(false);

  // ignore: unused_field
  static AppLifecycleListener? _life;

  static Future<void> init() async {
    if (kIsWeb || !Platform.isIOS) return;
    _life ??= AppLifecycleListener(onResume: () => unawaited(_ask()));
    await _ask();
  }

  static Future<void> _ask() async {
    try {
      on.value = await const MethodChannel('ogneliss/platform').invokeMethod<bool>('reduceTransparency') ?? false;
    } catch (_) {
      // Старая нативная часть — обычное стекло.
    }
  }
}

// Разбор очередей виджетов фоновой задачей (30.11.2026): окно «Создать» и
// действия в строках виджетов без приложения в процессе ставят задачу
// WorkManager «widget_queue» (WidgetQueue.kt), а не запускают весь движок
// приложения — с ним окно «Создать» висло.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/background/background_service.dart' show backgroundTaskInfo, widgetQueueKind;

void main() {
  test('задача виджетов: своё название в журнале и короткий лимит', () {
    final info = backgroundTaskInfo('widget_queue');
    expect(info.kind, widgetQueueKind);
    expect(info.limit, const Duration(minutes: 2));
  });

  const kt = 'android/app/src/main/kotlin/com/ogneliss/mail';

  test('имя задачи в Kotlin совпадает с Dart', () {
    final src = File('$kt/WidgetQueue.kt').readAsStringSync();
    expect(src, contains('private const val TASK = "widget_queue"'));
  });

  test('виджеты не запускают движок приложения сами', () {
    for (final name in ['QuickCreateActivity.kt', 'HomeWidgets.kt']) {
      final src = File('$kt/$name').readAsStringSync();
      expect(src.contains('ensureEngine('), isFalse, reason: name);
    }
    final create = File('$kt/QuickCreateActivity.kt').readAsStringSync();
    expect(create, contains('WidgetQueue.kick(applicationContext, "create")'));
  });
}

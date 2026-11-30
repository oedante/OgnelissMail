// Виджеты Android в портрете и альбоме (30.11.2026). Жалоба: после поворота
// телефона в альбом на рабочем столе у виджета пропали «+ Встреча»/«+ Задача»
// и карточка на сегодня, а ночью — задачи (виджет обновился, пока телефон
// лежал боком, и остался с низким «альбомным» видом). Теперь виджет получает
// оба вида сразу, лаунчер берёт свой; после полуночи виджеты перерисовываются;
// широкий календарь (альбом) — в две колонки.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const kt = 'android/app/src/main/kotlin/com/ogneliss/mail/HomeWidgets.kt';
  const res = 'android/app/src/main/res/layout';

  test('виджет получает вид для портрета и для альбома', () {
    final src = File(kt).readAsStringSync();
    expect(src, contains('RemoteViews(landscape, portrait)'));
    // Ориентация — у лаунчера, не у приложения в момент обновления.
    expect(src.contains('configuration.orientation'), isFalse);
    expect(RegExp(r'heightDp\(manager, id, \d+, land\)').allMatches(src).length, 5);
  });

  test('после полуночи виджеты перерисовываются', () {
    final src = File(kt).readAsStringSync();
    expect(src, contains('class WidgetMidnightReceiver'));
    final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();
    expect(manifest, contains('android:name=".WidgetMidnightReceiver"'));
  });

  test('календарь: вторая колонка во всех вариантах темы', () {
    for (final name in ['widget_calendar.xml', 'widget_calendar_lt.xml', 'widget_calendar_dk.xml']) {
      final xml = File('$res/$name').readAsStringSync();
      for (final id in ['cal_col2', 'cal_list2', 'cal_add_bar2', 'cal_add_event2', 'cal_add_task2']) {
        expect(xml, contains('@+id/$id'), reason: '$name: $id');
      }
    }
  });
}

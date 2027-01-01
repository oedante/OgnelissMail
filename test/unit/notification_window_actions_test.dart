// Через окно приложения другое приложение может прислать что угодно: действия с
// письмами и встречами оттуда не выполняются (ревизия 02.01.2027).
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/notifications/notification_service.dart';

void main() {
  tearDown(() => debugDefaultTargetPlatformOverride = null);

  test('Android: через окно — нажатие на уведомление и «Присоединиться», остальное — нет', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    for (final id in [null, '', 'join']) {
      expect(NotificationService.fromWindow(id), isTrue, reason: '$id');
    }
    for (final id in ['archive', 'delete', 'reply', 'smart_reply_0', 'invite_accept', 'snooze', 'copy_code']) {
      expect(NotificationService.fromWindow(id), isFalse, reason: id);
    }
  });

  test('iPhone: кнопки приходят от системы — все', () {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(NotificationService.fromWindow('archive'), isTrue);
  });

  test('список совпадает с кнопками, открывающими приложение', () {
    final button = RegExp(
        r"AndroidNotificationAction\(\s*'([a-z_0-9]+)'(?:(?!AndroidNotificationAction).)*?showsUserInterface: true",
        dotAll: true);
    final shown = <String>{};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      for (final m in button.allMatches(f.readAsStringSync())) {
        shown.add(m[1]!);
      }
    }
    expect(shown, NotificationService.windowActions);
  });
}

// «Подключиться» (02.01.2027): ссылка приходит из приглашения — открывается
// только адрес сайта; всё остальное и неудача — строкой, а не молча.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/features/calendar/join_meeting.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/inline_notice.dart';

void main() {
  final l10n = AppLocalizations(const Locale('ru'));
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  final launched = <String>[];
  var opens = true;

  setUp(() {
    launched.clear();
    opens = true;
  });

  Future<void> join(WidgetTester t, String link) async {
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (c) async {
      if (c.method == 'launch') launched.add('${(c.arguments as Map)['url']}');
      return opens;
    });
    addTearDown(() => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    hideInlineError();
    await joinMeeting(link, l10n);
  }

  testWidgets('адрес сайта открывается, сообщения нет', (t) async {
    await join(t, ' https://meet.example.com/room/1 ');
    expect(launched, ['https://meet.example.com/room/1']);
    expect(appNotice.value, isNull);
  });

  testWidgets('не сайт — не открывается, человек видит сообщение', (t) async {
    for (final link in ['intent://x#Intent;end', 'file:///etc/hosts', 'javascript:alert(1)', 'https://', 'http://[', '']) {
      await join(t, link);
      expect(launched, isEmpty, reason: link);
      expect(appNotice.value, isNotNull, reason: link);
    }
    hideInlineError();
  });

  testWidgets('система не открыла — сообщение', (t) async {
    opens = false;
    await join(t, 'https://meet.example.com/room/1');
    expect(launched, hasLength(1));
    expect(appNotice.value, isNotNull);
    hideInlineError();
  });
}

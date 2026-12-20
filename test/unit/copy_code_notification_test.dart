// «Копировать код» (19.12.2026): кнопка в уведомлении о письме с
// одноразовым кодом и копирование с учётом PIN и политики организации.

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/notifications/code_clipboard.dart';
import 'package:ogneliss/services/notifications/notification_action_handler.dart';
import 'package:ogneliss/services/notifications/notification_service.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const subject = 'Код подтверждения';
  const text = 'Ваш код: 482913. Никому не сообщайте его.';

  setUp(() => CodeClipboard.debugCopy = null);

  test('письмо с кодом — категория CODE и сам код', () async {
    SharedPreferences.setMockInitialValues({});
    final p = await SharedPreferences.getInstance();
    final code = NotificationService.emailCode(p, hidden: false, isInvite: false, subject: subject, text: text);
    expect(code, '482913');
    expect(NotificationService.categoryFor(isInvite: false, code: code), 'CODE');
    expect(NotificationService.categoryFor(isInvite: false), 'EMAIL');
    expect(NotificationService.categoryFor(isInvite: true, code: code), 'INVITE');
  });

  test('без кнопки: скрытое содержимое, приглашение, PIN, запрет копирования', () async {
    SharedPreferences.setMockInitialValues({});
    var p = await SharedPreferences.getInstance();
    expect(NotificationService.emailCode(p, hidden: true, isInvite: false, subject: subject, text: text), isNull);
    expect(NotificationService.emailCode(p, hidden: false, isInvite: true, subject: subject, text: text), isNull);

    SharedPreferences.setMockInitialValues({NotificationPinGuard.pinSetKey: true});
    p = await SharedPreferences.getInstance();
    expect(NotificationService.emailCode(p, hidden: false, isInvite: false, subject: subject, text: text), isNull);
    expect(NotificationPinGuard.blocks('copy_code', p), isTrue);

    SharedPreferences.setMockInitialValues({ManagedPolicy.prefKey: '{"${ManagedKeys.blockCopy}": true}'});
    p = await SharedPreferences.getInstance();
    expect(ManagedPolicy.fromPrefs(p).blockCopy, isTrue);
    expect(NotificationService.emailCode(p, hidden: false, isInvite: false, subject: subject, text: text), isNull);
  });

  test('копирование: код без пробелов и подпись подтверждения', () async {
    SharedPreferences.setMockInitialValues({});
    final copied = <(String, String?)>[];
    CodeClipboard.debugCopy = (c, confirm) async {
      copied.add((c, confirm));
      return true;
    };
    expect(await CodeClipboard.copy(' 482913 ', confirm: 'Скопировано'), isTrue);
    expect(copied, [('482913', 'Скопировано')]);
    expect(await CodeClipboard.copy('  '), isFalse);
    expect(copied, hasLength(1));
  });

  test('копирование запрещено политикой организации — буфер не трогается', () async {
    SharedPreferences.setMockInitialValues({ManagedPolicy.prefKey: '{"${ManagedKeys.blockCopy}": true}'});
    var called = false;
    CodeClipboard.debugCopy = (c, confirm) async => called = true;
    expect(await CodeClipboard.copy('482913'), isFalse);
    expect(called, isFalse);
  });
}

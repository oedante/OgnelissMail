// Диагностика 04.12.2026: сеть обрывала защищённое подключение к серверу
// ActiveSync, а в карточке «Ожидают отправки» стояло
// «Exception: EAS SendMail: HTTP 0 (письмо не отправлено)». Теперь —
// понятная причина и что письмо уйдёт само.
import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/errors/error_text.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';

void main() {
  final ru = AppLocalizations(const Locale('ru'));

  test('HTTP 0 ActiveSync — «нет связи с сервером», письмо уйдёт само', () {
    final t = OfflineSendService.queueErrorText(
        Exception('EAS SendMail: HTTP 0 (письмо не отправлено)'), ru, transient: true);
    expect(t, startsWith('Нет связи с сервером — '));
    expect(t, contains('уйдёт само'));
    expect(t, isNot(contains('Exception')));
    expect(t, isNot(contains('HTTP 0')));
  });

  test('Обрыв рукопожатия TLS — своя причина', () {
    expect(shortErrorText(Exception('ClientException: SSLHandshakeException: connection closed'), ru),
        ru.tr('syncErrTlsDropped'));
  });

  test('Постоянная ошибка — текст сервера без «Exception:» и без «уйдёт само»', () {
    final t = OfflineSendService.queueErrorText(Exception('550 5.1.1 User unknown'), ru, transient: false);
    expect(t, '550 5.1.1 User unknown');
  });

  test('«HTTP 0» не путается с «HTTP 500»', () {
    expect(shortErrorText(Exception('HTTP 500 Internal Server Error'), ru), 'HTTP 500 Internal Server Error');
  });
}

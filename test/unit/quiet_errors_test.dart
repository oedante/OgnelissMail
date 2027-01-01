// Правило владельца 08.11.2026, уточнено 01.01.2027: на действие человека
// приложение отвечает всегда и словами; фоновые временные сбои — молча.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/errors/app_exceptions.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/inline_notice.dart';

void main() {
  test('временные сбои распознаются (журнал владельца 08.11.2026)', () {
    for (final e in [
      'SocketException: Connection refused (OS Error: Connection refused, errno = 111)',
      'SocketException: Connection failed (OS Error: Network is unreachable, errno = 101)',
      'Software caused connection abort',
      'TimeoutException after 0:00:30.000000: Future not completed',
      '[EAS] FolderSync: нет ответа (HTTP 502)',
      'EAS SendMail: HTTP 0 (письмо не отправлено)',
      'Не удалось обновить OAuth-токен: прокси недоступен (ClientException)',
    ]) {
      expect(looksTransientError(e), isTrue, reason: e);
    }
    for (final e in ['AUTHENTICATIONFAILED', 'Certificate verify failed', 'Folder not found', 'quota exceeded']) {
      expect(looksTransientError(e), isFalse, reason: e);
    }
  });

  test('действие не удалось — причина словами, без текста исключения', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final l10n = await AppLocalizations.delegate.load(const Locale('ru'));
    String shown(Object e) {
      showActionError(e, l10n);
      final n = appNotice.value!;
      hideInlineError();
      expect(n.kind, AppNoticeKind.error);
      return n.text;
    }

    expect(shown(TimeoutException('x')), 'Не получилось: сервер не ответил вовремя');
    expect(shown(const SocketException('Failed host lookup: mail.example')), startsWith('Не получилось: сервер не найден'));
    expect(shown(StateError('EAS: ItemOperations Fetch Status=9')), 'Не получилось. Попробуйте ещё раз');
  });
}

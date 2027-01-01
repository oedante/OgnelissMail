// 2.7.12: ошибка сохранения встречи — текст для человека, а не «Bad state:
// EAS Sync/Add (Calendar): нет ответа (HTTP 403)». Подробности — в журнал.

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/calendar/screens/create_event_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/dav/dav_client.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart' show DavRefused;

void main() {
  final ru = AppLocalizations(const Locale('ru'));

  test('нет ответа сервера — понятный текст без «Bad state» и HTTP', () {
    final t = eventSaveErrorText(StateError('EAS Sync/Add (Calendar): нет ответа (HTTP 403)'), ru);
    expect(t, ru.tr('eventServerNoAnswer'));
    expect(t, isNot(contains('Bad state')));
    expect(t, isNot(contains('HTTP')));
  });

  test('отказ сервера по элементу — код в тексте (как с 1.6.4)', () {
    final t = eventSaveErrorText(StateError('EAS Sync (Calendar) элемент: Status=6'), ru);
    expect(t, ru.tr('eventRejectedByServer').replaceAll('{code}', '6'));
  });

  test('CalDAV: занятая переговорная — причина словами сервера, технический ответ — нет', () {
    const busy = '<?xml version="1.0" encoding="utf-8"?>\n<D:error xmlns:D="DAV">{&quot;reject&quot;: &quot;Комната занята: \\&quot;Отчёт\\&quot;&quot;}</D:error>';
    expect(DavClient.refusalText(busy), 'Комната занята: "Отчёт"');
    for (final s in ['', '<html><body>Forbidden</body></html>', '<d:error xmlns:d="DAV:"><d:no-uid-conflict/></d:error>', '{"reject":"x"}']) {
      expect(DavClient.refusalText(s), isNull, reason: s);
    }
    expect(eventSaveErrorText(const DavRefused(409, 'HTTP 409', reason: 'Комната занята'), ru),
        'Сервер не принял встречу: Комната занята');
    expect(eventSaveErrorText(const DavRefused(409, 'HTTP 409'), ru),
        ru.tr('eventRejectedByServer').replaceAll('{code}', '409'));
  });

  test('строки диалога «Создать без файлов» есть', () {
    expect(ru.tr('eventFilesTooBigBody'), contains('{size}'));
    expect(ru.tr('eventCreateWithoutFiles'), 'Создать без файлов');
  });
}

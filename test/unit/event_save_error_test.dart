// 2.7.12: ошибка сохранения встречи — текст для человека, а не «Bad state:
// EAS Sync/Add (Calendar): нет ответа (HTTP 403)». Подробности — в журнал.

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/calendar/screens/create_event_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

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

  test('строки диалога «Создать без файлов» есть', () {
    expect(ru.tr('eventFilesTooBigBody'), contains('{size}'));
    expect(ru.tr('eventCreateWithoutFiles'), 'Создать без файлов');
  });
}

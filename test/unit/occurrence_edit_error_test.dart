// Одно повторение серии сервер (ActiveSync без EWS) отдельно не меняет —
// объяснение на языке интерфейса (02.01.2027: было только по-русски).

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/errors/app_exceptions.dart';
import 'package:ogneliss/core/errors/error_text.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('изменить одно повторение нельзя — по-русски только в русском', () async {
    for (final l in AppLocalizations.supportedLocales) {
      final l10n = await AppLocalizations.delegate.load(Locale(l.languageCode));
      final text = shownErrorText(const OccurrenceEditException(), l10n);
      expect(text, contains('Outlook'), reason: l.languageCode);
      expect(RegExp('[А-Яа-яЁё]').hasMatch(text), l.languageCode == 'ru', reason: '${l.languageCode}: $text');
    }
  });
}

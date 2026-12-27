// 403 при входе в Exchange (2.10.1): режим совместимости советуем включить,
// только пока он выключен; с включённым — сразу в ИТ-отдел.
import 'dart:io';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/auth/providers/auth_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/eas_compat_switch.dart';

void main() {
  final langs = [
    for (final f in Directory('assets/l10n').listSync().whereType<File>())
      if (f.path.endsWith('.xml')) f.uri.pathSegments.last.split('.').first,
  ];

  test('режим выключен — название переключателя и ИТ-отдел', () {
    final l10n = AppLocalizations(const Locale('ru'));
    final text = AuthNotifier.refused403Text(l10n, compat: false);
    expect(text, contains(l10n.tr(EasCompatSwitch.keys.$1)));
    expect(text, contains('ИТ-отдел'));
    expect(text, isNot(contains('{setting}')));
  });

  test('режим уже включён — включить его не предлагаем, на всех языках', () {
    expect(langs, hasLength(27));
    for (final lang in langs) {
      final l10n = AppLocalizations(Locale(lang));
      final text = AuthNotifier.refused403Text(l10n, compat: true);
      expect(text, contains('403'), reason: lang);
      expect(text, isNot(contains(l10n.tr(EasCompatSwitch.keys.$1))), reason: lang);
      expect(text, isNot(contains('{')), reason: lang);
      expect(text, isNot('authEx403It'), reason: lang);
    }
  });
}

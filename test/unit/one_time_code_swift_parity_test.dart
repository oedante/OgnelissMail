// Правила поиска одноразового кода — в приложении (one_time_code.dart) и
// копией на Swift в расширении уведомлений iPhone (MailCheck.swift). Тест
// сверяет слова и списки исключений, чтобы копии не разошлись.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _dart = File('lib/services/mail/one_time_code.dart').readAsStringSync();
final _swift = File('ios/OgnelissNotifications/MailCheck.swift').readAsStringSync();

/// Элементы списка `name = [ ... ]` (Dart — 'x', Swift — "x").
List<String> _list(String src, String name) {
  final m = RegExp('$name = \\[(.*?)\\]', dotAll: true).firstMatch(src);
  expect(m, isNotNull, reason: name);
  return RegExp(r'''['"]([^'"]+)['"]''').allMatches(m!.group(1)!).map((e) => e.group(1)!).toList();
}

/// Слова «код» — альтернативы между «(?<![\p{L}\p{N}])(» и «)(?![\p{L}])».
String _words(String src) {
  final start = src.indexOf(r'(?<![\p{L}\p{N}])(');
  final end = src.indexOf(r')(?![\p{L}])', start);
  final body = src.substring(start, end);
  return RegExp(r'''(?:r'|#")([^'"]*)(?:'|"#)''').allMatches(body).map((e) => e.group(1)!).join();
}

void main() {
  for (final (d, s) in [
    ('_badBefore', 'badBefore'),
    ('_badAfter', 'badAfter'),
    ('_badLeft', 'badLeft'),
    ('_badSigns', 'badSigns'),
  ]) {
    test('$d совпадает с Swift $s', () => expect(_list(_swift, s), _list(_dart, d)));
  }

  test('слова «код» совпадают', () {
    final d = _words(_dart);
    expect(d, contains('код(?:а|у|ом|е|ы|ов)?'));
    expect(_words(_swift), d);
  });

  test('границы и вид кода совпадают', () {
    for (final part in [
      r'(?:G-)?([0-9]{3}[ \-][0-9]{3}|[0-9]{4,8})',
      r'(?![\p{N}\p{L}]|[.,:/\-]\p{N}|[ \u00A0]\p{N}|@)',
      r'(?<!\p{N}[ \u00A0])',
      r'(₽|\$|€|£|¥|₸|₴|руб|р\.|rub|usd|eur|грн|тенге|сум)',
    ]) {
      expect(_dart, contains(part), reason: part);
      expect(_swift, contains(part), reason: part);
    }
    for (final n in ['maxAfterKeyword = 60', 'maxBeforeKeyword = 40']) {
      expect(_dart, contains(n));
      expect(_swift, contains(n));
    }
  });
}

// lib/services/speech/spoken_people.dart
// Получатели, названные вслух (28.12.2026, просьба владельца): «Ветрову
// Антону и Петровой» → кого искать и подходит ли найденный. Имя говорят в
// любом падеже и порядке, поэтому сравниваются основы слов.

import '../../core/utils/address_input.dart';
import 'russian_text.dart';

abstract final class SpokenPeople {
  /// Адрес, сказанный или распознанный: «ivan собака mail точка ru»; null —
  /// адреса нет.
  static String? address(String s) {
    var t = ' ${s.toLowerCase()} '
        .replaceAll(RegExp(r' (?:собака|собачка|at) '), '@')
        .replaceAll(RegExp(r' (?:точка|dot) '), '.')
        .replaceAll(RegExp(r' (?:дефис|минус) '), '-')
        .replaceAll(RegExp(r' (?:нижнее )?подч[её]ркивание '), '_');
    if (!t.contains('@')) return null;
    t = t.replaceAll(RegExp(r'\s+'), '').replaceAll(RegExp(r'^[.,;:]+|[.,;:]+$'), '');
    final p = AddressInput.parse(t);
    return p.addresses.length == 1 && p.rest.trim().isEmpty ? p.addresses.first.email : null;
  }

  /// «Иванову и Петровой, Сидорову» → слова имени каждого.
  static List<List<String>> split(String s) => [
        for (final one in s.split(RegExp(r'\s*[,;]\s*| (?:и|and|und) (?:ещё |еще )?', caseSensitive: false)))
          if (_words(one) case final w when w.isNotEmpty) w,
      ];

  static List<String> _words(String s) =>
      [for (final m in RegExp(r'[\p{L}\p{N}][\p{L}\p{N}-]*', unicode: true).allMatches(s)) m.group(0)!];

  /// Похоже на имена людей, а не на текст: «Кому нужны документы» — нет.
  static bool looksLike(String s) {
    if (s.contains('@') || RegExp(r' собак[а] ').hasMatch(s)) return true;
    final people = split(s);
    return people.isNotEmpty && people.every((p) => p.length <= 4 && p.every(RussianText.name));
  }

  static const _ends = [
    'ому', 'ему', 'ого', 'его', 'ыми', 'ими', 'ой', 'ей', 'ою', 'ею', 'ым', 'им', 'ом', 'ем', 'ую', 'юю', 'ая', 'яя', //
    'ый', 'ий', 'а', 'я', 'у', 'ю', 'е', 'и', 'ы', 'о', 'ь', 'й',
  ];

  /// Основа слова без падежа: «Ветрову» → «ветров», «Андрей» и «Андрею» →
  /// «андр».
  static String stem(String word) {
    final w = word.toLowerCase().replaceAll('ё', 'е');
    const odd = {'павел': 'павл', 'лев': 'льв'};
    if (odd[w] case final o?) return o;
    for (final e in _ends) {
      if (w.length - e.length >= 3 && w.endsWith(e)) return w.substring(0, w.length - e.length);
    }
    return w;
  }

  /// «Саше» — и «саш», и «александр».
  static List<String> _stems(String word) => [
        stem(word),
        for (final n in RussianText.nominatives(word.toLowerCase().replaceAll('ё', 'е')))
          for (final full in RussianText.fullNames[n] ?? const <String>[]) stem(full),
      ];

  static bool _same(String a, String b) {
    if (a == b) return true;
    final (s, l) = a.length < b.length ? (a, b) : (b, a);
    return s.length >= 4 && l.length - s.length == 1 && l.startsWith(s);
  }

  /// Все сказанные слова есть в имени [name].
  static bool fits(String name, List<String> spoken) {
    final have = [for (final w in _words(name)) stem(w)];
    for (final w in spoken) {
      final all = _stems(w);
      final i = have.indexWhere((h) => all.any((s) => _same(h, s)));
      if (i < 0) return false;
      have.removeAt(i);
    }
    return true;
  }

  static final _patronymic = RegExp(r'(?:вич|вн|ичн)$');

  /// Чем искать в контактах и адресной книге: фамилией, а если её не
  /// назвали — именем, в том числе полным («Саше» — «Александр»).
  static List<String> queries(List<String> spoken) {
    final s = [for (final w in spoken) if (!RussianText.given(w) && !_patronymic.hasMatch(stem(w))) w];
    final names = spoken.where(RussianText.given).toList();
    final from = s.isNotEmpty ? s : names.isNotEmpty ? names : spoken;
    final w = from.reduce((a, b) => b.length > a.length ? b : a);
    return {
      for (final x in _stems(w))
        // Беглая гласная: «Павлу» — «Павел», «Льву» — «Лев».
        const {'павл': 'пав', 'льв': 'лев'}[x] ?? x,
    }.toList();
  }
}

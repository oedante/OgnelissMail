// lib/services/mail/mail_search_query.dart
// Поиск по отправителю и получателю (просьба пользователя 05.12.2026: «как
// в Outlook и почте Samsung — быстро находить письма от конкретного
// адресата, а не все письма, где встречается адрес»).
//
// Запрос — слова и ключи «from:» / «to:» (и «от:» / «кому:»), значение — до
// пробела или в кавычках: «from:ivanov отчёт», «кому:"Иванов Иван"».
// Кнопка над лентой («От кого», «Кому») относит к отправителю или
// получателям весь остальной текст запроса.

import 'dart:convert';

import 'package:mail_engine/mail_engine.dart' show asciiDomainOf, isCyrillicDomain;

/// Где искать текст запроса без ключей: везде, только в отправителе или
/// только в получателях («Кому» и «Копия»).
enum MailSearchField { any, from, to }

class MailSearchQuery {
  const MailSearchQuery({this.from = const [], this.to = const [], this.text = ''});

  /// Отправитель содержит каждое из этих слов (адрес или имя).
  final List<String> from;

  /// Получатели («Кому» и «Копия») содержат каждое из этих слов.
  final List<String> to;

  /// Остальной текст — обычный поиск (тема, текст, вложения).
  final String text;

  /// Есть условие на отправителя или получателя.
  bool get scoped => from.isNotEmpty || to.isNotEmpty;

  bool get isEmpty => !scoped && text.isEmpty;

  static final _key = RegExp(r'(^|\s)(from|to|от|кому):\s*("([^"]*)"|(\S+))?', caseSensitive: false, unicode: true);

  /// Разобрать запрос; [field] — выбранная кнопка (к кому отнести текст без
  /// ключей).
  static MailSearchQuery parse(String raw, {MailSearchField field = MailSearchField.any}) {
    final from = <String>[];
    final to = <String>[];
    final rest = raw.replaceAllMapped(_key, (m) {
      final value = (m.group(4) ?? m.group(5) ?? '').trim();
      if (value.isNotEmpty) {
        final k = m.group(2)!.toLowerCase();
        (k == 'from' || k == 'от' ? from : to).add(value);
      }
      return ' ';
    });
    final text = rest.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isNotEmpty && field != MailSearchField.any) {
      (field == MailSearchField.from ? from : to).add(text);
      return MailSearchQuery(from: from, to: to);
    }
    return MailSearchQuery(from: from, to: to, text: text);
  }

  /// Всё одной строкой — для поиска на сервере без ключей (ActiveSync).
  String get freeText => [...from, ...to, if (text.isNotEmpty) text].join(' ');

  /// Запрос AQS для Exchange (EWS QueryString): from:"…" to:"…" текст.
  String toAqs() {
    String q(String v) => '"${v.replaceAll('"', '')}"';
    return [
      for (final f in from) 'from:${q(f)}',
      for (final t in to) 'to:${q(t)}',
      if (text.isNotEmpty) text,
    ].join(' ');
  }

  /// Gmail (X-GM-RAW): тот же синтаксис, что в поиске Gmail.
  String toGmailRaw() {
    String q(String v) => v.contains(' ') ? '"${v.replaceAll('"', '')}"' : v.replaceAll('"', '');
    return [
      for (final f in from) 'from:${q(f)}',
      for (final t in to) '{to:${q(t)} cc:${q(t)}}',
      if (text.isNotEmpty) text,
    ].join(' ');
  }

  /// Адрес или домен не латиницей («почта.рф», «ivan@почта.рф») — в том виде,
  /// в каком он в письмах («xn--…»); null — [word] не такой.
  static String? wireWord(String word) {
    final w = word.trim().toLowerCase();
    final domain = w.substring(w.lastIndexOf('@') + 1);
    if (domain.contains('xn--') || !domain.contains('.') || domain.contains(RegExp(r'\s')) || !isCyrillicDomain(domain)) {
      return null;
    }
    final ascii = asciiDomainOf('@$domain').substring(1);
    return w.contains('@') ? '${w.substring(0, w.lastIndexOf('@') + 1)}$ascii' : ascii;
  }

  /// Для сервера: адреса отправителя и получателей — как в письмах.
  MailSearchQuery get onWire => MailSearchQuery(
      from: [for (final w in from) wireWord(w) ?? w], to: [for (final w in to) wireWord(w) ?? w], text: text);

  static bool _has(String? s, String word) {
    final t = (s ?? '').toLowerCase();
    if (t.contains(word.toLowerCase())) return true;
    final wire = wireWord(word);
    return wire != null && t.contains(wire);
  }

  /// Подходит ли отправитель ([fromEmail], [fromName]).
  bool fromMatches(String fromEmail, String? fromName) =>
      from.every((w) => _has(fromEmail, w) || _has(fromName, w));

  /// Подходят ли получатели: [recipients] — пары (адрес, имя).
  bool toMatches(Iterable<(String, String?)> recipients) =>
      to.every((w) => recipients.any((r) => _has(r.$1, w) || _has(r.$2, w)));

  /// Получатели из JSON строки письма в базе (to_recipients, cc_json):
  /// список {"email": …, "displayName": …}.
  static List<(String, String?)> recipientsFromJson(Iterable<String?> jsons) {
    final out = <(String, String?)>[];
    for (final j in jsons) {
      if (j == null || j.isEmpty) continue;
      try {
        final list = jsonDecode(j);
        if (list is! List) continue;
        for (final r in list) {
          if (r is Map) out.add(('${r['email'] ?? ''}', r['displayName'] as String? ?? r['name'] as String?));
        }
      } catch (_) {}
    }
    return out;
  }
}

/// Человек письма для поиска «по контакту» (05.12.2026, просьба владельца:
/// поиск по контакту в карточке письма и в «⋮»): отправитель, а у своего
/// письма («Отправленные», беседа, где последним писал я) — первый
/// получатель не из своих адресов, поиск — «Кому». [own] — свои адреса в
/// нижнем регистре. null — адреса нет.
({String address, MailSearchField field})? searchContact(String from, Iterable<String> recipients, Set<String> own) {
  bool mine(String a) => own.contains(a.toLowerCase());
  final f = from.trim();
  if (f.isNotEmpty && !mine(f)) return (address: f, field: MailSearchField.from);
  for (final r in recipients) {
    final t = r.trim();
    if (t.isNotEmpty && !mine(t)) return (address: t, field: MailSearchField.to);
  }
  return f.isEmpty ? null : (address: f, field: MailSearchField.from);
}

/// Запрос для ленты из [searchContact]: «from:адрес» или «to:адрес» — лента
/// откроет поиск с кнопкой «От кого» или «Кому».
String searchContactQuery(({String address, MailSearchField field}) c) {
  final a = c.address.replaceAll('"', '');
  return '${c.field == MailSearchField.to ? 'to' : 'from'}:${a.contains(RegExp(r'\s')) ? '"$a"' : a}';
}

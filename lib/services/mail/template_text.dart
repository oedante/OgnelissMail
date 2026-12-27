// lib/services/mail/template_text.dart
// Текст шаблона для письма (28.12.2026, замечание владельца: шаблоны «не
// учитывают получателей, приветствие и подписи»). Приветствие и подпись в
// письме уже есть: такие же строки шаблона не повторяются. Поля {…} —
// получатель, вы, дата — заполняются по этому письму.

import '../../data/models/account_model.dart';
import '../../data/models/email_model.dart';
import '../../l10n/strings_store.dart';
import 'mail_tags.dart';
import 'own_addresses.dart';

abstract final class TemplateText {
  /// Поля письма: получатели «Кому», вы и дата. [phone] — телефон из настроек
  /// шаблонов, главнее карточки в адресной книге.
  static MailTagValues values({
    required AccountModel account,
    required List<EmailAddress> to,
    required String lang,
    Map<String, String> card = const {},
    String phone = '',
  }) =>
      MailTagValues(
        sender: {
          ...MailTags.sender(displayName: account.displayName, email: account.email, card: card),
          if (phone.trim().isNotEmpty) 'phone': phone.trim(),
        },
        recipient: MailTags.recipient(
          names: [for (final a in to) a.displayName ?? ''],
          emails: [for (final a in to) a.email],
          lang: lang,
          ownDomains: OwnAddresses.domains(account),
        ),
        lang: lang,
      );

  /// Шаблон [text] для письма. В письме есть приветствие ([hasGreeting]) или
  /// подпись ([hasSignature]) — такие же строки шаблона убираются. greeting —
  /// убранное приветствие с полями получателя («Здравствуйте, {обращение}!»):
  /// им можно заменить приветствие письма.
  static ({String greeting, String body}) fit(
    String text, {
    required MailTagValues values,
    required bool hasGreeting,
    required bool hasSignature,
  }) {
    var t = text.replaceAll('\r\n', '\n').trim();
    var greeting = '';
    if (hasGreeting) {
      final (hello, rest) = splitGreeting(t);
      if (hello.isNotEmpty && rest.isNotEmpty) {
        t = rest;
        if (MailTags.hasRecipient(hello)) greeting = hello;
      }
    }
    if (hasSignature) t = withoutClosing(t);
    final lines = <String>[];
    for (final line in t.split('\n')) {
      if (!MailTags.hasTags(line)) {
        lines.add(line);
        continue;
      }
      final done = MailTags.apply(line, values, cleanup: true, keepUnknown: true);
      // Строка из одних полей без значения («Тел.: …» останется).
      if (done.isNotEmpty) lines.add(done);
    }
    return (greeting: greeting, body: lines.join('\n').trim());
  }

  /// Как поставить [body] рядом с тем, что уже в строке: одна фраза — через
  /// пробел, несколько строк — с новой строки.
  static String beside(String body, {required String before, required String after}) {
    final lines = body.contains('\n');
    final left = before.trim().isEmpty
        ? ''
        : lines
            ? '\n'
            : before.endsWith(' ')
                ? ''
                : ' ';
    final right = after.trim().isEmpty
        ? ''
        : lines
            ? '\n'
            : RegExp(r'^[\s.,;:!?)»]').hasMatch(after)
                ? ''
                : ' ';
    return '$left$body$right';
  }

  // ─── Приветствие ───────────────────────────────────────────────────────

  static const _hello = [
    'здравствуйте', 'здравствуй', 'приветствую вас', 'приветствую', 'привет', 'добрый день', 'добрый вечер', //
    'доброе утро', 'доброго дня', 'доброго вечера', 'доброго утра', 'доброго времени суток',
    'hello', 'hi', 'good morning', 'good afternoon', 'good evening', 'good day', 'greetings',
    'guten tag', 'guten morgen', 'guten abend', 'hallo', 'bonjour', 'bonsoir', 'hola', 'buenos días', //
    'buenas tardes', 'buenas noches', 'buongiorno', 'buonasera', 'salve', 'olá', 'bom dia', 'boa tarde', 'boa noite',
  ];

  /// «Уважаемый Иван Петрович»: само по себе — начало обращения.
  static const _dear = [
    'уважаемый', 'уважаемая', 'уважаемые', 'dear', 'sehr geehrter', 'sehr geehrte', 'sehr geehrtes', 'lieber', 'liebe', //
    'cher', 'chère', 'chers', 'chères', 'estimado', 'estimada', 'estimados', 'gentile', 'gentili', 'prezado', 'prezada',
  ];
  static const _group = ['коллеги', 'друзья', 'господа', 'партнёры', 'партнеры', 'colleagues', 'all', 'team', 'everyone'];

  static Iterable<String> _strings(List<String> keys) sync* {
    for (final lang in StringsStore.loaded) {
      for (final k in keys) {
        final s = (StringsStore.get(lang, k) ?? '').toLowerCase().replaceAll(RegExp(r'[!,.，、！。،]+$'), '').trim();
        if (s.isNotEmpty) yield s;
      }
    }
  }

  /// Самое длинное из [words], с которого начинается [s] (целым словом).
  static int _starts(String s, Iterable<String> words) {
    final low = s.toLowerCase();
    var best = 0;
    for (final w in words) {
      if (w.length <= best || !low.startsWith(w)) continue;
      if (w.length < s.length && RegExp(r'[\p{L}\p{N}-]', unicode: true).hasMatch(s[w.length])) continue;
      best = w.length;
    }
    return best;
  }

  static final _tag = RegExp(r'^\{[^{}\n]+\}');
  static final _name = RegExp(r"^\p{Lu}[\p{L}.'’-]*", unicode: true);

  /// («Здравствуйте, Анна!», остальное); приветствия нет — ('', текст).
  static (String, String) splitGreeting(String text) {
    final none = ('', text);
    final end = text.indexOf('\n');
    final line = end < 0 ? text : text.substring(0, end);
    final hello = {..._hello, ..._strings(const ['greetPartMorning', 'greetPartDay', 'greetPartEvening', 'greetHelloOnly'])};
    final group = {..._group, ..._strings(const ['greetTagColleagues'])};
    var at = 0;
    var said = false; // приветствие или «уважаемый»
    var who = false; // получатель: поле или «коллеги»
    var plain = false; // просто слово с заглавной — имя, только рядом с приветствием
    for (var n = 0; n < 8; n++) {
      final rest = line.substring(at);
      final skip = RegExp(r'^[ ,，、]*').stringMatch(rest)!.length;
      final s = rest.substring(skip);
      if (s.isEmpty) break;
      var len = _starts(s, hello);
      if (len == 0) len = _starts(s, _dear);
      if (len > 0) {
        said = true;
      } else if ((len = _starts(s, group)) > 0) {
        who = true;
      } else if (_tag.stringMatch(s) case final t?) {
        len = t.length;
        if (MailTags.hasRecipient(t)) who = true;
        if (MailTags.isPartOfDay(t)) said = true;
      } else if (RegExp('[,，、]').hasMatch(rest.substring(0, skip)) && said && (who || plain)) {
        // «Добрый день, {обращение}, Направляю…» — дальше уже текст.
        break;
      } else if (_name.stringMatch(s) case final t?) {
        len = t.length;
        plain = true;
      } else {
        break;
      }
      at += skip + len;
    }
    if (!said && (!who || plain)) return none;
    final mark = RegExp(r'^[ ]*[!.,，、！。]+').stringMatch(line.substring(at)) ?? '';
    at += mark.length;
    final tail = line.substring(at).trim();
    // «Добрый день направляю отчёт» — приветствие не отделить.
    if (tail.isNotEmpty && mark.isEmpty) return none;
    var body = '$tail${end < 0 ? '' : text.substring(end)}'.trim();
    if (body.isNotEmpty && !body.startsWith('{')) body = body[0].toUpperCase() + body.substring(1);
    return (line.substring(0, at).trim(), body);
  }

  // ─── Подпись ───────────────────────────────────────────────────────────

  static const _bye = [
    'с наилучшими пожеланиями', 'с наилучшими', 'с уважением', 'best regards', 'kind regards', 'warm regards', //
    'regards', 'best wishes', 'sincerely', 'yours sincerely', 'yours faithfully', 'mit freundlichen grüßen',
    'freundliche grüße', 'viele grüße', 'beste grüße', 'bien cordialement', 'cordialement', 'saludos cordiales', 'saludos', //
    'atentamente', 'cordiali saluti', 'distinti saluti', 'atenciosamente', 'cumprimentos',
  ];

  /// Без «С уважением, …» в конце; кроме него в шаблоне ничего нет — как есть.
  static String withoutClosing(String text) {
    final bye = {..._bye, ..._strings(const ['sigRegards', 'bestRegards'])}.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    final re = RegExp(
        '(?:^|\\n|(?<=[.!?…])[ ])[ ]*(?:${bye.map(RegExp.escape).join('|')})',
        caseSensitive: false,
        unicode: true);
    // Дальше — конец, знак или имя: «С уважением отношусь к…» — текст.
    final end = RegExp(r'^(?:\s*$|[ ]*[\n,.!]|[ ]+(?:\{|\p{Lu}))', unicode: true);
    final m = re.allMatches(text).where((m) => end.hasMatch(text.substring(m.end))).lastOrNull;
    if (m == null || text.length - m.end > 300) return text;
    final left = text.substring(0, m.start).trimRight();
    return left.isEmpty ? text : left;
  }
}

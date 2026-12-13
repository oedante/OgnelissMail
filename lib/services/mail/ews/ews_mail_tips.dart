// lib/services/mail/ews/ews_mail_tips.dart
// Подсказки Exchange для адресатов (MailTips, EWS GetMailTips; 1.6.49), как
// в Outlook: у адресата включён автоответ (в отпуске, на больничном) — его
// текст виден ещё до отправки; ящик адресата переполнен; адресат —
// большая рассылка или в ней есть внешние получатели.
//
// С 2.7.19 — и до какого времени включён автоответ (расписание), а для ящика
// только с ActiveSync — «нет на месте» по календарю (MailTip.fromFreeBusy).
//
// Запрос и разбор — отдельно от больших EwsXmlBuilder/EwsXmlParser. Разбор —
// по локальным именам элементов: префиксы пространств имён у серверов разные.

import 'package:xml/xml.dart';

class MailTip {
  /// Адрес адресата (нижний регистр).
  final String email;
  final String name;

  /// Текст автоответа без разметки; null — автоответ не включён.
  final String? autoReply;

  /// Ящик адресата переполнен — письмо может не дойти.
  final bool mailboxFull;

  /// Получателей в рассылке (у обычного ящика — 1).
  final int? totalMembers;

  /// Внешних получателей в рассылке.
  final int? externalMembers;

  /// До какого времени (UTC) адресата нет на месте: конец расписания
  /// автоответа или отсутствия по календарю; null — неизвестно.
  final DateTime? awayUntil;

  /// Нет на месте по календарю (2.7.19): у ящика только ActiveSync, текста
  /// автоответа сервер не даёт — видно лишь событие «Нет на месте».
  final bool calendarAway;

  const MailTip({
    required this.email,
    this.name = '',
    this.autoReply,
    this.mailboxFull = false,
    this.totalMembers,
    this.externalMembers,
    this.awayUntil,
    this.calendarAway = false,
  });

  /// Большая рассылка — подсказка, как у Outlook (порог по умолчанию — 25).
  static const bigList = 25;

  bool get isBigList => (totalMembers ?? 0) >= bigList;
  bool get hasExternal => (totalMembers ?? 0) > 1 && (externalMembers ?? 0) > 0;

  /// Адресата нет на месте: автоответ или событие «Нет на месте».
  bool get isAway => autoReply != null || calendarAway;

  /// Есть что показать.
  bool get notable => isAway || mailboxFull || isBigList || hasExternal;

  /// Отсутствие по календарю из строки занятости ActiveSync (MergedFreeBusy:
  /// по символу на [slotMinutes] минут с [startUtc]; 3 — нет на месте,
  /// ? — нет данных). Первый отрезок (сейчас) не «нет на месте» — null.
  /// [awayUntil] — начало первого отрезка без отсутствия; отсутствие до
  /// конца окна или дальше нет данных — без даты.
  static MailTip? fromFreeBusy(String email, String merged, DateTime startUtc, {int slotMinutes = 30}) {
    if (merged.isEmpty || merged[0] != '3') return null;
    var i = 1;
    while (i < merged.length && merged[i] == '3') {
      i++;
    }
    final known = i < merged.length && merged[i] != '?';
    return MailTip(
      email: email.trim().toLowerCase(),
      calendarAway: true,
      awayUntil: known ? startUtc.toUtc().add(Duration(minutes: slotMinutes * i)) : null,
    );
  }

  /// Время конца отсутствия из ответа сервера (UTC): без пояснения пояса —
  /// UTC (так отвечают EWS и Graph); прошедшее или дальше трёх лет —
  /// не дата расписания, null.
  static DateTime? parseUntil(String? s, {DateTime? now}) {
    var t = (s ?? '').trim();
    if (t.isEmpty) return null;
    if (!RegExp(r'(Z|[+-]\d\d:?\d\d)$').hasMatch(t)) t = '${t}Z';
    final d = DateTime.tryParse(t)?.toUtc();
    if (d == null) return null;
    final n = (now ?? DateTime.now()).toUtc();
    if (!d.isAfter(n) || d.isAfter(n.add(const Duration(days: 3 * 366)))) return null;
    return d;
  }
}

abstract final class EwsMailTips {
  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  /// Тело запроса GetMailTips (без конверта SOAP).
  static String buildRequest(String sender, List<String> recipients) {
    final mailboxes = recipients
        .map((r) => '<t:Mailbox><t:EmailAddress>${_esc(r)}</t:EmailAddress></t:Mailbox>')
        .join();
    return '<m:GetMailTips>'
        '<m:SendingAs><t:EmailAddress>${_esc(sender)}</t:EmailAddress></m:SendingAs>'
        '<m:Recipients>$mailboxes</m:Recipients>'
        '<m:MailTipsRequested>OutOfOfficeMessage MailboxFullStatus TotalMemberCount ExternalMemberCount</m:MailTipsRequested>'
        '</m:GetMailTips>';
  }

  static Iterable<XmlElement> _all(XmlNode n, String local) =>
      n.descendants.whereType<XmlElement>().where((e) => e.name.local == local);

  static XmlElement? _first(XmlNode n, String local) {
    for (final e in _all(n, local)) {
      return e;
    }
    return null;
  }

  static List<MailTip> parse(XmlDocument doc, {DateTime? now}) {
    final out = <MailTip>[];
    for (final tips in _all(doc, 'MailTips')) {
      final addr = _first(tips, 'RecipientAddress');
      if (addr == null) continue;
      final email = (_first(addr, 'EmailAddress')?.innerText ?? '').trim().toLowerCase();
      if (!email.contains('@')) continue;
      final name = (_first(addr, 'Name')?.innerText ?? '').trim();
      String? reply;
      DateTime? until;
      final oof = _first(tips, 'OutOfOffice');
      if (oof != null) {
        final text = plain(_first(oof, 'Message')?.innerText ?? '');
        if (text.isNotEmpty) {
          reply = text;
          // Автоответ по расписанию — до какого времени.
          final dur = _first(oof, 'Duration');
          if (dur != null) until = MailTip.parseUntil(_first(dur, 'EndTime')?.innerText, now: now);
        }
      }
      int? n(String local) => int.tryParse((_first(tips, local)?.innerText ?? '').trim());
      out.add(MailTip(
        email: email,
        name: name,
        autoReply: reply,
        mailboxFull: (_first(tips, 'MailboxFull')?.innerText ?? '').trim().toLowerCase() == 'true',
        totalMembers: n('TotalMemberCount'),
        externalMembers: n('ExternalMemberCount'),
        awayUntil: until,
      ));
    }
    return out;
  }

  /// Текст автоответа без разметки, одной строкой, не длиннее 240 знаков.
  static String plain(String html) {
    var s = html
        .replaceAll(RegExp(r'<(br|/p|/div|/li)[^>]*>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length > 240) s = '${s.substring(0, 239).trimRight()}…';
    return s;
  }
}

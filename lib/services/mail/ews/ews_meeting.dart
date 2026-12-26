// lib/services/mail/ews/ews_meeting.dart
// Приглашения, ответы и отмены встреч в ящиках EWS (26.12.2026, отзыв на
// форуме: «в другом приложении приглашение можно обработать сразу, у нас
// приходится идти в календарь»).
//
// Exchange отдаёт такие письма своими элементами (MeetingRequest,
// MeetingResponse, MeetingCancellation), но приложение читало из них только
// поля обычного письма. Карточка приглашения появлялась по словам «Когда:» и
// «Место:» в тексте, а «Ждут ответа» и кнопки в уведомлении — никогда.
// Теперь вид и время встречи читаются с сервера — в том же виде, что у
// ActiveSync (EmailModel.meetingJson).

import 'dart:convert';

import 'package:xml/xml.dart';

import '../../../data/models/email_model.dart' show EmailMeeting;

class EwsMeetings {
  EwsMeetings._();

  static const _request = 'IPM.Schedule.Meeting.Request';
  static const _canceled = 'IPM.Schedule.Meeting.Canceled';
  // С точкой на конце: ответ без известного вида — не приглашение
  // (EmailMeeting.isRequest), но и не «принял»/«отклонил».
  static const _response = 'IPM.Schedule.Meeting.Resp.';

  /// Данные встречи из элемента письма; null — обычное письмо. Каких полей
  /// сервер в этом ответе не прислал, тех нет и в результате.
  static String? jsonOf(XmlElement item) {
    final cls = _classOf(item);
    if (cls == null) return null;
    String? text(String name) {
      final v = item.findElements(name).firstOrNull?.innerText.trim();
      return v == null || v.isEmpty ? null : v;
    }

    String? date(String name) {
      final v = text(name);
      return v == null ? null : DateTime.tryParse(v)?.toUtc().toIso8601String();
    }

    final start = date('Start');
    final end = date('End');
    final location = text('Location');
    final organizer = _organizerOf(item);
    final uid = text('UID');
    final propStart = date('ProposedStart');
    final propEnd = date('ProposedEnd');
    final kind = text('CalendarItemType');
    final mine = text('MyResponseType');
    return jsonEncode({
      'start': ?start,
      'end': ?end,
      if (text('IsAllDayEvent') == 'true') 'allDay': true,
      'location': ?location,
      'organizer': ?organizer,
      if (text('IsResponseRequested') == 'true') 'responseRequested': true,
      'uid': ?uid,
      if (kind == 'Occurrence' || kind == 'Exception') 'occurrence': true,
      'propStart': ?propStart,
      'propEnd': ?propEnd,
      // Ответили в Outlook, а письмо осталось во «Входящих» (там можно
      // выключить удаление приглашения после ответа) — не «Ждёт ответа».
      if (const {'Accept', 'Tentative', 'Decline'}.contains(mine)) 'answered': true,
      'class': cls,
    });
  }

  /// Вид и время встречи не пришли вместе со списком — нужен отдельный
  /// запрос (список писем у Exchange отдаёт не все поля встречи).
  static bool needsDetails(String? meetingJson) {
    if (meetingJson == null) return false;
    final m = EmailMeeting.parse(meetingJson);
    if (m == null) return false;
    final unknownReply = !m.isRequest && !m.isCanceled && m.responseKind == 0;
    return m.start == null || m.end == null || unknownReply;
  }

  /// Идентификатор письма → данные встречи, из ответа GetItem.
  static Map<String, String> detailsOf(XmlDocument doc) {
    final out = <String, String>{};
    for (final e in doc.descendants.whereType<XmlElement>()) {
      if (!_tags.contains(e.name.local)) continue;
      final id = e.findElements('ItemId').firstOrNull?.getAttribute('Id');
      final json = jsonOf(e);
      if (id != null && json != null) out[id] = json;
    }
    return out;
  }

  static const _tags = {'MeetingRequest', 'MeetingResponse', 'MeetingCancellation'};

  /// Класс сообщения Exchange. Прочие уведомления о встречах
  /// (MeetingMessage: «приглашение переслано» и т. п.) — обычные письма:
  /// отвечать на них нельзя.
  static String? _classOf(XmlElement item) {
    if (!_tags.contains(item.name.local)) return null;
    final own = item.findElements('ItemClass').firstOrNull?.innerText.trim() ?? '';
    if (own.toLowerCase().startsWith('ipm.schedule.meeting.')) return own;
    switch (item.name.local) {
      case 'MeetingRequest':
        return _request;
      case 'MeetingCancellation':
        return _canceled;
      default:
        return switch (item.findElements('ResponseType').firstOrNull?.innerText.trim()) {
          'Accept' => '${_response}Pos',
          'Tentative' => '${_response}Tent',
          'Decline' => '${_response}Neg',
          _ => _response,
        };
    }
  }

  static String? _organizerOf(XmlElement item) {
    final box = item.findElements('Organizer').firstOrNull?.findElements('Mailbox').firstOrNull;
    if (box == null) return null;
    final name = box.findElements('Name').firstOrNull?.innerText.trim() ?? '';
    final mail = box.findElements('EmailAddress').firstOrNull?.innerText.trim() ?? '';
    // Адрес Exchange внутри организации бывает «/O=…/CN=…» — не показываем.
    if (!mail.contains('@')) return name.isEmpty ? null : name;
    return name.isEmpty || name == mail ? mail : '$name <$mail>';
  }
}

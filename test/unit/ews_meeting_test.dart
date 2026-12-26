// Приглашения в ящиках EWS (26.12.2026, отзыв на форуме: «в другом
// приложении приглашение можно обработать сразу, у нас приходится идти в
// календарь»): вид письма и время встречи читаются с сервера, а не
// угадываются по словам «Когда:» и «Место:» в тексте.

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/features/mail/widgets/meeting_invite_banner.dart';
import 'package:ogneliss/features/mail/widgets/peek_helpers.dart';
import 'package:ogneliss/services/mail/ews/ews_delta_sync.dart';
import 'package:ogneliss/services/mail/ews/ews_meeting.dart';
import 'package:ogneliss/services/mail/ews/ews_xml_parser.dart';
import 'package:xml/xml.dart';

XmlDocument _items(String items) =>
    EwsXmlParser.parseResponse('<m:R xmlns:m="m" xmlns:t="t"><m:Items>$items</m:Items></m:R>');

/// Письмо-приглашение без слов «Когда:» и «Место:» — кнопок раньше не было.
const _request = '<t:MeetingRequest><t:ItemId Id="R1"/><t:Subject>Планёрка</t:Subject>'
    '<t:Body BodyType="Text">Прошу подключиться по ссылке.</t:Body>'
    '<t:From><t:Mailbox><t:Name>Пётр Петров</t:Name><t:EmailAddress>petr@example.com</t:EmailAddress></t:Mailbox></t:From>'
    '<t:Start>2036-12-28T08:00:00Z</t:Start><t:End>2036-12-28T09:00:00Z</t:End>'
    '<t:Location>Комната 5</t:Location><t:IsResponseRequested>true</t:IsResponseRequested>'
    '<t:UID>040000008200E00074C5B7101A82E008</t:UID><t:CalendarItemType>Occurrence</t:CalendarItemType>'
    '<t:MyResponseType>NoResponseReceived</t:MyResponseType>'
    '<t:Organizer><t:Mailbox><t:Name>Пётр Петров</t:Name><t:EmailAddress>petr@example.com</t:EmailAddress></t:Mailbox></t:Organizer>'
    '</t:MeetingRequest>';

final _account = AccountModel(
  id: 'a1',
  type: AccountType.exchange,
  email: 'me@example.com',
  displayName: 'Me',
  username: 'me@example.com',
  createdAt: DateTime(2026),
);

void main() {
  test('приглашение: время, место, организатор — и кнопки ответа', () {
    final e = EwsXmlParser.parseEmailDetail(_items(_request), 'a1');
    final m = e.meeting!;
    expect(m.isRequest, isTrue);
    expect(m.responseKind, 0);
    expect(m.start!.toUtc(), DateTime.utc(2036, 12, 28, 8));
    expect(m.end!.toUtc(), DateTime.utc(2036, 12, 28, 9));
    expect(m.location, 'Комната 5');
    expect(m.organizer, 'Пётр Петров <petr@example.com>');
    expect(m.uid, '040000008200E00074C5B7101A82E008');
    expect(m.isOccurrence, isTrue);
    expect(m.responseRequested, isTrue);
    expect(m.answered, isFalse);
    expect(MeetingInviteBanner.isMeetingInvite(e), isTrue);
    expect(peekCanRespondInvite(_account, e), isTrue, reason: 'и в карточке удержания');
  });

  test('ответили в Outlook, письмо осталось во «Входящих» — не ждёт ответа', () {
    final e = EwsXmlParser.parseEmailDetail(
        _items(_request.replaceFirst('NoResponseReceived', 'Accept')), 'a1');
    expect(e.meeting!.answered, isTrue);
    expect(peekCanRespondInvite(_account, e), isFalse);
  });

  test('ответ участника: принял / под вопросом / отклонил, предложенное время', () {
    String reply(String type, [String extra = '']) => '<t:MeetingResponse><t:ItemId Id="A"/>'
        '<t:Subject>Принято: Планёрка</t:Subject><t:ResponseType>$type</t:ResponseType>'
        '<t:Start>2036-12-28T08:00:00Z</t:Start><t:End>2036-12-28T09:00:00Z</t:End>$extra</t:MeetingResponse>';
    EmailMeeting of(String xml) => EwsXmlParser.parseEmails(_items(xml), 'a1', 'inbox').single.meeting!;
    expect(of(reply('Accept')).responseKind, 1);
    expect(of(reply('Tentative')).responseKind, 2);
    expect(of(reply('Decline')).responseKind, 3);
    expect(of(reply('Accept')).isRequest, isFalse);
    final p = of(reply('Tentative',
        '<t:ProposedStart>2036-12-29T08:00:00Z</t:ProposedStart><t:ProposedEnd>2036-12-29T09:00:00Z</t:ProposedEnd>'));
    expect(p.hasProposal, isTrue);
    expect(p.proposedStart!.toUtc(), DateTime.utc(2036, 12, 29, 8));
    // Вид ответа не пришёл — это всё равно не приглашение: кнопок нет.
    final unknown = of('<t:MeetingResponse><t:ItemId Id="A"/></t:MeetingResponse>');
    expect(unknown.isRequest, isFalse);
    expect(unknown.responseKind, 0);
  });

  test('отмена встречи; класс сообщения с сервера точнее имени элемента', () {
    EmailModel one(String xml) => EwsXmlParser.parseEmails(_items(xml), 'a1', 'inbox').single;
    final c = one('<t:MeetingCancellation><t:ItemId Id="C"/><t:Start>2036-12-28T08:00:00Z</t:Start></t:MeetingCancellation>');
    expect(c.meeting!.isCanceled, isTrue);
    expect(c.meeting!.isRequest, isFalse);
    final r = one('<t:MeetingResponse><t:ItemId Id="D"/><t:ItemClass>IPM.Schedule.Meeting.Resp.Neg</t:ItemClass></t:MeetingResponse>');
    expect(r.meeting!.responseKind, 3);
  });

  test('обычные письма и уведомления о встречах — без кнопок', () {
    final list = EwsXmlParser.parseEmails(
        _items('<t:Message><t:ItemId Id="M"/><t:Subject>Отчёт</t:Subject></t:Message>'
            '<t:MeetingMessage><t:ItemId Id="N"/><t:Subject>Приглашение переслано</t:Subject></t:MeetingMessage>'),
        'a1',
        'inbox');
    expect(list.map((e) => e.meetingJson), [null, null]);
  });

  test('список без времени встречи — нужен отдельный запрос; ответ на него — по идентификаторам', () {
    final listed = EwsXmlParser.parseEmails(
        _items('<t:MeetingRequest><t:ItemId Id="R1"/><t:Subject>Планёрка</t:Subject></t:MeetingRequest>'), 'a1', 'inbox').single;
    // Кнопки работают и без времени.
    expect(MeetingInviteBanner.isMeetingInvite(listed), isTrue);
    expect(EwsMeetings.needsDetails(listed.meetingJson), isTrue);
    final full = EwsMeetings.detailsOf(_items(_request));
    expect(full.keys, ['R1']);
    expect(EwsMeetings.needsDetails(full['R1']), isFalse);
    expect(EwsMeetings.needsDetails(null), isFalse);
  });

  test('синхронизация изменений (SyncFolderItems) — тоже', () {
    final r = EwsDeltaSync.parseResponse(
        EwsXmlParser.parseResponse('<m:X xmlns:m="m" xmlns:t="t"><m:SyncFolderItemsResponseMessage ResponseClass="Success">'
            '<m:SyncState>s</m:SyncState><m:IncludesLastItemInRange>true</m:IncludesLastItemInRange>'
            '<m:Changes><t:Create>$_request</t:Create></m:Changes></m:SyncFolderItemsResponseMessage></m:X>'),
        'a1',
        'inbox');
    expect(r.created.single.meeting!.isRequest, isTrue);
    expect(r.created.single.meeting!.start, isNotNull);
  });

  test('повторная синхронизация без времени не стирает известное', () {
    const full = '{"start":"2036-12-28T08:00:00.000Z","class":"IPM.Schedule.Meeting.Request"}';
    const bare = '{"class":"IPM.Schedule.Meeting.Request"}';
    expect(EmailMeeting.merge(bare, full), full);
    expect(EmailMeeting.merge(full, bare), full);
    expect(EmailMeeting.merge(bare, null), bare);
    expect(EmailMeeting.merge(null, full), full);
    expect(EmailMeeting.merge(null, null), isNull);
  });
}

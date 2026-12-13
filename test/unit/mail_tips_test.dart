// Подсказки Exchange для адресатов (MailTips, 1.6.49); с 2.7.19 — конец
// расписания автоответа и «нет на месте» по календарю ActiveSync.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:ogneliss/features/compose/widgets/mail_tips_strip.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/ews/ews_mail_tips.dart';
import 'package:xml/xml.dart';

const _response = '''<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/">
  <s:Body>
    <m:GetMailTipsResponse ResponseClass="Success"
        xmlns:m="http://schemas.microsoft.com/exchange/services/2006/messages"
        xmlns:t="http://schemas.microsoft.com/exchange/services/2006/types">
      <m:ResponseCode>NoError</m:ResponseCode>
      <m:ResponseMessages>
        <m:MailTipsResponseMessageType ResponseClass="Success">
          <m:ResponseCode>NoError</m:ResponseCode>
          <m:MailTips>
            <t:RecipientAddress><t:Name>Белова Светлана</t:Name><t:EmailAddress>S.Belova@corp.ru</t:EmailAddress></t:RecipientAddress>
            <t:OutOfOffice><t:ReplyBody><t:Message>&lt;p&gt;В отпуске до 25.10.&lt;/p&gt;&lt;p&gt;По срочным вопросам&amp;nbsp;— Иванов.&lt;/p&gt;</t:Message></t:ReplyBody><t:Duration><t:StartTime>2026-12-10T00:00:00Z</t:StartTime><t:EndTime>2026-12-21T06:00:00Z</t:EndTime></t:Duration></t:OutOfOffice>
            <t:MailboxFull>false</t:MailboxFull>
            <t:TotalMemberCount>1</t:TotalMemberCount>
            <t:ExternalMemberCount>0</t:ExternalMemberCount>
          </m:MailTips>
        </m:MailTipsResponseMessageType>
        <m:MailTipsResponseMessageType ResponseClass="Success">
          <m:ResponseCode>NoError</m:ResponseCode>
          <m:MailTips>
            <t:RecipientAddress><t:Name>Все сотрудники</t:Name><t:EmailAddress>all@corp.ru</t:EmailAddress></t:RecipientAddress>
            <t:OutOfOffice><t:ReplyBody><t:Message/></t:ReplyBody></t:OutOfOffice>
            <t:MailboxFull>false</t:MailboxFull>
            <t:TotalMemberCount>340</t:TotalMemberCount>
            <t:ExternalMemberCount>3</t:ExternalMemberCount>
          </m:MailTips>
        </m:MailTipsResponseMessageType>
        <m:MailTipsResponseMessageType ResponseClass="Success">
          <m:ResponseCode>NoError</m:ResponseCode>
          <m:MailTips>
            <t:RecipientAddress><t:EmailAddress>colleague@corp.ru</t:EmailAddress></t:RecipientAddress>
            <t:MailboxFull>true</t:MailboxFull>
            <t:TotalMemberCount>1</t:TotalMemberCount>
          </m:MailTips>
        </m:MailTipsResponseMessageType>
      </m:ResponseMessages>
    </m:GetMailTipsResponse>
  </s:Body>
</s:Envelope>''';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.utc(2026, 12, 13, 10);

  test('автоответ, большая рассылка, переполненный ящик', () {
    final tips = EwsMailTips.parse(XmlDocument.parse(_response), now: now);
    expect(tips.length, 3);
    final oof = tips[0];
    expect(oof.email, 's.belova@corp.ru');
    expect(oof.name, 'Белова Светлана');
    expect(oof.autoReply, 'В отпуске до 25.10. По срочным вопросам — Иванов.');
    expect(oof.awayUntil, DateTime.utc(2026, 12, 21, 6));
    expect(oof.calendarAway, isFalse);
    expect(oof.notable, isTrue);
    final dl = tips[1];
    expect(dl.autoReply, isNull);
    expect(dl.isBigList, isTrue);
    expect(dl.hasExternal, isTrue);
    expect(dl.awayUntil, isNull);
    final full = tips[2];
    expect(full.mailboxFull, isTrue);
    expect(full.name, '');
  });

  test('конец расписания: без пояса — UTC; прошлое и дальше трёх лет — нет', () {
    expect(MailTip.parseUntil('2026-12-20T00:00:00', now: now), DateTime.utc(2026, 12, 20));
    expect(MailTip.parseUntil('2026-12-20T03:00:00+03:00', now: now), DateTime.utc(2026, 12, 20));
    expect(MailTip.parseUntil('2026-12-20T00:00:00.0000000Z', now: now), DateTime.utc(2026, 12, 20));
    expect(MailTip.parseUntil('2026-12-01T00:00:00Z', now: now), isNull);
    expect(MailTip.parseUntil('9999-12-31T00:00:00Z', now: now), isNull);
    expect(MailTip.parseUntil('', now: now), isNull);
    expect(MailTip.parseUntil('вчера', now: now), isNull);
  });

  group('нет на месте по календарю (ActiveSync)', () {
    final start = DateTime.utc(2026, 12, 13, 10);

    test('сейчас «нет на месте» — до первого отрезка без отсутствия', () {
      final t = MailTip.fromFreeBusy('A@corp.ru', '33330000', start)!;
      expect(t.email, 'a@corp.ru');
      expect(t.calendarAway, isTrue);
      expect(t.autoReply, isNull);
      expect(t.awayUntil, DateTime.utc(2026, 12, 13, 12));
      expect(t.isAway, isTrue);
      expect(t.notable, isTrue);
    });

    test('сейчас на месте, отсутствие позже — не показываем', () {
      expect(MailTip.fromFreeBusy('a@corp.ru', '0033', start), isNull);
      expect(MailTip.fromFreeBusy('a@corp.ru', '2', start), isNull);
      expect(MailTip.fromFreeBusy('a@corp.ru', '', start), isNull);
    });

    test('отсутствие до конца окна или дальше нет данных — без даты', () {
      expect(MailTip.fromFreeBusy('a@corp.ru', '3333', start)!.awayUntil, isNull);
      expect(MailTip.fromFreeBusy('a@corp.ru', '33??', start)!.awayUntil, isNull);
      // «Работает в другом месте» и занят — уже не «нет на месте».
      expect(MailTip.fromFreeBusy('a@corp.ru', '3342', start)!.awayUntil, DateTime.utc(2026, 12, 13, 11));
    });
  });

  group('текст полосы', () {
    setUpAll(() async {
      await initializeDateFormatting('ru');
    });

    test('до какого времени: сегодня — часы, полночь — день, иначе день и часы', () {
      final n = DateTime(2026, 12, 13, 10);
      String until(DateTime local) => MailTipsStrip.untilText(local.toUtc(), 'ru', now: n);
      expect(until(DateTime(2026, 12, 13, 15)), '15:00');
      expect(until(DateTime(2026, 12, 20)), '20 дек.');
      expect(until(DateTime(2026, 12, 20, 14, 30)), '20 дек., 14:30');
      expect(until(DateTime(2027, 1, 10)), '10 янв. 2027');
    });

    test('автоответ с датой и «нет на месте» по календарю', () async {
      final l10n = await AppLocalizations.delegate.load(const Locale('ru'));
      final n = DateTime(2026, 12, 13, 10);
      final rows = MailTipsStrip.rows(l10n, [
        MailTip(email: 'b@corp.ru', name: 'Белова', autoReply: 'В отпуске', awayUntil: DateTime(2026, 12, 20).toUtc()),
        const MailTip(email: 'c@corp.ru', name: 'Сидоров', autoReply: 'Нет на месте'),
        MailTip(email: 'd@corp.ru', calendarAway: true, awayUntil: DateTime(2026, 12, 13, 15).toUtc()),
        const MailTip(email: 'e@corp.ru', name: 'Петров', calendarAway: true),
      ], now: n);
      expect(rows.map((r) => r.$2).toList(), [
        'Белова — автоответ до 20 дек.: «В отпуске»',
        'Сидоров — автоответ: «Нет на месте»',
        'd@corp.ru — нет на месте до 15:00 (по календарю)',
        'Петров — нет на месте (по календарю)',
      ]);
      expect(rows.every((r) => !r.$3), isTrue);
    });
  });

  test('обычный адресат без автоответа — не показываем', () {
    const t = MailTip(email: 'a@corp.ru', totalMembers: 1, externalMembers: 0);
    expect(t.notable, isFalse);
  });

  test('запрос: адреса экранируются', () {
    final r = EwsMailTips.buildRequest('me@corp.ru', ['a&b@corp.ru']);
    expect(r, contains('<t:EmailAddress>a&amp;b@corp.ru</t:EmailAddress>'));
    expect(r, contains('OutOfOfficeMessage'));
  });
}

// Уведомление о письме, прочитанном или удалённом не в приложении
// (12.12.2026): что видно в шторке (ShownMail.of) и что снимать
// (HandledMail.pick).

import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart' show ActiveNotification;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/notifications/handled_mail.dart';
import 'package:ogneliss/services/notifications/notification_service.dart';

int _mailId(String acc, String email) => NotificationService.notificationIdForEmail(acc, email);

MailRowState _row(String id, {String folder = 'INBOX', bool read = false, String? mid}) =>
    (id: id, folderId: folder, read: read, mid: mid);

void main() {
  group('ShownMail.of', () {
    test('Android: письмо узнаётся по каналу, содержимого нет', () {
      for (final ch in ['email_default_v3', 'email_vip_2', 'email_quiet']) {
        final s = ShownMail.of(ActiveNotification(id: 42, channelId: ch, groupKey: 'email_a1'));
        expect(s?.id, 42, reason: ch);
        expect(s!.bare, isTrue);
      }
      // Напоминание «Посмотреть позже», встреча — не о новом письме.
      expect(ShownMail.of(const ActiveNotification(id: 1, channelId: 'email_reminders')), isNull);
      expect(ShownMail.of(const ActiveNotification(id: 1, channelId: 'event_reminders')), isNull);
      // Android 7 — без канала: по группе.
      expect(ShownMail.of(const ActiveNotification(id: 7, groupKey: 'email_a1'))?.id, 7);
      expect(ShownMail.of(const ActiveNotification(id: 7, groupKey: 'tasks')), isNull);
    });

    test('iPhone и Mac: ящик и письмо — из payload', () {
      final payload = jsonEncode({'type': 'email', 'accountId': 'a1', 'emailId': 'm5', 'folderId': 'INBOX'});
      final s = ShownMail.of(ActiveNotification(id: _mailId('a1', 'm5'), payload: payload))!;
      expect(s.id, _mailId('a1', 'm5'));
      expect((s.accountId, s.emailId, s.bare), ('a1', 'm5', false));
      // Напоминание «Посмотреть позже» о том же письме — под своим номером.
      expect(ShownMail.of(ActiveNotification(id: 99, payload: payload)), isNull);
      // Сводное и прочее — не письмо.
      expect(ShownMail.of(ActiveNotification(id: 3, payload: jsonEncode({'type': 'mail_summary', 'accountId': 'a1'}))),
          isNull);
      expect(ShownMail.of(const ActiveNotification(id: 3, payload: 'не json')), isNull);
    });

    test('расширение iPhone: письмо по Message-ID, номер — как в MailCheck.post', () {
      final payload = jsonEncode(
          {'type': 'email', 'accountId': 'a1', 'emailId': '', 'folderId': 'INBOX', 'mid': '<x@host>'});
      final s = ShownMail.of(ActiveNotification(id: 0, payload: payload))!;
      expect(s.id, NotificationService.stableId('ext|a1|<x@host>'));
      expect((s.accountId, s.emailId, s.mid), ('a1', null, '<x@host>'));
      // Без письма и Message-ID — не понять, о чём.
      expect(
          ShownMail.of(ActiveNotification(
              payload: jsonEncode({'type': 'email', 'accountId': 'a1', 'emailId': '', 'mid': ''}))),
          isNull);
    });
  });

  group('HandledMail.pick', () {
    bool notifies(String f) => f != 'Sent' && f != 'Trash';

    test('Android: снимаются прочитанные и удалённые, непрочитанные остаются', () {
      final shown = [
        ShownMail(id: _mailId('a1', 'm1')),
        ShownMail(id: _mailId('a1', 'm2')),
        ShownMail(id: _mailId('a1', 'm3')),
        ShownMail(id: _mailId('a2', 'm1')), // другой ящик
        const ShownMail(id: 12345), // сводное
      ];
      final drop = HandledMail.pick(
        accountId: 'a1',
        shown: shown,
        rows: [_row('m1', read: true), _row('m2')],
        gone: {'m3'},
        notifies: notifies,
      );
      expect(drop, {_mailId('a1', 'm1'), _mailId('a1', 'm3')});
    });

    test('«Не доставлено» под номером отправленного письма не снимается', () {
      final drop = HandledMail.pick(
        accountId: 'a1',
        shown: [ShownMail(id: _mailId('a1', 's1'))],
        rows: [_row('s1', folder: 'Sent', read: true)],
        notifies: notifies,
      );
      expect(drop, isEmpty);
    });

    test('iPhone: прочитано или письма уже нет — снять; не прочитано — оставить', () {
      ShownMail shown(String acc, String email) =>
          ShownMail(id: _mailId(acc, email), accountId: acc, emailId: email);
      final drop = HandledMail.pick(
        accountId: 'a1',
        shown: [shown('a1', 'm1'), shown('a1', 'm2'), shown('a1', 'm3'), shown('a2', 'm1')],
        rows: [_row('m1', read: true), _row('m2')],
        notifies: notifies,
      );
      expect(drop, {_mailId('a1', 'm1'), _mailId('a1', 'm3')});
    });

    test('расширение iPhone: по Message-ID, когда прочитано во всех папках', () {
      ShownMail ext(String mid) =>
          ShownMail(id: NotificationService.stableId('ext|a1|$mid'), accountId: 'a1', mid: mid);
      final drop = HandledMail.pick(
        accountId: 'a1',
        shown: [ext('<a@h>'), ext('<b@h>'), ext('<c@h>')],
        rows: [
          _row('1', read: true, mid: 'A@H'), // без скобок, другой регистр
          _row('2', folder: 'Label', read: true, mid: '<b@h>'),
          _row('3', read: false, mid: '<b@h>'), // во «Входящих» ещё не прочитано
        ],
        notifies: notifies,
      );
      // c@h ещё не загружено — ждём.
      expect(drop, {NotificationService.stableId('ext|a1|<a@h>')});
    });

    test('midKey: скобки, пробелы и регистр не важны', () {
      expect(HandledMail.midKey(' <Abc@Host> '), 'abc@host');
      expect(HandledMail.midKey('abc@host'), 'abc@host');
      expect(HandledMail.midKey(''), '');
    });
  });
}

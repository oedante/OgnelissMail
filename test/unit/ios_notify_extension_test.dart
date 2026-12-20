// Настройки для расширения уведомлений iPhone (этап C1): какие ящики,
// как показывать, обмен «уже сообщено»; нажатие на уведомление расширения.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/services/notifications/ios_notify_extension.dart';
import 'package:ogneliss/services/notifications/notification_action_handler.dart' show NotificationPinGuard;
import 'package:ogneliss/services/notifications/notification_router.dart';
import 'package:ogneliss/services/rules/device_rules_service.dart';
import 'package:ogneliss/services/rules/sender_rules_service.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _acc(String id, String email,
        {AccountType type = AccountType.imap,
        String username = '',
        int? port,
        EncryptionType? enc,
        SyncInterval interval = SyncInterval.push,
        DateTime? authFailedAt,
        String? ewsUrl}) =>
    AccountModel(
      id: id,
      type: type,
      email: email,
      displayName: email,
      username: username,
      imapServer: 'imap.example.org',
      imapPort: port,
      imapEncryption: enc,
      syncInterval: interval,
      authFailedAt: authFailedAt,
      ewsUrl: ewsUrl,
      createdAt: DateTime(2026),
    );

ExtMailbox _box(AccountModel a, {String? marker, int? uv, int? uid, bool muted = false}) =>
    (account: a, box: 'INBOX', muted: muted, uv: uv, uid: uid, marker: marker);

Future<SharedPreferences> _prefs([Map<String, Object> v = const {}]) async {
  SharedPreferences.setMockInitialValues(v);
  return SharedPreferences.getInstance();
}

Map<String, Object?> _build(SharedPreferences p, List<AccountModel> active, List<ExtMailbox> boxes,
        {bool fg = false}) =>
    IosNotifyExtension.build(
      prefs: p,
      active: active,
      boxes: boxes,
      notificationsOn: true,
      texts: const {'noSubject': '(без темы)'},
      foreground: fg,
      now: DateTime(2026, 12, 7, 10),
    );

void main() {
  group('какие ящики проверяет расширение', () {
    test('IMAP — да; Exchange, «только вручную», «требуется вход» — нет', () {
      expect(IosNotifyExtension.eligible(_acc('1', 'a@example.org')), isTrue);
      expect(IosNotifyExtension.eligible(_acc('2', 'b@example.org', type: AccountType.exchange)), isFalse);
      expect(
          IosNotifyExtension.eligible(
              _acc('3', 'c@example.org', type: AccountType.corporate, ewsUrl: 'https://x/EWS/Exchange.asmx')),
          isFalse);
      expect(IosNotifyExtension.eligible(_acc('4', 'd@example.org', interval: SyncInterval.manual)), isFalse);
      expect(IosNotifyExtension.eligible(_acc('5', 'e@example.org', authFailedAt: DateTime(2026))), isFalse);
    });

    test('организация требует шифрование — ящик без TLS не проверяется', () {
      final plain = _acc('1', 'a@example.org', port: 143, enc: EncryptionType.none);
      expect(IosNotifyExtension.eligible(plain), isTrue);
      expect(IosNotifyExtension.eligible(plain, requireTls: true), isFalse);
      // Порт 143 без явного шифрования — STARTTLS, это шифрование.
      expect(IosNotifyExtension.eligible(_acc('2', 'b@example.org', port: 143), requireTls: true), isTrue);
    });
  });

  group('настройки ящика', () {
    test('сервер, порт, шифрование, логин и состояние «Входящих»', () async {
      final p = await _prefs();
      final a = _acc('1', 'a@example.org');
      final b = _acc('2', 'b@example.org', username: 'bob', port: 143);
      final m = _build(p, [a, b], [_box(a, uv: 7, uid: 120), _box(b)]);
      final accs = (m['accounts'] as List).cast<Map<String, Object?>>();
      expect(accs[0]['host'], 'imap.example.org');
      expect(accs[0]['port'], 993);
      expect(accs[0]['tls'], 'ssl');
      expect(accs[0]['user'], 'a@example.org');
      expect(accs[0]['auth'], 'password');
      expect(accs[0]['uv'], 7);
      expect(accs[0]['uid'], 120);
      expect(accs[1]['tls'], 'starttls');
      expect(accs[1]['user'], 'bob');
      expect(accs[1].containsKey('uid'), isFalse);
      expect(accs[0]['thread'], 'email_1');
      // Ящиков два — короткая подпись ящика, как у уведомлений приложения.
      expect(accs[0]['label'], 'a');
      // Секретов в настройках нет.
      expect(jsonEncode(m).contains('pwd_'), isFalse);
    });

    test('OAuth: обновление у Microsoft — с правами, без отметки клиента — без обновления', () async {
      final p = await _prefs();
      final ms = _acc('1', 'a@outlook.com', type: AccountType.outlook);
      final ya = _acc('2', 'b@yandex.ru', type: AccountType.yandex);
      final m = _build(p, [ms, ya], [_box(ms, marker: 'microsoft|client-ms'), _box(ya)]);
      final accs = (m['accounts'] as List).cast<Map<String, Object?>>();
      expect(accs[0]['auth'], 'oauth');
      final oauth = accs[0]['oauth'] as Map<String, Object?>;
      expect(oauth['url'], 'https://login.microsoftonline.com/common/oauth2/v2.0/token');
      expect(oauth['client'], 'client-ms');
      expect(oauth['scope'] as String, contains('IMAP.AccessAsUser.All'));
      expect(oauth.containsKey('secret'), isFalse);
      expect(accs[1]['auth'], 'oauth');
      expect(accs[1].containsKey('oauth'), isFalse);
    });

    test('Яндекс напрямую — обновление без прав в запросе', () async {
      final p = await _prefs();
      final ya = _acc('2', 'b@yandex.ru', type: AccountType.yandex);
      final m = _build(p, [ya], [_box(ya, marker: 'yandex|abc')]);
      final oauth = ((m['accounts'] as List).first as Map)['oauth'] as Map;
      expect(oauth['url'], 'https://oauth.yandex.ru/token');
      expect(oauth.containsKey('scope'), isFalse);
      // Один ящик — подписи нет.
      expect(((m['accounts'] as List).first as Map)['label'], isNull);
    });

    test('режим ящика, папка без уведомлений, своя подпись, Wi-Fi', () async {
      final p = await _prefs({'acc_notify_1': 'vip', 'account_label_1': 'Работа'});
      final a = AccountModel(
          id: '1',
          type: AccountType.imap,
          email: 'a@example.org',
          displayName: 'A',
          username: '',
          syncOnlyWifi: true,
          createdAt: DateTime(2026));
      final m = _build(p, [a], [_box(a, muted: true)]);
      final acc = (m['accounts'] as List).first as Map;
      expect(acc['mode'], 'vip');
      expect(acc['muted'], isTrue);
      expect(acc['label'], 'Работа');
      expect(acc['wifi'], isTrue);
      expect(acc['own'], contains('a@example.org'));
    });
  });

  group('как показывать', () {
    test('тихие часы, фокус, звук, политика, приложение на экране', () async {
      final p = await _prefs({
        'qh_enabled': true,
        'qh_start_h': 23,
        'qh_end_h': 7,
        'qh_end_m': 30,
        'qh_days': '1,2,3',
        'focus_mode': jsonEncode({
          'isEnabled': true,
          'deliveryTimes': ['09:00'],
          'vipEmails': ['Boss@Firm.ru'],
          'vipKeywords': ['Срочно', ' '],
          'disableOnWeekends': false,
        }),
        's_notif_sound': false,
      });
      final m = _build(p, const [], const [], fg: true);
      expect(m['fg'], isTrue);
      expect(m['sound'], isFalse);
      expect(m['hide'], isFalse);
      expect(m['quiet'], {'on': true, 'from': 23 * 60, 'to': 7 * 60 + 30, 'days': [1, 2, 3]});
      expect(m['focus'], {
        'on': true,
        'times': ['09:00'],
        'weekends': false,
        'vip': ['boss@firm.ru'],
        'kw': ['срочно'],
      });
    });

    test('правила: только меняющие уведомление; перенос — только у правила своего ящика', () async {
      final rules = [
        const DeviceRule(id: 'a', senders: ['News@Shop.ru'], notify: RuleNotify.none),
        const DeviceRule(id: 'b', subject: 'Отчёт', notify: RuleNotify.always, accountId: '1'),
        const DeviceRule(id: 'c', senders: ['x.ru'], flag: true), // уведомление не меняет
        const DeviceRule(id: 'd', mailingList: true, moveFolderId: 'Promo', accountId: '1'),
        const DeviceRule(id: 'e', senders: ['y.ru'], notify: RuleNotify.none, enabled: false),
        const DeviceRule(id: 'f', notify: RuleNotify.none), // без условий
      ];
      final p = await _prefs({DeviceRulesNotifier.key: jsonEncode([for (final r in rules) r.toJson()])});
      final out = (_build(p, const [], const [])['rules'] as List).cast<Map<String, Object?>>();
      expect(out.length, 3);
      expect(out[0], {'from': ['news@shop.ru'], 'notify': 'none'});
      expect(out[1], {'acc': '1', 'from': <String>[], 'subj': 'отчёт', 'notify': 'always'});
      expect(out[2], {'acc': '1', 'from': <String>[], 'list': true, 'notify': 'keep', 'move': true});

      await p.setBool('device_rules_on', false);
      expect(_build(p, const [], const [])['rules'], isEmpty);
    });

    test('блокировка: «заблокировать» и «удалять будущие»', () async {
      final rules = [
        SenderRule(id: '1', pattern: 'Spam.ru', action: SenderAction.block, createdAt: DateTime(2026)),
        SenderRule(
            id: '2', pattern: 'a@b.ru', action: SenderAction.deleteFuture, accountId: '1', createdAt: DateTime(2026)),
        SenderRule(id: '3', pattern: 'c@d.ru', action: SenderAction.keepLatest, createdAt: DateTime(2026)),
      ];
      final p = await _prefs({SenderRulesNotifier.key: jsonEncode([for (final r in rules) r.toJson()])});
      expect(_build(p, const [], const [])['block'], [
        {'p': 'spam.ru'},
        {'acc': '1', 'p': 'a@b.ru'},
      ]);
    });
  });

  group('обмен «уже сообщено»', () {
    test('разбор ответа расширения', () {
      expect(IosNotifyExtension.parseNotified(null), isEmpty);
      expect(IosNotifyExtension.parseNotified('мусор'), isEmpty);
      final m = IosNotifyExtension.parseNotified(jsonEncode({
        '1': {
          'uv': 7,
          'uid': 130,
          'mids': ['<A1@Example.org>', 'без собаки']
        },
        '2': 'не то',
      }));
      expect(m, {
        '1': ['<a1@example.org>']
      });
    });

    test('письмо, о котором сообщило расширение, приложение не повторяет', () {
      EmailModel mail(String mid) => EmailModel(
            id: mid,
            accountId: 'x1',
            folderId: 'INBOX',
            subject: 's',
            from: const EmailAddress(email: 'z@example.org'),
            to: const [],
            receivedAt: DateTime(2026, 12, 7),
            internetMessageId: mid,
          );
      SyncService.noteNotifiedElsewhere('x1', ['<A1@Example.org>']);
      expect(SyncService.firstNotificationForTest('x1', mail('<a1@example.org>')), isFalse);
      expect(SyncService.firstNotificationForTest('x1', mail('<a2@example.org>')), isTrue);
    });

    test('нажатие на уведомление расширения — письмо по Message-ID', () {
      final ext = NotificationRouter.extMessage(
          jsonEncode({'type': 'email', 'accountId': '1', 'emailId': '', 'mid': '<a1@example.org>'}));
      expect(ext?.accountId, '1');
      expect(ext?.mid, 'a1@example.org');
      // Уведомление приложения (с номером письма) — как раньше.
      expect(
          NotificationRouter.extMessage(
              jsonEncode({'type': 'email', 'accountId': '1', 'emailId': 'e1', 'mid': '<a1@example.org>'})),
          isNull);
      expect(NotificationRouter.extMessage(jsonEncode({'type': 'mail_summary', 'accountId': '1'})), isNull);
      expect(NotificationRouter.extMessage('summary:1'), isNull);
    });
  });

  // «Копировать код» (19.12.2026): расширение ставит кнопку, только если
  // приложение разрешило.
  group('кнопка «Копировать код» в уведомлениях расширения', () {
    test('по умолчанию — да', () async {
      final p = await _prefs();
      expect(_build(p, const [], const [])['code'], isTrue);
    });

    test('PIN, запрет копирования или скрытое содержимое — нет', () async {
      for (final v in <Map<String, Object>>[
        {NotificationPinGuard.pinSetKey: true},
        {ManagedPolicy.prefKey: '{"${ManagedKeys.blockCopy}": true}'},
        {ManagedPolicy.prefKey: '{"${ManagedKeys.hideNotificationContent}": true}'},
      ]) {
        final p = await _prefs(v);
        expect(_build(p, const [], const [])['code'], isFalse, reason: '$v');
      }
    });
  });
}

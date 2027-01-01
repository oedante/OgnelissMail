// Подпись и шифрование S/MIME по настройкам ящика — одни для всех писем:
// редактор, быстрый ответ, отложенные, автоматические, ответ на приглашение.
// Раньше настройку «Подписывать письма» учитывал только редактор: остальное
// уходило без подписи. Путь настоящий до готового MIME: транспорт IMAP,
// подменён только сервер SMTP.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/network/connectivity_service.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/calendar/imip_service.dart';
import 'package:ogneliss/services/mail/dav/ical_parser.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/services/mail/quick_reply_service.dart';
import 'package:ogneliss/services/mail/transport/mail_transport.dart';
import 'package:ogneliss/services/security/mail_classification.dart';
import 'package:ogneliss/services/security/smime_mime.dart';
import 'package:ogneliss/services/security/smime_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
}

/// Сервер SMTP: письмо, каким оно ушло бы в сеть.
class _Smtp implements ImapService {
  final sent = <Uint8List>[];

  @override
  Future<bool> sendEmail(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    EmailAddress? from,
    bool requestDeliveryReport = false,
    bool requestReadReceipt = false,
    Future<Uint8List> Function(Uint8List mime)? mimeTransform,
    String? clientId,
    Future<void> Function()? onAccepted,
  }) async {
    final m = ImapService.buildOutgoingMessage(
        fromName: '', fromEmail: account.email, to: to, cc: cc, subject: subject, bodyHtml: bodyHtml, attachments: attachments);
    var raw = Uint8List.fromList(utf8.encode(m.renderMessage()));
    if (mimeTransform != null) raw = await mimeTransform(raw);
    sent.add(raw);
    await onAccepted?.call();
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Factory extends MailTransportFactory {
  _Factory(super.ref, this.transport);
  final MailTransport transport;
  @override
  MailTransport forAccount(AccountModel account) => transport;
}

class _Offline extends ConnectivityNotifier {
  _Offline() {
    state = const ConnectivityState(isConnected: false);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  const me = 'ivanov@corp.test';
  final account = AccountModel(
    id: 'a1',
    type: AccountType.imap,
    email: me,
    displayName: 'Иван',
    username: me,
    createdAt: DateTime(2026),
  );
  const stranger = [EmailAddress(email: 'boss@example.org')];
  // Сертификат этого адреса известен (в тестах — свой же).
  const known = [EmailAddress(email: me)];

  late AppDatabase db;
  late ProviderContainer c;
  late _Smtp smtp;
  late SmimeService smime;
  late bool offline;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: AccountType.imap.index,
        email: me,
        displayName: 'Иван',
        username: me,
        createdAt: DateTime(2026)));
    smtp = _Smtp();
    offline = false;
    late _Accounts accounts;
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [account])),
      mailTransportFactoryProvider
          .overrideWith((ref) => _Factory(ref, ImapTransport(smtp, ref.watch(smimeServiceProvider)))),
      connectivityServiceProvider.overrideWith((ref) => offline ? _Offline() : ConnectivityNotifier()),
    ]);
    c.read(accountsProvider);
    await accounts.loaded;
    accounts.put();
    smime = c.read(smimeServiceProvider);
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  Future<void> key([String file = 'aes']) =>
      smime.importPkcs12('a1', File('test/fixtures/smime/$file.p12').readAsBytesSync(), 'secret');

  Future<MailLabel> queued() async => MailLabel.decode(
      jsonDecode((await db.select(db.syncQueue).getSingle()).payloadJson)['sensitivity'] as String?);

  bool signed(Uint8List raw) => SmimeMime.open(raw).signature?.valid ?? false;

  Future<bool> send({List<EmailAddress> to = stranger, String? sensitivity}) => c
      .read(offlineSendProvider)
      .sendOrQueue(accountId: 'a1', to: to, subject: 'Тест', bodyHtml: '<p>Текст</p>', sensitivity: sensitivity);

  Future<bool> reply() => c
      .read(quickReplyServiceProvider)
      .send(account: account, to: stranger, subject: 'План', text: 'Согласен');

  group('«Подписывать письма»', () {
    setUp(() => smime.setSignByDefault('a1', true));

    test('быстрый ответ уходит с подписью', () async {
      await key();
      expect(await reply(), isTrue);
      expect(signed(smtp.sent.single), isTrue);
    });

    test('без связи: подпись решена при постановке в очередь', () async {
      await key();
      offline = true;
      expect(await reply(), isFalse);
      expect((await queued()).smimeSign, isTrue);
    });

    test('отложенное и с окном отмены — без явного выбора по настройке', () async {
      await key();
      final s = c.read(offlineSendProvider);
      await s.scheduleSend(
          accountId: 'a1', to: stranger, subject: 'a', bodyHtml: 'b', scheduledAt: DateTime.now().add(const Duration(days: 1)));
      expect((await queued()).smimeSign, isTrue);
      await db.delete(db.syncQueue).go();
      await s.scheduleUndoSend(
          accountId: 'a1', fromEmail: me, to: stranger, subject: 'a', bodyHtml: 'b', window: Duration.zero);
      expect((await queued()).smimeSign, isTrue);
      expect(await s.processQueue('a1'), 1);
      expect(signed(smtp.sent.single), isTrue);
    });

    test('подпись выключена в редакторе для этого письма — выбор сохраняется', () async {
      await key();
      expect(await send(sensitivity: 'Normal'), isTrue);
      expect(SmimeMime.open(smtp.sent.single).signature, isNull);
    });

    test('ответ на приглашение письмом — тоже с подписью', () async {
      await key();
      const ics = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nMETHOD:REQUEST\r\nBEGIN:VEVENT\r\nUID:u1\r\n'
          'DTSTART:20261231T100000Z\r\nDTEND:20261231T110000Z\r\nSUMMARY:x\r\n'
          'ORGANIZER:mailto:boss@example.org\r\nATTENDEE:mailto:$me\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
      final p = ICalITip.parse(ics)!;
      await c.read(imipServiceProvider).respond(
          account,
          EmailModel(id: 'm1', accountId: 'a1', folderId: 'INBOX', from: stranger.single, to: known, subject: 'x', receivedAt: DateTime(2026)),
          ImipInvite(ics, p.method, p.event),
          'accept',
          subject: 'Принято',
          bodyHtml: 'Принято');
      expect(signed(smtp.sent.single), isTrue);
    });

    for (final (name, file) in [('нет сертификата', null), ('срок сертификата истёк', 'expired')]) {
      test('$name — письмо не уходит без подписи, а ждёт человека', () async {
        if (file != null) await key(file);
        expect(await reply(), isFalse);
        final s = c.read(offlineSendProvider);
        for (var i = 0; i < 3; i++) {
          await db.customStatement('UPDATE sync_queue SET last_attempt_at = NULL');
          await s.processQueue('a1');
        }
        expect(smtp.sent, isEmpty);
        final op = await db.select(db.syncQueue).getSingle();
        expect(op.operationType, 'send_failed');
        expect(op.errorMessage, AppLocalizations(c.read(settingsProvider).locale).tr('smimeNeedCert'));
      });
    }

    test('сертификат удалён в настройках — вместе с ним и требование подписи', () async {
      await key();
      await smime.setEncryptByDefault('a1', true);
      await smime.removeIdentity('a1');
      expect(smime.signByDefault('a1'), isFalse);
      expect(smime.encryptByDefault('a1'), isFalse);
      expect(await reply(), isTrue);
    });
  });

  group('«Шифровать, если возможно»', () {
    setUp(() async {
      await key();
      await smime.setEncryptByDefault('a1', true);
      final own = (await smime.certificate('a1'))!;
      await smime.rememberPeer('a1', own, from: own.email!);
    });

    test('сертификаты получателей известны — письмо зашифровано', () async {
      await send(to: known);
      final r = SmimeMime.open(smtp.sent.single, identity: await smime.identity('a1'));
      expect(r.decrypted, isTrue);
    });

    test('у кого-то сертификата нет — письмо уходит обычным', () async {
      expect(await send(to: [...known, ...stranger]), isTrue);
      expect(utf8.decode(smtp.sent.single), isNot(contains('pkcs7')));
    });

    test('свой сертификат истёк — письмо уходит обычным', () async {
      await key('expired');
      expect(await send(to: known), isTrue);
      expect(utf8.decode(smtp.sent.single), isNot(contains('pkcs7')));
    });
  });
}

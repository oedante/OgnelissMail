// Защита от спама на устройстве (01.12.2026, решение владельца «делай 1 и
// 2»): «В спам» запоминает отправителя (кроме надёжных), «Не спам» снимает
// блокировку и запоминает надёжным; отметки спама сервера (X-Spam-Flag и
// т. п.) — письмо в «Спам».

import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/contact_model.dart' show ContactSource;
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/services/mail/email_actions_service.dart';
import 'package:ogneliss/services/mail/server_spam.dart';
import 'package:ogneliss/services/rules/sender_rules_service.dart';
import 'package:ogneliss/services/rules/spam_guard.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Actions extends EmailActionsService {
  _Actions(super.ref);
  final moved = <String>[];
  @override
  Future<void> moveTo(AccountModel account, String emailId, String fromFolderId, String targetFolderId,
          {bool keepUnread = false}) async =>
      moved.add('$emailId→$targetFolderId');
}

EmailModel _mail(String id, String from, {String folder = 'INBOX'}) => EmailModel(
      id: id,
      accountId: 'a',
      folderId: folder,
      from: EmailAddress(email: from),
      to: const [EmailAddress(email: 'me@corp.example')],
      subject: 'Письмо $id',
      receivedAt: DateTime(2026, 12, 1),
    );

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  group('отметки спама сервера', () {
    bool spam(Map<String, String> h) => ServerSpamMark.isSpam((n) => h[n.toLowerCase()]);

    test('SpamAssassin, rspamd, Яндекс, Microsoft — спам', () {
      expect(spam({'x-spam-flag': 'YES'}), isTrue);
      expect(spam({'x-spam-status': 'Yes, score=7.1 required=5.0 tests=...'}), isTrue);
      expect(spam({'x-spam': 'Yes'}), isTrue);
      expect(spam({'x-yandex-spam': '4'}), isTrue);
      expect(spam({'x-forefront-antispam-report': 'CIP:1.2.3.4;CTRY:;LANG:en;SCL:5;SRV:;IPV:NLI;SFV:SPM;H:x'}), isTrue);
    });

    test('не спам — письмо остаётся', () {
      expect(spam({}), isFalse);
      expect(spam({'x-spam-flag': 'NO'}), isFalse);
      expect(spam({'x-spam-status': 'No, score=-1.0 required=5.0'}), isFalse);
      expect(spam({'x-spam': 'No'}), isFalse);
      expect(spam({'x-yandex-spam': '1'}), isFalse);
      expect(spam({'x-forefront-antispam-report': 'SCL:1;SFV:NSPM;H:x'}), isFalse);
    });

    test('заголовки отметок запрашиваются у IMAP вместе с остальными', () {
      final src = File('lib/services/mail/imap/imap_service.dart').readAsStringSync();
      for (final h in serverSpamHeaders) {
        expect(src, contains(h), reason: h);
      }
    });
  });

  group('SpamGuard', () {
    late AppDatabase db;
    late ProviderContainer c;
    late _Actions actions;
    final acc = AccountModel(
        id: 'a', type: AccountType.imap, email: 'me@corp.example', displayName: 'Я',
        username: 'me@corp.example', createdAt: DateTime(2026));

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a', type: AccountType.imap.index, email: acc.email, displayName: 'Я', username: acc.email,
          createdAt: DateTime(2026)));
      for (final (id, type) in [
        ('INBOX', FolderType.inbox),
        ('Spam', FolderType.junk),
        ('Sent', FolderType.sent),
      ]) {
        await db.into(db.folders).insert(
            FoldersCompanion.insert(id: id, accountId: 'a', displayName: id, type: Value(type.index)));
      }
      // Контакт и тот, кому писали.
      await db.into(db.contacts).insert(ContactsCompanion.insert(
          id: 'c1', email: 'friend@mail.example', displayName: 'Друг', source: Value(ContactSource.personal.index)));
      await db.into(db.emails).insert(EmailsCompanion.insert(
            id: 'Sent:1',
            accountId: 'a',
            folderId: 'Sent',
            fromEmail: 'me@corp.example',
            toRecipients: '[{"email":"Partner@firm.example"},{"email":"ivan-petrov@firm.example"}]',
            subject: 'Договор',
            receivedAt: DateTime(2026, 11, 30),
          ));
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        emailActionsProvider.overrideWith((ref) => actions = _Actions(ref)),
      ]);
      c.read(emailActionsProvider);
    });

    tearDown(() async {
      c.dispose();
      await db.close();
    });


    test('«В спам» блокирует адрес незнакомца; «Не спам» снимает и запоминает', () async {
      final guard = c.read(spamGuardProvider);
      final m = _mail('INBOX:1', 'Promo@Shop.example');
      expect(await guard.willLearn(acc, m), isTrue);
      expect(await guard.learnSpam(acc, m), isTrue);
      final rules = c.read(senderRulesProvider.notifier);
      expect(rules.blockFor('promo@shop.example', accountId: 'a'), isNotNull);
      expect(rules.blockFor('other@shop.example', accountId: 'a'), isNull, reason: 'только адрес, не домен');

      await guard.learnNotSpam(m);
      expect(rules.blockFor('promo@shop.example', accountId: 'a'), isNull);
      expect(guard.trusted, contains('promo@shop.example'));
      expect(await guard.willLearn(acc, m), isFalse, reason: 'надёжный');

      // Снова «В спам» — уже не надёжный, блокируется.
      expect(await guard.learnSpam(acc, m), isTrue);
      expect(guard.trusted, isNot(contains('promo@shop.example')));
    });

    test('надёжных не блокирует: контакт, коллега, свой адрес, адресат, выключено', () async {
      final guard = c.read(spamGuardProvider);
      expect(await guard.learnSpam(acc, _mail('1', 'friend@mail.example')), isFalse, reason: 'контакт');
      expect(await guard.learnSpam(acc, _mail('2', 'boss@corp.example')), isFalse, reason: 'коллега по домену');
      expect(await guard.learnSpam(acc, _mail('3', 'me@corp.example')), isFalse, reason: 'свой адрес');
      expect(await guard.learnSpam(acc, _mail('4', 'partner@firm.example')), isFalse, reason: 'вы ему писали');
      // Похожие адреса — чужие: «_» — не «любой знак», часть адреса — не адрес.
      expect(await guard.isProtected(acc, 'ivan_petrov@firm.example'), isFalse);
      expect(await guard.isProtected(acc, 'petrov@firm.example'), isFalse);
      expect(await guard.isProtected(acc, 'ivan-petrov@firm.example'), isTrue);
      await guard.setLearn(false);
      expect(await guard.learnSpam(acc, _mail('5', 'promo@shop.example')), isFalse, reason: 'выключено');
      expect(c.read(senderRulesProvider), isEmpty);
    });

    test('отметка сервера — в «Спам», кроме надёжных; выключено — на месте', () async {
      final guard = c.read(spamGuardProvider);
      final spam = _mail('INBOX:7', 'bulk@ads.example');
      final friend = _mail('INBOX:8', 'friend@mail.example');
      final plain = _mail('INBOX:9', 'news@ads.example');
      ServerSpamHints.add('a', spam.id);
      ServerSpamHints.add('a', friend.id);
      final out = await guard.applyServerMarks(acc, [spam, friend, plain]);
      expect(out.keys, [spam.id]);
      expect(actions.moved, ['INBOX:7→Spam']);

      await guard.setServerMarks(false);
      ServerSpamHints.add('a', 'INBOX:10');
      expect(await guard.applyServerMarks(acc, [_mail('INBOX:10', 'bulk@ads.example')]), isEmpty);
      expect(actions.moved, hasLength(1));
    });
  });
}

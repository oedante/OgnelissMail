// test/unit/imap_search_test.dart
// Поиск на сервере IMAP: кириллица — литералом {N} с CHARSET UTF-8 (Gmail
// отвечал «BAD Could not parse command» на текст в кавычках).

import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';

import 'fake_imap_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('латиница — в кавычках, без CHARSET', () {
    expect(imapSearchVariants('report', gmail: true), ['X-GM-RAW "report"']);
    expect(imapSearchVariants('report', gmail: false), ['OR OR SUBJECT "report" FROM "report" TO "report"']);
  });

  test('кириллица — литерал с длиной в байтах UTF-8, затем запасной вариант', () {
    const q = 'смирнов';
    final n = utf8.encode(q).length; // 14 байт
    final g = imapSearchVariants(q, gmail: true);
    expect(g.first, 'CHARSET UTF-8 X-GM-RAW {$n}\n$q');
    expect(g.last, 'CHARSET UTF-8 X-GM-RAW "$q"');
    final o = imapSearchVariants(q, gmail: false);
    expect(o.first, 'CHARSET UTF-8 OR OR SUBJECT {$n}\n$q FROM {$n}\n$q TO {$n}\n$q');
    // Части команды (enough_mail делит по переводу строки и шлёт после «+»).
    expect(o.first.split('\n').length, 4);
  });

  // Поиск без пределов (22.12.2026, просьба владельца): раньше с сервера —
  // 50 самых новых найденных, остальные не показывались никогда. Теперь —
  // порциями: по дате по всем папкам вместе, следующие — из начатого поиска.
  group('сервер: порциями', () {
    late FakeImapServer srv;
    late ImapService imap;
    AccountModel account() => AccountModel(
          id: 'a1',
          type: AccountType.imap,
          email: 'me@example.com',
          displayName: 'Me',
          username: 'me@example.com',
          imapServer: '127.0.0.1',
          imapPort: srv.port,
          imapEncryption: EncryptionType.none,
          createdAt: DateTime(2026),
        );

    // Заголовок Date у писем тестового сервера — 26.10.2026 10:00 UTC;
    // время прихода — минуты после него (не дальше недели).
    String at(int minute) => '26-Oct-2026 ${(10 + minute ~/ 60).toString().padLeft(2, '0')}:'
        '${(minute % 60).toString().padLeft(2, '0')}:00 +0000';

    setUp(() async {
      FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret'});
      imap = ImapService(SecureStorageService());
      srv = FakeImapServer(caps: 'IMAP4rev1', capsAtLogin: true);
      final inbox = srv.box('INBOX');
      final archive = srv.box('Archive', listFlags: r'\Archive');
      // Во «Входящих» — чётные минуты, в архиве — нечётные: по дате вперемешку.
      for (var i = 0; i < 70; i++) {
        inbox.add('report in$i').internalDate = at(2 * i);
        inbox.add('other in$i').internalDate = at(2 * i + 1);
      }
      for (var i = 0; i < 60; i++) {
        archive.add('report ar$i').internalDate = at(2 * i + 1);
      }
      await srv.start();
    });

    tearDown(() async {
      imap.dispose();
      await srv.close();
    });

    test('все найденные — по дате по обеим папкам, без повторов', () async {
      final got = <EmailModel>[];
      final sizes = <int>[];
      var p = await imap.searchMailboxPage(account(), 'report', limit: 50);
      while (true) {
        got.addAll(p.emails);
        sizes.add(p.emails.length);
        if (!p.more) break;
        p = await imap.searchMailboxPage(account(), 'report', limit: 50, restart: false);
      }
      expect(sizes, [50, 50, 30]);
      expect(got.map((e) => e.id).toSet(), hasLength(130), reason: 'повторы');
      for (var i = 1; i < got.length; i++) {
        expect(got[i - 1].receivedAt.isBefore(got[i].receivedAt), isFalse, reason: 'порядок по дате, строка $i');
      }
      // Первая порция — самые новые из обеих папок.
      expect(got.first.subject, 'report in69');
      expect(got.take(50).any((e) => e.subject.contains('ar')), isTrue);
      expect(got.last.subject, 'report in0');
    });

    test('новый запрос — поиск заново, не продолжение прежнего', () async {
      await imap.searchMailboxPage(account(), 'report', limit: 50);
      final p = await imap.searchMailboxPage(account(), 'other', limit: 50, restart: false);
      expect(p.emails.first.subject, 'other in69');
      expect(p.emails, hasLength(50));
      expect(p.more, isTrue);
    });
  });
}

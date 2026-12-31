// U03 (ТЗ 30.12.2026): пароль не уходит, пока соединение не защищено и
// сертификат сервера не проверен — IMAP, SMTP, Sieve, календарь.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart' show AuthOrigins;
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/services/mail/dav/dav_client.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:ogneliss/services/mail/sieve/managesieve_client.dart';

import '../support/untrusted_tls.dart';

/// Построчный сервер: всё, что прислал клиент (и до TLS, и после), — в [got].
class _Srv {
  _Srv(this.greeting, this.reply, {this.implicitTls = false});
  final String greeting;

  /// Ответ на строку; «TLS» — ответить [tlsOk] и перейти на TLS.
  final String Function(String line) reply;
  final bool implicitTls;
  final got = <String>[];
  late final dynamic _server;
  int get port => _server.port as int;

  Future<void> start() async {
    void onError(Object _) {}
    if (implicitTls) {
      final s = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, untrustedTls());
      _server = s;
      s.listen(_talk, onError: onError);
    } else {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      _server = s;
      s.listen(_talk, onError: onError);
    }
  }

  void _talk(Socket s) {
    s.done.catchError((Object _) => null);
    s.write(greeting);
    var buf = '';
    late StreamSubscription<List<int>> sub;
    sub = s.listen((d) async {
      buf += latin1.decode(d);
      while (buf.contains('\r\n')) {
        final i = buf.indexOf('\r\n');
        final line = buf.substring(0, i);
        buf = buf.substring(i + 2);
        got.add(line);
        final r = reply(line);
        if (r.startsWith('TLS')) {
          s.write(r.substring(3));
          await s.flush();
          sub.pause();
          try {
            final t = await SecureSocket.secureServer(s, untrustedTls());
            t.listen((d) => got.add('после TLS: ${latin1.decode(d)}'), onError: (Object _) {});
          } catch (_) {}
          return;
        }
        s.write(r);
      }
    }, onError: (Object _) {});
  }

  Future<void> close() async => _server.close();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Настоящая сеть (localhost): привязка тестов подменяет HTTP.
  setUp(() {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({'pwd_a1': 'secret'});
  });

  void noAuth(_Srv s) {
    final all = s.got.join('\n').toUpperCase();
    for (final word in ['LOGIN ', 'AUTHENTICATE', 'AUTH ', 'SECRET']) {
      expect(all.contains(word), isFalse, reason: 'до защиты соединения пришло: ${s.got}');
    }
  }

  AccountModel account({int? imap, int? smtp, EncryptionType enc = EncryptionType.starttls}) => AccountModel(
        id: 'a1',
        type: AccountType.imap,
        email: 'me@example.com',
        displayName: 'Me',
        username: 'me@example.com',
        imapServer: 'localhost',
        imapPort: imap,
        imapEncryption: enc,
        smtpServer: 'localhost',
        smtpPort: smtp,
        smtpEncryption: enc,
        createdAt: DateTime(2026),
      );

  String imapReply(String line, {required bool tls}) {
    final tag = line.split(' ').first, cmd = line.split(' ').skip(1).join(' ').toUpperCase();
    if (cmd == 'STARTTLS') return tls ? 'TLS$tag OK begin\r\n' : '$tag BAD unknown command\r\n';
    if (cmd == 'CAPABILITY') return '* CAPABILITY IMAP4rev1 AUTH=PLAIN\r\n$tag OK done\r\n';
    return '$tag OK done\r\n';
  }

  String smtpReply(String line, {required bool tls}) {
    final cmd = line.toUpperCase();
    if (cmd.startsWith('EHLO')) return '250-localhost\r\n${tls ? '250-STARTTLS\r\n' : ''}250 AUTH PLAIN LOGIN\r\n';
    if (cmd == 'STARTTLS') return tls ? 'TLS220 go ahead\r\n' : '502 not implemented\r\n';
    return '250 OK\r\n';
  }

  group('IMAP', () {
    for (final (name, tls, implicit) in [
      ('сервер без STARTTLS', false, false),
      ('STARTTLS с недоверенным сертификатом', true, false),
      ('TLS с недоверенным сертификатом', true, true),
    ]) {
      test(name, () async {
        final s = _Srv('* OK ready\r\n', (l) => imapReply(l, tls: tls), implicitTls: implicit);
        await s.start();
        final imap = ImapService(SecureStorageService());
        expect(
            await imap.testConnection(
                account(imap: s.port, enc: implicit ? EncryptionType.ssl : EncryptionType.starttls)),
            isFalse);
        noAuth(s);
        // Проверка не пустая: до STARTTLS дошли; при неявном TLS сервер не
        // получил ничего.
        expect(s.got.any((l) => l.toUpperCase().contains('STARTTLS')), !implicit);
        imap.dispose();
        await s.close();
      });
    }
  });

  group('SMTP', () {
    for (final (name, tls, implicit) in [
      ('сервер без STARTTLS', false, false),
      ('STARTTLS с недоверенным сертификатом', true, false),
      ('TLS с недоверенным сертификатом', true, true),
    ]) {
      test(name, () async {
        final s = _Srv('220 ready\r\n', (l) => smtpReply(l, tls: tls), implicitTls: implicit);
        await s.start();
        final imap = ImapService(SecureStorageService());
        await expectLater(
            imap.sendEmail(account(smtp: s.port, enc: implicit ? EncryptionType.ssl : EncryptionType.starttls),
                to: [const EmailAddress(email: 'you@example.com')], subject: 'x', bodyHtml: 'x'),
            throwsA(anything));
        noAuth(s);
        expect(s.got.join().toUpperCase().contains('MAIL FROM'), isFalse);
        imap.dispose();
        await s.close();
      });
    }
  });

  group('Sieve', () {
    for (final (name, tls) in [('сервер без STARTTLS', false), ('недоверенный сертификат', true)]) {
      test(name, () async {
        final s = _Srv('"IMPLEMENTATION" "x"\r\n"SASL" "PLAIN"\r\n${tls ? '"STARTTLS"\r\n' : ''}OK\r\n',
            (l) => l == 'STARTTLS' ? 'TLSOK\r\n' : 'OK\r\n');
        await s.start();
        await expectLater(
            ManageSieveClient(host: 'localhost', port: s.port, timeout: const Duration(seconds: 5))
                .connect('me@example.com', 'secret'),
            throwsA(anything));
        noAuth(s);
        await s.close();
      });
    }
  });

  test('календарь: недоверенный сертификат — запроса нет', () async {
    var asked = 0;
    final s = await HttpServer.bindSecure(InternetAddress.loopbackIPv4, 0, untrustedTls());
    s.listen((r) {
      asked++;
      unawaited(r.response.close());
    }, onError: (Object _) {});
    final url = 'https://localhost:${s.port}/dav/';
    final c = DavClient('Basic secret', origins: AuthOrigins.of(url));
    expect(await c.collectionTag(url), isNull);
    expect(c.lastFailure, DavFailure.network);
    expect(asked, 0);
    c.dispose();
    await s.close(force: true);
  });
}

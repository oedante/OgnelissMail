// U10 (A4, 01.01.2027): обрыв связи в разных местах отправки SMTP. До конца
// письма — «точно не ушло», повтор безопасен; после конца письма без ответа —
// «неизвестно», повтор дал бы получателю второе письмо.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';

enum _At { ok, badRecipient, dropAtMail, silentAtMail, lateAtMail, dropInBody, dropAfterBody, silentAfterBody, busyAfterBody }

/// Сервер SMTP, который ломается в нужном месте.
class _Server {
  _Server(this.at, {this.utf8Names = false});
  final _At at;
  final bool utf8Names;
  final lines = <String>[];
  String body = '';
  late ServerSocket _s;
  int get port => _s.port;

  /// Писем принято целиком (пришла завершающая точка).
  int bodies = 0;
  final recipients = <String>[];

  Future<void> start() async {
    _s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _s.listen((c) {
      var inBody = false;
      var buf = '';
      void say(String l) => c.write('$l\r\n');
      say('220 test ESMTP');
      c.listen((d) {
        buf += utf8.decode(d, allowMalformed: true);
        while (true) {
          if (inBody) {
            if (at == _At.dropInBody) return c.destroy();
            final end = buf.indexOf('\r\n.\r\n');
            if (end < 0) return;
            body = buf.substring(0, end);
            buf = buf.substring(end + 5);
            inBody = false;
            bodies++;
            switch (at) {
              case _At.dropAfterBody:
                return c.destroy();
              case _At.silentAfterBody:
                return;
              case _At.busyAfterBody:
                say('451 4.7.1 try later');
              default:
                say('250 queued');
            }
            continue;
          }
          final i = buf.indexOf('\r\n');
          if (i < 0) return;
          lines.add(buf.substring(0, i));
          final l = buf.substring(0, i).toUpperCase();
          buf = buf.substring(i + 2);
          if (l.startsWith('EHLO')) {
            say('250-test');
            if (utf8Names) say('250-SMTPUTF8');
            say('250 8BITMIME');
          } else if (l.startsWith('MAIL') && at == _At.dropAtMail) {
            return c.destroy();
          } else if (l.startsWith('MAIL') && at == _At.silentAtMail) {
            return;
          } else if (l.startsWith('MAIL') && at == _At.lateAtMail) {
            Timer(const Duration(milliseconds: 700), () => say('250 ok'));
          } else if (l.startsWith('RCPT')) {
            recipients.add(l);
            say(at == _At.badRecipient && l.contains('GHOST') ? '550 no such user' : '250 ok');
          } else if (l == 'DATA') {
            inBody = true;
            say('354 go');
          } else {
            say('250 ok');
          }
        }
      }, onError: (Object _) {}, cancelOnError: true);
      c.done.ignore();
    });
  }

  Future<void> close() => _s.close();
}

void main() {
  final limits = (TolerantSmtpClient.commandLimit, TolerantSmtpClient.replyLimit);
  setUp(() {
    TolerantSmtpClient.commandLimit = const Duration(milliseconds: 400);
    TolerantSmtpClient.replyLimit = const Duration(milliseconds: 400);
  });
  tearDown(() {
    TolerantSmtpClient.commandLimit = limits.$1;
    TolerantSmtpClient.replyLimit = limits.$2;
  });

  Future<(Object?, int)> send(_At at, {int size = 10}) async {
    final srv = _Server(at);
    await srv.start();
    final c = TolerantSmtpClient('example.com');
    Object? error;
    try {
      await c.connectToServer('127.0.0.1', srv.port, isSecure: false);
      await c.ehlo();
      final m = ImapService.buildOutgoingMessage(
          fromName: '',
          fromEmail: 'me@example.com',
          to: const [EmailAddress(email: 'a@example.com')],
          subject: 'Test',
          bodyHtml: '<p>${'x' * size}</p>');
      await c.knowingOutcome(() => c.sendMessage(m, use8BitEncoding: true));
    } catch (e) {
      error = e;
    }
    unawaited(c.disconnect());
    await srv.close();
    return (error, srv.bodies);
  }

  test('письмо принято', () async => expect(await send(_At.ok), (null, 1)));

  for (final at in [_At.dropAtMail, _At.silentAtMail]) {
    test('${at.name}: письмо не уходило — повторять можно', () async {
      final (e, bodies) = await send(at);
      expect(e, isA<SmtpNotSentException>());
      expect(bodies, 0);
    });
  }

  for (final at in [_At.dropAfterBody, _At.silentAfterBody]) {
    test('${at.name}: сервер получил письмо — исход неизвестен', () async {
      final (e, bodies) = await send(at);
      expect(e, isA<SendOutcomeUnknown>());
      expect(bodies, 1);
    });
  }

  test('ответ пришёл после того, как клиент перестал ждать, — письмо не уходит само', () async {
    final srv = _Server(_At.lateAtMail);
    await srv.start();
    final c = TolerantSmtpClient('example.com');
    await c.connectToServer('127.0.0.1', srv.port, isSecure: false);
    await c.ehlo();
    final m = ImapService.buildOutgoingMessage(
        fromName: '', fromEmail: 'me@example.com', to: const [EmailAddress(email: 'a@example.com')],
        subject: 'Test', bodyHtml: '<p>x</p>');
    await expectLater(c.knowingOutcome(() => c.sendMessage(m)), throwsA(isA<SmtpNotSentException>()));
    await Future<void>.delayed(const Duration(milliseconds: 800));
    expect(srv.bodies, 0);
    await srv.close();
  });

  test('один получатель отвергнут — не получает никто, причина видна', () async {
    final srv = _Server(_At.badRecipient);
    await srv.start();
    final c = TolerantSmtpClient('example.com');
    await c.connectToServer('127.0.0.1', srv.port, isSecure: false);
    await c.ehlo();
    final m = ImapService.buildOutgoingMessage(
        fromName: '', fromEmail: 'me@example.com',
        to: const [EmailAddress(email: 'ghost@example.com'), EmailAddress(email: 'ivan@почта.рф')],
        subject: 'Test', bodyHtml: '<p>x</p>');
    await expectLater(c.knowingOutcome(() => c.sendMessage(m)),
        throwsA(isA<SmtpException>().having((e) => e.response.code, 'код', 550)));
    expect(srv.bodies, 0, reason: 'повтор после исправления адреса никому не даст второго письма');
    expect(srv.recipients.last, 'RCPT TO:<IVAN@XN--80A1ACNY.XN--P1AI>', reason: 'домен — латиницей');
    unawaited(c.disconnect());
    await srv.close();
  });

  // U09: имя до «@» не латиницей — как есть и только серверу с SMTPUTF8.
  for (final knows in [true, false]) {
    test('имя не латиницей, сервер ${knows ? 'умеет' : 'не умеет'}', () async {
      final srv = _Server(_At.ok, utf8Names: knows);
      await srv.start();
      final c = TolerantSmtpClient('example.com');
      await c.connectToServer('127.0.0.1', srv.port, isSecure: false);
      await c.ehlo();
      c.dsn = const DsnRequest(envelopeId: 'x');
      Future<void> send(List<String> to) => c.knowingOutcome(() async {
            c.prepareAddresses([for (final e in to) asciiDomainOf(e)]);
            final m = ImapService.buildOutgoingMessage(
                fromName: '', fromEmail: 'me@example.com', to: [for (final e in to) EmailAddress(email: e)],
                subject: 'Test', bodyHtml: '<p>x</p>');
            return c.sendMessage(m, use8BitEncoding: true);
          });
      if (knows) {
        await send(['иван@почта.рф', 'a@example.com']);
        expect(srv.lines, contains('MAIL FROM:<me@example.com> BODY=8BITMIME SMTPUTF8'));
        expect(srv.lines, contains('RCPT TO:<иван@xn--80a1acny.xn--p1ai>'));
        expect(srv.body, contains('иван@xn--80a1acny.xn--p1ai'));
        expect(srv.bodies, 1);
      } else {
        await expectLater(send(['a@example.com', 'иван@почта.рф']), throwsA(isA<AddressNeedsUtf8>()));
        expect(srv.lines.where((l) => l.startsWith('MAIL')), isEmpty, reason: 'не ушло никому');
      }
      // Следующее письмо — на обычный адрес: без SMTPUTF8.
      srv.lines.clear();
      await send(['ivan@почта.рф']);
      expect(srv.lines.first, 'MAIL FROM:<me@example.com> BODY=8BITMIME');
      unawaited(c.disconnect());
      await srv.close();
    });
  }

  test('домен адреса — в Punycode', () {
    expect(asciiDomainOf('a@example.com'), 'a@example.com');
    expect(asciiDomainOf('a@Почта.РФ'), 'a@xn--80a1acny.xn--p1ai');
    expect(asciiDomainOf('a@mail.bücher.example'), 'a@mail.xn--bcher-kva.example');
    expect(asciiDomainOf('a@президент.рф'), 'a@xn--d1abbgf6aiiy.xn--p1ai');
    expect(asciiDomainOf('без собаки'), 'без собаки');
  });

  test('обрыв посреди большого письма — «принято» не считается', () async {
    final (e, bodies) = await send(_At.dropInBody, size: 8000000);
    expect(e, anyOf(isA<SmtpNotSentException>(), isA<SendOutcomeUnknown>()));
    expect(bodies, 0);
  });

  test('отказ после письма (451) — отказ, а не «неизвестно»', () async {
    final (e, _) = await send(_At.busyAfterBody);
    expect(e, isA<SmtpException>().having((x) => x.response.code, 'код', 451));
  });

  test('Message-ID — из постоянного id отправки', () {
    const id = 'mabc123def456xyz';
    expect(ImapService.stableMessageId(id, 'Me@Example.com'), '<$id@example.com>');
    expect(ImapService.stableMessageId('q12', 'me@example.com'), isNull, reason: 'номер строки не уникален');
    final at = DateTime(2026, 12, 31, 23, 5);
    final m = ImapService.buildOutgoingMessage(
        fromName: '', fromEmail: 'me@example.com', to: const [], subject: 's', bodyHtml: '',
        messageId: ImapService.stableMessageId(id, 'me@example.com'), date: at);
    expect(m.getHeaderValue('message-id'), '<$id@example.com>');
    expect(m.decodeDate(), at);
  });
}

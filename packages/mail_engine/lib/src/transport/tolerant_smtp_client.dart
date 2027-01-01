// packages/mail_engine/lib/src/transport/tolerant_smtp_client.dart
// SMTP-клиент enough_mail, терпимый к коротким ответам сервера (1.8.12).
//
// Яндекс на «AUTH XOAUTH2» отвечает голым «334» — без пробела и пустого
// вызова (RFC 4954 требует «334 »). Разбор строки в enough_mail 2.1.x берёт
// text.substring(4) и падает с RangeError внутри обработчика сокета: команда
// входа не завершается, отправка ждёт тайм-аут и сдаётся. Письма с ящиков
// Яндекса через OAuth не уходили (журнал владельца 30.10.2026 13:29).
//
// Строка из одного кода дополняется пробелом до разбора; остальное — как в
// enough_mail.
//
// DSN (RFC 3461, 1.9.x, просьба владельца 31.10.2026): если сервер объявил
// DSN в EHLO, к MAIL FROM добавляются RET=HDRS ENVID=<Message-ID>, к
// RCPT TO — NOTIFY=FAILURE,DELAY (или SUCCESS,FAILURE,DELAY по просьбе
// «Запросить подтверждение доставки»). enough_mail параметров конверта не
// принимает, а файлы его не меняем (MPL-2.0): строки команд дополняются в
// writeText — через неё уходят все команды клиента.
//
// Ответы по правилам SMTP (жалоба пользователя 14.11.2026, Mercury из
// XAMPP). enough_mail считал ответом всё, что пришло одним пакетом TCP, а
// EHLO — завершённым, как только в пакете больше одной строки. Сервер,
// который шлёт строки ответа отдельными пакетами, сбивал клиента: хвост
// ответа на EHLO засчитывался как ответ на AUTH, дальше всё сдвигалось на
// один ответ, и «354 OK, send data» принимался за ответ на конец письма —
// письмо доходило, а в очереди висело с этой ошибкой. Сервер, ответивший
// на EHLO одной строкой, не дожидался продолжения совсем. Теперь ответ
// собирается целиком (SmtpReplyFramer: «250-…» — продолжение, «250 …» —
// последняя строка), приветствие из нескольких пакетов дочитывается, EHLO —
// своя команда, завершённая по целому ответу.
//
// Имя в EHLO (там же): «EHLO 192.168.1.67» неверно (RFC 5321, 4.1.3) —
// Mercury отвечал «554 Invalid HELO format». Адрес IP — в квадратных
// скобках: «EHLO [192.168.1.67]» (heloName).

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:enough_mail/enough_mail.dart' as em;
// SmtpCommand и ConnectionInfo не вынесены в открытый API enough_mail;
// файлы пакета не меняем — своя команда EHLO наследует его класс.
// ignore: implementation_imports
import 'package:enough_mail/src/private/smtp/smtp_command.dart' show SmtpCommand;
// ignore: implementation_imports
import 'package:enough_mail/src/private/util/client_base.dart' show ConnectionInfo;

import 'net_proxy.dart';

class TolerantSmtpClient extends em.SmtpClient {
  TolerantSmtpClient(
    String clientDomain, {
    super.isLogEnabled,
    super.logName,
    super.onBadCertificate,
  })  : heloDomain = heloName(clientDomain),
        super(heloName(clientDomain));

  /// Имя клиента в EHLO (см. [heloName]).
  final String heloDomain;

  /// Имя для EHLO из домена [domain]: адрес IP — в квадратных скобках
  /// («[192.168.1.67]», «[IPv6:::1]»), имя узла — как есть; пустое или
  /// неверное — «localhost».
  static String heloName(String domain) {
    var d = domain.trim();
    if (d.startsWith('[') && d.endsWith(']')) d = d.substring(1, d.length - 1);
    if (d.toUpperCase().startsWith('IPV6:')) d = d.substring(5);
    final ip = InternetAddress.tryParse(d);
    if (ip != null) return ip.type == InternetAddressType.IPv6 ? '[IPv6:${ip.address}]' : '[${ip.address}]';
    return _host.hasMatch(d) ? d : 'localhost';
  }

  static final _host = RegExp(r'^(?=.{1,253}$)[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$');

  final _bytes = BytesBuilder(copy: false);
  final _framer = SmtpReplyFramer();

  /// Приветствие пришло не целиком — его остаток не ответ на команду.
  bool _greetingRest = false;

  // ── Прокси и сертификат клиента (2.6.5) ──

  /// Туннель CONNECT и/или свой контекст TLS; STARTTLS — на том же соединении.
  final _transport = MailTransport();

  @override
  Future<ConnectionInfo> connectToServer(String host, int port,
      {bool isSecure = true, Duration timeout = const Duration(seconds: 20)}) async {
    _bytes.clear();
    _framer.reset();
    _greetingRest = false;
    final socket = await _transport.open(host, port,
        isSecure: isSecure, timeout: timeout, onBadCertificate: onBadCertificate);
    if (socket == null) return super.connectToServer(host, port, isSecure: isSecure, timeout: timeout);
    // Свой сокет — через обычный путь enough_mail (приветствие, тайм-аут);
    // TLS, если нужен, уже на сокете.
    return NetProxy.viaSocket(
      socket,
      () => super.connectToServer(host, port, isSecure: false, timeout: timeout),
      onUse: () => connectionInfo = ConnectionInfo(host, port, isSecure: isSecure),
    );
  }

  /// STARTTLS через прокси: TLS — на том же туннеле, сертификат — узла
  /// почтового сервера.
  @override
  Future<void> upgradeToSslSocket() async {
    final up = _transport.upgrade(onBadCertificate: onBadCertificate);
    if (up == null) return super.upgradeToSslSocket();
    connect(await up);
  }

  @override
  void onConnectionEstablished(ConnectionInfo connectionInfo, String serverGreeting) {
    super.onConnectionEstablished(connectionInfo, serverGreeting);
    final lines = serverGreeting.split('\r\n');
    _greetingRest = !serverGreeting.endsWith('\r\n') || (lines.length > 1 && SmtpReplyFramer.isContinuation(lines[lines.length - 2]));
  }

  @override
  void onDataReceived(Uint8List data) {
    _bytes.add(data);
    final all = _bytes.takeBytes();
    final end = _lastLineEnd(all);
    if (end < 0) {
      _bytes.add(all);
      return;
    }
    if (end + 1 < all.length) _bytes.add(Uint8List.sublistView(all, end + 1));
    final text = utf8.decode(Uint8List.sublistView(all, 0, end + 1), allowMalformed: true);
    final lines = text.split('\r\n')..removeLast();
    for (final reply in _framer.add(lines)) {
      if (_greetingRest) {
        _greetingRest = false;
        continue;
      }
      onServerResponse(reply);
    }
  }

  static int _lastLineEnd(Uint8List b) {
    for (var i = b.length - 1; i > 0; i--) {
      if (b[i] == 10 && b[i - 1] == 13) return i;
    }
    return -1;
  }

  /// EHLO своей командой: ответ уже собран целиком, команда завершена им
  /// (у enough_mail ответ из одной строки «250 имя» не завершал EHLO).
  @override
  Future<em.SmtpResponse> ehlo() async {
    final r = await sendCommand(_EhloCommand(heloDomain));
    final info = serverInfo
      ..capabilities = <String>[]
      ..authMechanisms = <em.AuthMechanism>[];
    for (final line in r.responseLines.skip(1)) {
      if (line.code != 250) continue;
      final ext = line.message.trim();
      info.capabilities.add(ext);
      final up = ext.toUpperCase();
      if (up.startsWith('AUTH ') || up.startsWith('AUTH=')) {
        final names = up.substring(5).split(RegExp(r'\s+'));
        for (final (name, m) in [
          ('PLAIN', em.AuthMechanism.plain),
          ('LOGIN', em.AuthMechanism.login),
          ('CRAM-MD5', em.AuthMechanism.cramMd5),
          ('XOAUTH2', em.AuthMechanism.xoauth2),
        ]) {
          if (names.contains(name) && !info.authMechanisms.contains(m)) info.authMechanisms.add(m);
        }
      } else if (up.startsWith('SIZE ')) {
        info.maxMessageSize = int.tryParse(ext.substring(5).trim());
      }
    }
    return r;
  }

  /// Строки ответа в виде, который понимает enough_mail: «334» → «334 ».
  static List<String> normalize(List<String> lines) => [
        for (final l in lines) RegExp(r'^\d{3}$').hasMatch(l) ? '$l ' : l,
      ];

  @override
  void onServerResponse(List<String> responseTexts) {
    _activity = DateTime.now();
    if (_bodyStarted) _bodyReplied = true;
    super.onServerResponse(normalize(responseTexts));
  }

  /// Запрос DSN для следующей отправки; null — без DSN.
  DsnRequest? dsn;

  bool _dsnUsed = false;
  bool _dataStarted = false;

  // ── Исход отправки (A4, 01.01.2027) ──

  /// Текст письма начал уходить, ушёл целиком, на него пришёл ответ.
  bool _bodyStarted = false;
  bool _bodySent = false;
  bool _bodyReplied = false;

  /// Исход уже объявлен — в это соединение больше ничего не пишем.
  bool _abandoned = false;
  DateTime _activity = DateTime.now();

  /// Сколько ждать сервер: ответ на команду, передача письма, ответ на письмо.
  /// Раньше предела не было, и при пропавшей связи письмо висело
  /// «отправляется» бесконечно.
  static Duration commandLimit = const Duration(minutes: 2);
  static Duration bodyLimit = const Duration(minutes: 15);
  static Duration replyLimit = const Duration(minutes: 5);

  Duration get _limit => !_bodyStarted ? commandLimit : (_bodySent ? replyLimit : bodyLimit);

  /// Выполнить отправку [deliver] и отличить «письмо точно не ушло» от
  /// «неизвестно». Письмо передано целиком, а ответа нет — сервер мог его
  /// принять: [SendOutcomeUnknown], повторять самим нельзя. Связь пропала
  /// раньше конца письма — [SmtpNotSentException], повтор безопасен. Отказ
  /// сервера — как есть.
  Future<void> knowingOutcome(Future<Object?> Function() deliver) async {
    _bodyStarted = _bodySent = _bodyReplied = false;
    _activity = DateTime.now();
    final late = Completer<Object?>();
    final watch = Timer.periodic(_tick, (_) {
      if (!late.isCompleted && DateTime.now().difference(_activity) > _limit) {
        late.completeError(TimeoutException('SMTP: сервер не отвечает', _limit));
      }
    });
    final work = deliver();
    try {
      await Future.any([work, late.future]);
    } catch (e) {
      work.ignore();
      if (_bodyReplied) rethrow;
      final lost = !isConnected;
      final unknown = _bodySent || (_bodyStarted && !lost);
      if (!unknown && !lost && e is! TimeoutException) rethrow;
      // Ответ, пришедший позже, продолжил бы отправку сам — и письмо ушло бы
      // вместе с повтором из очереди.
      _abandoned = true;
      unawaited(disconnect());
      throw unknown ? SendOutcomeUnknown(e) : SmtpNotSentException(e);
    } finally {
      watch.cancel();
    }
  }

  static Duration get _tick => commandLimit < const Duration(seconds: 10)
      ? const Duration(milliseconds: 50)
      : const Duration(seconds: 5);

  /// В последней отправке параметры DSN ушли серверу.
  bool get dsnUsed => _dsnUsed;

  /// Сервер уже получил DATA: сбой после этого — не из-за параметров DSN.
  bool get dataStarted => _dataStarted;

  /// Сервер объявил DSN (RFC 3461) в ответе на EHLO.
  bool get supportsDsn => serverInfo.capabilities.any((c) => c.trim().toUpperCase() == 'DSN');

  /// Сервер принимает адреса не латиницей до «@» (SMTPUTF8, RFC 6531).
  bool get supportsUtf8 => serverInfo.capabilities.any((c) => c.trim().toUpperCase().split(' ').first == 'SMTPUTF8');

  bool _utf8 = false;

  /// Адреса письма перед отправкой: есть имя не латиницей — письмо уходит с
  /// SMTPUTF8, а сервер без него получает не искажённый адрес, а ничего
  /// ([AddressNeedsUtf8]).
  void prepareAddresses(Iterable<String> emails) {
    final odd = emails.where((e) => e.codeUnits.any((c) => c > 127)).firstOrNull;
    if (odd != null && !supportsUtf8) throw AddressNeedsUtf8(odd);
    _utf8 = odd != null;
  }

  @override
  Future writeText(String text, [dynamic logObject, Duration? timeout]) {
    if (_utf8 && _mailFrom.hasMatch(text)) text = '$text SMTPUTF8';
    if (_abandoned) return Future<void>.error(StateError('SMTP: соединение брошено'));
    _activity = DateTime.now();
    // После DATA и ответа 354 идёт само письмо; RSET — отказ от него.
    if (_dataStarted && !_bodyStarted && text != 'RSET') {
      _bodyStarted = true;
      return super.writeText(text, logObject, timeout).then((v) {
        _bodySent = true;
        _activity = DateTime.now();
        return v;
      });
    }
    if (text == 'DATA') _dataStarted = true;
    final req = dsn;
    if (req != null && supportsDsn) {
      final line = applyDsn(text, req);
      if (!identical(line, text)) {
        if (text.startsWith('MAIL FROM:')) {
          _dsnUsed = true;
          _dataStarted = false;
        }
        return super.writeText(line, logObject, timeout);
      }
    }
    if (text.startsWith('MAIL FROM:')) {
      _dsnUsed = false;
      _dataStarted = false;
    }
    return super.writeText(text, logObject, timeout);
  }

  static final _mailFrom = RegExp(r'^MAIL FROM:<[^<>\r\n]*>( BODY=8BITMIME)?( SMTPUTF8)?$');
  static final _rcptTo = RegExp(r'^RCPT TO:<[^<>\r\n]*>$');

  /// Строка команды с параметрами DSN; другая строка (текст письма, прочие
  /// команды) — без изменений, тем же объектом.
  static String applyDsn(String line, DsnRequest req) {
    if (_mailFrom.hasMatch(line)) {
      final env = req.envelopeId;
      return '$line RET=HDRS${env == null || env.isEmpty ? '' : ' ENVID=${xtext(env)}'}';
    }
    if (_rcptTo.hasMatch(line)) return '$line NOTIFY=${req.notify}';
    return line;
  }

  /// xtext (RFC 3461, 4): «+», «=», управляющие и не-ASCII символы — «+XX»;
  /// не длиннее 100 знаков, как требует ENVID.
  static String xtext(String v) {
    final b = StringBuffer();
    for (final c in v.codeUnits) {
      if (c < 33 || c > 126 || c == 0x2B || c == 0x3D) {
        b.write('+${(c & 0xFF).toRadixString(16).toUpperCase().padLeft(2, '0')}');
      } else {
        b.writeCharCode(c);
      }
    }
    final s = b.toString();
    return s.length > 100 ? s.substring(0, 100) : s;
  }
}

/// EHLO с именем клиента; завершается ответом сервера (собранным целиком).
class _EhloCommand extends SmtpCommand {
  _EhloCommand(this.name) : super('EHLO');

  final String name;

  @override
  String get command => 'EHLO $name';

  @override
  bool isCommandDone(em.SmtpResponse response) => true;
}

/// Сборка ответов SMTP из строк (RFC 5321, 4.2.1): «250-…» — продолжение,
/// строка без «-» после кода («250 …», «334») — последняя. Строки приходят
/// пакетами как угодно: ответ может быть разрезан на несколько пакетов,
/// а в одном пакете — быть несколько ответов.
class SmtpReplyFramer {
  final _pending = <String>[];

  static final _cont = RegExp(r'^\d{3}-');

  static bool isContinuation(String line) => _cont.hasMatch(line);

  /// Строки [lines] очередного пакета → готовые ответы.
  List<List<String>> add(Iterable<String> lines) {
    final out = <List<String>>[];
    for (final l in lines) {
      if (l.isEmpty && _pending.isEmpty) continue;
      _pending.add(l);
      if (!isContinuation(l)) {
        out.add(List.of(_pending));
        _pending.clear();
      }
    }
    return out;
  }

  void reset() => _pending.clear();
}

/// Что просить у сервера об отчётах о доставке (RFC 3461).
class DsnRequest {
  /// ENVID: Message-ID письма без <> — по нему отчёт находит своё письмо.
  final String? envelopeId;

  /// Сообщать и об успешной доставке («Запросить подтверждение доставки»).
  final bool notifySuccess;

  const DsnRequest({this.envelopeId, this.notifySuccess = false});

  String get notify => notifySuccess ? 'SUCCESS,FAILURE,DELAY' : 'FAILURE,DELAY';
}

/// Письмо передано серверу, а ответ не пришёл: принято оно или нет —
/// неизвестно. Повторять отправку без человека нельзя — получатель мог бы
/// получить письмо дважды.
class SendOutcomeUnknown implements Exception {
  final Object cause;
  const SendOutcomeUnknown(this.cause);

  @override
  String toString() => 'Отправка: сервер не подтвердил приём письма ($cause)';
}

/// Сервер не поддерживает SMTPUTF8, а в адресе [email] до «@» — не латиница.
/// Письмо не уходило никому. Адреса в тексте ошибки нет: он попал бы в журнал.
class AddressNeedsUtf8 implements Exception {
  final String email;
  const AddressNeedsUtf8(this.email);

  @override
  String toString() => 'SMTP: сервер без SMTPUTF8, имя в адресе не латиницей';
}

/// SMTP: письмо не отправлено — сбой до передачи письма (подключение или
/// вход). Повтор безопасен: сервер письма не получал. Тайм-аут здесь — не
/// «сервер мог принять письмо» (1.8.12: такое письмо сразу падало в «не
/// отправлено» без повтора).
class SmtpNotSentException implements Exception {
  final Object cause;
  const SmtpNotSentException(this.cause);

  @override
  String toString() => 'SMTP: письмо не отправлено ($cause)';
}

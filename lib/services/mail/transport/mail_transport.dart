// lib/services/mail/transport/mail_transport.dart
// Единый интерфейс транспорта почты. ActiveSync — единый движок mail_engine;
// EWS и IMAP — пока прежние сервисы (переводятся на движок следующими).
// Фабрика transportFor(account) выбирает нужную реализацию по типу аккаунта,
// устраняя повторяющиеся if (usesEas)/else if (usesEws) по всему коду.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/account_model.dart';
import '../../../data/models/email_model.dart';
import '../ews/ews_service.dart';
import '../imap/imap_service.dart';
import '../engine/mail_engine_service.dart';
import '../flag_due.dart' show FlagPlan;
import 'package:mail_engine/mail_engine.dart' as me show MailFollowUp;
import '../../security/smime_service.dart';
import 'dart:typed_data';

/// Контракт транспорта почты — единый для всех протоколов.
abstract class MailTransport {
  /// Отправить письмо. Возвращает true при успехе.
  Future<bool> send(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc,
    List<EmailAddress> bcc,
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    bool saveSentCopy,
    List<({String name, String? contentType, Uint8List bytes})> attachments,
    String importance,
    String sensitivity,
    /// Постоянный id отправки (запись очереди): EAS передаёт его как
    /// ClientId, и повтор той же отправки сервер не выполняет дважды.
    String? clientId,
    /// Отправитель «от имени» (адрес отправки, 1.6.27); null — владелец ящика.
    EmailAddress? from,
    /// «Запросить подтверждение доставки» (1.9.x): DSN NOTIFY=SUCCESS у SMTP.
    /// Exchange (EWS, ActiveSync) — только отчёты, которые сервер шлёт сам.
    bool requestDeliveryReport,
    /// «Запросить уведомление о прочтении» (2.2.0) — все способы подключения.
    bool requestReadReceipt,
  });

  Future<void> setRead(AccountModel account, {required String emailId, required String folderId, required bool isRead});
  /// [plan] — дни и напоминание флажка (Exchange; у IMAP дат нет).
  Future<void> setFlag(AccountModel account,
      {required String emailId, required String folderId, required bool isFlagged, FlagPlan? plan});
  /// Переместить письмо. Возвращает новый id письма, если транспорт его
  /// меняет и сообщает (EWS); null — id не изменился или обновлён самим
  /// транспортом (ActiveSync, IMAP переименовывают строку сами).
  Future<String?> move(AccountModel account, {required String emailId, required String fromFolderId, required String toFolderId});
  Future<void> delete(AccountModel account, {required String emailId, required String folderId, bool hard});
}

/// Транспорт, у которого приём письма сервером и копия в «Отправленных» —
/// разные шаги (SMTP и IMAP): сбой второго не повод отправлять заново (A4).
abstract interface class StagedTransport {
  /// Отправить. [onAccepted] — сервер принял письмо. false — письмо ушло, а
  /// копия не сохранена: [saveCopy] позже.
  Future<bool> sendStaged(AccountModel account, Letter letter,
      {required String clientId, required Future<void> Function() onAccepted});

  /// Сохранить копию принятого письма; [date] — когда его приняли.
  Future<void> saveCopy(AccountModel account, Letter letter, {required String clientId, required DateTime date});

  /// Письмо этой отправки уже в «Отправленных» — значит, принято.
  Future<bool?> sentHas(AccountModel account, Letter letter, {required String clientId});
}

/// Письмо к отправке.
class Letter {
  final List<EmailAddress> to;
  final List<EmailAddress> cc;
  final List<EmailAddress> bcc;
  final String subject;
  final String bodyHtml;
  final String? inReplyTo;
  final List<({String name, String? contentType, Uint8List bytes})> attachments;
  final String importance;
  final String sensitivity;
  final EmailAddress? from;
  final bool requestDeliveryReport;
  final bool requestReadReceipt;

  const Letter({
    required this.to,
    this.cc = const [],
    this.bcc = const [],
    required this.subject,
    required this.bodyHtml,
    this.inReplyTo,
    this.attachments = const [],
    this.importance = 'Normal',
    this.sensitivity = 'Normal',
    this.from,
    this.requestDeliveryReport = false,
    this.requestReadReceipt = false,
  });
}

// ─────────────────────────── EWS ───────────────────────────
class EwsTransport implements MailTransport {
  final EwsService _ews;
  final SmimeService _smime;
  EwsTransport(this._ews, this._smime);

  @override
  Future<bool> send(AccountModel account, {required List<EmailAddress> to, List<EmailAddress> cc = const [], List<EmailAddress> bcc = const [], required String subject, required String bodyHtml, String? inReplyTo, bool saveSentCopy = true, List<({String name, String? contentType, Uint8List bytes})> attachments = const [], String importance = 'Normal', String sensitivity = 'Normal', String? clientId, EmailAddress? from, bool requestDeliveryReport = false, bool requestReadReceipt = false}) async {
    sensitivity = _smime.enforce(account, sensitivity);
    await _ews.sendEmail(account, to: to, cc: cc, bcc: bcc, subject: subject, bodyHtml: bodyHtml, inReplyTo: inReplyTo, saveSentCopy: saveSentCopy, attachments: attachments, importance: importance, sensitivity: sensitivity,
        from: from,
        requestReadReceipt: requestReadReceipt,
        mimeTransform: _smime.senderFor(account, sensitivity, [for (final a in [...to, ...cc, ...bcc]) a.email]));
    return true;
  }

  @override
  Future<void> setRead(AccountModel account, {required String emailId, required String folderId, required bool isRead}) =>
      _ews.markAsRead(account, emailId: emailId, isRead: isRead);
  @override
  Future<void> setFlag(AccountModel account,
          {required String emailId, required String folderId, required bool isFlagged, FlagPlan? plan}) =>
      _ews.flagEmail(account, emailId: emailId, isFlagged: isFlagged, start: plan?.start, due: plan?.due);
  @override
  Future<String?> move(AccountModel account, {required String emailId, required String fromFolderId, required String toFolderId}) =>
      _ews.moveEmail(account, emailId: emailId, targetFolderId: toFolderId);
  @override
  Future<void> delete(AccountModel account, {required String emailId, required String folderId, bool hard = false}) =>
      _ews.deleteEmail(account, emailId: emailId, hardDelete: hard);
}

// ─────────────────────────── IMAP ───────────────────────────
class ImapTransport implements MailTransport, StagedTransport {
  final ImapService _imap;
  final SmimeService _smime;
  ImapTransport(this._imap, this._smime);

  @override
  Future<bool> send(AccountModel account, {required List<EmailAddress> to, List<EmailAddress> cc = const [], List<EmailAddress> bcc = const [], required String subject, required String bodyHtml, String? inReplyTo, bool saveSentCopy = true, List<({String name, String? contentType, Uint8List bytes})> attachments = const [], String importance = 'Normal', String sensitivity = 'Normal', String? clientId, EmailAddress? from, bool requestDeliveryReport = false, bool requestReadReceipt = false}) async {
    sensitivity = _smime.enforce(account, sensitivity);
    await _imap.sendEmail(account, to: to, cc: cc, bcc: bcc, subject: subject, bodyHtml: bodyHtml, inReplyTo: inReplyTo, attachments: attachments, importance: importance, sensitivity: sensitivity,
        from: from,
        requestDeliveryReport: requestDeliveryReport,
        requestReadReceipt: requestReadReceipt,
        clientId: clientId,
        mimeTransform: _smime.senderFor(account, sensitivity, [for (final a in [...to, ...cc, ...bcc]) a.email]));
    return true;
  }

  Future<Uint8List> Function(Uint8List mime)? _protector(AccountModel account, Letter l) =>
      _smime.senderFor(account, l.sensitivity, [for (final a in [...l.to, ...l.cc, ...l.bcc]) a.email]);

  @override
  Future<bool> sendStaged(AccountModel account, Letter letter,
          {required String clientId, required Future<void> Function() onAccepted}) =>
      _imap.sendEmail(account,
          to: letter.to,
          cc: letter.cc,
          bcc: letter.bcc,
          subject: letter.subject,
          bodyHtml: letter.bodyHtml,
          inReplyTo: letter.inReplyTo,
          attachments: letter.attachments,
          importance: letter.importance,
          sensitivity: letter.sensitivity,
          from: letter.from,
          requestDeliveryReport: letter.requestDeliveryReport,
          requestReadReceipt: letter.requestReadReceipt,
          clientId: clientId,
          onAccepted: onAccepted,
          mimeTransform: _protector(account, letter));

  @override
  Future<void> saveCopy(AccountModel account, Letter letter, {required String clientId, required DateTime date}) =>
      _imap.saveCopyOf(account,
          clientId: clientId,
          date: date,
          to: letter.to,
          cc: letter.cc,
          bcc: letter.bcc,
          subject: letter.subject,
          bodyHtml: letter.bodyHtml,
          inReplyTo: letter.inReplyTo,
          attachments: letter.attachments,
          importance: letter.importance,
          sensitivity: letter.sensitivity,
          from: letter.from,
          requestReadReceipt: letter.requestReadReceipt,
          mimeTransform: _protector(account, letter));

  @override
  Future<bool?> sentHas(AccountModel account, Letter letter, {required String clientId}) =>
      _imap.sentHas(account, clientId: clientId, from: letter.from?.email ?? account.email);

  @override
  Future<void> setRead(AccountModel account, {required String emailId, required String folderId, required bool isRead}) =>
      _imap.markAsRead(account, folderId: folderId, uid: emailId, isRead: isRead);
  @override
  Future<void> setFlag(AccountModel account,
          {required String emailId, required String folderId, required bool isFlagged, FlagPlan? plan}) =>
      _imap.flagEmail(account, folderId: folderId, uid: emailId, isFlagged: isFlagged);
  @override
  Future<String?> move(AccountModel account, {required String emailId, required String fromFolderId, required String toFolderId}) async {
    await _imap.moveEmail(account, fromFolderId: fromFolderId, toFolderId: toFolderId, uid: emailId);
    return null;
  }
  @override
  Future<void> delete(AccountModel account, {required String emailId, required String folderId, bool hard = false}) =>
      _imap.deleteEmail(account, folderId: folderId, uid: emailId, hard: hard);
}

// ─────────────────────────── Единый движок (mail_engine) ───────────────────────────
class EngineTransport implements MailTransport {
  final MailEngineService _engine;
  // ignore: unused_field
  final AccountModel _account;
  EngineTransport(this._engine, this._account);

  @override
  Future<bool> send(AccountModel account, {required List<EmailAddress> to, List<EmailAddress> cc = const [], List<EmailAddress> bcc = const [], required String subject, required String bodyHtml, String? inReplyTo, bool saveSentCopy = true, List<({String name, String? contentType, Uint8List bytes})> attachments = const [], String importance = 'Normal', String sensitivity = 'Normal', String? clientId, EmailAddress? from, bool requestDeliveryReport = false, bool requestReadReceipt = false}) =>
      _engine.send(account,
          to: to,
          cc: cc,
          bcc: bcc,
          subject: subject,
          bodyHtml: bodyHtml,
          attachments: attachments,
          inReplyTo: inReplyTo,
          importance: importance,
          sensitivity: sensitivity,
          clientId: clientId,
          from: from,
          requestReadReceipt: requestReadReceipt);

  @override
  Future<void> setRead(AccountModel account, {required String emailId, required String folderId, required bool isRead}) =>
      _engine.setRead(account, folderId: folderId, serverId: emailId, isRead: isRead);
  @override
  Future<void> setFlag(AccountModel account,
          {required String emailId, required String folderId, required bool isFlagged, FlagPlan? plan}) =>
      isFlagged && plan != null && account.usesEas
          ? _engine.setFollowUp(account,
              folderId: folderId,
              serverId: emailId,
              followUp: me.MailFollowUp(
                  flagType: 'Flag for follow up', start: plan.start, due: plan.due, reminder: plan.remindAt))
          : _engine.setFlag(account, folderId: folderId, serverId: emailId, isFlagged: isFlagged);
  @override
  Future<String?> move(AccountModel account, {required String emailId, required String fromFolderId, required String toFolderId}) async {
    await _engine.moveMessage(account, fromFolderId: fromFolderId, serverId: emailId, toFolderId: toFolderId);
    return null;
  }
  @override
  Future<void> delete(AccountModel account, {required String emailId, required String folderId, bool hard = false}) =>
      _engine.deleteMessage(account, folderId: folderId, serverId: emailId, hard: hard);
}

// ─────────────────────────── Фабрика ───────────────────────────
class MailTransportFactory {
  final Ref _ref;
  MailTransportFactory(this._ref);

  /// Выбрать транспорт по типу аккаунта — единая точка маршрутизации.
  /// EAS-аккаунты обслуживает единый движок mail_engine; остальные — пока прежние сервисы.
  MailTransport forAccount(AccountModel account) {
    if (account.usesEas) {
      return EngineTransport(_ref.read(mailEngineServiceProvider), account);
    } else if (account.usesEws || account.isExchange) {
      return EwsTransport(_ref.read(ewsServiceProvider), _ref.read(smimeServiceProvider));
    } else {
      return ImapTransport(_ref.read(imapServiceProvider), _ref.read(smimeServiceProvider));
    }
  }
}

final mailTransportFactoryProvider = Provider<MailTransportFactory>((ref) {
  return MailTransportFactory(ref);
});

// lib/services/mail/graph/cloud_ews_service.dart
// EWS или Microsoft Graph (B5, 01.01.2027). Всё приложение ходит к Exchange
// через один объект — EwsService. Здесь он же, но операции общего ящика
// облачного Exchange (GraphBoxes.isOn) уходят в Graph (GraphMailbox);
// остальные ящики работают как раньше.
//
// Операция, которой у Graph для общего ящика нет (автоответ, правила,
// категории, заметки, задачи), отвечает «нет данных». Забытая операция до
// EWS не дойдёт: [guard] не пускает (ТЗ, I15 — ни одного обращения к EWS).

import 'dart:typed_data';

import 'package:mail_engine/mail_engine.dart' as me show SendOutcomeUnknown;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/errors/app_exceptions.dart';
import '../../../core/logging/app_logger.dart';
import '../../../data/models/account_model.dart';
import '../../../data/models/calendar_event_model.dart';
import '../../../data/models/contact_model.dart';
import '../../../data/models/email_model.dart';
import '../../../data/models/folder_model.dart';
import '../../../data/models/task_model.dart';
import '../../../features/settings/providers/settings_provider.dart' show EmailFetchMode;
import '../../rules/auto_rules_service.dart' show AutoRule;
import '../ews/ews_delta_sync.dart' show EwsDeltaSyncResult;
import '../ews/ews_service.dart';
import '../oauth/graph_tokens.dart';
import 'graph_boxes.dart';
import 'graph_mailbox.dart';

class CloudEwsService extends EwsService {
  final GraphTokens _tokens;
  final SharedPreferences _prefs;
  final Map<String, GraphMailbox> _boxes = {};

  CloudEwsService({required super.secureStorage, required this._tokens, required this._prefs});

  /// Ящик Graph; null — ящик работает по EWS.
  GraphMailbox? _box(AccountModel a) {
    if (!GraphBoxes.isOn(_prefs, a)) return null;
    final known = _boxes[a.id];
    // Имя ящика могли поменять — оно в поле «От».
    if (known != null && known.account.displayName == a.displayName) return known;
    final engine = _tokens.sharedEngine(a);
    return engine == null ? null : _boxes[a.id] = GraphMailbox(a, engine);
  }

  bool _graph(AccountModel a) => GraphBoxes.isOn(_prefs, a);

  @override
  void guard(AccountModel account) {
    if (!_graph(account)) return;
    AppLogger.warning('Общий ящик через Graph: операция по EWS остановлена');
    throw const ExchangeException(
        userMessage: 'Недоступно для общего ящика', messageKey: 'sharedGraphUnsupported', code: 'GRAPH_ONLY');
  }

  @override
  void clearClientCache(String accountId) {
    _boxes.remove(accountId);
    super.clearClientCache(accountId);
  }

  // ════════════════════════ Папки ════════════════════════

  @override
  Future<List<FolderModel>> getFolders(AccountModel account) =>
      _box(account)?.getFolders() ?? super.getFolders(account);

  @override
  Future<bool> createFolder(AccountModel account, String displayName, {String parentId = 'msgfolderroot'}) =>
      _box(account)?.createFolder(displayName, parentId: parentId) ??
      super.createFolder(account, displayName, parentId: parentId);

  @override
  Future<bool> renameFolder(AccountModel account, {required String folderId, required String newName}) =>
      _box(account)?.renameFolder(folderId, newName) ??
      super.renameFolder(account, folderId: folderId, newName: newName);

  @override
  Future<bool> moveFolder(AccountModel account, {required String folderId, String toParentId = 'msgfolderroot'}) =>
      _box(account)?.moveFolder(folderId, toParentId) ??
      super.moveFolder(account, folderId: folderId, toParentId: toParentId);

  @override
  Future<bool> deleteFolder(AccountModel account, {required String folderId}) =>
      _box(account)?.deleteFolder(folderId) ?? super.deleteFolder(account, folderId: folderId);

  // ════════════════════════ Письма ════════════════════════

  @override
  Future<EwsDeltaSyncResult?> folderChanges(AccountModel account,
          {required String folderId, String? syncState, int maxChanges = 100, bool idOnly = false}) async =>
      await _box(account)?.delta(folderId: folderId, state: syncState, max: maxChanges, idOnly: idOnly);

  @override
  Future<List<EmailModel>> getEmails(
    AccountModel account, {
    required String folderId,
    int offset = 0,
    int count = 50,
    EmailFetchMode fetchMode = EmailFetchMode.noAttachments,
  }) =>
      _box(account)?.getEmails(folderId: folderId, offset: offset, count: count) ??
      super.getEmails(account, folderId: folderId, offset: offset, count: count, fetchMode: fetchMode);

  /// У Graph данные встречи приходят вместе с письмом.
  @override
  Future<List<EmailModel>> fillMeetings(AccountModel account, List<EmailModel> emails) async =>
      _graph(account) ? emails : await super.fillMeetings(account, emails);

  @override
  Future<EmailModel> getEmailDetail(AccountModel account, {required String emailId}) =>
      _box(account)?.getEmailDetail(emailId) ?? super.getEmailDetail(account, emailId: emailId);

  @override
  Future<Uint8List> getAttachment(AccountModel account, {required String attachmentId, String? emailId}) =>
      _box(account)?.getAttachment(attachmentId, emailId: emailId) ??
      super.getAttachment(account, attachmentId: attachmentId, emailId: emailId);

  @override
  Future<Uint8List?> getMimeContent(AccountModel account, String itemId) =>
      _box(account)?.getMime(itemId) ?? super.getMimeContent(account, itemId);

  @override
  Future<List<String>> itemIdsBefore(AccountModel account,
          {required String folderId, required DateTime before, int count = 100, int limit = 20000}) =>
      _box(account)?.idsBefore(folderId: folderId, before: before, limit: limit) ??
      super.itemIdsBefore(account, folderId: folderId, before: before, count: count, limit: limit);

  @override
  Future<({List<EmailModel> emails, bool more})> searchEmailsPage(AccountModel account,
          {required String query, String? folderId, int limit = 50, int offset = 0}) =>
      _box(account)?.search(query, folderId: folderId, limit: limit, offset: offset) ??
      super.searchEmailsPage(account, query: query, folderId: folderId, limit: limit, offset: offset);

  @override
  Future<void> markAsRead(AccountModel account, {required String emailId, required bool isRead}) =>
      _box(account)?.setRead(emailId, isRead) ?? super.markAsRead(account, emailId: emailId, isRead: isRead);

  @override
  Future<void> setImportance(AccountModel account, {required String emailId, required String importance}) =>
      _box(account)?.setImportance(emailId, importance) ??
      super.setImportance(account, emailId: emailId, importance: importance);

  @override
  Future<void> flagEmail(AccountModel account,
          {required String emailId, required bool isFlagged, DateTime? start, DateTime? due}) =>
      _box(account)?.setFlag(emailId, isFlagged, start: start, due: due) ??
      super.flagEmail(account, emailId: emailId, isFlagged: isFlagged, start: start, due: due);

  @override
  Future<bool> setCategories(AccountModel account, {required String itemId, required List<String> categories}) =>
      _box(account)?.setCategories(itemId, categories) ??
      super.setCategories(account, itemId: itemId, categories: categories);

  @override
  Future<String?> moveEmail(AccountModel account, {required String emailId, required String targetFolderId}) =>
      _box(account)?.move(emailId, targetFolderId) ??
      super.moveEmail(account, emailId: emailId, targetFolderId: targetFolderId);

  @override
  Future<void> deleteEmail(AccountModel account, {required String emailId, bool hardDelete = false}) =>
      _box(account)?.delete(emailId, hard: hardDelete) ??
      super.deleteEmail(account, emailId: emailId, hardDelete: hardDelete);

  @override
  Future<({bool ok, bool proposed})> respondToMeeting(
    AccountModel account, {
    required String itemId,
    required String response,
    bool send = true,
    String? comment,
    DateTime? proposedStart,
    DateTime? proposedEnd,
  }) =>
      _box(account)?.respond(itemId,
          response: response, send: send, comment: comment, proposedStart: proposedStart, proposedEnd: proposedEnd) ??
      super.respondToMeeting(account,
          itemId: itemId, response: response, send: send, comment: comment, proposedStart: proposedStart,
          proposedEnd: proposedEnd);

  // ════════════════════════ Отправка ════════════════════════

  @override
  Future<String> sendEmail(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    bool isHtml = true,
    String? inReplyTo,
    bool saveSentCopy = true,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    Future<Uint8List> Function(Uint8List mime)? mimeTransform,
    EmailAddress? from,
    bool requestReadReceipt = false,
  }) async {
    final box = _box(account);
    if (box == null) {
      return super.sendEmail(account,
          to: to, cc: cc, bcc: bcc, subject: subject, bodyHtml: bodyHtml, isHtml: isHtml, inReplyTo: inReplyTo,
          saveSentCopy: saveSentCopy, attachments: attachments, importance: importance, sensitivity: sensitivity,
          mimeTransform: mimeTransform, from: from, requestReadReceipt: requestReadReceipt);
    }
    await box.send(
        to: to, cc: cc, bcc: bcc, subject: subject, html: await EwsService.cleanBody(bodyHtml, isHtml: isHtml),
        inReplyTo: inReplyTo, files: attachments, importance: importance, sensitivity: sensitivity,
        transform: mimeTransform, from: from, readReceipt: requestReadReceipt, saveCopy: saveSentCopy);
    return '';
  }

  @override
  Future<String?> saveDraft(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    ({String inReplyTo, String references})? thread,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
  }) =>
      _box(account)?.saveDraft(
          to: to, cc: cc, bcc: bcc, subject: subject, html: bodyHtml, inReplyTo: thread?.references,
          files: attachments) ??
      super.saveDraft(account,
          to: to, cc: cc, bcc: bcc, subject: subject, bodyHtml: bodyHtml, thread: thread, attachments: attachments);

  @override
  Future<bool> forwardOnServer(
    AccountModel account, {
    required String referenceItemId,
    String? referenceChangeKey,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String bodyHtml,
    String? newSubject,
    bool saveSentCopy = true,
    bool rethrowErrors = false,
  }) {
    final box = _box(account);
    if (box == null) {
      return super.forwardOnServer(account,
          referenceItemId: referenceItemId, referenceChangeKey: referenceChangeKey, to: to, cc: cc, bcc: bcc,
          bodyHtml: bodyHtml, newSubject: newSubject, saveSentCopy: saveSentCopy, rethrowErrors: rethrowErrors);
    }
    return _orFalse(rethrowErrors, () => box.respondOnServer(referenceItemId,
        reply: false, to: to, cc: cc, bcc: bcc, html: bodyHtml, subject: newSubject, saveCopy: saveSentCopy));
  }

  @override
  Future<bool> replyOnServer(
    AccountModel account, {
    required String referenceItemId,
    bool all = false,
    required String bodyHtml,
    String? newSubject,
    bool rethrowErrors = false,
  }) {
    final box = _box(account);
    if (box == null) {
      return super.replyOnServer(account,
          referenceItemId: referenceItemId, all: all, bodyHtml: bodyHtml, newSubject: newSubject,
          rethrowErrors: rethrowErrors);
    }
    return _orFalse(rethrowErrors,
        () => box.respondOnServer(referenceItemId, reply: true, all: all, html: bodyHtml, subject: newSubject));
  }

  /// Отказ — false (письмо уйдёт обычной отправкой). «Неизвестно, ушло ли» —
  /// всегда исключением: обычная отправка дала бы второе такое же письмо.
  static Future<bool> _orFalse(bool rethrowErrors, Future<bool> Function() f) async {
    try {
      return await f();
    } on me.SendOutcomeUnknown {
      rethrow;
    } catch (e) {
      if (rethrowErrors) rethrow;
      AppLogger.warning('Graph: ответ силами сервера не получился — $e');
      return false;
    }
  }

  // ════════════════════════ Календарь и контакты ════════════════════════

  @override
  Future<List<CalendarEventModel>> getCalendarEvents(AccountModel account,
          {required DateTime startDate, required DateTime endDate}) =>
      _box(account)?.getEvents(startDate, endDate) ??
      super.getCalendarEvents(account, startDate: startDate, endDate: endDate);

  @override
  Future<String> createCalendarEvent(AccountModel account, {required CalendarEventModel event, String? category}) =>
      _box(account)?.createEvent(event, category: category) ??
      super.createCalendarEvent(account, event: event, category: category);

  @override
  Future<String?> getChangeKey(AccountModel account, String itemId) async =>
      _graph(account) ? 'graph' : await super.getChangeKey(account, itemId);

  @override
  Future<bool> updateCalendarEvent(AccountModel account,
          {required String itemId, required String changeKey, required CalendarEventModel event, String? category,
          bool keepCategories = false, String sendTo = 'SendToAllAndSaveCopy'}) =>
      _box(account)?.updateEvent(itemId, event, category: category, keepCategories: keepCategories) ??
      super.updateCalendarEvent(account,
          itemId: itemId, changeKey: changeKey, event: event, category: category, keepCategories: keepCategories,
          sendTo: sendTo);

  @override
  Future<({String id, String changeKey, DateTime start, DateTime end})?> getRecurringMaster(
          AccountModel account, String occurrenceId) =>
      _box(account)?.master(occurrenceId) ?? super.getRecurringMaster(account, occurrenceId);

  @override
  Future<bool> forwardCalendarItem(AccountModel account,
          {required String itemId, required List<EmailAddress> to, String note = ''}) =>
      _box(account)?.forwardEvent(itemId, to, note: note) ??
      super.forwardCalendarItem(account, itemId: itemId, to: to, note: note);

  @override
  Future<bool> deleteCalendarEvent(AccountModel account, {required String itemId, bool series = false}) =>
      _box(account)?.deleteEvent(itemId, series: series) ??
      super.deleteCalendarEvent(account, itemId: itemId, series: series);

  @override
  Future<List<ContactModel>> getContacts(AccountModel account, {int offset = 0, int maxResults = 200}) =>
      _box(account)?.getContacts(max: maxResults) ??
      super.getContacts(account, offset: offset, maxResults: maxResults);

  @override
  Future<String> createContact(AccountModel account, {required ContactModel contact}) =>
      _box(account)?.createContact(contact) ?? super.createContact(account, contact: contact);

  @override
  Future<bool> deleteContact(AccountModel account, {required String itemId}) =>
      _box(account)?.deleteContact(itemId) ?? super.deleteContact(account, itemId: itemId);

  // ════════════════════════ Чего у общего ящика в Graph нет ════════════════════════

  @override
  Future<OofSettings?> getOofSettings(AccountModel account) async =>
      _graph(account) ? null : await super.getOofSettings(account);

  @override
  Future<List<Map<String, dynamic>>> getInboxRules(AccountModel account) async =>
      _graph(account) ? const [] : await super.getInboxRules(account);

  @override
  Future<String?> createInboxRule(AccountModel account, AutoRule rule) async =>
      _graph(account) ? null : await super.createInboxRule(account, rule);

  @override
  Future<List<({String name, int color})>?> getCategoryList(AccountModel account) async =>
      _graph(account) ? null : await super.getCategoryList(account);

  @override
  Future<bool> setCategoryColor(AccountModel account, String name, int color) async =>
      _graph(account) ? false : await super.setCategoryColor(account, name, color);

  @override
  Future<String?> getOwaSignatureHtml(AccountModel account) async =>
      _graph(account) ? null : await super.getOwaSignatureHtml(account);

  /// Подписок на чужой ящик Graph не даёт — новые письма узнаёт опрос
  /// (imap_push_service.dart).
  @override
  Future<String?> subscribeStreaming(AccountModel account, List<String> folderIds) async =>
      _graph(account) ? null : await super.subscribeStreaming(account, folderIds);

  @override
  Future<List<TaskModel>> getTasks(AccountModel account) async =>
      _graph(account) ? const [] : await super.getTasks(account);

  @override
  Future<List<Map<String, String>>> getNotes(AccountModel account, {int offset = 0, int maxResults = 200}) async =>
      _graph(account) ? const [] : await super.getNotes(account, offset: offset, maxResults: maxResults);
}

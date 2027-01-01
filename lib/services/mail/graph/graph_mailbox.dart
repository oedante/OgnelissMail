// lib/services/mail/graph/graph_mailbox.dart
// Общий ящик Exchange Online через Microsoft Graph (B5, 01.01.2027). Раньше
// такие ящики работали только по EWS, а Microsoft выключает его в Exchange
// Online 1 апреля 2027 года.
//
// Запросы идут к /users/<адрес общего ящика>/… токеном основного ящика
// (права GraphEngine.sharedScopes). Отдаёт те же модели, что EwsService, —
// остальное приложение разницы не видит (выбор пути — cloud_ews_service.dart).
//
// Идентификаторы. Id письма, папки и вложения у EWS и Graph — одни и те же
// байты, разная только запись base64: «/» и «+» против «-» и «_» (так их
// переводит и сама Microsoft: Office.js, convertToRestId). В базе остаётся
// запись EWS, здесь — перевод на границе. Поэтому общий ящик, добавленный до
// перехода, писем заново не качает.
//
// Отправка — в два шага: черновик (готовое письмо MIME, как у SMTP) и его
// отправка. Ответ потерялся — черновик по неизменяемому id показывает, ушло
// ли письмо: вслепую второй раз оно не отправляется (ТЗ, U13).

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:mail_engine/mail_engine.dart' as me;

import '../../../core/errors/app_exceptions.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/utils/category_colors.dart';
import '../../../data/models/account_model.dart';
import '../../../data/models/calendar_event_model.dart';
import '../../../data/models/contact_model.dart';
import '../../../data/models/email_model.dart';
import '../../../data/models/folder_model.dart';
import '../../security/mail_classification.dart' show MailLabel;
import '../../security/smime_mime.dart' show SmimeMime;
import '../ews/ews_delta_sync.dart' show EwsDeltaSyncResult;
import '../ews/ews_xml_parser.dart' show EwsXmlParser;
import '../flag_due.dart' show FlagDues;
import '../imap/imap_service.dart' show ImapService;
import '../unsubscribe_service.dart' show encodeListUnsubscribe;

typedef MailFile = ({String name, String? contentType, Uint8List bytes});

class GraphMailbox {
  final AccountModel account;
  final me.GraphEngine _g;
  final Future<void> Function(Duration) _sleep;

  GraphMailbox(this.account, this._g, {Future<void> Function(Duration)? sleep})
      : _sleep = sleep ?? Future<void>.delayed;

  late final String _root = me.GraphEngine.userPath(account.sharedMailboxEmail ?? account.email);

  /// Самое большое готовое письмо одним запросом (предел Graph — 4 МБ в
  /// base64). Больше — файлы загружаются отдельно.
  static const maxMime = 2800 * 1024;

  /// Файл до этого размера — обычным запросом, больше — частями.
  static const maxSimpleFile = 2800 * 1024;

  // ════════════════════════ Идентификаторы ════════════════════════

  static String toRest(String id) => id.replaceAll('/', '-').replaceAll('+', '_');
  static String toEws(String id) => id.replaceAll('-', '/').replaceAll('_', '+');

  static String _enc(String id) => Uri.encodeComponent(toRest(id));
  String _msg(String id) => '$_root/messages/${_enc(id)}';
  String _folder(String id) => '$_root/mailFolders/${_enc(id)}';
  String _event(String id) => '$_root/events/${_enc(id)}';

  /// Ошибка Graph — ошибкой приложения. Отказ Graph не значит, что неверен
  /// пароль основного ящика: «требуется вход» по нему не ставится.
  static Object translate(Object e) {
    if (e is! me.GraphException) return e;
    final tech = 'Graph ${e.code}';
    if (e.status == 0 || e.status == 401) {
      return ExchangeException(
          userMessage: 'Microsoft не дал доступ к общему ящику', messageKey: 'sharedGraphConsent',
          technicalMessage: tech, code: 'GRAPH_CONSENT');
    }
    if (e.status == 403) {
      return ExchangeException(
          userMessage: 'Нет доступа к общему ящику', messageKey: 'sharedGraphForbidden',
          technicalMessage: tech, code: 'FORBIDDEN');
    }
    if (e.status == 429 || e.status >= 500) return ServerUnavailableException(technicalMessage: 'HTTP ${e.status} ${e.code}');
    return ExchangeException(userMessage: 'Exchange: ${e.message.isEmpty ? e.code : e.message}', technicalMessage: tech);
  }

  Future<T> _run<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on me.GraphException catch (e) {
      throw translate(e);
    }
  }

  // ════════════════════════ Папки ════════════════════════

  Map<String, FolderType>? _system;

  /// Папки ящика. Пусто — доступа к почте нет (может быть только календарь).
  /// Открыта одна папка «Входящие» (так делятся без полного доступа) — она.
  Future<List<FolderModel>> getFolders() => _run(() async {
        const sel = {
          r'$select': 'id,displayName,parentFolderId,childFolderCount,unreadItemCount,totalItemCount',
          r'$top': '100',
        };
        final raw = <Map<String, dynamic>>[];
        try {
          var level = [(await _all('$_root/mailFolders', sel))];
          while (level.isNotEmpty) {
            final next = <List<Map<String, dynamic>>>[];
            for (final list in level) {
              raw.addAll(list);
              for (final f in list) {
                if ((f['childFolderCount'] as num? ?? 0) > 0) {
                  next.add(await _all('${_folder('${f['id']}')}/childFolders', sel));
                }
              }
            }
            level = next;
          }
        } on me.GraphException catch (e) {
          if (!e.notFound && e.status != 403) rethrow;
          if (raw.isNotEmpty) rethrow; // часть списка — не весь список
          try {
            final inbox = await _g.get('$_root/mailFolders/inbox', query: {r'$select': sel[r'$select']!});
            if (inbox is Map<String, dynamic>) raw.add(inbox);
          } on me.GraphException catch (e) {
            if (!e.notFound && e.status != 403) rethrow;
            return const <FolderModel>[];
          }
        }
        final folders = [
          for (final f in raw)
            FolderModel(
              id: toEws('${f['id']}'),
              accountId: account.id,
              parentId: f['parentFolderId'] is String ? toEws(f['parentFolderId'] as String) : null,
              displayName: '${f['displayName'] ?? ''}',
              serverPath: toEws('${f['id']}'),
              unreadCount: (f['unreadItemCount'] as num? ?? 0).toInt(),
              totalCount: (f['totalItemCount'] as num? ?? 0).toInt(),
              showInUnified: FolderModel.unifiedByDefault(FolderType.custom),
              sortOrder: 10,
            ),
        ];
        return EwsXmlParser.applyDistinguished(folders, await _systemFolders());
      });

  /// Стандартные папки — по именам Graph, на любом языке ящика.
  Future<Map<String, FolderType>> _systemFolders() async {
    final known = _system;
    if (known != null) return known;
    final out = <String, FolderType>{};
    for (final e in EwsXmlParser.distinguishedTypes.entries) {
      try {
        final f = await _g.get('$_root/mailFolders/${e.key}', query: {r'$select': 'id'});
        if (f is Map && f['id'] is String) out[toEws(f['id'] as String)] = e.value;
      } on me.GraphException catch (err) {
        // Без «Входящих» по id тип папок был бы неверным — лучше ошибка.
        if (!err.notFound && err.status != 403) rethrow;
      }
    }
    return _system = out;
  }

  /// Список целиком; не дочитан — ошибка: по неполному списку папок
  /// приложение убрало бы остальные.
  Future<List<Map<String, dynamic>>> _all(String path, Map<String, String> query) async {
    final r = await _g.list_(path, query: query, maxPages: me.GraphEngine.allPages);
    if (!r.complete) throw const me.GraphException(200, 'incompleteList');
    return r.items;
  }

  Future<bool> createFolder(String name, {String parentId = 'msgfolderroot'}) => _ok(() =>
      _g.post('${_folder(parentId)}/childFolders', {'displayName': name}));

  Future<bool> renameFolder(String id, String name) => _ok(() => _g.patch(_folder(id), {'displayName': name}));

  Future<bool> moveFolder(String id, String toParentId) =>
      _ok(() => _g.post('${_folder(id)}/move', {'destinationId': toRest(toParentId)}));

  Future<bool> deleteFolder(String id) => _ok(() => _g.post('${_folder(id)}/move', {'destinationId': 'deleteditems'}));

  /// Как у EWS: отказ сервера — false, сбой связи — исключение.
  Future<bool> _ok(Future<Object?> Function() f) async {
    try {
      await f();
      return true;
    } on me.GraphException catch (e) {
      if (e.status >= 400 && e.status < 500 && e.status != 401 && e.status != 429) {
        AppLogger.warning('Graph: ${e.code}');
        return false;
      }
      throw translate(e);
    }
  }

  /// Открыта ли почта ([mail]) или календарь.
  Future<bool> canOpen({required bool mail}) async {
    try {
      await _g.get(mail ? '$_root/mailFolders/inbox' : '$_root/calendar', query: {r'$select': 'id'});
      return true;
    } on me.GraphException catch (e) {
      if (e.status == 403 || e.status == 404) return false;
      throw translate(e);
    }
  }

  // ════════════════════════ Письма ════════════════════════

  static const _listFields = 'id,conversationId,internetMessageId,subject,from,toRecipients,ccRecipients,bccRecipients,'
      'receivedDateTime,sentDateTime,isRead,isDraft,hasAttachments,importance,bodyPreview,flag,categories,'
      'isReadReceiptRequested,parentFolderId';

  Future<List<EmailModel>> getEmails({required String folderId, int offset = 0, int count = 50}) => _run(() async {
        final r = await _g.list_('${_folder(folderId)}/messages',
            query: {
              r'$select': _listFields,
              r'$orderby': 'receivedDateTime desc',
              r'$top': '$count',
              if (offset > 0) r'$skip': '$offset',
            },
            maxPages: 1);
        return _withMeetings([for (final m in r.items) ?emailOf(m, account.id, folderId)], r.items);
      });

  Future<EmailModel> getEmailDetail(String id) => _run(() async {
        const fields = '$_listFields,body,replyTo,internetMessageHeaders';
        // Отметки ответа и пересылки, размер, пометка «личное» — свойства
        // MAPI. Не приняты — письмо всё равно должно открыться.
        const extra = "singleValueExtendedProperties(\$filter=id eq 'Integer 0x1081' or id eq 'Integer 0x36' "
            "or id eq 'Integer 0xe08' or id eq 'String 0x1039')";
        Object? m;
        try {
          m = await _g.get(_msg(id), query: const {r'$select': fields, r'$expand': extra});
        } on me.GraphException catch (e) {
          if (e.status != 400) rethrow;
          m = await _g.get(_msg(id), query: const {r'$select': fields});
        }
        if (m is! Map<String, dynamic>) throw const me.GraphException(200, 'emptyMessage');
        final body = m['body'];
        final html = body is Map && '${body['contentType']}'.toLowerCase() == 'html' ? '${body['content'] ?? ''}' : null;
        final plain = body is Map && html == null ? '${body['content'] ?? ''}' : null;
        final files = m['hasAttachments'] == true || (html ?? '').toLowerCase().contains('cid:')
            ? await _attachments(id)
            : const <EmailAttachment>[];
        final props = {
          for (final p in m['singleValueExtendedProperties'] as List? ?? const [])
            if (p is Map) '${p['id']}'.toLowerCase(): '${p['value'] ?? ''}',
        };
        String? header(String name) {
          for (final h in m is Map ? (m['internetMessageHeaders'] as List? ?? const []) : const []) {
            if (h is Map && '${h['name']}'.toLowerCase() == name) return '${h['value'] ?? ''}'.trim();
          }
          return null;
        }

        final spf = header('received-spf');
        final verb = int.tryParse(props['integer 0x1081'] ?? '');
        final base = (await _withMeetings([?emailOf(m, account.id, 'detail')], [m])).first;
        return base.copyWith(
          bodyHtml: html,
          bodyPlain: plain,
          attachments: files,
          replyTo: _people(m['replyTo']),
          references: (props['string 0x1039'] ?? '').split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList(),
          isReplied: verb == 102 || verb == 103,
          isForwarded: verb == 104,
          size: int.tryParse(props['integer 0xe08'] ?? ''),
          authResults: header('authentication-results') ?? (spf == null ? null : 'spf=$spf'),
          listUnsubscribe: encodeListUnsubscribe(
            unsubscribe: header('list-unsubscribe'),
            post: header('list-unsubscribe-post'),
            listId: header('list-id'),
          ),
          sensitivity: MailLabel.fromHeaders(
            sensitivity: switch (props['integer 0x36']) {
              '1' => 'Personal',
              '2' => 'Private',
              '3' => 'Confidential',
              _ => 'Normal',
            },
            classification: header('x-ogneliss-classification'),
            handling: header('x-ogneliss-handling'),
          ),
        );
      });

  Future<List<EmailAttachment>> _attachments(String id) async {
    final list = await _all('${_msg(id)}/attachments',
        const {r'$select': 'id,name,contentType,size,isInline,microsoft.graph.fileAttachment/contentId'});
    final out = <EmailAttachment>[];
    for (final a in list) {
      final kind = '${a['@odata.type']}';
      final aid = a['id'];
      // Ссылка на файл в OneDrive — не файл: скачивать нечего.
      if (aid is! String || kind.endsWith('referenceAttachment')) continue;
      final item = kind.endsWith('itemAttachment');
      var name = '${a['name'] ?? ''}'.trim();
      if (item) {
        name = (name.isEmpty ? 'message' : name).replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_');
        if (!name.toLowerCase().endsWith('.eml')) name = '$name.eml';
      }
      out.add(EmailAttachment(
        id: '${toEws(toRest(id))}$_idSep${toEws(aid)}',
        name: name,
        mimeType: item ? 'message/rfc822' : '${a['contentType'] ?? 'application/octet-stream'}',
        size: (a['size'] as num? ?? 0).toInt(),
        isInline: !item && a['isInline'] == true,
        contentId: item ? null : EmailAttachment.normalizeCid(a['contentId'] as String?),
      ));
    }
    return out;
  }

  /// Graph отдаёт вложение только вместе с письмом: id письма — впереди.
  static const _idSep = '|';

  /// [emailId] — письмо вложения сейчас (id меняется при переносе); без него —
  /// то, из которого вложение прочитано.
  Future<Uint8List> getAttachment(String attachmentId, {String? emailId}) => _run(() async {
        final i = attachmentId.indexOf(_idSep);
        final owner = (emailId ?? '').isNotEmpty ? emailId! : (i > 0 ? attachmentId.substring(0, i) : null);
        if (owner == null) throw const me.GraphException(404, 'noMessage');
        final bytes = await _g.getBytes(
            '${_msg(owner)}/attachments/${_enc(attachmentId.substring(i + 1))}/\$value',
            bodyLimit: const Duration(minutes: 5));
        if (bytes == null) throw const me.GraphException(404, 'ErrorItemNotFound');
        return bytes;
      });

  Future<Uint8List?> getMime(String id) =>
      _run(() => _g.getBytes('${_msg(id)}/\$value', bodyLimit: const Duration(minutes: 3)));

  Future<List<String>> idsBefore({required String folderId, required DateTime before, int limit = 20000}) =>
      _run(() async => [
            for (final m in (await _g.list_('${_folder(folderId)}/messages',
                    query: {
                      r'$select': 'id',
                      r'$filter': 'receivedDateTime lt ${before.toUtc().toIso8601String()}',
                      r'$orderby': 'receivedDateTime asc',
                      r'$top': '500',
                    },
                    maxPages: limit ~/ 500))
                .items)
              if (m['id'] is String) toEws(m['id'] as String),
          ]);

  /// Поиск. Graph не умеет продолжать поиск с места — берём начало списка и
  /// отрезаем уже показанное; дальше 1000 писем он не отдаёт.
  Future<({List<EmailModel> emails, bool more})> search(String query,
          {String? folderId, int limit = 50, int offset = 0}) =>
      _run(() async {
        const most = 1000;
        final want = (offset + limit).clamp(1, most);
        final text = query.replaceAll(r'\', ' ').replaceAll('"', r'\"');
        final r = await _g.list_(folderId == null ? '$_root/messages' : '${_folder(folderId)}/messages',
            query: {r'$search': '"$text"', r'$select': _listFields, r'$top': '${want > 250 ? 250 : want}'},
            maxPages: (want / 250).ceil());
        final got = r.items.skip(offset).take(limit).toList();
        final emails = await _withMeetings([for (final m in got) ?emailOf(m, account.id, folderId ?? 'search')], got);
        return (emails: emails, more: want < most && (r.items.length > want || (!r.complete && got.length >= limit)));
      });

  // ════════════════════════ Отметки, перенос, удаление ════════════════════════

  Future<void> setRead(String id, bool isRead) => _run(() => _g.patch(_msg(id), {'isRead': isRead}));

  Future<void> setImportance(String id, String importance) =>
      _run(() => _g.patch(_msg(id), {'importance': importance.toLowerCase()}));

  Future<bool> setCategories(String id, List<String> names) => _ok(() => _g.patch(_msg(id), {'categories': names}));

  Future<void> setFlag(String id, bool flagged, {DateTime? start, DateTime? due}) => _run(() => _g.patch(_msg(id), {
        'flag': {
          'flagStatus': flagged ? 'flagged' : 'notFlagged',
          if (flagged && start != null && due != null) ...{'startDateTime': _day(start), 'dueDateTime': _day(due)},
        },
      }));

  Future<String?> move(String id, String folderId) => _run(() async {
        final m = await _g.post('${_msg(id)}/move', {'destinationId': toRest(folderId)});
        return m is Map && m['id'] is String ? toEws(m['id'] as String) : null;
      });

  /// Удалить: в «Удалённые» или ([hard]) совсем. Письма уже нет — цель
  /// достигнута.
  Future<void> delete(String id, {bool hard = false}) => _run(() async {
        try {
          await _g.post('${_msg(id)}/${hard ? 'permanentDelete' : 'move'}', hard ? null : {'destinationId': 'deleteditems'});
        } on me.GraphException catch (e) {
          if (!e.notFound) rethrow;
        }
      });

  // ════════════════════════ Изменения папки ════════════════════════

  static const _statePrefix = 'graph:';

  /// Порция изменений папки: [state] — ссылка Graph из прошлого ответа.
  /// Чужое состояние (от EWS) — папка читается с начала. [idOnly] — только
  /// перемотать к концу большой папки.
  Future<EwsDeltaSyncResult> delta({required String folderId, String? state, int max = 100, bool idOnly = false}) async {
    final Object? r;
    try {
      final headers = {'Prefer': 'odata.maxpagesize=$max'};
      r = state != null && state.startsWith(_statePrefix)
          ? await _g.follow(state.substring(_statePrefix.length), headers: headers)
          : await _g.get('${_folder(folderId)}/messages/delta',
              query: {r'$select': idOnly ? 'id' : _listFields}, headers: headers);
    } on me.GraphException catch (e) {
      // Нет доступа или связи — не «состояние негодно»: наверх.
      if (e.status == 0 || e.status == 401 || e.status == 403 || e.status == 429 || e.status >= 500) throw translate(e);
      final stale = e.status == 410 || e.status == 400 || e.code.toLowerCase().contains('syncstate');
      return EwsDeltaSyncResult(
          error: e.toString(),
          responseCode: stale ? 'ErrorInvalidSyncStateData' : (e.notFound ? 'ErrorFolderNotFound' : e.code));
    }
    if (r is! Map) return const EwsDeltaSyncResult(error: 'Graph: пустой ответ');
    final next = r['@odata.nextLink'];
    final link = next ?? r['@odata.deltaLink'];
    final items = [for (final m in r['value'] as List? ?? const []) if (m is Map<String, dynamic>) m];
    final deleted = <String>[];
    final full = <Map<String, dynamic>>[];
    for (final m in items) {
      final id = m['id'];
      if (id is! String) continue;
      if (m['@removed'] != null) {
        deleted.add(toEws(id));
      } else if (!idOnly) {
        // После «перемотки» ссылка отдаёт одни id, а при смене отметки —
        // только её: письмо дочитываем.
        final whole = m.containsKey('receivedDateTime') && m.containsKey('subject') ? m : await _listItem(id);
        whole == null ? deleted.add(toEws(id)) : full.add(whole);
      }
    }
    return EwsDeltaSyncResult(
      syncState: link is String ? '$_statePrefix$link' : null,
      updated: await _withMeetings([for (final m in full) ?emailOf(m, account.id, folderId)], full),
      deletedIds: deleted,
      includesLastItem: next == null,
      error: link is String ? null : 'Graph: нет ссылки продолжения',
    );
  }

  Future<Map<String, dynamic>?> _listItem(String id) => _run(() async {
        try {
          final m = await _g.get(_msg(id), query: const {r'$select': _listFields});
          return m is Map<String, dynamic> ? m : null;
        } on me.GraphException catch (e) {
          if (e.notFound) return null;
          rethrow;
        }
      });

  // ════════════════════════ Приглашения ════════════════════════

  /// Приглашениям, ответам и отменам — время, место и вид: в списке их нет,
  /// такое письмо дочитывается. Не вышло — остаётся письмо без времени.
  Future<List<EmailModel>> _withMeetings(List<EmailModel> emails, List<Map<String, dynamic>> raw) async {
    final kinds = {for (final m in raw) if (_isMeeting(m)) toEws('${m['id']}'): m};
    if (kinds.isEmpty) return emails;
    final out = <EmailModel>[];
    for (final e in emails) {
      final m = kinds[e.id];
      if (m == null) {
        out.add(e);
        continue;
      }
      var full = m;
      if (m['meetingMessageType'] == null) {
        try {
          final got = await _g.get(_msg(e.id));
          if (got is Map<String, dynamic>) full = got;
        } catch (err) {
          AppLogger.debug('Graph: приглашение не дочитано — $err');
        }
      }
      out.add(e.copyWith(meetingJson: meetingOf(full)));
    }
    return out;
  }

  static bool _isMeeting(Map<String, dynamic> m) => '${m['@odata.type']}'.toLowerCase().contains('eventmessage');

  /// Данные встречи письма — в том же виде, что у EWS и ActiveSync.
  static String? meetingOf(Map<String, dynamic> m) {
    if (!_isMeeting(m)) return null;
    final cls = switch ('${m['meetingMessageType']}'.toLowerCase()) {
      'meetingrequest' => 'IPM.Schedule.Meeting.Request',
      'meetingcancelled' => 'IPM.Schedule.Meeting.Canceled',
      'meetingaccepted' => 'IPM.Schedule.Meeting.Resp.Pos',
      'meetingtenativelyaccepted' || 'meetingtentativelyaccepted' => 'IPM.Schedule.Meeting.Resp.Tent',
      'meetingdeclined' => 'IPM.Schedule.Meeting.Resp.Neg',
      _ when '${m['@odata.type']}'.endsWith('eventMessageRequest') => 'IPM.Schedule.Meeting.Request',
      _ => null,
    };
    if (cls == null) return null;
    String? at(String k) => _moment(m[k])?.toIso8601String();
    final place = m['location'] is Map ? '${(m['location'] as Map)['displayName'] ?? ''}'.trim() : '';
    final org = _person(m['from']);
    final name = org.displayName?.trim() ?? '';
    return jsonEncode({
      'start': ?at('startDateTime'),
      'end': ?at('endDateTime'),
      if (m['isAllDay'] == true) 'allDay': true,
      if (place.isNotEmpty) 'location': place,
      // Отправитель приглашения — организатор; у ответа отправитель — участник.
      if (cls.endsWith('Request') && org.email.isNotEmpty)
        'organizer': name.isEmpty || name == org.email ? org.email : '$name <${org.email}>',
      if (m['responseRequested'] == true) 'responseRequested': true,
      if ('${m['type']}' == 'occurrence' || '${m['type']}' == 'exception') 'occurrence': true,
      'class': cls,
    });
  }

  /// Ответ на приглашение: [itemId] — письмо-приглашение или сама встреча.
  Future<({bool ok, bool proposed})> respond(
    String itemId, {
    required String response,
    bool send = true,
    String? comment,
    DateTime? proposedStart,
    DateTime? proposedEnd,
  }) =>
      _run(() async {
        var event = itemId;
        String? invite;
        try {
          final m = await _g.get(_msg(itemId),
              query: const {r'$expand': r'microsoft.graph.eventMessage/event($select=id)', r'$select': 'id'});
          final ev = m is Map ? m['event'] : null;
          if (ev is Map && ev['id'] is String) {
            event = ev['id'] as String;
            invite = itemId;
          }
        } on me.GraphException catch (e) {
          // Не письмо — значит, id встречи.
          if (e.status != 400 && !e.notFound) rethrow;
        }
        final action = switch (response) {
          'accept' => 'accept',
          'tentative' => 'tentativelyAccept',
          _ => 'decline',
        };
        final propose = send && response != 'accept' && proposedStart != null && proposedEnd != null;
        Future<bool> run(bool withTime) => _ok(() => _g.post('${_event(event)}/$action', {
              'sendResponse': send,
              if ((comment ?? '').trim().isNotEmpty) 'comment': comment!.trim(),
              if (withTime) 'proposedNewTime': {'start': _utc(proposedStart!), 'end': _utc(proposedEnd!)},
            }));
        var ok = await run(propose);
        final proposed = ok && propose;
        // Организатор мог запретить предлагать время — ответ без него.
        if (!ok && propose) ok = await run(false);
        // EWS после ответа сам уносил приглашение из «Входящих» — Graph нет.
        if (ok && invite != null) {
          try {
            await delete(invite);
          } catch (e) {
            AppLogger.debug('Graph: приглашение осталось во «Входящих» — $e');
          }
        }
        return (ok: ok, proposed: proposed);
      });

  // ════════════════════════ Отправка ════════════════════════

  /// Отправить письмо от имени общего ящика; копия — в его «Отправленные».
  Future<void> send({
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String html,
    String? inReplyTo,
    List<MailFile> files = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    Future<Uint8List> Function(Uint8List mime)? transform,
    EmailAddress? from,
    bool readReceipt = false,
    bool saveCopy = true,
  }) async {
    final id = await _compose(
        to: to, cc: cc, bcc: bcc, subject: subject, html: html, inReplyTo: inReplyTo, files: files,
        importance: importance, sensitivity: sensitivity, transform: transform, from: from, readReceipt: readReceipt);
    await _sendDraft(id.root, id.id, saveCopy: saveCopy);
  }

  /// Черновик без отправки.
  Future<String?> saveDraft({
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String html,
    String? inReplyTo,
    List<MailFile> files = const [],
  }) async {
    final d = await _compose(
        to: to, cc: cc, bcc: bcc, subject: subject, html: html, inReplyTo: inReplyTo, files: files, immutable: false);
    return toEws(d.id);
  }

  /// Собрать черновик на сервере. Сбой на полпути — начатый черновик
  /// убирается, письмо не отправлено.
  Future<({String root, String id})> _compose({
    required List<EmailAddress> to,
    required List<EmailAddress> cc,
    required List<EmailAddress> bcc,
    required String subject,
    required String html,
    String? inReplyTo,
    required List<MailFile> files,
    String importance = 'Normal',
    String sensitivity = 'Normal',
    Future<Uint8List> Function(Uint8List mime)? transform,
    EmailAddress? from,
    bool readReceipt = false,
    bool immutable = true,
  }) =>
      _run(() async {
        final address = (account.sharedMailboxEmail ?? '').isNotEmpty ? account.sharedMailboxEmail! : account.email;
        final withBytes = [for (final f in files) if (f.bytes.isNotEmpty) f];
        Uint8List build(String body, List<MailFile> files) => SmimeMime.withoutHeaders(
            Uint8List.fromList(utf8.encode(ImapService.buildOutgoingMessage(
              fromName: from == null ? account.displayName : (from.displayName ?? ''),
              fromEmail: address,
              to: to,
              cc: cc,
              subject: subject,
              bodyHtml: body,
              inReplyTo: inReplyTo,
              attachments: files,
              importance: importance,
              sensitivity: sensitivity,
              readReceipt: readReceipt,
            ).renderMessage())),
            const {'bcc'});

        // Одним письмом — если помещается; подписанное иначе и нельзя.
        final total = html.length + withBytes.fold<int>(0, (n, f) => n + f.bytes.length * 4 ~/ 3);
        if (transform != null) {
          if (total > maxMime) throw me.GatewaySizeRejected(total);
          final mime = await transform(build(html, withBytes));
          if (mime.length > maxMime) throw me.GatewaySizeRejected(mime.length);
          return _draft(_root, mime, bcc, const [], immutable);
        }
        if (total < maxMime) {
          final mime = build(html, withBytes);
          if (mime.length <= maxMime) return _draft(_root, mime, bcc, const [], immutable);
        }
        // Большое: письмо без файлов, файлы и картинки из текста — отдельно.
        final inl = me.MimeInlineImages.extract(html, domain: address.split('@').last);
        final parts = [
          for (final p in inl.parts) (name: p.name, type: p.mimeType, bytes: p.bytes, cid: p.cid),
          for (final f in withBytes)
            (name: f.name, type: f.contentType ?? 'application/octet-stream', bytes: f.bytes, cid: null),
        ];
        final mime = build(inl.html, const []);
        try {
          return await _draft(_root, mime, bcc, parts, immutable);
        } on me.GraphException catch (e) {
          // Известная ошибка Microsoft: большой файл в чужой ящик не
          // загружается. Тогда письмо готовится в своём ящике — отправитель
          // тот же, но копия ляжет в свои «Отправленные».
          if (e.status != 403 || !immutable || !parts.any((p) => p.bytes.length > maxSimpleFile)) rethrow;
          AppLogger.info('Graph: большой файл в общий ящик не загрузился — письмо отправляется из своего');
          return _draft('/me', mime, bcc, parts, immutable);
        }
      });

  Future<({String root, String id})> _draft(String root, Uint8List mime, List<EmailAddress> bcc,
      List<({String name, String type, Uint8List bytes, String? cid})> parts, bool immutable) async {
    final headers = immutable ? me.GraphEngine.immutableIds : null;
    final m = await _g.postMime('$root/messages', mime, headers: headers);
    final id = m is Map ? m['id'] : null;
    if (id is! String || id.isEmpty) throw const me.GraphException(200, 'noDraftId');
    final path = '$root/messages/${Uri.encodeComponent(id)}';
    try {
      // Скрытая копия — свойством письма, а не строкой в его тексте.
      if (bcc.isNotEmpty) {
        await _g.patch(path, {'bccRecipients': _recipients(bcc)}, headers: headers);
      }
      for (final p in parts) {
        if (p.bytes.length <= maxSimpleFile) {
          await _g.post(
              '$path/attachments',
              {
                '@odata.type': '#microsoft.graph.fileAttachment',
                'name': p.name,
                'contentType': p.type,
                'contentBytes': base64Encode(p.bytes),
                if (p.cid != null) ...{'isInline': true, 'contentId': p.cid},
              },
              headers: headers);
        } else {
          final s = await _g.post(
              '$path/attachments/createUploadSession',
              {
                'AttachmentItem': {
                  'attachmentType': 'file',
                  'name': p.name,
                  'contentType': p.type,
                  'size': p.bytes.length,
                  if (p.cid != null) ...{'isInline': true, 'contentId': p.cid},
                },
              },
              headers: headers);
          final url = s is Map ? s['uploadUrl'] : null;
          if (url is! String) throw const me.GraphException(200, 'noUploadUrl');
          await _g.upload(url, p.bytes);
        }
      }
    } catch (_) {
      await _drop(path, headers);
      rethrow;
    }
    return (root: root, id: id);
  }

  Future<void> _drop(String path, Map<String, String>? headers) async {
    try {
      await _g.post('$path/permanentDelete', null, headers: headers);
    } catch (e) {
      AppLogger.debug('Graph: начатый черновик не удалён — $e');
    }
  }

  /// Через сколько сверяться, ушло ли письмо, если ответа не было.
  static const _checks = [Duration(seconds: 2), Duration(seconds: 5)];

  Future<void> _sendDraft(String root, String id, {bool saveCopy = true}) async {
    const headers = me.GraphEngine.immutableIds;
    final path = '$root/messages/${Uri.encodeComponent(id)}';
    try {
      await _g.post('$path/send', null, headers: headers);
    } on me.GraphException catch (e) {
      if (!e.uncertain) {
        // Отказ: письмо не ушло.
        await _drop(path, headers);
        if (e.status == 403) {
          throw ExchangeException(
              userMessage: 'Нет права отправлять от имени этого ящика', messageKey: 'sharedSendDenied',
              technicalMessage: 'Graph ${e.code}', code: 'FORBIDDEN');
        }
        throw translate(e);
      }
      if (!await _left(path)) throw me.SendOutcomeUnknown(e);
    } on Exception catch (e) {
      if (!await _left(path)) throw me.SendOutcomeUnknown(e);
    }
    if (!saveCopy) unawaited(_dropCopy(path));
  }

  /// Письмо ушло: по своему неизменяемому id оно уже не черновик.
  Future<bool> _left(String path) async {
    for (final pause in _checks) {
      await _sleep(pause);
      try {
        final m = await _g.get(path, query: const {r'$select': 'isDraft'}, headers: me.GraphEngine.immutableIds);
        if (m is Map && m['isDraft'] == false) return true;
      } catch (_) {
        // Не узнали — итог неизвестен.
      }
    }
    return false;
  }

  /// Копия не нужна (уведомление о прочтении): убрать из «Отправленных», но
  /// только когда письмо уже ушло.
  Future<void> _dropCopy(String path) async {
    if (await _left(path)) await _drop(path, me.GraphEngine.immutableIds);
  }

  /// Ответ или пересылка силами сервера: исходный текст и файлы добавляет
  /// Exchange, на телефон они не скачиваются.
  Future<bool> respondOnServer(
    String originalId, {
    required bool reply,
    bool all = false,
    List<EmailAddress> to = const [],
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String html,
    String? subject,
    bool saveCopy = true,
  }) async {
    const headers = me.GraphEngine.immutableIds;
    final what = reply ? (all ? 'createReplyAll' : 'createReply') : 'createForward';
    final String path;
    final String id;
    try {
      final d = await _g.post('${_msg(originalId)}/$what', null, headers: headers);
      if (d is! Map || d['id'] is! String) return false;
      id = d['id'] as String;
      path = '$_root/messages/${Uri.encodeComponent(id)}';
      try {
        final quoted = d['body'] is Map ? '${(d['body'] as Map)['content'] ?? ''}' : '';
        await _g.patch(
            path,
            {
              'body': {'contentType': 'html', 'content': withReply(quoted, html)},
              'from': {'emailAddress': {'address': account.sharedMailboxEmail ?? account.email}},
              if (!reply) 'toRecipients': _recipients(to),
              if (!reply && cc.isNotEmpty) 'ccRecipients': _recipients(cc),
              if (!reply && bcc.isNotEmpty) 'bccRecipients': _recipients(bcc),
              if ((subject ?? '').trim().isNotEmpty) 'subject': subject!.trim(),
            },
            headers: headers);
      } catch (_) {
        await _drop(path, headers);
        rethrow;
      }
    } on me.GraphException catch (e) {
      throw translate(e);
    }
    await _sendDraft(_root, id, saveCopy: saveCopy);
    return true;
  }

  /// Свой текст — перед цитатой, которую подготовил сервер.
  static String withReply(String quoted, String html) {
    final body = RegExp(r'<body[^>]*>', caseSensitive: false).firstMatch(quoted);
    return body == null ? '$html$quoted' : quoted.replaceRange(body.end, body.end, html);
  }

  static List<Map<String, Object?>> _recipients(List<EmailAddress> list) => [
        for (final a in list)
          {'emailAddress': {'address': a.email, if ((a.displayName ?? '').isNotEmpty) 'name': a.displayName}},
      ];

  // ════════════════════════ Календарь ════════════════════════

  static const _eventFields = 'id,subject,body,location,start,end,isAllDay,attendees,organizer,recurrence,'
      'seriesMasterId,type,sensitivity,showAs,importance,categories,isReminderOn,reminderMinutesBeforeStart,'
      'onlineMeeting,onlineMeetingUrl,isCancelled';

  Future<List<CalendarEventModel>> getEvents(DateTime from, DateTime to) => _run(() async => [
        for (final e in await _all('$_root/calendarView', {
          'startDateTime': from.toUtc().toIso8601String(),
          'endDateTime': to.toUtc().toIso8601String(),
          r'$select': _eventFields,
          r'$top': '100',
        }))
          ?eventOf(e, account.id),
      ]);

  Future<String> createEvent(CalendarEventModel e, {String? category}) => _run(() async {
        final r = await _g.post('$_root/calendar/events', {
          ..._eventBody(e),
          'categories': [?category],
          'recurrence': ?_recurrence(e),
          if (e.attendees.isNotEmpty) ...{
            'responseRequested': e.responseRequested,
            'allowNewTimeProposals': e.allowNewTimeProposal,
          },
          'isReminderOn': e.reminders.isNotEmpty,
          if (e.reminders.isNotEmpty) 'reminderMinutesBeforeStart': e.reminders.first.minutesBefore,
        });
        return r is Map && r['id'] is String ? toEws(r['id'] as String) : '';
      });

  /// Изменить встречу: участникам сообщает сам сервер. Уходит только
  /// изменённое: нетронутое описание — ссылка Teams и оформление — и ответы
  /// участников остаются как были.
  Future<bool> updateEvent(String id, CalendarEventModel e, {String? category, bool keepCategories = false}) =>
      _ok(() async {
        final now = await _g.get(_event(id), query: const {r'$select': _eventFields});
        final was = now is Map<String, dynamic> ? eventOf(now, account.id) : null;
        final body = _eventBody(e);
        if (was != null) {
          final old = _eventBody(was);
          // Начало, конец и «весь день» — только вместе.
          final sameTime = ['start', 'end', 'isAllDay'].every((k) => _same(body[k], old[k]));
          body.removeWhere((k, v) => switch (k) {
                'start' || 'end' || 'isAllDay' => sameTime,
                'body' => (was.description ?? '').trim() == (e.description ?? '').trim(),
                'attendees' => _same(_who(was), _who(e)),
                _ => _same(v, old[k]),
              });
        }
        if (!keepCategories) body['categories'] = [?category];
        return body.isEmpty ? null : await _g.patch(_event(id), body);
      });

  static bool _same(Object? a, Object? b) => jsonEncode(a) == jsonEncode(b);

  static List<String> _who(CalendarEventModel e) =>
      [for (final a in e.attendees) '${a.email.trim().toLowerCase()}|${a.isRequired}']..sort();

  Future<bool> deleteEvent(String id, {bool series = false}) async {
    var target = id;
    if (series) target = (await master(id))?.id ?? id;
    return _ok(() async {
      await _g.delete(_event(target));
      return null;
    });
  }

  Future<bool> forwardEvent(String id, List<EmailAddress> to, {String note = ''}) => _ok(() => _g.post(
      '${_event(id)}/forward', {'toRecipients': _recipients(to), if (note.trim().isNotEmpty) 'comment': note.trim()}));

  Future<({String id, String changeKey, DateTime start, DateTime end})?> master(String occurrenceId) => _run(() async {
        final e = await _g.get(_event(occurrenceId), query: const {r'$select': 'id,type,seriesMasterId'});
        final mid = e is Map ? (e['seriesMasterId'] ?? (e['type'] == 'seriesMaster' ? e['id'] : null)) : null;
        if (mid is! String) return null;
        final m = await _g.get(_event(mid), query: const {r'$select': 'id,start,end'});
        final start = m is Map ? _moment(m['start']) : null;
        final end = m is Map ? _moment(m['end']) : null;
        return start == null || end == null ? null : (id: toEws(mid), changeKey: 'graph', start: start, end: end);
      });

  Map<String, Object?> _eventBody(CalendarEventModel e) => {
        'subject': e.title,
        'body': {'contentType': 'text', 'content': e.description ?? ''},
        'start': e.isAllDay ? _day(e.startTime) : _utc(e.startTime),
        'end': e.isAllDay ? _day(e.endTime) : _utc(e.endTime),
        'isAllDay': e.isAllDay,
        'location': {'displayName': e.location ?? ''},
        'sensitivity': e.isPrivate ? 'private' : 'normal',
        'importance': e.priority.name,
        // Пустой список не отправляем: у встречи, загруженной без участников,
        // иначе ушла бы отмена всем.
        if (e.attendees.any((a) => a.email.isNotEmpty))
          'attendees': [
            for (final a in e.attendees)
              if (a.email.isNotEmpty)
                {
                  'type': a.isRequired ? 'required' : 'optional',
                  'emailAddress': {'address': a.email, if ((a.displayName ?? '').isNotEmpty) 'name': a.displayName},
                },
          ],
      };

  /// Повторение без даты окончания. Дни — по тому же времени, в котором
  /// отправлено начало (UTC), иначе ночная встреча повторялась бы не в тот
  /// день.
  static Map<String, Object?>? _recurrence(CalendarEventModel e) {
    final d = e.isAllDay ? e.startTime.toLocal() : e.startTime.toUtc();
    const days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
    final pattern = switch (e.recurrence) {
      RecurrenceType.none => null,
      RecurrenceType.daily => {'type': 'daily', 'interval': 1},
      RecurrenceType.weekly || RecurrenceType.biweekly => {
          'type': 'weekly',
          'interval': e.recurrence == RecurrenceType.biweekly ? 2 : 1,
          'daysOfWeek': [days[d.weekday - 1]],
          'firstDayOfWeek': 'monday',
        },
      RecurrenceType.monthly => {'type': 'absoluteMonthly', 'interval': 1, 'dayOfMonth': d.day},
      RecurrenceType.yearly => {'type': 'absoluteYearly', 'interval': 1, 'dayOfMonth': d.day, 'month': d.month},
    };
    return pattern == null ? null : {'pattern': pattern, 'range': {'type': 'noEnd', 'startDate': _date(d)}};
  }

  static CalendarEventModel? eventOf(Map<String, dynamic> e, String accountId) {
    final id = e['id'];
    final start = _moment(e['start']);
    final end = _moment(e['end']);
    if (id is! String || start == null || end == null) return null;
    final allDay = e['isAllDay'] == true;
    // «Весь день» — дата без пояса: полночь этого дня по местному времени.
    DateTime day(DateTime u) => DateTime(u.year, u.month, u.hour >= 12 ? u.day + 1 : u.day);
    final from = allDay ? day(start) : start;
    var to = allDay ? day(end) : end;
    if (allDay && !to.isAfter(from)) to = DateTime(from.year, from.month, from.day + 1);
    final body = e['body'] is Map ? '${(e['body'] as Map)['content'] ?? ''}' : '';
    final html = e['body'] is Map && '${(e['body'] as Map)['contentType']}'.toLowerCase() == 'html';
    final pattern = e['recurrence'] is Map ? (e['recurrence'] as Map)['pattern'] : null;
    final online = e['onlineMeeting'] is Map ? (e['onlineMeeting'] as Map)['joinUrl'] : e['onlineMeetingUrl'];
    return CalendarEventModel(
      id: toEws(id),
      accountId: accountId,
      title: '${e['subject'] ?? ''}',
      description: html ? _plain(body) : body,
      descriptionHtml: html ? body : null,
      location: e['location'] is Map ? '${(e['location'] as Map)['displayName'] ?? ''}' : null,
      onlineMeetingUrl: online is String && online.isNotEmpty ? online : null,
      startTime: from,
      endTime: to,
      isAllDay: allDay,
      attendees: [
        for (final a in e['attendees'] as List? ?? const [])
          if (a is Map)
            EventAttendee(
              email: _person(a).email,
              displayName: _person(a).displayName,
              isRequired: a['type'] != 'optional',
              response: switch ('${a['status'] is Map ? (a['status'] as Map)['response'] : ''}') {
                'accepted' || 'organizer' => 1,
                'tentativelyAccepted' => 2,
                'declined' => 3,
                _ => 0,
              },
            ),
      ],
      organizerEmail: _person(e['organizer']).email,
      recurrence: switch (pattern is Map ? '${pattern['type']}' : '') {
        'daily' => RecurrenceType.daily,
        'weekly' => pattern is Map && pattern['interval'] == 2 ? RecurrenceType.biweekly : RecurrenceType.weekly,
        'absoluteMonthly' => RecurrenceType.monthly,
        'absoluteYearly' => RecurrenceType.yearly,
        _ => RecurrenceType.none,
      },
      isPrivate: e['sensitivity'] == 'private',
      colorValue: CategoryColors.valueOf([for (final c in e['categories'] as List? ?? const []) '$c']),
      showAs: switch ('${e['showAs']}') {
        'free' => ShowAs.free,
        'tentative' => ShowAs.tentative,
        'oof' => ShowAs.outOfOffice,
        _ => ShowAs.busy,
      },
      reminders: [
        if (e['isReminderOn'] == true && e['reminderMinutesBeforeStart'] is num)
          EventReminder(minutesBefore: (e['reminderMinutesBeforeStart'] as num).toInt()),
      ],
      isCancelled: e['isCancelled'] == true,
      createdAt: DateTime.now(),
      priority: switch ('${e['importance']}') {
        'high' => EventPriority.high,
        'low' => EventPriority.low,
        _ => EventPriority.normal,
      },
    );
  }

  // ════════════════════════ Контакты ════════════════════════

  Future<List<ContactModel>> getContacts({int max = 500}) => _run(() async => [
        for (final c in (await _g.list_('$_root/contacts',
                query: {
                  r'$select': 'id,displayName,givenName,middleName,surname,initials,companyName,jobTitle,department,'
                      'manager,officeLocation,emailAddresses,businessPhones,mobilePhone',
                  r'$top': '100',
                },
                maxPages: (max / 100).ceil()))
            .items)
          ?contactOf(c, account.id),
      ]);

  Future<String> createContact(ContactModel c) => _run(() async {
        String? v(String? s) => (s ?? '').trim().isEmpty ? null : s!.trim();
        final r = await _g.post('$_root/contacts', {
          'displayName': ?v(c.displayName),
          'fileAs': ?v(c.displayName),
          'givenName': ?v(c.firstName),
          'middleName': ?v(c.middleName),
          'surname': ?v(c.lastName),
          'companyName': ?v(c.company),
          'department': ?v(c.department),
          'jobTitle': ?v(c.jobTitle),
          'officeLocation': ?v(c.office),
          'mobilePhone': ?v(c.phoneMobile),
          if (v(c.phoneWork) case final p?) 'businessPhones': [p],
          if (v(c.email) case final e?) 'emailAddresses': [{'address': e, 'name': v(c.displayName) ?? e}],
        });
        return r is Map && r['id'] is String ? toEws(r['id'] as String) : '';
      });

  Future<bool> deleteContact(String id) => _ok(() async {
        await _g.delete('$_root/contacts/${_enc(id)}');
        return null;
      });

  static ContactModel? contactOf(Map<String, dynamic> c, String accountId) {
    final id = c['id'];
    if (id is! String) return null;
    String? v(String k) {
      final s = '${c[k] ?? ''}'.trim();
      return s.isEmpty ? null : s;
    }

    final mails = c['emailAddresses'];
    final email = mails is List && mails.isNotEmpty && mails.first is Map ? '${(mails.first as Map)['address'] ?? ''}' : '';
    final phones = c['businessPhones'];
    final name = v('displayName') ?? email;
    if (name.isEmpty) return null;
    return ContactModel(
      id: toEws(id),
      accountId: accountId,
      email: email,
      displayName: name,
      firstName: v('givenName'),
      lastName: v('surname'),
      middleName: v('middleName') ?? EwsXmlParser.patronymicFromInitials(v('initials')),
      company: v('companyName'),
      jobTitle: v('jobTitle'),
      department: v('department'),
      manager: v('manager'),
      office: v('officeLocation'),
      phoneWork: phones is List && phones.isNotEmpty ? '${phones.first}' : null,
      phoneMobile: v('mobilePhone'),
      source: ContactSource.exchangeGal,
    );
  }

  // ════════════════════════ Разбор ════════════════════════

  static EmailModel? emailOf(Map<String, dynamic> m, String accountId, String folderId) {
    final id = m['id'];
    if (id is! String || id.isEmpty) return null;
    final flag = m['flag'];
    final flagged = flag is Map && flag['flagStatus'] == 'flagged';
    final due = flagged ? _moment(flag['dueDateTime']) : null;
    DateTime? at(String k) => DateTime.tryParse('${m[k] ?? ''}')?.toUtc();
    return EmailModel(
      id: toEws(id),
      accountId: accountId,
      folderId: folderId,
      conversationId: m['conversationId'] is String ? toEws(m['conversationId'] as String) : null,
      internetMessageId: m['internetMessageId'] as String?,
      from: _person(m['from']),
      to: _people(m['toRecipients']),
      cc: _people(m['ccRecipients']),
      bcc: _people(m['bccRecipients']),
      subject: '${m['subject'] ?? ''}',
      bodyPreview: m['bodyPreview'] as String?,
      receivedAt: at('receivedDateTime') ?? DateTime.now().toUtc(),
      sentAt: at('sentDateTime'),
      isRead: m['isRead'] == true,
      isDraft: m['isDraft'] == true,
      isFlagged: flagged,
      followUpAt: FlagDues.fromEws(due?.toIso8601String()),
      hasAttachments: m['hasAttachments'] == true,
      priority: switch ('${m['importance']}') {
        'high' => EmailPriority.high,
        'low' => EmailPriority.low,
        _ => EmailPriority.normal,
      },
      categories: [for (final c in m['categories'] as List? ?? const []) '$c'],
      readReceiptRequested: m['isReadReceiptRequested'] == true,
      meetingJson: meetingOf(m),
    );
  }

  static EmailAddress _person(Object? v) {
    final a = v is Map ? v['emailAddress'] : null;
    if (a is! Map) return const EmailAddress(email: '');
    return EmailAddress(email: '${a['address'] ?? ''}', displayName: a['name'] as String?);
  }

  static List<EmailAddress> _people(Object? v) =>
      [for (final p in v is List ? v : const []) if (_person(p) case final a when a.email.isNotEmpty) a];

  /// dateTimeTimeZone → момент UTC. Без заголовка Prefer Graph отдаёт UTC.
  static DateTime? _moment(Object? v) {
    final s = v is Map ? '${v['dateTime'] ?? ''}' : '';
    if (s.isEmpty) return null;
    return DateTime.tryParse(s.endsWith('Z') ? s : '${s}Z')?.toUtc();
  }

  static String _date(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// День без времени: полночь UTC этой даты.
  static Map<String, String> _day(DateTime d) => {'dateTime': '${_date(d.toLocal())}T00:00:00', 'timeZone': 'UTC'};

  static Map<String, String> _utc(DateTime d) =>
      {'dateTime': d.toUtc().toIso8601String().replaceFirst('Z', ''), 'timeZone': 'UTC'};

  static String _plain(String html) => html
      .replaceAll(RegExp(r'<(style|head|title)[^>]*>.*?</\1>', caseSensitive: false, dotAll: true), '')
      .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]*>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&')
      .replaceAll(RegExp(r'\r'), '')
      .replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n')
      .trim();
}

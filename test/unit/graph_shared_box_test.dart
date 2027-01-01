// B5: общий ящик облачного Exchange через Microsoft Graph. Поддельный Graph
// отвечает на запросы; обращение к EWS — провал теста (ТЗ, I15).

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart' as me;
import 'package:ogneliss/core/errors/app_exceptions.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/calendar_event_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/services/mail/ews/ews_delta_sync.dart';
import 'package:ogneliss/services/mail/graph/cloud_ews_service.dart';
import 'package:ogneliss/services/mail/graph/graph_boxes.dart';
import 'package:ogneliss/services/mail/graph/graph_mailbox.dart';
import 'package:ogneliss/services/mail/oauth/direct_oauth.dart';
import 'package:ogneliss/services/mail/oauth/graph_tokens.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _shared = AccountModel(
    id: 'shared_1',
    type: AccountType.exchange,
    email: 'sklad@contoso.example',
    displayName: 'Склад',
    username: 'me@contoso.example',
    exchangeAuthMethod: ExchangeAuthMethod.bearer,
    sharedMailboxEmail: 'sklad@contoso.example',
    parentAccountId: 'me',
    createdAt: DateTime(2027));

const _root = '/v1.0/users/sklad%40contoso.example';

typedef _Reply = FutureOr<http.Response> Function(http.Request r);

http.Response _json(Object? body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});

http.Response _error(int status, String code) => _json({'error': {'code': code, 'message': code}}, status);

/// Поддельный Graph: «МЕТОД путь» (без _root) → ответ. Путь — как в запросе.
class _Graph {
  _Graph(this.routes);
  final Map<String, _Reply> routes;
  final log = <http.Request>[];

  late final client = MockClient((r) async {
    log.add(r);
    expect(r.url.host, 'graph.microsoft.com');
    final path = r.url.path.replaceFirst(_root, '');
    final f = routes['${r.method} $path'];
    return f == null ? _error(404, 'ErrorItemNotFound') : await f(r);
  });

  List<String> get calls => [for (final r in log) '${r.method} ${r.url.path.replaceFirst(_root, '')}'];

  Map<String, dynamic> body(String call) =>
      jsonDecode(log.lastWhere((r) => '${r.method} ${r.url.path.replaceFirst(_root, '')}' == call).body)
          as Map<String, dynamic>;

  late final box = GraphMailbox(
      _shared, me.GraphEngine(tokenSource: ({bool force = false}) async => 'tok', httpClient: client),
      sleep: (_) async {});
}

Map<String, dynamic> _mail(String id, {String subject = 'Накладная', bool read = false, Object? type}) => {
      '@odata.type': ?type,
      'id': id,
      'subject': subject,
      'from': {'emailAddress': {'name': 'Анна', 'address': 'anna@contoso.example'}},
      'toRecipients': [
        {'emailAddress': {'name': 'Склад', 'address': 'sklad@contoso.example'}},
      ],
      'receivedDateTime': '2027-01-01T08:00:00Z',
      'isRead': read,
      'isDraft': false,
      'hasAttachments': false,
      'importance': 'high',
      'flag': {
        'flagStatus': 'flagged',
        'dueDateTime': {'dateTime': '2027-01-05T00:00:00.0000000', 'timeZone': 'UTC'},
      },
    };

String _mime(http.Request r) => utf8.decode(base64Decode(r.body), allowMalformed: true);

Future<void> _send(_Graph g, {List<MailFile> files = const [], String html = '<p>Текст</p>', List<EmailAddress> bcc = const []}) =>
    g.box.send(to: const [EmailAddress(email: 'boss@contoso.example')], bcc: bcc, subject: 'Отчёт', html: html, files: files);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('папки', () {
    test('подпапки и тип по стандартной папке — на любом языке; id как у EWS', () async {
      final g = _Graph({
        'GET /mailFolders': (_) => _json({
              'value': [
                {'id': 'in-box_1=', 'displayName': 'Posteingang', 'childFolderCount': 1, 'unreadItemCount': 2, 'totalItemCount': 5},
              ],
            }),
        'GET /mailFolders/in-box_1%3D/childFolders': (_) => _json({
              'value': [
                {'id': 'sub', 'parentFolderId': 'in-box_1=', 'displayName': 'Inbox', 'childFolderCount': 0},
              ],
            }),
        'GET /mailFolders/inbox': (_) => _json({'id': 'in-box_1='}),
      });
      final f = await g.box.getFolders();
      expect([for (final x in f) (x.id, x.type)], [('in/box+1=', FolderType.inbox), ('sub', FolderType.custom)]);
      expect(f.last.parentId, 'in/box+1=');
      expect(f.first.unreadCount, 2);
    });

    test('к почте доступа нет — пусто; открыты только «Входящие» — они', () async {
      final no = _Graph({
        'GET /mailFolders': (_) => _error(403, 'ErrorAccessDenied'),
        'GET /mailFolders/inbox': (_) => _error(403, 'ErrorAccessDenied'),
      });
      expect(await no.box.getFolders(), isEmpty);
      final one = _Graph({
        'GET /mailFolders': (_) => _error(403, 'ErrorAccessDenied'),
        'GET /mailFolders/inbox': (_) => _json({'id': 'i', 'displayName': 'Входящие'}),
      });
      expect((await one.box.getFolders()).single.type, FolderType.inbox);
    });

    test('подпапки не прочитались — ошибка, а не короткий список', () async {
      final g = _Graph({
        'GET /mailFolders': (_) => _json({
              'value': [
                {'id': 'a', 'displayName': 'A', 'childFolderCount': 1},
              ],
            }),
        'GET /mailFolders/a/childFolders': (_) => _error(403, 'ErrorAccessDenied'),
      });
      await expectLater(g.box.getFolders(), throwsA(isA<ExchangeException>()));
    });
  });

  group('изменения папки', () {
    test('продолжение по ссылке, удаления, неполная запись дочитывается', () async {
      final g = _Graph({
        'GET /mailFolders/f/messages/delta': (r) => r.url.queryParameters.containsKey(r'$skiptoken')
            ? _json({
                'value': [
                  {'id': 'old', '@removed': {'reason': 'deleted'}},
                  {'id': 'part-1', 'isRead': true},
                  {'id': 'gone', 'isRead': true},
                ],
                '@odata.deltaLink': 'https://graph.microsoft.com$_root/mailFolders/f/messages/delta?\$deltatoken=D',
              })
            : _json({
                'value': [_mail('m-1')],
                '@odata.nextLink': 'https://graph.microsoft.com$_root/mailFolders/f/messages/delta?\$skiptoken=S',
              }),
        'GET /messages/part-1': (_) => _json(_mail('part-1', read: true)),
      });
      final a = await g.box.delta(folderId: 'f', max: 200);
      expect(a.updated.single.id, 'm/1');
      expect(a.updated.single.priority, EmailPriority.high);
      expect(a.updated.single.followUpAt?.day, 5);
      expect(a.includesLastItem, isFalse);
      final b = await g.box.delta(folderId: 'f', state: a.syncState);
      expect(b.includesLastItem, isTrue);
      expect(b.updated.single.id, 'part/1');
      expect(b.updated.single.isRead, isTrue);
      expect(b.deletedIds, ['old', 'gone']);
      expect(b.syncState, contains('deltatoken=D'));
    });

    test('состояние устарело — начать заново; нет доступа — ошибка; чужая ссылка — без токена', () async {
      var status = 410;
      final g = _Graph({'GET /mailFolders/f/messages/delta': (_) => _error(status, 'SyncStateNotFound')});
      const link = 'graph:https://graph.microsoft.com$_root/mailFolders/f/messages/delta?x=1';
      final r = await g.box.delta(folderId: 'f', state: link);
      expect(r.responseCode, 'ErrorInvalidSyncStateData');
      expect(EwsDeltaSyncResult.keepStateAfterError(r.responseCode, 1), isFalse);
      status = 403;
      await expectLater(g.box.delta(folderId: 'f', state: link), throwsA(isA<ExchangeException>()));
      final n = g.log.length;
      await g.box.delta(folderId: 'f', state: 'graph:https://evil.example/delta');
      expect(g.log.length, n);
    });
  });

  test('приглашение: время, место и вид', () async {
    final g = _Graph({
      'GET /mailFolders/f/messages': (_) => _json({'value': [_mail('inv', type: '#microsoft.graph.eventMessageRequest'), _mail('m')]}),
      'GET /messages/inv': (_) => _json({
            ..._mail('inv', type: '#microsoft.graph.eventMessageRequest'),
            'meetingMessageType': 'meetingRequest',
            'startDateTime': {'dateTime': '2027-01-10T07:00:00.0000000', 'timeZone': 'UTC'},
            'endDateTime': {'dateTime': '2027-01-10T08:00:00.0000000', 'timeZone': 'UTC'},
            'location': {'displayName': 'Переговорная'},
          }),
    });
    final list = await g.box.getEmails(folderId: 'f');
    final m = jsonDecode(list.first.meetingJson!) as Map;
    expect(m['class'], 'IPM.Schedule.Meeting.Request');
    expect(m['start'], '2027-01-10T07:00:00.000Z');
    expect(m['location'], 'Переговорная');
    expect(list.last.meetingJson, isNull);
  });

  test('вложение — по письму, где оно лежит сейчас', () async {
    final g = _Graph({
      'GET /messages/new-id/attachments/att-1/\$value': (_) => http.Response.bytes([1, 2, 3], 200),
    });
    expect(await g.box.getAttachment('old/id|att/1', emailId: 'new/id'), [1, 2, 3]);
    expect(await g.box.getAttachment('new/id|att/1'), [1, 2, 3]);
    // Вложение письма, загруженного ещё по EWS.
    expect(await g.box.getAttachment('att/1', emailId: 'new/id'), [1, 2, 3]);
  });

  group('отправка', () {
    test('черновик MIME от общего ящика, скрытая копия — свойством, затем отправка', () async {
      final g = _Graph({
        'POST /messages': (_) => _json({'id': 'IMM='}, 201),
        'PATCH /messages/IMM%3D': (_) => _json({'id': 'IMM='}),
        'POST /messages/IMM%3D/send': (_) => http.Response('', 202),
      });
      await _send(g, bcc: const [EmailAddress(email: 'secret@contoso.example')]);
      expect(g.calls, ['POST /messages', 'PATCH /messages/IMM%3D', 'POST /messages/IMM%3D/send']);
      final create = g.log.first;
      expect(create.headers['Content-Type'], startsWith('text/plain'));
      expect(create.headers['Prefer'], 'IdType="ImmutableId"');
      expect(_mime(create), contains('sklad@contoso.example'));
      expect(_mime(create), isNot(contains('secret@')));
      expect(jsonEncode(g.body('PATCH /messages/IMM%3D')), contains('secret@contoso.example'));
    });

    test('ответ потерялся, письмо ушло — второй отправки нет', () async {
      final g = _Graph({
        'POST /messages': (_) => _json({'id': 'D'}, 201),
        'POST /messages/D/send': (_) => _error(504, 'timeout'),
        'GET /messages/D': (_) => _json({'id': 'D', 'isDraft': false}),
      });
      await _send(g);
      expect(g.calls.where((c) => c.endsWith('/send')), hasLength(1));
    });

    test('обрыв, итог не выяснить — SendOutcomeUnknown, черновик не тронут', () async {
      final g = _Graph({
        'POST /messages': (_) => _json({'id': 'D'}, 201),
        'POST /messages/D/send': (_) => throw http.ClientException('reset'),
        'GET /messages/D': (_) => _json({'id': 'D', 'isDraft': true}),
      });
      await expectLater(_send(g), throwsA(isA<me.SendOutcomeUnknown>()));
      expect(g.calls.where((c) => c.endsWith('/send')), hasLength(1));
      expect(g.calls, isNot(contains('POST /messages/D/permanentDelete')));
    });

    test('нет права отправлять от имени ящика — понятная ошибка, черновик убран', () async {
      final g = _Graph({
        'POST /messages': (_) => _json({'id': 'D'}, 201),
        'POST /messages/D/send': (_) => _error(403, 'ErrorSendAsDenied'),
        'POST /messages/D/permanentDelete': (_) => http.Response('', 204),
      });
      await expectLater(
          _send(g), throwsA(isA<ExchangeException>().having((e) => e.messageKey, 'key', 'sharedSendDenied')));
      expect(g.calls.last, 'POST /messages/D/permanentDelete');
    });

    test('большой файл — частями, без токена в адресе загрузки', () async {
      final parts = <String>[];
      final g = _Graph({
        'POST /messages': (_) => _json({'id': 'D'}, 201),
        'POST /messages/D/attachments': (_) => _json({'id': 'a'}, 201),
        'POST /messages/D/attachments/createUploadSession': (_) =>
            _json({'uploadUrl': 'https://graph.microsoft.com/upload?t=1'}, 201),
        'PUT /upload': (r) {
          expect(r.headers.keys.map((k) => k.toLowerCase()), isNot(contains('authorization')));
          parts.add(r.headers['Content-Range']!);
          return _json({}, 200);
        },
        'POST /messages/D/send': (_) => http.Response('', 202),
      });
      final big = Uint8List(5 * 1024 * 1024);
      await _send(g, files: [
        (name: 'big.bin', contentType: null, bytes: big),
        (name: 'small.txt', contentType: 'text/plain', bytes: Uint8List(10)),
      ]);
      expect(parts, ['bytes 0-3276799/5242880', 'bytes 3276800-5242879/5242880']);
      expect(g.body('POST /messages/D/attachments')['name'], 'small.txt');
      expect(g.calls.last, 'POST /messages/D/send');
      expect(_mime(g.log.first), isNot(contains('big.bin')));
    });

    test('файл не загрузился — письмо не отправлено, черновик убран', () async {
      final g = _Graph({
        'POST /messages': (_) => _json({'id': 'D'}, 201),
        'POST /messages/D/attachments/createUploadSession': (_) => _error(400, 'bad'),
        'POST /messages/D/permanentDelete': (_) => http.Response('', 204),
      });
      await expectLater(
          _send(g, files: [(name: 'big.bin', contentType: null, bytes: Uint8List(5 * 1024 * 1024))]),
          throwsA(isA<ExchangeException>()));
      expect(g.calls.any((c) => c.endsWith('/send')), isFalse);
      expect(g.calls.last, 'POST /messages/D/permanentDelete');
    });

    test('ответ силами сервера: свой текст перед цитатой', () async {
      final g = _Graph({
        'POST /messages/o-1/createReplyAll': (_) => _json({
              'id': 'D',
              'body': {'contentType': 'html', 'content': '<html><body lang="ru"><p>Цитата</p></body></html>'},
            }, 201),
        'PATCH /messages/D': (_) => _json({}),
        'POST /messages/D/send': (_) => http.Response('', 202),
      });
      expect(await g.box.respondOnServer('o/1', reply: true, all: true, html: '<p>Да</p>'), isTrue);
      final body = g.body('PATCH /messages/D');
      expect((body['body'] as Map)['content'], '<html><body lang="ru"><p>Да</p><p>Цитата</p></body></html>');
      expect(body.containsKey('toRecipients'), isFalse);
    });
  });

  group('календарь', () {
    Map<String, dynamic> event() => {
          'id': 'e',
          'subject': 'Планёрка',
          'body': {'contentType': 'html', 'content': '<p>Вход по ссылке</p>'},
          'start': {'dateTime': '2027-01-10T07:00:00.0000000', 'timeZone': 'UTC'},
          'end': {'dateTime': '2027-01-10T08:00:00.0000000', 'timeZone': 'UTC'},
          'isAllDay': false,
          'location': {'displayName': 'Зал'},
          'attendees': [
            {
              'type': 'required',
              'status': {'response': 'accepted'},
              'emailAddress': {'address': 'anna@contoso.example', 'name': 'Анна'},
            },
          ],
          'showAs': 'busy',
          'importance': 'normal',
          'sensitivity': 'normal',
        };

    test('уходит только изменённое: описание со ссылкой и участники целы', () async {
      final g = _Graph({'GET /events/e': (_) => _json(event()), 'PATCH /events/e': (_) => _json({})});
      final e = GraphMailbox.eventOf(event(), 'shared_1')!;
      expect(e.description, 'Вход по ссылке');
      expect(e.attendees.single.response, 1);
      expect(await g.box.updateEvent('e', GraphMailbox.eventOf({...event(), 'subject': 'Планёрка 2'}, 'shared_1')!, keepCategories: true), isTrue);
      expect(g.body('PATCH /events/e'), {'subject': 'Планёрка 2'});
      // Время — вместе: начало, конец и «весь день».
      await g.box.updateEvent('e', e.copyWith(endTime: e.endTime.add(const Duration(hours: 1))), keepCategories: true);
      expect(g.body('PATCH /events/e').keys.toSet(), {'start', 'end', 'isAllDay'});
      // Ничего не изменили — серверу и участникам ничего не уходит.
      final n = g.log.length;
      expect(await g.box.updateEvent('e', e, keepCategories: true), isTrue);
      expect(g.calls.skip(n), ['GET /events/e']);
    });

    test('«весь день» — дата без сдвига; новая серия', () async {
      final day = GraphMailbox.eventOf({
        ...event(),
        'isAllDay': true,
        'start': {'dateTime': '2027-01-10T00:00:00.0000000', 'timeZone': 'UTC'},
        'end': {'dateTime': '2027-01-11T00:00:00.0000000', 'timeZone': 'UTC'},
      }, 'a')!;
      expect((day.startTime, day.endTime), (DateTime(2027, 1, 10), DateTime(2027, 1, 11)));
      final g = _Graph({'POST /calendar/events': (_) => _json({'id': 'n-1'}, 201)});
      final id = await g.box.createEvent(CalendarEventModel(
          id: '', accountId: 'a', title: 'Отчёт', startTime: DateTime.utc(2027, 1, 11, 9),
          endTime: DateTime.utc(2027, 1, 11, 10), recurrence: RecurrenceType.biweekly, createdAt: DateTime(2027)));
      expect(id, 'n/1');
      final r = g.body('POST /calendar/events')['recurrence'] as Map;
      expect(r['pattern'], {'type': 'weekly', 'interval': 2, 'daysOfWeek': ['monday'], 'firstDayOfWeek': 'monday'});
      expect(r['range'], {'type': 'noEnd', 'startDate': '2027-01-11'});
    });

    test('ответ на приглашение: через встречу письма, письмо уходит из «Входящих»', () async {
      final g = _Graph({
        'GET /messages/inv': (_) => _json({'id': 'inv', 'event': {'id': 'ev'}}),
        'POST /events/ev/accept': (_) => http.Response('', 202),
        'POST /messages/inv/move': (_) => _json({'id': 'x'}, 201),
      });
      expect(await g.box.respond('inv', response: 'accept', comment: 'Буду'), (ok: true, proposed: false));
      expect(g.body('POST /events/ev/accept'), {'sendResponse': true, 'comment': 'Буду'});
      expect(g.calls.last, 'POST /messages/inv/move');
    });

    test('организатор не принимает другое время — ответ без него', () async {
      var n = 0;
      final g = _Graph({
        'GET /messages/ev': (_) => _error(404, 'ErrorItemNotFound'),
        'POST /events/ev/decline': (_) => n++ == 0 ? _error(400, 'ErrorProposeNewTime') : http.Response('', 202),
      });
      final at = DateTime.utc(2027, 1, 12, 9);
      expect(
          await g.box.respond('ev', response: 'decline', proposedStart: at, proposedEnd: at.add(const Duration(hours: 1))),
          (ok: true, proposed: false));
    });
  });

  group('переключатель EWS / Graph', () {
    late SharedPreferences prefs;
    late SecureStorageService storage;
    final ews = <Uri>[];

    setUp(() async {
      ews.clear();
      FlutterSecureStorage.setMockInitialValues({
        'rt_me': 'refresh',
        'gat_me': 'tok',
        'gexp_me': DateTime.now().add(const Duration(hours: 1)).toIso8601String(),
      });
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      storage = SecureStorageService();
    });

    CloudEwsService service(_Graph g) =>
        CloudEwsService(secureStorage: storage, tokens: GraphTokens(storage, prefs, httpClient: g.client), prefs: prefs);

    /// Любой HTTP мимо поддельного Graph — запрос к EWS.
    Future<T> watched<T>(Future<T> Function() f) => http.runWithClient(
        f,
        () => MockClient((r) async {
              ews.add(r.url);
              return http.Response('', 500);
            }));

    test('I15: ни одна операция общего ящика не уходит в EWS', () async {
      await GraphBoxes.turnOn(prefs, _shared.id);
      final g = _Graph({
        'GET /mailFolders': (_) => _json({'value': <Object>[]}),
        'GET /mailFolders/inbox': (_) => _json({'id': 'i'}),
        'GET /mailFolders/f/messages/delta': (_) => _json({'value': <Object>[], '@odata.deltaLink': 'https://graph.microsoft.com/v1.0/d'}),
      });
      final s = service(g);
      final a = _shared;
      final e = CalendarEventModel(
          id: 'e', accountId: a.id, title: 't', startTime: DateTime.utc(2027), endTime: DateTime.utc(2027, 1, 2),
          createdAt: DateTime(2027));
      Future<void> quiet(Future<Object?> Function() f) async {
        try {
          await f();
        } catch (_) {
          // Ответ не важен: важно, куда ушёл запрос.
        }
      }

      await watched(() async {
        final d = await EwsDeltaSync(s).syncFolder(account: a, folderId: 'f');
        expect(d.includesLastItem, isTrue);
        for (final f in <Future<Object?> Function()>[
          () => s.getFolders(a),
          () => s.createFolder(a, 'x'),
          () => s.renameFolder(a, folderId: 'f', newName: 'y'),
          () => s.moveFolder(a, folderId: 'f'),
          () => s.deleteFolder(a, folderId: 'f'),
          () => s.getEmails(a, folderId: 'f'),
          () => s.getEmailDetail(a, emailId: 'm'),
          () => s.getMimeContent(a, 'm'),
          () => s.getAttachment(a, attachmentId: 'x', emailId: 'm'),
          () => s.itemIdsBefore(a, folderId: 'f', before: DateTime(2027)),
          () => s.searchEmails(a, query: 'x'),
          () => s.searchEmailsPage(a, query: 'x'),
          () async => s.markAsRead(a, emailId: 'm', isRead: true),
          () async => s.setImportance(a, emailId: 'm', importance: 'High'),
          () async => s.flagEmail(a, emailId: 'm', isFlagged: true),
          () => s.setCategories(a, itemId: 'm', categories: ['x']),
          () => s.moveEmail(a, emailId: 'm', targetFolderId: 'f'),
          () async => s.deleteEmail(a, emailId: 'm'),
          () => s.sendEmail(a, to: const [EmailAddress(email: 'x@contoso.example')], subject: 's', bodyHtml: 'b'),
          () async => s.sendReadReceipt(a, originalMessageId: '<1@x>', toEmail: 'x@contoso.example', subject: 's'),
          () => s.saveDraft(a, to: const [], subject: 's', bodyHtml: 'b'),
          () => s.replyOnServer(a, referenceItemId: 'm', bodyHtml: 'b'),
          () => s.forwardOnServer(a, referenceItemId: 'm', to: const [], bodyHtml: 'b'),
          () => s.respondToMeeting(a, itemId: 'm', response: 'accept'),
          () => s.getCalendarEvents(a, startDate: DateTime(2027), endDate: DateTime(2028)),
          () => s.createCalendarEvent(a, event: e),
          () => s.updateCalendarEvent(a, itemId: 'e', changeKey: 'k', event: e),
          () => s.deleteCalendarEvent(a, itemId: 'e', series: true),
          () => s.getRecurringMaster(a, 'e'),
          () => s.forwardCalendarItem(a, itemId: 'e', to: const []),
          () => s.getContacts(a),
          () => s.deleteContact(a, itemId: 'c'),
          () => s.getOofSettings(a),
          () => s.getInboxRules(a),
          () => s.getCategoryList(a),
          () => s.getOwaSignatureHtml(a),
          () => s.subscribeStreaming(a, const ['f']),
          () => s.getTasks(a),
          () => s.getNotes(a),
          // Забытая операция: остановлена, а не отправлена.
          () => s.rawSoapRequest(a, '<x/>'),
          () => s.streamNotifications(a, 'sub').toList(),
          () => s.resolveNames(a, query: 'x'),
          () => s.canOpenFolder(a, 'inbox'),
        ]) {
          await quiet(f);
        }
        await expectLater(s.rawSoapRequest(a, '<x/>'), throwsA(isA<ExchangeException>()));
      });
      expect(ews, isEmpty);
      expect(g.log, isNotEmpty);
    });

    test('ящик без признака — по EWS, как раньше; признак только у облачного общего', () async {
      final g = _Graph({});
      expect(GraphBoxes.isOn(prefs, _shared), isFalse);
      try {
        await service(g).getFolders(_shared);
      } catch (_) {}
      expect(g.log, isEmpty);
      await GraphBoxes.turnOn(prefs, _shared.id);
      expect(GraphBoxes.isOn(prefs, _shared), isTrue);
      expect(GraphBoxes.isOn(prefs, _shared.copyWith(exchangeAuthMethod: ExchangeAuthMethod.ntlm)), isFalse);
    });

    test('перевод: состояние папок от EWS забывается, чужое — нет', () async {
      await prefs.setString('ews_delta_shared_1_f', 'H4sI');
      await prefs.setBool('ews_prime_shared_1_f', true);
      await prefs.setString('ews_delta_shared_12_f', 'H4sI');
      await GraphBoxes.turnOn(prefs, 'shared_1');
      expect(prefs.getKeys(), {'ews_delta_shared_12_f', 'graph_box_shared_1'});
    });

    test('ящик, добавленный раньше, переходит сам — только с разрешением и ответом Graph', () async {
      var status = 403;
      final g = _Graph({
        'GET /mailFolders/inbox': (_) => status == 200 ? _json({'id': 'i'}) : _error(status, 'x'),
        'GET /calendar': (_) => _error(status, 'x'),
      });
      final tokens = GraphTokens(storage, prefs, httpClient: g.client);
      Future<bool> adopt() async {
        await GraphBoxes.adopt(prefs, () => tokens, _shared);
        return GraphBoxes.isOn(prefs, _shared);
      }

      expect(await adopt(), isFalse);
      expect(g.log, isEmpty, reason: 'без разрешения ничего не спрашиваем');
      await prefs.setString('graph_scopes_me', me.GraphEngine.sharedScopes.join(' '));
      expect(await adopt(), isFalse);
      status = 500;
      expect(await adopt(), isFalse);
      status = 200;
      expect(await adopt(), isTrue);
    });

    test('разрешение на общую почту — по ответу Microsoft', () async {
      String scope = 'Mail.ReadWrite User.Read';
      await storage.saveOAuthClient('me', 'exchange|client');
      final tokens = GraphTokens(storage, prefs);
      final parent = _shared.copyWith(id: 'me');
      Future<void> ask() => http.runWithClient(
          () => tokens.token(parent, force: true),
          () => MockClient((r) async => _json({'access_token': 'a', 'expires_in': 3600, 'scope': scope})));
      await ask();
      expect(tokens.sharedAllowed('me'), isFalse);
      scope = '$scope ${me.GraphEngine.sharedScopes.join(' ')}';
      await ask();
      expect(tokens.sharedAllowed('me'), isTrue);
      await tokens.reset('me');
      expect(tokens.sharedAllowed('me'), isFalse);
    });
  });

  test('обычный вход общую почту не просит', () {
    final c = DirectOAuthClient(
        provider: 'exchange', clientId: 'x', authorizeEndpoint: Uri(), tokenEndpoint: Uri(), scopes: const ['EAS'], consentScopes: const ['EAS', 'Mail.ReadWrite']);
    expect(me.GraphEngine.consentScopes.join(' '), isNot(contains('.Shared')));
    expect(c.withSharedMailboxes().consentScopes, ['EAS', 'Mail.ReadWrite', ...me.GraphEngine.sharedScopes]);
    expect(c.withSharedMailboxes().scopes, ['EAS']);
  });
}

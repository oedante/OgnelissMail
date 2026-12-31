// Microsoft Graph в движке (packages/mail_engine, GraphEngine, 1.8.11):
// разбор ответов, тело нового правила и запросы (сеть подменена).

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';

/// Движок с подменёнными часами: ожидания не настоящие, но [now] двигают.
class _Fake {
  DateTime now = DateTime.utc(2026, 12, 29, 10);
  final waits = <Duration>[];
  final calls = <String>[];
  late final GraphEngine graph;

  _Fake(FutureOr<http.Response> Function(http.Request req, int n) answer) {
    graph = GraphEngine(
      tokenSource: ({bool force = false}) async => 't',
      httpClient: MockClient((req) async {
        calls.add(req.method);
        return answer(req, calls.length);
      }),
      now: () => now,
      sleep: (d) async {
        waits.add(d);
        now = now.add(d);
      },
    );
  }

  int count(String method) => calls.where((m) => m == method).length;
}

http.Response _json(Object body, [int status = 200]) => http.Response.bytes(utf8.encode(jsonEncode(body)), status);

const _spec = GraphRuleSpec(
    name: 'Начальник',
    field: GraphRuleField.from,
    exact: true,
    value: 'boss@example.org',
    action: GraphRuleAction.move,
    arg: 'F1',
    sequence: 3);

/// Правило [_spec], каким его возвращает сервер: свой номер, имя у адреса,
/// выключенные поля.
Map<String, Object?> _created({String folder = 'F1'}) => {
      'id': 'r9',
      'displayName': 'Начальник',
      'sequence': 4,
      'isEnabled': true,
      'conditions': {
        'fromAddresses': [
          {
            'emailAddress': {'name': 'Начальник', 'address': 'Boss@example.org'}
          }
        ],
        'hasAttachments': false,
        'subjectContains': <String>[],
      },
      'actions': {'stopProcessingRules': false, 'moveToFolder': folder},
    };

void main() {
  group('разбор ответов', () {
    test('пользователь каталога', () {
      final u = GraphEngine.parseUser({
        'displayName': 'Смирнова Анна Петровна',
        'givenName': 'Анна',
        'surname': 'Смирнова',
        'mail': 'Anna.Smirnova@contoso.example',
        'jobTitle': 'Инженер',
        'department': 'Отдел эксплуатации',
        'companyName': 'Контосо',
        'officeLocation': 'к. 12',
        'businessPhones': ['', '+7 495 000-00-01'],
        'mobilePhone': '+7 900 000-00-02',
      })!;
      expect(u.email, 'anna.smirnova@contoso.example');
      expect(u.jobTitle, 'Инженер');
      expect(u.department, 'Отдел эксплуатации');
      expect(u.company, 'Контосо');
      expect(u.office, 'к. 12');
      expect(u.businessPhone, '+7 495 000-00-01');
      expect(u.mobilePhone, '+7 900 000-00-02');
      expect(u.hasPosition, isTrue);
      expect(GraphEngine.parseUser({'displayName': 'Без адреса'}), isNull);
      // Без mail — адрес входа.
      expect(GraphEngine.parseUser({'userPrincipalName': 'Ivan@contoso.example'})!.email, 'ivan@contoso.example');
    });

    test('люди: нужный адрес, сотрудник организации — раньше личного контакта', () {
      final p = GraphEngine.pickPerson([
        {
          'displayName': 'Анна (личный контакт)',
          'scoredEmailAddresses': [
            {'address': 'anna@contoso.example'}
          ],
          'personType': {'class': 'Person', 'subclass': 'PersonalContact'},
        },
        {
          'displayName': 'Смирнова Анна',
          'jobTitle': 'Инженер',
          'department': 'Эксплуатация',
          'scoredEmailAddresses': [
            {'address': 'Anna@contoso.example'}
          ],
          'phones': [
            {'type': 'business', 'number': '101'},
            {'type': 'mobile', 'number': '+7 900'}
          ],
          'personType': {'class': 'Person', 'subclass': 'OrganizationUser'},
        },
        {
          'displayName': 'Другой',
          'scoredEmailAddresses': [
            {'address': 'other@contoso.example'}
          ],
        },
      ], 'anna@contoso.example')!;
      expect(p.displayName, 'Смирнова Анна');
      expect(p.department, 'Эксплуатация');
      expect(p.businessPhone, '101');
      expect(p.mobilePhone, '+7 900');
      expect(GraphEngine.pickPerson(const [], 'x@y.z'), isNull);
    });

    test('слияние карточек: пустые поля — из второй, имя — полнее', () {
      const a = GraphUser(email: 'a@x.y', displayName: 'Анна', jobTitle: 'Инженер');
      const b = GraphUser(email: 'a@x.y', displayName: 'Смирнова Анна', department: 'Эксплуатация', jobTitle: 'Другая');
      final m = a.mergedWith(b);
      expect(m.displayName, 'Смирнова Анна');
      expect(m.jobTitle, 'Инженер');
      expect(m.department, 'Эксплуатация');
      expect(m.withManager('Петров').manager, 'Петров');
    });

    test('MailTips: автоответ без разметки, переполненный ящик, рассылка', () {
      final tips = GraphEngine.parseMailTips({
        'value': [
          {
            'emailAddress': {'address': 'Anna@contoso.example', 'name': 'Анна'},
            'automaticReplies': {
              'message': '<html><body><p>В отпуске до 10&nbsp;ноября</p></body></html>',
              'scheduledStartTime': {'dateTime': '2026-11-01T00:00:00.0000000', 'timeZone': 'UTC'},
              'scheduledEndTime': {'dateTime': '2026-11-10T06:00:00.0000000', 'timeZone': 'UTC'},
            },
            'mailboxFull': false,
          },
          {
            'emailAddress': {'address': 'all@contoso.example'},
            'automaticReplies': {'message': ''},
            'totalMemberCount': 120,
            'externalMemberCount': 3,
          },
          {
            'emailAddress': {'address': 'full@contoso.example'},
            'mailboxFull': true,
          },
        ]
      });
      expect(tips.length, 3);
      expect(tips[0].email, 'anna@contoso.example');
      expect(tips[0].name, 'Анна');
      expect(tips[0].autoReply, 'В отпуске до 10 ноября');
      expect(tips[0].autoReplyUntil, DateTime.utc(2026, 11, 10, 6));
      expect(tips[1].autoReply, isNull);
      expect(tips[1].autoReplyUntil, isNull);
      expect(tips[1].totalMembers, 120);
      expect(tips[1].externalMembers, 3);
      expect(tips[2].mailboxFull, isTrue);
      expect(GraphEngine.parseMailTips(null), isEmpty);
    });

    test('время Graph: только UTC, иначе null', () {
      expect(GraphEngine.utcTime({'dateTime': '2026-12-20T00:00:00.0000000', 'timeZone': 'UTC'}), DateTime.utc(2026, 12, 20));
      expect(GraphEngine.utcTime({'dateTime': '2026-12-20T00:00:00'}), DateTime.utc(2026, 12, 20));
      expect(GraphEngine.utcTime({'dateTime': '2026-12-20T00:00:00', 'timeZone': 'Russian Standard Time'}), isNull);
      expect(GraphEngine.utcTime(null), isNull);
      expect(GraphEngine.utcTime({'timeZone': 'UTC'}), isNull);
    });

    test('переговорные и категории', () {
      final rooms = GraphEngine.parsePlaces([
        {'displayName': 'Переговорная 3.1', 'emailAddress': 'room31@contoso.example'},
        {'displayName': 'Без адреса'},
      ]);
      expect(rooms.single.email, 'room31@contoso.example');
      expect(rooms.single.name, 'Переговорная 3.1');
      final cats = GraphEngine.parseCategories([
        {'displayName': 'Красная', 'color': 'preset0'},
        {'displayName': 'Синяя', 'color': 'preset7'},
        {'displayName': 'Без цвета', 'color': 'none'},
      ]);
      expect(cats.map((c) => c.color).toList(), [0, 7, -1]);
    });

    test('правила: действия, только чтение, порядок', () {
      final rules = GraphEngine.parseRules([
        {
          'id': 'r2',
          'displayName': 'Рассылки',
          'sequence': 2,
          'isEnabled': false,
          'actions': {'moveToFolder': 'AAMk…', 'stopProcessingRules': true, 'markAsRead': false},
        },
        {
          'id': 'r1',
          'displayName': 'Начальник',
          'sequence': 1,
          'isEnabled': true,
          'isReadOnly': true,
          'hasError': true,
          'actions': {
            'forwardTo': [
              {
                'emailAddress': {'address': 'x@y.z'}
              }
            ],
            'assignCategories': <String>[],
          },
        },
        {'displayName': 'без id'},
      ]);
      expect(rules.map((r) => r.id).toList(), ['r1', 'r2']);
      expect(rules[0].readOnly, isTrue);
      expect(rules[0].hasError, isTrue);
      expect(rules[0].actions, {'forward'});
      expect(rules[1].enabled, isFalse);
      expect(rules[1].actions, {'move', 'stop'});
    });

    test('письма для восстановления', () {
      final items = GraphEngine.parseMessages([
        {
          'id': 'm1',
          'subject': 'Смета',
          'from': {
            'emailAddress': {'name': 'Анна', 'address': 'anna@x.y'}
          },
          'receivedDateTime': '2026-10-20T07:30:00Z',
        },
        {
          'id': 'm2',
          'from': {
            'emailAddress': {'address': 'robot@x.y'}
          },
        },
        {'subject': 'без id'},
      ]);
      expect(items.map((m) => m.id).toList(), ['m1', 'm2']);
      expect(items[0].from, 'Анна');
      expect(items[0].received!.toUtc(), DateTime.utc(2026, 10, 20, 7, 30));
      expect(items[1].from, 'robot@x.y');
      expect(items[1].received, isNull);
    });

    test('ошибка Graph: код и текст', () {
      final e = GraphEngine.parseError('{"error":{"code":"ErrorAccessDenied","message":"Access is denied."}}');
      expect(e.code, 'ErrorAccessDenied');
      expect(e.message, 'Access is denied.');
      expect(GraphEngine.parseError('<html>').code, '');
    });
  });

  group('новое правило', () {
    test('условие и действие → messageRule', () {
      final b = const GraphRuleSpec(
              name: '',
              field: GraphRuleField.from,
              exact: true,
              value: 'boss@x.y',
              action: GraphRuleAction.forward,
              arg: 'me@home.example',
              sequence: 3)
          .toJson();
      expect(b['displayName'], 'boss@x.y');
      expect(b['sequence'], 3);
      expect(jsonEncode(b['conditions']), '{"fromAddresses":[{"emailAddress":{"address":"boss@x.y"}}]}');
      expect(jsonEncode(b['actions']), '{"forwardTo":[{"emailAddress":{"address":"me@home.example"}}]}');

      final d = const GraphRuleSpec(
              name: 'Спам', field: GraphRuleField.subject, value: 'акция', action: GraphRuleAction.delete, sequence: 0)
          .toJson();
      expect(d['sequence'], 1);
      expect(jsonEncode(d['conditions']), '{"subjectContains":["акция"]}');
      expect(jsonEncode(d['actions']), '{"delete":true,"stopProcessingRules":true}');

      final m = const GraphRuleSpec(
              name: 'В папку',
              field: GraphRuleField.to,
              value: 'team',
              action: GraphRuleAction.move,
              arg: 'F1',
              stop: true,
              sequence: 2)
          .toJson();
      expect(jsonEncode(m['conditions']), '{"recipientContains":["team"]}');
      expect(jsonEncode(m['actions']), '{"moveToFolder":"F1","stopProcessingRules":true}');

      // «Точно» у темы не бывает — «содержит».
      final r = const GraphRuleSpec(
              name: 'x', field: GraphRuleField.any, exact: true, value: 'счёт', action: GraphRuleAction.markRead)
          .toJson();
      expect(jsonEncode(r['conditions']), '{"bodyOrSubjectContains":["счёт"]}');
      expect(jsonEncode(r['actions']), '{"markAsRead":true}');
    });
  });

  group('запросы', () {
    test('цвет категории в Outlook: есть — PATCH цвета, нет — POST с цветом (2.7.5)', () async {
      final calls = <String>[];
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => 'graph-token',
        httpClient: MockClient((req) async {
          calls.add('${req.method} ${req.url.path} ${utf8.decode(req.bodyBytes)}');
          const json = {'content-type': 'application/json; charset=utf-8'};
          if (req.method == 'GET') {
            return http.Response.bytes(
                utf8.encode(jsonEncode({
                  'value': [
                    {'id': 'c-1', 'displayName': 'Проекты', 'color': 'preset4'},
                  ]
                })),
                200,
                headers: json);
          }
          return http.Response.bytes(utf8.encode(jsonEncode({'id': 'c-2'})), req.method == 'POST' ? 201 : 200,
              headers: json);
        }),
      );
      await g.setMasterCategoryColor('проекты', 7);
      expect(calls.last, contains('PATCH /v1.0/me/outlook/masterCategories/c-1'));
      expect(calls.last, contains('"color":"preset7"'));
      await g.setMasterCategoryColor('Отпуск', 0);
      expect(calls.last, contains('POST /v1.0/me/outlook/masterCategories'));
      expect(calls.last, contains('"displayName":"Отпуск"'));
      expect(calls.last, contains('"color":"preset0"'));
    });

    test('токен, все страницы списка', () async {
      final seen = <String>[];
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => 'graph-token',
        httpClient: MockClient((req) async {
          seen.add(req.url.toString());
          expect(req.headers['Authorization'], 'Bearer graph-token');
          if (req.url.queryParameters.containsKey(r'$skiptoken')) {
            return http.Response(
                jsonEncode({
                  'value': [
                    {'id': 'r2', 'sequence': 2}
                  ]
                }),
                200);
          }
          return http.Response(
              jsonEncode({
                'value': [
                  {'id': 'r1', 'sequence': 1}
                ],
                '@odata.nextLink': '${GraphEngine.base}/me/mailFolders/inbox/messageRules?\$skiptoken=2',
              }),
              200);
        }),
      );
      final rules = await g.rules();
      expect(rules.map((r) => r.id).toList(), ['r1', 'r2']);
      expect(seen.length, 2);
      expect(seen.last, contains(r'$skiptoken=2'));
    });

    test('401 — новый токен (force) и повтор', () async {
      final asked = <bool>[];
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async {
          asked.add(force);
          return force ? 'new' : 'old';
        },
        httpClient: MockClient((req) async => req.headers['Authorization'] == 'Bearer new'
            ? http.Response.bytes(utf8.encode(jsonEncode({'mail': 'me@contoso.example', 'displayName': 'Я'})), 200)
            : http.Response('', 401)),
      );
      final me = await g.me();
      expect(me!.email, 'me@contoso.example');
      expect(asked, [false, true]);
    });

    test('ошибка — GraphException; 404 у фото — «нет фото»', () async {
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => 't',
        httpClient: MockClient((req) async {
          if (req.url.path.endsWith(r'$value')) return http.Response('', 404);
          return http.Response(jsonEncode({'error': {'code': 'ErrorAccessDenied', 'message': 'Access is denied.'}}), 403);
        }),
      );
      expect(await g.photo('anna@contoso.example'), isNull);
      await expectLater(
        g.roomLists(),
        throwsA(isA<GraphException>()
            .having((e) => e.status, 'status', 403)
            .having((e) => e.code, 'code', 'ErrorAccessDenied')
            .having((e) => e.forbidden, 'forbidden', isTrue)),
      );
    });

    test('429 с Retry-After — одна повторная попытка (1.8.13)', () async {
      var calls = 0;
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => 't',
        httpClient: MockClient((req) async {
          calls++;
          if (calls == 1) return http.Response('', 429, headers: {'retry-after': '0'});
          return http.Response.bytes(utf8.encode(jsonEncode({'mail': 'me@contoso.example'})), 200);
        }),
      );
      expect((await g.me())!.email, 'me@contoso.example');
      expect(calls, 2);
    });

    test('нет токена — запрос не уходит', () async {
      var calls = 0;
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => null,
        httpClient: MockClient((req) async {
          calls++;
          return http.Response('{}', 200);
        }),
      );
      await expectLater(g.me(), throwsA(isA<GraphException>().having((e) => e.status, 'status', 0)));
      expect(calls, 0);
    });

    test('правило: включить — только isEnabled; восстановить — во «Входящие»', () async {
      final sent = <String>[];
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => 't',
        httpClient: MockClient((req) async {
          sent.add('${req.method} ${req.url.path} ${req.body}');
          if (req.url.path.endsWith('/m2/move')) return http.Response('', 500);
          return http.Response('{}', 200);
        }),
      );
      await g.setRuleEnabled('r/1', false);
      expect(sent.single, 'PATCH /v1.0/me/mailFolders/inbox/messageRules/r%2F1 {"isEnabled":false}');
      sent.clear();
      expect(await g.restoreToInbox(['m1', 'm2']), 1);
      expect(sent.first, 'POST /v1.0/me/messages/m1/move {"destinationId":"inbox"}');
    });
  });

  group('повторы', () {
    final throttled = isA<GraphException>().having((e) => e.status, 'status', 429);

    test('чтение после 503 и 504 — одна повторная попытка через 2 с', () async {
      for (final status in [503, 504]) {
        final f = _Fake((req, n) => n == 1 ? http.Response('', status) : _json({'mail': 'me@example.org'}));
        expect((await f.graph.me())!.email, 'me@example.org');
        expect(f.waits, [const Duration(seconds: 2)]);
      }
      // Подсказки MailTips — POST, но ничего не меняют.
      final tips = _Fake((req, n) => n == 1 ? http.Response('', 503) : _json({'value': <Object>[]}));
      expect(await tips.graph.mailTips(['a@example.org']), isEmpty);
      expect(tips.calls, ['POST', 'POST']);
    });

    test('запись после 429 — повтор по истечении Retry-After: запрос не выполнялся', () async {
      final f = _Fake((req, n) => n == 1 ? http.Response('', 429, headers: {'retry-after': '7'}) : _json({}, 201));
      await f.graph.createRule(_spec);
      expect(f.calls, ['POST', 'POST']);
      expect(f.waits, [const Duration(seconds: 7)]);
    });

    test('создание правила, 504: правило уже на сервере — создано, второго POST нет', () async {
      final f = _Fake((req, n) => req.method == 'POST' ? http.Response('', 504) : _json({'value': [_created()]}));
      await f.graph.createRule(_spec);
      expect(f.calls, ['POST', 'GET']);
    });

    test('создание правила, 504: появилось не сразу — вторая сверка', () async {
      final f = _Fake((req, n) => req.method == 'POST'
          ? http.Response('', 504)
          : _json({
              'value': [if (n > 2) _created()]
            }));
      await f.graph.createRule(_spec);
      expect(f.calls, ['POST', 'GET', 'GET']);
    });

    test('создание правила, 504: на сервере только похожее — ошибка, второго POST нет', () async {
      final f =
          _Fake((req, n) => req.method == 'POST' ? http.Response('', 504) : _json({'value': [_created(folder: 'F2')]}));
      await expectLater(
          f.graph.createRule(_spec), throwsA(isA<GraphException>().having((e) => e.status, 'status', 504)));
      expect(f.count('POST'), 1);
    });

    test('создание правила: обрыв связи — та же сверка; сверить не удалось — исходная ошибка', () async {
      final ok = _Fake((req, n) =>
          req.method == 'POST' ? throw http.ClientException('обрыв') : _json({'value': [_created()]}));
      await ok.graph.createRule(_spec);
      expect(ok.calls, ['POST', 'GET']);

      final off = _Fake((req, n) => throw http.ClientException(req.method));
      await expectLater(off.graph.createRule(_spec),
          throwsA(isA<http.ClientException>().having((e) => e.message, 'message', 'POST')));
      expect(off.calls, ['POST', 'GET']);
    });

    test('отказ сервера (400) — сразу ошибка, без сверки', () async {
      final f = _Fake((req, n) => http.Response('', 400));
      await expectLater(f.graph.createRule(_spec), throwsA(isA<GraphException>()));
      expect(f.calls, ['POST']);
      expect(f.waits, isEmpty);
    });

    test('включить и удалить правило, 504: сверка вместо повтора', () async {
      Map<String, Object> rule({required bool on}) => {'id': 'r1', 'isEnabled': on};
      final on = _Fake((req, n) => req.method == 'PATCH' ? http.Response('', 504) : _json({'value': [rule(on: true)]}));
      await on.graph.setRuleEnabled('r1', true);
      expect(on.count('PATCH'), 1);
      await expectLater(on.graph.setRuleEnabled('r1', false), throwsA(isA<GraphException>()));
      expect(on.count('PATCH'), 2);

      final gone = _Fake((req, n) => req.method == 'DELETE' ? http.Response('', 504) : _json({'value': <Object>[]}));
      await gone.graph.deleteRule('r1');
      expect(gone.count('DELETE'), 1);
      final left = _Fake((req, n) => req.method == 'DELETE' ? http.Response('', 504) : _json({'value': [rule(on: true)]}));
      await expectLater(left.graph.deleteRule('r1'), throwsA(isA<GraphException>()));
      expect(left.count('DELETE'), 1);
    });

    test('новая категория, 504: уже в списке — готово, второго POST нет', () async {
      final f = _Fake((req, n) => req.method == 'POST'
          ? http.Response('', 504)
          : _json({
              'value': [
                if (n > 1) {'id': 'c1', 'displayName': 'Отпуск', 'color': 'preset3'}
              ]
            }));
      await f.graph.setMasterCategoryColor('Отпуск', 3);
      expect(f.calls, ['GET', 'POST', 'GET']);
    });

    test('Retry-After больше предела: не ждать и не повторять, срок — в ошибке', () async {
      final f = _Fake(
          (req, n) => n == 1 ? http.Response('', 429, headers: {'retry-after': '120'}) : _json({'mail': 'me@example.org'}));
      final at = f.now.add(const Duration(seconds: 120));
      await expectLater(f.graph.me(), throwsA(throttled.having((e) => e.retryAt, 'retryAt', at)));
      expect(f.waits, isEmpty);
      // До срока новые запросы не уходят.
      f.now = f.now.add(const Duration(seconds: 60));
      await expectLater(f.graph.createRule(_spec), throwsA(throttled.having((e) => e.retryAt, 'retryAt', at)));
      expect(f.calls.length, 1);
      // Осталось немного — запрос дожидается срока.
      f.now = f.now.add(const Duration(seconds: 50));
      expect((await f.graph.me())!.email, 'me@example.org');
      expect(f.waits, [const Duration(seconds: 10)]);
      expect(f.now, at);
    });

    test('снова 429 после повтора — ошибка с новым сроком', () async {
      final f = _Fake((req, n) => http.Response('', 429, headers: {'retry-after': '20'}));
      final start = f.now;
      await expectLater(f.graph.me(),
          throwsA(throttled.having((e) => e.retryAt, 'retryAt', start.add(const Duration(seconds: 40)))));
      expect(f.calls.length, 2);
    });

    test('Retry-After: секунды, дата HTTP, прошедшая дата, непонятное', () async {
      final now = DateTime.utc(2026, 12, 29, 10);
      expect(GraphEngine.retryAfter('120', now: now), const Duration(seconds: 120));
      expect(GraphEngine.retryAfter('Tue, 29 Dec 2026 10:01:30 GMT', now: now), const Duration(seconds: 90));
      expect(GraphEngine.retryAfter('Tue, 29 Dec 2026 09:00:00 GMT', now: now), Duration.zero);
      expect(GraphEngine.retryAfter('скоро', now: now), isNull);
      expect(GraphEngine.retryAfter(null, now: now), isNull);

      // Дата отсчитывается от часов сервера: часы телефона отстают на час.
      final f = _Fake((req, n) => n == 1
          ? http.Response('', 503, headers: {
              'date': 'Tue, 29 Dec 2026 11:00:00 GMT',
              'retry-after': 'Tue, 29 Dec 2026 11:00:15 GMT',
            })
          : _json({'mail': 'me@example.org'}));
      await f.graph.me();
      expect(f.waits, [const Duration(seconds: 15)]);
    });

    testWidgets('тело ответа остановилось — тайм-аут, а не вечное ожидание', (tester) async {
      final body = StreamController<List<int>>();
      addTearDown(body.close);
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => 't',
        httpClient: MockClient.streaming((req, _) async => http.StreamedResponse(body.stream, 200)),
      );
      Object? err;
      unawaited(g.me().then<void>((_) {}, onError: (Object e) => err = e));
      await tester.pump(GraphEngine.bodyTimeout + const Duration(seconds: 1));
      expect(err, isA<TimeoutException>());
    });
  });

  group('страницы списка', () {
    http.Response page(http.Request req, int last) {
      final n = int.parse(req.url.queryParameters['p'] ?? '1');
      return _json({
        'value': [
          {'id': 'r$n', 'sequence': n}
        ],
        if (n < last) '@odata.nextLink': '${GraphEngine.base}${req.url.path.substring('/v1.0'.length)}?p=${n + 1}',
      });
    }

    test('правила читаются до конца; бесконечный список — ошибка, а не часть', () async {
      final f = _Fake((req, n) => page(req, 8));
      expect((await f.graph.rules()).length, 8);
      final endless = _Fake((req, n) => page(req, 1 << 30));
      await expectLater(
          endless.graph.rules(), throwsA(isA<GraphException>().having((e) => e.code, 'code', 'incompleteList')));
      expect(endless.calls.length, GraphEngine.allPages);
    });

    test('страниц больше предела — признак в результате и журнал', () async {
      final log = DebugLog(echo: false);
      final g = GraphEngine(
        tokenSource: ({bool force = false}) async => 't',
        httpClient: MockClient((req) async => page(req, 8)),
        logger: log,
      );
      final part = await g.list_('/places');
      expect(part.items.length, 5);
      expect(part.complete, isFalse);
      expect(log.entries.where((e) => e.message.contains('неполный')).length, 1);
      expect((await g.list_('/places', maxPages: 8)).complete, isTrue);
    });

    test('nextLink — только на тот же сервер и путь', () {
      const ok = 'https://graph.microsoft.com/v1.0/me/messages?p=2';
      expect(GraphEngine.nextPage(ok).toString(), ok);
      expect(GraphEngine.nextPage('https://GRAPH.microsoft.com:443/v1.0/me?p=2'), isNotNull);
      for (final bad in [
        'http://graph.microsoft.com/v1.0/me',
        'https://graph.microsoft.com:8443/v1.0/me',
        'https://graph.microsoft.com.example.org/v1.0/me',
        'https://graph.microsoft.com@example.org/v1.0/me',
        'https://user@graph.microsoft.com/v1.0/me',
        'https://graph.microsoft.com/v1.0x/me',
        'https://graph.microsoft.com/v1.0/../beta/me',
        '/v1.0/me',
        '',
        5,
      ]) {
        expect(GraphEngine.nextPage(bad), isNull, reason: '$bad');
      }
    });

    test('nextLink на чужой адрес — запрос не уходит, правила — ошибка', () async {
      final f = _Fake((req, n) => _json({
            'value': [
              {'id': 'r1'}
            ],
            '@odata.nextLink': 'https://example.org/v1.0/me',
          }));
      await expectLater(f.graph.rules(), throwsA(isA<GraphException>()));
      expect(f.calls.length, 1);
    });
  });
}

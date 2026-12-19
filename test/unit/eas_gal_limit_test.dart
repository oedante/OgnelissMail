// Адресная книга Exchange (1.10.3, журнал владельца 02.11.2026): встреча со
// 120 участниками — 120 запросов Search разом, шлюз перед Exchange ответил
// 502 на все. Теперь не больше трёх запросов сразу; после 502–504 или
// обрыва — пауза 5 минут без запросов.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';

const _email = 'user@example.com';
const _server = 'mail.example.com';
const _device = 'TESTDEVICE0001';

AccountConfig _cfg() => const AccountConfig(
      email: _email,
      password: 'secret',
      exchangeServer: _server,
      deviceId: _device,
      forceTransport: MailTransportKind.eas,
    );

String _session() => jsonEncode({
      'v': 1,
      'server': _server,
      'device': _device,
      'url': 'https://$_server/Microsoft-Server-ActiveSync',
      'host': _server,
      'proto': '16.1',
      'b64': false,
      'versions': ['14.1', '16.0', '16.1'],
      'cmds': ['Sync', 'FolderSync', 'Ping', 'Search'],
      'key': '1234567890',
      'at': DateTime.now().millisecondsSinceEpoch,
    });

http.Response _empty() {
  final root = WbxmlElement(name: 'Search', namespace: 'Search');
  root.addChild('Status', namespace: 'Search', text: '1');
  final store = root.addChild('Response', namespace: 'Search').addChild('Store', namespace: 'Search');
  store.addChild('Status', namespace: 'Search', text: '1');
  return http.Response.bytes(WbxmlEncoder().encode(WbxmlDocument(root: root)), 200,
      headers: {'content-type': 'application/vnd.ms-sync.wbxml'});
}

http.Response _one(String email) {
  final root = WbxmlElement(name: 'Search', namespace: 'Search');
  root.addChild('Status', namespace: 'Search', text: '1');
  final store = root.addChild('Response', namespace: 'Search').addChild('Store', namespace: 'Search');
  store.addChild('Status', namespace: 'Search', text: '1');
  final props = store.addChild('Result', namespace: 'Search').addChild('Properties', namespace: 'Search');
  props.addChild('EmailAddress', namespace: 'GAL', text: email);
  props.addChild('DisplayName', namespace: 'GAL', text: 'Иванов Иван Иванович');
  return http.Response.bytes(WbxmlEncoder().encode(WbxmlDocument(root: root)), 200,
      headers: {'content-type': 'application/vnd.ms-sync.wbxml'});
}

void main() {
  tearDown(() => EasEngine.loadSession = null);

  Future<EasEngine> engine(MockClient c) async {
    EasEngine.loadSession = (_) => _session();
    final eng = EasEngine(httpClient: c);
    expect((await eng.connect(_cfg())).success, isTrue);
    return eng;
  }

  test('не больше трёх запросов к адресной книге одновременно', () async {
    var active = 0, peak = 0, total = 0;
    final eng = await engine(MockClient((req) async {
      total++;
      active++;
      if (active > peak) peak = active;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      active--;
      return _empty();
    }));
    await Future.wait([for (var i = 0; i < 12; i++) eng.searchGal('person$i@example.com')]);
    expect(total, 12);
    expect(peak, lessThanOrEqualTo(3));
  });

  test('502 от шлюза — пауза: дальше без запросов к серверу', () async {
    var total = 0;
    final eng = await engine(MockClient((req) async {
      total++;
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return http.Response('Bad Gateway', 502);
    }));
    final results = await Future.wait([for (var i = 0; i < 20; i++) eng.searchGal('person$i@example.com')]);
    expect(results.every((r) => r.isEmpty), isTrue);
    expect(eng.galPaused, isTrue);
    expect(total, lessThanOrEqualTo(6), reason: 'после первого 502 очередь не ходит на сервер');
    final before = total;
    expect(await eng.searchGal('later@example.com'), isEmpty);
    expect(total, before);
  });

  // Журнал владельца 17.12.2026: один и тот же коллега искался до 15 раз за
  // день, по 3–5 раз за секунду (ФИО участников встречи, сверка коллег,
  // фото). Точный адрес — один запрос на полчаса; ответ с фото годится и
  // запросу без фото, наоборот — нет.
  test('точный адрес: повторы и одновременные запросы — один запрос к серверу', () async {
    var total = 0;
    final eng = await engine(MockClient((req) async {
      total++;
      await Future<void>.delayed(const Duration(milliseconds: 20));
      return _one('ivanov@example.com');
    }));
    final first = await Future.wait([for (var i = 0; i < 5; i++) eng.searchGal('Ivanov@example.com', maxResults: 5)]);
    expect(first.every((r) => r.length == 1 && r.first.displayName == 'Иванов Иван Иванович'), isTrue);
    expect(total, 1, reason: 'одновременные — одним запросом');
    expect(await eng.searchGal('ivanov@example.com', maxResults: 3), hasLength(1));
    expect(total, 1, reason: 'повтор — из памяти');
    expect(await eng.searchGal('ivanov@example.com', maxResults: 5, withPictures: true), hasLength(1));
    expect(total, 2, reason: 'нужно фото — ответа без фото мало');
    expect(await eng.searchGal('ivanov@example.com', maxResults: 5), hasLength(1));
    expect(total, 2, reason: 'ответ с фото годится и без фото');
    expect(await eng.searchGal('ivanov@example.com', maxResults: 10, withPictures: true), hasLength(1));
    expect(total, 3, reason: 'просили больше результатов — новый запрос');
    // Поиск по части имени (не адрес) не запоминается.
    await eng.searchGal('Иван');
    await eng.searchGal('Иван');
    expect(total, 5);
  });

  test('сбой сервера не запоминается: следующий запрос того же адреса — к серверу', () async {
    var total = 0;
    final eng = await engine(MockClient((req) async {
      total++;
      return total == 1 ? http.Response('Internal Server Error', 500) : _one('petrov@example.com');
    }));
    expect(await eng.searchGal('petrov@example.com'), isEmpty);
    expect(eng.galPaused, isFalse);
    expect(await eng.searchGal('petrov@example.com'), hasLength(1));
    expect(total, 2);
  });

  // Журнал владельца 22.11.2026: сервер недоступен, на каждую букву в «Кому»
  // уходил ResolveRecipients и ждал соединения 20 с — подсказки висели.
  test('сервер недоступен — разрешение имён тоже молчит', () async {
    var total = 0;
    final eng = await engine(MockClient((req) async {
      total++;
      throw http.ClientException('SocketTimeoutException: failed to connect');
    }));
    expect(await eng.resolveRecipients('Сит'), isEmpty);
    expect(eng.galPaused, isTrue);
    final before = total;
    expect(await eng.resolveRecipients('Ситн'), isEmpty);
    expect(await eng.searchGal('Ситни'), isEmpty);
    expect(total, before, reason: 'пока пауза — к серверу не ходим');
  });
}

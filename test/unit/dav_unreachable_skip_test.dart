// Журнал владельца 05.12.2026: www.googleapis.com временами не отвечал на
// запросы CardDAV по 25 с. Тогда синхронизация Gmail ждала второй таймаут
// (список карточек) или выгружала всю книгу, хотя ничего не менялось, — и
// шла 50–120 с каждые 15 минут. Теперь: сервер не ответил на запрос метки, а
// контакты (события) в телефоне есть — выгрузка до следующей проверки.
// Данные вымышленные.
import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _account(String id) => AccountModel(
      id: id,
      type: AccountType.google,
      email: 'me@gmail.example',
      displayName: 'Я',
      username: 'me@gmail.example',
      createdAt: DateTime(2026),
    );

/// Сервер, который не отвечает: каждый запрос — истёкшее время. Возвращает
/// запросы (метод и Depth).
Future<(T, List<String>)> _silent<T>(Future<T> Function() run) async {
  final seen = <String>[];
  final client = MockClient((r) async {
    seen.add('${r.method} ${r.headers['Depth'] ?? '-'}');
    throw TimeoutException('нет ответа');
  });
  final out = await http.runWithClient(run, () => client);
  return (out, seen);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() async {
    await AppDatabase.current?.close();
    AppDatabase.current = null;
  });

  test('контакты в телефоне есть — после молчания на метку списка карточек не ждём', () async {
    final (r, seen) = await _silent(
        () => DavPimService().fetchContactsResult(_account('a1'), 'Bearer x', allowSkip: true));
    expect(r.unchanged, isTrue, reason: 'локальные контакты остаются');
    expect(r.ok, isFalse);
    // Один вопрос без ответа, а не четыре подряд по 25 с (журнал 01.01.2027).
    expect(seen, hasLength(1));
  });

  test('контактов в телефоне нет — пробуем выгрузить, как раньше', () async {
    final (r, seen) = await _silent(
        () => DavPimService().fetchContactsResult(_account('a2'), 'Bearer x'));
    expect(r.unchanged, isFalse);
    expect(seen, hasLength(3), reason: 'адрес книги известен заранее: метка и список карточек');
  });

  test('календарь: события в телефоне есть — выгрузка отложена', () async {
    final (r, seen) = await _silent(
        () => DavPimService().fetchEventsResult(_account('a3'), 'Bearer x', allowSkip: true));
    expect(r.events, isEmpty);
    expect(r.ok, isFalse);
    expect(seen, hasLength(1));
  });

  test('адрес книги неизвестен, а сервер молчит — в корень сайта не ходим', () async {
    final account = _account('a4').copyWith(type: AccountType.imap, email: 'me@icloud.com', username: 'me@icloud.com');
    final (r, seen) = await _silent(() => DavPimService().fetchContactsResult(account, 'Basic x'));
    expect((r.ok, r.unchanged), (false, false));
    expect(seen, hasLength(1));
  });

  // Запасной список — один основной календарь. Раньше он запоминался вместо
  // настоящего, и события остальных календарей пропадали с телефона.
  for (final (name, status) in [('не ответил', 0), ('занят', 503)]) {
    test('сервер $name на вопрос о календарях: остальные не теряются', () async {
      final account = _account('b$status');
      var silent = true;
      final read = <String>[];
      final client = MockClient((r) async {
        final path = Uri.decodeFull(r.url.path);
        if (r.method == 'REPORT') {
          read.add(path);
          return http.Response('<d:multistatus xmlns:d="DAV:"/>', 207);
        }
        if (r.headers['Depth'] == '1') {
          if (silent && status == 0) throw TimeoutException('нет ответа');
          if (silent) return http.Response('', status);
          String one(String p) => '<d:response><d:href>$p</d:href><d:propstat><d:prop><d:resourcetype><d:collection/>'
              '<c:calendar/></d:resourcetype></d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
          return http.Response(
              '<d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
              '${one('/caldav/v2/me@gmail.example/events/')}${one('/caldav/v2/work@gmail.example/events/')}</d:multistatus>',
              207);
        }
        return http.Response('<d:multistatus xmlns:d="DAV:"/>', 207);
      });
      await http.runWithClient(() async {
        final first = await DavPimService().fetchEventsResult(account, 'Bearer x');
        expect(first.ok, isFalse, reason: 'прочитан не весь список — удалять по нему нельзя');
        read.clear();
        silent = false;
        final next = await DavPimService().fetchEventsResult(account, 'Bearer x');
        expect(next.ok, isTrue);
        expect(read, hasLength(2), reason: 'список спрошен заново, а не через 6 часов');
        // Список известен, и сервер снова молчит — работает прежний.
        silent = true;
        await DavPimService.invalidateTags(account.id);
        read.clear();
        await DavPimService().fetchEventsResult(account, 'Bearer x');
        expect(read, hasLength(2));
      }, () => client);
    });
  }
}

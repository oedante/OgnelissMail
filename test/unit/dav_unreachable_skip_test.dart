// Журнал владельца 05.12.2026: www.googleapis.com временами не отвечал на
// запросы CardDAV по 25 с. Тогда синхронизация Gmail ждала второй таймаут
// (список карточек) или выгружала всю книгу, хотя ничего не менялось, — и
// шла 50–120 с каждые 15 минут. Теперь: сервер не ответил на запрос метки, а
// контакты (события) в телефоне есть — выгрузка до следующей проверки.
// Данные вымышленные.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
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
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('контакты в телефоне есть — после молчания на метку списка карточек не ждём', () async {
    final (r, seen) = await _silent(
        () => DavPimService().fetchContactsResult(_account('a1'), 'Bearer x', allowSkip: true));
    expect(r.unchanged, isTrue, reason: 'локальные контакты остаются');
    expect(r.ok, isFalse);
    // Обнаружение (3 запроса) и метка книги — без списка карточек.
    expect(seen, hasLength(4));
  });

  test('контактов в телефоне нет — пробуем выгрузить, как раньше', () async {
    final (r, seen) = await _silent(
        () => DavPimService().fetchContactsResult(_account('a2'), 'Bearer x'));
    expect(r.unchanged, isFalse);
    expect(seen, hasLength(5), reason: 'и список карточек');
  });

  test('календарь: события в телефоне есть — выгрузка отложена', () async {
    final (r, seen) = await _silent(
        () => DavPimService().fetchEventsResult(_account('a3'), 'Bearer x', allowSkip: true));
    expect(r.events, isEmpty);
    expect(r.ok, isFalse);
    expect(seen.where((s) => s.startsWith('REPORT')), isEmpty, reason: 'событий не запрашивали');
  });
}

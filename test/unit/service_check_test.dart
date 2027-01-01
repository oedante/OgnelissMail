// A7 (ТЗ 7.1): службы ящика и их проверка по одной — что показать, что
// означает ошибка и почему после отказа почты пароль больше никому не шлём.

import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart' show ServiceState;
import 'package:ogneliss/core/errors/app_exceptions.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/services/mail/account_services.dart';
import 'package:ogneliss/services/mail/dav/dav_credentials.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:ogneliss/services/mail/service_check.dart';
import 'package:ogneliss/services/mail/sieve/managesieve_client.dart' show SieveException;
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _box(String email, {AccountType type = AccountType.imap, String id = 'a1'}) => AccountModel(
    id: id,
    type: type,
    email: email,
    displayName: '',
    username: email,
    imapServer: 'imap.corp.example',
    smtpServer: 'smtp.corp.example',
    createdAt: DateTime(2027));

class _Check extends ServiceCheck {
  _Check(super.ref);
  static final asked = <BoxService>[];
  static final answers = <BoxService, Object>{};

  @override
  Future<ServiceState> probe(AccountModel a, BoxService s) async {
    asked.add(s);
    final r = answers[s] ?? ServiceState.available;
    await Future<void>.delayed(Duration.zero);
    return r is ServiceState ? r : throw r;
  }
}

const _list = '<d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
    '<d:response><d:href>/cal/1/</d:href><d:propstat><d:prop><d:resourcetype><c:calendar/></d:resourcetype>'
    '<d:current-user-principal><d:href>/p/</d:href></d:current-user-principal>'
    '</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response></d:multistatus>';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late ProviderContainer c;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    AppDatabase.current = db;
    AccountServices.reset();
    _Check.asked.clear();
    _Check.answers.clear();
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance()),
      serviceCheckProvider.overrideWith(_Check.new),
    ]);
    addTearDown(() async {
      c.dispose();
      AppDatabase.current = null;
      await db.close();
    });
  });

  test('какие службы у какого ящика', () {
    expect(ServiceCheck.servicesOf(_box('a@corp.example')), BoxService.values);
    // Exchange — одно подключение.
    final exchange = _box('a@corp.example', type: AccountType.activesync);
    expect(ServiceCheck.servicesOf(exchange), [BoxService.mail]);
    expect(ServiceCheck.coversPim(exchange), isTrue);
    // У Gmail фильтры — только в веб-почте; у Mail.ru нет контактов.
    expect(ServiceCheck.servicesOf(_box('a@gmail.com', type: AccountType.google)),
        [BoxService.mail, BoxService.sending, BoxService.calendar, BoxService.contacts]);
    expect(ServiceCheck.servicesOf(_box('a@mail.ru', type: AccountType.mailru)),
        [BoxService.mail, BoxService.sending, BoxService.calendar]);
  });

  test('что означает ошибка', () {
    for (final (e, state) in [
      (const SocketException('x'), ServiceState.unreachable),
      (TimeoutException('x'), ServiceState.unreachable),
      (const HandshakeException('CERTIFICATE_VERIFY_FAILED'), ServiceState.unknown),
      (const InvalidCredentialsException(), ServiceState.needsAuth),
      (const OAuthRefreshFailure('x', needsSignIn: true), ServiceState.needsAuth),
      (const OAuthRefreshFailure('x', temporary: true), ServiceState.unreachable),
      (const SieveException('x', code: 'AUTH'), ServiceState.needsAuth),
      (const SieveException('x'), ServiceState.unknown),
      (TlsRequiredException(host: 'x'), ServiceState.blockedByPolicy),
      (Exception('SMTP: пароль не найден'), ServiceState.needsAuth),
      (Exception('HTTP 403'), ServiceState.forbidden),
      (Exception('что-то другое'), ServiceState.unknown),
    ]) {
      expect(ServiceCheck.stateOf(e), state, reason: '$e');
    }
  });

  test('проверка одной службы не трогает другие; двойное нажатие — одна проверка', () async {
    final check = c.read(serviceCheckProvider);
    final a = _box('a@corp.example');
    _Check.answers[BoxService.sending] = const SocketException('x');
    expect(check.known(a, BoxService.sending).at, isNull);
    await Future.wait([check.check(a, BoxService.sending), check.check(a, BoxService.sending)]);
    expect(_Check.asked, [BoxService.sending]);
    expect(check.known(a, BoxService.sending).state, ServiceState.unreachable);
    expect(check.known(a, BoxService.filters).at, isNull);
    expect(check.running(a, BoxService.sending), isFalse);
  });

  test('сбой одной службы не останавливает остальные', () async {
    final check = c.read(serviceCheckProvider);
    final a = _box('a@corp.example');
    _Check.answers[BoxService.sending] = Exception('странный ответ');
    await check.checkAll(a);
    expect(_Check.asked.toSet(), BoxService.values.toSet());
    expect(check.known(a, BoxService.sending).error, isNotNull);
    expect(check.known(a, BoxService.filters).state, ServiceState.available);
  });

  test('почта не приняла пароль — другим он не уходит, кроме своего сервера человека', () async {
    final check = c.read(serviceCheckProvider);
    final a = _box('a@corp.example');
    await DavCredentials.saveOwnServer(c.read(secureStorageProvider), 'a1', MailService.contacts,
        url: 'https://cloud.example/', login: 'me', password: 'x');
    _Check.answers[BoxService.mail] = const InvalidCredentialsException();
    await check.checkAll(a);
    expect(_Check.asked, [BoxService.mail, BoxService.contacts]);
  });

  group('календарь: настоящий запрос', () {
    Future<(ServiceState, int)> ask(Future<http.Response> Function(http.Request) answer) async {
      var n = 0;
      final a = _box('a@yandex.ru', type: AccountType.yandex);
      final s = await http.runWithClient(
          () => DavPimService().check(a, MailService.calendar, 'Basic x'),
          () => MockClient((r) {
                n++;
                expect(r.method, 'PROPFIND');
                return answer(r);
              }));
      return (s, n);
    }

    test('работает, отказ, молчание', () async {
      expect((await ask((_) async => http.Response(_list, 207))).$1, ServiceState.available);
      expect((await ask((_) async => http.Response('', 403))).$1, ServiceState.forbidden);
      expect(AccountServices.paused('a1', MailService.calendar), isTrue);
      // Пауза после отказа проверке не мешает, а ответивший сервер её снимает.
      expect((await ask((_) async => http.Response(_list, 207))).$2, greaterThan(0));
      expect(AccountServices.paused('a1', MailService.calendar), isFalse);
      expect((await ask((_) async => throw const SocketException('x'))).$1, ServiceState.unreachable);
    });
  });
}

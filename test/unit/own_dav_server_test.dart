// A5 (ТЗ 7.1; U05, U06, U11, U12): свой сервер календаря и контактов — службы
// независимы, пароль того сервера не уходит почте и наоборот; права разделов;
// неполный ответ сервера ничего не удаляет.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart' show ServiceState;
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/contact_model.dart';
import 'package:ogneliss/services/mail/account_services.dart';
import 'package:ogneliss/services/mail/dav/dav_credentials.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:ogneliss/services/mail/dav/dav_store.dart';
import 'package:ogneliss/services/mail/dav/own_dav_server.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _acc(String id, {AccountType type = AccountType.imap, String imap = 'imap.corp.example'}) => AccountModel(
      id: id,
      type: type,
      email: type == AccountType.google ? 'ivanov@gmail.com' : 'ivanov@corp.example',
      displayName: 'Иванов',
      username: 'ivanov',
      imapServer: imap,
      createdAt: DateTime(2026),
    );

const _cal = MailService.calendar, _card = MailService.contacts;
const _ns = 'xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="urn:ietf:params:xml:ns:carddav"';

String _r(String href, String prop, {String status = '200 OK'}) => '<d:response><d:href>$href</d:href><d:propstat>'
    '<d:prop>$prop</d:prop><d:status>HTTP/1.1 $status</d:status></d:propstat></d:response>';
http.Response _ms(String body) => http.Response.bytes(
    utf8.encode('<?xml version="1.0"?><d:multistatus $_ns>$body</d:multistatus>'), 207,
    headers: {'content-type': 'application/xml; charset=utf-8'});

String _vcf(String name, String email) => 'BEGIN:VCARD\r\nVERSION:3.0\r\nUID:$email\r\nFN:$name\r\nEMAIL:$email\r\nEND:VCARD\r\n';

/// Сервер наподобие Nextcloud: вход Basic me:app, службы — [cal] и [card].
class _Cloud {
  bool cal = true, card = true;

  /// Карточки книг: общая (только чтение) и личная.
  Map<String, String> shared = {'s1.vcf': _vcf('Пётр', 'petr@corp.example')};
  Map<String, String> own = {'o1.vcf': _vcf('Анна', 'anna@corp.example')};

  /// Запись, которую сервер назвал, но не отдал.
  String? withheld;

  final seen = <({String method, String url, String? auth})>[];
  Iterable<String> get authed => [for (final s in seen) if (s.auth != null) Uri.parse(s.url).host];

  static final good = 'Basic ${base64.encode(utf8.encode('me:app'))}';
  static const dav = '/remote.php/dav';

  Future<http.Response> answer(http.Request r) async {
    final auth = r.headers['Authorization'];
    seen.add((method: r.method, url: '${r.url}', auth: auth));
    if (r.url.host != 'cloud.example') return http.Response('', 404);
    final p = r.url.path;
    if (p.startsWith('/.well-known/')) return http.Response('', 301, headers: {'location': '$dav/'});
    if (!p.startsWith(dav)) return http.Response('<html>', 405);
    if (auth != good) return http.Response('', 401, headers: {'dav': '1, 3, calendar-access', 'www-authenticate': 'Basic'});
    const privs = '<d:current-user-privilege-set><d:privilege><d:read/></d:privilege>';
    const write = '<d:privilege><d:write/></d:privilege></d:current-user-privilege-set>';
    String book(String name, {required bool rw}) => _r('$dav/books/$name/',
        '<d:resourcetype><d:collection/><a:addressbook/></d:resourcetype>$privs${rw ? write : '</d:current-user-privilege-set>'}');
    final b = r.body;
    if (r.method == 'PUT') {
      own[r.url.pathSegments.last] = utf8.decode(r.bodyBytes);
      return http.Response('', 201, headers: {'etag': '"n"'});
    }
    if (r.method == 'GET') return http.Response('', 404);
    if (b.contains('current-user-principal')) {
      return _ms(_r('$dav/', '<d:current-user-principal><d:href>$dav/me/</d:href></d:current-user-principal>'));
    }
    if (b.contains('addressbook-home-set')) {
      return _ms(card ? _r('$dav/me/', '<a:addressbook-home-set><d:href>$dav/books/</d:href></a:addressbook-home-set>')
          : _r('$dav/me/', '<a:addressbook-home-set/>', status: '404 Not Found'));
    }
    if (b.contains('calendar-home-set')) {
      return _ms(cal ? _r('$dav/me/', '<c:calendar-home-set><d:href>$dav/cals/</d:href></c:calendar-home-set>')
          : _r('$dav/me/', '<c:calendar-home-set/>', status: '404 Not Found'));
    }
    if (p == '$dav/books/') return _ms(book('shared', rw: false) + book('own', rw: true));
    if (b.contains('addressbook-query')) {
      final shared0 = p.contains('/shared/');
      return _ms([
        for (final e in (shared0 ? shared : own).entries)
          _r('$p${e.key}', '<d:getetag>"1"</d:getetag><a:address-data>${e.value}</a:address-data>'),
        if (withheld != null && !shared0) _r('$p$withheld', '<a:address-data/>', status: '403 Forbidden'),
      ].join());
    }
    return http.Response('', 404);
  }

  late final client = MockClient(answer);
  Future<T> run<T>(Future<T> Function() f) => http.runWithClient(f, () => MockClient(answer));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late _Cloud cloud;
  final storage = SecureStorageService();

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'pwd_a': 'mail-secret', 'pwd_g': 'gmail-secret'});
    db = AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
    AccountServices.reset();
    cloud = _Cloud();
  });
  tearDown(() async {
    for (final id in ['a', 'b', 'g']) {
      await DavPimService.forgetAccount(id);
    }
    AppDatabase.current = null;
    await db.close();
  });

  Future<Map<MailService, ServiceState>> connect(AccountModel a,
          {String address = 'cloud.example', String password = 'app', Set<MailService> services = const {_cal, _card}}) =>
      OwnDavServer.connect(a, storage,
          address: OwnDavServer.parse(address)!, login: 'me', password: password, services: services, client: cloud.client);

  group('адрес', () {
    test('с https, без него, с папкой, портом и доменом кириллицей', () {
      expect('${OwnDavServer.parse(' cloud.example ')}', 'https://cloud.example/');
      expect('${OwnDavServer.parse('HTTPS://cloud.example:8443/nextcloud/?a=1#b')}', 'https://cloud.example:8443/nextcloud/');
      expect('${OwnDavServer.parse('облако.рф')}', 'https://xn--80ab2acne.xn--p1ai/');
    });
    test('http, логин в адресе и не адрес — не годятся', () {
      for (final bad in ['http://cloud.example', 'ftp://cloud.example', 'https://me:x@cloud.example', '', 'два слова']) {
        expect(OwnDavServer.parse(bad), isNull, reason: bad);
      }
    });
    test('Nextcloud в папке сайта', () {
      expect(OwnDavServer.candidates(Uri.parse('https://x.example/nc/'), _cal), contains('https://x.example/nc/remote.php/dav/'));
    });
  });

  test('подключение: обе службы — там, пароль почты туда не уходит, а пароль облака — только туда', () async {
    final a = _acc('a');
    expect(await connect(a), {_cal: ServiceState.available, _card: ServiceState.available});
    expect(DavDiscovery.calendarFor(a), 'https://cloud.example/remote.php/dav/');
    expect(cloud.authed.toSet(), {'cloud.example'});
    expect(cloud.seen.map((s) => s.auth).whereType<String>().toSet(), {_Cloud.good});
    expect(await DavCredentials.authorization(a, storage), _Cloud.good);
    expect(await DavCredentials.authorization(a, storage, contacts: true), _Cloud.good);
    // Поиск своей почты находку человека не заменяет.
    await AccountServices.found(a, _cal, ServiceState.available, endpoint: 'https://mail.corp.example/dav/');
    expect(DavDiscovery.calendarFor(a), 'https://cloud.example/remote.php/dav/');
  });

  test('неверный пароль — одна попытка, всё осталось как было', () async {
    final a = _acc('a');
    final got = await connect(a, password: 'wrong');
    expect(got, {_cal: ServiceState.needsAuth, _card: ServiceState.needsAuth});
    expect(cloud.authed, hasLength(1), reason: 'серверы блокируют за подбор');
    expect(DavPimService.isSupported(a), isFalse);
    expect(await DavCredentials.ownServer(storage, 'a', _cal), isNull);
  });

  test('на сервере только календарь — контакты остаются у почты', () async {
    cloud.card = false;
    final a = _acc('a');
    await DavDiscovery.put(a, (cal: null, card: 'https://dav.corp.example/card/'));
    expect(await connect(a), {_cal: ServiceState.available, _card: ServiceState.unknown});
    expect(DavDiscovery.contactsFor(a), 'https://dav.corp.example/card/');
    expect(await DavCredentials.authorization(a, storage), _Cloud.good);
    expect(await DavCredentials.authorization(a, storage, contacts: true), DavCredentials.basic('ivanov', 'mail-secret'));
  });

  test('сервер не отвечает — «недоступен», а не «нет календаря»; пароль не отправлен', () async {
    final down = MockClient((r) async {
      expect(r.headers['Authorization'], isNull);
      throw const SocketException('нет сети');
    });
    final got = await OwnDavServer.connect(_acc('a'), storage,
        address: OwnDavServer.parse('cloud.example')!, login: 'me', password: 'app', services: {_cal, _card}, client: down);
    expect(got.values.toSet(), {ServiceState.unreachable});
  });

  test('Gmail со своим календарём: контакты и фото — как раньше, пароли не путаются', () async {
    final g = _acc('g', type: AccountType.google);
    await storage.write('at_g', 'google-token');
    await connect(g, services: {_cal});
    expect(DavPimService.providerFor(g, _cal), 'custom');
    expect(DavPimService.providerFor(g, _card), 'google');
    expect(DavPimService.knownProviderOf(g), 'google');
    expect(await DavCredentials.authorization(g, storage), _Cloud.good);
    expect(await DavCredentials.ofMailbox(g, storage), isNot(_Cloud.good), reason: 'Google пароль облака не получает');
  });

  test('U06: два ящика с одним адресом — свой сервер только у первого; сменился сервер почты — он остался', () async {
    final a = _acc('a'), b = _acc('b');
    await connect(a);
    expect(DavPimService.isSupported(b), isFalse);
    expect(DavDiscovery.calendarFor(_acc('a', imap: 'imap.new.example')), isNotNull);
    expect(AccountServices.moved(_acc('a', imap: 'imap.new.example')), isFalse);
    // Перезапуск: сведения — из базы.
    AccountServices.reset();
    await AccountServices.load();
    expect(AccountServices.own('a', _cal), (url: 'https://cloud.example/remote.php/dav/', login: 'me'));
    // Пересинхронизация указанное человеком не стирает, удаление ящика — да.
    await DavPimService.forgetAccount('a', keepOwn: true);
    expect(AccountServices.own('a', _card), isNotNull);
    await DavPimService.forgetAccount('a');
    expect(AccountServices.own('a', _card), isNull);
    // Восстановлен из копии: секрет есть, базы нет.
    await DavCredentials.restoreOwnServers(storage, 'a');
    expect(AccountServices.own('a', _card)?.login, 'me');
    await storage.deleteAccountTokens('a');
    expect(await DavCredentials.ownServer(storage, 'a', _card), isNull);
  });

  test('переход: записи прежнего сервера уходят, неотправленная задача станет новой, чужой ящик цел', () async {
    final a = _acc('a');
    final now = DateTime(2027);
    for (final id in ['a', 'b']) {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: id, type: a.type.index, email: a.email, displayName: a.displayName, username: a.username, createdAt: now));
      await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
          id: 'dav_${id}_u1', accountId: id, title: 'Встреча', startTime: now, endTime: now, createdAt: now));
      for (final t in ['t1', 't2']) {
        await db.into(db.tasks).insert(TasksCompanion.insert(id: 'davt_${id}_$t', accountId: id, title: t, createdAt: now));
      }
    }
    await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
        id: 'local', accountId: 'a', title: 'Только здесь', startTime: now, endTime: now, createdAt: now));
    await db.into(db.contacts).insert(ContactsCompanion.insert(
        id: 'dav_a_vip@x.example', accountId: const Value('a'), email: 'vip@x.example', displayName: 'VIP',
        isVip: const Value(true), source: Value(ContactSource.personal.index)));
    await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
        accountId: 'a', operationType: 'upsert_task', targetId: 'davt_a_t2', payloadJson: '{}', createdAt: now));
    await connect(a);
    expect({for (final e in await db.select(db.calendarEvents).get()) e.id}, {'dav_b_u1', 'local'});
    final mine = await (db.select(db.tasks)..where((t) => t.accountId.equals('a'))).get();
    expect(mine.single.title, 't2');
    expect(mine.single.id, isNot(startsWith('davt_')));
    expect((await db.select(db.syncQueue).get()).single.targetId, mine.single.id);
    expect(await (db.select(db.tasks)..where((t) => t.accountId.equals('b'))).get(), hasLength(2));
    expect(await db.select(db.contacts).get(), hasLength(1));
    // Тот же сервер и логин, другой пароль — записи на месте.
    await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
        id: 'dav_a_u9', accountId: 'a', title: 'Новая', startTime: now, endTime: now, createdAt: now));
    await connect(a);
    expect({for (final e in await db.select(db.calendarEvents).get()) e.id}, contains('dav_a_u9'));
  });

  group('книги', () {
    final dav = DavPimService();
    ContactModel contact(String id, String name, String email) => ContactModel(
        id: id, accountId: 'a', email: email, displayName: name, source: ContactSource.personal);

    test('новый контакт — в книгу, куда можно писать; общую книгу не меняем и не спрашиваем', () async {
      final a = _acc('a');
      await connect(a);
      await cloud.run(() => dav.fetchContacts(a, _Cloud.good));
      expect((await DavStore.get('a', DavKind.contact, 'petr@corp.example'))?.writable, isFalse);
      expect((await DavStore.get('a', DavKind.contact, 'anna@corp.example'))?.writable, isTrue);
      expect(await cloud.run(() => dav.saveContact(a, _Cloud.good, contact('new', 'Ольга', 'olga@corp.example'))), isNotNull);
      expect(cloud.seen.last.url, contains('/books/own/'));
      final before = cloud.seen.length;
      final petr = contact('dav_a_petr@corp.example', 'Пётр П.', 'petr@corp.example');
      await expectLater(cloud.run(() => dav.saveContact(a, _Cloud.good, petr)), throwsA(isA<DavRefused>()));
      await expectLater(cloud.run(() => dav.deleteContact(a, _Cloud.good, petr.id)), throwsA(isA<DavRefused>()));
      expect(cloud.seen.length, before);
    });

    test('U11: сервер назвал карточку, но не отдал — выгрузка неполная, удалять по ней нельзя', () async {
      final a = _acc('a');
      await connect(a);
      final full = await cloud.run(() => dav.fetchContactsResult(a, _Cloud.good));
      expect(full.ok, isTrue);
      cloud.withheld = 'o1.vcf';
      cloud.own = {};
      final part = await cloud.run(() => dav.fetchContactsResult(a, _Cloud.good));
      expect(part.contacts, hasLength(1));
      expect(part.ok, isFalse);
      expect(await DavStore.get('a', DavKind.contact, 'anna@corp.example'), isNotNull);
    });
  });
}

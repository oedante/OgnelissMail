// B2 (ТЗ 7.2, U17, I10): справочник сотрудников на сервере контактов (CardDAV)
// рабочей почты по IMAP — поиск отбирает сервер, ничего не хранится.

import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:xml/xml.dart';

AccountModel _acc(String id, String email) => AccountModel(
    id: id,
    type: AccountType.imap,
    email: email,
    displayName: '',
    username: email,
    imapServer: 'imap.${email.split('@').last}',
    createdAt: DateTime(2027));

String _card(String name, String email, {String extra = ''}) =>
    'BEGIN:VCARD\r\nVERSION:3.0\r\nFN:$name\r\nEMAIL:$email\r\nTITLE:Инженер\r\n${extra}END:VCARD';

/// Сервер организации: личная книга, справочник только для чтения и, если
/// задано, directory-gateway.
class _Server {
  _Server({this.cards = const [], this.gateway, this.readOnly = true, this.down = false, this.sogo = false});

  /// SOGo: справочник — с правом «всё», поиск — без имён и со знаком BOM.
  final bool sogo;
  final List<String> cards;
  final String? gateway;
  final bool readOnly;
  bool down;
  final asked = <String>[];
  final bodies = <String>[];

  static String _ok(String props, String href) =>
      '<d:response><d:href>$href</d:href><d:propstat><d:prop>$props</d:prop><d:status>HTTP/1.1 200 OK</d:status></d:propstat></d:response>';
  static http.Response _multi(String inner) => http.Response.bytes(
      utf8.encode('<d:multistatus xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:carddav">$inner</d:multistatus>'), 207);

  Future<T> run<T>(Future<T> Function() f) => http.runWithClient(
      f,
      () => MockClient((r) async {
            asked.add('${r.method} ${r.url}');
            if (down) return http.Response('', 503);
            final b = r.body;
            if (r.method == 'REPORT') {
              bodies.add(b);
              String text(String c) =>
                  sogo ? '\uFEFF${b.contains('addressbook-query') ? c.replaceFirst(RegExp('FN:.*\r\n'), '') : c}' : c;
              return _multi([
                for (final (i, c) in cards.indexed)
                  _ok('<d:getetag>"$i"</d:getetag><c:address-data>${const HtmlEscape().convert(text(c))}</c:address-data>',
                      '/gal/$i.vcf'),
                // Сервер оборвал список на пределе (RFC 6352, 8.6.2).
                '<d:response><d:href>/gal/</d:href><d:status>HTTP/1.1 507 Insufficient Storage</d:status></d:response>',
              ].join());
            }
            if (b.contains('current-user-principal')) {
              return _multi(_ok('<d:current-user-principal><d:href>/p/me/</d:href></d:current-user-principal>', '/card/'));
            }
            if (b.contains('directory-gateway')) {
              return _multi(_ok(gateway == null ? '' : '<c:directory-gateway><d:href>$gateway</d:href></c:directory-gateway>', '/p/me/'));
            }
            if (b.contains('addressbook-home-set')) {
              return _multi(_ok('<c:addressbook-home-set><d:href>/home/</d:href></c:addressbook-home-set>', '/p/me/'));
            }
            String book(String href, bool write) => _ok(
                '<d:resourcetype><d:collection/><c:addressbook/>${sogo && !write ? '<c:directory/>' : ''}</d:resourcetype>'
                '<d:current-user-privilege-set>'
                '<d:privilege><d:read/></d:privilege>${write ? '<d:privilege><d:write/></d:privilege>' : sogo ? '<d:privilege><d:all/></d:privilege>' : ''}'
                '</d:current-user-privilege-set>',
                href);
            return _multi('${book('/home/personal/', true)}${readOnly ? book('/home/staff/', false) : ''}');
          }));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final acc = _acc('w1', 'ivanov@corp.example');
  final dav = DavPimService();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await DavPimService.forgetAccount('w1');
    await DavDiscovery.put(acc, (cal: null, card: 'https://dav.corp.example/card/'));
  });

  test('ищет только в книге для чтения: условие и предел — серверу, фото не просит', () async {
    final s = _Server(cards: [
      _card('Петров Иван', 'petrov@corp.example'),
      _card('Отдел продаж', 'sales@corp.example', extra: 'KIND:group\r\n'),
    ]);
    final found = await s.run(() => dav.searchDirectory(acc, 'Basic x', 'corp'));
    expect([for (final c in found) (c.email, c.displayName, c.jobTitle, c.isGroup)], [
      ('petrov@corp.example', 'Петров Иван', 'Инженер', false),
      ('sales@corp.example', 'Отдел продаж', 'Инженер', true),
    ]);
    expect(s.asked.where((a) => a.startsWith('REPORT')), ['REPORT https://dav.corp.example/home/staff/']);
    final q = XmlDocument.parse(s.bodies.single);
    expect(q.descendants.whereType<XmlElement>().firstWhere((e) => e.name.local == 'nresults').innerText, '20');
    expect({for (final e in q.descendants.whereType<XmlElement>()) if (e.name.local == 'text-match') e.innerText}, {'corp'});
    expect(s.bodies.single, isNot(contains('PHOTO')));
  });

  test('SOGo: имён в ответе поиска нет — дочитываются; справочник на телефон не выгружается', () async {
    final s = _Server(sogo: true, cards: [_card('Петров Иван', 'petrov@corp.example')]);
    final found = await s.run(() => dav.searchDirectory(acc, 'Basic x', 'петров'));
    expect([for (final c in found) (c.email, c.displayName)], [('petrov@corp.example', 'Петров Иван')]);
    expect(s.bodies, [contains('addressbook-query'), allOf(contains('addressbook-multiget'), contains('/gal/0.vcf'))]);

    s.asked.clear();
    AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() async {
      await AppDatabase.current?.close();
      AppDatabase.current = null;
    });
    final all = await s.run(() => dav.fetchContacts(acc, 'Basic x'));
    expect(s.asked.where((a) => a.contains('/home/staff/')), isEmpty);
    expect(s.asked, contains('REPORT https://dav.corp.example/home/personal/'));
    expect(all.single.email, 'petrov@corp.example', reason: 'BOM перед BEGIN:VCARD не мешает');
  });

  test('второй запрос — без обнаружения; слова — в любом порядке', () async {
    final s = _Server(cards: [_card('Петров Иван', 'p@corp.example'), _card('Петрова Анна', 'a@corp.example')]);
    await s.run(() async {
      await dav.searchDirectory(acc, 'Basic x', 'петров');
      final before = s.asked.length;
      final found = await dav.searchDirectory(acc, 'Basic x', 'иван петров');
      expect(s.asked.length, before + 1);
      expect([for (final c in found) c.email], ['p@corp.example']);
      expect(s.bodies.last, contains('>петров<'));
    });
  });

  test('не больше, чем просили, даже если сервер отдал всё', () async {
    final s = _Server(cards: [for (var i = 0; i < 60; i++) _card('Сотрудник $i', 's$i@corp.example')]);
    expect(await s.run(() => dav.searchDirectory(acc, 'Basic x', 'сотрудник')), hasLength(20));
  });

  test('знаки разметки в запросе не портят его', () async {
    final s = _Server();
    await s.run(() => dav.searchDirectory(acc, 'Basic x', 'a<b&"c'));
    expect(XmlDocument.parse(s.bodies.single).descendants.whereType<XmlElement>()
        .firstWhere((e) => e.name.local == 'text-match').innerText, 'a<b&"c');
  });

  test('directory-gateway: свой узел — ищем, посторонний — пароль не уходит', () async {
    final own = _Server(cards: [_card('Иван', 'i@corp.example')], gateway: '/directory/', readOnly: false);
    expect(await own.run(() => dav.searchDirectory(acc, 'Basic x', 'иван')), hasLength(1));
    expect(own.asked.last, 'REPORT https://dav.corp.example/directory/');

    await DavPimService.forgetAccount('w1');
    await DavDiscovery.put(acc, (cal: null, card: 'https://dav.corp.example/card/'));
    final other = _Server(gateway: 'https://evil.example/directory/', readOnly: false);
    expect(await other.run(() => dav.searchDirectory(acc, 'Basic x', 'иван')), isEmpty);
    expect(other.asked.where((a) => a.contains('evil')), isEmpty);
  });

  test('справочника нет — больше не спрашиваем; сервер молчал — спросим позже, не на каждую букву', () async {
    final none = _Server(readOnly: false);
    await none.run(() async {
      expect(DavPimService.hasDirectory(acc), isTrue, reason: 'ещё неизвестно');
      await dav.searchDirectory(acc, 'Basic x', 'иван');
      final n = none.asked.length;
      expect(DavPimService.hasDirectory(acc), isFalse);
      await dav.searchDirectory(acc, 'Basic x', 'иванов');
      expect(none.asked.length, n);
    });
    await DavPimService.forgetAccount('w1');
    await DavDiscovery.put(acc, (cal: null, card: 'https://dav.corp.example/card/'));
    final down = _Server(down: true);
    await down.run(() async {
      await dav.searchDirectory(acc, 'Basic x', 'иван');
      final n = down.asked.length;
      await dav.searchDirectory(acc, 'Basic x', 'иванов');
      expect(down.asked.length, n);
    });
  });

  test('короткий запрос и личная почта — ни одного обращения', () async {
    final s = _Server(cards: [_card('Иван', 'i@corp.example')]);
    await s.run(() async {
      expect(await dav.searchDirectory(acc, 'Basic x', 'ив'), isEmpty);
      for (final e in ['me@yandex.ru', 'me@gmail.com', 'me@icloud.com', 'me@mail.ru']) {
        expect(MailEngineService.hasDirectory(_acc('p', e)), isFalse, reason: e);
        expect(await dav.searchDirectory(_acc('p', e), 'Basic x', 'иван'), isEmpty);
      }
    });
    expect(s.asked, isEmpty);
  });
}

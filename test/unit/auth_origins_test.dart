// U05 (ТЗ 30.12.2026, этап A1): пароль и токен уходят только узлам своей
// службы — и по адресам из ответов сервера, и по сохранённым на устройстве.

import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart' as me;
import 'package:mail_engine/mail_engine.dart' show AuthOrigins;
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/services/mail/account_services.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/contact_model.dart';
import 'package:ogneliss/services/mail/dav/dav_client.dart';
import 'package:ogneliss/services/mail/dav/dav_discovery.dart';
import 'package:ogneliss/services/mail/dav/dav_pim_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _ms(String responses) => '<?xml version="1.0"?><multistatus xmlns="DAV:" '
    'xmlns:c="urn:ietf:params:xml:ns:caldav" xmlns:a="urn:ietf:params:xml:ns:carddav">$responses</multistatus>';
String _prop(String href, String prop) =>
    '<response><href>$href</href><propstat><prop>$prop</prop><status>HTTP/1.1 200 OK</status></propstat></response>';

http.Response _xml(String body) =>
    http.Response.bytes(utf8.encode(body), 207, headers: {'content-type': 'application/xml'});

AccountModel _acc({String email = 'ivanov@corp.example', String imap = 'imap.corp.example'}) => AccountModel(
      id: 'w1',
      type: AccountType.imap,
      email: email,
      displayName: 'Иванов',
      username: 'ivanov',
      imapServer: imap,
      createdAt: DateTime(2026),
    );

void main() {
  group('AuthOrigins', () {
    test('начальный узел — со своим портом; HTTP, другой порт и «логин@» — нет', () {
      final o = AuthOrigins.of('https://dav.example:8443/remote.php/dav/');
      expect(o.allowsUrl('https://dav.example:8443/x'), isTrue);
      expect(o.allowsUrl('https://DAV.example:8443/x'), isTrue);
      expect(o.allowsUrl('https://dav.example/x'), isFalse);
      expect(o.allowsUrl('http://dav.example:8443/x'), isFalse);
      expect(o.allowsUrl('https://user:pw@dav.example:8443/x'), isFalse);
      expect(o.allowsUrl('https://sub.dav.example:8443/x'), isFalse);
      expect(o.allowsUrl('не адрес'), isFalse);
    });

    test('организация — домен и поддомены на 443, похожие имена — нет', () {
      final o = AuthOrigins.of('https://dav.corp.example/', orgDomain: 'corp.example', hosts: ['mail.hoster.example']);
      expect(o.allowsUrl('https://cloud.corp.example/dav/'), isTrue);
      expect(o.allowsUrl('https://corp.example/dav/'), isTrue);
      expect(o.allowsUrl('https://mail.hoster.example/dav/'), isTrue);
      expect(o.allowsUrl('https://cloud.corp.example:8443/dav/'), isFalse);
      expect(o.allowsUrl('https://evilcorp.example/'), isFalse);
      expect(o.allowsUrl('https://corp.example.attacker.example/'), isFalse);
      expect(o.allowsUrl('https://other.hoster.example/'), isFalse);
    });

    test('iCloud — узлы разделов по виду имени, а не по окончанию домена', () {
      final o = AuthOrigins.of('https://caldav.icloud.com/');
      expect(o.allowsUrl('https://p52-caldav.icloud.com:443/1/calendars/'), isTrue);
      expect(o.allowsUrl('https://p214-caldav.icloud.com.cn/1/calendars/'), isTrue);
      expect(o.allowsUrl('https://p52-contacts.icloud.com/'), isFalse);
      expect(o.allowsUrl('https://www.icloud.com/'), isFalse);
      expect(o.allowsUrl('https://p52-caldav.icloud.com.attacker.example/'), isFalse);
    });

    test('пустой или небезопасный начальный адрес не разрешает ничего', () {
      expect(AuthOrigins.of('').allowsUrl('https://dav.example/'), isFalse);
      expect(AuthOrigins.of('http://dav.example/').allowsUrl('https://dav.example/'), isFalse);
    });

    test('общедоступная почта — не организация', () {
      final o = DavDiscovery.originsFor(
          _acc(email: 'user@rambler.ru', imap: 'imap.rambler.ru'), 'https://dav.rambler.ru/');
      expect(o.allowsUrl('https://dav.rambler.ru/x'), isTrue);
      expect(o.allowsUrl('https://imap.rambler.ru/x'), isTrue);
      expect(o.allowsUrl('https://site.rambler.ru/x'), isFalse);
    });
  });

  group('клиент приложения', () {
    /// Узлы, получившие авторизацию.
    late Set<String> authed;
    setUp(() => authed = {});

    DavClient client(http.Response Function(http.Request r) answer) => DavClient('Basic secret',
        origins: AuthOrigins.of('https://dav.example/'), httpClient: MockClient((r) async {
          if (r.headers.containsKey('Authorization')) authed.add('${r.url.scheme}://${r.url.host}:${r.url.port}');
          return answer(r);
        }));

    const own = {'https://dav.example:443'};

    for (final away in [
      'https://attacker.example/p/',
      '//attacker.example/p/',
      'http://dav.example/p/',
      'https://dav.example:8443/p/',
    ]) {
      test('principal, home-set и коллекция на «$away» — без пароля', () async {
        final byPrincipal =
            client((r) => _xml(_ms(_prop('/', '<current-user-principal><href>$away</href></current-user-principal>'))));
        await byPrincipal.discoverCalendars('https://dav.example/');
        expect(await byPrincipal.principalOf('https://dav.example/'), isNull);

        http.Response home(http.Request r) => r.body.contains('home-set')
            ? _xml(_ms(_prop('/', '<c:calendar-home-set><href>$away</href></c:calendar-home-set>'
                '<a:addressbook-home-set><href>$away</href></a:addressbook-home-set>')))
            : _xml(_ms(_prop('/', '<current-user-principal><href>/me/</href></current-user-principal>')));
        await client(home).discoverCalendars('https://dav.example/');
        await client(home).discoverCollections('https://dav.example/',
            homeProp: 'addressbook-home-set', collType: 'addressbook');

        final direct = client((r) => _xml(_ms('')));
        final url = Uri.parse('https://dav.example/').resolve(away).toString();
        expect(await direct.reportCalendarItems(url), isNull);
        expect(await direct.reportAddressItems(url), isNull);
        expect(await direct.collectionTag(url), isNull);
        expect(await direct.getResource(url), isNull);
        expect((await direct.putResource(url, 'x')).status, 0);
        expect(await direct.deleteResource(url), 0);
        expect(direct.lastFailure, DavFailure.blocked);
        expect(direct.gone, isFalse);
        expect(authed.difference(own), isEmpty);
      });
    }

    test('календарь на постороннем узле остаётся в списке, но не для записи', () async {
      final c = client((r) => r.headers['Depth'] == '1'
          ? _xml(_ms(_prop('/cal/', '<resourcetype><c:calendar/></resourcetype>') +
              _prop('https://attacker.example/cal/', '<resourcetype><c:calendar/></resourcetype>')))
          : _xml(_ms('')));
      final cals = await c.discoverCalendars('https://dav.example/');
      expect([for (final x in cals) (x.url, x.writable)],
          [('https://dav.example/cal/', true), ('https://attacker.example/cal/', false)]);
    });

    test('чтение по перенаправлению: свой узел — да, чужой — без пароля, цикл — конечен', () async {
      var asked = 0;
      final ok = client((r) => r.url.path == '/a.ics'
          ? http.Response('', 302, headers: {'location': '/b.ics'})
          : http.Response('BEGIN:VCALENDAR', 200, headers: {'etag': '"1"'}));
      expect((await ok.getResource('https://dav.example/a.ics'))?.body, 'BEGIN:VCALENDAR');
      final away = client((r) => http.Response('', 302, headers: {'location': 'https://attacker.example/b.ics'}));
      expect(await away.getResource('https://dav.example/a.ics'), isNull);
      final loop = client((r) {
        asked++;
        return http.Response('', 302, headers: {'location': '/a.ics'});
      });
      expect(await loop.getResource('https://dav.example/a.ics'), isNull);
      expect(asked, lessThanOrEqualTo(5));
      expect(authed, own);
    });
  });

  test('сохранённый на устройстве адрес карточки на чужом узле — без пароля и без второй карточки', () async {
    AccountServices.reset();
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    AppDatabase.current = AppDatabase.forTesting(NativeDatabase.memory());
    await DavDiscovery.put(_acc(), (cal: null, card: 'https://dav.corp.example/card/'));
    SharedPreferences.setMockInitialValues({
      'dav_card_w1': jsonEncode({
        'petrov@corp.example': {'h': 'https://attacker.example/1.vcf', 'e': '"1"'},
      }),
    });
    final asked = <String>[];
    await http.runWithClient(() async {
      const contact = ContactModel(
          id: 'dav_w1_petrov@corp.example', accountId: 'w1', email: 'petrov@corp.example', displayName: 'Пётр');
      await expectLater(DavPimService().saveContact(_acc(), 'Basic secret', contact), throwsException);
      await expectLater(
          DavPimService().deleteContact(_acc(), 'Basic secret', contact.id), throwsException);
    }, () => MockClient((r) async {
          asked.add('${r.method} ${r.url.host}');
          return http.Response('', 201);
        }));
    expect(asked, isEmpty);
  });

  group('клиент движка', () {
    Future<(me.DavResult, Set<String>)> run(http.Response Function(http.Request r) answer) async {
      final authed = <String>{};
      final c = me.DavClient(me.DavKind.caldav, httpClient: MockClient((r) async {
        if (r.headers.containsKey('Authorization')) authed.add('${r.url.host}:${r.url.port}');
        return answer(r);
      }));
      final res = await c.discoverAndFetch(const me.AccountConfig(
          email: 'ivanov@corp.example', password: 'secret', exchangeServer: 'https://dav.example:8443'));
      return (res, authed);
    }

    test('относительные адреса и порт сохраняются, событие прочитано', () async {
      final (res, authed) = await run((r) => switch ((r.method, r.url.path)) {
            ('PROPFIND', '/.well-known/caldav') => http.Response('', 301, headers: {'location': '/dav/'}),
            ('PROPFIND', '/dav/') =>
              _xml(_ms(_prop('/dav/', '<current-user-principal><href>me/</href></current-user-principal>'))),
            ('PROPFIND', '/dav/me/') => _xml(_ms(
                    _prop('/dav/me/', '<calendar-home-set><href>/cal/</href></calendar-home-set>'))
                .replaceAll('xmlns:c=', 'xmlns:unused=')),
            ('PROPFIND', '/cal/') => _xml(_ms(_prop('/cal/work/', '<resourcetype><c:calendar/></resourcetype>'))),
            ('PROPFIND', '/cal/work/') => _xml(_ms(_prop('/cal/work/1.ics', '<getetag>"1"</getetag>'))),
            _ => http.Response('SUMMARY:Планёрка\r\nDTSTART:20270101T090000Z\r\n', 200,
                headers: {'content-type': 'text/calendar; charset=utf-8'}),
          });
      expect(res.error, isNull);
      expect(res.items.single.summary, 'Планёрка');
      expect(authed, {'dav.example:8443'});
    });

    test('чужой узел в перенаправлении, principal и home-set — без пароля', () async {
      for (final away in ['https://attacker.example/', 'https://dav.example/', 'http://dav.example:8443/']) {
        final (r1, a1) = await run((r) => http.Response('', 302, headers: {'location': away}));
        expect(r1.success, isFalse);
        final (r2, a2) = await run(
            (r) => _xml(_ms(_prop('/', '<current-user-principal><href>$away</href></current-user-principal>'))));
        expect(r2.success, isFalse);
        final (r3, a3) = await run((r) => _xml(_ms(_prop('/', '<current-user-principal><href>/me/</href>'
            '</current-user-principal><calendar-home-set><href>$away</href></calendar-home-set>'))));
        expect(r3.success, isFalse);
        expect({...a1, ...a2, ...a3}, {'dav.example:8443'});
      }
    });
  });

  group('Autodiscover', () {
    String pox(String ews) => '<Autodiscover><Response><Account><Protocol><Type>EXCH</Type>'
        '<EwsUrl>$ews</EwsUrl></Protocol></Account></Response></Autodiscover>';

    test('адрес службы — только HTTPS; на другом узле хостинга — годится', () async {
      Future<String?> find(String url) async => (await me.Autodiscover.discover(
              email: 'ivanov@corp.example',
              authHeader: 'Basic secret',
              userAgent: 'test',
              httpClient: MockClient((r) async => http.Response(pox(url), 200))))
          .ewsUrl;
      expect(await find('http://mail.corp.example/EWS/Exchange.asmx'), isNull);
      expect(await find('https://u:p@mail.corp.example/EWS/Exchange.asmx'), isNull);
      expect(await find('https://mail.hoster.example/EWS/Exchange.asmx'), isNotNull);
    });

    test('другой порт того же узла пароль сам не получает', () async {
      final authed = <String>[];
      await me.Autodiscover.discover(
          email: 'ivanov@corp.example',
          authHeader: 'Basic secret',
          userAgent: 'test',
          httpClient: MockClient((r) async {
            final auth = r.headers.containsKey('Authorization');
            if (auth) authed.add('${r.url.host}:${r.url.port}');
            if (r.url.host != 'autodiscover.corp.example') return http.Response('', 404);
            if (r.url.port == 8443) return http.Response('', 200);
            return auth
                ? http.Response('', 302, headers: {'location': 'https://autodiscover.corp.example:8443/a.xml'})
                : http.Response('', 401);
          }));
      expect(authed.toSet(), {'autodiscover.corp.example:443'});
    });
  });
}

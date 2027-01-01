// Письма с известным ответом (ревизия, этап 2): подделки отправителя не
// должны выглядеть подтверждёнными, честные письма — подозрительными.
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/services/security/bimi/bimi_rules.dart';
import 'package:ogneliss/services/security/sender_safety_service.dart';

const _own = {'my.example'};

AccountModel _account({AccountType type = AccountType.imap, String? ews, String? kind}) => AccountModel(
      id: 'a1',
      type: type,
      email: 'me@my.example',
      username: 'me',
      displayName: 'Я',
      imapServer: ews == null ? 'imap.my.example' : null,
      ewsUrl: ews,
      accountKind: kind,
      createdAt: DateTime(2027),
    );

EmailModel _mail(String from, {String? name, String? auth, String? html}) => EmailModel(
      id: 'm-$from-$name',
      accountId: 'a1',
      folderId: 'inbox',
      from: EmailAddress(email: from, displayName: name),
      to: const [EmailAddress(email: 'me@my.example')],
      subject: 'Тема',
      authResults: auth,
      bodyHtml: html,
      receivedAt: DateTime(2027),
    );

void main() {
  group('ответ почтового сервера', () {
    bool ok(String header, String from) => senderConfirmed(header, from, ownServers: _own);

    test('подтверждён: DMARC, а без него — DKIM или SPF того же домена', () {
      expect(ok('mx.my.example; dkim=pass header.i=@shop.example; spf=pass; dmarc=pass (p=REJECT) header.from=shop.example',
          'news@shop.example'), isTrue);
      expect(ok('mx.my.example; dkim=pass header.d=shop.example', 'news@shop.example'), isTrue);
      expect(ok('mx.my.example; spf=pass smtp.mailfrom=bounce@mail.shop.example', 'news@shop.example'), isTrue);
      expect(ok('mx.my.example; dkim=pass header.d="shop.example"', 'news@shop.example'), isTrue);
    });

    test('не подтверждён: провал, нет данных, чужой домен, чужой сервер', () {
      for (final h in [
        '',
        'none',
        'mx.my.example; spf=pass',
        'mx.my.example; dkim=pass; dmarc=fail',
        'mx.my.example; dkim=pass header.d=other.example',
        'mx.my.example; dkim=pass header.d=other.example; dmarc=pass header.from=other.example',
        'mx.my.example; dkim=pass header.d=shop.example; dmarc=fail header.from=shop.example',
        'mx.other.example; dmarc=pass header.from=shop.example',
      ]) {
        expect(ok(h, 'news@shop.example'), isFalse, reason: h);
      }
      expect(senderConfirmed(null, 'news@shop.example', ownServers: _own), isFalse);
    });

    test('значение в кавычках и комментарий — не проверка', () {
      for (final h in [
        'mx.my.example; spf=pass smtp.mailfrom="x@bank.example y"@other.example',
        'mx.my.example; spf=pass smtp.mailfrom="a; dmarc=pass header.from=bank.example"@other.example',
        r'mx.my.example; spf=pass smtp.mailfrom="a\"; dmarc=pass header.from=bank.example; x=\""@other.example',
        'mx.my.example; dkim=pass header.i="a@bank.example b"@other.example',
        'mx.my.example; spf=none (a; dmarc=pass header.from=bank.example) smtp.mailfrom=other.example',
        'mx.my.example; spf=none (a (b) ; dmarc=pass header.from=bank.example) smtp.mailfrom=other.example',
        'mx.my.example; spf=pass smtp.mailfrom="a; dmarc=pass header.from=bank.example',
      ]) {
        expect(ok(h, 'info@bank.example'), isFalse, reason: h);
        expect(bimiDmarcDomain(h, 'info@bank.example', ownServers: _own), isNull, reason: h);
      }
      // Скобка внутри кавычек не прячет настоящий провал.
      expect(
          SenderSafetyService.authFailure(
              'mx.my.example; spf=pass smtp.mailfrom="a("@other.example; dmarc=fail header.from=bank.example',
              'info@bank.example'),
          'DMARC');
    });

    test('заголовок без имени сервера — только у Exchange Online', () {
      const h = 'spf=pass (sender IP is 192.0.2.1) smtp.mailfrom=shop.example; dkim=pass (signature was verified) '
          'header.d=shop.example;dmarc=pass action=none header.from=shop.example;compauth=pass reason=100';
      final mail = _mail('news@shop.example', auth: h);
      final online = _account(type: AccountType.exchange, ews: 'https://outlook.office365.com/EWS/Exchange.asmx');
      final inHouse = _account(type: AccountType.exchange, ews: 'https://mail.my.example/EWS/Exchange.asmx');
      expect(SenderSafetyService.confirmed(online, mail), isTrue);
      expect(SenderSafetyService.confirmed(inHouse, mail), isFalse);
    });

    test('предупреждение: пересланное честное письмо — нет, подделка — да', () {
      const fail = SenderSafetyService.authFailure;
      expect(fail('mx.my.example; spf=softfail smtp.mailfrom=fwd.example; dkim=pass header.d=shop.example; '
          'dmarc=pass header.from=shop.example', 'news@shop.example'), isNull);
      expect(fail('mx.my.example; dkim=fail header.d=list.example; dkim=pass header.d=shop.example',
          'news@shop.example'), isNull);
      expect(fail('mx.my.example; spf=fail smtp.mailfrom=shop.example; dmarc=fail header.from=shop.example',
          'news@shop.example'), 'SPF, DMARC');
      expect(fail('spf=softfail', 'news@shop.example'), 'SPF');
      expect(fail('mx.my.example; spf=fail smtp.mailfrom=shop.example; dkim=pass header.d=other.example',
          'news@shop.example'), 'SPF');
      expect(fail(null, 'news@shop.example'), isNull);
      expect(fail('mx.my.example; none', 'news@shop.example'), isNull);
    });
  });

  group('имя и адрес', () {
    test('чужой адрес в имени — и со скрытыми или необычными знаками', () {
      for (final n in [
        'support@bank.example',
        'support\u200b@bank.example',
        'support@ba\u00adnk.example',
        'support＠bank．example',
        'support @ bank.example',
        '\u202esupport@bank.example',
      ]) {
        expect(SenderSafetyService.displayNameSpoof(n, 'x@other.example'),
            (found: 'support@bank.example', address: true), reason: Uri.encodeComponent(n));
      }
      expect(SenderSafetyService.displayNameSpoof('Пётр Иванов', 'x@other.example'), isNull);
    });

    test('известный домен в начале чужого', () {
      String? like(String d) => SenderSafetyService.lookalikeOf(d, SenderSafetyService.knownBrandDomains);
      expect(like('login.sberbank.ru.secure-pay.top'), 'sberbank.ru');
      expect(like('paypal.com.account.example'), 'paypal.com');
      expect(like('google.com.ru'), isNull, reason: 'отделение в стране');
      expect(like('online.sberbank.ru'), isNull);
      expect(like('notsberbank.ru.example'), isNull);
    });

    test('буквы других алфавитов в домене', () {
      const foreign = SenderSafetyService.foreignLetters;
      expect(foreign('οzon.ru'), isTrue, reason: 'греческая «ο»');
      expect(foreign('paypaĺ.com'), isTrue);
      expect(foreign('ozon.ru'), isFalse);
    });
  });

  group('ссылки', () {
    const bad = SenderSafetyService.linkMismatch;
    test('текст — один сайт, адрес — другой', () {
      for (final a in [
        '<a href="https://evil.example/x">www.bank.example</a>',
        "<a class='b' href='https://evil.example/x'>bank.example</a>",
        '<a href=https://evil.example/x>bank.example</a>',
        '<a href="//evil.example/x">https://bank.example/login</a>',
        '<a href="https&#58;//evil.example">bank&#46;example</a>',
        '<a href="https://bank.example@evil.example/">bank.example</a>',
        '<a href="https://evil.example/"><b>bank</b>.example</a>',
        '<a href="https://evil.example/">Вход на bank.example</a>',
      ]) {
        expect(bad(a), 'bank.example → evil.example'.replaceFirst('bank', a.contains('www.') ? 'www.bank' : 'bank'),
            reason: a);
      }
      expect(bad('<a href="https://evil.example/">почта.рф</a>'), 'почта.рф → evil.example');
    });
    test('честные ссылки', () {
      for (final a in [
        '<a href="https://bank.example/a">bank.example</a>',
        '<a href="https://click.bank.example/a">www.bank.example</a>',
        '<a href="https://evil.example/">Подробнее</a>',
        '<a href="mailto:info@bank.example">info@bank.example</a>',
        '<a href="https://xn--80a1acny.xn--p1ai/">почта.рф</a>',
        '<a href="https://bank.example/a">Вход на bank.example — личный кабинет</a>',
      ]) {
        expect(bad(a), isNull, reason: a);
      }
    });
  });

  group('имя контакта', () {
    late AppDatabase db;
    late ProviderContainer c;

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      c = ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      for (final (id, name, email, more) in [
        ('1', 'Иванов Пётр', 'ivanov@partner.example', null),
        ('2', 'Сидорова Анна', 'sidorova@my.example', 'anna@gmail.com'),
        ('3', 'Сбербанк', 'info@sberbank.ru', null),
        ('4', 'Ольга Ким', 'olga.kim@gmail.com', null),
      ]) {
        await db.into(db.contacts).insert(ContactsCompanion.insert(
            id: id, email: email, displayName: name, accountId: const Value('a1'), additionalEmails: Value(more)));
      }
    });
    tearDown(() async {
      c.dispose();
      await db.close();
    });

    Future<SafetyLevel?> level(String name, String from, {String? kind}) async {
      final r = await c.read(senderSafetyServiceProvider).analyze(_account(kind: kind), _mail(from, name: name));
      return r.signals.where((s) => s.reason == SafetyReason.contactImpersonation).firstOrNull?.level;
    }

    test('имя контакта с чужого адреса — в любом регистре, порядке слов и буквах', () async {
      for (final n in ['Иванов Пётр', 'иванов петр', 'Пётр Иванов', 'Ивaнoв Пётр', 'Иванов\u200b Пётр']) {
        expect(await level(n, 'ivanov.p@gmail.com'), SafetyLevel.warning, reason: n);
      }
      expect(await level('Ольга Ким', 'olga.kim77@gmail.com'), SafetyLevel.warning, reason: 'gmail.com — не организация');
    });

    test('коллега с чужого адреса в рабочем ящике — признак фишинга', () async {
      expect(await level('Сидорова Анна', 'sidorova@other.example', kind: 'work'), SafetyLevel.danger);
      expect(await level('Иванов Пётр', 'ivanov@other.example', kind: 'work'), SafetyLevel.warning);
    });

    test('сам контакт, его второй адрес, та же организация, сама служба — нет', () async {
      expect(await level('Иванов Пётр', 'Ivanov@partner.example'), isNull);
      expect(await level('Иванов Пётр', 'p.ivanov@mail.partner.example'), isNull);
      expect(await level('Сидорова Анна', 'anna@gmail.com'), isNull);
      expect(await level('Сбербанк', 'noreply@sber.ru'), isNull);
      expect(await level('Петрова Мария', 'x@other.example'), isNull);
    });
  });
}

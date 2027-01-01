// Адреса с доменом «xn--…» (01.01.2027): человеку — буквами, но только когда
// кириллица не может изображать латиницу.

import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/services/mail/own_addresses.dart';

void main() {
  String wire(String domain) => asciiDomainOf('x@$domain').substring(2);

  test('кириллическая зона — буквами, туда и обратно', () {
    for (final d in [
      'почта.рф', 'президент.рф', 'mail.почта.рф', 'пример-2.рф', 'магазин.москва', 'ёлка.рус', 'їжак.укр', //
      'оченьдлинноеимядоменадляпроверки.рф',
    ]) {
      expect(wire(d), contains('xn--'));
      expect(readableDomain(wire(d)), d);
      expect(readableAddress('Ivan@${wire(d)}'), 'Ivan@$d');
    }
    expect(readableDomain('XN--80A1ACNY.XN--P1AI'), 'почта.рф');
  });

  test('может изображать латиницу — как пришло', () {
    for (final d in ['аррӏе.com', 'раураӏ.com', 'почтa.рф', 'bücher.example', 'пример.com', 'почта.xn--p1ai.com']) {
      expect(readableDomain(wire(d)), wire(d), reason: d);
    }
  });

  test('испорченная запись — как пришло', () {
    for (final d in ['xn--.xn--p1ai', 'xn--80a1acn.xn--p1ai', 'xn--99999999.xn--p1ai', 'xn--a_b.xn--p1ai', 'xn--abc-.xn--p1ai']) {
      expect(readableDomain(d), anyOf(d, isNot(contains('xn--'))));
      final shown = readableDomain(d);
      if (shown != d) expect(wire(shown), d);
    }
    expect(readableDomain('xn--${'a' * 200}.xn--p1ai'), startsWith('xn--'));
    expect(readableAddress('без собаки'), 'без собаки');
  });

  test('подпись адресата', () {
    const mail = 'ivan@xn--80a1acny.xn--p1ai';
    expect(const EmailAddress(email: mail).label, 'ivan@почта.рф');
    expect(const EmailAddress(email: mail, displayName: mail).label, 'ivan@почта.рф');
    expect(const EmailAddress(email: mail, displayName: 'Иван').label, 'Иван');
    expect(const EmailAddress(email: mail).toMap()['email'], mail, reason: 'хранится и отправляется прежний');
  });

  test('свой ящик узнаётся в обоих видах', () {
    final a = AccountModel(
        id: 'a', type: AccountType.imap, email: 'ivan@почта.рф', displayName: '', username: '', createdAt: DateTime(2027));
    expect(OwnAddresses.isMine(a, 'Ivan@xn--80a1acny.xn--p1ai'), isTrue);
    expect(OwnAddresses.isMine(a, 'ivan@почта.рф'), isTrue);
    expect(OwnAddresses.isMine(a, 'petr@почта.рф'), isFalse);
    expect(OwnAddresses.domains(a), {'почта.рф', 'xn--80a1acny.xn--p1ai'});
  });
}

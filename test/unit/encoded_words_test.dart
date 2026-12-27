// Имена из заголовков, где шлюз разрезал закодированное слово переносом
// (замечание владельца 12.11.2026: «Олег Рябини? ?utf8?QD0=BD?=»).

import 'dart:convert';

import 'package:enough_mail/enough_mail.dart' show MailCodec;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/encoded_words.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/services/contacts/mail_contacts_service.dart';

void main() {
  const q = '=D0=9E=D0=BB=D0=B5=D0=B3_=D0=A0=D1=8F=D0=B1=D0=B8=D0=BD=D0=B8';

  test('слово Q, разрезанное между «?» и «=» конца: как отдаёт разбор почты и как было на экране', () {
    // Так сервер IMAP отдаёт имя, а библиотека его раскодирует.
    final parsed = MailCodec.decodeHeader('=?utf8?Q?$q? = =?utf8?Q?=D0=BD?=')!;
    expect(parsed, isNot('Олег Рябинин'), reason: 'сама библиотека такое не собирает');
    expect(repairEncodedWordText(parsed), 'Олег Рябинин');
    // Как на снимке владельца (после чистки имени — без «=» и с одним пробелом).
    expect(repairEncodedWordText('Олег Рябини? ?utf8?QD0=BD?='), 'Олег Рябинин');
    expect(repairedDisplayName('Олег Рябини?  =?utf8?QD0=BD?='), 'Олег Рябинин');
    // Продолжение из нескольких букв и латиницы.
    expect(repairEncodedWordText('Иванов Ив?  =?utf-8?QD0=B0=D0=BD_Jr?='), 'Иванов Иван Jr');
  });

  test('соседние слова B и Q — без лишнего пробела; буква, разрезанная между словами, цела (26.12.2026)', () {
    String b(List<int> x) => '=?UTF-8?B?${base64Encode(x)}?=';
    const q = '=?utf-8?Q?=D0=B2=D0=BE=D1=80?=';
    final w = utf8.encode('Договор');
    expect(decodeEncodedWords('${b(w.sublist(0, 8))} $q'), 'Договор');
    expect(decodeEncodedWords('Re: ${b(w.sublist(0, 7))}  ${b(w.sublist(7))} и срок'), 'Re: Договор и срок');
    expect(decodeEncodedWords('=?koi8-r?B?5M/Hz9fP0g==?= $q'), 'Договорвор');
    // Пробел в самом слове и вокруг обычного текста — на месте.
    expect(decodeEncodedWords('=?utf-8?Q?Re=3A_a?= b =?utf-8?Q?c?='), 'Re: a b c');
    expect(decodeEncodedWords('Просто тема'), 'Просто тема');
  });

  test('обычный текст и целые имена не меняются', () {
    for (final s in ['Олег Рябинин', 'Что нового? Отвечаю', 'a = b? да', "'aho@firm.example'", 'Тест?=', '']) {
      expect(repairEncodedWordText(s), s);
    }
    expect(repairedDisplayName(null), isNull);
    expect(repairedDisplayName('Вера Белова'), 'Вера Белова');
  });

  test('слово разрезано посреди буквы или не собирается — имени нет', () {
    final midChar = MailCodec.decodeHeader('=?utf8?Q?$q=D0? = =?utf8?Q?=BD?=')!;
    expect(repairedDisplayName(midChar), isNull);
    expect(repairedDisplayName('Имя =?utf8?Q?=D0'), isNull, reason: 'остаток слова — не имя');
    expect(repairedDisplayName('Имя ?koi8-r?Bxx?='), isNull);
    expect(hasEncodedWordLeftovers('Олег Рябини? ?utf8?QD0=BD?='), isTrue);
    expect(hasEncodedWordLeftovers('Олег Рябинин'), isFalse);
  });

  test('кодировка B с разорванным концом слова', () {
    // enough_mail 2.1 на таком слове падал (FormatException), и строка
    // приходила нераскодированной. 3.0 раскодирует его терпимо, но конец
    // имени теряет («Олег Рябини») — из такой строки его не вернуть.
    // Нераскодированная строка (файл .eml, сохранённое раньше в базе)
    // собирается и читается.
    const raw = '=?utf-8?B?0J7Qu9C10LMg0KDRj9Cx0LjQvdC4? = =?utf-8?B?0L0=?=';
    expect(MailCodec.decodeHeader(raw), 'Олег Рябини');
    expect(repairEncodedWordText(raw), 'Олег Рябинин');
    expect(repairedDisplayName(raw), 'Олег Рябинин');
    // Не собирается — без имени, а не мусором.
    expect(repairedDisplayName('=?utf-8?B?0J7Qu9C1? x =?utf-8?B?0L0=?='), isNull);
  });

  test('сохранённые получатели письма читаются с восстановленным именем', () {
    final a = EmailAddress.fromMap(const {'email': 'o@example.ru', 'displayName': 'Олег Рябини?  =?utf8?QD0=BD?='});
    expect(a.displayName, 'Олег Рябинин');
    expect(EmailAddress.fromMap(const {'email': 'o@example.ru', 'name': 'Вера'}).displayName, 'Вера');
    expect(EmailAddress.fromMap(const {'email': 'o@example.ru'}).displayName, isNull);
  });

  test('в контакты из переписки такое имя не попадает', () {
    expect(MailContactsService.usableName('Олег Рябини? ?utf8?QD0=BD?='), isFalse);
    expect(MailContactsService.usableName('Олег Рябинин'), isTrue);
  });
}

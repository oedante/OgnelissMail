// Удаление и перенос письма, найденного серверным поиском ActiveSync
// (журнал владельца 20.12.2026): у такого письма только LongId, а MoveItems
// требует ServerId папки. Перенос уходил с папкой «поиск», сервер отвечал
// Status=5, и удаление повторялось при каждом проходе очереди. Теперь письмо
// находится в своей папке командой Find — по теме, отправителю и дате.
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart' show EasFindHit;
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';

void main() {
  const hits = [
    EasFindHit(
        serverId: '5:1', collectionId: '5', subject: 'Re: План', from: 'Коллега <colleague@corp.example>',
        dateReceived: '2026-12-20T10:00:00.000Z'),
    EasFindHit(
        serverId: '5:2', collectionId: '5', subject: 'План', from: 'Другой <other@corp.example>',
        dateReceived: '2026-12-20T10:00:30.000Z'),
    EasFindHit(
        serverId: '5:3', collectionId: '5', subject: 'План', from: 'Коллега <colleague@corp.example>',
        dateReceived: '2026-12-18T10:00:00.000Z'),
    EasFindHit(
        serverId: '5:4', collectionId: '5', subject: '  план ', from: 'Коллега <colleague@corp.example>',
        dateReceived: '2026-12-20T10:01:00.000Z'),
  ];

  test('то самое письмо: тема, отправитель и дата', () {
    final h = MailEngineService.pickSearchHit(hits,
        subject: 'План', fromEmail: 'colleague@corp.example', receivedAt: DateTime.utc(2026, 12, 20, 10));
    expect(h?.serverId, '5:4', reason: 'тема без учёта регистра и пробелов; «Re: План» и письмо другого дня — не то');
  });

  test('не нашлось — null (изменение остаётся на телефоне, без повторов очереди)', () {
    expect(
        MailEngineService.pickSearchHit(hits,
            subject: 'Отчёт', fromEmail: 'colleague@corp.example', receivedAt: DateTime.utc(2026, 12, 20, 10)),
        isNull);
    expect(
        MailEngineService.pickSearchHit(hits,
            subject: 'План', fromEmail: 'boss@corp.example', receivedAt: DateTime.utc(2026, 12, 20, 10)),
        isNull);
  });
}

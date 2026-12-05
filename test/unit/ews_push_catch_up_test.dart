// Диагностика 03.12.2026: поток push EWS рвался сотни раз за день, и после
// каждой переподписки 70 папок вставали в очередь по одной — ящик
// проверялся без остановки. Теперь после перерыва — проверка ящика целиком
// не чаще раза в 10 минут, чаще — только «Входящие».
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/sync/imap_push_service.dart';

void main() {
  test('Проверка ящика после перерыва push EWS — не чаще раза в 10 минут', () {
    final now = DateTime(2026, 12, 3, 16, 19);
    expect(ImapPushService.ewsFullCatchUp(null, now), isTrue, reason: 'первый перерыв');
    expect(ImapPushService.ewsFullCatchUp(now.subtract(const Duration(minutes: 2)), now), isFalse);
    expect(ImapPushService.ewsFullCatchUp(now.subtract(const Duration(minutes: 10)), now), isTrue);
  });
}

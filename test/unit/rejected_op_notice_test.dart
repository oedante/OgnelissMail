// Решение владельца 05.12.2026 (HANDOFF 4.5): «Изменение не применено на
// сервере» — пользователю только когда может пропасть введённое им. Отметки,
// перенос и удаление откатываются к состоянию сервера — только журнал
// (диагностика 03.12: Exchange не принимал отметки, уведомления — десятками).
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/sync/sync_service.dart';

void main() {
  test('отметки, перенос и удаление — без уведомления', () {
    for (final t in ['mark_read', 'flag', 'move', 'delete', 'delete_task']) {
      expect(SyncService.rejectedOpNeedsNotice(t), isFalse, reason: t);
    }
  });

  test('правка задачи или контакта — уведомление остаётся', () {
    expect(SyncService.rejectedOpNeedsNotice('upsert_task'), isTrue);
    expect(SyncService.rejectedOpNeedsNotice('upsert_contact'), isTrue);
  });
}

// flutter_secure_storage 11 (20.12.2026): данные, которые версия 10 не
// перенесла, не читаются. Проверка при запуске (SecureStorageService.
// checkUpgrade) ставит отметку, и после первого кадра человек видит, что
// ящики нужно добавить заново; отметка показывается один раз.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SharedPreferences> prefs() async {
    SharedPreferences.setMockInitialValues({});
    return SharedPreferences.getInstance();
  }

  test('всё в порядке — отметки нет', () async {
    final p = await prefs();
    await SecureStorageService.recordUpgradeStatus(p, const SecureStorageUpgradeStatus(state: SecureStorageUpgradeState.ok));
    expect(await SecureStorageService.takeLostNotice(p), isFalse);
  });

  test('проверить без запроса отпечатка нельзя — не потеря, отметки нет', () async {
    final p = await prefs();
    await SecureStorageService.recordUpgradeStatus(
        p,
        const SecureStorageUpgradeStatus(
            state: SecureStorageUpgradeState.unknown, reason: SecureStorageUpgradeReason.authenticationRequired));
    expect(await SecureStorageService.takeLostNotice(p), isFalse);
  });

  for (final state in [SecureStorageUpgradeState.legacyDataUnreadable, SecureStorageUpgradeState.legacyDataDiscarded]) {
    test('${state.name} — сообщение один раз', () async {
      final p = await prefs();
      await SecureStorageService.recordUpgradeStatus(
          p,
          SecureStorageUpgradeStatus(
              state: state, reason: SecureStorageUpgradeReason.removedCipher, entryCount: 12, willDiscardOnNextAccess: true));
      expect(await SecureStorageService.takeLostNotice(p), isTrue);
      expect(await SecureStorageService.takeLostNotice(p), isFalse, reason: 'показали — отметка снята');
    });
  }

  test('не Android — проверка ничего не делает', () async {
    final p = await prefs();
    await SecureStorageService.checkUpgrade(p);
    expect(p.getKeys(), isEmpty);
  });
}

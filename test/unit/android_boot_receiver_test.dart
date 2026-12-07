// Push сразу после загрузки телефона и обновления приложения (07.12.2026).
// Приёмник загрузки убирали в 1.6.12: службу типа dataSync Android 15 не
// разрешает запускать из BOOT_COMPLETED. С 2.0.0 тип службы — specialUse, и
// приёмник вернулся. Тест сторожит оба условия: вернут тип dataSync (или
// добавят его) — приёмник надо убрать снова, иначе служба при загрузке
// упадёт с ForegroundServiceStartNotAllowedException.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const dir = 'android/app/src/main/kotlin/com/ogneliss/mail';
  final manifest = File('android/app/src/main/AndroidManifest.xml').readAsStringSync();

  String block(String name) {
    final start = manifest.indexOf('android:name="$name"');
    expect(start, greaterThan(0), reason: '$name нет в манифесте');
    final open = manifest.lastIndexOf('<', start);
    final tag = manifest.substring(open + 1, manifest.indexOf(RegExp(r'[\s>]'), open + 1));
    return manifest.substring(open, manifest.indexOf('</$tag>', start) + tag.length + 3);
  }

  test('приёмник загрузки: BOOT_COMPLETED и MY_PACKAGE_REPLACED, не экспортирован', () {
    final r = block('.SyncBootReceiver');
    expect(r, contains('android:exported="false"'));
    expect(r, contains('android.intent.action.BOOT_COMPLETED'));
    expect(r, contains('android.intent.action.MY_PACKAGE_REPLACED'));
    // До разблокировки настройки приложения не читаются — не directBootAware.
    expect(r.contains('directBootAware'), isFalse);
    expect(r.contains('LOCKED_BOOT_COMPLETED'), isFalse);
    expect(manifest, contains('android.permission.RECEIVE_BOOT_COMPLETED'));
  });

  test('служба почты — только specialUse (dataSync из загрузки запрещён)', () {
    final s = block('.SyncForegroundService');
    expect(s, contains('android:foregroundServiceType="specialUse"'));
    expect(s.contains('dataSync'), isFalse);
    final src = File('$dir/SyncForegroundService.kt').readAsStringSync();
    expect(src, contains('ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE'));
    expect(src.contains('FOREGROUND_SERVICE_TYPE_DATA_SYNC'), isFalse);
  });

  test('загрузка поднимает службу тем же путём, что восстановление push', () {
    final src = File('$dir/SyncHeartbeat.kt').readAsStringSync();
    expect(src, contains('class SyncBootReceiver'));
    expect(src, contains('Intent.ACTION_BOOT_COMPLETED -> SyncHeartbeat.BOOT'));
    expect(src, contains('Intent.ACTION_MY_PACKAGE_REPLACED -> SyncHeartbeat.UPDATED'));
    // Только когда push нужен (флаг пишет приложение, bg_push_service).
    final onBoot = src.substring(src.indexOf('fun onBoot('), src.indexOf('fun onStandbyAlarm('));
    expect(onBoot, contains('if (!pushWanted(context))'));
    expect(onBoot, contains('startCheck(context, why)'));
    final svc = File('$dir/SyncForegroundService.kt').readAsStringSync();
    expect(svc, contains('restorePush(why)'));
  });
}

// test/unit/backup_service_test.dart
// Резервная копия: файл открывается только верным паролем, служебные ключи
// (DeviceId Exchange, токены синхронизации) не переносятся, ящик без
// пароля в копии просит войти, подписи и заметки с телефона возвращаются.

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/services/backup/backup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/temp_dir.dart';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('ogneliss_backup_test');
  });

  tearDown(() async {
    try {
      await dir.remove();
    } catch (_) {}
  });

  test('состояние загрузки почты — служебное, настройки — нет', () {
    for (final k in [
      'imap_state:a:INBOX', 'imap_all:a:INBOX', 'imap_gap_more:a:INBOX', 'imap_hist:a:INBOX', 'sync_period:a:f',
      'ews_prime_a_f', 'ews_meetings_filled:a', 'eassession_me@example.com', 'graph_state_a', 'contactsfull_req_a',
      'offline_cleanup_a', 'push_wake_token', 'send_inflight', 'draft_editing',
    ]) {
      expect(BackupService.isServiceKey(k), isTrue, reason: k);
    }
    for (final k in ['s_locale', 's_mark_sync', 'push_wake_enabled', 'push_wake_interval', 'account_label_a',
        'attach_limit_a', 'evt_resp:a:1', 'peek_buttons_row', 'drawer_pinned']) {
      expect(BackupService.isServiceKey(k), isFalse, reason: k);
    }
  });

  test('копия: пароль, состав, восстановление на «новом телефоне»', () async {
    final db1 = AppDatabase.forTesting(NativeDatabase(File('${dir.path}/a.db')));
    await db1.into(db1.accounts).insert(AccountsCompanion.insert(
          id: 'a1',
          type: 7,
          email: 'me@example.com',
          displayName: 'Я',
          username: 'me@example.com',
          createdAt: DateTime(2026, 1, 1),
          sortOrder: const Value(3),
        ));
    await db1.into(db1.signatures).insert(SignaturesCompanion.insert(
          id: 's1', name: 'Работа', htmlContent: '<p>С уважением</p>', plainContent: 'С уважением'));
    await db1.into(db1.notes).insert(NotesCompanion.insert(
          id: 'n1', title: const Value('Список'), createdAt: DateTime(2026, 2, 1), modifiedAt: DateTime(2026, 2, 1)));
    await db1.into(db1.notes).insert(NotesCompanion.insert(
          id: 'n2', serverId: const Value('srv'), createdAt: DateTime(2026, 2, 1), modifiedAt: DateTime(2026, 2, 1)));

    SharedPreferences.setMockInitialValues({
      's_locale': 'ru',
      's_mail_control': true,
      'eas_device_id_a1': 'DEVICE',
      'synctok_mail_a1_INBOX': 'tok',
      'imap_state:a1:INBOX': '{"v":1,"min":1,"max":900,"d":1,"days":0}',
      'imap_all:a1:INBOX': true,
      'imap_gap:a1:INBOX': 0,
      'reminder_scheduled_sig': 'x',
      'app_pin_set': true,
      'focus_vips': <String>['boss@example.com'],
    });
    var prefs = await SharedPreferences.getInstance();

    final bytes = await BackupService.create(
      db: db1,
      prefs: prefs,
      secure: SecureStorageService(),
      passphrase: 'correct horse',
      includeSecrets: false,
      appVersion: '1.5.0',
      // Меньше итераций, как в archive_test: 150 000 в отладочном режиме
      // тестов на Windows не укладывались в 30 с (13.12.2026).
      iterations: 1000,
    );
    await db1.close();
    // Число итераций — в файле копии: копия открывается с ним же.
    final kdf = (jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>)['kdf'] as Map<String, dynamic>;
    expect(kdf['iter'], 1000);
    expect(kdf['alg'], 'pbkdf2-hmac-sha256');
    expect(BackupService.kdfIterations, 150000, reason: 'у копий приложения — 150 000');

    // Неверный пароль — понятная ошибка, а не падение.
    await expectLater(
      BackupService.open(bytes, 'wrong pass'),
      throwsA(isA<BackupException>().having((e) => e.key, 'key', 'backupErrPassword')),
    );
    // Не файл копии.
    await expectLater(
      BackupService.open(Uint8List.fromList('hello'.codeUnits), 'x'),
      throwsA(isA<BackupException>().having((e) => e.key, 'key', 'backupErrFormat')),
    );

    final payload = await BackupService.open(bytes, 'correct horse');
    // Отметка «папка IMAP уже загружена» без самих писем оставляла новый
    // телефон без старой почты (26.12.2026).
    expect((payload['settings'] as Map).keys, isNot(contains(startsWith('imap_'))));
    // Копия, сделанная до 26.12.2026, такие отметки содержит — при
    // восстановлении они пропускаются.
    (payload['settings'] as Map)['imap_state:a1:INBOX'] = {'t': 's', 'v': '{"v":1}'};

    // «Новый телефон»: пустая база и настройки.
    final db2 = AppDatabase.forTesting(NativeDatabase(File('${dir.path}/b.db')));
    SharedPreferences.setMockInitialValues({'drawer_quick_new_user': true, 'drawer_favorites_merged_v1': true});
    prefs = await SharedPreferences.getInstance();
    final report = await BackupService.restore(
      payload: payload,
      db: db2,
      prefs: prefs,
      secure: SecureStorageService(),
    );

    expect(report.accountsAdded, 1);
    expect(report.accountsSkipped, 0);
    expect(report.signatures, 1);
    expect(report.notes, 1); // только заметка без serverId
    expect(report.withSecrets, isFalse);

    final acc = await (db2.select(db2.accounts)..where((a) => a.id.equals('a1'))).getSingle();
    expect(acc.email, 'me@example.com');
    expect(acc.sortOrder, 3);
    expect(acc.authFailedAt, isNotNull); // без пароля — попросит войти

    expect(prefs.getString('s_locale'), 'ru');
    expect(prefs.getBool('s_mail_control'), isTrue);
    expect(prefs.getStringList('focus_vips'), ['boss@example.com']);
    expect(prefs.containsKey('eas_device_id_a1'), isFalse);
    expect(prefs.containsKey('synctok_mail_a1_INBOX'), isFalse);
    expect(prefs.containsKey('imap_state:a1:INBOX'), isFalse);
    expect(prefs.containsKey('reminder_scheduled_sig'), isFalse, reason: 'иначе напоминания не поставятся');
    expect(prefs.containsKey('app_pin_set'), isFalse, reason: 'сам PIN-код в копию не входит');

    expect(prefs.containsKey('drawer_quick_new_user'), isFalse, reason: 'восстановил копию — не новичок');
    expect(prefs.containsKey('drawer_favorites_merged_v1'), isFalse,
        reason: 'в копии меню прежнего вида — перенести ещё раз');

    // Повторное восстановление: ящик уже есть — не дублируется.
    final again = await BackupService.restore(
      payload: payload,
      db: db2,
      prefs: prefs,
      secure: SecureStorageService(),
    );
    expect(again.accountsAdded, 0);
    expect(again.accountsSkipped, 1);
    expect(again.notes, 0);
    await db2.close();
  });
}

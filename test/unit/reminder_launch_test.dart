// test/unit/reminder_launch_test.dart
// 2.7.23 (журнал владельца 17.12.2026, рывки в первые секунды после
// запуска): при каждом запуске перевыставлялись все напоминания о встречах,
// а значок ящика уходил в плагин уведомлений байтами — его строка
// настроек разрасталась до мегабайт и читалась целиком на главном потоке
// при каждой постановке.
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/notifications/notification_service.dart';
import 'package:ogneliss/services/notifications/reminder_scheduler_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/temp_dir.dart';

class _Notifications extends NotificationService {
  int scheduled = 0;
  int cancelled = 0;

  @override
  Future<void> scheduleEventReminder({
    required int id,
    required String title,
    required String body,
    required DateTime when,
    String? payload,
    bool canJoin = false,
    bool alarmClock = true,
    String? mailbox,
    Uint8List? mailboxIcon,
  }) async {
    scheduled++;
  }

  @override
  Future<void> cancelScheduled(int id) async {
    cancelled++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('значок ящика в отложенном уведомлении — файлом', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('ogn_icons'));
    tearDown(() => dir.removeSync());

    test('один файл на содержимое; путь вместо байтов', () async {
      final a = Uint8List.fromList(List.generate(500, (i) => i % 251));
      final b = Uint8List.fromList(List.generate(500, (i) => (i * 7) % 251));
      final x = await NotificationService.scheduledIcon(a, dir: dir);
      final y = await NotificationService.scheduledIcon(a, dir: dir);
      final z = await NotificationService.scheduledIcon(b, dir: dir);
      expect(x, isA<FilePathAndroidBitmap>());
      expect(x!.data, y!.data, reason: 'тот же значок — тот же файл');
      expect(z!.data, isNot(x.data));
      expect(File(x.data as String).readAsBytesSync(), a);
      expect(dir.listSync().whereType<File>().length, 2);
      expect(await NotificationService.scheduledIcon(null, dir: dir), isNull);
      expect(await NotificationService.scheduledIcon(Uint8List(0), dir: dir), isNull);
    });

    test('старые значки убираются, свежие остаются', () async {
      final old = File('${dir.path}/old.png')..writeAsBytesSync([1, 2, 3]);
      old.setLastModifiedSync(DateTime.now().subtract(NotificationService.iconKeep + const Duration(days: 1)));
      final fresh = File('${dir.path}/fresh.png')..writeAsBytesSync([4, 5, 6]);
      await NotificationService.pruneIcons(dir);
      expect(old.existsSync(), isFalse);
      expect(fresh.existsSync(), isTrue);
    });
  });

  group('запуск приложения', () {
    late AppDatabase db;
    late _Notifications n;
    late ReminderSchedulerService s;
    final onScreen = ReminderSchedulerService.onScreen;
    final osCheck = ReminderSchedulerService.osCheck;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      ReminderSchedulerService.onScreen = () => false;
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: AccountType.imap.index, email: 'me@example.com', displayName: 'Me',
          username: 'me@example.com', createdAt: DateTime(2026)));
      final now = DateTime.now();
      for (var i = 0; i < 6; i++) {
        final st = now.add(Duration(days: 1, hours: i));
        await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
            id: 'ev$i', accountId: 'a1', title: 'Встреча $i', startTime: st,
            endTime: st.add(const Duration(hours: 1)), createdAt: now));
      }
      n = _Notifications();
      s = ReminderSchedulerService(db, n);
      await s.rescheduleAll(force: true);
      expect(n.scheduled, 6);
      n.scheduled = 0;
    });

    tearDown(() async {
      ReminderSchedulerService.onScreen = onScreen;
      ReminderSchedulerService.osCheck = osCheck;
      await db.close();
    });

    test('ОС напоминания не снимала (смахивание) — заново ничего', () async {
      var asked = 0;
      ReminderSchedulerService.osCheck = () async {
        asked++;
        return (lost: false, why: 'смахивание');
      };
      await s.rescheduleAll(atLaunch: true);
      expect(asked, 1);
      expect(n.scheduled, 0);
      expect(n.cancelled, 0);
    });

    test('могла снять («Остановить», перезапуск после остановки) — все заново', () async {
      ReminderSchedulerService.osCheck = () async => (lost: true, why: 'остановлено');
      await s.rescheduleAll(atLaunch: true);
      expect(n.scheduled, 6);
    });

    test('обычный проход после синхронизации систему не спрашивает', () async {
      var asked = 0;
      ReminderSchedulerService.osCheck = () async {
        asked++;
        return (lost: true, why: '');
      };
      await s.rescheduleAll();
      expect(asked, 0);
      expect(n.scheduled, 0);
    });

    test('запуск во время идущего прохода — проверка в следующем', () async {
      var asked = 0;
      ReminderSchedulerService.osCheck = () async {
        asked++;
        return (lost: true, why: 'остановлено');
      };
      final a = s.rescheduleAll();
      final b = s.rescheduleAll(atLaunch: true);
      await Future.wait([a, b]);
      expect(asked, 1);
      expect(n.scheduled, 6);
    });
  });
}

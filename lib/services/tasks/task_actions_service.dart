// lib/services/tasks/task_actions_service.dart
// Операции над задачами — одни для экрана «Напоминания», уведомлений
// («Выполнено» в шторке) и календаря. Раньше логика жила в экране: кнопка
// уведомления ничего не делала, а удаление шло от имени АКТИВНОГО ящика, а не
// того, чья задача.
//
// Каждая правка: локальная база → напоминания в ОС → сервер (ActiveSync/EWS),
// при сбое сети — офлайн-очередь (иначе правку перезаписал бы следующий синк).

import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:uuid/uuid.dart';

import '../../core/logging/app_logger.dart';
import '../../data/database/app_database.dart';
import '../../data/models/account_model.dart';
import '../../data/models/task_model.dart';
import '../../data/providers/database_provider.dart';
import '../../features/mail/providers/mail_providers.dart';
import '../mail/dav/dav_pim_service.dart' show DavChanged;
import '../mail/engine/mail_engine_service.dart';
import '../notifications/reminder_scheduler_service.dart';
import '../sync/sync_service.dart';
import '../../core/utils/just_added.dart';

final taskActionsProvider = Provider<TaskActionsService>((ref) => TaskActionsService(ref));

/// Увеличивается после любой правки задач — экраны пересчитывают списки.
final tasksRevisionProvider = StateProvider<int>((ref) => 0);

class TaskActionsService {
  final Ref _ref;
  TaskActionsService(this._ref);

  AppDatabase get _db => _ref.read(databaseProvider);

  Future<Task?> _row(String accountId, String id) =>
      (_db.select(_db.tasks)..where((t) => t.id.equals(id) & t.accountId.equals(accountId)))
          .getSingleOrNull();

  void _bump() {
    try {
      _ref.read(tasksRevisionProvider.notifier).state++;
    } catch (_) {}
  }

  /// Создать задачу. Возвращает её id (после выгрузки на сервер он может
  /// смениться на серверный — экран получит его со следующим списком).
  Future<String> create({
    required String accountId,
    required String title,
    String? description,
    DateTime? dueDate,
    DateTime? reminderAt,
    int repeat = TaskRepeat.none,
    bool important = false,
    TaskPriority priority = TaskPriority.normal,
    String? linkedEmailId,
    String? linkedEmailSubject,
  }) async {
    final id = const Uuid().v4();
    JustAdded.mark(Added.task, '$accountId|$id');
    await _db.into(_db.tasks).insert(TasksCompanion.insert(
          id: id,
          accountId: accountId,
          title: title,
          description: Value(description),
          createdAt: DateTime.now(),
          dueDate: Value(dueDate),
          reminderAt: Value(reminderAt),
          isRecurring: Value(repeat != TaskRepeat.none),
          recurrenceDays: Value(repeat == TaskRepeat.none ? null : repeat),
          isFlagged: Value(important),
          priority: Value(priority.index),
          linkedEmailId: Value(linkedEmailId),
          linkedEmailSubject: Value(linkedEmailSubject),
        ));
    await _afterChange(accountId, id);
    return id;
  }

  /// Записать изменения полей задачи.
  Future<void> update(String accountId, String id, TasksCompanion changes) async {
    await (_db.update(_db.tasks)..where((t) => t.id.equals(id) & t.accountId.equals(accountId)))
        .write(changes);
    await _afterChange(accountId, id);
  }

  /// Перенести задачу на день [day] или снять срок (null) — карточка задачи
  /// по удержанию: «Сегодня», «Завтра», «На следующей неделе», «Дата…»,
  /// «Без срока» (решение владельца 09.11.2026). Время срока и напоминания
  /// переезжает на новый день, если оно ещё впереди; иначе — день без
  /// времени и без напоминания: перенесённая на сегодня просроченная задача
  /// не должна тут же снова стать просроченной.
  Future<void> reschedule(String accountId, String id, DateTime? day) async {
    final row = await _row(accountId, id);
    if (row == null) return;
    final plan = TaskReschedule.plan(
        due: row.dueDate?.toLocal(), reminder: row.reminderAt?.toLocal(), day: day, now: DateTime.now());
    await update(accountId, id, TasksCompanion(dueDate: Value(plan.due), reminderAt: Value(plan.reminder)));
  }

  /// Отметить выполненной (или вернуть в работу). У повторяющейся задачи
  /// «выполнено» переносит срок и напоминание на следующий раз — как в
  /// Outlook и Microsoft To Do; отметка о выполнении остаётся в журнале.
  Future<void> setDone(String accountId, String id, bool done) async {
    final row = await _row(accountId, id);
    if (row == null) return;
    final task = taskFromRow(row);
    if (done && task.isRepeating && (task.dueDate != null || task.reminderAt != null)) {
      final rule = task.repeatDays!;
      final base = task.dueDate ?? task.reminderAt!;
      var nextDue = TaskRepeat.next(base.toLocal(), rule);
      // Просроченную серию двигаем до будущего, а не на один шаг.
      final now = DateTime.now();
      var guard = 0;
      while (nextDue.isBefore(now) && guard++ < 400) {
        nextDue = TaskRepeat.next(nextDue, rule);
      }
      DateTime? nextReminder;
      if (task.reminderAt != null) {
        final shift = nextDue.difference(base.toLocal());
        nextReminder = task.reminderAt!.toLocal().add(shift);
      }
      // Подзадачи начинаются заново.
      final subs = [for (final s in task.subtasks) s.copyWith(done: false)];
      await update(accountId, id, TasksCompanion(
        dueDate: Value(task.dueDate == null ? null : nextDue),
        reminderAt: Value(nextReminder),
        subtasksJson: Value(subs.isEmpty ? row.subtasksJson : encodeSubtasks(subs)),
        status: Value(TaskStatus.pending.index),
        completedAt: const Value(null),
      ));
      return;
    }
    await update(accountId, id, TasksCompanion(
      status: Value((done ? TaskStatus.completed : TaskStatus.pending).index),
      completedAt: Value(done ? DateTime.now() : null),
      progress: Value(done ? 100 : (row.progress >= 100 ? 0 : row.progress)),
    ));
  }

  Future<void> toggleImportant(String accountId, String id) async {
    final row = await _row(accountId, id);
    if (row == null) return;
    await update(accountId, id, TasksCompanion(isFlagged: Value(!row.isFlagged)));
  }

  /// Задача есть на сервере: созданная локально и ещё не выгруженная (uuid)
  /// там отсутствует.
  static bool _onServer(String id) => id.startsWith('eas_') || id.startsWith('davt_') || id.length > 60;

  /// Удаления, которые ещё идут на сервере: их дожидается [restore].
  final _deleting = <String, Future<void>>{};

  /// Удалить задачу: локально, напоминание, на сервере (офлайн — через очередь).
  /// Возвращает удалённую строку — для «Вернуть». [background] — не ждать
  /// сервер: строка «Задача удалена · Вернуть» появляется сразу.
  Future<Task?> delete(String accountId, String id, {bool background = false}) async {
    final row = await _row(accountId, id);
    if (row == null) return null;
    await (_db.delete(_db.tasks)..where((t) => t.id.equals(id) & t.accountId.equals(accountId))).go();
    try {
      await _ref.read(reminderSchedulerProvider).cancelTask(accountId, id);
    } catch (_) {}
    _bump();
    final account = _ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull;
    if (account != null && _onServer(id)) {
      final key = '$accountId|$id';
      // Скобки обязательны: remove возвращает этот же Future, и без них
      // whenComplete ждал бы сам себя.
      final work = _deleteOnServer(account, id).whenComplete(() {
        _deleting.remove(key);
      });
      _deleting[key] = work;
      if (background) {
        unawaited(work);
      } else {
        await work;
      }
    }
    return row;
  }

  Future<void> _deleteOnServer(AccountModel account, String id) async {
    try {
      await _ref.read(mailEngineServiceProvider).deleteTaskServer(account, id);
    } on DavChanged {
      // Задачу успели изменить на сервере: не удаляем и не повторяем —
      // синхронизация вернёт её в новом виде.
      AppLogger.info('Удаление задачи отменено: на сервере новая версия');
    } catch (e) {
      AppLogger.warning('Удаление задачи на сервере отложено: $e');
      try {
        await _ref.read(syncServiceProvider).enqueueOperation(
            accountId: account.id, operationType: 'delete_task', targetId: id);
      } catch (_) {}
    }
  }

  /// Вернуть удалённую задачу («Вернуть» в строке внизу).
  ///
  /// С 26.12.2026 — новой задачей, если на сервере прежней уже нет: раньше
  /// строка возвращалась с прежним серверным номером, сервер такую правку не
  /// принимал, и «возвращённая» задача жила только на этом устройстве, а у
  /// ящика EWS пропадала при следующей синхронизации.
  Future<void> restore(Task row) async {
    var id = _onServer(row.id) ? const Uuid().v4() : row.id;
    // Сразу на экран: сервер может отвечать долго.
    await _db.into(_db.tasks).insert(row.copyWith(id: id), mode: InsertMode.insertOrReplace);
    _bump();
    await _deleting['${row.accountId}|${row.id}'];
    var unsent = 0;
    try {
      unsent = await (_db.delete(_db.syncQueue)
            ..where((q) =>
                q.accountId.equals(row.accountId) &
                q.targetId.equals(row.id) &
                q.operationType.equals('delete_task')))
          .go();
    } catch (_) {}
    // Удаление не ушло и снято с очереди — на сервере задача прежняя.
    if (unsent > 0 && id != row.id) {
      await (_db.update(_db.tasks)..where((t) => t.id.equals(id) & t.accountId.equals(row.accountId)))
          .write(TasksCompanion(id: Value(row.id)));
      id = row.id;
    }
    await _afterChange(row.accountId, id);
  }

  /// После правки: напоминания, список, сервер.
  Future<void> _afterChange(String accountId, String id) async {
    _bump();
    try {
      await _ref.read(reminderSchedulerProvider).rescheduleAll();
    } catch (_) {}
    await _push(accountId, id);
    _bump();
  }

  /// Выгрузить задачу на сервер; при сбое — в офлайн-очередь.
  Future<void> _push(String accountId, String id) async {
    final account = _ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull;
    if (account == null) return;
    try {
      await _ref.read(mailEngineServiceProvider).pushTask(account, id);
    } catch (e) {
      AppLogger.warning('pushTask не удался, ставим в очередь: $e');
      try {
        await _ref.read(syncServiceProvider).enqueueOperation(
              accountId: accountId,
              operationType: 'upsert_task',
              targetId: id,
              payload: const {},
            );
      } catch (e2) {
        AppLogger.warning('enqueue upsert_task: $e2');
      }
    }
  }
}

/// Расчёт переноса задачи на другой день (отдельно — для тестов).
abstract final class TaskReschedule {
  static ({DateTime? due, DateTime? reminder}) plan({
    required DateTime? due,
    required DateTime? reminder,
    required DateTime? day,
    required DateTime now,
  }) {
    if (day == null) return (due: null, reminder: null);
    DateTime? onDay(DateTime? t) {
      if (t == null || (t.hour == 0 && t.minute == 0)) return null;
      final moved = DateTime(day.year, day.month, day.day, t.hour, t.minute);
      return moved.isAfter(now) ? moved : null;
    }

    return (due: onDay(due) ?? DateTime(day.year, day.month, day.day), reminder: onDay(reminder));
  }

  /// Понедельник следующей недели.
  static DateTime nextWeek(DateTime now) {
    final today = DateTime(now.year, now.month, now.day);
    return today.add(Duration(days: 8 - today.weekday));
  }
}

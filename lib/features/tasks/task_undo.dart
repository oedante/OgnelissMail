// lib/features/tasks/task_undo.dart
// «Задача удалена · Вернуть» — одна строка внизу, как у писем (26.12.2026,
// решение владельца; раньше — плашкой вверху экрана). Для списка задач,
// «Моего дня», календаря и редактора задачи.

import 'dart:async';

import '../../l10n/app_localizations.dart';
import '../../services/tasks/task_actions_service.dart';
import '../../widgets/common/undo_strip.dart' show showUndoNotice;

/// Удалить задачу и предложить её вернуть. Завершается, когда задачи нет в
/// списке: удаление на сервере идёт в фоне.
Future<void> deleteTaskWithUndo(TaskActionsService actions, String accountId, String id, AppLocalizations l10n) async {
  final row = await actions.delete(accountId, id, background: true);
  if (row == null) return;
  showUndoNotice(l10n.tr('taskDeleted'), () => unawaited(actions.restore(row)));
}

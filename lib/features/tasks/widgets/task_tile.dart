// lib/features/tasks/widgets/task_tile.dart
// Строка задачи — одна на всё приложение: кружок «выполнено», название, срок и
// ящик, звезда; смахивание — выполнено или удалить, удержание — карточка.

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/clock_format.dart';
import '../../../data/models/task_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/quick_long_press.dart';
import '../../../widgets/common/shared_mailbox_badge.dart';
import '../../calendar/calendar_data.dart' show capitalize;
import 'task_editor_sheet.dart' show TaskRoundCheck;
import '../../../widgets/ui/motion_widgets.dart';

/// Строка задачи: «Задачи» и «Мой день».
class TaskTile extends StatelessWidget {
  final TaskModel task;
  final AppLocalizations l10n;

  /// Ящик задачи, когда их несколько: цвет и название словами — точку одного
  /// цвета не различить тому, кто не видит цветов (01.01.2027).
  final ({int color, String label})? mailbox;
  final bool isShared;
  final VoidCallback onToggle;
  final VoidCallback onStar;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  /// Удержание — карточка задачи (1.7.0); получает context строки.
  final void Function(BuildContext tileContext)? onLongPress;

  const TaskTile({
    super.key,
    required this.task,
    required this.l10n,
    required this.onToggle,
    required this.onStar,
    required this.onTap,
    required this.onDelete,
    this.onLongPress,
    this.mailbox,
    this.isShared = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = task;
    final scheme = theme.colorScheme;
    final meta = _meta(context, theme);

    return Dismissible(
      key: ValueKey('dismiss_${t.accountId}|${t.id}'),
      // Спокойные тональные цвета, как у свайпов в почте.
      background: Container(
        color: SwipeTone.of(context, AppColors.successGreen).$1,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: Space.xl),
        child: Icon(t.isDone ? AppIcons.undo : AppIcons.check,
            color: SwipeTone.of(context, AppColors.successGreen).$2),
      ),
      secondaryBackground: Container(
        color: SwipeTone.of(context, AppColors.errorRed).$1,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: Space.xl),
        child: Icon(AppIcons.delete, color: SwipeTone.of(context, AppColors.errorRed).$2),
      ),
      confirmDismiss: (dir) async {
        if (dir == DismissDirection.startToEnd) {
          onToggle();
          return false; // строку обновит поток из базы
        }
        return true;
      },
      onDismissed: (_) => onDelete(),
      child: SharedMailboxStripe(
        isShared: isShared,
        child: QuickLongPress(
          onLongPress: onLongPress == null ? null : () => onLongPress!(context),
          pressEffect: true,
          child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.only(right: Space.xs),
            child: Row(
              // Одна строка — кружок, текст и звезда на одной линии.
              crossAxisAlignment: meta.isEmpty ? CrossAxisAlignment.center : CrossAxisAlignment.start,
              children: [
                // Кружок — 24, нажимается всё поле слева от текста.
                TaskRoundCheck(value: t.isDone, onChanged: onToggle, color: scheme.primary),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.s),
                    child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          decoration: t.isDone ? TextDecoration.lineThrough : null,
                          color: t.isDone ? theme.hintColor : null,
                        ),
                      ),
                      if (meta.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 3),
                          child: Wrap(
                            spacing: 10,
                            runSpacing: 2,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: meta,
                          ),
                        ),
                    ],
                  )),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s),
                  child: IconButton(
                  tooltip: l10n.tr('important'),
                  icon: FillIcon(AppIcons.star, on: t.isFlagged, color: AppColors.brandAmber, offColor: theme.hintColor),
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    onStar();
                  },
                ),
                ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }

  List<Widget> _meta(BuildContext context, ThemeData theme) {
    final t = task;
    final out = <Widget>[];
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final locale = l10n.localeCode;
    final small = theme.textTheme.bodySmall;

    /// Значок без подписи: что он значит — по удержанию и вслух.
    Widget mark(IconData icon, String meaning) => Tooltip(
          message: meaning,
          child: Icon(icon, size: 14, color: theme.hintColor),
        );
    Widget item(IconData icon, String text, {Color? color}) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color ?? theme.hintColor),
            const SizedBox(width: 3),
            Text(text, style: small?.copyWith(color: color ?? theme.hintColor)),
          ],
        );

    String rel(DateTime d) {
      final day = DateTime(d.year, d.month, d.day);
      final hasTime = d.hour != 0 || d.minute != 0;
      final tm = hasTime ? ' ${ClockFormat.time(locale).format(d)}' : '';
      if (day == today) return '${l10n.tr('today')}$tm';
      if (day == today.add(const Duration(days: 1))) return '${l10n.tr('tomorrow')}$tm';
      if (day == today.subtract(const Duration(days: 1))) return '${l10n.tr('yesterday')}$tm';
      final diff = day.difference(today).inDays;
      if (diff > 0 && diff < 7) return '${capitalize(DateFormat('EEE', locale).format(d))}$tm';
      return '${DateFormat(d.year == now.year ? 'd MMM' : 'd MMM yyyy', locale).format(d)}$tm';
    }

    final due = t.dueDate?.toLocal();
    if (due != null) {
      final od = !t.isDone && TaskModel.dueOverdue(due, now);
      final isToday = DateTime(due.year, due.month, due.day) == today;
      out.add(item(AppIcons.event, rel(due),
          color: od ? AppColors.errorText(context) : (isToday && !t.isDone ? theme.colorScheme.primary : null)));
    }
    final rem = t.reminderAt?.toLocal();
    if (rem != null && !t.isDone) {
      out.add(item(AppIcons.notifications, rel(rem),
          color: rem.isBefore(now) ? theme.hintColor : null));
    }
    if (t.isRepeating) out.add(mark(AppIcons.repeat, l10n.tr('repeat')));
    if (t.subtasks.isNotEmpty) {
      out.add(item(AppIcons.checklist, '${t.subtasks.where((s) => s.done).length}/${t.subtasks.length}'));
    }
    if ((t.description ?? '').trim().isNotEmpty) out.add(mark(AppIcons.notes, l10n.tr('taskNotesHint')));
    if (t.linkedEmailId != null) out.add(mark(AppIcons.mail, l10n.tr('emailWord')));
    if (t.priority == TaskPriority.high || t.priority == TaskPriority.urgent) {
      out.add(item(AppIcons.priority_high, l10n.tr('highPriority'), color: AppColors.errorText(context)));
    }
    final box = mailbox;
    if (box != null) {
      out.add(Row(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(radius: 4, backgroundColor: Color(box.color)),
        const SizedBox(width: 4),
        Flexible(
          child: Text(box.label,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: small?.copyWith(color: theme.hintColor)),
        ),
      ]));
    }
    for (final tag in t.tags.take(3)) {
      out.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
        decoration: BoxDecoration(
          color: AppTheme.getTagColor(tag).withValues(alpha: 0.15),
          borderRadius: Radii.tinyAll,
        ),
        child: Text(tag, style: TextStyle(fontSize: 10.5, color: AppTheme.getTagColor(tag))),
      ));
    }
    return out;
  }
}

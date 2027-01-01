// lib/features/settings/screens/tasks_settings_screen.dart
// Настройки модуля To Do (Задачи): показывать ли задачи, вид по умолчанию,
// напоминания.
//
// «Показывать задачи» (2.7.7, жалоба пользователя через владельца 29.11.2026:
// «при первичной настройке не стал синхронизировать задачи и сейчас не может
// их включить обратно»): задачи синхронизируются всегда, а выключенным
// оказывается раздел «Задачи» — его выключатель был только в «Расширенные →
// Разделы приложения». Теперь он и здесь, где его ищут.

import '../../../widgets/ui/action_sheet.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/ui/settings_group.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../help/faq_screen.dart' show FaqButton;
import '../../../l10n/app_localizations.dart';
import '../providers/feature_flags_provider.dart';
import '../providers/module_settings_provider.dart';
import '../../../services/notifications/reminder_scheduler_service.dart' show reminderSchedulerProvider;
import '../../../widgets/common/text_scale_cap.dart';

class TasksSettingsScreen extends ConsumerWidget {
  const TasksSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final s = ref.watch(moduleSettingsProvider);
    final n = ref.read(moduleSettingsProvider.notifier);
    final shown = ref.watch(featureFlagsProvider.select((f) => f.showTasksTab));

    String viewLabel(TaskDefaultView v) {
      switch (v) {
        case TaskDefaultView.all: return l10n.tr('all');
        case TaskDefaultView.today: return l10n.tr('today');
        case TaskDefaultView.upcoming: return l10n.tr('upcoming');
      }
    }

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        title: BarTitle(l10n.tr('toDo')),
        actions: const [FaqButton(section: 'tasks')],
      )),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          SettingsGroup(children: [
            SettingsSwitchItem(
              key: const ValueKey('tasks_show'),
              icon: AppIcons.check_box,
              title: l10n.tr('tasksShow'),
              subtitle: l10n.tr('tasksShowDesc'),
              value: shown,
              onChanged: ref.read(featureFlagsProvider.notifier).setTasksTab,
            ),
          ]),
          SettingsSectionTitle(l10n.tr('display')),
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.filter_list,
              title: l10n.tr('defaultView'),
              // «Сегодня» убрано — день смотрят в календаре.
              subtitle: viewLabel(s.taskView == TaskDefaultView.today ? TaskDefaultView.upcoming : s.taskView),
              // Карточкой (1.8.8), как меню «⋮»; текущий — с галочкой.
              onTap: () async {
                final v = await showChoiceSheet<TaskDefaultView>(
                  context,
                  title: l10n.tr('defaultView'),
                  selected: s.taskView == TaskDefaultView.today ? TaskDefaultView.upcoming : s.taskView,
                  entries: [
                    for (final v in TaskDefaultView.values)
                      if (v != TaskDefaultView.today) AppMenuEntry(value: v, label: viewLabel(v)),
                  ],
                );
                if (v != null) await n.setTaskView(v);
              },
            ),
          ]),
          // «Скрывать выполненные» убрано: выполненные задачи и так живут в
          // отдельном списке «Выполнено»; переключатель ни на что не влиял.
          SettingsSectionTitle(l10n.tr('reminders')),
          SettingsGroup(children: [
            SettingsSwitchItem(
              icon: AppIcons.notification_add,
              title: l10n.tr('defaultReminder'),
              subtitle: l10n.tr('addReminderOnDueTask'),
              value: s.taskReminderDefault,
              onChanged: n.setTaskReminderDefault,
            ),
            SettingsSwitchItem(
              icon: AppIcons.assignment_ind,
              title: l10n.tr('assignRemSetting'),
              subtitle: l10n.tr('assignRemSettingDesc'),
              value: s.assignReminder,
              onChanged: (v) async {
                await n.setAssignReminder(v);
                await ref.read(reminderSchedulerProvider).rescheduleAll();
              },
            ),
          ]),
        ],
      ),
    );
  }
}

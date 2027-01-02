// lib/features/settings/screens/profile_settings_screen.dart
// «Разделы» (05.12.2026, разбор настроек, согласовано владельцем): сверху —
// что показывать (вкладка «Задачи», заметки, файловый хаб, «Мой день»,
// «На контроле», утренняя сводка; раньше — «Расширенные → Разделы
// приложения»), снизу — настройки Календаря, Контактов, Задач и Заметок
// (раньше — четыре строки на главном экране настроек).

import 'dart:async';

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import '../../my_day/weather_look.dart' show weatherLookProvider;
import '../../my_day/weather_view.dart' show showWeatherLook, weatherLookLabel;
import '../widgets/look_sections.dart' show PhoneLayoutSections, RotationSection;
import '../../../widgets/ui/wheel_pickers.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../providers/feature_flags_provider.dart';
import '../providers/settings_provider.dart';
import '../../../services/notifications/reminder_scheduler_service.dart';
import '../../../services/mail/marks/mark_sync_service.dart' show MarkSyncService;
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../../core/utils/clock_format.dart';

/// Телефон или планшет: у компьютера нет виджетов рабочего стола.
bool get _touch =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

class ProfileSettingsScreen extends ConsumerWidget {
  const ProfileSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final f = ref.watch(featureFlagsProvider);
    final n = ref.read(featureFlagsProvider.notifier);
    final st = ref.watch(settingsProvider);
    final sn = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        title: BarTitle(l10n.tr('setPanels')),
      )),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          SettingsSectionTitle(l10n.tr('sectionsShow')),
          SettingsGroup(children: [
            SettingsSwitchItem(
              icon: AppIcons.check_box,
              title: l10n.tr('tasksTab'),
              value: f.showTasksTab,
              onChanged: n.setTasksTab,
            ),
            // Заметки и файловый хаб — отключаемые разделы (1.5.9).
            SettingsSwitchItem(
              icon: AppIcons.sticky_note_2,
              title: l10n.tr('notes'),
              subtitle: l10n.tr('notesSectionDesc'),
              value: f.showNotes,
              onChanged: n.setNotes,
            ),
            SettingsSwitchItem(
              icon: AppIcons.folder_copy,
              title: l10n.tr('fileHub'),
              subtitle: l10n.tr('fileHubSectionDesc'),
              value: f.showFileHub,
              onChanged: n.setFileHub,
            ),
            SettingsSwitchItem(
              icon: AppIcons.myDay,
              title: l10n.tr('myDay'),
              subtitle: l10n.tr('myDaySettingShort'),
              hint: l10n.tr('myDaySettingDesc'),
              value: st.myDay,
              onChanged: sn.setMyDay,
            ),
            if (st.myDay)
              SettingsItem(
                key: const ValueKey('sections_weather'),
                icon: AppIcons.wb_sunny,
                title: l10n.tr('weatherLook'),
                value: weatherLookLabel(ref.watch(weatherLookProvider), l10n),
                onTap: () => unawaited(showWeatherLook(context)),
              ),
            SettingsSwitchItem(
              icon: AppIcons.task_alt,
              title: l10n.tr('controlFilter'),
              subtitle: l10n.tr('controlSettingDesc'),
              value: st.mailControl,
              onChanged: sn.setMailControl,
            ),
            // «На контроле» и «Позже» на всех устройствах (13.11.2026).
            if (st.mailControl)
              StatefulBuilder(builder: (context, setState) {
                final prefs = ref.read(sharedPrefsProvider);
                return SettingsSwitchItem(
                  icon: AppIcons.cloud_sync,
                  title: l10n.tr('markSyncTitle'),
                  subtitle: l10n.tr('markSyncDesc'),
                  value: prefs.getBool(MarkSyncService.prefKey) ?? true,
                  onChanged: (v) async {
                    await prefs.setBool(MarkSyncService.prefKey, v);
                    setState(() {});
                  },
                );
              }),
            SettingsSwitchItem(
              icon: AppIcons.notifications_active,
              title: l10n.tr('digestSetting'),
              subtitle: l10n.tr('digestSettingShort'),
              hint: l10n.tr('digestSettingDesc'),
              value: st.morningDigest,
              onChanged: (v) async {
                await sn.setMorningDigest(v);
                await ref.read(reminderSchedulerProvider).rescheduleAll();
              },
            ),
            if (st.morningDigest)
              SettingsItem(
                icon: AppIcons.schedule,
                title: l10n.tr('digestTime'),
                subtitle: ClockFormat.minutes(st.morningDigestMinutes, l10n.localeCode),
                onTap: () async {
                  final t = await showWheelTimePicker(context,
                      initial: TimeOfDay(hour: st.morningDigestMinutes ~/ 60, minute: st.morningDigestMinutes % 60));
                  if (t == null) return;
                  await sn.setMorningDigestMinutes(t.hour * 60 + t.minute);
                  await ref.read(reminderSchedulerProvider).rescheduleAll();
                },
              ),
          ]),
          // Настройки разделов — здесь же (раньше — строками на главном).
          SettingsSectionTitle(l10n.tr('sectionsSettingsLinks')),
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('sections_calendar'),
              icon: AppIcons.calendar_today,
              title: l10n.tr('calendar'),
              subtitle: l10n.tr('calendarModuleDesc'),
              onTap: () => context.push('/settings/calendar'),
            ),
            SettingsItem(
              key: const ValueKey('sections_contacts'),
              icon: AppIcons.contacts,
              title: l10n.contactsLabel,
              subtitle: l10n.tr('contactsModuleDesc'),
              onTap: () => context.push('/settings/contacts'),
            ),
            SettingsItem(
              key: const ValueKey('sections_tasks'),
              icon: AppIcons.check_box,
              title: l10n.tasksLabel,
              subtitle: l10n.tr('tasksModuleDesc'),
              onTap: () => context.push('/settings/tasks'),
            ),
            if (f.showNotes)
              SettingsItem(
                key: const ValueKey('sections_notes'),
                icon: AppIcons.sticky_note_2,
                title: l10n.tr('notes'),
                subtitle: l10n.tr('mailModuleDesc'),
                onTap: () => context.push('/settings/notes'),
              ),
            // Виджеты (телефон и планшет) — раньше на главном экране.
            if (_touch)
              SettingsItem(
                key: const ValueKey('settings_widgets'),
                icon: AppIcons.widgets,
                title: l10n.tr('widgetsSettingsTitle'),
                subtitle: l10n.tr('widgetsSettingsDesc'),
                onTap: () => context.push('/settings/widgets'),
              ),
          ]),
          // Боковое меню, нижняя панель, поворот (раньше — «Текст и экран»).
          const PhoneLayoutSections(),
          const RotationSection(),
        ],
      ),
    );
  }
}

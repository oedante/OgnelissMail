// lib/features/settings/screens/sync_settings_screen.dart
// «Синхронизация и фон» (05.12.2026, разбор настроек, согласовано
// владельцем): общий выключатель проверки почты, расписание, проверка почты
// в фоне и разрешения, конфликты — одним экраном. Раньше проверка в фоне и
// конфликты лежали в «Расширенных», разрешения — в «Конфиденциальности».
// Интервал и push — у каждого ящика (экран ящика → «Проверка почты»).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../services/background/foreground_sync_controller.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/background/background_service.dart';
import '../../../services/sync/imap_push_service.dart';
import '../../../services/sync/sync_schedule.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../providers/settings_provider.dart';
import 'background_delivery_screen.dart' show backgroundDeliveryAvailable;
import 'delivery_schedule_screen.dart' show scheduleDaysLabel, deliveryScheduleRevisionProvider;

class SyncSettingsScreen extends ConsumerWidget {
  const SyncSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    ref.watch(deliveryScheduleRevisionProvider); // подпись «Расписания доставки»
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: Text(l10n.tr('syncBgTitle')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            SettingsGroup(children: [
              // Интервал и push — у каждого аккаунта (экран аккаунта →
              // «Проверка почты»). Здесь — общий выключатель.
              SettingsSwitchItem(
                icon: AppIcons.sync,
                title: l10n.tr('autoSyncAll'),
                subtitle: l10n.tr('autoSyncAllDesc'),
                value: settings.syncIntervalMinutes >= 0,
                onChanged: (v) async {
                  await ref.read(settingsProvider.notifier).setSyncInterval(v ? 15 : -1);
                  await ref.read(backgroundServiceProvider).applySyncInterval();
                  final push = ref.read(imapPushServiceProvider);
                  if (v) {
                    await push.start();
                  } else {
                    await push.stopAll();
                  }
                },
              ),
              // «По расписанию»: рабочие часы — мгновенно, остальное — по интервалу.
              SettingsItem(
                icon: AppIcons.schedule,
                title: l10n.tr('scheduleTitle'),
                subtitle: '${SyncSchedule.windowLabel()} · ${scheduleDaysLabel(SyncSchedule.days, l10n)} · '
                    '${l10n.tr('scheduleOffShort').replaceAll('{n}', '${SyncSchedule.offMinutes}')}',
                onTap: () => context.push('/settings/delivery-schedule'),
              ),
              // Конфликты решаются сами (2.7.2); выбор — здесь, рядом с
              // синхронизацией (раньше — в «Расширенных настройках»).
              SettingsItem(
                key: const ValueKey('sync_conflicts'),
                icon: AppIcons.sync_problem,
                title: l10n.tr('syncConflicts'),
                subtitle: l10n.tr('syncConflictsDesc'),
                onTap: () => context.push('/settings/conflicts'),
              ),
            ]),
            // ── Работа в фоне: разрешения системы (батарея, уведомления,
            // точные напоминания…) и проверка почты сигналами сервера ──
            SettingsSectionTitle(l10n.tr('bgWorkSection')),
            SettingsGroup(children: [
              SettingsItem(
                key: const ValueKey('sync_permissions'),
                icon: AppIcons.admin_panel_settings,
                title: l10n.tr('permissions'),
                // Система замораживает приложение — подсказка прямо в строке.
                subtitle: ForegroundSyncController.frozenRecently(ref.read(sharedPrefsProvider))
                    ? '⚠ ${l10n.tr('bgFrozenTitle')}'
                    : l10n.tr('permissionsDesc'),
                onTap: () => context.push('/settings/permissions'),
              ),
              if (backgroundDeliveryAvailable)
                SettingsItem(
                  key: const ValueKey('sync_bg_delivery'),
                  icon: AppIcons.cloud_sync,
                  title: l10n.tr('pushWakeTitleAndroid'),
                  subtitle: l10n.tr('bgDeliveryAutoShort'),
                  onTap: () => context.push('/settings/background-delivery'),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

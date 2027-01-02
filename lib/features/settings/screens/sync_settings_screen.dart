// lib/features/settings/screens/sync_settings_screen.dart
// «Синхронизация и фон» (05.12.2026, разбор настроек, согласовано
// владельцем): проверка почты, расписание, разрешения и конфликты — одним
// экраном.
//
// С 06.12.2026 (владелец: «Давай оставим пуш, по расписанию, по времени и
// вручную. Пользователи путаются»; «Все пользователи ожидают работу в фоне,
// кроме если выбрали ручное обновление») общего выключателя
// «Автоматическая синхронизация» и раздела «Проверка почты в фоне» нет: как
// проверять почту — решает режим ящика (Мгновенно, По расписанию, раз в
// 15/30/60 минут, Вручную). Здесь — все ящики списком, тот же выбор, что на
// экране ящика.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/background/foreground_sync_controller.dart';
import '../../../services/sync/sync_schedule.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../mail/providers/mail_providers.dart' show accountsProvider;
import '../widgets/box_gate.dart' show BoxItem;
import '../widgets/feature_settings_sections.dart' show EasSessionSwitch;
import 'account_screen.dart' show AccountScreen;
import 'delivery_schedule_screen.dart' show scheduleDaysLabel, deliveryScheduleRevisionProvider;
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;

class SyncSettingsScreen extends ConsumerWidget {
  const SyncSettingsScreen({super.key});

  static bool get _mobile =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accounts = ref.watch(accountsProvider);
    ref.watch(deliveryScheduleRevisionProvider); // подписи «По расписанию»
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('setSync')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            // ── Проверка почты: режим каждого ящика ──
            SettingsSectionTitle(l10n.tr('checkMail'), help: l10n.tr('checkMailHint')),
            SettingsGroup(children: [
              for (final a in accounts)
                BoxItem(
                  key: ValueKey('sync_mode_${a.id}'),
                  account: a,
                  value: AccountScreen.intervalLabel(a.syncInterval, l10n),
                  onTap: () => AccountScreen.pickInterval(context, a),
                ),
              // «По расписанию»: рабочие часы — мгновенно, остальное — по интервалу.
              SettingsItem(
                icon: AppIcons.schedule,
                title: l10n.tr('scheduleTitle'),
                subtitle: '${SyncSchedule.windowLabel(l10n.localeCode)} · ${scheduleDaysLabel(SyncSchedule.days, l10n)} · '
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
            // точные напоминания…) ──
            // На компьютере отдельных разрешений нет — и раздела нет.
            if (_mobile) ...[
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
            ]),
            ],
            const SizedBox(height: Space.l),
            SettingsGroup(children: [
              // Сеанс Exchange между проверками (было в «Для опытных»).
              if (accounts.any((a) => a.isMsExchange)) const EasSessionSwitch(),
              SettingsItem(
                key: const ValueKey('sync_why'),
                icon: AppIcons.help,
                title: l10n.tr('ntfWhy'),
                onTap: () => context.push('/settings/notify-check'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

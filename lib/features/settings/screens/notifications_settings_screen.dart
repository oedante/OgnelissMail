// lib/features/settings/screens/notifications_settings_screen.dart
// Настройки уведомлений: включение, звук, вибрация, тихие часы.

import '../../../widgets/ui/wheel_pickers.dart';
import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../help/faq_screen.dart' show FaqButton;
import '../../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/settings_provider.dart';
import '../providers/quiet_hours_provider.dart';
import '../../../services/mail/focus_mode_service.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../../services/notifications/account_notify_mode.dart';
import '../../../services/notifications/notification_service.dart' show notificationServiceProvider;
import '../../mail/providers/mail_providers.dart' show accountsProvider;
import '../widgets/box_gate.dart' show BoxItem;
import '../widgets/box_notify.dart';
import 'package:go_router/go_router.dart';
import '../../../services/notifications/notification_text.dart' show NotificationLines;
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../core/utils/clock_format.dart';
import '../../../widgets/ui/fit_label.dart';
import '../../../widgets/ui/app_dialog.dart';

/// Отступ вложенных строк — по тексту строк группы.
const _indent = Space.l + Sizes.icon + Space.l;

/// Беседы в уведомлениях — только у Android.
bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Вид «как в мессенджерах» есть только на телефонах (Android, iPhone).
bool get _mobile =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

class NotificationsSettingsScreen extends ConsumerWidget {
  const NotificationsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final qh = ref.watch(quietHoursProvider);
    final qhN = ref.read(quietHoursProvider.notifier);
    final notifier = ref.read(settingsProvider.notifier);
    final focus = ref.watch(focusModeProvider);
    final focusN = ref.read(focusModeProvider.notifier);
    final l10n = AppLocalizations.of(context);
    final accounts = ref.watch(accountsProvider);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('notifications')), actions: const [FaqButton(section: 'notify')])),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          SettingsSectionTitle(l10n.tr('boxAllSection')),
          SettingsGroup(children: [
            SettingsSwitchItem(
              icon: AppIcons.notifications,
              title: l10n.tr('notifyNewMail'),
              subtitle: l10n.tr('notifyNewMailDesc'),
              hint: l10n.tr('notifyNewMailHint'),
              value: settings.notificationsEnabled,
              onChanged: (v) => notifier.setNotificationsEnabled(v),
            ),
            SettingsSwitchItem(
              icon: AppIcons.volume_up,
              title: l10n.tr('sound'),
              value: settings.notificationSound,
              onChanged: settings.notificationsEnabled
                  ? (v) => notifier.setNotificationSound(v)
                  : null,
            ),
            // Вибрация — только у телефона (2.6.4, проход по интерфейсу
            // компьютера: на Windows и Mac пункт ничего не менял).
            if (_mobile)
              SettingsSwitchItem(
                icon: AppIcons.vibration,
                title: l10n.tr('vibration'),
                value: settings.notificationVibration,
                onChanged: settings.notificationsEnabled
                    ? (v) => notifier.setNotificationVibration(v)
                    : null,
              ),
            // Как в мессенджерах (1.9.x, просьба владельца 31.10.2026): фото
            // или буква отправителя; на Android письма VIP — в «Беседах».
            if (_mobile) ...[
              SettingsSwitchItem(
                icon: AppIcons.account_circle,
                title: l10n.tr('notifyMessengerStyle'),
                subtitle: l10n.tr('notifyMessengerStyleDesc'),
                value: settings.notificationMessengerStyle,
                onChanged: settings.notificationsEnabled
                    ? (v) => notifier.setNotificationMessengerStyle(v)
                    : null,
              ),
              // Беседы Android (VIP, письма людей, все письма) — по умолчанию
              // как задумано (2.7.0); выключатели — ниже, отдельной группой
              // (05.12.2026: из «Расширенных настроек», чтобы всё об
              // уведомлениях было в одном месте).
            ],
            // Строк текста в уведомлении (1.10.3, просьба владельца
            // 02.11.2026) — отдельно для рабочих и личных ящиков.
            if (!kIsWeb) _NotificationLinesTile(enabled: settings.notificationsEnabled),
            // 1.6.45: проверить, что уведомления о почте доходят (тем же
            // каналом, звуком и вибрацией, что письмо).
            SettingsItem(
              icon: AppIcons.notifications_active,
              title: l10n.tr('ntfTestAction'),
              subtitle: l10n.tr('ntfTestHint'),
              trailing: const SizedBox.shrink(),
              onTap: () => unawaited(ref.read(notificationServiceProvider).showTestNotification()),
            ),
          ]),
          // ── Беседы Android в уведомлениях (по умолчанию: VIP и письма
          // людей — беседами, рассылки — обычным видом) ──
          if (_android && settings.notificationMessengerStyle) ...[
            SettingsSectionTitle(l10n.tr('notifyConversationsSection')),
            SettingsGroup(children: [
              SettingsSwitchItem(
                key: const ValueKey('notify_conv_vip'),
                icon: AppIcons.forum,
                title: l10n.tr('notifyVipConversations'),
                subtitle: l10n.tr('notifyVipConversationsDesc'),
                value: settings.notificationVipConversations,
                onChanged: settings.notificationsEnabled ? (v) => notifier.setNotificationVipConversations(v) : null,
              ),
              SettingsSwitchItem(
                icon: AppIcons.forum,
                title: l10n.tr('notifyPeopleConversations'),
                subtitle: l10n.tr('notifyPeopleConversationsDesc'),
                value: settings.notificationPeopleConversations || settings.notificationAllConversations,
                onChanged: settings.notificationsEnabled && !settings.notificationAllConversations
                    ? (v) => notifier.setNotificationPeopleConversations(v)
                    : null,
              ),
              SettingsSwitchItem(
                icon: AppIcons.forum,
                title: l10n.tr('notifyAllConversations'),
                subtitle: l10n.tr('notifyAllConversationsDesc'),
                value: settings.notificationAllConversations,
                onChanged: settings.notificationsEnabled ? (v) => notifier.setNotificationAllConversations(v) : null,
              ),
            ]),
          ],
          // Проверка почты в фоне (сигналы сервера: Google, UnifiedPush или
          // по расписанию) выбирается сама; ручной выбор — «Синхронизация и
          // фон» (2.7.0, замечание владельца 22.11.2026: «как и что будет
          // будить приложение, пользователю не интересно»).
          SettingsSectionTitle(l10n.tr('quietHours')),
          SettingsGroup(children: [
          SettingsSwitchItem(
            icon: AppIcons.bedtime,
            title: l10n.tr('quietHours'),
            subtitle: l10n.tr('quietHoursDesc'),
            value: qh.enabled,
            onChanged: qhN.setEnabled,
          ),
          if (qh.enabled) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: _indent, right: Space.l),
              title: Text(l10n.tr('fromTime')),
              trailing: Text(qh.start.format(context)),
              onTap: () async {
                final t = await showWheelTimePicker(context, initial: qh.start);
                if (t != null) unawaited(qhN.setStart(t));
              },
            ),
            ListTile(
              contentPadding: const EdgeInsets.only(left: _indent, right: Space.l),
              title: Text(l10n.tr('toTime')),
              trailing: Text(qh.end.format(context)),
              onTap: () async {
                final t = await showWheelTimePicker(context, initial: qh.end);
                if (t != null) unawaited(qhN.setEnd(t));
              },
            ),
            // Дни недели: чипы-переключатели. Ночной интервал относится к дню
            // НАЧАЛА (выбран Пт → тихой будет ночь с пятницы на субботу).
            Padding(
              padding: const EdgeInsets.only(left: _indent, right: Space.l, top: Space.xs, bottom: Space.s),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.tr('quietHoursDays'),
                      style: Theme.of(context).textTheme.bodySmall),
                  const SizedBox(height: Space.s),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (var d = 1; d <= 7; d++)
                        FilterChip(
                          label: Text(_weekdayShort(d, l10n)),
                          selected: qh.days.contains(d),
                          onSelected: (on) {
                            final next = {...qh.days};
                            if (on) {
                              next.add(d);
                            } else {
                              next.remove(d);
                            }
                            qhN.setDays(next);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children: [
                      TextButton(
                        onPressed: () => qhN.setDays({1, 2, 3, 4, 5, 6, 7}),
                        child: Text(l10n.tr('everyDay')),
                      ),
                      TextButton(
                        onPressed: () => qhN.setDays({1, 2, 3, 4, 5}),
                        child: Text(l10n.tr('weekdays')),
                      ),
                      TextButton(
                        onPressed: () => qhN.setDays({6, 7}),
                        child: Text(l10n.tr('weekend')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          ]),
          // Режим фокуса — здесь же, рядом с тихими часами: раньше был
          // отдельной шторкой в общих настройках, и две похожие функции
          // «приглушить почту» жили в разных местах.
          SettingsSectionTitle(l10n.tr('focusMode')),
          SettingsGroup(children: [
          SettingsSwitchItem(
            icon: AppIcons.do_not_disturb_on,
            title: l10n.tr('focusMode'),
            subtitle: l10n.tr('focusModeDesc'),
            hint: l10n.tr('focusModeHint'),
            value: focus.isEnabled,
            onChanged: (v) => focusN.setEnabled(v),
          ),
          if (focus.isEnabled) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: _indent, right: Space.l),
              title: Text(l10n.tr('deliveryTimes')),
              subtitle: Text(focus.deliveryTimes.map((t) => ClockFormat.stored(t, l10n.localeCode)).join(', ')),
              trailing: const Icon(AppIcons.edit),
              onTap: () => _editDeliveryTimes(context, ref, focus.deliveryTimes),
            ),
            SwitchListTile(
              contentPadding: const EdgeInsets.only(left: _indent, right: Space.l),
              title: Text(l10n.tr('disableOnWeekends')),
              value: focus.disableOnWeekends,
              onChanged: (v) => focusN.setDisableOnWeekends(v),
            ),
          ],
          ]),
          // По ящикам: режим у каждого свой, общие звук и вибрация — выше.
          if (accounts.isNotEmpty) ...[
            SettingsSectionTitle(l10n.tr('ntfByBox'), help: l10n.tr('ntfByBoxHint')),
            SettingsGroup(children: [
              for (final a in accounts)
                BoxItem(
                  key: ValueKey('ntf_box_${a.id}'),
                  account: a,
                  value: l10n.tr(AccountNotify.labelKey(ref.watch(notifyModeProvider(a.id)))),
                  onTap: () => unawaited(pickNotifyMode(context, a)),
                ),
            ]),
          ],
          const SizedBox(height: Space.l),
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('ntf_why'),
              icon: AppIcons.help,
              title: l10n.tr('ntfWhy'),
              onTap: () => context.push('/settings/notify-check'),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Время доставки в режиме фокуса: список, добавить, удалить.
Future<void> _editDeliveryTimes(BuildContext context, WidgetRef ref, List<String> current) async {
  final times = [...current]..sort();
  await showAppDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
      final l10n = AppLocalizations.of(ctx);
      return AlertDialog(
        title: Text(l10n.tr('deliveryTimes')),
        content: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in times)
              InputChip(
                label: Text(ClockFormat.stored(t, l10n.localeCode)),
                onDeleted: times.length > 1 ? () => setLocal(() => times.remove(t)) : null,
              ),
            ActionChip(
              avatar: const Icon(AppIcons.add, size: 18),
              label: Text(l10n.tr('add')),
              onPressed: () async {
                final picked = await showWheelTimePicker(ctx, initial: const TimeOfDay(hour: 12, minute: 0));
                if (picked == null) return;
                final v = '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
                if (!times.contains(v)) setLocal(() => (times..add(v)).sort());
              },
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.cancel)),
          FilledButton(
            onPressed: () {
              ref.read(focusModeProvider.notifier).setDeliveryTimes(times);
              Navigator.pop(ctx);
            },
            child: Text(l10n.save),
          ),
        ],
      );
    }),
  );
}

/// Короткое название дня недели (1=Пн … 7=Вс) на языке интерфейса.
String _weekdayShort(int weekday, AppLocalizations l10n) {
  const keys = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
  return l10n.tr(keys[weekday - 1]);
}

/// «Строк текста в уведомлении»: рабочие и личные ящики — по ряду кнопок
/// (NotificationLines.options). Ящик рабочий или личный — по выбору в его
/// настройках (AccountModel.isWork).
class _NotificationLinesTile extends ConsumerStatefulWidget {
  final bool enabled;
  const _NotificationLinesTile({required this.enabled});

  @override
  ConsumerState<_NotificationLinesTile> createState() => _NotificationLinesTileState();
}

class _NotificationLinesTileState extends ConsumerState<_NotificationLinesTile> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prefs = ref.watch(sharedPrefsProvider);
    Widget row(String label, bool work) {
      final v = NotificationLines.of(prefs, work: work);
      return Padding(
        padding: const EdgeInsets.only(top: Space.s),
        child: Row(children: [
          Expanded(child: FitLabel(label, maxLines: 1, style: theme.textTheme.bodyMedium)),
          const SizedBox(width: Space.s),
          SegmentedButton<int>(
            key: ValueKey('notifLines_${work ? 'work' : 'personal'}'),
            showSelectedIcon: false,
            segments: [
              for (final n in NotificationLines.options) ButtonSegment<int>(value: n, label: Text('$n')),
            ],
            selected: {v},
            onSelectionChanged: widget.enabled
                ? (sel) {
                    unawaited(prefs.setInt(work ? NotificationLines.prefWork : NotificationLines.prefPersonal, sel.first));
                    setState(() {});
                  }
                : null,
          ),
        ]),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(AppIcons.notes, size: Sizes.icon, color: theme.colorScheme.primary),
            const SizedBox(width: Space.l),
            Expanded(child: Text(l10n.tr('notifyLinesTitle'), style: theme.textTheme.bodyLarge)),
          ]),
          Padding(
            padding: const EdgeInsets.only(left: Sizes.icon + Space.l),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: Space.xs),
                Text(l10n.tr('notifyLinesHint'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                row(l10n.tr('groupPresetWork'), true),
                row(l10n.tr('groupPresetPersonal'), false),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

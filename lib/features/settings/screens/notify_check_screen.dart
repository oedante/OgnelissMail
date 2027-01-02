// lib/features/settings/screens/notify_check_screen.dart
// «Почему нет уведомлений?» (02.01.2027, docs/plan/SETTINGS_MALACHITE.md):
// письмо есть, а телефон молчал. Условий, при которых приложение молчит
// намеренно, — восемь, и лежат они в разных разделах. Здесь они списком, с тем,
// что действует прямо сейчас; строка открывает место, где это меняется.
//
// Условия — те же, что у службы доставки (sync_service.dart, «Уведомления»,
// и notification_service.dart). Экран ничего не отправляет и не меняет.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/permissions/app_permissions.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../core/utils/clock_format.dart';
import '../../../data/models/account_model.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/accounts/account_labels.dart' show accountLabelsProvider;
import '../../../services/background/background_journal.dart';
import '../../../services/background/foreground_sync_controller.dart';
import '../../../services/mail/focus_mode_service.dart';
import '../../../services/notifications/account_notify_mode.dart';
import '../../../services/notifications/notification_service.dart' show notificationServiceProvider;
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../mail/providers/mail_providers.dart';
import '../providers/quiet_hours_provider.dart';
import '../providers/settings_provider.dart';
import '../widgets/box_gate.dart' show boxTitle;
import '../widgets/box_notify.dart';

class NotifyCheckScreen extends ConsumerStatefulWidget {
  const NotifyCheckScreen({super.key});

  @override
  ConsumerState<NotifyCheckScreen> createState() => _NotifyCheckScreenState();
}

class _NotifyCheckScreenState extends ConsumerState<NotifyCheckScreen> with WidgetsBindingObserver {
  /// null — система ещё не ответила или ответа не дала.
  AppPermissionState? _permission;
  DateTime? _checked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_read());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Вернулись из настроек телефона — спросить заново.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_read());
  }

  Future<void> _read() async {
    final permission = await AppPermissions.state(AppPermission.notifications);
    final checked = await BackgroundJournal.lastBackgroundCheck();
    if (!mounted) return;
    setState(() {
      _permission = permission;
      _checked = checked?.at;
    });
  }

  Future<void> _open(String route) async {
    await context.push(route);
    await _read();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final prefs = ref.watch(sharedPrefsProvider);
    final on = ref.watch(settingsProvider.select((s) => s.notificationsEnabled));
    final quiet = ref.watch(quietHoursProvider);
    final quietNow = QuietHours.isQuietNow(prefs);
    final focus = ref.watch(focusModeProvider);
    final focusNow = ref.read(focusModeProvider.notifier).silentNow();
    final labels = ref.watch(accountLabelsProvider);
    final accounts = [for (final a in ref.watch(accountsProvider)) if (a.isActive) a];
    final manual = accounts.where((a) => a.syncInterval == SyncInterval.manual).length;
    final frozen = ForegroundSyncController.frozenRecently(prefs);
    final off = FolderNotify.off(prefs);

    var found = 0;
    Widget row(String title, String state, String route, {required bool stops, Key? key, VoidCallback? onTap}) {
      if (stops) found++;
      return SettingsItem(
        key: key,
        leading: Icon(stops ? AppIcons.warning : AppIcons.check_circle, color: stops ? scheme.tertiary : scheme.primary),
        title: title,
        subtitle: state,
        onTap: onTap ?? () => unawaited(_open(route)),
      );
    }

    final common = [
      row(l10n.tr('notifyNewMail'), l10n.tr(on ? 'valueOn' : 'valueOff'), '/settings/notifications',
          stops: !on, key: const ValueKey('why_switch')),
      // Компьютер и веб: отдельного разрешения нет.
      if (AppPermissions.supported)
        row(
          l10n.tr('whyPermission'),
          l10n.tr(switch (_permission) {
            AppPermissionState.granted => 'permGranted',
            AppPermissionState.denied || AppPermissionState.blocked => 'permBlocked',
            // Не узнали — так и пишем, а не «запрещено».
            _ => 'whyPermUnknown',
          }),
          '/settings/permissions',
          stops: _permission == AppPermissionState.denied || _permission == AppPermissionState.blocked,
          key: const ValueKey('why_permission'),
          onTap: () async {
            await AppPermissions.ensure(context, AppPermission.notifications);
            await _read();
          },
        ),
      row(
          l10n.tr('quietHours'),
          !quiet.enabled
              ? l10n.tr('valueOff')
              : quietNow
                  ? l10n.tr('whyActiveUntil').replaceAll('{time}', quiet.end.format(context))
                  : l10n.tr('whyNotNow'),
          '/settings/notifications',
          stops: quietNow,
          key: const ValueKey('why_quiet')),
      row(
          l10n.tr('focusMode'),
          !focus.isEnabled
              ? l10n.tr('valueOff')
              : focusNow
                  ? l10n.tr('whyActiveUntil').replaceAll('{time}', ClockFormat.stored(focus.nextDelivery(), l10n.localeCode))
                  : l10n.tr('whyNotNow'),
          '/settings/notifications',
          stops: focusNow,
          key: const ValueKey('why_focus')),
      if (accounts.isNotEmpty)
        row(
            l10n.tr('whyBackground'),
            [
              if (frozen) l10n.tr('bgFrozenTitle'),
              if (manual > 0) l10n.tr('whyManual').replaceAll('{n}', '$manual'),
              if (_checked != null)
                l10n.tr('mailCheckBgLast').replaceAll('{time}', AppDateFormat.listStamp(context, _checked!)),
              if (!frozen && manual == 0 && _checked == null) l10n.tr('valueOn'),
            ].join('\n'),
            frozen && manual == 0 ? '/settings/permissions' : '/settings/sync',
            stops: frozen || manual > 0,
            key: const ValueKey('why_background')),
    ];
    final boxes = [
      for (final a in accounts)
        () {
          final mode = ref.watch(notifyModeProvider(a.id));
          final muted = off.where((k) => k.startsWith(FolderNotify.key(a.id, ''))).length;
          return row(
            boxTitle(a, labels),
            [
              l10n.tr(AccountNotify.labelKey(mode)),
              if (muted > 0) l10n.tr('whyFoldersOff').replaceAll('{n}', '$muted'),
            ].join('\n'),
            '/settings/account/${Uri.encodeComponent(a.id)}',
            stops: mode != AccountNotifyMode.all || muted > 0,
            key: ValueKey('why_box_${a.id}'),
            onTap: muted > 0 && mode == AccountNotifyMode.all
                ? () => unawaited(_open('/settings/folder-sync?accountId=${Uri.encodeQueryComponent(a.id)}'))
                : () => unawaited(pickNotifyMode(context, a)),
          );
        }(),
    ];

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('ntfWhy')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xs),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  found == 0 ? l10n.tr('whyClear') : l10n.tr('whyFound').replaceAll('{n}', '$found'),
                  key: const ValueKey('why_summary'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ),
            SettingsIntro(l10n.tr('whyIntro')),
            SettingsGroup(children: common),
            if (boxes.isNotEmpty) ...[
              SettingsSectionTitle(l10n.tr('ntfByBox')),
              SettingsGroup(children: boxes),
            ],
            const SizedBox(height: Space.l),
            SettingsGroup(children: [
              SettingsItem(
                icon: AppIcons.notifications_active,
                title: l10n.tr('ntfTestAction'),
                subtitle: l10n.tr('ntfTestHint'),
                trailing: const SizedBox.shrink(),
                onTap: () => unawaited(ref.read(notificationServiceProvider).showTestNotification()),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

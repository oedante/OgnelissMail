// lib/features/settings/screens/advanced_settings_screen.dart
// «Для опытных» (бывшие «Расширенные настройки»; 05.12.2026 — разбор
// настроек, согласовано владельцем): только редкое и техническое —
// скорость открытия писем (из «Ленты и писем»), сертификаты серверов и
// защита данных (их настраивает администратор), движок рисования, журнал,
// сброс. Проверка почты в фоне и конфликты — в «Синхронизации и фоне»,
// беседы в уведомлениях — в «Уведомлениях», разделы приложения — в
// «Разделах».

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/graphics_mode.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/security/remote_wipe_service.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../providers/settings_provider.dart';
import '../widgets/feature_settings_sections.dart' show MailOpeningSection;
import '../widgets/graphics_item.dart';

class AdvancedSettingsScreen extends ConsumerWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: Text(l10n.tr('forExperts')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            // ── Скорость открытия писем (05.12.2026 — из «Ленты и писем»):
            // каждое — выключатель на случай, если на каком-то телефоне
            // ведёт себя не так ──
            const MailOpeningSection(),

            // ── Безопасность для администратора (2.7.2, из
            // «Конфиденциальности»): сертификаты серверов и защита данных —
            // настраивает организация (MDM) или администратор ──
            SettingsSectionTitle(l10n.tr('certsDataSection')),
            SettingsGroup(children: [
              SettingsItem(
                key: const ValueKey('adv_conn_security'),
                icon: AppIcons.verified_user,
                title: l10n.tr('connectionSecurity'),
                subtitle: l10n.tr('connectionSecurityDesc'),
                onTap: () => context.push('/settings/security'),
              ),
              SettingsItem(
                key: const ValueKey('adv_dlp'),
                icon: AppIcons.shield,
                title: l10n.tr('dlpTitle'),
                subtitle: l10n.tr('dlpSettingsDesc'),
                onTap: () => context.push('/settings/dlp'),
              ),
            ]),

            // ── Приложение ──
            SettingsSectionTitle(l10n.tr('logResetSection')),
            SettingsGroup(children: [
              // Движок рисования (Android, 08.11.2026: чёрный экран на Huawei).
              if (GraphicsMode.supported) const GraphicsItem(),
              SettingsItem(
                icon: AppIcons.bug_report,
                title: l10n.tr('logsTitle'),
                subtitle: l10n.tr('logsDesc'),
                onTap: () => context.push('/settings/logs'),
              ),
              // Необратимое — красным и отдельной строкой (с подтверждением).
              SettingsItem(
                icon: AppIcons.delete_forever,
                title: l10n.tr('resetApp'),
                color: theme.colorScheme.error,
                onTap: () => _showResetDialog(context, ref, l10n),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  void _showResetDialog(BuildContext context, WidgetRef ref, AppLocalizations l10n) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(AppIcons.warning, color: AppColors.errorText(ctx), size: 48),
        title: Text(l10n.tr('resetApp')),
        content: Text(l10n.tr('wipeWarning')),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l10n.cancel)),
          TextButton(
            onPressed: () async {
              Navigator.of(ctx).pop();
              // Полная очистка всех данных (как remote wipe) + сброс настроек
              await ref.read(remoteWipeProvider).wipeAll();
              await ref.read(settingsProvider.notifier).resetAll();
              if (context.mounted) context.go('/login');
            },
            child: Text(l10n.tr('resetApp'), style: TextStyle(color: AppColors.errorText(context))),
          ),
        ],
      ),
    );
  }
}

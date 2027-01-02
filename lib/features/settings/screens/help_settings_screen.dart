// lib/features/settings/screens/help_settings_screen.dart
// «Помощь и диагностика» (02.01.2027, docs/plan/SETTINGS_MALACHITE.md):
// вопросы и ответы, проверка уведомлений, журнал, движок рисования, о
// приложении и где теперь то, что лежало в «Для опытных».

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/platform/graphics_mode.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../widgets/graphics_item.dart';

class HelpSettingsScreen extends StatelessWidget {
  const HelpSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('setHelp')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            SettingsGroup(children: [
              SettingsItem(
                key: const ValueKey('help_faq'),
                icon: AppIcons.help,
                title: l10n.tr('faqTitle'),
                subtitle: l10n.tr('faqDesc'),
                onTap: () => context.push('/settings/faq'),
              ),
              SettingsItem(
                key: const ValueKey('help_notify_check'),
                icon: AppIcons.notifications,
                title: l10n.tr('ntfWhy'),
                onTap: () => context.push('/settings/notify-check'),
              ),
              SettingsItem(
                icon: AppIcons.info,
                title: l10n.tr('about'),
                subtitle: '${AppConstants.appName} v${AppConstants.appVersion}',
                onTap: () => context.push('/settings/about'),
              ),
            ]),
            const SizedBox(height: Space.l),
            SettingsGroup(children: [
              SettingsItem(
                key: const ValueKey('help_logs'),
                icon: AppIcons.bug_report,
                title: l10n.tr('logsTitle'),
                subtitle: l10n.tr('logsDesc'),
                onTap: () => context.push('/settings/logs'),
              ),
              // Движок рисования (Android, 08.11.2026: чёрный экран на Huawei).
              if (GraphicsMode.supported) const GraphicsItem(),
              SettingsItem(
                key: const ValueKey('help_experts'),
                icon: AppIcons.tune,
                title: l10n.tr('expertsMoved'),
                onTap: () => context.push('/settings/advanced'),
              ),
              // Функции на пробе (1.10.3), по умолчанию выключены.
              SettingsItem(
                icon: AppIcons.science,
                title: l10n.tr('experimentalTitle'),
                subtitle: l10n.tr('experimentalDesc'),
                onTap: () => context.push('/settings/experimental'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

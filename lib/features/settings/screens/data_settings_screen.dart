// lib/features/settings/screens/data_settings_screen.dart
// «Данные и место» (05.12.2026, разбор настроек, согласовано владельцем):
// архив Ogneliss, резервная копия и перенос, хранилище — одним экраном
// (раньше — три строки на главном экране настроек).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';

class DataSettingsScreen extends ConsumerWidget {
  const DataSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('sectionStorageData')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            SettingsGroup(children: [
              // Архив Ogneliss (1.7.3): старая почта, встречи, задачи,
              // контакты и настройки — в зашифрованный архив на устройстве.
              SettingsItem(
                key: const ValueKey('data_archive'),
                icon: AppIcons.inventory_2,
                title: l10n.tr('ognaArchive'),
                subtitle: l10n.tr('archiveSettingsDesc'),
                onTap: () => context.push('/settings/archive'),
              ),
              // Резервная копия ящиков и настроек — перенос на новый телефон.
              SettingsItem(
                key: const ValueKey('data_backup'),
                icon: AppIcons.settings_backup_restore,
                title: l10n.tr('backupTitle'),
                subtitle: l10n.tr('backupDesc'),
                onTap: () => context.push('/settings/backup'),
              ),
              SettingsItem(
                key: const ValueKey('data_storage'),
                icon: AppIcons.storage,
                title: l10n.tr('storage'),
                subtitle: l10n.tr('storageDesc'),
                onTap: () => context.push('/settings/storage'),
              ),
            ]),
          ],
        ),
      ),
    );
  }
}

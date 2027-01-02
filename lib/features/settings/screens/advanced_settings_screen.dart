// lib/features/settings/screens/advanced_settings_screen.dart
// «Для опытных» до 02.01.2027: экран, где лежало всё техническое разом.
// Теперь каждая настройка — в своём разделе (docs/plan/SETTINGS_MALACHITE.md),
// а здесь — ссылки на новые места: старые советы и ссылки продолжают работать.

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../settings_sections.dart';
import '../widgets/settings_spot.dart';

/// Что где: ключ названия, значок, страница.
const expertLinks = <(String, IconData, String)>[
  ('speedSection', AppIcons.bolt, '/settings/mail/open'),
  ('expEasSessionTitle', AppIcons.sync, '/settings/sync'),
  ('connectionSecurity', AppIcons.verified_user, '/settings/privacy'),
  ('dlpTitle', AppIcons.shield, '/settings/privacy'),
  ('logsTitle', AppIcons.bug_report, '/settings/help'),
  ('resetApp', AppIcons.delete_forever, '/settings/data'),
];

class AdvancedSettingsScreen extends StatelessWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('forExperts')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            SettingsIntro(l10n.tr('expertsMovedHint')),
            SettingsGroup(children: [
              for (final (key, icon, route) in expertLinks)
                SettingsItem(
                  key: ValueKey('expert_$key'),
                  icon: icon,
                  title: l10n.tr(key),
                  subtitle: l10n.tr(settingsSectionOf(route).titleKey),
                  onTap: () => openSettingsAt(context, route, key),
                ),
            ]),
          ],
        ),
      ),
    );
  }
}

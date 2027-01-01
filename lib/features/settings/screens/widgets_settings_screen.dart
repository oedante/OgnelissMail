// lib/features/settings/screens/widgets_settings_screen.dart
// «Виджеты» (05.12.2026, разбор настроек, согласовано владельцем): что
// показывает виджет «Почта» (было в «Общих»), тема и фон виджетов (было в
// «Оформлении») — одним экраном. Только телефон и планшет.

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/app_radio_tile.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../help/faq_screen.dart' show FaqButton;
import '../../mail/providers/mail_providers.dart' show accountsProvider;
import '../providers/widget_prefs.dart';
import '../widgets/look_sections.dart' show WidgetLookSections;

class WidgetsSettingsScreen extends ConsumerWidget {
  const WidgetsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final mobile = !kIsWeb && (Platform.isAndroid || Platform.isIOS);
    return Scaffold(
      appBar: TextScaleCapBar(
          child: AppBar(title: BarTitle(l10n.tr('widgetsSettingsTitle')), actions: const [FaqButton(section: 'widgets')])),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            // Что показывает виджет «Почта» (08.11.2026).
            if (mobile) ...[
              SettingsSectionTitle(l10n.tr('widgetMailTitle'), help: l10n.tr('widgetMailHelp')),
              SettingsGroup(children: [
                for (final o in [
                  ('all', l10n.tr('widgetMailAll')),
                  ('vip', l10n.tr('widgetMailVip')),
                  ('flagged', l10n.tr('widgetMailFlagged')),
                  ('control', l10n.tr('widgetMailControl')),
                  for (final a in ref.watch(accountsProvider).where((a) => a.isActive)) ('acc:${a.id}', a.email),
                ])
                  AppRadioTile<String>(
                    title: Text(o.$2, maxLines: 1, overflow: TextOverflow.ellipsis),
                    value: o.$1,
                    groupValue: ref.watch(widgetMailFilterProvider),
                    onChanged: (v) => ref.read(widgetMailFilterProvider.notifier).set(v ?? 'all'),
                  ),
              ]),
            ],
            // Тема (Android и iPhone) и фон (Android) виджетов.
            const WidgetLookSections(),
          ],
        ),
      ),
    );
  }
}

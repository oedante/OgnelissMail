// lib/features/settings/screens/general_settings_screen.dart
// «Текст и экран» (бывшие «Общие»; 05.12.2026 — разбор настроек,
// согласовано владельцем): язык, шрифт, размер шрифта и масштаб
// интерфейса, поворот экрана, сторона меню и нижняя панель телефона.
// Тема и цвета — «Оформление», виджеты — «Виджеты».

import '../../../widgets/ui/action_sheet.dart';
import 'dart:io' show Platform;
import '../../../core/theme/app_icons.dart';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/ui/settings_group.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/settings_provider.dart';
import '../widgets/look_sections.dart' show PhoneLayoutSections, TextLookSections;
import '../../../l10n/app_localizations.dart';
import '../../../l10n/languages.g.dart' show kAppLanguages;
import '../../../widgets/common/text_scale_cap.dart';

class GeneralSettingsScreen extends ConsumerWidget {
  const GeneralSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('textScreenTitle')))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          // ── Язык ──
          SettingsSectionTitle(l10n.tr('language')),
          // Все языки приложения (kAppLanguages, 27) — строкой с выбором в
          // шторке (замечание владельца 27.10.2026: «переключатель языков
          // по-прежнему всего на четыре языка» — список был вписан в код).
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.language,
              title: AppLocalizations.languageOf(settings.locale.languageCode)?.name ??
                  settings.locale.languageCode,
              subtitle: AppLocalizations.languageOf(settings.locale.languageCode)?.english,
              onTap: () => _pickLanguage(context, settings.locale.languageCode, notifier.setLocale),
            ),
          ]),

          // Шрифт, размер шрифта, масштаб интерфейса (из «Оформления»).
          const TextLookSections(),

          // ── Экран ──
          if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) ...[
          SettingsSectionTitle(l10n.tr('sectionScreen')),
          SettingsGroup(children: [
              SettingsSwitchItem(
                icon: AppIcons.screen_rotation,
                title: l10n.tr('allowRotation'),
                subtitle: l10n.tr('allowRotationShort'),
                hint: l10n.tr('allowRotationDesc'),
                value: settings.allowRotation,
                onChanged: notifier.setAllowRotation,
              ),
          ]),
          ],

          // Сторона меню и нижняя панель (телефон).
          const PhoneLayoutSections(),
        ],
      ),
    );
  }

  /// Выбор языка: все языки приложения, у каждого — название на нём самом и
  /// по-английски.
  Future<void> _pickLanguage(BuildContext context, String current, void Function(Locale) set) async {
    // Карточкой (1.8.8), как меню «⋮»; текущий — с галочкой.
    final picked = await showChoiceSheet<String>(
      context,
      title: AppLocalizations.of(context).tr('language'),
      selected: current,
      entries: [
        for (final lang in kAppLanguages)
          AppMenuEntry(value: lang.code, label: lang.name, subtitle: lang.name == lang.english ? null : lang.english),
      ],
    );
    if (picked != null && picked != current) set(Locale(picked));
  }
}

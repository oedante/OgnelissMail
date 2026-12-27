// lib/features/settings/widgets/look_sections.dart
// Части экранов настроек о виде (12.11.2026 — из «Общих» в «Оформление»;
// 05.12.2026 — разбор настроек, согласовано владельцем): тёплый фон
// страницы — «Оформление»; шрифт, размер и масштаб, сторона меню и нижняя
// панель телефона — «Текст и экран»; начальный экран — «Список писем»;
// тема и фон виджетов — «Виджеты».

import 'dart:async' show unawaited;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/platform/file_pick.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart' show AppColors;
import '../../../core/theme/tokens.dart';
import '../../../core/theme/ui_font_loader.dart';
import '../../../core/theme/ui_fonts.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/ui_zoom.dart';
import '../../../widgets/navigation/app_bottom_bar.dart' show AppBottomBar;
import '../../../widgets/ui/app_radio_tile.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../mail/providers/drawer_prefs.dart' show DrawerSection, hiddenDrawerSectionsProvider, menuOnRightProvider;
import '../../mail/providers/start_screen.dart';
import '../providers/settings_provider.dart';
import '../providers/widget_prefs.dart';
import 'phone_bar_section.dart';
import 'settings_split.dart' show SettingsInSplit;

/// Тёплый фон страницы (в теме «Чтение» он и так везде).
class WarmPageSection extends ConsumerWidget {
  const WarmPageSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    if (settings.reading) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: Space.s),
      child: SettingsGroup(children: [
        SettingsSwitchItem(
          icon: AppIcons.wb_sunny,
          title: l10n.tr('warmPage'),
          subtitle: l10n.tr('warmPageDesc'),
          value: settings.warmPage,
          onChanged: notifier.setWarmPage,
        ),
      ]),
    );
  }
}

/// «Свой шрифт»: файл TTF или OTF с устройства (26.12.2026, просьба на
/// форуме). Нажатие — выбрать файл; файл уже есть — включить его, другой —
/// кнопкой справа.
class _CustomFontTile extends ConsumerStatefulWidget {
  const _CustomFontTile();

  @override
  ConsumerState<_CustomFontTile> createState() => _CustomFontTileState();
}

class _CustomFontTileState extends ConsumerState<_CustomFontTile> {
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    // Файл выбран раньше, но включён другой шрифт — образец своим шрифтом.
    unawaited(UiFontLoader.loadCustom(ref.read(sharedPrefsProvider)));
  }

  Future<void> _pick() async {
    final f = await FilePick.file();
    if (f == null || !mounted) return;
    final notifier = ref.read(settingsProvider.notifier);
    var ok = false;
    try {
      ok = f.size <= UiFontLoader.maxBytes &&
          await UiFontLoader.setCustom(ref.read(sharedPrefsProvider), f.name, await f.readBytes());
    } catch (e) {
      AppLogger.info('Свой шрифт: $e');
    }
    if (ok) await notifier.setUiFont(UiFonts.customId);
    if (mounted) setState(() => _bad = !ok);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(uiFontRevisionProvider);
    final l10n = AppLocalizations.of(context);
    final uiFont = ref.watch(settingsProvider.select((s) => s.uiFont));
    final family = UiFontLoader.customFamily;
    final name = UiFontLoader.customName;
    final style = TextStyle(fontFamily: family);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AppRadioTile<String>(
        title: Text(l10n.tr('uiFontCustom'), style: style),
        subtitle: Text(family == null ? l10n.tr('uiFontCustomHint') : '$name · ${UiFonts.sample}', style: style),
        secondary: family == null
            ? null
            : IconButton(
                icon: const Icon(AppIcons.folder_open),
                tooltip: l10n.tr('uiFontCustomHint'),
                onPressed: _pick,
              ),
        value: UiFonts.customId,
        groupValue: UiFonts.resolve(uiFont, Theme.of(context).platform).id,
        onChanged: (_) =>
            family == null ? _pick() : ref.read(settingsProvider.notifier).setUiFont(UiFonts.customId),
      ),
      if (_bad)
        Padding(
          padding: const EdgeInsets.only(left: Space.m, right: Space.m, bottom: Space.s),
          child: Text(l10n.tr('uiFontFileBad'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.errorText(context))),
        ),
    ]);
  }
}

/// Шрифт, размер шрифта, масштаб интерфейса.
class TextLookSections extends ConsumerWidget {
  const TextLookSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);
    ref.watch(uiFontRevisionProvider);
    final platform = Theme.of(context).platform;
    String? family(UiFont f) => UiFonts.familyFor(f.id, platform);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // ── Шрифт интерфейса (1.8.8; с 1.10.2 — шрифты платформы) ──
      // Каждый вариант подписан своим шрифтом — видно, как он выглядит;
      // образец — латиница, кириллица и греческий.
      SettingsSectionTitle(l10n.tr('uiFontTitle')),
      SettingsGroup(children: [
        for (final f in UiFonts.forPlatform(platform))
          AppRadioTile<String>(
            title: Text(f.label ?? l10n.tr('uiFontSystem'), style: TextStyle(fontFamily: family(f))),
            subtitle: Text(
              switch (f.id) {
                'system' => '${l10n.tr('uiFontSystemHint')} · ${UiFonts.sample}',
                'roboto' => '${l10n.tr('uiFontRobotoHint')} · ${UiFonts.sample}',
                _ => UiFonts.sample,
              },
              style: TextStyle(fontFamily: family(f)),
            ),
            value: f.id,
            groupValue: UiFonts.resolve(settings.uiFont, platform).id,
            onChanged: (v) => notifier.setUiFont(v ?? 'roboto'),
          ),
        const _CustomFontTile(),
        if (settings.dyslexiaFont)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.s),
            child: Text(l10n.tr('uiFontDyslexiaNote'), style: Theme.of(context).textTheme.bodySmall),
          ),
      ]),

      // ── Масштаб шрифта ──
      SettingsSectionTitle('${l10n.tr('fontSize')} · ${(settings.fontScale * 100).round()}%'),
      SettingsGroup(children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
          child: Slider(
            min: 0.8,
            max: 1.6,
            divisions: 8,
            value: settings.fontScale.clamp(0.8, 1.6),
            label: '${(settings.fontScale * 100).round()}%',
            onChanged: (v) => notifier.setFontScale(v),
          ),
        ),
      ]),

      // ── Масштаб интерфейса (1.6.12) ──
      SettingsSectionTitle(l10n.tr('uiScaleTitle')),
      SettingsGroup(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xs),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Wrap(
              spacing: Space.s,
              runSpacing: Space.xs,
              children: [
                for (final v in [0.0, ...UiZoom.manual])
                  ChoiceChip(
                    label: Text(v == 0 ? l10n.tr('uiScaleAuto') : '${(v * 100).round()}%'),
                    selected: settings.uiScale == v ||
                        (v != 0 && settings.uiScale > 0 && (settings.uiScale - v).abs() < 0.001),
                    onSelected: (_) => notifier.setUiScale(v),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.s),
          child: Text(
            l10n.tr('uiScaleHint').replaceAll('{n}', '${(UiZoom.current * 100).round()}'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ]),
    ]);
  }
}

/// Начальный экран (2.7.4): почта, «Мой день» или «Сводка ящиков»; на него
/// ведёт «Назад» с других разделов. С 05.12.2026 — в «Списке писем», рядом с
/// «Открывать при запуске».
class StartScreenSection extends ConsumerWidget {
  const StartScreenSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final myDayOn = ref.watch(settingsProvider.select((s) => s.myDay));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('startScreen'), help: l10n.tr('startScreenHint')),
      SettingsGroup(children: [
        for (final o in [
          (StartScreen.mail, l10n.mail),
          if (myDayOn) (StartScreen.myDay, l10n.tr('myDay')),
          (StartScreen.board, l10n.tr('boardTitle')),
        ])
          AppRadioTile<StartScreen>(
            key: ValueKey('start_${o.$1.name}'),
            title: Text(o.$2),
            value: o.$1,
            groupValue: !myDayOn && ref.watch(startScreenProvider) == StartScreen.myDay
                ? StartScreen.mail
                : ref.watch(startScreenProvider),
            onChanged: (v) => ref.read(startScreenProvider.notifier).set(v ?? StartScreen.mail),
          ),
      ]),
    ]);
  }
}

/// Разделы бокового меню (везде); телефон: сторона меню и нижняя панель.
class PhoneLayoutSections extends ConsumerWidget {
  const PhoneLayoutSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final hidden = ref.watch(hiddenDrawerSectionsProvider);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // ── Разделы бокового меню (2.7.17, просьба пользователей 07.12.2026) ──
      // Убранный раздел (здесь или долгим нажатием на его заголовок в меню)
      // возвращается только здесь; «Настройки» в меню остаются всегда.
      SettingsSectionTitle(l10n.tr('drawerSectionsTitle'), help: l10n.tr('drawerSectionsHelp')),
      SettingsGroup(children: [
        for (final (section, icon, title) in [
          (DrawerSection.folders, AppIcons.folder, l10n.tr('folders')),
          (DrawerSection.smart, AppIcons.manage_search, l10n.tr('smartFolders')),
          (DrawerSection.favorites, AppIcons.star, l10n.tr('favorites')),
        ])
          SettingsSwitchItem(
            key: ValueKey('drawerSection_${section.name}'),
            icon: icon,
            title: title,
            value: !hidden.contains(section),
            onChanged: (v) => ref.read(hiddenDrawerSectionsProvider.notifier).setVisible(section, v),
          ),
      ]),
      // ── Меню ящиков и папок (телефон, 1.6.40) ──
      // Слева (по умолчанию) или справа: портрет «Меню» внизу и свайп от
      // края — с выбранной стороны.
      if (!SettingsInSplit.of(context) && AppBottomBar.inUse(context)) ...[
        SettingsSectionTitle(l10n.tr('menuSideTitle')),
        SettingsGroup(children: [
          for (final o in [
            (false, l10n.tr('menuSideLeft'), l10n.tr('menuSideLeftHint')),
            (true, l10n.tr('menuSideRight'), l10n.tr('menuSideRightHint')),
          ])
            AppRadioTile<bool>(
              title: Text(o.$2),
              subtitle: Text(o.$3),
              value: o.$1,
              groupValue: ref.watch(menuOnRightProvider),
              onChanged: (v) => ref.read(menuOnRightProvider.notifier).set(v ?? false),
            ),
        ]),
        // ── Нижняя панель (2.2.0): какие разделы по краям от «Создать» ──
        const PhoneBarSection(),
      ],
    ]);
  }
}

/// Виджеты на рабочем столе: тема и фон.
class WidgetLookSections extends ConsumerWidget {
  const WidgetLookSections({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // ── Виджеты на рабочем столе: тема (Android и iPhone, 1.7.0) и
      // фон (Android, 1.6.49) ──
      if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) ...[
        SettingsSectionTitle(l10n.tr('widgetThemeTitle'), help: l10n.tr('widgetThemeHelp')),
        SettingsGroup(children: [
          for (final o in [
            (0, l10n.tr('widgetThemeSystem')),
            (1, l10n.tr('widgetThemeLight')),
            (2, l10n.tr('widgetThemeDark')),
          ])
            AppRadioTile<int>(
              title: Text(o.$2),
              value: o.$1,
              groupValue: ref.watch(widgetThemeProvider),
              onChanged: (v) => ref.read(widgetThemeProvider.notifier).set(v ?? 0),
            ),
        ]),
      ],
      if (!kIsWeb && Platform.isAndroid) ...[
        SettingsSectionTitle(l10n.tr('widgetBgTitle'), help: l10n.tr('widgetBgHelp')),
        SettingsGroup(children: [
          for (final o in [
            (0, l10n.tr('widgetBgNormal'), null),
            (1, l10n.tr('widgetBgSoft'), l10n.tr('widgetBgSoftHint')),
            (2, l10n.tr('widgetBgNone'), l10n.tr('widgetBgNoneHint')),
          ])
            AppRadioTile<int>(
              title: Text(o.$2),
              subtitle: o.$3 == null ? null : Text(o.$3!),
              value: o.$1,
              groupValue: ref.watch(widgetBackgroundProvider),
              onChanged: (v) => ref.read(widgetBackgroundProvider.notifier).set(v ?? 0),
            ),
        ]),
      ],
    ]);
  }
}

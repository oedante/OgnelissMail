// lib/features/settings/widgets/look_sections.dart
// Части экранов настроек о виде (12.11.2026 — из «Общих» в «Оформление»;
// 05.12.2026 — разбор настроек, согласовано владельцем): тёплый фон
// страницы — «Оформление»; шрифт, размер и масштаб, сторона меню и нижняя
// панель телефона — «Текст и экран»; начальный экран — «Список писем»;
// тема и фон виджетов — «Виджеты».

import 'dart:async' show unawaited;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/appearance.dart' show ListDensity;
import '../../../l10n/languages.g.dart' show kAppLanguages;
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
import '../../../services/mail/compose_style_service.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import 'own_font_pick.dart';
import '../../../widgets/common/adaptive_layout.dart' show AdaptiveLayout;

/// Язык приложения: все языки (kAppLanguages, 27) — строкой с выбором в
/// шторке, у каждого — название на нём самом и по-английски.
class LanguageSection extends ConsumerWidget {
  const LanguageSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(settingsProvider.select((s) => s.locale.languageCode));
    final lang = AppLocalizations.languageOf(current);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('language')),
      SettingsGroup(children: [
        SettingsItem(
          icon: AppIcons.language,
          title: lang?.name ?? current,
          subtitle: lang?.english,
          onTap: () async {
            final set = ref.read(settingsProvider.notifier).setLocale;
            final picked = await showChoiceSheet<String>(
              context,
              title: l10n.tr('language'),
              selected: current,
              entries: [
                for (final lang in kAppLanguages)
                  AppMenuEntry(
                      value: lang.code, label: lang.name, subtitle: lang.name == lang.english ? null : lang.english),
              ],
            );
            if (picked != null && picked != current) await set(Locale(picked));
          },
        ),
      ]),
    ]);
  }
}

/// «Плотность ленты» — одна настройка: в «Оформлении и тексте» и строкой в
/// «Списке и чтении».
String listDensityLabel(ListDensity v, AppLocalizations l10n) => l10n.tr(switch (v) {
      ListDensity.compact => 'apDensityCompact',
      ListDensity.normal => 'apDensityNormal',
      ListDensity.comfortable => 'apDensityComfortable',
    });

class ListDensityItem extends ConsumerWidget {
  const ListDensityItem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final current = ref.watch(settingsProvider.select((s) => s.listDensity));
    return SettingsItem(
      key: const ValueKey('list_density'),
      icon: AppIcons.density_medium,
      title: l10n.tr('apDensity'),
      value: listDensityLabel(current, l10n),
      onTap: () async {
        final set = ref.read(settingsProvider.notifier).setListDensity;
        final picked = await showChoiceSheet<ListDensity>(
          context,
          title: l10n.tr('apDensity'),
          selected: current,
          entries: [for (final v in ListDensity.values) AppMenuEntry(value: v, label: listDensityLabel(v, l10n))],
        );
        if (picked != null) await set(picked);
      },
    );
  }
}

/// Поворот экрана (телефон и планшет).
class RotationSection extends ConsumerWidget {
  const RotationSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('sectionScreen')),
      SettingsGroup(children: [
        SettingsSwitchItem(
          icon: AppIcons.screen_rotation,
          title: l10n.tr('allowRotation'),
          subtitle: l10n.tr('allowRotationShort'),
          hint: l10n.tr('allowRotationDesc'),
          value: ref.watch(settingsProvider.select((s) => s.allowRotation)),
          onChanged: ref.read(settingsProvider.notifier).setAllowRotation,
        ),
      ]),
    ]);
  }
}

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

/// Свои шрифты: файлы TTF и OTF с устройства (26.12.2026, просьба на
/// форуме; с 27.12.2026 — несколько, они же — в письмах). Нажатие — включить,
/// корзина — убрать, последней строкой — добавить.
class _OwnFontTiles extends ConsumerStatefulWidget {
  const _OwnFontTiles();

  @override
  ConsumerState<_OwnFontTiles> createState() => _OwnFontTilesState();
}

class _OwnFontTilesState extends ConsumerState<_OwnFontTiles> {
  bool _bad = false;

  @override
  void initState() {
    super.initState();
    // Каждый — своим начертанием, как и остальные шрифты списка.
    unawaited(UiFontLoader.loadOwn());
  }

  Future<void> _select(OwnFont f) async {
    await UiFontLoader.selectOwn(ref.read(sharedPrefsProvider), f);
    await ref.read(settingsProvider.notifier).setUiFont(UiFonts.customId);
  }

  Future<void> _add() async {
    final r = await pickOwnFont(ref.read(sharedPrefsProvider));
    if (r.font != null && mounted) await _select(r.font!);
    if (mounted) setState(() => _bad = r.bad);
  }

  Future<void> _remove(OwnFont f, {required bool selected}) async {
    final l10n = AppLocalizations.of(context);
    if (!await confirmDestructive(context, title: l10n.tr('deleteNamedQ').replaceAll('{name}', f.name)) || !mounted) {
      return;
    }
    if (selected) await ref.read(settingsProvider.notifier).setUiFont('roboto');
    await UiFontLoader.removeOwn(ref.read(sharedPrefsProvider), f);
    if (!mounted || UiFontLoader.own.any((x) => x.css == f.css)) return;
    await ref.read(composeStylesProvider.notifier).forgetFont(f.css);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(uiFontRevisionProvider);
    final l10n = AppLocalizations.of(context);
    final uiFont = ref.watch(settingsProvider.select((s) => s.uiFont));
    final current =
        UiFonts.resolve(uiFont, Theme.of(context).platform).id == UiFonts.customId ? UiFontLoader.customFamily : null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final f in UiFontLoader.own)
        AppRadioTile<String>(
          key: ValueKey('own_font_${f.name}'),
          title: Text(f.name, style: TextStyle(fontFamily: f.isLoaded ? f.family : null)),
          subtitle: Text(UiFonts.sample, style: TextStyle(fontFamily: f.isLoaded ? f.family : null)),
          secondary: IconButton(
            icon: const Icon(AppIcons.delete),
            tooltip: l10n.tr('delete'),
            onPressed: () => _remove(f, selected: current == f.family),
          ),
          value: f.family,
          groupValue: current,
          onChanged: (_) => _select(f),
        ),
      SettingsItem(
        key: const ValueKey('own_font_add'),
        icon: AppIcons.add,
        title: l10n.tr('uiFontAdd'),
        subtitle: l10n.tr('uiFontCustomHint'),
        onTap: _add,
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
        const _OwnFontTiles(),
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
          (DrawerSection.favorites, AppIcons.star, l10n.tr('favorites')),
        ])
          SettingsSwitchItem(
            key: ValueKey('drawerSection_${section.name}'),
            icon: icon,
            title: title,
            value: !hidden.contains(section),
            onChanged: (v) => ref.read(hiddenDrawerSectionsProvider.notifier).setVisible(section, v),
          ),
        // Планшет и компьютер: ящики, разделы, папки и избранное — по порядку.
        if (AppBottomBar.desktopPlatform || AdaptiveLayout.isTablet(context))
          SettingsItem(
            key: const ValueKey('drawer_order'),
            icon: AppIcons.swap_vert,
            title: l10n.tr('orderTitle'),
            subtitle: l10n.tr('orderRowHint'),
            onTap: () => context.push('/settings/menu-order'),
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

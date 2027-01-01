// lib/features/settings/screens/accessibility_screen.dart
// Полный экран специальных возможностей (Экран 10 из ТЗ).
// Высокая контрастность, крупный текст, дальтонизм, дислексия,
// экранный диктор, голосовое управление, уменьшение движения.

import 'dart:async';

import '../../../widgets/ui/action_sheet.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../providers/settings_provider.dart';
import '../../../widgets/common/keyboard_shortcuts.dart' show showKeyboardHelp;
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import 'package:go_router/go_router.dart';
import '../../../core/utils/action_time.dart';
import '../../../data/providers/shared_prefs_provider.dart';


/// Windows, Mac, Linux: клавиатура вместо жестов.
bool get _desktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// «Время на отмену действия», секунды (27.12.2026): сколько на экране
/// «Вернуть» и строки с кнопкой.
class ActionTimeNotifier extends Notifier<int> {
  @override
  int build() => ActionTime.seconds;

  Future<void> set(int seconds) async {
    await ActionTime.set(ref.read(sharedPrefsProvider), seconds);
    state = seconds;
  }
}

final actionTimeProvider = NotifierProvider<ActionTimeNotifier, int>(ActionTimeNotifier.new);

class AccessibilityScreen extends ConsumerWidget {
  const AccessibilityScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        title: BarTitle(l10n.tr('accessibility')),
      )),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          // ── ВИЗУАЛЬНЫЕ ──
          SettingsSectionTitle(l10n.tr('a11yVisual')),
          SettingsGroup(children: [
            SettingsSwitchItem(
              icon: AppIcons.contrast,
              title: l10n.tr('highContrast'),
              subtitle: l10n.tr(MediaQuery.highContrastOf(context) ? 'a11yFromSystem' : 'highContrastDesc'),
              value: settings.highContrast || MediaQuery.highContrastOf(context),
              onChanged: MediaQuery.highContrastOf(context) ? null : notifier.setHighContrast,
            ),
            // Размер шрифта — одна настройка, в «Тексте и экране»; второй
            // ползунок под другим названием путал (26.12.2026).
            SettingsItem(
              icon: AppIcons.format_size,
              title: l10n.tr('fontSize'),
              subtitle: '${(settings.fontScale * 100).round()}%',
              onTap: () => context.push('/settings/general'),
            ),
            SettingsItem(
              icon: AppIcons.palette,
              title: l10n.tr('colorBlind'),
              subtitle: _colorBlindLabel(settings.colorBlindMode, l10n),
              onTap: () => _showColorBlindPicker(context, ref, settings),
            ),
            SettingsSwitchItem(
              icon: AppIcons.font_download,
              title: l10n.tr('dyslexiaFont'),
              subtitle: l10n.tr('dyslexiaFontDesc'),
              value: settings.dyslexiaFont,
              onChanged: (v) => notifier.setDyslexiaFont(v),
            ),
          ]),

          // ── ДВИЖЕНИЕ ──
          SettingsSectionTitle(l10n.tr('a11yMotion')),
          SettingsGroup(children: [
            // «Анимации интерфейса» — появление новых писем в ленте. Убраны
            // 09.10.2026 (дёргались на тестовых телефонах), с 05.12.2026 — на
            // пробе в «Экспериментальном», с 06.12.2026 включены по умолчанию
            // и стоят здесь (владелец: «Давай включим анимацию по-умолчанию»).
            // «Уменьшить движение» важнее — тогда выключатель неактивен.
            SettingsSwitchItem(
              icon: AppIcons.auto_awesome,
              title: l10n.tr('uiAnimations'),
              subtitle: l10n.tr(settings.reduceMotion ? 'uiAnimationsReduced' : 'uiAnimationsExpDesc'),
              hint: l10n.tr('uiAnimationsHint'),
              value: settings.uiAnimations && !settings.reduceMotion,
              onChanged: settings.reduceMotion ? null : notifier.setUiAnimations,
            ),
            SettingsSwitchItem(
              icon: AppIcons.animation,
              title: l10n.tr('reduceMotion'),
              subtitle: l10n.tr('reduceMotionDesc'),
              value: settings.reduceMotion,
              onChanged: (v) => notifier.setReduceMotion(v),
            ),
          ]),

          // ── УПРАВЛЕНИЕ ──
          SettingsSectionTitle(l10n.tr('a11yControl')),
          SettingsGroup(children: [
            // Компьютер — сочетания клавиш вместо жестов пальцем (2.6.4).
            if (_desktop)
              SettingsItem(
                icon: AppIcons.keyboard,
                title: l10n.tr('kbdShortcuts'),
                subtitle: l10n.tr('kbdShortcutsDesc'),
                onTap: () => unawaited(showKeyboardHelp(context)),
              )
            else
              SettingsItem(
                icon: AppIcons.gesture,
                title: l10n.tr('gestureNav'),
                subtitle: l10n.tr('gestureNavDesc'),
                onTap: () => _showGestureHelp(context),
              ),
            SettingsItem(
              icon: AppIcons.undo,
              title: l10n.tr('actionTimeTitle'),
              subtitle: _actionTime(ref.watch(actionTimeProvider), l10n),
              onTap: () => _pickActionTime(context, ref),
            ),
          ]),

          // «Экранный диктор» (строка без действия) и плашка «соответствует
          // WCAG 2.1 AA» убраны (10.10.2026): обещали больше, чем проверено.
          // «Размер кнопок» и «Моно-звук» убраны раньше: ничего не меняли.
        ],
      ),
    );
  }

  String _actionTime(int seconds, AppLocalizations l10n) =>
      seconds == 0 ? l10n.tr('actionTimeUsual') : '$seconds ${l10n.tr('secShort')}';

  void _pickActionTime(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    unawaited(showChoiceSheet<int>(
      context,
      title: l10n.tr('actionTimeTitle'),
      selected: ref.read(actionTimeProvider),
      entries: [for (final s in ActionTime.choices) AppMenuEntry(value: s, label: _actionTime(s, l10n))],
    ).then((v) {
      if (v != null) ref.read(actionTimeProvider.notifier).set(v);
    }));
  }

  String _colorBlindLabel(int mode, AppLocalizations l10n) {
    switch (mode) {
      case 0: return l10n.tr('cbDisabled');
      case 1: return l10n.tr('cbProtanopiaFull');
      case 2: return l10n.tr('cbDeuteranopiaFull');
      case 3: return l10n.tr('cbTritanopiaFull');
      default: return l10n.tr('cbDisabled');
    }
  }

  void _showColorBlindPicker(
      BuildContext context, WidgetRef ref, AppSettings settings) {
    final l10n = AppLocalizations.of(context);
    // Карточкой (1.8.8), как меню «⋮»; текущий — с галочкой.
    unawaited(showChoiceSheet<int>(
      context,
      title: l10n.tr('colorBlindMode'),
      selected: settings.colorBlindMode,
      entries: [
        AppMenuEntry(value: 0, label: l10n.tr('cbDisabled')),
        AppMenuEntry(value: 1, label: l10n.tr('cbProtanopia'), subtitle: l10n.tr('cbProtanopiaDesc')),
        AppMenuEntry(value: 2, label: l10n.tr('cbDeuteranopia'), subtitle: l10n.tr('cbDeuteranopiaDesc')),
        AppMenuEntry(value: 3, label: l10n.tr('cbTritanopia'), subtitle: l10n.tr('cbTritanopiaDesc')),
      ],
    ).then((v) {
      if (v != null) ref.read(settingsProvider.notifier).setColorBlindMode(v);
    }));
  }


  void _showGestureHelp(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    showHelpSheet(context, title: l10n.tr('gesturesTitle'), text: l10n.tr('gesturesBody'));
  }
}

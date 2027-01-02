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
import '../widgets/settings_spot.dart' show openSettingsAt;
import '../../../core/utils/action_time.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../core/utils/motion.dart';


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
            // Размер шрифта — одна настройка, в «Оформлении и тексте»; второй
            // ползунок под другим названием путал (26.12.2026).
            SettingsItem(
              icon: AppIcons.format_size,
              title: l10n.tr('fontSize'),
              subtitle: '${(settings.fontScale * 100).round()}%',
              onTap: () => openSettingsAt(context, '/settings/appearance', 'fontSize'),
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
            // Один выбор (01.01.2027, просьба владельца) вместо двух
            // выключателей: скорость всех движений или «Без анимаций».
            // Системное «Убрать анимацию» важнее — тогда это и написано.
            SettingsItem(
              key: const ValueKey('motionSpeed'),
              icon: AppIcons.animation,
              title: l10n.tr('motionSpeed'),
              subtitle: l10n.tr(_systemStill(context) ? 'motionSystemOff' : _motionLabel(settings.motionSpeed)),
              hint: l10n.tr('motionHint'),
              onTap: () => _showMotionPicker(context, ref, l10n, settings),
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

  static bool _systemStill(BuildContext context) {
    final f = View.of(context).platformDispatcher.accessibilityFeatures;
    return f.disableAnimations || f.reduceMotion;
  }

  static String _motionLabel(MotionSpeed v) => switch (v) {
        MotionSpeed.off => 'motionOff',
        MotionSpeed.fast => 'motionFast',
        MotionSpeed.standard => 'motionStandard',
        MotionSpeed.slow => 'motionSlow',
      };

  void _showMotionPicker(BuildContext context, WidgetRef ref, AppLocalizations l10n, AppSettings settings) {
    unawaited(showChoiceSheet<MotionSpeed>(
      context,
      title: l10n.tr('motionSpeed'),
      selected: settings.motionSpeed,
      entries: [for (final v in MotionSpeed.values) AppMenuEntry(value: v, label: l10n.tr(_motionLabel(v)))],
    ).then((v) {
      if (v != null) ref.read(settingsProvider.notifier).setMotionSpeed(v);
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

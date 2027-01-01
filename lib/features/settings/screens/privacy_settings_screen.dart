// lib/features/settings/screens/privacy_settings_screen.dart
// «Безопасность» (05.12.2026, разбор настроек, согласовано владельцем):
// PIN-код при входе и «Защита писем» (фишинг и трекеры). Раньше — группа
// «Конфиденциальность» на главном экране; разрешения системы — в
// «Синхронизации и фоне», сертификаты и защита данных — в «Для опытных».
// «Названия в виджетах» при PIN-коде — 19.12.2026, просьба владельца.

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/security/managed_config.dart';
import '../../../services/security/pin_lock_service.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../providers/widget_prefs.dart' show widgetTitlesWithPinProvider;
import '../../../widgets/ui/confirm_dialog.dart';
import '../../../widgets/ui/app_dialog.dart';

class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pinState = ref.watch(pinLockProvider);
    final mdmPin = ref.watch(managedPolicyProvider.select((p) => p.requireAppLock));
    final widgetsHere = _widgetsSupported;
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('security')))),
      body: ReadableWidth(
        maxWidth: 720,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            SettingsGroup(children: [
              // Код при входе. Отпечаток или лицо — кнопкой на экране кода.
              SettingsSwitchItem(
                key: const ValueKey('privacy_pin'),
                icon: AppIcons.pin,
                title: l10n.tr('pinLock'),
                // Код требует организация (MDM) — выключить нельзя.
                subtitle: mdmPin ? l10n.tr('mdmPinRequired') : l10n.tr('pinLockDesc'),
                value: pinState.isPinSet,
                onChanged: mdmPin && pinState.isPinSet
                    ? null
                    : (v) {
                        if (v) {
                          _showSetPinDialog(context, ref, l10n);
                        } else {
                          unawaited(_removePin(context, ref, l10n));
                        }
                      },
              ),
              // Названия в виджетах при PIN-коде (19.12.2026): по умолчанию
              // скрыты. Только телефон и планшет; PIN-код требует
              // организация — переключателя нет, названия скрыты.
              if (pinState.isPinSet && !mdmPin && widgetsHere)
                SettingsSwitchItem(
                  key: const ValueKey('privacy_widget_titles'),
                  icon: AppIcons.widgets,
                  title: l10n.tr('pinWidgetTitles'),
                  subtitle: l10n.tr('pinWidgetTitlesDesc'),
                  value: ref.watch(widgetTitlesWithPinProvider),
                  onChanged: (v) => ref.read(widgetTitlesWithPinProvider.notifier).set(v),
                ),
              // «Защита писем» (2.7.2): фишинг, трекеры, картинки, спам.
              SettingsItem(
                key: const ValueKey('privacy_mail_protection'),
                icon: AppIcons.phishing,
                title: l10n.tr('mailProtection'),
                subtitle: l10n.tr('mailProtectionDesc'),
                onTap: () => context.push('/settings/mail/safety'),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  /// Выключить PIN-код — с вопросом: раньше его снимало одно касание
  /// (26.12.2026).
  Future<void> _removePin(BuildContext context, WidgetRef ref, AppLocalizations l10n) async {
    final pin = ref.read(pinLockProvider.notifier);
    if (await confirmDestructive(context,
        title: l10n.tr('pinRemoveQ'), message: l10n.tr('pinRemoveBody'), action: l10n.tr('turnOff'))) {
      await pin.removePin();
    }
  }

  void _showSetPinDialog(BuildContext context, WidgetRef ref, AppLocalizations l10n) {
    unawaited(showAppDialog<void>(context: context, builder: (_) => const SetPinDialog()));
  }
}

/// Новый PIN-код — дважды (26.12.2026): поле скрыто, и опечатка в
/// единственном вводе закрыла бы приложение кодом, которого никто не знает.
class SetPinDialog extends ConsumerStatefulWidget {
  const SetPinDialog({super.key});

  @override
  ConsumerState<SetPinDialog> createState() => _SetPinDialogState();
}

class _SetPinDialogState extends ConsumerState<SetPinDialog> {
  final _pin = TextEditingController();
  final _again = TextEditingController();
  final _againFocus = FocusNode();
  String? _pinError;
  String? _againError;

  @override
  void dispose() {
    _pin.dispose();
    _again.dispose();
    _againFocus.dispose();
    super.dispose();
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (_pin.text.length < 4) {
      setState(() => _pinError = l10n.tr('pinTooShort').replaceAll('{n}', '4'));
      return;
    }
    if (_pin.text != _again.text) {
      setState(() => _againError = l10n.tr('pinMismatch'));
      _againFocus.requestFocus();
      return;
    }
    final ok = await ref.read(pinLockProvider.notifier).setPin(_pin.text);
    if (!mounted) return;
    if (!ok) {
      setState(() => _pinError = l10n.tr('pinHint'));
      return;
    }
    unawaited(HapticFeedback.mediumImpact());
    Navigator.of(context).pop();
  }

  Widget _field(TextEditingController c, String label,
          {String? hint, String? error, FocusNode? focus, required VoidCallback onDone, bool first = false}) =>
      TextField(
        controller: c,
        focusNode: focus,
        autofocus: first,
        keyboardType: TextInputType.number,
        textInputAction: first ? TextInputAction.next : TextInputAction.done,
        // Только цифры: экран блокировки вводит только цифры, и PIN с
        // буквами навсегда закрыл бы доступ к приложению.
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 6,
        obscureText: true,
        onChanged: (_) {
          if (_pinError != null || _againError != null) setState(() => _pinError = _againError = null);
        },
        onSubmitted: (_) => onDone(),
        decoration: InputDecoration(labelText: label, helperText: hint, errorText: error),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      title: Text(l10n.tr('setPin')),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        _field(_pin, l10n.tr('pinCode'),
            hint: l10n.tr('pinHint'), error: _pinError, first: true, onDone: _againFocus.requestFocus),
        const SizedBox(height: Space.s),
        _field(_again, l10n.tr('pinConfirm'),
            error: _againError, focus: _againFocus, onDone: () => unawaited(_save(l10n))),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        FilledButton(onPressed: () => unawaited(_save(l10n)), child: Text(l10n.save)),
      ],
    );
  }
}

/// Виджеты рабочего стола есть только на Android и iPhone.
bool get _widgetsSupported =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

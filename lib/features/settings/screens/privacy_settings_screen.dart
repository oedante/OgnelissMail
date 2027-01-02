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

import '../../../services/security/tracker_blocker.dart' show trackerBlockerProvider;
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/security/managed_config.dart';
import '../../../services/security/pin_lock_service.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../widgets/managed_policy_section.dart';
import '../widgets/settings_spot.dart' show openSettingsAt;
import '../providers/widget_prefs.dart' show widgetTitlesWithPinProvider;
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
                          _showRemovePinDialog(context);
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
              // Картинки из интернета — внутри «Защиты писем», рядом с
              // трекерами; здесь видно, загружаются ли.
              SettingsItem(
                key: const ValueKey('privacy_images'),
                icon: AppIcons.image,
                title: l10n.tr('setExtImages'),
                value: l10n.tr(ref.watch(trackerBlockerProvider).blockExternalImages ? 'valueOff' : 'valueOn'),
                onTap: () => openSettingsAt(context, '/settings/mail/safety', 'loadRemoteImages'),
              ),
            ]),
            // Сертификаты серверов и защита данных — их настраивает
            // организация или администратор (было в «Для опытных»).
            const SizedBox(height: Space.l),
            SettingsGroup(children: [
              SettingsItem(
                key: const ValueKey('adv_conn_security'),
                icon: AppIcons.verified_user,
                title: l10n.tr('connectionSecurity'),
                subtitle: l10n.tr('connectionSecurityDesc'),
                onTap: () => context.push('/settings/security'),
              ),
              SettingsItem(
                key: const ValueKey('adv_dlp'),
                icon: AppIcons.shield,
                title: l10n.tr('dlpTitle'),
                subtitle: l10n.tr('dlpSettingsDesc'),
                onTap: () => context.push('/settings/dlp'),
              ),
            ]),
            // Что задано организацией (MDM) — только если задано.
            const ManagedPolicySection(),
          ],
        ),
      ),
    );
  }

  /// Выключить PIN-код — только зная его (ревизия 2027, этап 2): чужие руки
  /// у открытого приложения иначе снимали защиту двумя касаниями.
  void _showRemovePinDialog(BuildContext context) {
    unawaited(showAppDialog<void>(context: context, builder: (_) => const RemovePinDialog()));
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

/// Выключить PIN-код: ввести его или подтвердить отпечатком (лицом). Ошибки
/// считаются вместе с экраном входа — пауза после пяти общая.
class RemovePinDialog extends ConsumerStatefulWidget {
  const RemovePinDialog({super.key});

  @override
  ConsumerState<RemovePinDialog> createState() => _RemovePinDialogState();
}

class _RemovePinDialogState extends ConsumerState<RemovePinDialog> {
  final _pin = TextEditingController();
  bool _busy = false;
  bool _wrong = false;

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _remove(Future<bool> Function(PinLockNotifier pin) check) async {
    if (_busy) return;
    setState(() => _busy = true);
    final pin = ref.read(pinLockProvider.notifier);
    var ok = false;
    try {
      ok = await check(pin);
      if (ok) await pin.removePin();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (ok && mounted) Navigator.of(context).pop();
  }

  void _byPin() => unawaited(_remove((pin) async {
        final ok = await pin.verifyPin(_pin.text);
        if (!ok && mounted) {
          _pin.clear();
          setState(() => _wrong = true);
        }
        return ok;
      }));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final state = ref.watch(pinLockProvider);
    final error = state.isBlocked
        ? '${l10n.tr('blockedUseBiometrics')} (${state.blockedLeft.inSeconds + 1}s)'
        : _wrong
            ? '${l10n.tr('wrongPin')} (${state.failedAttempts}/${PinLockNotifier.maxAttempts})'
            : null;
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Text(l10n.tr('pinRemoveQ')),
      scrollable: true,
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(l10n.tr('pinRemoveBody')),
        const SizedBox(height: Space.m),
        TextField(
          key: const ValueKey('pin_remove_field'),
          controller: _pin,
          autofocus: true,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 6,
          obscureText: true,
          onChanged: (_) {
            if (_wrong) setState(() => _wrong = false);
          },
          onSubmitted: (_) => _byPin(),
          decoration: InputDecoration(labelText: l10n.tr('enterPin'), errorText: error, errorMaxLines: 3),
        ),
        // Код забыт, а вход по отпечатку работает — выключить можно и так.
        if (ManagedPolicy.current.allowBiometrics)
          TextButton.icon(
            onPressed: _busy ? null : () => unawaited(_remove((pin) => pin.authenticateBiometric())),
            icon: const Icon(AppIcons.fingerprint),
            label: Text(l10n.tr('loginBiometric')),
          ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        FilledButton(
          key: const ValueKey('pin_remove_ok'),
          style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
          onPressed: _busy || state.isBlocked ? null : _byPin,
          child: Text(l10n.tr('turnOff')),
        ),
      ],
    );
  }
}

/// Виджеты рабочего стола есть только на Android и iPhone.
bool get _widgetsSupported =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

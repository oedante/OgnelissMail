// lib/features/settings/screens/privacy_settings_screen.dart
// «Безопасность» (05.12.2026, разбор настроек, согласовано владельцем):
// PIN-код при входе и «Защита писем» (фишинг и трекеры). Раньше — группа
// «Конфиденциальность» на главном экране; разрешения системы — в
// «Синхронизации и фоне», сертификаты и защита данных — в «Для опытных».
// «Названия в виджетах» при PIN-коде — 19.12.2026, просьба владельца.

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

class PrivacySettingsScreen extends ConsumerWidget {
  const PrivacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final pinState = ref.watch(pinLockProvider);
    final mdmPin = ref.watch(managedPolicyProvider.select((p) => p.requireAppLock));
    final widgetsHere = _widgetsSupported;
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: Text(l10n.tr('security')))),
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
                          ref.read(pinLockProvider.notifier).removePin();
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

  void _showSetPinDialog(BuildContext context, WidgetRef ref, AppLocalizations l10n) {
    final controller = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tr('setPin')),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          // Только цифры: экран блокировки вводит только цифры, и PIN с
          // буквами навсегда закрыл бы доступ к приложению.
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          maxLength: 6,
          obscureText: true,
          decoration: InputDecoration(hintText: l10n.tr('pinHint')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l10n.cancel)),
          FilledButton(
              onPressed: () {
                if (controller.text.length >= 4) {
                  ref.read(pinLockProvider.notifier).setPin(controller.text);
                  Navigator.of(ctx).pop();
                  HapticFeedback.mediumImpact();
                }
              },
              child: Text(l10n.save)),
        ],
      ),
    );
  }
}

/// Виджеты рабочего стола есть только на Android и iPhone.
bool get _widgetsSupported =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

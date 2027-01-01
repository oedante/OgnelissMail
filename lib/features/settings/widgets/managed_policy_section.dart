// lib/features/settings/widgets/managed_policy_section.dart
//
// «Управляется организацией» (MDM, 1.10.5): вверху настроек, если
// организация задала политику через систему управления устройствами. Что
// именно задано и как связаться с ИТ-поддержкой. Сами запреты действуют в
// местах действий (managed_config.dart).

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/system_proxy.dart' show SystemProxy;
import '../../../core/security/client_cert_store.dart' show ClientCertStore;
import '../../../core/theme/app_icons.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/security/managed_config.dart';
import '../../../widgets/common/inline_notice.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../contacts/phone_actions.dart';

class ManagedPolicySection extends ConsumerWidget {
  const ManagedPolicySection({super.key});

  /// Что задано политикой — строки для списка (значок и текст). Запрета
  /// снимков экрана iPhone не даёт — там его не показываем.
  static List<(IconData, String)> rules(ManagedPolicy p, AppLocalizations l10n, {bool ios = false}) => [
        if (p.hasAccount) (AppIcons.alternate_email, l10n.tr('mdmRuleAccount').replaceAll('{email}', p.accountEmail!)),
        if (p.allowedDomains.isNotEmpty)
          (AppIcons.domain, l10n.tr('mdmRuleDomains').replaceAll('{domains}', p.allowedDomains.join(', '))),
        if (p.requireAppLock) (AppIcons.pin, l10n.tr('mdmRuleAppLock').replaceAll('{n}', '${p.minPinLength}')),
        if (p.blockScreenshots && !ios) (AppIcons.screenshot_monitor, l10n.tr('mdmRuleScreenshots')),
        if (p.blockShare) (AppIcons.share, l10n.tr('mdmRuleShare')),
        if (p.blockOpenIn) (AppIcons.open_in_new_off, l10n.tr('mdmRuleOpenIn')),
        if (p.blockCopy) (AppIcons.content_copy, l10n.tr('mdmRuleCopy')),
        if (p.hideNotificationContent) (AppIcons.notifications_off, l10n.tr('mdmRuleNotifications')),
        // 2.2.0 (план 08.11.2026 п. 1).
        if (p.maxSyncDays != null) (AppIcons.history, l10n.tr('mdmRuleSyncDays').replaceAll('{n}', '${p.maxSyncDays}')),
        if (p.blockAttachmentDownload) (AppIcons.attach_file, l10n.tr('mdmRuleAttachments')),
        if (p.pinTimeoutMinutes != null)
          (AppIcons.lock_clock, l10n.tr('mdmRulePinTimeout').replaceAll('{n}', '${p.pinTimeoutMinutes}')),
        if (!p.allowBiometrics) (AppIcons.fingerprint, l10n.tr('mdmRuleNoBiometrics')),
        if (p.blockExternalServices) (AppIcons.cloud_off, l10n.tr('mdmRuleExternal')),
        if (p.accountLocked && p.hasAccount) (AppIcons.lock, l10n.tr('mdmRuleAccountLocked')),
        if (p.accountTransport != null)
          (AppIcons.dns, l10n.tr('mdmRuleTransport').replaceAll('{t}', p.accountTransport == 'eas' ? 'ActiveSync' : 'EWS')),
        if (p.requireTls) (AppIcons.lock, l10n.tr('mdmRuleTls')),
        if (p.trustedCaPem != null) (AppIcons.verified_user, l10n.tr('mdmRuleOrgCa')),
        if (!p.allowUserCertTrust) (AppIcons.no_encryption, l10n.tr('mdmRuleNoUserCerts')),
        // A6: письма рабочих ящиков.
        if (p.requireSmimeSign) (AppIcons.verified_user, l10n.tr('mdmRuleSmimeSign')),
        if (p.requireSmimeEncrypt) (AppIcons.shield, l10n.tr('mdmRuleSmimeEncrypt')),
        if (p.smimeCaPem != null) (AppIcons.workspace_premium, l10n.tr('mdmRuleSmimeCa')),
        if (p.requireDlp) (AppIcons.policy, l10n.tr('mdmRuleDlp')),
        if (p.blockDeviceContacts) (AppIcons.contacts, l10n.tr('mdmRuleDeviceContacts')),
        if (p.blockDeviceCalendar) (AppIcons.event_busy, l10n.tr('mdmRuleDeviceCalendar')),
        // 2.6.5: прокси организации (без данных входа); PAC на Android
        // задаёт политика устройства, ключ pac_url там не действует.
        if (_proxyText(p) case final proxy?) (AppIcons.dns, l10n.tr('mdmRuleProxy').replaceAll('{proxy}', proxy)),
        // 2.6.5: сертификат клиента организации (mTLS).
        if (p.hasClientCert)
          (
            AppIcons.badge,
            l10n.tr('mdmRuleClientCert').replaceAll(
                '{domains}',
                ClientCertStore.instance?.items.where((c) => c.managed).firstOrNull?.domains.join(', ') ??
                    (p.clientCertDomains ?? '—')),
          ),
      ];

  static String? _proxyText(ManagedPolicy p) {
    final hop = SystemProxy.parseProxy(p.httpProxy);
    if (hop != null) return '$hop';
    final pac = p.pacUrl;
    if (pac == null || defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.linux) {
      return null;
    }
    final host = Uri.tryParse(pac)?.host ?? '';
    return host.isEmpty ? 'PAC' : 'PAC ($host)';
  }

  /// Ссылка для контакта поддержки: адрес — письмо, телефон — звонок,
  /// ссылка — браузер; иначе — нет.
  static Uri? contactUri(String c) {
    final s = c.trim();
    if (RegExp(r'^https?://', caseSensitive: false).hasMatch(s)) return Uri.tryParse(s);
    if (RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(s)) return Uri(scheme: 'mailto', path: s);
    final digits = s.replaceAll(RegExp(r'[\s()\-]'), '');
    if (RegExp(r'^\+?\d{5,15}$').hasMatch(digits)) return Uri(scheme: 'tel', path: digits);
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref.watch(managedPolicyProvider);
    if (!p.isManaged) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final org = p.orgName;
    final contact = p.supportContact;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SettingsSectionTitle(l10n.tr('mdmTitle')),
      SettingsGroup(children: [
        SettingsItem(
          key: const ValueKey('mdm_org'),
          icon: AppIcons.admin_panel_settings,
          title: org ?? l10n.tr('mdmTitle'),
          subtitle: l10n.tr('mdmDesc'),
          onTap: null,
        ),
        for (final (icon, text) in rules(p, l10n, ios: !kIsWeb && Platform.isIOS))
          SettingsItem(icon: icon, title: text, onTap: null),
        if (contact != null)
          SettingsItem(
            icon: AppIcons.support_agent,
            title: l10n.tr('mdmSupport'),
            subtitle: contact,
            onTap: () async {
              final uri = contactUri(contact);
              // Телефон — как у любого номера в приложении.
              if (uri?.scheme == 'tel') return PhoneActions.call(contact, l10n, context: context);
              if (uri != null && await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
              await Clipboard.setData(ClipboardData(text: contact));
              showInlineNotice(l10n.tr('copied'));
            },
          ),
      ]),
    ]);
  }
}

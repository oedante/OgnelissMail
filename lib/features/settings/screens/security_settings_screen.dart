// lib/features/settings/screens/security_settings_screen.dart
// Настройки безопасности соединения: режим certificate pinning,
// доверенные домены (приём корп. CA) и правила пиннинга (домен → SHA-256).

import '../../../widgets/ui/app_radio_tile.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/certificate_pinning_service.dart';
import '../../../core/theme/app_theme.dart';
import '../widgets/ca_certificates_section.dart';
import '../widgets/client_certificates_section.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import '../widgets/domain_dialog.dart';
import '../../../widgets/ui/app_dialog.dart';
import '../../../widgets/ui/motion_widgets.dart';

class SecuritySettingsScreen extends ConsumerStatefulWidget {
  const SecuritySettingsScreen({super.key});

  @override
  ConsumerState<SecuritySettingsScreen> createState() => _SecuritySettingsScreenState();
}

class _SecuritySettingsScreenState extends ConsumerState<SecuritySettingsScreen> {
  late CertificatePinningService _svc;

  @override
  void initState() {
    super.initState();
    _svc = ref.read(certPinningProvider);
  }

  String _modeLabel(PinningMode m, AppLocalizations l10n) {
    switch (m) {
      case PinningMode.off: return l10n.tr('pinOffLabel');
      case PinningMode.trustStore: return l10n.tr('pinTrustStoreLabel');
      case PinningMode.pinned: return l10n.tr('pinPinnedLabel');
    }
  }

  String _modeDesc(PinningMode m, AppLocalizations l10n) {
    switch (m) {
      case PinningMode.off: return l10n.tr('pinOffDesc');
      case PinningMode.trustStore: return l10n.tr('pinTrustStoreDesc');
      case PinningMode.pinned: return l10n.tr('pinPinnedDesc');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('connectionSecurity')))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xxl),
        children: [
          // ── Центры сертификации: Минцифры, с устройства, импортированные ──
          const CaCertificatesSection(),

          // ── Сертификаты клиента (2.6.5): сервер требует сертификат устройства ──
          const ClientCertificatesSection(),

          // ── Доверенные хосты и домены (самоподписанный сертификат или
          // корпоративный центр сертификации). Раньше один и тот же список
          // показывался на экране дважды — в двух разделах с разными
          // названиями и разными кнопками «Добавить».
          SettingsSectionTitle(l10n.tr('trustedSelfSignedHosts')),
          _hint(context, l10n.tr('trustedHostsDesc')),
          SettingsGroup(children: [
            if (_svc.trustedCaDomains.isEmpty)
              SettingsItem(icon: AppIcons.verified_user, title: l10n.tr('listEmpty'), onTap: null),
            for (final d in _svc.trustedCaDomains)
              SettingsItem(
                icon: AppIcons.verified_user,
                title: d,
                trailing: IconButton(
                  tooltip: l10n.tr('delete'),
                  icon: const Icon(AppIcons.close, size: Sizes.iconRow),
                  onPressed: () async {
                    await _svc.removeTrustedCaDomain(d);
                    if (mounted) setState(() {});
                  },
                ),
                onTap: null,
              ),
            SettingsItem(
              icon: AppIcons.add,
              title: l10n.tr('addHost'),
              trailing: const SizedBox.shrink(),
              onTap: _addTrustedHost,
            ),
          ]),

          // ── Режим проверки сертификатов — только в отладочной сборке ──
          // В выпускаемой «принимать все» не действует, а «строгий пиннинг»
          // работал так же, как стандартная проверка: правила сверяются,
          // только когда система сертификату не доверяет (1.6.2). Выбор,
          // который ничего не меняет, убран; правила ниже работают всегда.
          if (!kReleaseMode) ...[
          SettingsSectionTitle(l10n.tr('certCheckMode')),
          SettingsGroup(children: [
            for (final m in PinningMode.values)
              AppRadioTile<PinningMode>(
                title: Text(_modeLabel(m, l10n)),
                subtitle: Text(_modeDesc(m, l10n)),
                value: m,
                groupValue: _svc.mode,
                onChanged: (v) async {
                  await _svc.setMode(v!);
                  setState(() {});
                },
              ),
          ]),
          ],

          // ── Правила пиннинга ──
          SettingsSectionTitle(l10n.tr('pinningRules')),
          _hint(context, l10n.tr('pinningRulesDesc')),
          SettingsGroup(children: [
            if (_svc.rules.isEmpty)
              SettingsItem(icon: AppIcons.rule, title: l10n.tr('pinNoRules'), onTap: null),
            for (final r in _svc.rules)
              ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                leading: Icon(AppIcons.verified_user, color: theme.colorScheme.primary),
                // «=host» — сертификат, принятый при входе, только для этого хоста.
                title: Text(r.domain.startsWith('=') ? r.domain.substring(1) : r.domain),
                subtitle: Text('${r.sha256Fingerprints.length} ${l10n.tr('fingerprintsCount')}'),
                children: [
                  for (final fp in r.sha256Fingerprints)
                    ListTile(
                      dense: true,
                      title: Text(fp, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: TickButton(
                        icon: AppIcons.content_copy,
                        size: Sizes.iconInline,
                        label: l10n.tr('copy'),
                        done: l10n.tr('copied'),
                        onPressed: TickButton.copy(() => fp),
                      ),
                    ),
                  TextButton.icon(
                    icon: Icon(AppIcons.delete, color: theme.colorScheme.error),
                    label: Text(l10n.tr('deleteRule'), style: TextStyle(color: theme.colorScheme.error)),
                    onPressed: () async {
                      final ok = await confirmDestructive(context, title: l10n.tr('deleteRule'), message: r.domain);
                      if (!ok) return;
                      await _svc.removeRule(r.domain);
                      if (mounted) setState(() {});
                    },
                  ),
                ],
              ),
            SettingsItem(
              icon: AppIcons.add,
              title: l10n.tr('addPinRule'),
              trailing: const SizedBox.shrink(),
              onTap: _addPinRule,
            ),
          ]),
        ],
      ),
    );
  }

  Widget _hint(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
        child: Text(text,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
      );

  Future<void> _addTrustedHost() async {
    // Доменом может быть и адрес сервера в цифрах.
    final host = await askDomain(context,
        title: AppLocalizations.of(context).tr('trustedHost'), hint: 'mail.example.com / 192.0.2.10');
    if (host == null) return;
    await _svc.ensureTrustedCaDomain(host);
    if (mounted) setState(() {});
  }

  Future<void> _addPinRule() async {
    final rule = await showAppDialog<PinRule>(context: context, builder: (_) => const _PinRuleDialog());
    if (rule == null) return;
    await _svc.addRule(rule);
    if (mounted) setState(() {});
  }
}

/// Домен и отпечатки сертификата. Пустой или непохожий на SHA-256 отпечаток
/// не сохраняется: такое правило закрыло бы сервер совсем.
class _PinRuleDialog extends StatefulWidget {
  const _PinRuleDialog();

  @override
  State<_PinRuleDialog> createState() => _PinRuleDialogState();
}

class _PinRuleDialogState extends State<_PinRuleDialog> {
  final _domain = TextEditingController();
  final _prints = TextEditingController();
  bool _badDomain = false;
  bool _badPrint = false;

  @override
  void dispose() {
    _domain.dispose();
    _prints.dispose();
    super.dispose();
  }

  void _add() {
    final domain = cleanDomain(_domain.text);
    final lines = _prints.text.split('\n').map((s) => s.trim()).where((s) => s.isNotEmpty);
    final prints = lines.map(normalizeFingerprint).toList();
    setState(() {
      _badDomain = domain == null;
      _badPrint = prints.isEmpty || prints.contains(null);
    });
    if (domain == null || _badPrint) return;
    Navigator.of(context).pop(PinRule(domain: domain, sha256Fingerprints: prints.whereType<String>().toList()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AlertDialog(
      scrollable: true,
      title: Text(l10n.tr('addPinRule')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _domain,
            autofocus: true,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
                labelText: l10n.tr('domain'), errorText: _badDomain ? l10n.tr('domainInvalid') : null),
          ),
          const SizedBox(height: Space.s),
          TextField(
            controller: _prints,
            maxLines: 3,
            decoration: InputDecoration(
                labelText: l10n.tr('sha256FieldLabel'), errorText: _badPrint ? l10n.tr('pinFingerprintBad') : null),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.cancel)),
        FilledButton(onPressed: _add, child: Text(l10n.tr('add'))),
      ],
    );
  }
}

// lib/features/mail/widgets/peer_certificate_dialog.dart
// «Новый сертификат отправителя» (S/MIME): собеседник подписал письмо другим
// ключом. Удостоверяющие центры задаёт только организация, и тогда вопроса
// нет; в остальных ящиках шифровать новым ключом начинаем после согласия:
// отпечаток можно сверить с отправителем по телефону.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/models/account_model.dart' show AccountModel;
import '../../../l10n/app_localizations.dart';
import '../../../services/security/smime_service.dart';
import '../../../widgets/ui/app_dialog.dart';
import '../../../widgets/ui/motion_widgets.dart';

/// Что удостоверяющие центры организации говорят о сертификате [signer].
String smimeTrustText(SmimeTrust trust, SmimeCert signer, AppLocalizations l10n) => l10n
    .tr(switch (trust) {
      SmimeTrust.trusted => 'smimeCaOk',
      SmimeTrust.unknown => 'smimeCaNoList',
      SmimeTrust.untrusted => 'smimeCaOther',
      SmimeTrust.revoked => 'smimeCaRevoked',
    })
    .replaceAll('{issuer}', signer.issuerName);

/// Показать новый сертификат [email] и принять его, если человек согласен.
/// true — принят.
Future<bool> confirmPeerCertificate(BuildContext context, AccountModel account, String email) async {
  final svc = ProviderScope.containerOf(context, listen: false).read(smimeServiceProvider);
  final cert = svc.changedPeer(account, email);
  if (cert == null) return false;
  final l10n = AppLocalizations.of(context);
  final date = DateFormat.yMMMd(Localizations.localeOf(context).languageCode);
  final theme = Theme.of(context);
  final from = cert.notBefore, to = cert.notAfter;
  Widget row(String label, String value, {bool mono = false}) => Padding(
        padding: const EdgeInsets.only(top: Space.s),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: theme.textTheme.labelMedium),
          SelectableText(value,
              style: mono ? const TextStyle(fontFamily: 'monospace', fontSize: 12) : theme.textTheme.bodyMedium),
        ]),
      );
  final ok = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(AppIcons.gpp_maybe, color: theme.colorScheme.error),
      title: Text(l10n.tr('smimePeerNewTitle')),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l10n.tr('smimePeerNewBody').replaceAll('{email}', email)),
          row(l10n.tr('certSubject'), cert.commonName),
          if (cert.issuerName.isNotEmpty) row(l10n.tr('certIssuer'), cert.issuerName),
          if (from != null && to != null) row(l10n.tr('certValidity'), '${date.format(from)} — ${date.format(to)}'),
          row(l10n.tr('certFingerprint'), cert.fingerprintHex, mono: true),
        ]),
      ),
      actions: [
        TickButton.text(
          icon: AppIcons.content_copy,
          label: l10n.tr('copy'),
          done: l10n.tr('copied'),
          onPressed: TickButton.copy(() => cert.fingerprintHex),
        ),
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.tr('cancel'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.tr('accept'))),
      ],
    ),
  );
  if (ok != true) return false;
  await svc.acceptPeer(account.id, email, cert);
  return true;
}

// lib/features/compose/widgets/recipients_check.dart
// «Проверьте получателей» — внешние адресаты рабочего ящика. Одна проверка
// для редактора письма и для поручений (15.11.2026: поручение с рабочей
// почты ушло на yandex.ru без предупреждения, хотя оно включено, — Exchange
// Online отклонил письмо правилом организации).

import 'package:mail_engine/mail_engine.dart' show readableDomain;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/error_text.dart' show shortErrorText;
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/mail_domains.dart' show mailDomainOf, sameOrgDomain;
import '../../../data/models/account_model.dart';
import '../../../data/models/email_model.dart' show EmailAddress;
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/own_addresses.dart';
import '../../../services/security/smime_service.dart' show smimeServiceProvider;
import '../../../widgets/common/dlp_warning_dialog.dart';
import '../../../widgets/common/inline_notice.dart' show showInlineError;
import 'dlp_check.dart';
import '../../settings/providers/feature_flags_provider.dart';
import '../../../widgets/ui/app_dialog.dart';

/// Домены адресатов вне организации ящика [account].
///
/// Только для рабочего ящика (Exchange): с личной почты (Gmail, Яндекс) все
/// получатели «внешние», и предупреждение было бы на каждом письме. Домены
/// организации — по всем адресам ящика (адрес входа, основной с сервера,
/// алиасы) и с поддоменами («msk.corp.ru» — свой для «corp.ru»).
Set<String> externalDomainsOf(AccountModel? account, Iterable<String> emails) {
  if (account == null || !account.isMsExchange) return const {};
  final org = OwnAddresses.domains(account);
  if (org.isEmpty) return const {};
  final out = <String>{};
  for (final e in emails) {
    final d = mailDomainOf(e);
    if (d.isNotEmpty && !org.any((o) => sameOrgDomain(d, o))) out.add(d);
  }
  return out;
}

/// Строка предупреждения о внешних доменах.
String externalRecipientsLine(Set<String> domains, AppLocalizations l10n) => l10n
    .tr('externalRecipientsWarn')
    .replaceAll('{domains}', domains.take(5).map(readableDomain).join(', '))
    .replaceAll('{ellipsis}', domains.length > 5 ? '…' : '');

/// Окно «Проверьте получателей» со строками [lines]. true — отправлять.
Future<bool> showRecipientsWarning(BuildContext context, List<String> lines, {String? sendLabel}) async {
  final l10n = AppLocalizations.of(context);
  final ok = await showAppDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(AppIcons.warning, color: AppColors.accentOrangeText(ctx)),
      title: Text(l10n.tr('checkRecipients')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final t in lines) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text(t)),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.of(ctx).pop(false), child: Text(l10n.cancel)),
        FilledButton(onPressed: () => Navigator.of(ctx).pop(true), child: Text(sendLabel ?? l10n.tr('send'))),
      ],
    ),
  );
  return ok == true;
}

/// Письмо уйдёт не из редактора (поручение, проект): те же вопросы, что и у
/// обычного письма, — требования организации к шифрованию, «Защита данных»,
/// внешние адресаты. [text] и [files] — то, что написал и приложил человек.
/// true — отправлять.
Future<bool> confirmOutgoing(
  BuildContext context,
  AccountModel? account,
  Iterable<String> emails, {
  String text = '',
  List<String> files = const [],
  bool external = true,
}) async {
  if (account == null) return true;
  final c = ProviderScope.containerOf(context, listen: false);
  final l10n = AppLocalizations.of(context);
  final others = [for (final e in emails) if (!OwnAddresses.isMine(account, e)) e];
  final unmet = await c.read(smimeServiceProvider).unmet(account, others);
  if (unmet != null) {
    showInlineError(shortErrorText(unmet, l10n));
    return false;
  }
  if (text.trim().isNotEmpty || files.isNotEmpty) {
    final dlp = checkDlp(c.read,
        l10n: l10n,
        account: account,
        recipients: [for (final e in others) EmailAddress(email: e)],
        subject: '',
        body: text,
        attachmentNames: files);
    if (!context.mounted) return false;
    if (dlp != null && !await showDlpWarningDialog(context, dlp)) return false;
  }
  if (!external) return true;
  if (!context.mounted) return false;
  return confirmExternalRecipients(context, account, emails);
}

/// Письмо уйдёт внешним адресатам — спросить (если предупреждение включено
/// в настройках). true — отправлять.
Future<bool> confirmExternalRecipients(
  BuildContext context,
  AccountModel? account,
  Iterable<String> emails, {
  String? sendLabel,
}) async {
  if (!ProviderScope.containerOf(context, listen: false).read(featureFlagsProvider).confirmRecipients) return true;
  final ext = externalDomainsOf(account, emails);
  if (ext.isEmpty) return true;
  return showRecipientsWarning(context, [externalRecipientsLine(ext, AppLocalizations.of(context))],
      sendLabel: sendLabel);
}

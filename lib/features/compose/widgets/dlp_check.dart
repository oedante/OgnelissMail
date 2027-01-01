// lib/features/compose/widgets/dlp_check.dart
// «Защита данных» перед отправкой — одна проверка для «Отправить»,
// «Отправить позже» и быстрого ответа (26.12.2026). Раньше она стояла
// только в «Отправить»: письмо, которое запрещено отправлять, уходило через
// «Отправить позже» или строку «Ответить…».

import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../data/models/account_model.dart';
import '../../../data/models/email_model.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/security/dlp_service.dart';
import '../../../services/security/managed_config.dart' show ManagedPolicy;
import '../../settings/providers/settings_provider.dart';
import '../../settings/screens/dlp_settings_screen.dart' show dlpSettingsProvider;

/// Чтение провайдера: и `ref.read` экрана, и `ref.read` сервиса.
typedef ProviderRead = T Function<T>(ProviderListenable<T> provider);

/// Что найдено, словами на языке приложения.
String dlpViolationText(DlpViolation v, AppLocalizations l10n) {
  final text = l10n.tr(v.textKey);
  return v.arg == null ? text : text.replaceAll('{n}', v.arg!).replaceAll('{name}', v.arg!);
}

/// Организация требует проверять письма ящика [account] (MDM `require_dlp`):
/// выключить проверку или убрать часть правил нельзя.
bool dlpRequired(ProviderRead read, AccountModel account) => _required(_policy(read), account);

// Из настроек, а не ManagedPolicy.current: ответ из уведомления проверяется
// и в фоновом изоляте, где политику с устройства ещё не читали.
ManagedPolicy _policy(ProviderRead read) => ManagedPolicy.fromPrefs(read(sharedPrefsProvider));

bool _required(ManagedPolicy p, AccountModel account) =>
    p.requireDlp && p.governs(account.email, work: account.isMsExchange || account.isWork);

/// Проверить письмо по политике. null — спрашивать не о чем: защита
/// выключена, ящик не рабочий (Exchange или отмечен рабочим, A6: раньше —
/// только Exchange) или нарушений нет. Найденное записывается в журнал экрана
/// «Защита данных».
DlpCheckResult? checkDlp(
  ProviderRead read, {
  required AppLocalizations l10n,
  required AccountModel? account,
  required List<EmailAddress> recipients,
  required String subject,
  required String body,
  List<String> attachmentNames = const [],
}) {
  if (account == null) return null;
  final org = _policy(read);
  final required = _required(org, account);
  if (!required) {
    if (!(account.isMsExchange || account.isWork)) return null;
    if (!org.requireDlp && !read(settingsProvider).dlpEnabled) return null;
  }
  final own = read(dlpSettingsProvider);
  // Обязательная — со всеми проверками; свои домены задаёт организация:
  // добавленный пользователем домен снял бы запрет.
  final policy = org.requireDlp ? own.strict(org.internalDomains) : own;
  final result = read(dlpServiceProvider).checkOutgoingEmail(
    senderEmail: account.email,
    recipients: recipients,
    subject: subject,
    body: body,
    attachmentNames: attachmentNames,
    checkPersonalData: policy.blockPersonalData,
    checkBankData: policy.blockBankData,
    checkClassified: policy.blockClassified,
    checkMassSend: policy.warnMassSend,
    massSendThreshold: policy.massSendThreshold,
    extraInternalDomains: policy.internalDomains,
  );
  if (!result.hasViolations) return null;
  read(dlpSettingsProvider.notifier).logViolations([
    for (final v in result.violations) (text: dlpViolationText(v, l10n), blocking: v.blocking),
  ]);
  return result;
}

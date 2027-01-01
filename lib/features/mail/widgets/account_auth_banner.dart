// lib/features/mail/widgets/account_auth_banner.dart
// Плашка «не удаётся войти в ящик» над списком писем.
//
// Раньше при смене пароля или отзыве доступа синхронизация просто
// останавливалась: список выглядел актуальным, новые письма не приходили,
// а сообщить об этом было некому (errorBannerProvider нигде не заполнялся).
// Теперь видно, какой ящик не синхронизируется, и войти снова можно прямо
// отсюда — без удаления аккаунта.

import 'dart:async';
import '../../../core/theme/app_icons.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/security/certificate_pinning_service.dart';
import '../../../services/sync/sync_service.dart';
import '../../auth/widgets/certificate_trust_dialog.dart';
import '../../../services/mail/engine/mail_engine_service.dart';
import '../../../services/mail/ews/ews_service.dart' show ewsServiceProvider;
import '../../../data/models/account_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/mail_providers.dart';
import '../../../widgets/common/inline_notice.dart' show showInlineError, showInlineNotice;
import 'feed_strips.dart';

class AccountAuthBanner extends ConsumerWidget {
  const AccountAuthBanner({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final failed = ref.watch(accountsProvider
        .select((l) => l.where((a) => a.isActive && a.authFailedAt != null).toList()));
    if (failed.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Column(children: [
      for (final a in failed)
        FeedStrip(
          icon: AppIcons.lock_reset,
          text: l10n.tr('authFailedBanner').replaceAll('{email}', a.email),
          maxLines: 3,
          error: true,
          actionLabel: l10n.tr('signInAgain'),
          onAction: () => reauthenticateFlow(context, ref, a),
        ),
    ]);
  }
}

/// Повторное подключение ящика.
///
/// OAuth — сразу в браузер. Вход по паролю — экран входа в режиме «Войти
/// снова» (`/login?reauth=<id>`): адрес ящика, пароль и в «Расширенных
/// настройках» — логин, домен, сервер и совместимость со шлюзом (Exchange)
/// или серверы, порты и шифрование IMAP/SMTP, всё заполнено текущими
/// значениями.
///
/// После входа — проверка: если сервер ответил сертификатом, которому
/// устройство не доверяет, предлагается сверить отпечаток и доверять ему
/// (как при добавлении ящика). Раньше переподключение к серверу с
/// собственным сертификатом просто не удавалось.
Future<void> reauthenticateFlow(BuildContext context, WidgetRef ref, AccountModel a) async {
  final l10n = AppLocalizations.of(context);
  // Общий ящик и архив входят учётными данными основного ящика: своих у них
  // нет, и вход «в них» ничего не менял (01.01.2027).
  final box = a;
  a = ref.read(accountsProvider).where((x) => x.id == a.parentAccountId).firstOrNull ?? a;
  final started = DateTime.now();
  // После входа баннер «не удаётся войти» исчезает вместе со своим ref —
  // дальше провайдеры читаются из контейнера (журнал 17.11.2026: «Using ref
  // when a widget is … unmounted», проверка сертификата после входа не шла).
  final container = ProviderScope.containerOf(context, listen: false);
  var account = a;
  // Ящик Google (2.6.7): почта — по паролю приложения, тоже экран входа.
  if (!a.usesOAuthTokens || a.type == AccountType.google) {
    // Вход по паролю — экран входа в режиме «Войти снова» (1.5.12): те же
    // поля, что при добавлении ящика, заполненные данными ящика. Раньше был
    // отдельный диалог, где подписи полей наезжали друг на друга. Ошибки
    // входа экран показывает сам; закрылся без ящика — пользователь отменил.
    final result = await context.push<AccountModel>('/login?reauth=${Uri.encodeQueryComponent(a.id)}');
    if (result == null) return;
    account = result;
  } else {
    final err = await ref.read(authProvider.notifier).reauthenticate(account);
    if (err != null) {
      if (err == AuthNotifier.reauthCancelled) return;
      if (err.startsWith('mismatch:')) {
        showInlineError(l10n.tr('reauthMismatch').replaceAll('{email}', err.substring(9)));
      } else {
        showInlineError(err);
      }
      return;
    }
  }
  showInlineNotice(l10n.tr('reauthDone'));

  // Ждём первую синхронизацию с новыми данными и проверяем сертификат.
  final fresh = container.read(accountsProvider).where((x) => x.id == a.id).firstOrNull ?? account;
  await container.read(syncServiceProvider).syncAccount(fresh);
  if (box.id != a.id) {
    container.read(mailEngineServiceProvider).disconnect(box.id);
    container.read(ewsServiceProvider).clearClientCache(box.id);
    await container.read(accountsProvider.notifier).clearAuthFailure(box.id);
    unawaited(container.read(syncServiceProvider).syncAccount(box));
  }
  final pins = container.read(certPinningProvider);
  final rejected = pins.lastRejected(since: started, hosts: _hostsOf(fresh));
  if (rejected == null || !context.mounted) return;
  if (rejected.pinMismatch) {
    // Сертификат сервера сменился, а закреплён прежний: раньше об этом
    // молчали, и ящик просто не синхронизировался. Доверять новому сами не
    // предлагаем (это может быть подмена) — объясняем, что делать.
    showInlineError(l10n.tr('certPinMismatchLogin').replaceAll('{host}', rejected.host));
    return;
  }
  if (await showCertificateTrustDialog(context, rejected)) {
    await pins.trustCertificate(rejected);
    container.read(mailEngineServiceProvider).disconnect(a.id);
    unawaited(container.read(syncServiceProvider).syncAccount(fresh));
  }
}

/// Хосты серверов ящика без схемы и порта.
Set<String> _hostsOf(AccountModel a) {
  String? h(String? v) {
    if (v == null || v.trim().isEmpty) return null;
    var s = v.trim();
    final u = Uri.tryParse(s.contains('://') ? s : 'https://$s');
    s = u?.host ?? s;
    return s.isEmpty ? null : s.toLowerCase();
  }
  return {
    for (final v in [a.exchangeServer, a.ewsUrl, a.imapServer, a.smtpServer])
      ?h(v),
  };
}

// lib/features/compose/widgets/template_sheet.dart
// Выбор шаблона — один и тот же в письме, в «Быстром ответе» и в строке
// «Ответить…» (28.12.2026, замечание владельца: «шаблоны дублируют друг
// друга»).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/utils/greeting_helper.dart';
import '../../../data/models/account_model.dart';
import '../../../data/models/email_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../l10n/strings_store.dart';
import '../../../services/mail/engine/mail_engine_service.dart';
import '../../../services/mail/greeting_mode.dart';
import '../../../services/mail/own_addresses.dart';
import '../../../services/mail/signature_service.dart';
import '../../../services/mail/template_text.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../settings/providers/settings_provider.dart' show settingsProvider;
import '../providers/templates_provider.dart';

/// Шаблон для ответа ([reply]) или нового письма; null — не выбрали.
/// [manage] — строка «Мои шаблоны» с переходом в настройки: в отдельном окне
/// письма (Android, компьютер) настроек нет.
Future<ReplyTemplate?> showTemplateSheet(
  BuildContext context,
  List<ReplyTemplate> all, {
  required bool reply,
  bool manage = false,
  String? title,
  String? subtitle,
  Widget? headerTrailing,
}) async {
  final l10n = AppLocalizations.of(context);
  final groups = templateGroups(all, l10n.tr, reply: reply);
  final flat = [for (final g in groups) ...g];
  const settings = -1;
  final i = await showChoiceSheet<int>(
    context,
    title: title ?? l10n.tr('templates'),
    subtitle: subtitle,
    headerTrailing: headerTrailing,
    entries: [
      for (final (n, g) in groups.indexed) ...[
        if (n > 0) const AppMenuEntry.divider(),
        for (final t in g)
          AppMenuEntry(
            value: flat.indexOf(t),
            icon: t.isReply ? AppIcons.quickreply : AppIcons.article,
            label: t.label,
            subtitle: t.title.trim().isEmpty ? null : _short(t.body),
          ),
      ],
      if (manage) ...[
        if (groups.isNotEmpty) const AppMenuEntry.divider(),
        AppMenuEntry(value: settings, icon: AppIcons.edit_note, label: l10n.tr('quickRepliesManage')),
      ],
    ],
  );
  if (i == settings && context.mounted) unawaited(context.push('/settings/templates'));
  return i == null || i == settings ? null : flat[i];
}

/// Текст шаблона для ответа отправителю [to]: поля заполнены, а приветствие и
/// подпись, которые ответ добавит сам, не повторяются. [signed] — под ответом
/// всегда есть подпись (быстрый ответ); иначе — как настроено у ящика.
Future<String> replyTemplateText(
  WidgetRef ref,
  ReplyTemplate t, {
  required AccountModel account,
  required EmailAddress to,
  bool signed = false,
}) async {
  final prefs = ref.read(sharedPrefsProvider);
  final card = ref.read(mailEngineServiceProvider).cachedSelfCard(account.id);
  final phone = ref.read(signatureProvider).phone;
  final greets = ref.read(greetingModeProvider.notifier).of(account.id) != GreetingMode.off;
  final db = ref.read(databaseProvider);
  // Язык обращения — как у приветствия: по имени получателя.
  final lang = GreetingHelper.variants(
    names: [to.displayName ?? ''],
    emails: [to.email],
    appLang: SignatureService.appLanguage(prefs),
    ownDomains: OwnAddresses.domains(account),
    now: DateTime.now(),
  ).lang;
  await StringsStore.ensure(lang);
  final sign = signed ||
      (ref.read(settingsProvider).autoInsertSignature &&
          await SignatureService.replySignatureHtml(db, prefs, account) != null);
  return TemplateText.fit(
    t.body,
    values: TemplateText.values(account: account, to: [to], lang: lang, card: card, phone: phone),
    hasGreeting: greets,
    hasSignature: sign,
  ).body;
}

String _short(String s) {
  final one = s.replaceAll(RegExp(r'\s*\n\s*'), ' ');
  return one.length > 80 ? '${one.substring(0, 80).trim()}…' : one;
}

// lib/features/mail/widgets/spam_learn.dart
// Подпись «Вернуть» после «В спам» (01.12.2026, SpamGuard): если приложение
// запомнит отправителя — так и сказать, с адресом: «Вернуть» отменяет и
// перенос, и блокировку.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/models/account_model.dart';
import '../../../data/models/email_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/rules/spam_guard.dart';

Future<String> junkUndoText(WidgetRef ref, AccountModel account, EmailModel email, AppLocalizations l10n) async {
  try {
    if (await ref.read(spamGuardProvider).willLearn(account, email)) {
      return l10n.tr('movedToJunkLearned').replaceAll('{sender}', email.from.email.trim());
    }
  } catch (_) {}
  return l10n.tr('movedToJunk');
}

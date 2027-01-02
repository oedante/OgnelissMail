// lib/features/settings/widgets/box_notify.dart
// Уведомления ящика: все письма, без звука, только VIP (1.6.45). Один выбор
// на экране ящика и в «Уведомлениях → По ящикам».

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:material_ui/material_ui.dart';

import '../../../data/models/account_model.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/notifications/account_notify_mode.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../../widgets/ui/help_hint.dart';

/// Режим уведомлений ящика — из prefs, меняется в [pickNotifyMode].
final notifyModeProvider = StateProvider.family<AccountNotifyMode, String>(
    (ref, id) => AccountNotify.of(ref.read(sharedPrefsProvider), id));

Future<void> pickNotifyMode(BuildContext context, AccountModel account) async {
  final l10n = AppLocalizations.of(context);
  // Контейнер — до ожиданий: после выбора экран мог перестроиться, и ref
  // строки уже нельзя использовать (журнал 02.11.2026: «Using ref when a
  // widget is unmounted»).
  final container = ProviderScope.containerOf(context, listen: false);
  final current = container.read(notifyModeProvider(account.id));
  final picked = await showChoiceSheet<AccountNotifyMode>(
    context,
    title: l10n.tr('accNotify'),
    subtitle: account.email,
    headerTrailing: HelpButton(text: l10n.tr('accNotifyHint'), title: l10n.tr('accNotify')),
    selected: current,
    entries: [
      for (final m in AccountNotifyMode.values)
        AppMenuEntry(
          value: m,
          label: l10n.tr(AccountNotify.labelKey(m)),
          subtitle: l10n.tr('${AccountNotify.labelKey(m)}Desc'),
        ),
    ],
  );
  if (picked == null || picked == current) return;
  await AccountNotify.set(container.read(sharedPrefsProvider), account.id, picked);
  container.read(notifyModeProvider(account.id).notifier).state = picked;
}

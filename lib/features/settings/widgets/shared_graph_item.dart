// lib/features/settings/widgets/shared_graph_item.dart
// Подключение общего ящика облачного Exchange (B5, 01.01.2027): через
// Microsoft Graph или ещё по EWS, который Microsoft отключает 1 апреля 2027.
// Ещё по EWS — нажатие просит у Microsoft разрешение на общую почту (вход
// основного ящика) и переводит ящик: письма в приложении остаются.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/models/account_model.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/graph/graph_boxes.dart';
import '../../../services/sync/sync_service.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/screens/shared_mailbox_screen.dart' show sharedConsentText;
import '../../mail/providers/mail_providers.dart';

class SharedGraphItem extends ConsumerStatefulWidget {
  final AccountModel account;
  const SharedGraphItem({super.key, required this.account});

  @override
  ConsumerState<SharedGraphItem> createState() => _SharedGraphItemState();
}

class _SharedGraphItemState extends ConsumerState<SharedGraphItem> {
  bool _busy = false;
  String? _error;

  Future<void> _move(AccountModel parent) async {
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final err = await ref.read(authProvider.notifier).allowSharedMailboxes(parent);
      if (err != null) {
        if (mounted) setState(() => _error = sharedConsentText(err, l10n));
        return;
      }
      if (!mounted) return;
      // Переводит сама синхронизация — так же, как без участия человека.
      await ref.read(syncServiceProvider).syncAccount(widget.account);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final on = GraphBoxes.isOn(ref.read(sharedPrefsProvider), widget.account);
    final parent = ref.watch(accountsProvider).where((a) => a.id == widget.account.parentAccountId).firstOrNull;
    final can = !on && parent != null && ref.read(authProvider.notifier).canAskSharedMailboxes(parent);
    return SettingsItem(
      icon: AppIcons.hub,
      color: _error == null ? null : Theme.of(context).colorScheme.error,
      title: 'Microsoft Graph',
      subtitle: _error ?? l10n.tr(on ? 'sharedGraphOn' : 'sharedGraphMove'),
      trailing: _busy
          ? const SizedBox.square(dimension: Sizes.iconRow, child: CircularProgressIndicator(strokeWidth: 2))
          : null,
      onTap: _busy || !can ? null : () => unawaited(_move(parent)),
    );
  }
}

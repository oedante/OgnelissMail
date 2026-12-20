// lib/features/settings/screens/setup_mailbox_screen.dart
// Первая настройка, шаг 2 (1.6.12, замечание владельца 17.10.2026: «человек
// должен получать работающее приложение сразу, а не разбираться в
// настройках, почему у него отображается не вся почта или события не
// отображаются в календаре»). После разрешений (шаг 1 — «Разрешения» в
// режиме настройки):
//  · контакты и встречи ящика в «Контактах» и «Календаре» телефона — сами,
//    по умолчанию (2.7.0; разрешения спрашивает шаг 1);
//  · какие папки синхронизировать — сейчас или позже;
//  · что открывать при запуске — почту, «Мой день» или «Мои аккаунты»
//    (2.7.8, предложение владельца 01.12.2026); «Готово» — на выбранный.
// Показывается один раз после входа в первый ящик (AppPermissions.maybeShowSetup).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/models/folder_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../mail/providers/folder_names.dart' show localizedFolderName;
import '../../mail/providers/mail_providers.dart';
import '../../mail/providers/start_screen.dart' show startRouteProvider;
import '../../mail/widgets/start_screen_choice.dart';

class SetupMailboxScreen extends ConsumerStatefulWidget {
  const SetupMailboxScreen({super.key});

  @override
  ConsumerState<SetupMailboxScreen> createState() => _SetupMailboxScreenState();
}

class _SetupMailboxScreenState extends ConsumerState<SetupMailboxScreen> {
  @override
  void initState() {
    super.initState();
    // Начальный экран выбирают здесь — отдельным окном потом не спрашиваем.
    SharedPreferences.getInstance().then((p) => p.setBool(startScreenOfferedKey, true)).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final account = ref.watch(activeAccountProvider);
    final folders = account == null
        ? const <FolderModel>[]
        : ref.watch(accountFoldersProvider(account.id)).value ?? const <FolderModel>[];
    final synced = [for (final f in folders) if (f.isSynced) f];
    final names = synced.take(6).map((f) => localizedFolderName(f, l10n)).join(', ');
    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        title: Text(l10n.tr('setupMailboxTitle')),
        automaticallyImplyLeading: false,
      )),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.xxl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, Space.s, Space.xs, Space.s),
            child: Text(l10n.tr('setupMailboxIntro'),
                style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.mutedText(context))),
          ),
          if (account != null) ...[
            SettingsSectionTitle(l10n.tr('folderSync')),
            SettingsGroup(children: [
              SettingsItem(
                icon: AppIcons.folder,
                title: l10n.tr('setupFoldersTitle').replaceAll('{n}', '${synced.length}'),
                subtitle: names.isEmpty ? null : (synced.length > 6 ? '$names…' : names),
                hint: l10n.tr('setupFoldersHint'),
                trailing: const Icon(AppIcons.chevron_right),
                onTap: () => context.push('/settings/folder-sync?accountId=${Uri.encodeQueryComponent(account.id)}'),
              ),
            ]),
          ],
          SettingsSectionTitle(l10n.tr('startChoiceTitle')),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.s),
            child: Text(l10n.tr('startChoiceHint').replaceAll('{path}', startScreenSettingPath(l10n)),
                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
          ),
          const StartScreenChoice(),
          const SizedBox(height: Space.l),
          FilledButton(
            onPressed: () => context.go(ref.read(startRouteProvider)),
            child: Text(l10n.tr('setupDone')),
          ),
          const SizedBox(height: Space.xs),
          TextButton(
            onPressed: () => context.go(ref.read(startRouteProvider)),
            child: Text(l10n.tr('setupLater')),
          ),
        ],
      ),
    );
  }
}

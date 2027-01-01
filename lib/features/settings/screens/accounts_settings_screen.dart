// lib/features/settings/screens/accounts_settings_screen.dart
// «Управление ящиками»: список (несколько одного типа), добавление, порядок,
// выбор основного (для отправки по умолчанию), удаление, полная
// пересинхронизация; группы ящиков — строкой (05.12.2026).

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import '../../../widgets/ui/action_sheet.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../mail/providers/mail_providers.dart';
import '../../../services/mail/alias_service.dart';
import '../../../data/models/account_model.dart';
import '../../../core/theme/app_icons.dart';
import '../../help/faq_screen.dart' show FaqButton;
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../../widgets/ui/empty_state.dart';
import '../../../widgets/common/account_avatar.dart';
import '../../../services/accounts/account_labels.dart' show accountLabelsProvider;
import 'dart:async';
import '../../../widgets/common/glass_surface.dart';
import '../../../widgets/ui/app_dialog.dart';

class AccountsSettingsScreen extends ConsumerWidget {
  const AccountsSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accounts = ref.watch(accountsProvider);
    final labels = ref.watch(accountLabelsProvider);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('manageMailboxes')), actions: const [FaqButton(section: 'exchange')])),
      floatingActionButton: AppFab.extended(
        onPressed: () => context.push('/login?mode=add'),
        icon: const Icon(AppIcons.add),
        label: l10n.tr('addAccount'),
      ),
      body: accounts.isEmpty
          ? EmptyState(icon: AppIcons.mail, title: l10n.tr('noAccounts'))
          // Порядок ящиков — перетаскиванием за ручку справа (или долгим
          // нажатием на карточку). Тот же порядок — в меню почты (аватарки
          // внизу), в выборе отправителя и в переключателе ящиков.
          : ReorderableListView.builder(
              padding: const EdgeInsets.only(bottom: 96), // под кнопкой «Добавить»
              buildDefaultDragHandles: false,
              header: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(Space.l),
                    child: Text(
                      accounts.length > 1
                          ? '${l10n.tr('accountsHint')}\n${l10n.tr('accountsOrderHint')}'
                          : l10n.tr('accountsHint'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  // Группы ящиков (рабочие, личные) — здесь же (05.12.2026:
                  // раньше отдельной строкой на главном экране настроек).
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.s),
                    child: SettingsGroup(children: [
                      SettingsItem(
                        key: const ValueKey('accounts_groups'),
                        icon: AppIcons.folder_shared,
                        title: l10n.tr('accountGroups'),
                        subtitle: l10n.tr('accountGroupsSubtitle'),
                        onTap: () => context.push('/settings/groups'),
                      ),
                    ]),
                  ),
                ],
              ),
              itemCount: accounts.length,
              // onReorderItem появился в Flutter 3.41; pubspec допускает 3.38.
              // ignore: deprecated_member_use
              onReorder: (oldIndex, newIndex) {
                if (newIndex > oldIndex) newIndex -= 1;
                if (newIndex == oldIndex) return;
                final ids = accounts.map((a) => a.id).toList();
                final moved = ids.removeAt(oldIndex);
                ids.insert(newIndex, moved);
                HapticFeedback.selectionClick();
                ref.read(accountsProvider.notifier).reorderAccounts(ids);
              },
              itemBuilder: (context, i) {
                final a = accounts[i];
                // «Основной» — отметка ящика, а не открытый сейчас (26.12.2026:
                // звёздочка бывала у двух сразу).
                final isPrimary = a.isPrimary;
                // Название ящика или имя — как на его экране; адрес ниже.
                final name = a.displayName.trim();
                final title = labels[a.id] ?? (name.isEmpty ? a.email : name);
                final unread = ref.watch(unifiedUnreadByKeyProvider(a.id)).value ?? a.unreadCount;
                return ReorderableDelayedDragStartListener(
                  key: ValueKey('acc_${a.id}'),
                  index: i,
                  child: Card(
                    margin: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
                    child: ListTile(
                      leading: AccountAvatar(account: a, radius: 16),
                      title: Row(
                        children: [
                          Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
                          if (isPrimary)
                            Padding(
                              padding: const EdgeInsets.only(left: Space.s),
                              child: Chip(
                                label: Text(l10n.tr('primaryChip'), style: const TextStyle(fontSize: 11)),
                                visualDensity: VisualDensity.compact,
                                padding: EdgeInsets.zero,
                              ),
                            ),
                        ],
                      ),
                      // Непрочитанные — живым числом из базы (то же, что у
                      // ящика в меню), а не полем списка ящиков.
                      subtitle: Text(
                        [
                          if (title != a.email) a.email,
                          [
                            accountTypeLabel(a.type, l10n),
                            if (unread > 0) '$unread ${l10n.tr('unreadShort')}',
                          ].join(' · '),
                        ].join('\n'),
                      ),
                      isThreeLine: title != a.email,
                      titleAlignment: ListTileTitleAlignment.center,
                      // Все настройки ящика — на его экране (тип, подпись,
                      // адреса, синхронизация, календарь, автоответ, правила,
                      // удаление).
                      trailing: accounts.length < 2
                          ? const Icon(AppIcons.chevron_right)
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Кнопки «выше/ниже» — для тех, кому
                                // неудобно перетаскивать (и для TalkBack).
                                IconButton(
                                  tooltip: l10n.tr('moveUp'),
                                  icon: const Icon(AppIcons.arrow_upward, size: 20),
                                  onPressed: i == 0
                                      ? null
                                      : () {
                                          final ids = accounts.map((x) => x.id).toList();
                                          ids.insert(i - 1, ids.removeAt(i));
                                          ref.read(accountsProvider.notifier).reorderAccounts(ids);
                                        },
                                ),
                                ReorderableDragStartListener(
                                  index: i,
                                  child: Padding(
                                    padding: const EdgeInsets.all(Space.s),
                                    child: Icon(AppIcons.drag_indicator,
                                        semanticLabel: l10n.tr('reorderAccounts'),
                                        color: Theme.of(context).colorScheme.onSurfaceVariant),
                                  ),
                                ),
                              ],
                            ),
                      onTap: () => context.push('/settings/account/${Uri.encodeComponent(a.id)}'),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

// ── Действия с аккаунтом: общие для списка и экрана аккаунта ──

String accountTypeLabel(AccountType t, AppLocalizations l10n) {
  switch (t) {
    case AccountType.corporate: return l10n.tr('brandExchange');
    case AccountType.exchange: return 'Exchange';
    case AccountType.activesync: return 'ActiveSync';
    case AccountType.google: return 'Google';
    case AccountType.yandex: return l10n.tr('brandYandex');
    case AccountType.yahoo: return 'Yahoo';
    case AccountType.mailru: return 'Mail.ru';
    case AccountType.outlook: return 'Outlook';
    case AccountType.imap: return 'IMAP/SMTP';
  }
}

/// Рабочий или личный ящик: у рабочего — предупреждения о внешних
/// отправителях и первом контакте, у личного их нет.
Future<void> pickAccountKind(BuildContext context, WidgetRef ref, AccountModel a) async {
  final l10n = AppLocalizations.of(context);
  // Карточкой (1.8.8), как меню «⋮»; текущий — с галочкой.
  final picked = await showChoiceSheet<String>(
    context,
    title: l10n.tr('accountKind'),
    subtitle: l10n.tr('accountKindHint'),
    selected: a.accountKind ?? 'auto',
    entries: [
      for (final k in const ['auto', 'work', 'personal'])
        AppMenuEntry(
          value: k,
          icon: k == 'work' ? AppIcons.work : k == 'personal' ? AppIcons.person : AppIcons.auto_mode,
          label: l10n.tr(k == 'work' ? 'accountKindWork' : k == 'personal' ? 'accountKindPersonal' : 'accountKindAuto'),
        ),
    ],
  );
  if (picked == null) return;
  await ref.read(accountsProvider.notifier).setAccountKind(a.id, picked == 'auto' ? null : picked);
}

/// Управление псевдонимами (алиасами) отправки для аккаунта: список +
/// добавление/удаление. Хранение — в prefs через aliasServiceProvider.
/// Примечание: сама ОТПРАВКА от имени алиаса требует прав send-as на сервере и
/// сквозной поддержки транспортов — пока настраивается, но не используется при
/// отправке (см. ROADMAP).
Future<void> manageAliases(BuildContext context, WidgetRef ref, AccountModel a) async {
  final l10n = AppLocalizations.of(context);
  final ctrl = TextEditingController();
  // Ошибка у поля (всплывающие сообщения в приложении отключены).
  final aliasError = ValueNotifier<String?>(null);

  bool validEmail(String s) => RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s.trim());

  await showAppDialog<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (ctx, dref, _) {
        final aliases = dref.watch(aliasServiceProvider)[a.id] ?? const <String>[];
        final notifier = dref.read(aliasServiceProvider.notifier);
        Future<bool> add() async {
          final v = ctrl.text.trim();
          if (!validEmail(v)) {
            aliasError.value = l10n.tr('invalidEmail');
            return false;
          }
          await notifier.addAlias(a.id, v);
          ctrl.clear();
          return true;
        }

        return AlertDialog(
          scrollable: true,
          title: Text(l10n.tr('aliases')),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${a.email} ${l10n.tr('primaryParen')}',
                    style: Theme.of(ctx).textTheme.bodySmall),
                const SizedBox(height: Space.s),
                // Как это работает (1.6.27): адрес появляется в поле «От»,
                // ответ на письмо, пришедшее на него, — сразу от него.
                Text(l10n.tr('aliasesSendAsHint'),
                    style: Theme.of(ctx).textTheme.bodySmall
                        ?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
                const SizedBox(height: Space.s),
                if (aliases.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.s),
                    child: Text(l10n.tr('noAliasesYet'),
                        style: Theme.of(ctx).textTheme.bodyMedium),
                  )
                else
                  ...aliases.map((e) => ListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        title: Text(e, overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          tooltip: l10n.tr('delete'),
                          icon: const Icon(AppIcons.delete, size: 20),
                          onPressed: () => notifier.removeAlias(a.id, e),
                        ),
                      )),
                const Divider(),
                Row(
                  children: [
                    Expanded(
                      child: ValueListenableBuilder<String?>(
                        valueListenable: aliasError,
                        builder: (_, err, _) => TextField(
                          controller: ctrl,
                          keyboardType: TextInputType.emailAddress,
                          autocorrect: false,
                          enableSuggestions: false,
                          onChanged: (_) => aliasError.value = null,
                          onSubmitted: (_) => unawaited(add()),
                          decoration: InputDecoration(
                            isDense: true,
                            hintText: l10n.tr('newAliasEmail'),
                            errorText: err,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.tr('add'),
                      icon: const Icon(AppIcons.add),
                      onPressed: () => unawaited(add()),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              // Введённый, но не добавленный адрес не теряем.
              onPressed: () async {
                if (ctrl.text.trim().isNotEmpty && !await add()) return;
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: Text(l10n.tr('close')),
            ),
          ],
        );
      },
    ),
  );
}

Future<bool?> confirmDeleteAccount(BuildContext context, String email) {
  final l10n = AppLocalizations.of(context);
  return confirmDestructive(context,
      title: l10n.tr('deleteAccountQ'), message: '$email\n\n${l10n.tr('deleteAccountConfirm')}');
}

// lib/features/mail/screens/accounts_board_screen.dart
// «Мои аккаунты» (до 30.11.2026 — «Сводка ящиков»; 2.7.4, предложение
// пользователя с 4PDA 25.11.2026, решение владельца 26.11.2026: «давай
// попробуем»; отдельный раздел, как «Мой день», — на нижней панели, в меню
// и при запуске).
//
// Компоновка 01.12.2026 (образец владельца, «не в такой яркой раскраске»):
// наверху сводка — новых писем во «Входящих» всех ящиков и событий
// сегодня (нажатие — все ящики или календарь); ниже ящики одним списком:
// портрет в кольце цвета ящика, название, адрес, число непрочитанных; под
// ними — «N новых», события сегодня и «Обновлено в 11:31» (галочка; давно
// не обновлялось или нет сети — предупреждение). Нажатие — «Входящие» ящика
// в ленте, удержание или «Папки на карточках» наверху — папки и умные
// папки ящика (30.11.2026): они и «Исходящие» (если там что-то ждёт) —
// кнопками под строкой. «Назад» из ленты — снова сюда, если экран
// открывается при запуске («Настройки → Почта → Открывать при запуске»).

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Variable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/folder_icons.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../core/utils/format_bytes.dart';
import '../../../data/models/task_model.dart' show TaskPriority, TaskStatus;
import '../../../services/mail/attachment_cache_service.dart' show attachmentCacheProvider;
import '../../settings/providers/feature_flags_provider.dart' show featureFlagsProvider;
import '../../../data/models/account_model.dart';
import '../../../data/models/folder_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/accounts/account_labels.dart' show accountLabelsProvider;
import '../../../services/sync/sync_service.dart' show syncServiceProvider;
import '../../../widgets/common/account_avatar.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/navigation/app_bottom_bar.dart' show AppBottomBar;
import '../../settings/providers/account_groups_provider.dart' show activeGroupIdProvider;
import '../../settings/providers/settings_provider.dart';
import '../providers/folder_names.dart';
import '../providers/mail_providers.dart';
import '../providers/smart_folders.dart';
import '../widgets/mail_freshness_line.dart';
import 'outbox_screen.dart' show OutboxItem, outboxItemsProvider, kOutboxFolderId;
import '../../../widgets/ui/empty_state.dart';
import '../../../widgets/ui/fit_label.dart';

/// Папки ящиков на карточке (кроме «Входящих» — они всегда): ящик → папки.
/// Умные папки — «smart:<id>» (30.11.2026).
class BoardFoldersNotifier extends Notifier<Map<String, List<String>>> {
  static const prefKey = 'board_folders';
  static const smartPrefix = 'smart:';

  @override
  Map<String, List<String>> build() {
    try {
      final raw = ref.read(sharedPrefsProvider).getString(prefKey);
      if (raw == null) return const {};
      final m = jsonDecode(raw) as Map;
      return {
        for (final e in m.entries)
          if (e.value is List) '${e.key}': [for (final v in e.value as List) '$v'],
      };
    } catch (_) {
      return const {};
    }
  }

  Future<void> set(String accountId, List<String> folderIds) async {
    state = {...state, accountId: List.unmodifiable(folderIds)};
    await ref.read(sharedPrefsProvider).setString(prefKey, jsonEncode(state));
  }
}

final boardFoldersProvider =
    NotifierProvider<BoardFoldersNotifier, Map<String, List<String>>>(BoardFoldersNotifier.new);

/// Открыть ящик из сводки: «Входящие» или папку ([folderId]), «Всю почту»
/// ящика ([folderId] null) или все ящики сразу ([accountId] null); умную
/// папку [smartId] — из этого ящика.
Future<void> openFromBoard(BuildContext context, WidgetRef ref,
    {String? accountId, String? folderId, String? smartId}) async {
  ref.read(activeGroupIdProvider.notifier).state = null;
  ref.read(mailFilterProvider.notifier).state = MailFilter.none;
  // Сначала без папки: смена ящика с открытой папкой подбирает «такую же
  // папку» нового ящика (folder_follow.dart) — здесь папка выбрана явно.
  ref.read(selectedFolderIdProvider.notifier).state = null;
  ref.read(unifiedModeProvider.notifier).state = true;
  if (accountId == null) {
    ref.read(allAccountsModeProvider.notifier).state = true;
  } else {
    ref.read(allAccountsModeProvider.notifier).state = false;
    if (ref.read(activeAccountProvider)?.id != accountId) {
      await ref.read(settingsProvider.notifier).setActiveAccountId(accountId);
    }
    if (folderId != null) {
      ref.read(unifiedModeProvider.notifier).state = false;
      ref.read(selectedFolderIdProvider.notifier).state = folderId;
    }
  }
  // Умная папка — когда ящик уже выбран: она запоминает вид ленты, из
  // которого открыта.
  if (smartId != null) ref.read(smartFolderSelectionProvider.notifier).open(smartId);
  if (context.mounted) context.go('/mail');
}

/// События сегодня по ящикам (ящик → число встреч): отменённые не
/// считаются; встреча на весь день — сегодняшняя.
final boardEventsTodayProvider = StreamProvider.autoDispose<Map<String, int>>((ref) {
  final db = ref.watch(databaseProvider);
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day + 1);
  return db
      .customSelect(
        'SELECT account_id, COUNT(*) AS n FROM calendar_events '
        'WHERE is_cancelled = 0 AND start_time < ? AND end_time > ? GROUP BY account_id',
        variables: [Variable.withDateTime(end), Variable.withDateTime(start)],
        readsFrom: {db.calendarEvents},
      )
      .watch()
      .map((rows) => {for (final r in rows) r.read<String>('account_id'): r.read<int>('n')});
});

/// Встречи сегодня всех ящиков по времени начала (плитка «Сегодня»).
final boardTodayEventsProvider =
    StreamProvider.autoDispose<List<({String accountId, DateTime start, bool allDay})>>((ref) {
  final db = ref.watch(databaseProvider);
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day);
  final end = DateTime(now.year, now.month, now.day + 1);
  return db
      .customSelect(
        'SELECT account_id, start_time, is_all_day FROM calendar_events '
        'WHERE is_cancelled = 0 AND start_time < ? AND end_time > ? ORDER BY start_time',
        variables: [Variable.withDateTime(end), Variable.withDateTime(start)],
        readsFrom: {db.calendarEvents},
      )
      .watch()
      .map((rows) => [
            for (final r in rows)
              (
                accountId: r.read<String>('account_id'),
                start: r.read<DateTime>('start_time'),
                allDay: r.read<bool>('is_all_day'),
              ),
          ]);
});

/// Задачи на сегодня (срок сегодня или прошёл) и сколько из них срочных
/// (важность «высокая» и «срочно») — плитка «Задачи».
final boardTasksTodayProvider = StreamProvider.autoDispose<({int total, int urgent})>((ref) {
  final db = ref.watch(databaseProvider);
  final now = DateTime.now();
  final end = DateTime(now.year, now.month, now.day + 1);
  return db
      .customSelect(
        'SELECT COUNT(*) AS n, COALESCE(SUM(CASE WHEN priority >= ? THEN 1 ELSE 0 END), 0) AS u FROM tasks '
        'WHERE status IN (?, ?) AND due_date IS NOT NULL AND due_date < ?',
        variables: [
          Variable.withInt(TaskPriority.high.index),
          Variable.withInt(TaskStatus.pending.index),
          Variable.withInt(TaskStatus.inProgress.index),
          Variable.withDateTime(end),
        ],
        readsFrom: {db.tasks},
      )
      .watch()
      .map((rows) => rows.isEmpty
          ? (total: 0, urgent: 0)
          : (total: rows.first.read<int>('n'), urgent: rows.first.read<int>('u')));
});

/// Размер базы писем на устройстве (плитка «Хранилище»).
final boardDbBytesProvider = FutureProvider.autoDispose<int>((ref) => ref.watch(databaseProvider).fileBytes());

class AccountsBoardScreen extends ConsumerWidget {
  const AccountsBoardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accounts = [for (final a in ref.watch(accountsProvider)) if (a.isActive) a];
    final outbox = ref.watch(outboxItemsProvider).value ?? const <OutboxItem>[];
    return Scaffold(
      appBar: TextScaleCapBar(
        child: AppBar(title: BarTitle(l10n.tr('boardTitle')), actions: [
          if (accounts.isNotEmpty)
            IconButton(
              key: const ValueKey('board_folders_action'),
              tooltip: l10n.tr('boardFolders'),
              icon: const Icon(AppIcons.tune),
              onPressed: () => _pickAccountForFolders(context, ref, accounts),
            ),
        ]),
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.read(syncServiceProvider).syncAll(fresh: true),
        child: ListView(
          key: const ValueKey('board_list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, AppBottomBar.scrollEnd(context, Space.xl)),
          children: [
            if (accounts.isEmpty)
              Padding(
                padding: const EdgeInsets.all(Space.xl),
                child: EmptyState(icon: AppIcons.mail, title: l10n.tr('noAccounts')),
              )
            else ...[
              _BoardSummary(accounts: accounts),
              const SizedBox(height: Space.m),
              Card(
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                child: Column(children: [
                  for (var i = 0; i < accounts.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    _AccountRow(
                      key: ValueKey('board_${accounts[i].id}'),
                      account: accounts[i],
                      outbox: [for (final o in outbox) if (o.accountId == accounts[i].id) o],
                    ),
                  ],
                ]),
              ),
              // Внизу — сегодня в календаре, задачи и кэш вложений
              // (01.12.2026, предложение владельца).
              const SizedBox(height: Space.m),
              _BoardTiles(accountIds: {for (final a in accounts) a.id}),
            ],
          ],
        ),
      ),
    );
  }

  /// «Папки на карточках»: один ящик — сразу его папки, несколько — выбор.
  Future<void> _pickAccountForFolders(BuildContext context, WidgetRef ref, List<AccountModel> accounts) async {
    var account = accounts.length == 1 ? accounts.first : null;
    if (account == null) {
      final labels = ref.read(accountLabelsProvider);
      account = await showAppSheet<AccountModel>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(
              title: Text(AppLocalizations.of(ctx).tr('boardFolders'), style: Theme.of(ctx).textTheme.titleMedium),
              subtitle: Text(AppLocalizations.of(ctx).tr('boardFoldersHint')),
            ),
            for (final a in accounts)
              ListTile(
                key: ValueKey('board_folders_pick_${a.id}'),
                leading: AccountAvatar(account: a, radius: 16),
                title: Text(labels[a.id] ?? (a.displayName.trim().isEmpty ? a.email : a.displayName.trim())),
                subtitle: Text(a.email),
                onTap: () => Navigator.pop(ctx, a),
              ),
          ]),
        ),
      );
    }
    if (account == null || !context.mounted) return;
    await pickBoardFolders(context, ref, account);
  }
}

/// Сводка наверху: новых писем во «Входящих» всех ящиков (нажатие — все
/// ящики) и событий сегодня (нажатие — календарь). Спокойные цвета темы.
class _BoardSummary extends ConsumerWidget {
  final List<AccountModel> accounts;
  const _BoardSummary({required this.accounts});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    var mails = 0;
    for (final a in accounts) {
      mails += ref.watch(_inboxUnreadProvider(a.id));
    }
    final byAccount = ref.watch(boardEventsTodayProvider).value ?? const <String, int>{};
    final ids = {for (final a in accounts) a.id};
    final events = byAccount.entries.where((e) => ids.contains(e.key)).fold<int>(0, (s, e) => s + e.value);
    return Card(
      key: const ValueKey('board_all'),
      margin: EdgeInsets.zero,
      color: Color.alphaBlend(scheme.primary.withValues(alpha: 0.05), scheme.surfaceContainerLow),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(children: [
          Expanded(
            child: _SummaryHalf(
              key: const ValueKey('board_summary_mail'),
              icon: AppIcons.mail,
              value: mails,
              label: l10n.plural('boardNewMailsLabel', mails),
              onTap: () => openFromBoard(context, ref),
            ),
          ),
          VerticalDivider(width: 1, indent: Space.m, endIndent: Space.m, color: scheme.outlineVariant),
          Expanded(
            child: _SummaryHalf(
              key: const ValueKey('board_summary_events'),
              icon: AppIcons.today,
              value: events,
              label: l10n.plural('boardEventsTodayLabel', events),
              onTap: () => context.go('/calendar'),
            ),
          ),
        ]),
      ),
    );
  }
}

class _SummaryHalf extends StatelessWidget {
  final IconData icon;
  final int value;
  final String label;
  final VoidCallback onTap;
  const _SummaryHalf({super.key, required this.icon, required this.value, required this.label, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.m),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: scheme.primary),
          ),
          const SizedBox(width: Space.s),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(value > 999 ? '999+' : '$value',
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.1)),
              Text(label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Непрочитанные во «Входящих» ящика.
final _inboxUnreadProvider = Provider.autoDispose.family<int, String>((ref, accountId) {
  final folders = ref.watch(accountFoldersProvider(accountId)).value ?? const <FolderModel>[];
  final inbox = folders.where((f) => f.type == FolderType.inbox).firstOrNull;
  if (inbox == null) return 0;
  return ref.watch(folderUnreadProvider(accountId)).value?[inbox.id] ?? 0;
});

class _AccountRow extends ConsumerWidget {
  final AccountModel account;
  final List<OutboxItem> outbox;
  const _AccountRow({super.key, required this.account, required this.outbox});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = AppColors.mutedText(context);
    final folders = ref.watch(accountFoldersProvider(account.id)).value ?? const <FolderModel>[];
    final unread = ref.watch(folderUnreadProvider(account.id)).value ?? const <String, int>{};
    final inbox = folders.where((f) => f.type == FolderType.inbox).firstOrNull;
    final chosen = ref.watch(boardFoldersProvider)[account.id] ?? const <String>[];
    // «Входящие» тоже можно вынести кнопкой (2.7.23, отзыв пользователя на
    // форуме): карточка открывает их и так, но кнопка — с числом
    // непрочитанных рядом с другими папками.
    final extra = [
      for (final id in chosen)
        ?folders.where((f) => f.id == id).firstOrNull,
    ];
    // Умные папки, видные в этом ящике; выключатель в меню их не убирает.
    final smartAll = ref.watch(smartFoldersProvider);
    final smart = [
      for (final id in chosen)
        if (id.startsWith(BoardFoldersNotifier.smartPrefix))
          ?smartAll
              .where((f) => f.id == id.substring(BoardFoldersNotifier.smartPrefix.length) &&
                  f.visibleIn([account.id]))
              .firstOrNull,
    ];
    final label = ref.watch(accountLabelsProvider)[account.id] ??
        (account.displayName.trim().isEmpty ? account.email : account.displayName.trim());
    final inboxUnread = inbox == null ? 0 : (unread[inbox.id] ?? 0);
    final events = ref.watch(boardEventsTodayProvider.select((v) => v.value?[account.id] ?? 0));
    final failed = outbox.where((o) => o.type == 'send_failed').length;
    final small = theme.textTheme.bodySmall?.copyWith(color: muted);
    const avatar = 2 * (25 + 2.5 + 2.5); // портрет с кольцом и зазором

    Widget stat(IconData icon, String text, {Key? key}) => Row(key: key, mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 16, color: muted),
          const SizedBox(width: Space.xs),
          Text(text, maxLines: 1, style: small),
        ]);
    Widget bar() => Container(
        width: 1, height: 16, margin: const EdgeInsets.symmetric(horizontal: Space.s), color: scheme.outlineVariant);

    return InkWell(
      onTap: () => openFromBoard(context, ref, accountId: account.id, folderId: inbox?.id),
      onLongPress: () => pickBoardFolders(context, ref, account),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.m, Space.s, Space.m),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            // Портрет в кольце цвета ящика (кольцо 2,5 и такой же зазор).
            AccountAvatar(account: account, radius: 25, ringWidth: 2.5),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                if (label != account.email)
                  Text(account.email,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
              ]),
            ),
            _Count(inboxUnread),
            Icon(AppIcons.chevron_right, color: muted),
          ]),
          const SizedBox(height: Space.s),
          // Счётчики — с начала названия; не помещаются в строку (узкий
          // экран, крупный шрифт) — переносятся.
          Padding(
            padding: const EdgeInsetsDirectional.only(start: avatar + Space.m),
            child: LayoutBuilder(builder: (context, box) {
              final newStat = stat(AppIcons.mail, l10n.plural('boardNewN', inboxUnread),
                  key: ValueKey('board_new_${account.id}'));
              final eventStat = stat(AppIcons.today, events > 0 ? l10n.plural('boardEventsN', events) : '—',
                  key: ValueKey('board_events_${account.id}'));
              final status = MailFreshnessLine(
                accounts: [account],
                warnColor: AppColors.warningText(context),
                okColor: AppColors.successGreen,
                maxLines: 2,
                style: small,
              );
              // Широкий экран — одной строкой, как в образце; телефон —
              // счётчики, под ними когда обновлялось (у всех ящиков
              // одинаково, без обрывков «Обновлено в…»).
              if (box.maxWidth >= MediaQuery.textScalerOf(context).scale(420)) {
                return Row(children: [newStat, bar(), eventStat, bar(), Expanded(child: status)]);
              }
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(crossAxisAlignment: WrapCrossAlignment.center, runSpacing: Space.xs, children: [
                  newStat,
                  bar(),
                  eventStat,
                ]),
                const SizedBox(height: Space.xs),
                status,
              ]);
            }),
          ),
          if (extra.isNotEmpty || smart.isNotEmpty || outbox.isNotEmpty)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: avatar + Space.m - Space.xs, top: Space.s),
              child: Wrap(spacing: Space.s, runSpacing: Space.xs, children: [
                for (final f in extra)
                  ActionChip(
                    key: ValueKey('board_folder_${f.id}'),
                    avatar: Icon(folderIconOf(f), size: Sizes.iconInline),
                    label: Text(_chipText(localizedFolderName(f, l10n), unread[f.id] ?? 0)),
                    onPressed: () => openFromBoard(context, ref, accountId: account.id, folderId: f.id),
                  ),
                for (final f in smart)
                  ActionChip(
                    key: ValueKey('board_smart_${account.id}_${f.id}'),
                    avatar: Icon(smartFolderIcon(f), size: Sizes.iconInline),
                    label: Text(_chipText(f.title(l10n.tr),
                        ref.watch(smartFolderAccountUnreadProvider((id: f.id, account: account.id))).value ?? 0)),
                    onPressed: () => openFromBoard(context, ref, accountId: account.id, smartId: f.id),
                  ),
                if (outbox.isNotEmpty)
                  ActionChip(
                    key: ValueKey('board_outbox_${account.id}'),
                    avatar: Icon(AppIcons.outbox,
                        size: Sizes.iconInline, color: failed > 0 ? AppColors.errorText(context) : null),
                    label: Text(_chipText(l10n.tr('outbox'), outbox.length),
                        style: failed > 0 ? TextStyle(color: AppColors.errorText(context)) : null),
                    onPressed: () => openFromBoard(context, ref, accountId: account.id, folderId: kOutboxFolderId),
                  ),
              ]),
            ),
        ]),
      ),
    );
  }

  static String _chipText(String name, int n) => n > 0 ? '$name  ${n > 999 ? '999+' : n}' : name;
}

/// Плитки внизу: «Сегодня» (встречи, ближайшая), «Задачи» (на сегодня,
/// срочные — если вкладка «Задачи» включена) и «Хранилище» (сколько
/// занимают на телефоне кэш вложений и база писем). Три в ряд; не
/// помещаются (крупный шрифт) — друг под другом.
class _BoardTiles extends ConsumerWidget {
  final Set<String> accountIds;
  const _BoardTiles({required this.accountIds});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final now = DateTime.now();
    final events = [
      for (final e in ref.watch(boardTodayEventsProvider).value ?? const <({String accountId, DateTime start, bool allDay})>[])
        if (accountIds.contains(e.accountId)) e,
    ];
    final next = events.where((e) => !e.allDay && !e.start.isBefore(now)).firstOrNull;
    final String eventsNote;
    if (events.isEmpty) {
      eventsNote = l10n.tr('boardFreeDay');
    } else if (next == null) {
      eventsNote = l10n.tr('boardNoMoreEvents');
    } else {
      final rest = events.length - 1;
      eventsNote = [
        l10n.tr('boardNextAt').replaceAll('{time}', AppDateFormat.time(context, next.start.toLocal())),
        if (rest > 0) l10n.tr('boardMoreUnread').replaceAll('{n}', '$rest'),
      ].join('\n');
    }
    final showTasks = ref.watch(featureFlagsProvider.select((f) => f.showTasksTab));
    final tasks = ref.watch(boardTasksTodayProvider).value ?? (total: 0, urgent: 0);
    // Что занимает место на телефоне: кэш вложений и база писем
    // (01.12.2026, просьба владельца: «кэш вложений и БД — то, что
    // занимает много места»).
    final files = ref.watch(attachmentCacheProvider).currentBytes;
    final dbBytes = ref.watch(boardDbBytesProvider).value ?? 0;
    final total = files + dbBytes;
    final scheme = theme.colorScheme;

    final tiles = <Widget>[
      _Tile(
        key: const ValueKey('board_tile_today'),
        icon: AppIcons.today,
        title: l10n.tr('today'),
        value: l10n.plural('boardEventsN', events.length),
        note: Text(eventsNote, maxLines: 3, overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        onTap: () => context.go('/calendar'),
      ),
      if (showTasks)
        _Tile(
          key: const ValueKey('board_tile_tasks'),
          icon: AppIcons.task_alt,
          title: l10n.tr('tasksLabel'),
          value: l10n.plural('boardTasksN', tasks.total),
          note: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: tasks.urgent > 0
                      ? l10n.plural('boardTasksUrgentN', tasks.urgent)
                      : l10n.tr('boardTasksDueToday')),
              if (tasks.urgent > 0)
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: Space.xs),
                    child: Icon(AppIcons.error, fill: 1, size: 14, color: AppColors.warningText(context)),
                  ),
                ),
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(color: muted),
          ),
          onTap: () => context.go('/tasks'),
        ),
      _Tile(
        key: const ValueKey('board_tile_cache'),
        icon: AppIcons.storage,
        title: l10n.tr('storage'),
        value: formatBytes(total, l10n),
        note: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          // Полоса из двух частей: вложения и база.
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: total <= 0
                  ? ColoredBox(color: scheme.surfaceContainerHighest)
                  : Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (files > 0) Expanded(flex: (files * 1000 ~/ total).clamp(1, 1000), child: ColoredBox(color: scheme.primary)),
                      if (dbBytes > 0)
                        Expanded(flex: (dbBytes * 1000 ~/ total).clamp(1, 1000), child: ColoredBox(color: scheme.tertiary)),
                    ]),
            ),
          ),
          const SizedBox(height: Space.xs),
          // Подпись и под ней размер: узкая плитка (три в ряд) — без обрывков.
          for (final (color, label, bytes) in [
            (scheme.primary, l10n.tr('boardStorageFiles'), files),
            (scheme.tertiary, l10n.tr('boardStorageDb'), dbBytes),
          ]) ...[
            const SizedBox(height: Space.xxs),
            Row(children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: Space.xs),
              Expanded(
                child: Text(label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted)),
              ),
            ]),
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 8 + Space.xs),
              child: Text(formatBytes(bytes, l10n),
                  maxLines: 1, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
            ),
          ],
        ]),
        onTap: () => context.push('/settings/storage'),
      ),
    ];
    return LayoutBuilder(builder: (context, box) {
      final row = box.maxWidth >= MediaQuery.textScalerOf(context).scale(tiles.length * 108.0 + (tiles.length - 1) * Space.s);
      if (!row) {
        return Column(children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(height: Space.s),
            tiles[i],
          ],
        ]);
      }
      return IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < tiles.length; i++) ...[
            if (i > 0) const SizedBox(width: Space.s),
            Expanded(child: tiles[i]),
          ],
        ]),
      );
    });
  }
}

class _Tile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String value;
  final Widget note;
  final VoidCallback onTap;
  const _Tile({super.key, required this.icon, required this.title, required this.value, required this.note, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.m),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Узкая плитка (три в ряд на телефоне): заголовок переносится
            // по словам, значение ужимается, а не обрезается.
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(icon, size: 18, color: scheme.primary),
              const SizedBox(width: Space.xs),
              Expanded(
                child: FitLabel(title, style: theme.textTheme.labelMedium),
              ),
            ]),
            const SizedBox(height: Space.s),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(value, maxLines: 1, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: Space.xxs),
            note,
          ]),
        ),
      ),
    );
  }
}

/// «Папки на карточке»: отметить папки и умные папки ящика (30.11.2026,
/// просьба владельца) — кнопками под его строкой.
Future<void> pickBoardFolders(BuildContext context, WidgetRef ref, AccountModel account) async {
  final l10n = AppLocalizations.of(context);
  final folders = ref.read(accountFoldersProvider(account.id)).value ?? const <FolderModel>[];
  final chosen = ref.read(boardFoldersProvider)[account.id] ?? const <String>[];
  final smartAll = ref.read(smartFoldersProvider);
  // «Входящие» — первыми и тоже на выбор (2.7.23; раньше их в списке не
  // было: «добавьте возможность выбора папки "Входящие"», форум).
  final list = [
    for (final f in folders)
      if (f.type == FolderType.inbox) f,
    for (final f in folders)
      if (f.type != FolderType.inbox && f.type != FolderType.outbox) f,
  ];
  String smartKey(SmartFolder f) => '${BoardFoldersNotifier.smartPrefix}${f.id}';
  // Те, что в меню или уже на карточке; в меню нет ни одной — на выбор все.
  final smartHere = [for (final f in smartAll) if (f.visibleIn([account.id])) f];
  final smartUsed = [for (final f in smartHere) if (f.enabled || chosen.contains(smartKey(f))) f];
  final smart = smartUsed.isEmpty ? smartHere : smartUsed;
  final picked = {...chosen};
  final result = await showAppSheet<List<String>>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.6,
        minChildSize: 0.3,
        maxChildSize: 0.9,
        builder: (ctx, scroll) => Column(children: [
          ListTile(
            title: Text(l10n.tr('boardFolders'), style: Theme.of(ctx).textTheme.titleMedium),
            subtitle: Text(l10n.tr('boardFoldersHint')),
            trailing: FilledButton(
              onPressed: () => Navigator.pop(ctx, [
                for (final f in list)
                  if (picked.contains(f.id)) f.id,
                for (final f in smart)
                  if (picked.contains(smartKey(f))) smartKey(f),
              ]),
              child: Text(l10n.tr('done')),
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(controller: scroll, children: [
              // Умные папки — первыми: их немного, а папок бывает много.
              if (smart.isNotEmpty) ...[
                _PickHeader(l10n.tr('smartFolders')),
                for (final f in smart)
                  CheckboxListTile(
                    key: ValueKey('board_pick_smart_${f.id}'),
                    value: picked.contains(smartKey(f)),
                    secondary: Icon(smartFolderIcon(f)),
                    title: Text(f.title(l10n.tr)),
                    onChanged: (v) => setSheet(() => v == true ? picked.add(smartKey(f)) : picked.remove(smartKey(f))),
                  ),
                _PickHeader(l10n.tr('folders')),
              ],
              for (final f in list)
                CheckboxListTile(
                  key: ValueKey('board_pick_${f.id}'),
                  value: picked.contains(f.id),
                  secondary: Icon(folderIconOf(f)),
                  title: Text(localizedFolderName(f, l10n)),
                  onChanged: (v) => setSheet(() => v == true ? picked.add(f.id) : picked.remove(f.id)),
                ),
            ]),
          ),
        ]),
      ),
    ),
  );
  if (result != null) unawaited(ref.read(boardFoldersProvider.notifier).set(account.id, result));
}

/// Заголовок группы в окне «Папки на карточке».
class _PickHeader extends StatelessWidget {
  final String text;
  const _PickHeader(this.text);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xs),
      child: Text(text, style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
    );
  }
}

/// Число непрочитанных — заметной меткой; ноль — пусто.
class _Count extends StatelessWidget {
  final int n;
  const _Count(this.n);

  @override
  Widget build(BuildContext context) {
    if (n <= 0) return const SizedBox(width: Space.s);
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xxs),
      decoration: BoxDecoration(color: scheme.primaryContainer, borderRadius: BorderRadius.circular(Radii.chip)),
      child: Text(n > 999 ? '999+' : '$n',
          style: TextStyle(color: scheme.onPrimaryContainer, fontWeight: FontWeight.w600)),
    );
  }
}

/// Ящики строкой (2.7.4, просьба владельца 26.11.2026: внизу «Моего дня»,
/// у панели, — ящики кружками с отметкой о новых письмах): портрет, число
/// непрочитанных во «Входящих», название. Нажатие — «Входящие» ящика,
/// удержание — «Сводка ящиков». Ящиков нет — ничего.
class AccountsStrip extends ConsumerWidget {
  const AccountsStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = [for (final a in ref.watch(accountsProvider)) if (a.isActive) a];
    // Под островом (13.12.2026) строка — нижняя панель «Моего дня»: её фон
    // уходит под остров, ящики — над ним (SafeArea берёт высоту острова).
    if (accounts.isEmpty) return const SafeArea(top: false, child: SizedBox.shrink());
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Material(
      key: const ValueKey('accounts_strip'),
      color: theme.colorScheme.surfaceContainerLow,
      child: SafeArea(top: false, child: TextScaleCap.compact(child: SizedBox(
        height: context.textExtent(17, fixed: 59, max: TextScaleLimits.compact),
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
          children: [
            if (accounts.length > 1)
              _StripItem(
                key: const ValueKey('strip_all'),
                avatar: CircleAvatar(
                  radius: 20,
                  backgroundColor: theme.colorScheme.secondaryContainer,
                  child: Icon(AppIcons.all_inbox, color: theme.colorScheme.onSecondaryContainer),
                ),
                label: l10n.tr('allAccounts'),
                unread: ref.watch(totalUnreadCountProvider),
                onTap: () => openFromBoard(context, ref),
              ),
            for (final a in accounts) _AccountStripItem(key: ValueKey('strip_${a.id}'), account: a),
          ],
        ),
      ))),
    );
  }
}

class _AccountStripItem extends ConsumerWidget {
  final AccountModel account;
  const _AccountStripItem({super.key, required this.account});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final folders = ref.watch(accountFoldersProvider(account.id)).value ?? const <FolderModel>[];
    final inbox = folders.where((f) => f.type == FolderType.inbox).firstOrNull;
    final unread = inbox == null ? 0 : (ref.watch(folderUnreadProvider(account.id)).value?[inbox.id] ?? 0);
    final label = ref.watch(accountLabelsProvider)[account.id] ??
        (account.displayName.trim().isEmpty ? account.email : account.displayName.trim());
    return _StripItem(
      avatar: AccountAvatar(account: account, radius: 20),
      label: label,
      unread: unread,
      onTap: () => openFromBoard(context, ref, accountId: account.id, folderId: inbox?.id),
    );
  }
}

class _StripItem extends StatelessWidget {
  final Widget avatar;
  final String label;
  final int unread;
  final VoidCallback onTap;
  const _StripItem({super.key, required this.avatar, required this.label, required this.unread, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      button: true,
      label: unread > 0 ? '$label, $unread' : label,
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: () => context.go('/accounts'),
      child: InkWell(
        borderRadius: BorderRadius.circular(Radii.chip),
        onTap: onTap,
        onLongPress: () => context.go('/accounts'),
        child: SizedBox(
          width: 68,
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Stack(clipBehavior: Clip.none, children: [
              avatar,
              if (unread > 0)
                Positioned(
                  right: -6,
                  top: -4,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    constraints: const BoxConstraints(minWidth: 18),
                    decoration: BoxDecoration(
                      color: scheme.error,
                      borderRadius: BorderRadius.circular(9),
                      border: Border.all(color: scheme.surfaceContainerLow, width: 1.5),
                    ),
                    child: Text(unread > 99 ? '99+' : '$unread',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: scheme.onError, fontSize: 10, fontWeight: FontWeight.bold)),
                  ),
                ),
            ]),
            const SizedBox(height: Space.xxs),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: unread > 0 ? FontWeight.w600 : FontWeight.normal)),
          ]),
        ),
      ),
    );
  }
}

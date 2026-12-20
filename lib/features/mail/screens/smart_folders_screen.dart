// lib/features/mail/screens/smart_folders_screen.dart
// «Умные папки» (29.11.2026, просьба владельца): список с выключателями
// (выключенная пропадает из меню, как папка в «Синхронизации папок»),
// порядок перетаскиванием, создание; окно папки — название и условия.
// Папки хранятся только на этом устройстве, на сервер не уходят.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/category_colors.dart';
import '../../../data/models/account_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/app_menu_button.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import '../../../services/accounts/account_labels.dart' show accountLabelsProvider;
import '../../settings/providers/categories_provider.dart';
import '../../settings/providers/settings_provider.dart';
import '../providers/drawer_prefs.dart' show FavoriteIconOnlyNotifier, favoriteIconOnlyProvider;
import '../providers/mail_providers.dart';
import '../providers/smart_folders.dart';

/// Открыть список умных папок.
Future<void> openSmartFoldersScreen(NavigatorState nav) =>
    nav.push(MaterialPageRoute<void>(builder: (_) => const SmartFoldersScreen()));

/// Окно умной папки: новая ([initial] — заготовка, например, из текущего
/// фильтра ленты) или правка. Возвращает сохранённую папку; null — закрыли.
Future<SmartFolder?> openSmartFolderEditor(NavigatorState nav, {SmartFolder? initial, bool isNew = true}) =>
    nav.push(MaterialPageRoute<SmartFolder>(
        fullscreenDialog: true, builder: (_) => SmartFolderEditScreen(initial: initial, isNew: isNew)));

/// Подпись условия-флажка.
String smartFlagLabel(MailFilter f, AppLocalizations l10n) => switch (f) {
      MailFilter.unread => l10n.tr('unread'),
      MailFilter.flagged => l10n.tr('flagged'),
      MailFilter.toMe => l10n.tr('filterToMe'),
      MailFilter.mentions => l10n.tr('mentionsFilter'),
      MailFilter.attachments => l10n.tr('withAttachments'),
      MailFilter.vip => 'VIP',
      MailFilter.control => l10n.tr('controlFilter'),
      MailFilter.later => l10n.tr('laterFilter'),
      MailFilter.today => l10n.tr('today'),
      MailFilter.none => '',
    };

String smartPeriodLabel(int days, AppLocalizations l10n) => switch (days) {
      0 => l10n.tr('smartAnyTime'),
      1 => l10n.tr('today'),
      7 => l10n.tr('smartDays7'),
      30 => l10n.tr('smartDays30'),
      90 => l10n.tr('smartDays90'),
      _ => l10n.tr('smartDays365'),
    };

/// Подпись ящика: своё название (2.6.1), иначе адрес.
String smartAccountLabel(AccountModel a, Map<String, String> labels) => labels[a.id] ?? a.email;

/// Условия папки одной строкой: «Непрочитанные · «смета» · от: corp.ru ·
/// Работа».
String smartFolderSummary(SmartFolder f, AppLocalizations l10n, List<AccountModel> accounts,
        {Map<String, String> labels = const {}}) =>
    [
      for (final flag in SmartFolder.flagChoices)
        if (f.flags.contains(flag)) smartFlagLabel(flag, l10n),
      if (f.category != null) f.category!,
      if (f.words.trim().isNotEmpty) '«${f.words.trim()}»',
      if (f.from.trim().isNotEmpty) '${l10n.tr('smartFrom')}: ${f.from.trim()}',
      if (f.days > 0) smartPeriodLabel(f.days, l10n),
      if (accounts.length > 1)
        if (f.followView)
          l10n.tr('smartScopeView')
        else if (f.accountIds.isEmpty)
          l10n.tr('smartAllAccounts')
        else
          [
            for (final a in accounts)
              if (f.accountIds.contains(a.id)) smartAccountLabel(a, labels),
          ].join(', '),
    ].join(' · ');

class SmartFoldersScreen extends ConsumerWidget {
  const SmartFoldersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final folders = ref.watch(smartFoldersProvider);
    final accounts = ref.watch(accountsProvider);
    final notifier = ref.read(smartFoldersProvider.notifier);
    final missingPresets = SmartFolder.presets.any((p) => !folders.any((f) => f.id == p.id));
    // Размер плитки в меню (30.11.2026, просьба владельца: умные папки —
    // плитками, как «Избранное», с размером и порядком): значок с подписью
    // или только значок; порядок — перетаскиванием строк.
    final iconOnly = ref.watch(favoriteIconOnlyProvider);
    return Scaffold(
      appBar: TextScaleCapBar(
        child: AppBar(
          title: Text(l10n.tr('smartFolders')),
          actions: [
            if (missingPresets)
              AppMenuButton<String>(
                onSelected: (_) => unawaited(notifier.restorePresets()),
                itemBuilder: (_) => [
                  AppMenuEntry(value: 'presets', icon: AppIcons.restart_alt, label: l10n.tr('smartRestorePresets')),
                ],
              ),
          ],
        ),
      ),
      body: ReorderableListView(
        padding: const EdgeInsets.only(bottom: 88),
        header: Padding(
          padding: const EdgeInsets.all(Space.l),
          child: Text('${l10n.tr('smartFoldersHint')}\n\n${l10n.tr('smartTilesHint')}',
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
        ),
        // onReorder, а не onReorderItem: см. reorder_index.dart (Аврора).
        // ignore: deprecated_member_use
        onReorder: (a, b) => unawaited(notifier.reorder(a, b)),
        children: [
          for (final f in folders)
            ListTile(
              key: ValueKey('smart_row_${f.id}'),
              leading: Icon(smartFolderIcon(f), color: f.enabled ? theme.colorScheme.primary : AppColors.mutedText(context)),
              title: Text(f.title(l10n.tr)),
              subtitle: Text(smartFolderSummary(f, l10n, accounts, labels: ref.watch(accountLabelsProvider)),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final key in [FavoriteIconOnlyNotifier.smartKey(f.id)])
                  IconButton(
                    key: ValueKey('smart_size_${f.id}'),
                    tooltip: l10n.tr(iconOnly.contains(key) ? 'tileIconOnly' : 'tileIconText'),
                    isSelected: iconOnly.contains(key),
                    icon: Icon(iconOnly.contains(key) ? AppIcons.tile_small : AppIcons.tile_wide),
                    // У выключенной папки плитки нет — и размера тоже.
                    onPressed: f.enabled
                        ? () => unawaited(ref.read(favoriteIconOnlyProvider.notifier).set(key, !iconOnly.contains(key)))
                        : null,
                  ),
                Switch(
                  key: ValueKey('smart_switch_${f.id}'),
                  value: f.enabled,
                  onChanged: (v) => unawaited(notifier.setEnabled(f.id, v)),
                ),
              ]),
              onTap: () => unawaited(openSmartFolderEditor(Navigator.of(context), initial: f, isNew: false)),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const ValueKey('smart_create'),
        onPressed: () => unawaited(openSmartFolderEditor(Navigator.of(context))),
        icon: const Icon(AppIcons.add),
        label: Text(l10n.tr('smartFolderCreate')),
      ),
    );
  }
}

class SmartFolderEditScreen extends ConsumerStatefulWidget {
  final SmartFolder? initial;
  final bool isNew;
  const SmartFolderEditScreen({super.key, this.initial, this.isNew = true});

  @override
  ConsumerState<SmartFolderEditScreen> createState() => _SmartFolderEditScreenState();
}

class _SmartFolderEditScreenState extends ConsumerState<SmartFolderEditScreen> {
  late final TextEditingController _name = TextEditingController(text: widget.initial?.name ?? '');
  late final TextEditingController _from = TextEditingController(text: widget.initial?.from ?? '');
  late final TextEditingController _words = TextEditingController(text: widget.initial?.words ?? '');
  late Set<MailFilter> _flags = {...?widget.initial?.flags};
  late String? _category = widget.initial?.category;
  late int _days = widget.initial?.days ?? 0;
  late Set<String> _accounts = {...?widget.initial?.accountIds};

  /// Выбранный значок (ключ smartFolderIcons); null — «Авто».
  late String? _icon = widget.initial?.icon;

  /// «Открытый ящик» (письма ящика, открытого в меню); выбраны ящики —
  /// нет; ни то ни другое — все ящики.
  late bool _followView = widget.initial?.followView ?? true;

  @override
  void initState() {
    super.initState();
    for (final c in [_name, _from, _words]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _from.dispose();
    _words.dispose();
    super.dispose();
  }

  SmartFolder get _draft => SmartFolder(
        id: widget.initial?.id ?? SmartFoldersNotifier.newId(),
        name: _name.text.trim(),
        flags: _flags,
        category: _category,
        from: _from.text.trim(),
        words: _words.text.trim(),
        days: _days,
        accountIds: _followView ? const [] : _accounts.toList(),
        followView: _followView,
        preset: widget.initial?.preset,
        enabled: widget.initial?.enabled ?? true,
        icon: _icon,
      );

  bool get _canSave {
    final d = _draft;
    return d.hasConditions && (d.name.isNotEmpty || d.preset != null);
  }

  Future<void> _save() async {
    if (!_canSave) return;
    final f = _draft;
    await ref.read(smartFoldersProvider.notifier).save(f);
    if (mounted) Navigator.of(context).pop(f);
  }

  Future<void> _delete() async {
    final l10n = AppLocalizations.of(context);
    final f = widget.initial;
    if (f == null) return;
    final ok = await confirmDestructive(context,
        title: l10n.tr('smartDeleteTitle').replaceAll('{name}', f.title(l10n.tr)),
        message: l10n.tr('smartDeleteMessage'));
    if (!ok || !mounted) return;
    await ref.read(smartFoldersProvider.notifier).remove(f.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final accounts = ref.watch(accountsProvider);
    final control = ref.watch(settingsProvider.select((s) => s.mailControl));
    final colors = ref.watch(categoryColorsProvider);
    // Без повторов, в порядке первого появления.
    final categories = <String>{
      ...ref.watch(categoriesProvider),
      for (final c in CategoryColors.serverList) c.name,
      ?_category,
    }.toList();
    final muted = theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context));

    Widget section(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(top: Space.l),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title,
                style: theme.textTheme.titleSmall?.copyWith(color: theme.colorScheme.primary, fontWeight: FontWeight.w500)),
            const SizedBox(height: Space.s),
            child,
          ]),
        );

    return Scaffold(
      appBar: TextScaleCapBar(
        child: AppBar(
          title: Text(l10n.tr(widget.isNew ? 'smartFolderNew' : 'smartFolderEdit')),
          actions: [
            if (!widget.isNew)
              IconButton(
                key: const ValueKey('smart_delete'),
                tooltip: l10n.delete,
                icon: const Icon(AppIcons.delete),
                onPressed: () => unawaited(_delete()),
              ),
            TextButton(
              key: const ValueKey('smart_save'),
              onPressed: _canSave ? () => unawaited(_save()) : null,
              child: Text(l10n.tr('save')),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.xxl),
        children: [
          TextField(
            key: const ValueKey('smart_name'),
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: l10n.tr('smartFolderName'),
              hintText: widget.initial?.preset == null ? null : l10n.tr(widget.initial!.preset!),
              // Значок папки — как в меню (выбранный или «Авто»).
              prefixIcon: Icon(smartFolderIcon(_draft), color: theme.colorScheme.primary),
            ),
          ),
          // Значок (01.12.2026, просьба владельца): «Авто» — по главному
          // условию, как раньше, или любой из набора.
          section(
            l10n.tr('smartIcon'),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                _IconChoice(
                  key: const ValueKey('smart_icon_auto'),
                  icon: smartFolderAutoIcon(_draft),
                  label: l10n.tr('smartIconAuto'),
                  selected: _icon == null,
                  onTap: () => setState(() => _icon = null),
                ),
                for (final e in smartFolderIcons.entries)
                  _IconChoice(
                    key: ValueKey('smart_icon_${e.key}'),
                    icon: e.value,
                    selected: _icon == e.key,
                    onTap: () => setState(() => _icon = e.key),
                  ),
              ]),
              const SizedBox(height: Space.xs),
              Text(l10n.tr('smartIconHint'), style: muted),
            ]),
          ),
          section(
            l10n.tr('smartConditions'),
            Wrap(spacing: Space.s, runSpacing: Space.s, children: [
              for (final f in SmartFolder.flagChoices)
                if (f != MailFilter.control || control || _flags.contains(f))
                  FilterChip(
                    key: ValueKey('smart_flag_${f.name}'),
                    label: Text(smartFlagLabel(f, l10n)),
                    selected: _flags.contains(f),
                    onSelected: (on) => setState(() => _flags = on ? {..._flags, f} : ({..._flags}..remove(f))),
                  ),
            ]),
          ),
          section(
            l10n.tr('smartCategory'),
            Wrap(spacing: Space.s, runSpacing: Space.s, children: [
              ChoiceChip(
                label: Text(l10n.tr('smartAnyCategory')),
                selected: _category == null,
                onSelected: (_) => setState(() => _category = null),
              ),
              for (final c in categories)
                ChoiceChip(
                  key: ValueKey('smart_cat_$c'),
                  avatar: Icon(AppIcons.label, fill: 1, size: 16, color: categoryColor(c, colors)),
                  label: Text(c),
                  selected: _category == c,
                  onSelected: (_) => setState(() => _category = _category == c ? null : c),
                ),
            ]),
          ),
          section(
            l10n.tr('smartFrom'),
            TextField(
              key: const ValueKey('smart_from'),
              controller: _from,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(hintText: l10n.tr('smartFromHint'), isDense: true),
            ),
          ),
          section(
            l10n.tr('smartWords'),
            TextField(
              key: const ValueKey('smart_words'),
              controller: _words,
              decoration: InputDecoration(hintText: l10n.tr('smartWordsHint'), isDense: true),
            ),
          ),
          section(
            l10n.tr('smartPeriod'),
            Wrap(spacing: Space.s, runSpacing: Space.s, children: [
              for (final d in SmartFolder.periods)
                ChoiceChip(
                  key: ValueKey('smart_days_$d'),
                  label: Text(smartPeriodLabel(d, l10n)),
                  selected: _days == d,
                  onSelected: (_) => setState(() => _days = d),
                ),
            ]),
          ),
          // Для каких ящиков (29.11.2026, просьба владельца: «у рабочего и
          // личного ящика предпочтения разные»): открытый в меню, все или
          // выбранные — папка с выбранными видна в меню, когда открыт
          // один из них.
          if (accounts.length > 1)
            section(
              l10n.tr('smartAccounts'),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: Space.s, runSpacing: Space.s, children: [
                  ChoiceChip(
                    key: const ValueKey('smart_scope_view'),
                    label: Text(l10n.tr('smartScopeView')),
                    selected: _followView,
                    onSelected: (_) => setState(() => _followView = true),
                  ),
                  ChoiceChip(
                    key: const ValueKey('smart_scope_all'),
                    label: Text(l10n.tr('smartAllAccounts')),
                    selected: !_followView && _accounts.isEmpty,
                    onSelected: (_) => setState(() {
                      _followView = false;
                      _accounts = {};
                    }),
                  ),
                  for (final a in accounts)
                    FilterChip(
                      key: ValueKey('smart_acc_${a.id}'),
                      avatar: CircleAvatar(backgroundColor: Color(a.colorValue), radius: 6),
                      label: Text(smartAccountLabel(a, ref.watch(accountLabelsProvider))),
                      selected: !_followView && _accounts.contains(a.id),
                      onSelected: (on) => setState(() {
                        final was = _followView ? <String>{} : _accounts;
                        _followView = false;
                        _accounts = on ? {...was, a.id} : ({...was}..remove(a.id));
                      }),
                    ),
                ]),
                const SizedBox(height: Space.xs),
                Text(l10n.tr('smartScopeHint'), style: muted),
              ]),
            ),
          const SizedBox(height: Space.l),
          if (!_draft.hasConditions)
            Text(l10n.tr('smartNeedCondition'), style: muted?.copyWith(color: theme.colorScheme.error))
          else
            Text(l10n.tr('smartFoldersHint'), style: muted),
        ],
      ),
    );
  }
}

/// Значок на выбор в окне умной папки: круг, выбранный — с рамкой цвета
/// темы. [label] — подпись под значком («Авто»).
class _IconChoice extends StatelessWidget {
  final IconData icon;
  final String? label;
  final bool selected;
  final VoidCallback onTap;

  const _IconChoice({super.key, required this.icon, this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final circle = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? scheme.secondaryContainer : scheme.surfaceContainerHigh,
        border: Border.all(color: selected ? scheme.primary : Colors.transparent, width: 2),
      ),
      child: Icon(icon, size: 22, color: selected ? scheme.primary : scheme.onSurfaceVariant),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: label == null
            ? circle
            : Row(mainAxisSize: MainAxisSize.min, children: [
                circle,
                Padding(
                  padding: const EdgeInsets.only(left: Space.xs, right: Space.s),
                  child: Text(label!, style: Theme.of(context).textTheme.labelLarge),
                ),
              ]),
      ),
    );
  }
}

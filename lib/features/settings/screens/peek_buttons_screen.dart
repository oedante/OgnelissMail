// lib/features/settings/screens/peek_buttons_screen.dart
// «Настройки → Список писем → Кнопки карточки письма» (12.12.2026).
// Пользователь на форуме: «нашёл возможность редактирования вот этих иконок?
// Порядок изменить и/или отключить ненужные (много места занимают)»;
// владелец: «дадим возможность пользователям настроить значки».
//
// Два списка:
// - «Под карточкой» — до пяти кнопок: порядок перетаскиванием за ≡,
//   «⊖» — убрать, «Добавить кнопку» — из остальных действий;
// - «В „Ещё“» — переключатели: выключенное в «Ещё» не показывается.
// «Вернуть как было» — ряд и «Ещё», как до настройки. Сюда же ведёт
// «Настроить кнопки» внизу развёрнутого «Ещё» карточки.
//
// Третий список (2.7.21, отзыв пользователя на форуме 15.12.2026) —
// «„Ещё“ в открытом письме»: переключатели меню кнопки «Ещё» на панели под
// письмом. Кнопок, стоящих на панели (2.7.22 — набор свой), в нём нет,
// порядок — по группам.

import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart' show AppColors;
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../../services/translation/translator.dart' show translationPlatformSupported;
import '../../mail/message_window.dart' show MessageWindow;
import '../../mail/providers/drawer_prefs.dart' show mailBarOrderProvider;
import '../../mail/providers/peek_buttons.dart';
import '../providers/feature_flags_provider.dart';
import '../providers/settings_provider.dart';

/// Бывает ли действие открытого письма на этом устройстве — для «Ещё» и
/// панели под письмом (2.7.22): «На контроль» — если включён, отдельное окно
/// — на компьютере, перевод — где есть движок, «Файлы отправителя» — с
/// разделом файлов. Сама «Ещё» — только кнопка панели.
bool mailMoreAvailable(WidgetRef ref, MailMoreAction a) => switch (a) {
      MailMoreAction.control => ref.watch(settingsProvider.select((s) => s.mailControl)),
      MailMoreAction.window => MessageWindow.supported,
      MailMoreAction.translate => translationPlatformSupported,
      MailMoreAction.senderFiles => ref.watch(featureFlagsProvider.select((f) => f.showFileHub)),
      MailMoreAction.more => false,
      _ => true,
    };

class PeekButtonsScreen extends ConsumerWidget {
  const PeekButtonsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final cfg = ref.watch(peekButtonsProvider);
    final notifier = ref.read(peekButtonsProvider.notifier);
    final control = ref.watch(settingsProvider.select((s) => s.mailControl));
    bool available(MailCardAction a) => a != MailCardAction.control || control;
    // Ряд, как его видно в карточке: без «Контроля» вместо «На контроль» —
    // флаг. Правки — от него же.
    final row = cfg.shownRow(available);
    final full = row.length >= PeekButtons.maxRow;

    Future<void> setRow(List<MailCardAction> list) => notifier.setRow(list);

    final rowList = ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: row.length,
      // onReorderItem появился в Flutter 3.41; pubspec допускает 3.38.
      // ignore: deprecated_member_use
      onReorder: (from, to) {
        final list = [...row];
        if (to > from) to -= 1;
        final v = list.removeAt(from);
        list.insert(to, v);
        unawaited(setRow(list));
      },
      itemBuilder: (ctx, i) {
        final a = row[i];
        return Material(
          key: ValueKey('peek_row_${a.name}'),
          type: MaterialType.transparency,
          child: ListTile(
            leading: Icon(mailCardIcon(a), color: scheme.primary),
            title: Text(mailCardLabel(a, l10n)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                key: ValueKey('peek_remove_${a.name}'),
                tooltip: l10n.tr('peekButtonsRemove'),
                icon: Icon(AppIcons.do_not_disturb_on, color: AppColors.errorText(context)),
                onPressed: () => unawaited(setRow([for (final x in row) if (x != a) x])),
              ),
              ReorderableDragStartListener(
                index: i,
                child: const Padding(
                  padding: EdgeInsets.all(Space.s),
                  child: Icon(AppIcons.drag_handle),
                ),
              ),
            ]),
          ),
        );
      },
    );

    // «Ещё» — всё, чего нет под карточкой, по группам, как в карточке. Флаг
    // под карточкой — в «Ещё» его «Срок флажка».
    final more = <Widget>[
      for (final (_, items) in mailCardGroups)
        for (final a in items)
          if (available(a) && (!row.contains(a) || a == MailCardAction.flag))
            SettingsSwitchItem(
              key: ValueKey('peek_more_${a.name}'),
              icon: mailCardIcon(a),
              title: a == MailCardAction.flag && row.contains(a) ? l10n.tr('flagDueTitle') : mailCardLabel(a, l10n),
              value: !cfg.hidden.contains(a),
              onChanged: (v) => unawaited(notifier.setShown(a, v)),
            ),
    ];

    // «Ещё» открытого письма: только то, что на этом устройстве бывает, и
    // чего нет на панели под письмом (2.7.22: набор панели — свой).
    final onBar = ref.watch(mailBarOrderProvider);
    final mailMore = <Widget>[
      for (final (_, items) in mailMoreGroups)
        for (final a in items)
          if (mailMoreAvailable(ref, a) && !onBar.contains(a))
            SettingsSwitchItem(
              key: ValueKey('mail_more_${a.name}'),
              icon: mailMoreIcon(a),
              title: mailMoreLabel(a, l10n),
              value: !cfg.mailHidden.contains(a),
              onChanged: (v) => unawaited(notifier.setMailShown(a, v)),
            ),
    ];

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr('peekButtons')))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, 0),
            child: Text(l10n.tr('peekButtonsIntro'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
          SettingsSectionTitle(l10n.tr('peekButtonsRow'), count: row.length),
          if (row.isNotEmpty) SettingsGroup(children: [rowList]),
          const SizedBox(height: Space.s),
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('peek_add'),
              icon: AppIcons.add,
              title: l10n.tr('peekButtonsAdd'),
              subtitle: full ? l10n.tr('peekButtonsFull') : null,
              onTap: full ? null : () => unawaited(_pickAdd(context, ref, row, available)),
            ),
          ]),
          SettingsSectionTitle(l10n.tr('peekButtonsMore')),
          SettingsGroup(children: more),
          SettingsSectionTitle(l10n.tr('peekButtonsMailMore')),
          Padding(
            padding: const EdgeInsets.only(left: Space.l, right: Space.l, bottom: Space.s),
            child: Text(l10n.tr('peekButtonsMailMoreIntro'),
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
          ),
          SettingsGroup(key: const ValueKey('mail_more_group'), children: mailMore),
          const SizedBox(height: Space.s),
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('peek_reset'),
              icon: AppIcons.restart_alt,
              title: l10n.tr('peekButtonsReset'),
              onTap: cfg.isDefault ? null : () => unawaited(notifier.reset()),
            ),
          ]),
        ],
      ),
    );
  }

  /// Шторка: какое действие поставить под карточку.
  Future<void> _pickAdd(
    BuildContext context,
    WidgetRef ref,
    List<MailCardAction> row,
    bool Function(MailCardAction) available,
  ) async {
    final l10n = AppLocalizations.of(context);
    final rest = [
      for (final (_, items) in mailCardGroups)
        for (final a in items)
          if (available(a) && !row.contains(a)) a,
    ];
    final picked = await showAppSheet<MailCardAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text(l10n.tr('peekButtonsAdd'), style: Theme.of(ctx).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final a in rest)
                  ListTile(
                    key: ValueKey('peek_pick_${a.name}'),
                    leading: Icon(mailCardIcon(a)),
                    title: Text(mailCardLabel(a, l10n)),
                    onTap: () => Navigator.of(ctx).pop(a),
                  ),
              ]),
            ),
          ]),
        ),
      ),
    );
    if (picked == null) return;
    await ref.read(peekButtonsProvider.notifier).setRow([...row, picked]);
  }
}

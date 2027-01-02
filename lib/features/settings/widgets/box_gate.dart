// lib/features/settings/widgets/box_gate.dart
// Ящик, который настраивают (02.01.2027, «Настройки «Малахит»», раздел
// «Риск адресации»). Ссылка на удалённый или скрытый ящик раньше молча
// открывала настройки того, что выбран в ленте: правка уходила в чужой ящик.
//
// - адрес страницы назвал ящик — только он; нет такого — правка
//   останавливается: «Ящик недоступен», «Выбрать другой»;
// - не назвал — один ящик открывается сразу, несколько — сначала выбор;
// - ящик удалили, пока форма открыта, — форма закрывается так же.

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart' show AppColors;
import '../../../core/theme/tokens.dart';
import '../../../data/models/account_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/accounts/account_labels.dart';
import '../../../widgets/common/account_avatar.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../../widgets/ui/empty_state.dart';
import '../../../widgets/ui/motion_widgets.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../mail/providers/mail_providers.dart';
import 'settings_split.dart';

/// Имя ящика для списка: название, заданное человеком, имя отправителя или
/// адрес. Рядом всегда стоит адрес: имена у ящиков бывают одинаковые.
String boxTitle(AccountModel a, Map<String, String> labels) {
  final label = (labels[a.id] ?? '').trim();
  if (label.isNotEmpty) return label;
  final name = a.displayName.trim();
  return name.isNotEmpty ? name : a.email;
}

/// Та же страница настроек, но другого ящика: `/settings/account/:id[/…]`
/// или `…?accountId=`.
String settingsLocationForBox(String location, String id) {
  final uri = Uri.parse(location);
  final parts = uri.path.split('/');
  final at = parts.indexOf('account');
  if (at > 0 && at + 1 < parts.length) {
    parts[at + 1] = Uri.encodeComponent(id);
    return uri.hasQuery ? '${parts.join('/')}?${uri.query}' : parts.join('/');
  }
  return uri.replace(queryParameters: {...uri.queryParameters, 'accountId': id}).toString();
}

/// Строка ящика в настройках: портрет, имя, адрес, значение справа или
/// «Основной».
class BoxItem extends ConsumerWidget {
  const BoxItem({super.key, required this.account, required this.onTap, this.value, this.primaryMark = false, this.selected = false});

  final AccountModel account;
  final VoidCallback? onTap;

  /// Что выбрано у этого ящика: «30 дней», «Без звука», имя подписи.
  final String? value;

  /// Отметить основной ящик (когда ящиков несколько).
  final bool primaryMark;
  final bool selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final title = boxTitle(account, ref.watch(accountLabelsProvider));
    final primary = primaryMark && account.isPrimary && ref.watch(accountsProvider).length > 1;
    return SettingsItem(
      leading: AccountAvatar(account: account, radius: 18),
      title: title,
      subtitle: title == account.email ? null : account.email,
      subtitleOneLine: true,
      value: value ?? (primary ? l10n.tr('primaryBox') : null),
      selected: selected,
      onTap: onTap,
    );
  }
}

/// Чей это экран: портрет, имя и полный адрес; ящиков несколько — нажатие
/// меняет ящик, сама задача (подписи, автоответ, папки) остаётся.
class BoxHeader extends ConsumerWidget {
  const BoxHeader({super.key, required this.account, this.note, this.where, this.canLeave});

  final AccountModel account;

  /// Вторая строка под адресом: «Яндекс · Основной».
  final String? note;

  /// Каким ящикам подходит этот экран (правила Exchange — только им).
  final bool Function(AccountModel)? where;

  /// Есть несохранённое — спросить до смены ящика.
  final Future<bool> Function()? canLeave;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final labels = ref.watch(accountLabelsProvider);
    final boxes = [
      for (final a in ref.watch(accountsProvider))
        if (where?.call(a) ?? true) a,
    ];
    final title = boxTitle(account, labels);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: AppColors.mutedText(context));
    final many = boxes.length > 1;

    Future<void> change() async {
      final id = await showChoiceSheet<String>(
        context,
        title: l10n.tr('boxChoose'),
        selected: account.id,
        entries: [
          for (final a in boxes)
            AppMenuEntry(
              value: a.id,
              label: boxTitle(a, labels),
              subtitle: boxTitle(a, labels) == a.email ? null : a.email,
            ),
        ],
      );
      if (id == null || id == account.id || !context.mounted) return;
      if (canLeave != null && !await canLeave!()) return;
      if (context.mounted) openSameForBox(context, from: account.id, to: id);
    }

    return Semantics(
      button: many,
      label: many ? l10n.tr('boxSwitch') : null,
      child: InkWell(
        key: const ValueKey('box_header'),
        borderRadius: Radii.cardAll,
        onTap: many ? change : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.s),
          child: Row(children: [
            AccountAvatar(account: account, radius: 22),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                // Адрес — целиком: он один отличает ящики с одинаковым именем.
                if (title != account.email) Text(account.email, style: muted),
                if (note != null) Text(note!, style: muted),
              ]),
            ),
            if (many) ...[
              const SizedBox(width: Space.s),
              Icon(AppIcons.expand_more, color: theme.colorScheme.onSurfaceVariant),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Открыть эту же страницу настроек у другого ящика. Под ней бывает экран
/// прежнего ящика — он тоже меняется: «Назад» ведёт к ящику, который
/// настраивают, а не к прежнему.
void openSameForBox(BuildContext context, {required String from, required String to}) {
  final router = GoRouter.of(context);
  final nav = Navigator.of(context);
  final state = GoRouterState.of(context);
  final here = state.uri.toString();
  final target = settingsLocationForBox(here, to);
  final parent = '/settings/account/${Uri.encodeComponent(from)}';
  final matches = router.routerDelegate.currentConfiguration.matches;
  final under = state.uri.path != parent &&
      matches.any((m) => m is ImperativeRouteMatch && m.matches.uri.path == parent);
  if (!under) {
    unawaited(router.replace(target, extra: state.extra));
    return;
  }
  nav.popUntil((r) {
    final s = r.settings;
    return s is! SettingsPage || Uri.parse(s.location).path == parent;
  });
  final top = router.routerDelegate.currentConfiguration.matches.last;
  unawaited(router.replace('/settings/account/${Uri.encodeComponent(to)}',
      extra: top is ImperativeRouteMatch ? top.matches.extra : null));
  WidgetsBinding.instance.addPostFrameCallback((_) => unawaited(router.push(target)));
}

/// Пропускает к настройкам ящика только с существующим ящиком.
class BoxGate extends ConsumerStatefulWidget {
  const BoxGate({super.key, required this.accountId, required this.title, required this.builder, this.where});

  /// Из адреса страницы; null — ящик не назван.
  final String? accountId;

  /// Название страницы (ключ перевода) — для выбора и «Ящик недоступен».
  final String title;

  /// Каким ящикам подходит страница. Никакому — [builder] получает null и
  /// сам объясняет, чего не хватает.
  final bool Function(AccountModel)? where;
  final Widget Function(String? accountId) builder;

  @override
  ConsumerState<BoxGate> createState() => _BoxGateState();
}

class _BoxGateState extends ConsumerState<BoxGate> {
  bool _loaded = false;
  bool _choose = false;

  @override
  void initState() {
    super.initState();
    unawaited(ref.read(accountsProvider.notifier).loaded.then((_) {
      if (mounted) setState(() => _loaded = true);
    }));
  }

  @override
  void didUpdateWidget(BoxGate old) {
    super.didUpdateWidget(old);
    if (old.accountId != widget.accountId) _choose = false;
  }

  /// Ключ — по ящику: сменили ящик — поля формы не остаются от прежнего.
  Widget _open(String? id) => KeyedSubtree(key: ValueKey('box:$id'), child: widget.builder(id));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final all = ref.watch(accountsProvider);
    final id = widget.accountId;
    if (id != null && !_choose && all.any((a) => a.id == id)) return _open(id);

    Widget page(Widget body) => Scaffold(appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr(widget.title)))), body: body);

    // Список ещё читается — ящик не «недоступен».
    if (!_loaded && all.isEmpty) return page(const LoadingCenter());
    final fit = [
      for (final a in all)
        if (widget.where?.call(a) ?? true) a,
    ];
    if (id != null && !_choose) {
      return page(EmptyState(
        icon: AppIcons.mail,
        title: l10n.tr('boxGone'),
        message: l10n.tr('boxGoneHint'),
        actionLabel: fit.isEmpty ? null : l10n.tr('boxChooseOther'),
        onAction: fit.isEmpty ? null : () => setState(() => _choose = true),
      ));
    }
    if (fit.isEmpty) return _open(null);
    if (fit.length == 1 && id == null) return _open(fit.first.id);
    final state = GoRouterState.of(context);
    return page(ListView(
      padding: const EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.xl),
      children: [
        SettingsSectionTitle(l10n.tr('boxChoose')),
        SettingsGroup(children: [
          for (final a in fit)
            BoxItem(
              key: ValueKey('box_choice_${a.id}'),
              account: a,
              primaryMark: true,
              onTap: () => context.replace(settingsLocationForBox(state.uri.toString(), a.id), extra: state.extra),
            ),
        ]),
      ],
    ));
  }
}

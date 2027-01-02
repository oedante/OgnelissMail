// lib/features/settings/screens/settings_screen.dart
// Главный экран настроек («Настройки «Малахит»», 02.01.2027,
// docs/plan/SETTINGS_MALACHITE.md): три группы — почтовые ящики, почта,
// приложение. Строки — только название и то, что выбрано; пояснения — внутри.
// Поиск — прямо здесь: найденное встаёт на место списка (settings_search.dart).
// Каждая настройка — в одном месте (settings_sections.dart).

import 'package:flutter/services.dart' show HardwareKeyboard, KeyDownEvent, KeyEvent, LogicalKeyboardKey;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/background/foreground_sync_controller.dart';
import '../../../services/security/managed_config.dart';
import '../../../services/security/pin_lock_service.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/search_decoration.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../mail/providers/mail_providers.dart';
import '../providers/settings_provider.dart';
import '../settings_search.dart';
import '../settings_sections.dart';
import '../widgets/box_gate.dart';
import '../widgets/managed_policy_section.dart';
import '../widgets/settings_split.dart';
import '../widgets/settings_spot.dart';
import 'appearance_screen.dart' show themeChoiceLabel;

/// Ящиков больше — на главном экране основной и следующий, остальные — в
/// «Все N»: десять ящиков не отодвигают настройки вниз.
const _shownBoxes = 2;

class SettingsScreen extends ConsumerWidget {
  /// Список разделов слева в две колонки (компьютер, планшет —
  /// [SettingsSplitFrame]): выбранный раздел выделен, раздел открывается
  /// справа.
  final bool pane;

  /// Раздел, открытый справа ([currentSettingsSection]).
  final String selected;

  const SettingsScreen({super.key, this.pane = false, this.selected = '/settings'});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final query = ref.watch(settingsQueryProvider);
    // Из списка раздел открывается с отметкой: в две колонки — справа
    // вместо открытого, без «Назад».
    void open(String location, {List<String> spot = const []}) {
      if (spot.isNotEmpty) SettingsSpot.aim(location, spot);
      openSettingsSectionWith(GoRouter.of(context), Navigator.of(context, rootNavigator: true), location, split: pane);
    }

    return PopScope(
      // «Назад» сначала убирает запрос, потом закрывает настройки.
      canPop: pane || query.isEmpty,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) ref.read(settingsQueryProvider.notifier).state = '';
      },
      child: Scaffold(
        appBar: TextScaleCapBar(child: AppBar(
          leading: IconButton(
              tooltip: l10n.tr('back'),
              icon: const Icon(AppIcons.arrow_back),
              onPressed: () => pane ? closeSettings(context) : Navigator.of(context).pop()),
          title: Text(l10n.settingsLabel),
        )),
        body: Column(children: [
          // Поле — над списком, а не строкой в нём: найденное прокручивается,
          // запрос виден всегда.
          ReadableWidth(
            maxWidth: 720,
            child: _SearchField(pane: pane),
          ),
          Expanded(
            child: query.trim().isEmpty
                ? _list(_sections(context, ref, open))
                : _list(settingsSearchResults(context, ref, query, open: open), found: true),
          ),
        ]),
      ),
    );
  }

  List<Widget> _sections(BuildContext context, WidgetRef ref, void Function(String) open) {
    final l10n = AppLocalizations.of(context);
    final accounts = ref.watch(accountsProvider);
    final on = ref.watch(settingsProvider.select((s) => s.notificationsEnabled));
    final theme = ref.watch(settingsProvider.select((s) => s.themeChoice));
    final locked = ref.watch(pinLockProvider).isPinSet || ref.watch(managedPolicyProvider.select((p) => p.requireAppLock));
    final frozen = ForegroundSyncController.frozenRecently(ref.read(sharedPrefsProvider));
    bool sel(String location) => pane && settingsSectionSelected(location, selected);

    String boxRoute(String id) => '/settings/account/${Uri.encodeComponent(id)}';
    final shown = accounts.length <= _shownBoxes
        ? accounts
        : [
            ...accounts.where((a) => a.isPrimary),
            ...accounts.where((a) => !a.isPrimary),
          ].take(_shownBoxes).toList();
    final boxOpen = settingsBoxOf(selected);

    Widget section(SettingsSection s, {String? value, String? note}) => SettingsItem(
          key: ValueKey('settings_${s.name}'),
          icon: s.icon,
          title: l10n.tr(s.titleKey),
          subtitle: note,
          subtitleOneLine: note != null,
          value: value,
          selected: sel(s.route),
          onTap: () => open(s.route),
        );

    return [
      // ── Управляется организацией (MDM, 1.10.5) — только если задано.
      const ManagedPolicySection(),
      // ── Почтовые ящики: всё об одном ящике — на его экране; добавить,
      // основной, порядок и группы — «Управление».
      SettingsSectionTitle(
        l10n.tr('mailboxesTitle'),
        trailing: accounts.isEmpty
            ? null
            : TextButton(
                key: const ValueKey('settings_manage_mailboxes'),
                onPressed: () => open('/settings/accounts'),
                child: Text(l10n.tr('boxesManage')),
              ),
      ),
      SettingsGroup(children: [
        for (final a in shown)
          BoxItem(
            key: ValueKey('settings_box_${a.id}'),
            account: a,
            primaryMark: true,
            selected: sel(boxRoute(a.id)),
            onTap: () => open(boxRoute(a.id)),
          ),
        if (accounts.length > shown.length)
          SettingsItem(
            key: const ValueKey('settings_all_mailboxes'),
            icon: AppIcons.manage_accounts,
            title: l10n.tr('boxesAll').replaceAll('{n}', '${accounts.length}'),
            // Справа открыт ящик, которого нет среди двух, — он здесь.
            selected: sel('/settings/accounts') || (pane && boxOpen != null && !shown.any((a) => a.id == boxOpen)),
            onTap: () => open('/settings/accounts'),
          ),
        if (accounts.isEmpty)
          SettingsItem(
            key: const ValueKey('settings_add_mailbox'),
            icon: AppIcons.add,
            title: l10n.tr('addAccount'),
            onTap: () => context.push('/login?mode=add'),
          ),
        // Сборка без Exchange (1.8.5): добавленные ящики Exchange скрыты.
        if (hiddenExchangeAccounts > 0)
          SettingsItem(
            icon: AppIcons.info,
            title: l10n.tr('exchangeHiddenTitle').replaceAll('{n}', '$hiddenExchangeAccounts'),
            subtitle: l10n.tr('exchangeHiddenDesc'),
            onTap: null,
          ),
        // Правила организации (MDM allowed_domains, план 08.11.2026 п. 1):
        // ящики чужих доменов скрыты, данные остаются.
        if (hiddenByPolicyAccounts.isNotEmpty)
          SettingsItem(
            icon: AppIcons.info,
            title: l10n.tr('policyHiddenTitle').replaceAll('{n}', '${hiddenByPolicyAccounts.length}'),
            subtitle: l10n.tr('policyHiddenDesc').replaceAll('{list}', hiddenByPolicyAccounts.join(', ')),
            onTap: null,
          ),
      ]),

      SettingsSectionTitle(l10n.tr('sectionMail')),
      SettingsGroup(children: [
        section(SettingsSection.list),
        section(SettingsSection.compose),
        section(SettingsSection.notify, value: l10n.tr(on ? 'valueOn' : 'valueOff')),
        // Система замораживает приложение — подсказка прямо в строке.
        section(SettingsSection.sync, note: frozen ? '⚠ ${l10n.tr('bgFrozenTitle')}' : null),
      ]),

      SettingsSectionTitle(l10n.tr('sectionApp')),
      SettingsGroup(children: [
        section(SettingsSection.look, value: pane ? null : themeChoiceLabel(theme, l10n)),
        section(SettingsSection.panels),
        section(SettingsSection.access),
        section(SettingsSection.security, value: l10n.tr(locked ? 'valueOn' : 'valueOff')),
        section(SettingsSection.data),
        section(SettingsSection.help),
      ]),
    ];
  }

  Widget _list(List<Widget> children, {bool found = false}) {
    const padding = EdgeInsets.fromLTRB(Space.m, 0, Space.m, Space.xl);
    if (pane) {
      return SettingsNavList(
          child: found
              ? ListView(padding: padding, children: children)
              : _PaneList(padding: padding, children: children));
    }
    // На широком экране форма настроек в одну колонку во всю ширину читается
    // плохо — ограничиваем (для форм комфортнее уже, чем для текста письма).
    return ReadableWidth(
        maxWidth: 720,
        child: ListView(
          key: PageStorageKey(found ? 'settings_found' : 'settings_list'),
          padding: padding,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          children: children,
        ));
  }
}

/// Поле поиска по настройкам. Запрос — [settingsQueryProvider]: в две колонки
/// поле у каждой страницы своё, а запрос общий.
class _SearchField extends ConsumerStatefulWidget {
  const _SearchField({required this.pane});

  final bool pane;

  @override
  ConsumerState<_SearchField> createState() => _SearchFieldState();
}

class _SearchFieldState extends ConsumerState<_SearchField> {
  late final _text = TextEditingController(text: ref.read(settingsQueryProvider));
  final _focus = FocusNode(debugLabel: 'settings_search');

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_key);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_key);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// Ctrl+K (⌘K) на любой странице настроек — курсор в поиск той, что сверху.
  /// Не через Shortcuts: в фокусе бывает правая колонка или вовсе ничего.
  bool _key(KeyEvent e) {
    final keys = HardwareKeyboard.instance;
    if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.keyK) return false;
    if (!keys.isControlPressed && !keys.isMetaPressed) return false;
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    _focus.requestFocus();
    return true;
  }

  void _set(String q) => ref.read(settingsQueryProvider.notifier).state = q;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    ref.listen(settingsQueryProvider, (_, q) {
      if (_text.text != q) _text.text = q;
    });
    final query = ref.watch(settingsQueryProvider);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
      child: CallbackShortcuts(
        bindings: {
          if (query.isNotEmpty) const SingleActivator(LogicalKeyboardKey.escape): () => _set(''),
        },
        child: TextField(
          key: const ValueKey('settings_search_field'),
          controller: _text,
          focusNode: _focus,
          textInputAction: TextInputAction.search,
          onChanged: _set,
          decoration: searchDecoration(
            context,
            hint: l10n.tr('settingsSearchField'),
            onClear: query.isEmpty ? null : () => _set(''),
          ),
        ),
      ),
    );
  }
}

/// Список слева: место прокрутки общее для всех страниц настроек — выбор
/// раздела внизу списка не возвращает список к началу.
class _PaneList extends StatefulWidget {
  final EdgeInsets padding;
  final List<Widget> children;
  const _PaneList({required this.padding, required this.children});

  @override
  State<_PaneList> createState() => _PaneListState();
}

class _PaneListState extends State<_PaneList> {
  static double _offset = 0;
  late final ScrollController _c = ScrollController(initialScrollOffset: _offset);

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_c.hasClients) _offset = _c.offset;
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListView(controller: _c, padding: widget.padding, children: widget.children);
}

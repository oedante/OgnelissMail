// lib/features/mail/widgets/mail_drawer.dart
// Боковое меню:
// - Аватарки аккаунтов сверху (переключение)
// - Режим All Accounts (все в одной ленте)
// - Избранное: быстрые разделы (Все письма, Непрочитанные, С флагом, VIP,
//   Вложения — видимость настраивается) и избранные папки
// - Дерево папок: сворачиваемые ветки, у родителя — сумма непрочитанных
//   с подпапками
// - Добавить аккаунт
// - Контекстное меню на папках (очистить, переименовать)

import '../screens/outbox_screen.dart' show kOutboxFolderId, openOutboxFolder, outboxCountProvider, outboxItemsProvider;
import '../../../widgets/ui/section_band.dart';
import '../../../services/accounts/account_labels.dart';
import '../../../widgets/navigation/app_bottom_bar.dart' show AppBottomBar;
import '../../../core/utils/text_safe.dart';
import 'dart:async';
import 'dart:math' show max, min;
import '../../../core/theme/app_icons.dart';

import 'package:material_ui/material_ui.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/common/ui_zoom.dart';
import '../../../widgets/common/account_avatar.dart' show distinctAccountInitials;
import '../../../widgets/common/hero_email_transition.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:badges/badges.dart' as badges;
import 'package:drift/drift.dart' hide Column;

import '../../../core/theme/app_theme.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/utils/folder_subtree.dart';
import '../../../l10n/app_localizations.dart';
import '../../settings/providers/feature_flags_provider.dart';
import '../../../data/database/app_database.dart';
import '../../../services/mail/engine/mail_engine_service.dart';
import '../../../services/mail/transport_capabilities.dart';
import '../../../services/mail/folder_actions_service.dart';
import '../../../data/models/account_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../services/sync/sync_service.dart';
import '../../../data/models/folder_model.dart';
import '../providers/mail_providers.dart';
import '../../../core/utils/folder_icons.dart';
import '../providers/startup_folder.dart';
import '../providers/drawer_prefs.dart';
import '../providers/smart_folders.dart';
import '../screens/smart_folders_screen.dart' show openSmartFolderEditor, openSmartFoldersScreen;
import '../folder_order.dart';
import '../../settings/providers/account_groups_provider.dart';
import '../../../features/settings/providers/settings_provider.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/ui/help_hint.dart' show HelpButton;
import '../../../data/models/email_model.dart';
import '../../../services/mail/email_actions_service.dart' show emailActionsProvider;
import '../../../widgets/common/undo_manager.dart';
import 'mail_drag.dart';
import '../../../services/archive/archive_db.dart' show ArchiveFolder, ArchiveAccountInfo;
import '../../../services/archive/archive_runner.dart' show archiveRunnerProvider;
import '../../../services/archive/archive_vault.dart' show archiveVaultProvider;
import '../../archive/archive_providers.dart';
import '../../archive/archive_sheets.dart' show ensureArchiveReady, showArchiveUnlockSheet;
import '../../../services/archive/archive_settings.dart' show archiveSettingsProvider;
import '../../../core/theme/ogneliss_look.dart';
import '../../settings/screens/folder_sync_settings_screen.dart' show folderNotifyOffProvider;
import '../../../services/notifications/account_notify_mode.dart' show FolderNotify;
import '../../../widgets/common/peek_card.dart';
import '../../../widgets/ui/action_sheet.dart' show showChoiceSheet;
import '../../../widgets/common/inline_notice.dart' show showActionError, showInlineError, showInlineNotice;
import '../../../widgets/common/adaptive_layout.dart' show AdaptiveLayout;
import '../../../widgets/common/tile_grid.dart';
import '../../../widgets/navigation/section_nav.dart';
import '../../../core/utils/reorder_index.dart';
import '../providers/folder_names.dart';
import '../../../widgets/common/quick_long_press.dart' show DoubleClick, SecondaryTap, secondaryAsHold;
import '../../../core/errors/error_text.dart';
import '../../../widgets/common/account_avatar.dart' show AccountAvatar;
import '../../../widgets/ui/app_menu_button.dart' show AppMenuButton;
import '../../../widgets/ui/motion_widgets.dart';
import '../../../widgets/ui/app_dialog.dart';
import '../../../widgets/ui/live_rows.dart';

class MailDrawer extends ConsumerWidget {
  /// Панель на широком окне (1.6.28): стоит слева от ленты постоянно, а не
  /// выезжает; выбор папки её не закрывает.
  final bool docked;

  /// Ширина выдвижного меню на планшете и компьютере — как у закреплённой
  /// панели (2.5.4): значок закрепления остаётся на своём месте. null —
  /// обычная ширина меню (телефон).
  final double? width;

  const MailDrawer({super.key, this.docked = false, this.width});

  /// Меню на телефоне: до 304 и не шире 86 % экрана — как было до 2.9.0. С 360
  /// (дизайн-система, «Меню») закрывало три четверти экрана: «широкая боковая
  /// панель» (владелец 27.12.2026).
  static double phoneWidth(double screen) => min(304, screen * 0.86);

  /// Папкам — не меньше стольких строк, пока умным папкам и «Избранному»
  /// есть куда сжаться (26.12.2026: при нескольких ящиках папок не было
  /// видно совсем).
  static const _minFolderRows = 4;
  static double _folderRow(BuildContext context) => UiZoom.tap(context);

  /// Закрыть выдвижное меню после выбора (у постоянной панели — ничего).
  void _close(BuildContext context) {
    if (docked) return;
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final accounts = ref.watch(accountsProvider);
    final activeAccount = ref.watch(activeAccountProvider);
    final foldersAsync = ref.watch(foldersProvider);
    final isAllAccounts = ref.watch(allAccountsModeProvider);
    final groups = ref.watch(accountGroupsProvider);
    final activeGroupId = ref.watch(activeGroupIdProvider);
    final collapsedSections = ref.watch(drawerCollapsedSectionsProvider);
    final foldersCollapsed = collapsedSections.contains(DrawerSectionsNotifier.folders);
    // Разделы, убранные пользователем (2.7.17): вернуть — в настройках
    // («Текст и экран → Разделы бокового меню»).
    final hiddenSections = ref.watch(hiddenDrawerSectionsProvider);
    final foldersShown = !hiddenSections.contains(DrawerSection.folders);
    final favoritesShown = !hiddenSections.contains(DrawerSection.favorites);
    void hide(DrawerSection s) => unawaited(ref.read(hiddenDrawerSectionsProvider.notifier).setVisible(s, false));
    // Вход в настройки — всегда (2.7.17): плитка «Избранного» и шестерёнка
    // ряда ящиков могут быть скрыты (избранное убрано, плитка выключена,
    // ящик один) — тогда строка «Настройки» внизу меню.
    final settingsElsewhere = accounts.length > 1 ||
        (favoritesShown && !ref.watch(hiddenQuickItemsProvider).contains(DrawerQuickItem.settings));

    // ── Избранное: полоса и плитки ──
    final favorites = favoritesShown
        ? _buildFavorites(context, ref, l10n, accounts.length, groups, activeGroupId, isAllAccounts)
        : const <TileItem>[];
    final favoriteTiles = [if (favorites.isNotEmpty) TileGrid(items: favorites)];
    final favoritesBand = _DrawerBand(
      shadowUp: true,
      title: l10n.tr('favorites'),
      onHide: () => hide(DrawerSection.favorites),
      trailing: IconButton(
        tooltip: l10n.tr('favoritesEdit'),
        icon: Icon(AppIcons.tune, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
        onPressed: () => _showFavoritesEditor(context),
      ),
    );

    // Компьютер и планшет (2.2.1): боковой полосы разделов нет — «Написать»
    // и разделы стоят здесь, над папками.
    final wide = !AppBottomBar.inUse(context);
    // Планшет и компьютер (1.6.40): значок закрепления — меню постоянной
    // панелью слева или выдвижным. На телефоне не нужен.
    final pin = AppBottomBar.inUse(context)
        ? null
        : IconButton(
            tooltip: l10n.tr(docked ? 'drawerUnpin' : 'drawerPin'),
            icon: Icon(AppIcons.push_pin,
                size: 20,
                fill: docked ? 1 : 0,
                color: docked ? theme.colorScheme.primary : theme.colorScheme.onSurface.withValues(alpha: 0.6)),
            onPressed: () {
              unawaited(ref.read(drawerPinnedProvider.notifier).set(!docked));
              if (!docked) Navigator.of(context).pop();
            },
          );
    // «Избранное» — внизу везде (2.6.4, решение владельца 17.11.2026: «папки
    // и значок закрепления поменять местами с избранным»). Полоса «Папки» со
    // значком закрепления — сразу под разделами, на одном месте у
    // закреплённой и выдвижной панели при любой высоте «Избранного»
    // (замечание 14.11.2026: «перескакивает символ закрепления»); дерево
    // папок — главное на компьютере — наверху, «Избранное» — внизу, как на
    // телефоне.
    // Разделы вверху — не выше половины панели, дальше прокрутка: на низком
    // окне папкам остаётся место.
    Widget top(double maxHeight) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxHeight),
          child: SingleChildScrollView(
            child: SectionNav(onNavigate: docked ? null : () => Navigator.of(context).pop()),
          ),
        );
    // Середина меню: папки (null — раздел убран или свёрнут) и «Избранное».
    _DrawerMiddle middle(BuildContext context, WidgetRef ref) {
      final showFolders = foldersShown && !foldersCollapsed;
      return _DrawerMiddle(
        folders: showFolders
            ? [
                ..._buildFolderSection(context, ref, l10n, theme, foldersAsync),
                // Архив Ogneliss — разделом под папками ящика (1.7.3).
                ..._buildArchiveSection(context, ref, l10n, theme),
              ]
            : null,
        favoritesBand: favoritesShown ? favoritesBand : null,
        favorites: favoriteTiles,
      );
    }

    // В ленте письма нескольких ящиков — папки каждого своей веткой (отзыв с
    // форума 28.12.2026: «при включённом виде всех ящиков отображаются папки
    // только одной почты»).
    final many = _treeAccounts(ref);
    final withFolders = [for (final a in many) if (TransportCapabilities.forAccount(a).serverFolders) a];
    // «Новая папка» — в полосе «Папки»: в строке «Входящих» кнопка съедала
    // название на узкой панели и при крупном шрифте.
    final newFolder = withFolders.isNotEmpty &&
            (many.length > 1 || (foldersAsync.value ?? const <FolderModel>[]).isNotEmpty)
        ? IconButton(
            tooltip: l10n.tr('newFolder'),
            icon: Icon(AppIcons.create_new_folder, size: 20, color: theme.colorScheme.primary),
            onPressed: () => unawaited(_newFolder(context, ref, l10n, withFolders)),
          )
        : null;
    final content = LayoutBuilder(builder: (context, box) {
      // Низкое окно (телефон боком): части меню не помещаются друг над
      // другом — всё одной прокруткой, иначе папок не видно, а ряд ящиков
      // уходил за край.
      final low = box.maxHeight < 560;
      // Ящики — ВНИЗУ, под большим пальцем (как частые кнопки в Ogneliss
      // Dialer): раньше ряд аватарок был в самом верху меню, и до него
      // приходилось тянуться через весь экран (09.10.2026).
      // Один ящик — панель ящиков не нужна (10.10.2026): выбирать не из
      // чего, а настройки доступны через «Ещё».
      // Планшет — наоборот, сверху (отзыв с форума 28.12.2026: «переключаться
      // внизу на планшете очень неудобно»): его держат двумя руками за края.
      // Планшет и компьютер — в выбранном порядке («Порядок блоков»).
      final desktop = AppBottomBar.desktopPlatform;
      final order = wide && (desktop || AdaptiveLayout.isTablet(context))
          ? ref.watch(drawerOrderProvider(desktop))
          : const [DrawerBlock.sections, DrawerBlock.folders, DrawerBlock.favorites, DrawerBlock.boxes];
      void openBox(String id) {
        HapticFeedback.selectionClick();
        // Выбрали конкретный ящик — выходим из группы: иначе действовали бы
        // два правила отбора сразу.
        ref.read(smartFolderSelectionProvider.notifier).close();
        ref.read(activeGroupIdProvider.notifier).state = null;
        ref.read(allAccountsModeProvider.notifier).state = false;
        ref.read(settingsProvider.notifier).setActiveAccountId(id);
        _close(context);
      }

      // Сколько портретов не видно целиком: место ряда — без шестерёнки и
      // самой кнопки «+N».
      int hiddenBoxes(double width) {
        final tap = UiZoom.tap(context);
        final slot = tap + Space.s;
        final row = width - Space.l - Space.s - tap;
        if (accounts.length * slot <= row + Space.s) return 0;
        return accounts.length - ((row - tap) / slot).floor().clamp(1, accounts.length);
      }

      final mailboxes = <Widget>[
            if (accounts.length > 1) ...[
              _DrawerBand(shadowUp: order.last == DrawerBlock.boxes, title: l10n.tr('accounts')),
              // ── Имя + email ──
              if (activeAccount != null && !isAllAccounts)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Название ящика (2.6.1), если задано, — вместо имени.
                      Text(ref.watch(accountLabelsProvider)[activeAccount.id] ?? activeAccount.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500)),
                      Text(activeAccount.email,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                    ],
                  ),
                ),

              if (isAllAccounts)
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                  child: Text(
                    l10n.tr('allAccounts'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600, color: AppColors.accent(context)),
                  ),
                ),

              // ── Аватарки аккаунтов ──
              // Все ящики — рядом, прокрутка вбок (1.8.12, замечание
              // 31.10.2026: при пяти и больше ящиках ряд из четырёх портретов,
              // «…» и шестерёнки выходил за край панели). Шестерёнка — на месте.
              Padding(
                padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.s, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        // Место сверху и справа — числу непрочитанных над портретом.
                        padding: const EdgeInsets.fromLTRB(0, Space.m, Space.s, Space.s),
                        child: Row(children: [
                    for (final initials in [distinctAccountInitials(accounts)])
                    ...accounts.map((account) {
                      final isActive = account.id == activeAccount?.id && !isAllAccounts;
                      // Непрочитанные этого ящика (1.7.3, замечание владельца
                      // 25.10.2026): на значке «Почта» — сумма по всем ящикам,
                      // а здесь видно, где сколько.
                      final unread = ref.watch(unifiedUnreadByKeyProvider(account.id)).value ?? 0;
                      return Padding(
                        // Шире, чем раньше: число непрочитанных выступает за
                        // портрет справа.
                        padding: const EdgeInsetsDirectional.only(end: Space.s),
                        // Имя и адрес — подсказкой у мыши: без открытого ящика
                        // видны одинаковые серые буквы.
                        child: Tooltip(
                          triggerMode: TooltipTriggerMode.manual,
                          message: '${ref.watch(accountLabelsProvider)[account.id] ?? account.displayName}\n${account.email}',
                          excludeFromSemantics: true,
                          child: InkResponse(
                          radius: 26,
                          onTap: () => openBox(account.id),
                          // Долгое нажатие — настройки этого ящика (раньше ничего);
                          // правая кнопка мыши — то же (14.11.2026).
                          onLongPress: () {
                            HapticFeedback.mediumImpact();
                            _close(context);
                            context.push('/settings/account/${Uri.encodeComponent(account.id)}');
                          },
                          onSecondaryTapUp: secondaryAsHold(() {
                            _close(context);
                            context.push('/settings/account/${Uri.encodeComponent(account.id)}');
                          }),
                          // Активный ящик — цветной в тонком кольце ЦВЕТА ЯЩИКА,
                          // остальные — в оттенках серого. Раньше кольцо было
                          // акцентным цветом темы (в монохромной теме — чёрным) и
                          // толще; при одном ящике выглядело тяжёлой чёрной рамкой.
                          // В «Хабе аккаунтов» цветные все.
                          child: _withUnread(
                            context,
                            unread,
                            name: ref.watch(accountLabelsProvider)[account.id] ?? account.email,
                            selected: isActive,
                            Container(
                              // Клетка 48 точек экрана: удобно пальцу (было 44).
                              margin: EdgeInsets.all(2 + (UiZoom.tap(context) - 48) / 2),
                              padding: const EdgeInsets.all(1),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: isActive
                                      ? Color(account.colorValue).withValues(alpha: 0.85)
                                      : Colors.transparent,
                                  width: 1,
                                ),
                              ),
                              child: (isActive || isAllAccounts)
                                  ? _drawerAvatar(account, initials[account.id])
                                  : Opacity(
                                      opacity: 0.75,
                                      child: ColorFiltered(colorFilter: _greyscale, child: _drawerAvatar(account, initials[account.id])),
                                    ),
                            ),
                          ),
                          ),
                        ),
                      );
                    }),

                        ]),
                      ),
                    ),
                    // Не поместились — «+4»: все ящики списком с адресами
                    // (раньше о них напоминал только край портрета).
                    if (hiddenBoxes(box.maxWidth) case final n when n > 0)
                      AppMenuButton<String>(
                        key: const ValueKey('drawer_all_boxes'),
                        tooltip: l10n.tr('allAccounts'),
                        initialValue: isAllAccounts ? null : activeAccount?.id,
                        icon: Text('+$n', style: theme.textTheme.labelLarge?.copyWith(color: theme.colorScheme.primary)),
                        itemBuilder: (_) => [
                          for (final a in accounts)
                            AppMenuEntry(
                              value: a.id,
                              label: ref.read(accountLabelsProvider)[a.id] ?? a.displayName,
                              subtitle: a.email,
                              leading: AccountAvatar(account: a),
                            ),
                        ],
                        onSelected: openBox,
                      ),
                    IconButton(tooltip: l10n.tr('settings'), icon: const Icon(AppIcons.settings), onPressed: () {
                      _close(context);
                      context.push('/settings');
                    }),
                  ],
                ),
              ),
            ],
      ];
      // Разделы меню — «Папки», «Избранное», «Аккаунты» — с полосой-
      // заголовком на более тёмной подложке: раньше всё сливалось в
      // один список (замечание 09.10.2026).
      final foldersBand = foldersShown
          ? _DrawerBand(
              title: l10n.tr('folders'),
              // Раздел сворачивается (29.11.2026, просьба владельца: свернуть
              // папки и пользоваться только умными папками).
              collapsed: foldersCollapsed,
              onToggle: () => unawaited(ref.read(drawerCollapsedSectionsProvider.notifier).toggle(DrawerSectionsNotifier.folders)),
              onHide: () => hide(DrawerSection.folders),
              trailing: newFolder == null
                  ? pin
                  : Row(mainAxisSize: MainAxisSize.min, children: [newFolder, ?pin]),
            )
          // «Папки» убраны — значок закрепления остаётся на своём месте.
          : pin == null
              ? null
              : Align(alignment: AlignmentDirectional.centerEnd, heightFactor: 1, child: pin);
      // Ящики и разделы — своей высоты; между ними папки и «Избранное».
      List<Widget> solid(DrawerBlock b) => switch (b) {
            DrawerBlock.boxes => mailboxes,
            DrawerBlock.sections when wide => [
                low ? SectionNav(onNavigate: docked ? null : () => Navigator.of(context).pop()) : top(box.maxHeight * 0.55),
              ],
            _ => const [],
          };
      bool flexible(DrawerBlock b) => b == DrawerBlock.folders || b == DrawerBlock.favorites;
      final from = order.indexWhere(flexible), to = order.lastIndexWhere(flexible) + 1;
      final parts = <Widget>[
            for (final b in order.take(from)) ...solid(b),
            // Папки и «Избранное» делят место между остальными частями:
            // папкам — не меньше четырёх строк, «Избранному» — своей высоты,
            // дальше прокрутка ([_MiddleLayout]). Папки свёрнуты —
            // «Избранному» всё место. Места совсем мало — всё в одной
            // прокрутке.
            if (low)
              ...middle(context, ref).flat(order.sublist(from, to), foldersBand, solid)
            else
              Expanded(child: LayoutBuilder(builder: (context, mid) {
                final m = middle(context, ref);
                final inner = order.sublist(from, to);
                final between = [for (final b in inner) ...solid(b)];
                // Сколько займёт часть, поставленная между папками и
                // «Избранным»: ящики — полоса, имя с адресом и портреты.
                final extra = [
                  for (final b in inner)
                    if (solid(b).isNotEmpty) b == DrawerBlock.boxes ? 176.0 : box.maxHeight * 0.3,
                ].fold(0.0, (a, b) => a + b);
                if (mid.maxHeight < m.needed(context) + extra + (foldersBand == null ? 0 : 52)) {
                  return ListView(padding: EdgeInsets.zero, children: m.flat(inner, foldersBand, solid));
                }
                Widget list(List<Widget> items, {bool shrink = true}) =>
                    ListView(shrinkWrap: shrink, padding: EdgeInsets.zero, children: items);
                // Свернули «Папки» — «Избранное» занимает их место: новая
                // раскладка проявляется целиком.
                return FadeOnChange(value: foldersCollapsed, child: CustomMultiChildLayout(
                  delegate: _MiddleLayout(MailDrawer._folderRow(context), [
                    for (final b in inner)
                      ...switch (b) {
                        DrawerBlock.folders => const [_Mid.folderBand, _Mid.folders],
                        DrawerBlock.favorites => const [_Mid.favBand, _Mid.fav],
                        _ => const [_Mid.between],
                      },
                  ]),
                  // Порядок детей — порядок обхода клавишей Tab и чтения вслух.
                  children: [
                    for (final b in inner)
                      ...switch (b) {
                        DrawerBlock.folders => [
                            if (foldersBand != null) LayoutId(id: _Mid.folderBand, child: foldersBand),
                            if (m.folders != null)
                              LayoutId(id: _Mid.folders, child: list(m.folders!, shrink: false)),
                          ],
                        DrawerBlock.favorites => [
                            if (favoritesShown) LayoutId(id: _Mid.favBand, child: favoritesBand),
                            if (favoriteTiles.isNotEmpty) LayoutId(id: _Mid.fav, child: list(favoriteTiles)),
                          ],
                        _ => const <Widget>[],
                      },
                    if (between.isNotEmpty)
                      LayoutId(
                        id: _Mid.between,
                        child: Column(
                            mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: between),
                      ),
                  ],
                ));
              })),
            for (final b in order.skip(to)) ...solid(b),
            if (!settingsElsewhere) ...[
              Divider(height: 1, thickness: 1, color: theme.colorScheme.outlineVariant),
              ListTile(
                key: const ValueKey('drawer_settings_row'),
                leading: const Icon(AppIcons.settings),
                title: Text(l10n.tr('settings')),
                onTap: () {
                  _close(context);
                  context.push('/settings');
                },
              ),
            ],
            // Тема на закреплённой панели (планшет, компьютер) — в меню «⋮»
            // ленты: нужна редко, а место у панели — папкам (оценка
            // интерфейса 12.11.2026).
            // «Добавить аккаунт» убран из меню: он есть в настройках
            // («Аккаунты»), а здесь занимал строку внизу (замечание 06.10.2026).
          ];
      return SafeArea(
        child: low
            ? ListView(padding: EdgeInsets.zero, children: parts)
            : Column(crossAxisAlignment: CrossAxisAlignment.start, children: parts),
      );
    });
    if (docked) {
      return Material(
          color: theme.scaffoldBackgroundColor,
          child: content);
    }
    return Drawer(width: width, child: content);
  }

  // ════════════════════════ ИЗБРАННОЕ ════════════════════════

  /// Плитки «Избранного»: группы ящиков, почта, умные папки, избранные папки
  /// активного ящика и разделы приложения (видимость, размер и порядок —
  /// в «Настроить избранное»). Одной сеткой (27.12.2026, предложение
  /// владельца: «объединить умные папки и избранное, чтобы не делить их»;
  /// ряд значков разделов под плитками — убран: у него не было размера).
  List<TileItem> _buildFavorites(BuildContext context, WidgetRef ref, AppLocalizations l10n,
      int accountCount, List<AccountGroup> groups, String? activeGroupId, bool isAllAccounts) {
    ref.watch(assignmentsHiddenForNewUserProvider); // первое поручение откроет раздел
    final hidden = ref.watch(hiddenQuickItemsProvider);
    final activeAccount = ref.watch(activeAccountProvider);
    final unified = ref.watch(unifiedModeProvider);
    final folderId = ref.watch(selectedFolderIdProvider);
    final filter = ref.watch(mailFilterProvider);
    // Открыта умная папка — «Вся почта» и отборы не выделены.
    final inUnifiedView = unified && folderId == null && ref.watch(selectedSmartFolderProvider) == null;
    void closeSmart() => ref.read(smartFolderSelectionProvider.notifier).close();
    // Плитки в стиле «Пуска» Windows 10 (1.10.3, просьба владельца
    // 02.11.2026): каждый пункт — значок с подписью или только значок
    // (настройка избранного). Ключ пункта — для этого выбора.
    final iconOnly = ref.watch(favoriteIconOnlyProvider);
    final tiles = <TileItem>[];
    TileItem fav(String id,
            {required IconData icon,
            required String label,
            int? count,
            Color? countColor,
            bool isSelected = false,
            VoidCallback? onTap,
            bool muted = false,
            void Function(Rect? anchor)? onLongPressAt}) =>
        TileItem(
          id: id,
          icon: icon,
          label: label,
          count: count,
          countColor: countColor,
          selected: isSelected,
          onTap: onTap,
          muted: muted,
          onLongPressAt: onLongPressAt,
          iconOnly: iconOnly.contains(id),
        );

    // Группы аккаунтов: между «одним ящиком» и «всеми сразу».
    // Показываем только если группы созданы — иначе лишний раздел.
    for (final g in groups) {
      tiles.add(fav(FavoriteIconOnlyNotifier.groupKey(g.id),
        icon: AppIcons.folder_shared,
        label: g.name,
        isSelected: activeGroupId == g.id,
        onTap: () {
          // Группа задаёт область для ВСЕХ модулей сразу — почты,
          // календаря, контактов, задач, сводки. Режимы «один/все»
          // при этом сбрасываем, чтобы не было двух правил разом.
          closeSmart();
          ref.read(activeGroupIdProvider.notifier).state = g.id;
          ref.read(allAccountsModeProvider.notifier).state = false;
          ref.read(unifiedModeProvider.notifier).state = true;
          ref.read(selectedFolderIdProvider.notifier).state = null;
          ref.read(mailFilterProvider.notifier).state = MailFilter.none;
          _close(context);
        },
      ));
    }

    // Все аккаунты (сводная лента) — с общим числом непрочитанных: это то же
    // число, что на значке вкладки «Почта».
    if (accountCount > 1 && !hidden.contains(DrawerQuickItem.allAccounts)) {
      tiles.add(fav(DrawerQuickItem.allAccounts.name,
        icon: AppIcons.all_inbox,
        label: l10n.tr('allAccounts'),
        count: ref.watch(totalUnreadCountProvider),
        isSelected: isAllAccounts && inUnifiedView && filter == MailFilter.none,
        onTap: () {
          // Выход из группы: «все аккаунты» шире любой группы.
          closeSmart();
          ref.read(activeGroupIdProvider.notifier).state = null;
          ref.read(allAccountsModeProvider.notifier).state = true;
          ref.read(unifiedModeProvider.notifier).state = true;
          ref.read(selectedFolderIdProvider.notifier).state = null;
          ref.read(mailFilterProvider.notifier).state = MailFilter.none;
          _close(context);
        },
      ));
    }

    // Вся почта одного ящика — с её непрочитанными.
    if (!hidden.contains(DrawerQuickItem.allMail)) {
      tiles.add(fav(DrawerQuickItem.allMail.name,
        icon: AppIcons.mail,
        // Рядом с «Все ящики» видно, что это — один ящик (01.01.2027).
        label: accountCount > 1 ? l10n.tr('allMailOfBox') : l10n.allMail,
        count: activeAccount == null
            ? null
            : ref.watch(unifiedUnreadByKeyProvider(activeAccount.id)).value,
        isSelected: !isAllAccounts && inUnifiedView && filter == MailFilter.none,
        onTap: () {
          unawaited(ref.read(startupFolderProvider.notifier).rememberSelection(
              accountId: ref.read(activeAccountProvider)?.id));
          closeSmart();
          ref.read(activeGroupIdProvider.notifier).state = null;
          ref.read(allAccountsModeProvider.notifier).state = false;
          ref.read(unifiedModeProvider.notifier).state = true;
          ref.read(selectedFolderIdProvider.notifier).state = null;
          ref.read(mailFilterProvider.notifier).state = MailFilter.none;
          _close(context);
        },
      ));
    }

    // Отборы (непрочитанные, с флажком, VIP, свои условия…) — включённые
    // умные папки: число непрочитанных, удержание — изменить, скрыть. Папки с
    // выбранными ящиками — только когда открыт один из них (29.11.2026: у
    // рабочего и личного ящика свои умные папки).
    final smartOpen = ref.watch(selectedSmartFolderProvider);
    final view = smartViewAccounts(ref.watch);
    for (final f in ref.watch(smartFoldersProvider)) {
      if (!f.enabled || !f.visibleIn(view)) continue;
      tiles.add(fav(FavoriteIconOnlyNotifier.smartKey(f.id),
        icon: smartFolderIcon(f),
        label: f.title(l10n.tr),
        count: switch (ref.watch(smartFolderUnreadProvider(f.id)).value) { final n? when n > 0 => n, _ => null },
        isSelected: smartOpen == f.id,
        onTap: () {
          ref.read(smartFolderSelectionProvider.notifier).open(f.id);
          _close(context);
        },
        onLongPressAt: (anchor) => _showSmartActions(context, ref, f, l10n, anchor: anchor),
      ));
    }

    // «Разобрать непрочитанные» — только из избранного, включается в его
    // настройке (решение владельца 11.10.2026).
    if (!hidden.contains(DrawerQuickItem.triage)) {
      tiles.add(fav(DrawerQuickItem.triage.name,
        icon: AppIcons.playlist_add_check,
        label: l10n.tr('triageTitle'),
        isSelected: false,
        onTap: () {
          _close(context);
          context.push('/triage');
        },
      ));
    }

    // «Мой день» — из бывшего «Ещё» (1.6.40). С 2.2.1 «Мой день», «Файловый
    // хаб» и «Настройки» — плитками и на планшете и компьютере: боковой
    // полосы разделов больше нет. «Календарь» и «Контакты» там — в шапке
    // разделов ([SectionNav]), плиткой — только на телефоне.
    final phone = AppBottomBar.inUse(context);
    // «Календарь» и «Контакты» (2.2.0): раздел можно убрать с нижней
    // панели — тогда он здесь. На планшете и компьютере — в боковой полосе.
    if (phone && !hidden.contains(DrawerQuickItem.calendar)) {
      tiles.add(fav(DrawerQuickItem.calendar.name,
        icon: AppIcons.calendar_today,
        label: l10n.calendarLabel,
        isSelected: false,
        onTap: () {
          _close(context);
          context.go('/calendar');
        },
      ));
    }
    if (phone && !hidden.contains(DrawerQuickItem.contacts)) {
      tiles.add(fav(DrawerQuickItem.contacts.name,
        icon: AppIcons.contacts,
        label: l10n.contactsLabel,
        isSelected: false,
        onTap: () {
          _close(context);
          context.go('/contacts');
        },
      ));
    }
    if (ref.watch(settingsProvider).myDay && !hidden.contains(DrawerQuickItem.myDay)) {
      tiles.add(fav(DrawerQuickItem.myDay.name,
        icon: AppIcons.myDay,
        label: l10n.tr('myDay'),
        isSelected: false,
        onTap: () {
          _close(context);
          context.go('/my-day');
        },
      ));
    }
    // «Мои аккаунты» (2.7.4; до 30.11.2026 — «Сводка ящиков»).
    if (!hidden.contains(DrawerQuickItem.board)) {
      tiles.add(fav(DrawerQuickItem.board.name,
        icon: AppIcons.dashboard,
        label: l10n.tr('boardTitle'),
        isSelected: false,
        onTap: () {
          _close(context);
          context.go('/accounts');
        },
      ));
    }

    // «Поручения» (2.2.0, решение владельца 09.11.2026: отдельный раздел меню).
    if (!hidden.contains(DrawerQuickItem.assignments)) {
      tiles.add(fav(DrawerQuickItem.assignments.name,
        icon: AppIcons.assignment_ind,
        label: l10n.tr('assignments'),
        isSelected: false,
        onTap: () {
          _close(context);
          context.push('/assignments');
        },
      ));
    }

    // «Файловый хаб» — все вложения всех писем (просили вынести в Избранное).
    final flags = ref.watch(featureFlagsProvider);
    if (flags.showFileHub && !hidden.contains(DrawerQuickItem.fileHub)) {
      tiles.add(fav(DrawerQuickItem.fileHub.name,
        icon: AppIcons.folder_copy,
        label: l10n.tr('fileHub'),
        isSelected: false,
        onTap: () {
          _close(context);
          // В главном экране: нижняя панель остаётся (2.2.0).
          context.push('/files');
        },
      ));
    }

    // «Заметки» (в нижней панели их нет) и «Задачи», если их вкладка скрыта.
    // Раньше — отдельный раздел «Разделы» между избранным и папками.
    if (flags.showNotes && !hidden.contains(DrawerQuickItem.notes)) {
      tiles.add(fav(DrawerQuickItem.notes.name,
        icon: AppIcons.sticky_note_2,
        label: l10n.tr('notes'),
        onTap: () {
          _close(context);
          context.push('/notes');
        },
      ));
    }
    if (_tasksInMenu(context, ref) && !hidden.contains(DrawerQuickItem.tasks)) {
      tiles.add(fav(DrawerQuickItem.tasks.name,
        icon: AppIcons.check_box,
        label: l10n.tasksLabel,
        onTap: () {
          _close(context);
          context.push('/tasks');
        },
      ));
    }

    // Избранные папки активного ящика.
    final folders = ref.watch(foldersProvider).value ?? const <FolderModel>[];
    final favs = folders.where((f) => f.isFavorite).toList()
      ..sort((a, b) => _localizedFolderName(a, l10n).toLowerCase()
          .compareTo(_localizedFolderName(b, l10n).toLowerCase()));
    if (favs.isNotEmpty) {
      final local = activeAccount == null
          ? const <String, int>{}
          : ref.watch(folderUnreadProvider(activeAccount.id)).value ?? const <String, int>{};
      final tree = _FolderTreeData.build(folders, local);
      for (final f in favs) {
        tiles.add(fav(FavoriteIconOnlyNotifier.folderKey(f.accountId, f.id),
          icon: f.type == FolderType.custom ? (folderIconOf(f) == AppIcons.folder ? AppIcons.folder_special : folderIconOf(f)) : folderTypeIcon(f.type),
          label: _localizedFolderName(f, l10n),
          count: _displayCount(f, tree),
          countColor: f.type == FolderType.trash ? AppColors.errorRed : null,
          isSelected: !unified && folderId == f.id,
          onTap: () => _openFolder(context, ref, f),
          muted: ref.watch(folderNotifyOffProvider).contains(FolderNotify.key(f.accountId, f.id)),
          onLongPressAt: (anchor) => _showFolderActions(context, ref, f, l10n, anchor: anchor),
        ));
      }
    }

    // «Настройки» и выбор темы — из бывшего «Ещё» (1.6.40); тему можно
    // убрать в настройке избранного.
    // Ящиков несколько — «Настройки» шестерёнкой в ряду ящиков.
    if (accountCount < 2 && !hidden.contains(DrawerQuickItem.settings)) {
      tiles.add(fav(DrawerQuickItem.settings.name,
        icon: AppIcons.settings,
        label: l10n.tr('settings'),
        isSelected: false,
        onTap: () {
          _close(context);
          context.push('/settings');
        },
      ));
    }
    // Порядок — из настройки избранного (1.10.5).
    return orderFavorites(tiles, (t) => t.id, ref.watch(favoriteOrderProvider));
  }

  /// «Задачи» в меню: на телефоне — если задачи включены (вкладки у них
  /// нет, раньше были в «Ещё»); на планшете — если их вкладка скрыта.
  static bool _tasksInMenu(BuildContext context, WidgetRef ref) {
    final on = ref.watch(featureFlagsProvider).showTasksTab;
    return AppBottomBar.inUse(context) ? on : !on;
  }

  /// Настройка избранного: какие быстрые разделы показывать и какие папки
  /// держать под рукой. Изменения применяются сразу.
  void _showFavoritesEditor(BuildContext context) {
    showAppSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _FavoritesEditor(),
    );
  }

  // ════════════════════════ УМНЫЕ ПАПКИ ════════════════════════

  /// Удержание плитки умной папки: открыть, изменить, скрыть, все папки.
  void _showSmartActions(BuildContext context, WidgetRef ref, SmartFolder f, AppLocalizations l10n, {Rect? anchor}) {
    HapticFeedback.mediumImpact();
    final theme = Theme.of(context);
    final nav = Navigator.of(context);
    unawaited(showPeekCard(
      context,
      anchor: anchor,
      onOpen: () {
        ref.read(smartFolderSelectionProvider.notifier).open(f.id);
        _close(context);
      },
      card: Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Row(children: [
          Icon(smartFolderIcon(f), color: theme.colorScheme.primary),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(f.title(l10n.tr), maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
              Text(l10n.tr('smartFolderLocal'),
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
      actions: [
        PeekAction(
          icon: AppIcons.edit,
          label: l10n.tr('edit'),
          onTap: () {
            _close(context);
            unawaited(openSmartFolderEditor(nav, initial: f, isNew: false));
          },
        ),
        PeekAction(
          icon: AppIcons.visibility_off,
          label: l10n.tr('smartFolderHide'),
          onTap: () => unawaited(ref.read(smartFoldersProvider.notifier).setEnabled(f.id, false)),
        ),
        PeekAction(
          icon: AppIcons.tune,
          label: l10n.tr('smartFolders'),
          onTap: () {
            _close(context);
            unawaited(openSmartFoldersScreen(nav));
          },
        ),
      ],
    ));
  }

  // ════════════════════════ ДЕРЕВО ПАПОК ════════════════════════

  /// Число у папки: для корзины — всего писем (как раньше), для остальных —
  /// непрочитанные вместе с подпапками.
  static int? _displayCount(FolderModel f, _FolderTreeData tree) {
    if (f.type == FolderType.trash) return f.totalCount > 0 ? f.totalCount : null;
    final n = tree.total[f.id] ?? 0;
    return n > 0 ? n : null;
  }

  /// Ящики, письма которых сейчас в ленте: группа, «Все ящики» или один.
  static List<AccountModel> _treeAccounts(WidgetRef ref) {
    final ids = smartViewAccounts(ref.watch).toSet();
    return [for (final a in ref.watch(accountsProvider)) if (ids.contains(a.id)) a];
  }

  /// Папки ящика: открытый ящик меню уже держит, у ветки другого — свой поток.
  static List<FolderModel> _foldersOf(WidgetRef ref, String accountId) =>
      (ref.read(activeAccountProvider)?.id == accountId
              ? ref.read(foldersProvider)
              : ref.read(accountFoldersProvider(accountId)))
          .value ??
      const <FolderModel>[];

  List<Widget> _buildFolderSection(BuildContext context, WidgetRef ref, AppLocalizations l10n,
      ThemeData theme, AsyncValue<List<FolderModel>> foldersAsync) {
    final many = _treeAccounts(ref);
    if (many.length < 2) {
      return _accountFolders(context, ref, l10n, theme, foldersAsync, ref.watch(activeAccountProvider));
    }
    final collapsed = ref.watch(collapsedFoldersProvider);
    return [
      for (final a in many) ...[
        _FolderTile(
          key: Key('drawer_account_${a.id}'),
          icon: AppIcons.alternate_email,
          label: ref.watch(accountLabelsProvider)[a.id] ?? a.email,
          count: switch (ref.watch(unifiedUnreadByKeyProvider(a.id)).value ?? 0) { 0 => null, final n => n },
          countIsUnread: true,
          hasChildren: true,
          expanded: !collapsed.contains(CollapsedFoldersNotifier.key(a.id, '')),
          onToggle: () => ref.read(collapsedFoldersProvider.notifier).toggle(a.id, ''),
          onTap: () => ref.read(collapsedFoldersProvider.notifier).toggle(a.id, ''),
        ),
        Unfold(
          key: ValueKey('drawer_branch_${a.id}'),
          open: !collapsed.contains(CollapsedFoldersNotifier.key(a.id, '')),
          // Папки свёрнутого ящика из базы не читаются.
          builder: (_) => Consumer(
              builder: (_, ref, _) => _branchColumn(_accountFolders(
                  context, ref, l10n, theme, ref.watch(accountFoldersProvider(a.id)), a,
                  depth: 1))),
        ),
      ],
      // Очередь отправки общая для всех ящиков — одной строкой.
      _outboxTile(context, ref, l10n, 0, selected: false),
      const SizedBox(height: Space.s),
    ];
  }

  /// «Исходящие» (21.11.2026, как в Outlook): письма к отправке — с
  /// отсчётом, отложенные и не отправленные; отправленные пропадают.
  /// Открывается в ленте, как любая папка.
  Widget _outboxTile(BuildContext context, WidgetRef ref, AppLocalizations l10n, int indent, {required bool selected}) =>
      _FolderTile(
        icon: AppIcons.outbox,
        label: l10n.tr('outbox'),
        indent: indent,
        count: ref.watch(outboxCountProvider),
        countColor: ref.watch(outboxItemsProvider).value?.any((i) => i.failed) ?? false
            ? Theme.of(context).colorScheme.error
            : null,
        onToggle: () {},
        isSelected: selected,
        onTap: () {
          openOutboxFolder(ref);
          _close(context);
        },
      );

  /// Строки ветки — одной раскрывающейся частью.
  static Widget _branchColumn(List<Widget> rows) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);

  /// Дерево папок одного ящика; [depth] = 1 — веткой под строкой ящика.
  List<Widget> _accountFolders(BuildContext context, WidgetRef ref, AppLocalizations l10n, ThemeData theme,
      AsyncValue<List<FolderModel>> foldersAsync, AccountModel? account, {int depth = 0}) {
    final grouped = depth > 0;
    return foldersAsync.when(
      loading: () => const [Padding(padding: EdgeInsets.all(Space.xl), child: LoadingCenter())],
      error: (_, _) => [Padding(padding: const EdgeInsets.all(Space.xl), child: Center(child: Text(l10n.tr('errorLoading'))))],
      data: (folders) {
        // Ящик только подключён — список папок ещё загружается (он первый
        // в очереди синхронизации): подсказка вместо пустоты.
        if (folders.isEmpty) {
          return [
            Padding(
              padding: const EdgeInsets.all(Space.xl),
              child: Column(children: [
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2)),
                const SizedBox(height: Space.m),
                Text(l10n.tr('foldersLoading'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.mutedText(context))),
              ]),
            ),
          ];
        }
        final local = account == null
            ? const <String, int>{}
            : ref.watch(folderUnreadProvider(account.id)).value ?? const <String, int>{};
        final collapsed = ref.watch(collapsedFoldersProvider);
        // 1.6.10: свой порядок папок и скрытие несинхронизируемых.
        final hide = account != null && ref.watch(hideUnsyncedFoldersProvider).contains(account.id);
        final order = ref.watch(folderOrderProvider);
        final shown = hide ? withoutUnsynced(folders) : folders;
        // Скрытые папки — строкой с их числом (отзыв пользователя
        // 26.12.2026: новые папки ящика пришли выключенными, и казалось,
        // что папки удалились).
        final hiddenCount = folders.length - shown.length;
        final tree = _FolderTreeData.build(shown, local,
            order: order, accountId: account?.id);
        final unified = ref.watch(unifiedModeProvider);
        final selectedId = unified ? null : ref.watch(selectedFolderIdProvider);

        // Своя папка «Исходящие» на сервере ящика (Exchange и часть IMAP,
        // снимок владельца 22.11.2026) — она и есть: на её месте, без второй
        // строки. У нескольких ящиков — одна общая строка под ветками.
        Widget outboxTile(int indent) => _outboxTile(context, ref, l10n, indent,
            selected: selectedId == kOutboxFolderId ||
                folders.any((x) => x.id == selectedId && x.type == FolderType.outbox));
        bool hasOutbox(Iterable<FolderModel> list) =>
            list.any((f) => f.type == FolderType.outbox || hasOutbox(tree.children[f.id] ?? const <FolderModel>[]));
        final serverOutbox = hasOutbox(tree.roots);

        Iterable<Widget> branch(FolderModel f, int depth) sync* {
          final kids = tree.children[f.id] ?? const <FolderModel>[];
          if (f.type == FolderType.outbox) {
            if (!grouped) yield outboxTile(depth);
            for (final c in kids) {
              yield* branch(c, depth + 1);
            }
            return;
          }
          final isCollapsed = collapsed.contains(CollapsedFoldersNotifier.key(f.accountId, f.id));
          final tile = _FolderTile(
            icon: folderIconOf(f),
            label: _localizedFolderName(f, l10n),
            indent: depth,
            count: _displayCount(f, tree),
            countColor: f.type == FolderType.trash ? theme.colorScheme.error : null,
            countIsUnread: f.type != FolderType.trash,
            tapKey: '${f.accountId}/${f.id}',
            isSelected: selectedId == f.id,
            hasChildren: kids.isNotEmpty,
            expanded: !isCollapsed,
            onToggle: () => ref.read(collapsedFoldersProvider.notifier).toggle(f.accountId, f.id),
            onTap: () => _openFolder(context, ref, f),
            muted: ref.watch(folderNotifyOffProvider).contains(FolderNotify.key(f.accountId, f.id)),
            onLongPressAt: (anchor) => _showFolderActions(context, ref, f, l10n, anchor: anchor),
          );
          // Постоянная панель (широкое окно): письмо из ленты можно
          // перетащить мышью на папку (1.6.28).
          yield docked ? _FolderDropTarget(folder: f, child: tile) : tile;
          if (kids.isEmpty) return;
          final inner = [for (final c in kids) ...branch(c, depth + 1)];
          yield Unfold(
            key: ValueKey('drawer_kids_${f.accountId}/${f.id}'),
            open: !isCollapsed,
            builder: (_) => _branchColumn(inner),
          );
        }

        // Одно дерево без разделов: системные папки, затем остальные корневые
        // (раньше — отдельный раздел «Папки» и строка «Создать папку» внизу),
        // или порядок, расставленный пользователем.
        return [
          for (final f in tree.roots) ...branch(f, depth),
          // Своей папки «Исходящие» у ящика нет — строкой в конце дерева.
          if (!grouped && !serverOutbox) outboxTile(0),
          if (hiddenCount > 0)
            _FolderTile(
              key: Key(grouped ? 'drawer_hidden_folders_${account?.id}' : 'drawer_hidden_folders'),
              icon: AppIcons.visibility_off,
              indent: depth,
              label: l10n.tr('hiddenFoldersN').replaceAll('{n}', '$hiddenCount'),
              onTap: () {
                _close(context);
                context.push('/settings/folder-sync?accountId=${Uri.encodeQueryComponent(account!.id)}');
              },
            ),
          // «Рассылки» этого ящика — как папка в конце дерева, со значком
          // «?»: это не папка на сервере, а подборка по заголовку отписки
          // (10.10.2026; раньше — пункт «Ещё», общий для всех ящиков).
          if (account != null)
            _FolderTile(
              icon: AppIcons.campaign,
              indent: depth,
              label: l10n.tr('subscriptionsTitle'),
              extra: HelpButton(
                compact: true,
                title: l10n.tr('subscriptionsTitle'),
                text: l10n.tr('subscriptionsFolderHelp'),
              ),
              onTap: () {
                _close(context);
                context.push('/subscriptions?accountId=${Uri.encodeQueryComponent(account.id)}');
              },
            ),
          const SizedBox(height: Space.s),
        ];
      },
    );
  }

  // ════════════════════════ АРХИВ OGNELISS ════════════════════════

  /// Подключённый архив Ogneliss (1.7.3, просьба владельца 25.10.2026:
  /// «как раздел „Папки“, но архив»): папки архива по ящикам со структурой
  /// как в ящике, встречи, задачи и контакты. Закрытый архив — строкой
  /// «Открыть архив»; архива нет — раздела нет.
  List<Widget> _buildArchiveSection(BuildContext context, WidgetRef ref, AppLocalizations l10n, ThemeData theme) {
    final vault = ref.watch(archiveVaultProvider).value;
    if (vault == null || !vault.exists) return const [];
    // Шторку открываем от навигатора: выдвижное меню к тому времени закрыто.
    final rootCtx = Navigator.of(context, rootNavigator: true).context;
    final running = ref.watch(archiveRunnerProvider.select((s) => s.running));
    final header = SectionBand(
      title: l10n.tr('ognaArchive'),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (running)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: Space.s),
            child: SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2)),
          ),
        if (vault.isOpen)
          IconButton(
            tooltip: l10n.tr('archiveSearchTitle'),
            icon: Icon(AppIcons.search, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
            onPressed: () {
              _close(context);
              // Поиск по письмам выбранного ящика (1.8.14); весь архив — в
              // окне «Весь архив».
              final a = ref.read(activeAccountProvider);
              final ids = a == null
                  ? const <String>{}
                  : archiveAccountsOf(a, ref.read(archiveAccountsProvider).value ?? const <ArchiveAccountInfo>[]);
              context.push(ids.isEmpty ? '/archive/search' : '/archive/search?accounts=${archiveAccountsQuery(ids)}');
            },
          ),
        IconButton(
          tooltip: l10n.tr('settings'),
          icon: Icon(AppIcons.settings, size: 20, color: theme.colorScheme.onSurface.withValues(alpha: 0.6)),
          onPressed: () {
            _close(context);
            context.push('/settings/archive');
          },
        ),
      ]),
    );
    // Постоянная панель: письма можно бросить и на «Архив Ogneliss» (1.9.x).
    final band = docked ? _OgnaDropTarget(child: header) : header;
    if (!vault.isOpen) {
      return [
        band,
        _FolderTile(
          icon: AppIcons.lock,
          label: l10n.tr('archiveOpen'),
          onTap: () {
            _close(context);
            unawaited(showArchiveUnlockSheet(rootCtx));
          },
        ),
        const SizedBox(height: Space.s),
      ];
    }
    final folders = ref.watch(archiveFoldersProvider).value ?? const <ArchiveFolder>[];
    final accounts = ref.watch(archiveAccountsProvider).value ?? const <ArchiveAccountInfo>[];
    final stats = ref.watch(archiveStatsProvider).value;
    final counts = ref.watch(archiveItemCountsProvider).value ?? const {};
    final collapsed = ref.watch(collapsedFoldersProvider);
    // Только архив выбранного ящика (1.8.14, просьба владельца 29.10.2026:
    // в архиве несколько ящиков, папки у них разные и устроены по-разному).
    // Весь архив — отдельным окном, как «Файлы».
    final active = ref.watch(activeAccountProvider);
    final mine = active == null ? const <String>{} : archiveAccountsOf(active, accounts);
    final shown = [for (final a in accounts) if (mine.contains(a.id)) a];
    final tiles = <Widget>[
      band,
      _FolderTile(
        icon: AppIcons.inventory_2,
        label: l10n.tr('archiveAll'),
        onTap: () {
          _close(context);
          context.push('/archive');
        },
      ),
    ];

    Iterable<Widget> branch(ArchiveFolderTree tree, ArchiveFolder f, int depth) sync* {
      final kids = tree.children[f.id] ?? const <ArchiveFolder>[];
      final key = CollapsedFoldersNotifier.key('ogna:${f.accountId}', '${f.id}');
      final isCollapsed = collapsed.contains(key);
      yield _FolderTile(
        icon: archiveFolderIcon(f),
        label: archiveFolderLabel(f, l10n),
        indent: depth,
        hasChildren: kids.isNotEmpty,
        expanded: !isCollapsed,
        onToggle: () => ref.read(collapsedFoldersProvider.notifier).toggle('ogna:${f.accountId}', '${f.id}'),
        onTap: () {
          _close(context);
          context.push('/archive/folder/${f.id}');
        },
      );
      if (kids.isEmpty) return;
      final inner = [for (final c in kids) ...branch(tree, c, depth + 1)];
      yield Unfold(
        key: ValueKey('drawer_kids_$key'),
        open: !isCollapsed,
        builder: (_) => _branchColumn(inner),
      );
    }

    // Тот же ящик в архиве под двумя id (копия с другого устройства) — у
    // каждого своя ветка с адресом.
    final multi = shown.length > 1;
    for (final a in shown) {
      final tree = ArchiveFolderTree.build(folders, a.id);
      if (tree.roots.isEmpty) continue;
      var depth = 0;
      if (multi) {
        final isCollapsed = collapsed.contains(CollapsedFoldersNotifier.key('ogna:${a.id}', ''));
        tiles.add(_FolderTile(
          icon: AppIcons.alternate_email,
          label: '${a.label} (${a.messages})',
          hasChildren: true,
          expanded: !isCollapsed,
          onToggle: () => ref.read(collapsedFoldersProvider.notifier).toggle('ogna:${a.id}', ''),
          onTap: () => ref.read(collapsedFoldersProvider.notifier).toggle('ogna:${a.id}', ''),
        ));
        depth = 1;
        final inner = [for (final f in tree.roots) ...branch(tree, f, depth)];
        tiles.add(Unfold(
          key: ValueKey('drawer_kids_ogna:${a.id}'),
          open: !isCollapsed,
          builder: (_) => _branchColumn(inner),
        ));
        continue;
      }
      for (final f in tree.roots) {
        tiles.addAll(branch(tree, f, depth));
      }
    }
    var events = 0, tasks = 0, contacts = 0;
    for (final id in mine) {
      final c = counts[id];
      if (c == null) continue;
      events += c.events;
      tasks += c.tasks;
      contacts += c.contacts;
    }
    final only = mine.isEmpty ? '' : '?accounts=${archiveAccountsQuery(mine)}';
    void open(String kind) {
      _close(context);
      context.push('/archive/items/$kind$only');
    }

    if (events > 0) {
      tiles.add(_FolderTile(icon: AppIcons.event, label: l10n.tr('archiveKindEvents'), onTap: () => open('events')));
    }
    if (tasks > 0) {
      tiles.add(_FolderTile(icon: AppIcons.check_box, label: l10n.tr('archiveKindTasks'), onTap: () => open('tasks')));
    }
    if (contacts > 0) {
      tiles.add(
          _FolderTile(icon: AppIcons.contacts, label: l10n.tr('archiveKindContacts'), onTap: () => open('contacts')));
    }
    final empty = (stats?.messages ?? 0) == 0 && (stats?.events ?? 0) + (stats?.tasks ?? 0) + (stats?.contacts ?? 0) == 0;
    if (empty) {
      // Архив пуст: подсказка, как в него положить.
      tiles
        ..removeLast()
        ..add(_FolderTile(
          icon: AppIcons.inventory_2,
          label: l10n.tr('archiveEmptyDrawer'),
          onTap: () {
            _close(context);
            context.push('/settings/archive');
          },
        ));
    }
    tiles.add(const SizedBox(height: Space.s));
    return tiles;
  }

  /// Добавить папку в избранное или убрать из него (folders.is_favorite).
  static Future<void> setFolderFavorite(WidgetRef ref, FolderModel folder, bool value) async {
    final db = ref.read(databaseProvider);
    await (db.update(db.folders)
          ..where((f) => f.id.equals(folder.id) & f.accountId.equals(folder.accountId)))
        .write(FoldersCompanion(isFavorite: Value(value)));
  }

  static bool _canManage(WidgetRef ref, FolderModel folder) {
    final a = _accountOf(ref, folder);
    return a != null && TransportCapabilities.forAccount(a).serverFolders;
  }

  /// Действия с папкой по удержанию (1.8.0, просьба владельца 26.10.2026) —
  /// карточкой над строкой с размытым фоном, как у контакта и письма:
  /// «Все прочитано», уведомления о письмах папки, избранное; «Ещё» —
  /// новая подпапка, переместить, переименовать, порядок, очистить, удалить.
  void _showFolderActions(BuildContext context, WidgetRef ref, FolderModel folder, AppLocalizations l10n,
      {Rect? anchor}) {
    HapticFeedback.mediumImpact();
    final theme = Theme.of(context);
    final canNotify = !FolderNotify.neverTypes.contains(folder.type);
    final muted = ref.read(folderNotifyOffProvider).contains(FolderNotify.key(folder.accountId, folder.id));
    final manage = _canManage(ref, folder);
    Future<void> toggleNotify() async {
      final all = ref.read(accountFoldersProvider(folder.accountId)).value ?? const <FolderModel>[];
      List<String> below(String id) => [
            for (final c in all.where((x) => x.parentId == id)) ...[c.id, ...below(c.id)],
          ];
      await ref.read(folderNotifyOffProvider.notifier).set(folder.accountId, [folder.id, ...below(folder.id)], muted);
    }

    final bin = folder.type == FolderType.trash || folder.type == FolderType.junk;
    final favorite = PeekAction(
      icon: AppIcons.star,
      filled: folder.isFavorite,
      color: folder.isFavorite ? AppColors.brandAmber : null,
      label: l10n.tr(folder.isFavorite ? 'removeFromFavorites' : 'addToFavorites'),
      onTap: () => unawaited(setFolderFavorite(ref, folder, !folder.isFavorite)),
    );
    unawaited(showPeekCard(
      context,
      anchor: anchor,
      onOpen: () => _openFolder(context, ref, folder),
      card: Padding(
        padding: const EdgeInsets.all(Space.l),
        child: Row(children: [
          Icon(folderIconOf(folder), color: theme.colorScheme.primary),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_localizedFolderName(folder, l10n),
                  maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
              if (canNotify)
                Text(l10n.tr(muted ? 'folderNotifyOff' : 'folderNotifyOn'),
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ]),
          ),
        ]),
      ),
      actions: [
        // Корзина и Спам (просьба владельца 21.11.2026): первой — «Очистить»,
        // «В избранное» в быстрых действиях не нужно (осталось в «Ещё»).
        if (bin)
          PeekAction(
            icon: AppIcons.delete_sweep,
            label: folder.type == FolderType.trash ? l10n.tr('emptyTrash') : l10n.tr('clearJunk'),
            color: AppColors.errorText(context),
            onTap: () => unawaited(_emptyFolder(context, ref, folder, l10n)),
          ),
        PeekAction(
          icon: AppIcons.done_all,
          label: l10n.tr('markAllRead'),
          onTap: () => unawaited(_markFolderRead(context, ref, folder, l10n)),
        ),
        if (canNotify)
          PeekAction(
            icon: muted ? AppIcons.notifications_active : AppIcons.notifications_off,
            label: l10n.tr(muted ? 'folderNotifyTurnOn' : 'folderNotifyTurnOff'),
            onTap: () => unawaited(toggleNotify()),
          ),
        if (!bin) favorite,
      ],
      moreLabel: l10n.tr('peekMore'),
      more: [
        PeekGroup(title: l10n.tr('peekGroupFolder'), items: [
          if (manage)
            PeekAction(
              icon: AppIcons.create_new_folder,
              label: l10n.tr('newSubfolder'),
              onTap: () {
                final a = _accountOf(ref, folder);
                if (a != null) unawaited(_createFolder(context, ref, l10n, a, parent: folder));
              },
            ),
          if (!folder.isLocked && manage)
            PeekAction(
              icon: AppIcons.drive_file_move,
              label: l10n.tr('moveFolder'),
              onTap: () => _moveFolder(context, ref, folder, l10n),
            ),
          if (!folder.isLocked)
            PeekAction(
              icon: AppIcons.edit,
              label: l10n.tr('rename'),
              onTap: () => _renameFolder(context, ref, folder, l10n),
            ),
          // Порядок папок в меню (1.6.10) — только вид на телефоне.
          PeekAction(
            icon: AppIcons.swap_vert,
            label: l10n.tr('folderReorder'),
            onTap: () => _reorderFolders(context, ref, folder),
          ),
          // Папка целиком, с подпапками, — в архив Ogneliss (1.8.8).
          PeekAction(
            icon: AppIcons.inventory_2,
            label: l10n.tr('folderToOgna'),
            onTap: () => unawaited(_folderToOgna(context, ref, folder, l10n)),
          ),
        ]),
        if (bin) PeekGroup(items: [favorite]),
        PeekGroup(items: [
          if (!folder.isLocked)
            PeekAction(
              icon: AppIcons.delete,
              label: l10n.delete,
              color: AppColors.errorText(context),
              onTap: () => _deleteFolder(context, ref, folder, l10n),
            ),
        ]),
      ],
    ));
  }

  /// Порядок папок одного уровня с [folder] (1.6.10): перетаскиванием за
  /// ручку, «По умолчанию» — системные по порядку ящика, свои по алфавиту.
  void _reorderFolders(BuildContext context, WidgetRef ref, FolderModel folder) {
    showAppSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _FolderOrderSheet(accountId: folder.accountId, parentId: folder.parentId),
    );
  }

  static const _greyscale = ColorFilter.matrix(<double>[
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0.2126, 0.7152, 0.0722, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  /// Число непрочитанных на портрете ящика (1.7.3) — как на значке «Почта»
  /// внизу: красный кружок справа сверху, больше 99 — «99+».
  /// Для чтения с экрана — чей это ящик и сколько непрочитанных (26.12.2026:
  /// у портретов не было имени).
  static Widget _withUnread(BuildContext context, int count, Widget child,
      {required String name, required bool selected}) {
    final label = count > 99 ? '99+' : '$count';
    return Semantics(
      button: true,
      selected: selected,
      label: [
        name,
        if (count > 0) AppLocalizations.of(context).tr('unreadCountA11y').replaceAll('{n}', label),
      ].join(', '),
      // Нажатие — у внешнего InkWell; здесь только имя.
      child: ExcludeSemantics(
        child: badges.Badge(
        showBadge: count > 0,
        position: badges.BadgePosition.topEnd(top: -6, end: -10),
        badgeContent: Text(label,
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
        badgeStyle: const badges.BadgeStyle(badgeColor: AppColors.errorRed, padding: EdgeInsets.all(Space.xs)),
        child: child,
      ),
      ),
    );
  }

  static Widget _drawerAvatar(AccountModel account, String? initial) => HeroEmailAvatar(
        emailId: 'drawer/${account.id}',
        radius: 20,
        color: Color(account.colorValue),
        initial: initial ?? (account.displayName.isNotEmpty ? initialOf(account.displayName) : '?'),
        hero: false,
        email: account.email,
        photo: account.avatarUrl,
      );

  static AccountModel? _accountOf(WidgetRef ref, FolderModel f) =>
      ref.read(accountsProvider).where((a) => a.id == f.accountId).firstOrNull;

  /// «Пометить всё прочитанным» — все письма папки из базы, не только
  /// загруженные в список. Раньше пункт меню ничего не делал.
  Future<void> _markFolderRead(
      BuildContext context, WidgetRef ref, FolderModel folder, AppLocalizations l10n) async {
    final account = _accountOf(ref, folder);
    if (account == null) return;
    final n = await ref.read(folderActionsProvider).markAllRead(account, folder);
    showInlineNotice(l10n.tr('markedReadN').replaceAll('{n}', '$n'));
    unawaited(ref.read(emailsProvider.notifier).refresh());
  }

  /// «Папку в архив Ogneliss» (1.8.8): папка с подпапками и всеми письмами —
  /// в архив на устройстве, структура как в ящике. Архива нет — сначала
  /// создать, закрыт — открыть паролем.
  Future<void> _folderToOgna(
      BuildContext context, WidgetRef ref, FolderModel folder, AppLocalizations l10n) async {
    final account = _accountOf(ref, folder);
    if (account == null) return;
    if (!await ensureArchiveReady(context, ref) || !context.mounted) return;
    final deletes = ref.read(archiveSettingsProvider).deleteFromServer;
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tr('folderToOgna')),
        content: Text('${l10n.tr('folderToOgnaBody').replaceAll('{folder}', _localizedFolderName(folder, l10n))}\n\n'
            '${l10n.tr(deletes ? 'archiveRunDeletes' : 'archiveRunCopies')}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.tr('archiveRunStart'))),
        ],
      ),
    );
    if (ok != true) return;
    showInlineNotice(l10n.tr('folderToOgnaStarted'));
    final r = await ref.read(archiveRunnerProvider.notifier).archiveFolder(account, folder.id);
    if (r.errorKey != null && r.mails == 0) {
      showInlineError(l10n.tr(r.errorKey!));
      return;
    }
    var text = l10n.plural('archiveNMails', r.mails);
    if (r.failed > 0) text += ' · ${l10n.tr('archiveFailedN').replaceAll('{n}', '${r.failed}')}';
    showInlineNotice(text);
    if (r.deleted > 0) unawaited(ref.read(emailsProvider.notifier).refresh());
  }

  /// Очистить корзину или спам — с подтверждением, безвозвратно.
  Future<void> _emptyFolder(
      BuildContext context, WidgetRef ref, FolderModel folder, AppLocalizations l10n) async {
    final account = _accountOf(ref, folder);
    if (account == null) return;
    final ok = await confirmDestructive(context,
        title: folder.type == FolderType.trash ? l10n.emptyTrashTitle : l10n.tr('clearJunk'),
        message: l10n.tr(account.isMsExchange ? 'emptyTrashBodyExchange' : 'emptyTrashBody'),
        action: l10n.emptyAction);
    if (!ok || !context.mounted) return;
    // Службы — до ожидания: на компьютере меню папок закрывается, пока
    // папка очищается, и ref после этого читать нельзя (журнал Mac
    // 16.11.2026: «Using ref when a widget … has been unmounted»).
    final actions = ref.read(folderActionsProvider);
    final emails = ref.read(emailsProvider.notifier);
    try {
      final (done, total) = await actions.emptyFolder(account, folder);
      if (done < total) {
        showInlineError(l10n.tr('folderNotEmptied').replaceAll('{n}', '${total - done}'));
      }
    } catch (e) {
      showActionError(e, l10n);
    }
    unawaited(emails.refresh());
  }

  /// Создать папку: диалог → сервер → ресинк списка папок → обновление UI.
  /// IMAP: id папки — её путь; после переименования или переноса он
  /// меняется, и прежняя строка в базе (с письмами) становится лишней.
  static bool _pathIds(AccountModel a) => !a.usesEas && !(a.usesEws || a.isExchange);

  /// Убрать из базы папку и её подпапки (с письмами) — IMAP после переноса
  /// или переименования: письма придут заново в папку с новым путём.
  static Future<void> _dropLocalSubtree(WidgetRef ref, String accountId, String path) async {
    final db = ref.read(databaseProvider);
    final rows = await (db.select(db.folders)..where((f) => f.accountId.equals(accountId))).get();
    final ids = [
      for (final r in rows)
        if (r.id == path || r.id.startsWith('$path/') || r.id.startsWith('$path.')) r.id,
    ];
    if (ids.isEmpty) return;
    await (db.delete(db.emails)..where((e) => e.accountId.equals(accountId) & e.folderId.isIn(ids))).go();
    await (db.delete(db.folders)..where((f) => f.accountId.equals(accountId) & f.id.isIn(ids))).go();
  }

  /// Убрать из базы папку и все её подпапки (по родителю; у IMAP — и по
  /// пути) вместе с письмами. Только этого ящика: id папки («INBOX», «5»)
  /// совпадает у разных ящиков.
  static Future<void> _dropLocalTree(WidgetRef ref, String accountId, String rootId) async {
    final db = ref.read(databaseProvider);
    final rows = await (db.select(db.folders)..where((f) => f.accountId.equals(accountId))).get();
    final list = folderSubtreeIds({for (final r in rows) r.id: r.parentId}, rootId).toList();
    await (db.delete(db.emails)..where((e) => e.accountId.equals(accountId) & e.folderId.isIn(list))).go();
    await (db.delete(db.folders)..where((f) => f.accountId.equals(accountId) & f.id.isIn(list))).go();
  }

  /// Выбор родительской папки: '' — корень ящика, null — отмена.
  /// [exclude] — папка, которую переносят (её и подпапки выбрать нельзя).
  static Future<String?> _pickParent(BuildContext context, WidgetRef ref, AppLocalizations l10n, String accountId,
      {required String title, FolderModel? exclude, String? current}) {
    final folders = _foldersOf(ref, accountId);
    final tree = _FolderTreeData.build(folders, const {},
        order: ref.read(folderOrderProvider), accountId: accountId);
    final rows = <(FolderModel, int)>[];
    void walk(FolderModel f, int depth) {
      if (exclude != null && f.id == exclude.id) return; // и всё поддерево
      rows.add((f, depth));
      for (final c in tree.children[f.id] ?? const <FolderModel>[]) {
        walk(c, depth + 1);
      }
    }
    for (final r in tree.roots) {
      walk(r, 0);
    }
    // Карточкой по центру (1.8.8), как меню «⋮»: дерево папок отступами,
    // текущее место — с галочкой.
    return showAnchoredMenu<String>(
      context,
      anchor: null,
      selected: current ?? '',
      header: Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, Space.s),
        child: Text(title, style: Theme.of(context).textTheme.titleMedium),
      ),
      entries: [
        AppMenuEntry(value: '', label: l10n.tr('folderRoot'), icon: AppIcons.account_tree),
        for (final (f, depth) in rows)
          AppMenuEntry(value: f.id, label: _localizedFolderName(f, l10n), icon: folderIconOf(f), indent: depth),
      ],
    );
  }

  /// «Новая папка» в полосе «Папки»: ящиков в меню несколько — сначала в каком.
  Future<void> _newFolder(
      BuildContext context, WidgetRef ref, AppLocalizations l10n, List<AccountModel> accounts) async {
    final labels = ref.read(accountLabelsProvider);
    final id = accounts.length == 1
        ? accounts.first.id
        : await showChoiceSheet<String>(
            context,
            title: l10n.tr('newFolder'),
            entries: [
              for (final a in accounts)
                AppMenuEntry(value: a.id, icon: AppIcons.alternate_email, label: labels[a.id] ?? a.email),
            ],
          );
    final account = accounts.where((a) => a.id == id).firstOrNull;
    if (account == null || !context.mounted) return;
    await _createFolder(context, ref, l10n, account);
  }

  /// Новая папка: имя и где создать — в корне ящика или внутри другой папки
  /// ([parent] — сразу внутри неё, «Новая подпапка» из меню папки).
  Future<void> _createFolder(BuildContext context, WidgetRef ref, AppLocalizations l10n, AccountModel account,
      {FolderModel? parent}) async {
    final controller = TextEditingController();
    final folders = _foldersOf(ref, account.id);
    String parentId = parent?.id ?? '';
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) {
          final p = folders.where((f) => f.id == parentId).firstOrNull;
          return AlertDialog(
            title: Text(l10n.tr('newFolder')),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: controller,
                  autofocus: true,
                  decoration: InputDecoration(labelText: l10n.tr('folderName')),
                ),
                const SizedBox(height: Space.m),
                Text(l10n.tr('folderParent'), style: Theme.of(ctx).textTheme.labelMedium),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(p == null ? AppIcons.account_tree : folderIconOf(p)),
                  title: Text(p == null ? l10n.tr('folderRoot') : _localizedFolderName(p, l10n)),
                  trailing: const Icon(AppIcons.chevron_right),
                  onTap: () async {
                    final picked = await _pickParent(ctx, ref, l10n, account.id,
                        title: l10n.tr('folderParent'), current: parentId);
                    if (picked != null) setLocal(() => parentId = picked);
                  },
                ),
              ],
            ),
            actions: [
              TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l10n.cancel)),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop((controller.text.trim(), parentId)),
                child: Text(l10n.tr('create')),
              ),
            ],
          );
        },
      ),
    );
    if (result == null || result.$1.isEmpty) return;
    if (!context.mounted) return; // меню закрыли, пока был открыт диалог

    try {
      final ok = await ref.read(mailEngineServiceProvider)
          .createFolder(account, result.$1, parentId: result.$2.isEmpty ? null : result.$2);
      if (!ok) {
        showInlineError(l10n.tr('folderCreateFailed'));
        return;
      }
      // Подтягиваем актуальный список папок с сервера (с новым server-id).
      await ref.read(syncServiceProvider).refreshFolders(account);
      ref.invalidate(foldersProvider);
    } catch (e) {
      AppLogger.warning('Создание папки: $e');
      showInlineError('${l10n.error}: ${shownErrorText(e, l10n)}');
    }
  }

  /// Переместить папку внутрь другой или в корень ящика.
  Future<void> _moveFolder(BuildContext context, WidgetRef ref, FolderModel folder, AppLocalizations l10n) async {
    final target = await _pickParent(context, ref, l10n, folder.accountId,
        title: l10n.tr('moveFolderTo'), exclude: folder, current: folder.parentId ?? '');
    if (target == null || target == (folder.parentId ?? '')) return;
    if (!context.mounted) return;
    final account = _accountOf(ref, folder);
    if (account == null) return;
    try {
      final ok = await ref.read(mailEngineServiceProvider).moveFolder(account,
          folderId: folder.id, displayName: folder.displayName, newParentId: target.isEmpty ? null : target);
      if (!ok) {
        showInlineError(l10n.tr('moveFolderFailed'));
        return;
      }
      final db = ref.read(databaseProvider);
      if (_pathIds(account)) {
        await _dropLocalSubtree(ref, account.id, folder.id);
      } else {
        await (db.update(db.folders)
              ..where((f) => f.id.equals(folder.id) & f.accountId.equals(account.id)))
            .write(FoldersCompanion(parentId: Value(target.isEmpty ? null : target)));
      }
      await ref.read(syncServiceProvider).refreshFolders(account);
      ref.invalidate(foldersProvider);
    } catch (e) {
      AppLogger.warning('Перенос папки: $e');
      showInlineError('${l10n.error}: ${shownErrorText(e, l10n)}');
    }
  }

  /// Переименовать папку: диалог → сервер (если поддерживается) → локальная БД.
  Future<void> _renameFolder(BuildContext context, WidgetRef ref, FolderModel folder, AppLocalizations l10n) async {
    final controller = TextEditingController(text: folder.displayName);
    final newName = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.tr('renameFolder')),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: InputDecoration(labelText: l10n.tr('folderName')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(ctx).pop(), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.of(ctx).pop(controller.text.trim()), child: Text(l10n.save)),
        ],
      ),
    );
    if (newName == null || newName.isEmpty || newName == folder.displayName) return;
    if (!context.mounted) return; // меню закрыли, пока был открыт диалог

    final account = _accountOf(ref, folder);
    try {
      if (account != null && TransportCapabilities.forAccount(account).serverFolders) {
        final ok = await ref.read(mailEngineServiceProvider).renameFolder(account, folderId: folder.id, newName: newName);
        if (!ok) {
          showInlineError(l10n.tr('renameRejected'));
          return;
        }
      }
      // Локально отражаем изменение. У IMAP меняется путь (id) — прежняя
      // строка убирается, новая приходит со списком папок сервера.
      final db = ref.read(databaseProvider);
      if (account != null && _pathIds(account)) {
        await _dropLocalSubtree(ref, account.id, folder.id);
        await ref.read(syncServiceProvider).refreshFolders(account);
      } else {
        // Только этого ящика: id папки («5») совпадает у разных ящиков.
        await (db.update(db.folders)
              ..where((f) => f.id.equals(folder.id) & f.accountId.equals(folder.accountId)))
            .write(FoldersCompanion(displayName: Value(newName)));
      }
      ref.invalidate(foldersProvider);
    } catch (e) {
      AppLogger.warning('Переименование папки: $e');
      showInlineError(serverRefusalText(l10n.tr('renameRejected'), e));
    }
  }

  /// Удалить папку: подтверждение → сервер (если поддерживается) → локальная БД.
  Future<void> _deleteFolder(BuildContext context, WidgetRef ref, FolderModel folder, AppLocalizations l10n) async {
    final confirmed = await confirmDestructive(context,
        title: l10n.tr('deleteFolderQ'),
        message: l10n.tr('deleteFolderWarn').replaceAll('{name}', _localizedFolderName(folder, l10n)));
    if (!confirmed) return;
    if (!context.mounted) return; // меню закрыли, пока был открыт диалог

    final account = _accountOf(ref, folder);
    try {
      if (account != null && TransportCapabilities.forAccount(account).serverFolders) {
        final ok = await ref.read(mailEngineServiceProvider).deleteFolder(account, folderId: folder.id);
        if (!ok) {
          showInlineError(l10n.tr('deleteRejected'));
          return;
        }
      }
      // Папка уходит из меню сразу — вместе с подпапками (1.8.0: раньше
      // подпапки удалённой папки оставались в базе и до следующей
      // синхронизации папок показывались в корне ящика).
      await _dropLocalTree(ref, folder.accountId, folder.id);
      ref.invalidate(foldersProvider);
      // Список папок с сервера — чтобы меню совпало с ним.
      if (account != null && TransportCapabilities.forAccount(account).serverFolders) {
        unawaited(ref.read(syncServiceProvider).refreshFolders(account).catchError((Object e) {
          AppLogger.warning('Папки после удаления: $e');
        }));
      }
    } catch (e) {
      AppLogger.warning('Удаление папки: $e');
      showInlineError(serverRefusalText(l10n.tr('deleteRejected'), e));
    }
  }

  /// Открыть папку: выставить фильтры, закрыть меню. Если папка не
  /// синхронизирована (архив/пользовательская — по умолчанию не тянутся),
  /// запустить синхронизацию именно этой папки по требованию.
  void _openFolder(BuildContext context, WidgetRef ref, FolderModel folder) {
    ref.read(smartFolderSelectionProvider.notifier).close();
    unawaited(ref.read(startupFolderProvider.notifier)
        .rememberSelection(folderId: folder.id, accountId: folder.accountId));
    // Открыта группа ящиков — выйти из неё: лента берёт группу раньше папки,
    // и папка подсвечивалась, а письма оставались от группы (26.12.2026).
    ref.read(activeGroupIdProvider.notifier).state = null;
    ref.read(allAccountsModeProvider.notifier).state = false;
    ref.read(mailFilterProvider.notifier).state = MailFilter.none;
    final unified = ref.read(unifiedModeProvider.notifier);
    final selected = ref.read(selectedFolderIdProvider.notifier);
    void show() {
      unified.state = false;
      selected.state = folder.id;
    }

    if (ref.read(activeAccountProvider)?.id == folder.accountId) {
      show();
    } else {
      // Папка другого ящика (веткой в «Все ящики»). Сначала без папки: смена
      // ящика с открытой папкой подбирает «такую же» у нового
      // (folder_follow.dart), а здесь папка выбрана явно.
      selected.state = null;
      unified.state = true;
      unawaited(ref.read(settingsProvider.notifier).setActiveAccountId(folder.accountId).then((_) => show()));
    }
    _close(context);

    // ВАЖНО: открытие папки не ждёт синхронизации. Письма показываются
    // сразу из БД — просмотр, поиск и действия не ждут сети (при плохой связи
    // или офлайне это критично). Загрузка — фоном по таймеру, по свайпу вниз
    // внутри папки (refresh() синкает именно эту папку, даже если она
    // отключена в настройках), а папку Exchange, которую ящик сам не
    // проверяет, список при открытии проверяет в фоне (2.7.23,
    // EmailsNotifier._checkOpenedFolder). Список подписан на поток из БД
    // (.watch()) — новые письма появятся сами, по мере загрузки.
  }

  static String _localizedFolderName(FolderModel folder, AppLocalizations l10n) =>
      localizedFolderName(folder, l10n);
}

/// Дерево папок: дети по родителю, корни и непрочитанные с подпапками.
/// Папка постоянной панели принимает письмо, перетащенное из ленты: письмо
/// переносится в неё с «Отменить», как при архивировании.
class _FolderDropTarget extends ConsumerWidget {
  final FolderModel folder;
  final Widget child;
  const _FolderDropTarget({required this.folder, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<MailDragData>(
      onWillAcceptWithDetails: (d) => d.data.fitsFolder(folder),
      onAcceptWithDetails: (d) => _move(context, ref, d.data.movingTo(folder)),
      builder: (context, candidates, _) => candidates.isNotEmpty
          ? DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                border: Border.all(color: scheme.primary, width: 1.5),
                borderRadius: Radii.chipAll,
              ),
              child: child,
            )
          // Пока тащат: папки, куда нельзя (другой ящик, та же папка), —
          // приглушены.
          : ValueListenableBuilder<MailDragData?>(
              valueListenable: MailDrag.active,
              child: child,
              builder: (_, drag, c) => drag == null || drag.fitsFolder(folder) ? c! : Opacity(opacity: 0.38, child: c),
            ),
    );
  }

  void _move(BuildContext context, WidgetRef ref, List<EmailModel> emails) {
    final account = ref.read(accountsProvider).where((a) => a.id == folder.accountId).firstOrNull;
    if (account == null || emails.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(emailsProvider.notifier);
    final actions = ref.read(emailActionsProvider);
    for (final e in emails) {
      notifier.hideLocally(e);
    }
    void unhide({bool now = false}) {
      for (final e in emails) {
        notifier.unhideLocally(e, now: now);
      }
    }

    EmailUndoManager.perform(
      context,
      UndoableAction(
        description: emails.length == 1
            ? l10n.tr('emailMovedTo').replaceAll('{folder}', localizedFolderName(folder, l10n))
            : l10n.plural('mailsMovedTo', emails.length).replaceAll('{folder}', localizedFolderName(folder, l10n)),
        execute: () async {
          for (final e in emails) {
            await actions.moveTo(account, e.id, e.folderId, folder.id);
          }
        },
        undo: () async {},
        onUndo: () => unhide(now: true),
        onSettled: unhide,
      ),
    );
  }
}

/// «Архив Ogneliss» в постоянной панели — цель перетаскивания: письма — в
/// архив на устройстве (1.9.x, просьба владельца 31.10.2026), как «В архив
/// Ogneliss» в меню письма.
class _OgnaDropTarget extends ConsumerWidget {
  final Widget child;
  const _OgnaDropTarget({required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    return DragTarget<MailDragData>(
      onWillAcceptWithDetails: (d) => d.data.emails.isNotEmpty,
      onAcceptWithDetails: (d) => unawaited(_archive(context, ref, d.data.emails)),
      builder: (context, candidates, _) => candidates.isEmpty
          ? child
          : DecoratedBox(
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.12),
                border: Border.all(color: scheme.primary, width: 1.5),
                borderRadius: Radii.chipAll,
              ),
              child: child,
            ),
    );
  }

  Future<void> _archive(BuildContext context, WidgetRef ref, List<EmailModel> emails) async {
    final l10n = AppLocalizations.of(context);
    if (!await ensureArchiveReady(context, ref)) return;
    final db = ref.read(databaseProvider);
    final runner = ref.read(archiveRunnerProvider.notifier);
    final notifier = ref.read(emailsProvider.notifier);
    final hide = ref.read(archiveSettingsProvider).deleteFromServer;
    final accounts = {for (final a in ref.read(accountsProvider)) a.id: a};
    var failed = 0;
    for (final e in emails) {
      final a = accounts[e.accountId];
      final row = a == null
          ? null
          : await (db.select(db.emails)..where((x) => x.id.equals(e.id) & x.accountId.equals(e.accountId)))
              .getSingleOrNull();
      if (a == null || row == null) {
        failed++;
        continue;
      }
      if (hide) notifier.hideLocally(e);
      final r = await runner.archiveEmails(a, [row]);
      if (hide) notifier.unhideLocally(e);
      failed += r.failed;
    }
    if (failed > 0) showInlineError(l10n.tr('archiveSomeFailed').replaceAll('{n}', '$failed'));
  }
}

class _FolderTreeData {
  final Map<String, List<FolderModel>> children;
  final List<FolderModel> roots;
  /// Непрочитанные папки вместе со всеми подпапками.
  final Map<String, int> total;

  _FolderTreeData(this.children, this.roots, this.total);

  /// [local] — непрочитанные по базе (folder_id → число).
  /// [order] — порядок, расставленный пользователем (folder_order.dart).
  factory _FolderTreeData.build(List<FolderModel> folders, Map<String, int> local,
      {Map<String, List<String>> order = const {}, String? accountId}) {
    final ids = {for (final f in folders) f.id};
    final children = <String, List<FolderModel>>{};
    final roots = <FolderModel>[];
    for (final f in folders) {
      final p = f.parentId;
      // Корень — без родителя или с родителем вне списка (служебный корень
      // ящика: «Top of Information Store», «0» у ActiveSync).
      if (p == null || p == f.id || !ids.contains(p)) {
        roots.add(f);
      } else {
        (children[p] ??= []).add(f);
      }
    }
    int byName(FolderModel a, FolderModel b) =>
        a.displayName.toLowerCase().compareTo(b.displayName.toLowerCase());
    List<String>? saved(String? parent) =>
        accountId == null ? null : order[FolderOrderNotifier.key(accountId, parent)];
    for (final e in children.entries) {
      e.value.sort(byName);
      // Копия: без сохранённого порядка applyFolderOrder вернёт тот же список.
      final ordered = [...applyFolderOrder(e.value, saved(e.key))];
      e.value
        ..clear()
        ..addAll(ordered);
    }
    // Системные корни — в порядке из базы (Входящие, Отправленные…),
    // пользовательские — по алфавиту; либо порядок пользователя.
    final system = roots.where((f) => f.isSystem).toList();
    final custom = roots.where((f) => !f.isSystem).toList()..sort(byName);
    final rootOrder = applyFolderOrder([...system, ...custom], saved(null));

    // Своё число папки: по базе — у синхронизируемых (совпадает со списком
    // писем и меняется сразу при прочтении), по серверу — у остальных
    // (их письма в базе есть не все). Черновики, исходящие и отправленные
    // непрочитанными не считаются.
    int own(FolderModel f) {
      if (const {FolderType.drafts, FolderType.outbox, FolderType.sent}.contains(f.type)) return 0;
      final l = local[f.id] ?? 0;
      return f.isSynced ? l : (f.unreadCount > l ? f.unreadCount : l);
    }

    final total = <String, int>{};
    final visiting = <String>{};
    int sum(FolderModel f) {
      final known = total[f.id];
      if (known != null) return known;
      if (!visiting.add(f.id)) return 0; // цикл в parentId — не зависаем
      var n = own(f);
      for (final c in children[f.id] ?? const <FolderModel>[]) {
        // Корзина и спам не добавляют свои непрочитанные к родителю.
        if (c.type == FolderType.trash || c.type == FolderType.junk) {
          sum(c);
          continue;
        }
        n += sum(c);
      }
      total[f.id] = n;
      return n;
    }
    for (final f in folders) {
      sum(f);
    }
    return _FolderTreeData(children, rootOrder, total);
  }
}

/// Середина меню: папки и «Избранное».
class _DrawerMiddle {
  final List<Widget>? folders;
  final Widget? favoritesBand;
  final List<Widget> favorites;
  const _DrawerMiddle({required this.folders, required this.favoritesBand, required this.favorites});

  /// Всё подряд, в порядке [order], — когда части прокручиваются вместе.
  List<Widget> flat(List<DrawerBlock> order, Widget? foldersBand, List<Widget> Function(DrawerBlock) solid) => [
        for (final b in order)
          ...switch (b) {
            DrawerBlock.folders => [?foldersBand, ...?folders],
            DrawerBlock.favorites => [?favoritesBand, ...favorites],
            _ => solid(b),
          },
      ];

  /// Меньше этой высоты части друг над другом не помещаются: четыре строки
  /// папок, полоса «Избранного» и ряд плиток.
  double needed(BuildContext context) =>
      (folders == null ? 0.0 : MailDrawer._minFolderRows * MailDrawer._folderRow(context)) +
      (favoritesBand == null ? 0.0 : 52.0) +
      (favorites.isEmpty ? 0.0 : 72.0);
}

enum _Mid { folderBand, folders, favBand, fav, between }

/// Папкам — не меньше [MailDrawer._minFolderRows] строк, «Избранному» — его
/// высота, но не больше 60 % места, пока рядом папки; папки занимают всё
/// остальное. Папки свёрнуты или убраны — их место пустое, и «Избранное»
/// остаётся у своего края. Части — сверху вниз в порядке [order].
class _MiddleLayout extends MultiChildLayoutDelegate {
  final double folderRow;
  final List<_Mid> order;
  _MiddleLayout(this.folderRow, this.order);

  @override
  void performLayout(Size size) {
    final heights = <_Mid, double>{};
    double lay(_Mid id, double maxHeight, {bool fill = false}) {
      if (!hasChild(id)) return 0;
      final h = max(0.0, maxHeight);
      return heights[id] = layoutChild(id, BoxConstraints(
        minWidth: size.width, maxWidth: size.width, minHeight: fill ? h : 0, maxHeight: h)).height;
    }

    // Полосы и части целиком — своей высоты, как в столбце.
    final area = size.height - lay(_Mid.folderBand, double.infinity) - lay(_Mid.between, double.infinity);
    final free = max(0.0, area - lay(_Mid.favBand, double.infinity));
    final fav = lay(
        _Mid.fav,
        hasChild(_Mid.folders)
            ? min(area * 0.6, free - MailDrawer._minFolderRows * folderRow)
            : free);
    lay(_Mid.folders, free - fav, fill: true);

    var y = 0.0;
    for (final id in order) {
      if (hasChild(id)) positionChild(id, Offset(0, y));
      y += heights[id] ?? (id == _Mid.folders ? free - fav : 0);
    }
  }

  @override
  bool shouldRelayout(_MiddleLayout old) => old.folderRow != folderRow || !listEquals(old.order, order);
}

/// Тайл папки (и пункта избранного). У папки с подпапками — стрелка
/// свернуть/развернуть; нажатие на саму строку открывает папку.
class _FolderTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final int? count;
  final Color? countColor;

  /// Число — непрочитанные: экранное чтение называет его, а не читает голым.
  final bool countIsUnread;

  /// По чему узнаётся двойной щелчок (у разных папок бывают одни имена).
  final String? tapKey;
  final VoidCallback? onTap;
  final int indent;
  final bool isSelected;
  final bool hasChildren;
  final bool expanded;
  final VoidCallback? onToggle;
  /// Дополнительная кнопка перед числом (например, «Новая папка» у «Входящих»).
  final Widget? extra;

  /// Уведомления о письмах папки выключены — колокольчик перечёркнут (1.8.0).
  final bool muted;

  /// Удержание с местом строки на экране — карточка действий над строкой.
  final void Function(Rect? anchor)? onLongPressAt;

  const _FolderTile({
    super.key,
    this.muted = false,
    this.onLongPressAt,
    required this.icon,
    required this.label,
    this.count,
    this.countColor,
    this.countIsUnread = false,
    this.tapKey,
    this.onTap,
    this.indent = 0,
    this.isSelected = false,
    this.hasChildren = false,
    this.expanded = true,
    this.onToggle,
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final n = count ?? 0;
    // Отступ ограничен: на 6-м уровне вложенности название уже не помещалось.
    final level = indent.clamp(0, 5);
    final inTree = onToggle != null;

    // Правая кнопка мыши — меню папки, как по удержанию (14.11.2026).
    // Выбранная — скруглённой плашкой с полями, а не полосой во всю ширину.
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.s),
      child: Material(
      color: isSelected ? theme.colorScheme.secondaryContainer : Colors.transparent,
      borderRadius: Radii.chipAll,
      clipBehavior: Clip.antiAlias,
      child: SecondaryTap(
        onTap: onLongPressAt != null ? () => onLongPressAt!(peekAnchorOf(context)) : null,
        child: ListTile(
        // «Выбрано» — для экранного чтения; вид — цветом, как был.
        selected: isSelected,
        contentPadding:
            EdgeInsetsDirectional.only(start: Space.s + level * 18.0, end: inTree ? 0 : Space.s),
        leading: Icon(icon, size: 22, color: isSelected ? theme.colorScheme.primary : null),
        title: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: isSelected || (hasChildren && !expanded && n > 0) ? FontWeight.w600 : null,
            color: isSelected ? theme.colorScheme.primary : null,
          ),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ?extra,
            if (muted)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: Space.xs),
                child: Semantics(
                  label: l10n.tr('folderNotifyOff'),
                  child: Icon(AppIcons.notifications_off, size: 16, color: theme.colorScheme.onSurfaceVariant),
                ),
              ),
            if (n > 0)
              Text(
                n > 9999 ? '9999+' : '$n',
                semanticsLabel: countIsUnread ? l10n.tr('unreadCountA11y').replaceAll('{n}', '$n') : null,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: countColor ?? theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (inTree)
              hasChildren
                  ? IconButton(
                      tooltip: expanded ? l10n.tr('collapse') : l10n.tr('expand'),
                      icon: TurnIcon(open: expanded, size: 20),
                      onPressed: () {
                        HapticFeedback.selectionClick();
                        onToggle?.call();
                      },
                    )
                  // Место стрелки у листьев — чтобы числа стояли в одну колонку.
                  : SizedBox(width: UiZoom.tap(context)),
          ],
        ),
        dense: true,
        minTileHeight: UiZoom.tap(context),
        onTap: () {
          // Двойной щелчок по папке с подпапками — свернуть или развернуть,
          // как в Outlook (компьютер, 14.11.2026); первый щелчок открыл папку.
          if (hasChildren &&
              onToggle != null &&
              DoubleClick.supported &&
              DoubleClick.isDoubleClick(('folder', tapKey ?? label, indent))) {
            onToggle!();
            return;
          }
          HapticFeedback.selectionClick();
          onTap?.call();
        },
        onLongPress: onLongPressAt != null ? () => onLongPressAt!(peekAnchorOf(context)) : null,
      ),
      ),
    ));
  }
}

/// Настройка избранного (шторка из кнопки у заголовка «Избранное»).
class _FavoritesEditor extends ConsumerWidget {
  const _FavoritesEditor();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final hidden = ref.watch(hiddenQuickItemsProvider);
    final accountCount = ref.watch(accountsProvider).length;
    final folders = ref.watch(foldersProvider).value ?? const <FolderModel>[];
    final tree = _FolderTreeData.build(folders, const {});

    final phone = AppBottomBar.inUse(context);
    // По группам (29.11.2026, просьба владельца: «убрать лишнее из
    // Избранного, поделить на категории»): почта и разделы приложения.
    // Отборы писем — умные папки, отдельной группой.
    final mailItems = <(DrawerQuickItem, IconData, String)>[
      if (accountCount > 1) (DrawerQuickItem.allAccounts, AppIcons.all_inbox, l10n.tr('allAccounts')),
      (DrawerQuickItem.allMail, AppIcons.mail, accountCount > 1 ? l10n.tr('allMailOfBox') : l10n.allMail),
      (DrawerQuickItem.triage, AppIcons.playlist_add_check, l10n.tr('triageTitle')),
    ];
    final appItems = <(DrawerQuickItem, IconData, String)>[
      if (phone) (DrawerQuickItem.calendar, AppIcons.calendar_today, l10n.calendarLabel),
      if (phone) (DrawerQuickItem.contacts, AppIcons.contacts, l10n.contactsLabel),
      if (ref.watch(featureFlagsProvider).showFileHub)
        (DrawerQuickItem.fileHub, AppIcons.folder_copy, l10n.tr('fileHub')),
      if (ref.watch(featureFlagsProvider).showNotes)
        (DrawerQuickItem.notes, AppIcons.sticky_note_2, l10n.tr('notes')),
      if (MailDrawer._tasksInMenu(context, ref))
        (DrawerQuickItem.tasks, AppIcons.check_box, l10n.tasksLabel),
      if (ref.watch(settingsProvider).myDay) (DrawerQuickItem.myDay, AppIcons.myDay, l10n.tr('myDay')),
      (DrawerQuickItem.board, AppIcons.dashboard, l10n.tr('boardTitle')),
      (DrawerQuickItem.assignments, AppIcons.assignment_ind, l10n.tr('assignments')),
      if (accountCount < 2) (DrawerQuickItem.settings, AppIcons.settings, l10n.tr('settings')),
    ];

    // Плитка с подписью или только значок (1.10.3) — кнопка перед
    // переключателем; у скрытого пункта она неактивна. Размер — у каждой
    // плитки, и у разделов приложения (27.12.2026, отзыв владельца:
    // «пропала возможность настраивать размер»).
    final iconOnly = ref.watch(favoriteIconOnlyProvider);
    Widget sizeToggle(String key, {bool enabled = true}) {
      final small = iconOnly.contains(key);
      return IconButton(
        key: ValueKey('favSize_$key'),
        tooltip: l10n.tr(small ? 'tileIconOnly' : 'tileIconText'),
        isSelected: small,
        icon: Icon(small ? AppIcons.tile_small : AppIcons.tile_wide),
        onPressed: enabled ? () => ref.read(favoriteIconOnlyProvider.notifier).set(key, !small) : null,
      );
    }

    Widget row(String key, IconData icon, String label, {required bool on, required void Function(bool on) set}) =>
        ListTile(
          dense: true,
          minTileHeight: UiZoom.tap(context),
          leading: Icon(icon),
          title: Text(label),
          onTap: () => set(!on),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            sizeToggle(key, enabled: on),
            Switch(key: ValueKey('favSwitch_$key'), value: on, onChanged: set),
          ]),
        );
    Widget quickRow((DrawerQuickItem, IconData, String) q) => row(q.$1.name, q.$2, q.$3,
        on: !hidden.contains(q.$1),
        set: (v) => unawaited(ref.read(hiddenQuickItemsProvider.notifier).setVisible(q.$1, v)));

    final smartFolders = ref.watch(smartFoldersProvider);
    final view = smartViewAccounts(ref.watch);

    // Порядок плиток (1.10.5, просьба владельца 03.11.2026): все показанные
    // плитки — как в меню; перетаскиванием за ручку — свой порядок.
    final order = ref.watch(favoriteOrderProvider);
    final starred = folders.where((f) => f.isFavorite).toList()
      ..sort((a, b) => MailDrawer._localizedFolderName(a, l10n).toLowerCase()
          .compareTo(MailDrawer._localizedFolderName(b, l10n).toLowerCase()));
    final tilesNow = orderFavorites<({String key, IconData icon, String label})>([
      for (final g in ref.watch(accountGroupsProvider))
        (key: FavoriteIconOnlyNotifier.groupKey(g.id), icon: AppIcons.folder_shared, label: g.name),
      for (final q in [...mailItems, ...appItems])
        if (!hidden.contains(q.$1)) (key: q.$1.name, icon: q.$2, label: q.$3),
      for (final f in smartFolders)
        if (f.enabled && f.visibleIn(view))
          (key: FavoriteIconOnlyNotifier.smartKey(f.id), icon: smartFolderIcon(f), label: f.title(l10n.tr)),
      for (final f in starred)
        (
          key: FavoriteIconOnlyNotifier.folderKey(f.accountId, f.id),
          icon: folderIconOf(f),
          label: MailDrawer._localizedFolderName(f, l10n),
        ),
    ], (e) => e.key, order);

    Iterable<Widget> folderRows(FolderModel f, int depth) sync* {
      yield ListTile(
        dense: true,
        minTileHeight: UiZoom.tap(context),
        contentPadding: EdgeInsetsDirectional.only(start: Space.l + depth.clamp(0, 5) * 18.0, end: Space.s),
        leading: Icon(folderIconOf(f), size: 22),
        title: Text(MailDrawer._localizedFolderName(f, l10n), maxLines: 1, overflow: TextOverflow.ellipsis),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (f.isFavorite) sizeToggle(FavoriteIconOnlyNotifier.folderKey(f.accountId, f.id)),
          IconButton(
            tooltip: f.isFavorite ? l10n.tr('removeFromFavorites') : l10n.tr('addToFavorites'),
            icon: FillIcon(AppIcons.star, on: f.isFavorite, color: theme.colorScheme.primary),
            onPressed: () => MailDrawer.setFolderFavorite(ref, f, !f.isFavorite),
          ),
        ]),
        onTap: () => MailDrawer.setFolderFavorite(ref, f, !f.isFavorite),
      );
      for (final c in tree.children[f.id] ?? const <FolderModel>[]) {
        yield* folderRows(c, depth + 1);
      }
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, controller) => ListView(
        controller: controller,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
            child: Text(l10n.tr('favoritesEdit'), style: theme.textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xs),
            child: Text(l10n.tr('favoritesQuick'),
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
            child: Text(l10n.tr('favoritesTilesHint'), style: theme.textTheme.bodySmall),
          ),
          for (final (group, rows) in [
            (l10n.tr('favoritesGroupMail'), [for (final q in mailItems) quickRow(q)]),
            (l10n.tr('smartFolders'), [
              for (final f in smartFolders)
                row(FavoriteIconOnlyNotifier.smartKey(f.id), smartFolderIcon(f), f.title(l10n.tr),
                    on: f.enabled, set: (v) => unawaited(ref.read(smartFoldersProvider.notifier).setEnabled(f.id, v))),
              // Создать, изменить условия, удалить — на своём экране.
              ListTile(
                key: const ValueKey('favSmartFolders'),
                dense: true,
                minTileHeight: UiZoom.tap(context),
                leading: const Icon(AppIcons.tune),
                title: Text(l10n.tr('smartFoldersManage')),
                subtitle: Text(l10n.tr('smartFoldersManageHint')),
                trailing: const Icon(AppIcons.chevron_right),
                onTap: () {
                  final nav = Navigator.of(context);
                  nav.pop();
                  unawaited(openSmartFoldersScreen(nav));
                },
              ),
            ]),
            (l10n.tr('favoritesGroupApps'), [for (final q in appItems) quickRow(q)]),
          ]) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.m, Space.l, 0),
              child: Text(group, style: theme.textTheme.titleSmall),
            ),
            ...rows,
          ],
          const Divider(height: 16),
          // Порядок плиток (1.10.5).
          if (tilesNow.length > 1) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.s, 0),
              child: Row(children: [
                Expanded(
                  child: Text(l10n.tr('favoritesOrder'),
                      style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
                ),
                if (order.isNotEmpty)
                  TextButton(
                    onPressed: () => unawaited(ref.read(favoriteOrderProvider.notifier).reset()),
                    child: Text(l10n.tr('reset')),
                  ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text(l10n.tr('favoritesOrderHint'), style: theme.textTheme.bodySmall),
            ),
            ReorderableListView.builder(
              key: const ValueKey('favoritesOrderList'),
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              itemCount: tilesNow.length,
              // onReorder, а не onReorderItem: см. reorder_index.dart (Аврора).
              // ignore: deprecated_member_use
              onReorder: (from, to) {
                final keys = [for (final e in tilesNow) e.key];
                keys.insert(reorderTarget(from, to), keys.removeAt(from));
                unawaited(ref.read(favoriteOrderProvider.notifier).set(keys));
              },
              itemBuilder: (context, i) {
                final e = tilesNow[i];
                return ListTile(
                  key: ValueKey('favOrder_${e.key}'),
                  dense: true,
                  minTileHeight: UiZoom.tap(context),
                  leading: Icon(e.icon),
                  title: Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: ReorderableDragStartListener(
                    index: i,
                    child: const Padding(
                      padding: EdgeInsets.all(Space.s),
                      child: Icon(AppIcons.drag_handle),
                    ),
                  ),
                );
              },
            ),
            const Divider(height: 16),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.xs),
            child: Text(l10n.tr('favoritesFolders'),
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
            child: Text(l10n.tr('favoritesFoldersHint'), style: theme.textTheme.bodySmall),
          ),
          if (folders.isEmpty)
            Padding(
              padding: const EdgeInsets.all(Space.l),
              child: Text(l10n.tr('noFoldersYet')),
            ),
          for (final f in tree.roots) ...folderRows(f, 0),
          const SizedBox(height: Space.l),
        ],
      ),
    );
  }
}

/// Заголовок раздела меню: с 1.8.0 — синяя подпись (в высоком контрасте —
/// полоса на более тёмной подложке с тенью): разделы видны сразу, не
/// сливаются в один список.
class _DrawerBand extends StatelessWidget {
  final String title;
  final Widget? trailing;

  /// Тень вверх (полоса над прокручиваемым списком — «Избранное»,
  /// «Аккаунты») или вниз («Папки» над деревом папок). Постоянная (1.6.40,
  /// владельцу понравилась тень, которая раньше появлялась только иногда).
  final bool shadowUp;

  /// Сворачиваемый раздел (29.11.2026): касание подписи — свернуть или
  /// развернуть, справа — стрелка.
  final VoidCallback? onToggle;
  final bool collapsed;

  /// Раздел можно убрать из меню (2.7.17): долгое нажатие или правая
  /// кнопка мыши на заголовке — «Убрать из меню»; вернуть — в настройках.
  final VoidCallback? onHide;
  const _DrawerBand(
      {required this.title, this.trailing, this.shadowUp = false, this.onToggle, this.collapsed = false, this.onHide});

  @override
  Widget build(BuildContext context) {
    final hide = onHide;
    if (hide == null) return _content(context);
    return GestureDetector(
      onLongPress: () => _askHide(context, hide),
      onSecondaryTap: () => _askHide(context, hide),
      child: _content(context),
    );
  }

  Future<void> _askHide(BuildContext context, VoidCallback hide) async {
    final l10n = AppLocalizations.of(context);
    final box = context.findRenderObject() as RenderBox?;
    final ok = await showChoiceSheet<bool>(
      context,
      title: title,
      anchor: box == null || !box.hasSize ? null : box.localToGlobal(Offset.zero) & box.size,
      entries: [
        AppMenuEntry(
          value: true,
          label: l10n.tr('drawerHideSection'),
          icon: AppIcons.visibility_off,
          subtitle: l10n.tr('drawerHideSectionHint')
              .replaceAll('{path}', '${l10n.tr('settings')} → ${l10n.tr('setPanels')}'),
        ),
      ],
    );
    if (ok == true) {
      unawaited(HapticFeedback.selectionClick());
      hide();
    }
  }

  Widget _content(BuildContext context) {
    final toggle = onToggle;
    if (toggle == null) return _band(context, trailing);
    final l10n = AppLocalizations.of(context);
    final arrow = IconButton(
      tooltip: l10n.tr(collapsed ? 'expand' : 'collapse'),
      icon: TurnIcon(open: !collapsed,
          size: 20, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6)),
      onPressed: toggle,
    );
    return InkWell(
      onTap: toggle,
      // Диктору — стрелка с именем и состоянием: вся полоса вторым,
      // безымянным нажатием только мешала (27.12.2026).
      excludeFromSemantics: true,
      child: _band(
          context,
          Row(mainAxisSize: MainAxisSize.min, children: [
            ?trailing,
            Semantics(expanded: !collapsed, child: arrow),
          ])),
    );
  }

  Widget _band(BuildContext context, Widget? trailing) {
    final theme = Theme.of(context);
    // «Воздушный» вид (1.8.0, как Ogneliss Dialer): подпись раздела без
    // полосы и тени; над разделами под прокручиваемым деревом папок
    // («Избранное», «Аккаунты») — тонкая линия, граница частей меню.
    if (!OgnelissLook.of(context).outlined) {
      final band = SectionBand(title: title, trailing: trailing);
      if (!shadowUp) return band;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        Divider(height: 1, thickness: 1, color: theme.colorScheme.outlineVariant),
        band,
      ]);
    }
    final dark = theme.brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: dark ? 0.45 : 0.12),
          blurRadius: 6,
          offset: Offset(0, shadowUp ? -2 : 2),
        ),
      ]),
      child: SectionBand(title: title, trailing: trailing),
    );
  }
}

/// Расстановка папок одного уровня (1.6.10).
class _FolderOrderSheet extends ConsumerWidget {
  final String accountId;
  final String? parentId;
  const _FolderOrderSheet({required this.accountId, required this.parentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final folders = ref.watch(accountFoldersProvider(accountId)).value ?? const <FolderModel>[];
    final order = ref.watch(folderOrderProvider);
    final tree = _FolderTreeData.build(folders, const {}, order: order, accountId: accountId);
    final ids = {for (final f in folders) f.id};
    // Родитель вне списка (служебный корень ящика) — это корень дерева.
    final parent = parentId != null && ids.contains(parentId) ? parentId : null;
    final siblings = parent == null ? tree.roots : (tree.children[parent] ?? const <FolderModel>[]);
    final parentName = parent == null
        ? l10n.tr('folderRoot')
        : MailDrawer._localizedFolderName(folders.firstWhere((f) => f.id == parent), l10n);
    final custom = order.containsKey(FolderOrderNotifier.key(accountId, parent));
    final notifier = ref.read(folderOrderProvider.notifier);

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs),
              child: Row(children: [
                Expanded(child: Text(l10n.tr('folderReorder'), style: theme.textTheme.titleMedium)),
                HelpButton(title: l10n.tr('folderReorder'), text: l10n.tr('folderReorderHint')),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text(parentName,
                  style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
            ),
            Flexible(
              child: ReorderableListView.builder(
                shrinkWrap: true,
                buildDefaultDragHandles: false,
                itemCount: siblings.length,
                // onReorderItem появился в Flutter 3.41; pubspec допускает 3.38.
                // ignore: deprecated_member_use
                onReorder: (from, to) {
                  final list = [for (final f in siblings) f.id];
                  if (to > from) to -= 1;
                  final id = list.removeAt(from);
                  list.insert(to, id);
                  unawaited(notifier.set(accountId, parent, list));
                },
                itemBuilder: (ctx, i) {
                  final f = siblings[i];
                  return ListTile(
                    key: ValueKey(f.id),
                    leading: Icon(folderIconOf(f)),
                    title: Text(MailDrawer._localizedFolderName(f, l10n),
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    trailing: ReorderableDragStartListener(
                      index: i,
                      child: const Padding(
                        padding: EdgeInsets.all(Space.s),
                        child: Icon(AppIcons.drag_handle),
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
              child: Row(children: [
                TextButton.icon(
                  onPressed: custom ? () => unawaited(notifier.reset(accountId, parent)) : null,
                  icon: const Icon(AppIcons.sort_by_alpha, size: 18),
                  label: Text(l10n.tr('folderOrderDefault')),
                ),
                const Spacer(),
                FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.tr('done'))),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

/// Отказ сервера по-человечески (1.10.3): «Сервер отклонил удаление:
/// Backend error» вместо «Ошибка: [UNAVAILABLE] DELETE Backend error.
/// sc=LFtoD10d2Os0_…». Код ответа и служебный номер запроса — в журнале.
@visibleForTesting
String serverRefusalText(String lead, Object e) {
  var t = '$e'
      .replaceFirst(RegExp(r'^(Imap|Smtp|Pop)?Exception:\s*'), '')
      .replaceAll(RegExp(r'\[[A-Z-]+\]\s*'), '')
      .replaceAll(RegExp(r'\s*\bsc=\S+'), '')
      .replaceFirst(RegExp(r'^(DELETE|RENAME|CREATE)\s+', caseSensitive: false), '')
      .trim();
  if (t.endsWith('.')) t = t.substring(0, t.length - 1);
  return t.isEmpty ? lead : '$lead: $t';
}

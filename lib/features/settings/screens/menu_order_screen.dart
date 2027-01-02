// lib/features/settings/screens/menu_order_screen.dart
// «Порядок блоков» бокового меню (02.01.2027, docs/plan/SETTINGS_MALACHITE.md):
// ящики, разделы, папки и «Избранное» — в удобном порядке. У планшета и у
// компьютера порядок свой; на телефоне он один (ящики внизу, под большим
// пальцем), поэтому там экран говорит, что касается планшета. Сами ящики,
// папки и сервер не меняются.

import 'dart:async' show unawaited;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/reorder_index.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/navigation/app_bottom_bar.dart';
import '../../../widgets/ui/settings_group.dart';
import '../../../widgets/ui/unsaved_guard.dart';
import '../../mail/providers/drawer_prefs.dart';

class MenuOrderScreen extends ConsumerStatefulWidget {
  const MenuOrderScreen({super.key});

  @override
  ConsumerState<MenuOrderScreen> createState() => _MenuOrderScreenState();
}

class _MenuOrderScreenState extends ConsumerState<MenuOrderScreen> {
  final bool _desktop = AppBottomBar.desktopPlatform;
  late List<DrawerBlock> _saved = ref.read(drawerOrderProvider(_desktop));
  late List<DrawerBlock> _order = [..._saved];

  void _move(int from, int to) => setState(() => _order.insert(to, _order.removeAt(from)));

  Future<void> _save() async {
    await ref.read(drawerOrderProvider(_desktop).notifier).set(_order);
    if (!mounted) return;
    setState(() => _saved = [..._order]);
    Navigator.of(context).pop();
  }

  (IconData, String) _look(DrawerBlock b, AppLocalizations l10n) => switch (b) {
        DrawerBlock.boxes => (AppIcons.account_circle, l10n.tr('accounts')),
        DrawerBlock.sections => (AppIcons.dashboard, l10n.tr('sectionModules')),
        DrawerBlock.folders => (AppIcons.folder, l10n.tr('folders')),
        DrawerBlock.favorites => (AppIcons.star, l10n.tr('favorites')),
      };

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return UnsavedGuard(
      isDirty: () => !listEquals(_order, _saved),
      child: Scaffold(
        appBar: TextScaleCapBar(child: AppBar(
          title: BarTitle(l10n.tr('orderTitle')),
          actions: [
            IconButton(
              key: const ValueKey('menu_order_save'),
              tooltip: l10n.tr('save'),
              icon: const Icon(AppIcons.check),
              onPressed: listEquals(_order, _saved) ? null : () => unawaited(_save()),
            ),
          ],
        )),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
          children: [
            SettingsSectionTitle(l10n.tr(_desktop ? 'orderDesktop' : 'orderTablet')),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.s),
              child: Text(l10n.tr('orderHint')),
            ),
            SettingsGroup(children: [
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                // onReorderItem — во Flutter 3.44+ (core/utils/reorder_index.dart).
                // ignore: deprecated_member_use
                onReorder: (from, to) => _move(from, reorderTarget(from, to)),
                children: [for (final (i, b) in _order.indexed) _row(i, b, l10n)],
              ),
            ]),
            SettingsGroup(children: [
              SettingsItem(
                key: const ValueKey('menu_order_default'),
                icon: AppIcons.restart_alt,
                title: l10n.tr('folderOrderDefault'),
                trailing: const SizedBox.shrink(),
                onTap: listEquals(_order, DrawerOrderNotifier.standard)
                    ? null
                    : () => setState(() => _order = [...DrawerOrderNotifier.standard]),
              ),
            ]),
          ],
        ),
      ),
    );
  }

  Widget _row(int i, DrawerBlock b, AppLocalizations l10n) {
    final (icon, title) = _look(b, l10n);
    final place = l10n.tr('triageProgress').replaceAll('{n}', '${i + 1}').replaceAll('{total}', '${_order.length}');
    return Material(
      key: ValueKey('menu_order_${b.name}'),
      type: MaterialType.transparency,
      child: ListTile(
        leading: Icon(icon),
        // Место — вслух: «Папки, 2 из 4».
        title: Text(title, semanticsLabel: '$title, $place'),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          IconButton(
            key: ValueKey('menu_order_up_${b.name}'),
            tooltip: l10n.tr('moveUp'),
            icon: const Icon(AppIcons.arrow_upward),
            onPressed: i == 0 ? null : () => _move(i, i - 1),
          ),
          IconButton(
            key: ValueKey('menu_order_down_${b.name}'),
            tooltip: l10n.tr('moveDown'),
            icon: const Icon(AppIcons.arrow_downward),
            onPressed: i == _order.length - 1 ? null : () => _move(i, i + 1),
          ),
          ReorderableDragStartListener(
            index: i,
            child: const Padding(padding: EdgeInsets.all(Space.s), child: Icon(AppIcons.drag_handle)),
          ),
        ]),
      ),
    );
  }
}

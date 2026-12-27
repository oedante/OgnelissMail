// lib/widgets/common/icon_row.dart
// Разделы приложения рядом значков (26.12.2026, решение владельца): плитки
// занимали в боковом меню два-три ряда, и папок было видно две-три. Название
// раздела — в подсказке (наведение, удержание) и для экранного чтения.
//
// Не помещаются в один ряд — второй ряд, а не прокрутка вбок: иначе часть
// разделов не видна. Подписей нет, поэтому крупный шрифт ряд не меняет.

import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import 'tile_grid.dart' show TileItem;

class IconRow extends StatelessWidget {
  final List<TileItem> items;
  const IconRow({super.key, required this.items});

  static const _cell = 48.0;

  /// Узкая панель компьютера: чуть теснее, зато одним рядом.
  static const _tight = 44.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
      child: LayoutBuilder(builder: (context, c) {
        final tight = items.length * _tight <= c.maxWidth;
        final fit = (c.maxWidth / (tight ? _tight : _cell)).floor().clamp(1, 12);
        // В одном ряду — во всю ширину; в нескольких — столбцами.
        final rows = (items.length / fit).ceil();
        final cols = rows <= 1 ? items.length : (items.length / rows).ceil();
        if (cols == 0) return const SizedBox.shrink();
        return Wrap(children: [
          for (final t in items)
            SizedBox(
              key: ValueKey('tile_${t.id}'),
              width: c.maxWidth / cols,
              height: _cell,
              child: Semantics(
                button: true,
                selected: t.selected,
                label: t.label,
                excludeSemantics: true,
                onTap: t.onTap,
                child: Tooltip(
                  message: t.label,
                  child: InkResponse(
                    onTap: t.onTap,
                    radius: _cell / 2,
                    child: Icon(t.icon, size: 24, color: t.selected ? scheme.primary : scheme.onSurfaceVariant),
                  ),
                ),
              ),
            ),
        ]);
      }),
    );
  }
}

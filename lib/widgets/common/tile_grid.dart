// lib/widgets/common/tile_grid.dart
//
// Плитки в духе «Пуска» Windows 10 (1.10.2, просьба владельца 02.11.2026:
// «Избранное панелями… такой подход где-то ещё пригодится»). Сетка из
// четырёх колонок (на широком экране — больше); плитка «только значок»
// занимает одну клетку, «значок с подписью» — две. Плоские, со скруглением
// 8 dp, без теней: спокойный деловой вид. Выбранная — цветом выбора темы.
// Число (непрочитанные) — в правом верхнем углу. Следующая плитка не
// поместилась — широкие плитки ряда занимают его до края, дыр в сетке нет;
// последний ряд заканчивается, где закончился (27.12.2026).

import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import 'quick_long_press.dart' show secondaryAsHold;
import '../../core/theme/app_theme.dart';
import '../../core/theme/ogneliss_look.dart';

class TileItem {
  /// Ключ (для настроек и тестов).
  final String id;
  final IconData icon;
  final String label;
  final bool iconOnly;
  final int? count;
  final Color? countColor;
  final bool selected;

  /// Приглушённо (например, у папки выключены уведомления).
  final bool muted;
  final VoidCallback? onTap;

  /// Удержание — с местом плитки на экране (карточка действий над ней).
  final void Function(Rect? anchor)? onLongPressAt;

  const TileItem({
    required this.id,
    required this.icon,
    required this.label,
    this.iconOnly = false,
    this.count,
    this.countColor,
    this.selected = false,
    this.muted = false,
    this.onTap,
    this.onLongPressAt,
  });
}

class TileGrid extends StatelessWidget {
  final List<TileItem> items;

  /// Ширина клетки, по которой считается число колонок (не меньше 4).
  final double minCell;
  final double gap;
  final double height;
  final EdgeInsetsGeometry padding;

  const TileGrid({
    super.key,
    required this.items,
    this.minCell = 58,
    this.gap = 6,
    this.height = 56,
    this.padding = const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.s),
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        var cols = ((w + gap) / (minCell + gap)).floor();
        if (cols < 4) cols = 4;
        var rows = _rows(items, cols);
        // Одинокая плитка в последнем ряду — на колонку меньше, если рядов от
        // этого не прибавится.
        if (cols > 4 && rows.length > 1 && rows.last.length == 1) {
          final fewer = _rows(items, cols - 1);
          if (fewer.length == rows.length && fewer.last.length > 1) {
            rows = fewer;
            cols--;
          }
        }
        final cell = (w - gap * (cols - 1)) / cols;
        // Крупный шрифт — плитка выше: подпись с числом обрезалась снизу.
        // Высота одна на всю сетку, чтобы ряды не рвались.
        final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
        final h = height + (scale > 1 ? 14 * (scale - 1) : 0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: gap,
          children: [
            for (final (i, row) in rows.indexed)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: gap,
                children: [
                  for (final wide in [
                    cell * 2 + gap + (i < rows.length - 1 || i == 0 ? _spare(row, cols) * (cell + gap) : 0),
                  ])
                    for (final t in row)
                      SizedBox(
                        key: ValueKey('tile_${t.id}'),
                        width: t.iconOnly ? cell : wide,
                        height: h,
                        child: _Tile(item: t),
                      ),
                ],
              ),
          ],
        );
      }),
    );
  }

  static int _span(TileItem t) => t.iconOnly ? 1 : 2;

  /// Плитки по рядам, в своём порядке.
  static List<List<TileItem>> _rows(List<TileItem> items, int cols) {
    final rows = <List<TileItem>>[];
    var used = cols;
    for (final t in items) {
      if (used + _span(t) > cols) {
        rows.add([]);
        used = 0;
      }
      rows.last.add(t);
      used += _span(t);
    }
    return rows;
  }

  /// Сколько свободных клеток ряда приходится на каждую его широкую плитку.
  static double _spare(List<TileItem> row, int cols) {
    final wide = row.where((t) => !t.iconOnly).length;
    return wide == 0 ? 0 : (cols - row.fold(0, (n, t) => n + _span(t))) / wide;
  }
}

class _Tile extends StatelessWidget {
  final TileItem item;
  const _Tile({required this.item});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final t = item;
    final fg = t.selected
        ? scheme.primary
        : t.muted
            ? AppColors.mutedOn(theme)
            : scheme.onSurface.withValues(alpha: 0.85);
    final bg = t.selected ? scheme.secondaryContainer : scheme.surfaceContainerHigh;
    final n = t.count ?? 0;
    final badge = n <= 0
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            constraints: const BoxConstraints(minWidth: 18),
            decoration: BoxDecoration(
              color: t.countColor ?? scheme.primary,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              n > 999 ? '999+' : '$n',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                  color: t.countColor == null ? scheme.onPrimary : Colors.white, fontWeight: FontWeight.w600),
            ),
          );
    // Как плитки «Пуска» Windows 10: у широкой — значок слева вверху, число
    // справа вверху, подпись внизу одной строкой; у маленькой — значок в
    // центре, число в углу. Подпись в две строки рядом со значком рвала
    // слова на узкой плитке («Проект-ы»).
    final content = t.iconOnly
        ? Center(child: Icon(t.icon, size: 24, color: fg, fill: t.selected ? 1 : 0))
        : Padding(
            padding: const EdgeInsets.fromLTRB(Space.s + 2, Space.s - 2, Space.s, Space.s - 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(children: [
                  Icon(t.icon, size: 20, color: fg, fill: t.selected ? 1 : 0),
                  const Spacer(),
                  ?badge,
                ]),
                Text(
                  t.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: fg,
                    height: 1.1,
                    fontWeight: t.selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          );
    final VoidCallback? hold = t.onLongPressAt == null
        ? null
        : () {
            final box = context.findRenderObject() as RenderBox?;
            final rect = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
            t.onLongPressAt!(rect);
          };
    final tile = Material(
      color: bg,
      // Высокий контраст: фон плитки не виден — рамка.
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: OgnelissLook.of(context).outlined ? BorderSide(color: scheme.outline) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: t.onTap,
        onLongPress: hold,
        // Правая кнопка мыши — то же меню, что удержание (14.11.2026).
        onSecondaryTapUp: secondaryAsHold(hold),
        child: Stack(
          children: [
            Positioned.fill(child: content),
            if (badge != null && t.iconOnly) Positioned(top: 3, right: 3, child: badge),
          ],
        ),
      ),
    );
    // Только значок — подпись в подсказке и для TalkBack/VoiceOver.
    return Semantics(
      button: true,
      selected: t.selected,
      label: n > 0 ? '${t.label}, $n' : t.label,
      excludeSemantics: true,
      // Без действия плитки не находили управление переключателем и голосом.
      onTap: t.onTap,
      onLongPress: hold,
      child: t.iconOnly ? Tooltip(message: t.label, child: tile) : tile,
    );
  }
}

// lib/widgets/common/tile_grid.dart
//
// Плитки в духе «Пуска» Windows 10 (1.10.2, просьба владельца 02.11.2026:
// «Избранное панелями… такой подход где-то ещё пригодится»). Сетка из
// четырёх колонок (на широком экране — больше); плитка «только значок»
// занимает одну клетку, «значок с подписью» — две. Плоские, со скруглением
// 8 dp, без теней: спокойный деловой вид. Выбранная — цветом выбора темы.
// Число (непрочитанные) — в правом верхнем углу. Колонок — чётное число, все
// широкие плитки одной длины (владелец 27.12.2026: «панели разные по длине»;
// в пять колонок две широкие не вставали, и ряды растягивались по-разному).
// Одна клетка в конце ряда свободна — её занимает следующая маленькая плитка.

import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import 'quick_long_press.dart' show secondaryAsHold;
import 'ui_zoom.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ogneliss_look.dart';
import '../ui/fit_label.dart';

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
        cols = cols < 4 ? 4 : cols - cols % 2;
        final cell = (w - gap * (cols - 1)) / cols;
        // Крупный шрифт, и подпись в плитку не помещается («Непрочи…») —
        // плитки с подписью во всю ширину, списком (ревью 01.01.2027, UI-05).
        final list = _needsList(context, cell * 2 + gap);
        final rows = _rows(items, cols, list: list);
        // Крупный шрифт — плитка выше: подпись с числом обрезалась снизу.
        // Высота одна на всю сетку, чтобы ряды не рвались.
        final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
        final h = height + (scale > 1 ? 18 * (scale - 1) : 0);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: gap,
          children: [
            for (final row in rows)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: gap,
                children: [
                  for (final t in row)
                    SizedBox(
                      key: ValueKey('tile_${t.id}'),
                      width: t.iconOnly ? cell : list ? w : cell * 2 + gap,
                      height: list && !t.iconOnly ? null : h,
                      child: _Tile(item: t, line: list),
                    ),
                ],
              ),
          ],
        );
      }),
    );
  }

  bool _needsList(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    if (scaler.scale(12) <= 12 * 1.3) return false;
    final style = Theme.of(context).textTheme.labelMedium;
    for (final t in items) {
      if (t.iconOnly) continue;
      final p = TextPainter(
          text: TextSpan(text: t.label, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 1)
        ..layout();
      final wide = p.width > width - Space.s * 2 - 2;
      p.dispose();
      if (wide) return true;
    }
    return false;
  }

  static int _span(TileItem t, int cols, bool list) => t.iconOnly ? 1 : list ? cols : 2;

  /// Плитки по рядам, в своём порядке; в свободную клетку ряда — ближайшая
  /// следующая маленькая.
  static List<List<TileItem>> _rows(List<TileItem> items, int cols, {bool list = false}) {
    final rows = <List<TileItem>>[];
    var used = cols;
    final left = [...items];
    while (left.isNotEmpty) {
      var at = 0;
      if (used + _span(left.first, cols, list) > cols) {
        final small = used < cols ? left.indexWhere((t) => t.iconOnly) : -1;
        if (small >= 0) {
          at = small;
        } else {
          rows.add([]);
          used = 0;
        }
      }
      final t = left.removeAt(at);
      rows.last.add(t);
      used += _span(t, cols, list);
    }
    return rows;
  }
}

class _Tile extends StatelessWidget {
  final TileItem item;

  /// Строкой списка: значок, подпись до двух строк, число.
  final bool line;
  const _Tile({required this.item, this.line = false});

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
    // Белые на фоне меню, как карточки экранов (концепция «Малахит»).
    final bg = t.selected ? scheme.secondaryContainer : AppColors.cardFill(context);
    final n = t.count ?? 0;
    final badge = n <= 0
        ? null
        : Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            constraints: const BoxConstraints(minWidth: 18),
            decoration: BoxDecoration(
              color: t.countColor ?? scheme.primary,
              borderRadius: Radii.capsuleAll(18),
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
        : line
            ? ConstrainedBox(
                constraints: BoxConstraints(minHeight: UiZoom.tap(context)),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.s),
                  child: Row(children: [
                    Icon(t.icon, size: 20, color: fg, fill: t.selected ? 1 : 0),
                    const SizedBox(width: Space.m),
                    Expanded(
                      child: Text(t.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium
                              ?.copyWith(color: fg, fontWeight: t.selected ? FontWeight.w600 : FontWeight.w500)),
                    ),
                    if (badge != null) ...[const SizedBox(width: Space.s), badge],
                  ]),
                ),
              )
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
                FitLabel(
                  t.label,
                  maxLines: 1,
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
        borderRadius: Radii.smallAll,
        side: OgnelissLook.of(context).outlined ? BorderSide(color: scheme.outline) : BorderSide.none,
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: t.onTap,
        onLongPress: hold,
        // Правая кнопка мыши — то же меню, что удержание (14.11.2026).
        onSecondaryTapUp: secondaryAsHold(hold),
        child: line && !t.iconOnly
            ? content
            : Stack(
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

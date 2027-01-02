// lib/widgets/ui/filter_pills.dart
// Быстрые фильтры строкой — «Все · Непрочитанные · С файлами» (концепция
// «Малахит», docs/design/MALACHITE.md): выбранный — цвета темы с галочкой,
// остальные — белые овалы на фоне экрана, без рамок. Общий вид для ленты и
// контактов.

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ogneliss_look.dart';
import '../../core/theme/tokens.dart';
import '../common/ui_zoom.dart';

/// Один фильтр строки [FilterPills].
typedef FilterPillItem<T> = ({T value, String label});

class FilterPills<T> extends StatelessWidget {
  final List<FilterPillItem<T>> items;
  final T selected;
  final ValueChanged<T> onSelected;

  /// Поля строки слева и справа.
  final double edge;

  const FilterPills({
    super.key,
    required this.items,
    required this.selected,
    required this.onSelected,
    this.edge = Space.m,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
        height: UiZoom.tap(context),
        child: ListView(
          scrollDirection: Axis.horizontal,
          // Без полей сверху и снизу: нажать можно по всей высоте строки.
          padding: EdgeInsets.symmetric(horizontal: edge),
          children: [
            for (final i in items)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: Space.s),
                child: _Pill(
                  key: ValueKey('pill_${i.value is Enum ? (i.value as Enum).name : i.value}'),
                  label: i.label,
                  selected: i.value == selected,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    onSelected(i.value);
                  },
                ),
              ),
          ],
        ),
      );
}

class _Pill extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;
  const _Pill({super.key, required this.label, required this.selected, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected ? scheme.onPrimary : scheme.onSurface;
    final outlined = OgnelissLook.of(context).outlined;
    final shape = Radii.capsuleShape;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        customBorder: shape,
        onTap: onTap,
        child: Center(
          child: Ink(
            height: 36,
            padding: EdgeInsets.symmetric(horizontal: selected ? Space.m : Space.l),
            decoration: ShapeDecoration(
              color: selected ? scheme.primary : AppColors.cardFill(context),
              shape: outlined ? Radii.capsuleShape.copyWith(side: BorderSide(color: scheme.outline)) : shape,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (selected) ...[
                Icon(AppIcons.check, size: 16, color: fg),
                const SizedBox(width: Space.xs + Space.xxs),
              ],
              Text(label,
                  maxLines: 1,
                  style: theme.textTheme.labelLarge?.copyWith(color: fg, fontWeight: FontWeight.w500)),
            ]),
          ),
        ),
      ),
    );
  }
}

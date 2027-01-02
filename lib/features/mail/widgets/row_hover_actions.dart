// lib/features/mail/widgets/row_hover_actions.dart
//
// Быстрые кнопки строки письма при наведении мыши (1.10.5, по образцу
// Outlook, планшет и компьютер): удалить, в архив, прочитано, флажок —
// поверх правого края строки, на месте даты. На сенсорном экране наведения
// нет — строка как прежде (действия — свайпом и удержанием). Стилус у экрана
// Android тоже сообщает о наведении — кнопки появлялись под пером на
// телефоне (26.12.2026, отзыв на форуме), поэтому — только мышь и тачпад.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/tokens.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import '../../../widgets/ui/motion_widgets.dart';

/// Наведение мышью или тачпадом; стилус и палец — нет.
bool isMouseHover(PointerDeviceKind kind) =>
    kind == PointerDeviceKind.mouse || kind == PointerDeviceKind.trackpad;

class RowHoverAction {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool selected;
  final Color? color;
  const RowHoverAction(this.icon, this.tooltip, this.onTap, {this.selected = false, this.color});
}

class RowHoverActions extends StatefulWidget {
  final Widget child;
  final List<RowHoverAction> actions;

  /// Выключено (режим выбора писем) — только строка.
  final bool enabled;

  const RowHoverActions({super.key, required this.child, required this.actions, this.enabled = true});

  @override
  State<RowHoverActions> createState() => _RowHoverActionsState();
}

class _RowHoverActionsState extends State<RowHoverActions> {
  bool _hover = false;

  @override
  void didUpdateWidget(covariant RowHoverActions old) {
    super.didUpdateWidget(old);
    if (!widget.enabled) _hover = false;
  }

  @override
  Widget build(BuildContext context) {
    final on = widget.enabled && widget.actions.isNotEmpty;
    final scheme = Theme.of(context).colorScheme;
    // Обёртка одна и та же и в режиме выбора (08.12.2026). Раньше выключенная
    // строка отдавалась без MouseRegion и Stack — строка письма строилась
    // заново, и её распознаватели жестов пропадали посреди жеста: удержание
    // портрета включало выбор, а палец, ведущий выбор дальше, уже ничего не
    // отмечал (выбор проведением не работал с 1.10.5).
    return MouseRegion(
      onEnter: on
          ? (e) {
              if (isMouseHover(e.kind)) setState(() => _hover = true);
            }
          : null,
      onExit: on
          ? (_) {
              if (_hover) setState(() => _hover = false);
            }
          : null,
      child: Stack(children: [
        widget.child,
        if (on && _hover)
          Positioned(
            top: Space.xs,
            right: Space.s,
            child: Material(
              color: scheme.surfaceContainerHighest,
              shape: RoundedRectangleBorder(
                borderRadius: Radii.chipAll,
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                for (final a in widget.actions)
                  IconButton(
                    tooltip: a.tooltip,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(width: 34, height: 34),
                    padding: EdgeInsets.zero,
                    iconSize: 18,
                    icon: FillIcon(a.icon, on: a.selected, color: a.color, offColor: scheme.onSurfaceVariant),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      a.onTap();
                    },
                  ),
              ]),
            ),
          ),
      ]),
    );
  }
}

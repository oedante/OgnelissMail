// lib/core/theme/field_border.dart
// Рамка поля ввода по состоянию (26.12.2026). Обычное поле — плашка без
// рамки ([borderSide]), активное — рамка цвета темы, с ошибкой — красная.
//
// Именно `border`, а не `focusedBorder` темы: тот достался бы и полям без
// рамки (`InputBorder.none`) — тексту письма, поиску, теме.

import 'package:material_ui/material_ui.dart';

class FieldBorder extends OutlineInputBorder implements WidgetStateProperty<InputBorder> {
  final Color focus;
  final Color error;

  const FieldBorder({
    required this.focus,
    required this.error,
    super.borderSide = BorderSide.none,
    super.borderRadius,
    super.gapPadding,
  });

  @override
  InputBorder resolve(Set<WidgetState> states) {
    final focused = states.contains(WidgetState.focused);
    final side = states.contains(WidgetState.disabled)
        ? borderSide
        : states.contains(WidgetState.error)
            ? BorderSide(color: error, width: focused ? 2 : 1)
            : focused
                ? BorderSide(color: focus, width: 2)
                : borderSide;
    return OutlineInputBorder(borderSide: side, borderRadius: borderRadius, gapPadding: gapPadding);
  }

  @override
  FieldBorder copyWith({BorderSide? borderSide, BorderRadius? borderRadius, double? gapPadding}) => FieldBorder(
        focus: focus,
        error: error,
        borderSide: borderSide ?? this.borderSide,
        borderRadius: borderRadius ?? this.borderRadius,
        gapPadding: gapPadding ?? this.gapPadding,
      );

  @override
  bool operator ==(Object other) => super == other && other is FieldBorder && other.focus == focus && other.error == error;

  @override
  int get hashCode => Object.hash(super.hashCode, focus, error);
}

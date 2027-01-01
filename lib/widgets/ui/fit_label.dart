// lib/widgets/ui/fit_label.dart
// Подпись в узком месте (проверка языков 01.01.2027): длинное слово чуть
// уменьшается, а не рвётся посередине («Almacenami-ento») и не обрезается.
// Несколько слов — переносятся по словам.

import 'package:material_ui/material_ui.dart';

class FitLabel extends StatelessWidget {
  final String text;
  final TextStyle? style;

  /// Сколько строк можно занять; 1 — подпись всегда одной строкой.
  final int maxLines;

  const FitLabel(this.text, {super.key, this.style, this.maxLines = 2});

  @override
  Widget build(BuildContext context) {
    if (maxLines > 1 && text.trim().contains(RegExp(r'\s'))) {
      return Text(text, maxLines: maxLines, overflow: TextOverflow.ellipsis, style: style);
    }
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(text, maxLines: 1, style: style),
    );
  }
}

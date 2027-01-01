// lib/widgets/ui/letter_index.dart
// Алфавитный указатель у края списка (владелец 01.01.2027: «он очень
// короткий»): буквы занимают всю высоту списка до нижней панели; можно
// коснуться буквы или провести по указателю пальцем. Букв больше, чем
// помещается, — часть заменена точками, палец попадает и в них.

import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/tokens.dart';
import '../common/ui_zoom.dart';

class LetterIndex extends StatefulWidget {
  final List<String> letters;

  /// Выбрали букву; [dragging] — ведут пальцем: список идёт следом сразу.
  final void Function(String letter, {required bool dragging}) onPick;

  const LetterIndex({super.key, required this.letters, required this.onPick});

  /// Больше этого буквы не раздвигаются: у трёх букв указатель во весь экран
  /// выглядел бы случайными метками.
  static const maxStep = 44.0;
  static const _minStep = 15.0;

  @override
  State<LetterIndex> createState() => _LetterIndexState();
}

class _LetterIndexState extends State<LetterIndex> {
  String? _last;

  void _at(double y, double step) {
    final i = (y / step).floor().clamp(0, widget.letters.length - 1);
    final letter = widget.letters[i];
    if (letter == _last) return;
    _last = letter;
    HapticFeedback.selectionClick().ignore();
    widget.onPick(letter, dragging: true);
  }

  @override
  Widget build(BuildContext context) {
    final letters = widget.letters;
    final theme = Theme.of(context);
    final pad = MediaQuery.paddingOf(context);
    return SizedBox(
      width: UiZoom.tap(context, 28),
      child: Padding(
        padding: EdgeInsets.only(top: Space.xs, bottom: pad.bottom + Space.s),
        child: letters.isEmpty
            ? null
            : LayoutBuilder(builder: (context, c) {
                final step = math.min(LetterIndex.maxStep, c.maxHeight / letters.length);
                // Каждая k-я буква, между ними — точки.
                final every = math.max(1, (LetterIndex._minStep / step).ceil());
                final size = math.min(13.0, step * every * 0.72);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (d) => _at(d.localPosition.dy, step),
                  onVerticalDragUpdate: (d) => _at(d.localPosition.dy, step),
                  onVerticalDragEnd: (_) => _last = null,
                  onVerticalDragCancel: () => _last = null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final (i, l) in letters.indexed)
                        SizedBox(
                          height: step,
                          child: Semantics(
                            button: true,
                            label: l,
                            excludeSemantics: true,
                            onTap: () => widget.onPick(l, dragging: false),
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => widget.onPick(l, dragging: false),
                              child: OverflowBox(
                                maxHeight: math.max(step, size * 1.4),
                                child: Center(
                                  child: Text(
                                    i % every == 0 ? l : (i % every == every ~/ 2 ? '·' : ''),
                                    // Размер задаёт высота списка, а не шрифт телефона.
                                    textScaler: TextScaler.noScaling,
                                    style: TextStyle(
                                        fontSize: size,
                                        height: 1,
                                        fontWeight: FontWeight.w600,
                                        color: theme.colorScheme.primary),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              }),
      ),
    );
  }
}

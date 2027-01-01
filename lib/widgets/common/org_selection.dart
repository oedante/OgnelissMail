// lib/widgets/common/org_selection.dart
//
// Текст письма, вложения и встречи, который можно выделить и скопировать, —
// с учётом запрета организации (MDM block_copy, managed_config.dart).
// Ревизия 2027, этап 2: запрет действовал в письмах с оформлением, а письмо
// простым текстом, текстовое вложение и таблица оставались с выделением.
//
// На экранах почты, календаря и архива — только эти элементы вместо
// SelectionArea и SelectableText; следит test/unit/org_selection_test.dart.

import 'package:material_ui/material_ui.dart';

import '../../services/security/managed_config.dart';

/// [SelectionArea], а с запретом копирования — просто [child].
class LetterSelectionArea extends StatelessWidget {
  final Widget child;
  const LetterSelectionArea({super.key, required this.child});

  @override
  Widget build(BuildContext context) => ManagedPolicy.current.blockCopy ? child : SelectionArea(child: child);
}

/// [SelectableText], а с запретом копирования — [Text] того же вида.
class LetterText extends StatelessWidget {
  final String? text;
  final TextSpan? span;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;

  const LetterText(String this.text, {super.key, this.style, this.textAlign, this.maxLines}) : span = null;

  const LetterText.rich(TextSpan this.span, {super.key, this.style, this.textAlign, this.maxLines}) : text = null;

  @override
  Widget build(BuildContext context) {
    final noCopy = ManagedPolicy.current.blockCopy;
    final s = span;
    if (s != null) {
      return noCopy
          ? Text.rich(s, style: style, textAlign: textAlign, maxLines: maxLines)
          : SelectableText.rich(s, style: style, textAlign: textAlign, maxLines: maxLines);
    }
    return noCopy
        ? Text(text!, style: style, textAlign: textAlign, maxLines: maxLines)
        : SelectableText(text!, style: style, textAlign: textAlign, maxLines: maxLines);
  }
}

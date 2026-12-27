// lib/widgets/ui/numbered_steps.dart
// Пошаговое пояснение: номер, текст шага и, если нужно, кнопка со ссылкой.
// Вместо абзаца, где несколько действий идут подряд (27.12.2026).

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';

class NumberedStep {
  final String text;
  final String? actionLabel;
  final VoidCallback? onAction;

  const NumberedStep(this.text, {this.actionLabel, this.onAction});
}

class NumberedSteps extends StatelessWidget {
  final List<NumberedStep> steps;

  const NumberedSteps({super.key, required this.steps});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in steps.indexed)
          Padding(
            padding: EdgeInsets.only(top: i == 0 ? 0 : Space.s),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: Space.xl,
                  child: Text('${i + 1}.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: theme.colorScheme.primary,
                      )),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.text, style: theme.textTheme.bodyMedium),
                      if (s.actionLabel != null)
                        TextButton.icon(
                          // Край кнопки — по тексту шага.
                          style: TextButton.styleFrom(padding: const EdgeInsetsDirectional.only(end: Space.m)),
                          icon: const Icon(AppIcons.open_in_new, size: 18),
                          label: Text(s.actionLabel!),
                          onPressed: s.onAction,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

// lib/widgets/ui/search_decoration.dart
// Поле поиска — одинаковое на всех экранах (концепция «Малахит»,
// docs/design/MALACHITE.md): овал с лупой слева и крестиком справа.

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';

/// Вид поля поиска. [onClear] — крестик (null — поле пустое, крестика нет).
InputDecoration searchDecoration(BuildContext context, {required String hint, VoidCallback? onClear}) {
  final theme = Theme.of(context).inputDecorationTheme;
  final shape = Radii.capsuleAll(Sizes.tapTarget);
  InputBorder? round(InputBorder? b) => b is OutlineInputBorder ? b.copyWith(borderRadius: shape) : b;
  return InputDecoration(
    hintText: hint,
    isDense: true,
    prefixIcon: const Icon(AppIcons.search),
    border: round(theme.border),
    enabledBorder: round(theme.enabledBorder),
    focusedBorder: round(theme.focusedBorder),
    suffixIcon: onClear == null
        ? null
        : IconButton(
            tooltip: AppLocalizations.of(context).tr('clear'),
            icon: const Icon(AppIcons.close, size: 20),
            onPressed: onClear,
          ),
  );
}

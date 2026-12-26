// lib/widgets/ui/unsaved_guard.dart
// «Выйти без сохранения?» — один вопрос для всех редакторов (26.12.2026).
// Жест «Назад», касание мимо шторки и смахивание вниз закрывали встречу,
// задачу, проект, контакт или подпись молча, и набранное пропадало.
//
// Кнопки «Отмена» и «Сохранить» закрывают экран через Navigator.pop — их
// вопрос не касается: человек уже выбрал.

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import 'confirm_dialog.dart';

/// true — выйти, введённое не нужно.
Future<bool> confirmLeaveUnsaved(BuildContext context) {
  final l10n = AppLocalizations.of(context);
  return confirmDestructive(
    context,
    title: l10n.tr('unsavedTitle'),
    message: l10n.tr('unsavedBody'),
    action: l10n.tr('unsavedLeave'),
  );
}

class UnsavedGuard extends StatelessWidget {
  /// Есть ли что терять — спрашивается при каждой перерисовке.
  final bool Function() isDirty;

  /// Поля ввода, которые не вызывают setState экрана: без них на iPhone
  /// жест «Назад» сработал бы раньше, чем экран узнал о правке.
  final Listenable? listenable;
  final Widget child;

  const UnsavedGuard({super.key, required this.isDirty, this.listenable, required this.child});

  @override
  Widget build(BuildContext context) {
    final fields = listenable;
    if (fields == null) return _scope(context, child);
    return ListenableBuilder(listenable: fields, child: child, builder: (ctx, c) => _scope(ctx, c!));
  }

  Widget _scope(BuildContext context, Widget child) => PopScope<Object?>(
        canPop: !isDirty(),
        onPopInvokedWithResult: (didPop, _) async {
          if (didPop) return;
          final nav = Navigator.of(context);
          if (!isDirty() || await confirmLeaveUnsaved(context)) {
            if (nav.mounted) nav.pop();
          }
        },
        child: child,
      );
}

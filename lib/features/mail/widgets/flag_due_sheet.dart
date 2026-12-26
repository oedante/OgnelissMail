// lib/features/mail/widgets/flag_due_sheet.dart
// «Флаг» — одной кнопкой со сроком (2.7.5, замечание владельца 28.11.2026:
// «флаг и срок флага можно объединить»): сегодня, завтра, на этой неделе,
// на следующей неделе, без даты, своя дата и время (26.12.2026, просьба на
// форуме); «Снять флажок» — если флажок стоит. Одно
// меню для экрана письма, карточки по удержанию в ленте и панели команд
// широкого экрана.

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../data/models/email_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/control_service.dart' show ControlState;
import '../../../services/mail/flag_due.dart';
import '../../../widgets/ui/action_sheet.dart';
import '../../../widgets/ui/wheel_pickers.dart' show showWheelDateTimePicker;

/// Выбор флажка: поставить со сроком [due] (своя дата и время — [at]) или
/// снять ([flagged] = false).
typedef FlagChoice = ({bool flagged, FlagDue due, DateTime? at});

/// Меню флажка письма; null — закрыли.
Future<FlagChoice?> pickFlagDue(BuildContext context, EmailModel email) async {
  final l10n = AppLocalizations.of(context);
  final own = email.controlState == ControlState.none;
  final hasDue = email.isFlagged && email.followUpAt != null && own;
  String? sub(FlagDue d) {
    final at = FlagDues.atFor(d);
    if (at == null) return null;
    // «Завтра» под «Завтра» ничего не говорит — там день.
    return d == FlagDue.tomorrow ? DateFormat('EEE, d MMM', l10n.localeCode).format(at) : FlagDues.label(at, l10n);
  }

  final picked = await showActionSheet<String>(
    context,
    title: l10n.tr('flagDueTitle'),
    leading: const Icon(AppIcons.flag),
    items: [
      ActionSheetItem(icon: AppIcons.today, label: l10n.tr('flagToday'), value: 'today'),
      ActionSheetItem(icon: AppIcons.event, label: l10n.tr('flagTomorrow'), subtitle: sub(FlagDue.tomorrow), value: 'tomorrow'),
      ActionSheetItem(icon: AppIcons.date_range, label: l10n.tr('flagThisWeek'), subtitle: sub(FlagDue.thisWeek), value: 'week'),
      ActionSheetItem(icon: AppIcons.next_week, label: l10n.tr('flagNextWeek'), subtitle: sub(FlagDue.nextWeek), value: 'next'),
      ActionSheetItem(
          icon: AppIcons.edit_calendar,
          label: l10n.tr('laterPick'),
          subtitle: hasDue ? FlagDues.label(email.followUpAt!, l10n) : null,
          value: 'pick'),
      ActionSheetItem(icon: AppIcons.flag, label: l10n.tr('flagNoDate'), value: 'none',
          checked: email.isFlagged && own && !hasDue),
      if (email.isFlagged) ActionSheetItem(icon: AppIcons.clear, label: l10n.tr('flagClear'), value: 'clear'),
    ],
  );
  if (picked == 'pick') {
    if (!context.mounted) return null;
    final now = DateTime.now();
    final was = hasDue ? email.followUpAt!.toLocal() : null;
    final at = await showWheelDateTimePicker(
      context,
      initial: was != null && was.isAfter(now) ? was : now.add(const Duration(hours: 1)),
      first: DateTime(now.year, now.month, now.day, now.hour, now.minute),
      last: now.add(const Duration(days: 366)),
      title: l10n.tr('laterPick'),
    );
    return at == null ? null : (flagged: true, due: FlagDue.none, at: at);
  }
  return switch (picked) {
    null => null,
    'clear' => (flagged: false, due: FlagDue.none, at: null),
    'tomorrow' => (flagged: true, due: FlagDue.tomorrow, at: null),
    'week' => (flagged: true, due: FlagDue.thisWeek, at: null),
    'next' => (flagged: true, due: FlagDue.nextWeek, at: null),
    'none' => (flagged: true, due: FlagDue.none, at: null),
    _ => (flagged: true, due: FlagDue.today, at: null),
  };
}

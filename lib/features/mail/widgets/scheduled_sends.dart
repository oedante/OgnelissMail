// lib/features/mail/widgets/scheduled_sends.dart
// Запланированные письма («Отправить позже», 1.6.49): строка над лентой
// «Запланировано писем: 2 · ближайшее завтра, 09:00» — нажатие открывает
// «Исходящие», где письмо можно изменить, перенести, отменить и удалить.
// До 27.12.2026 строка открывала отдельную шторку: изменить письмо в ней было
// нельзя (отзыв пользователя: «хотел добавить скрин»), а «Отменить» удаляло
// его совсем (владелец: «оставлять в исходящих со временем отправки и
// возможностью редактирования, отмены и удаления»).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../core/utils/send_later_presets.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/ui/wheel_pickers.dart';
import '../screens/outbox_screen.dart' show openOutboxFolder, plannedSendsProvider;
import 'feed_strips.dart';
import 'later_sheet.dart' show laterWhenLabel;

/// Строка над лентой: «Запланировано писем: N · ближайшее …».
class ScheduledSendStrip extends ConsumerWidget {
  const ScheduledSendStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(plannedSendsProvider);
    if (list.isEmpty) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return FeedStrip(
      icon: AppIcons.schedule_send,
      text: l10n
          .tr('schedStrip')
          .replaceAll('{n}', '${list.length}')
          .replaceAll('{when}', laterWhenLabel(list.first.scheduledAt!, l10n)),
      onTap: () => openOutboxFolder(ref),
    );
  }
}

/// «Запланированная отправка · завтра, 09:00».
String plannedLabel(DateTime at, AppLocalizations l10n) => '${l10n.tr('schedBadge')} · ${laterWhenLabel(at, l10n)}';

/// Плашка запланированного письма в «Исходящих».
class PlannedBadge extends StatelessWidget {
  final DateTime at;
  const PlannedBadge({super.key, required this.at});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
      decoration: BoxDecoration(color: scheme.secondaryContainer, borderRadius: BorderRadius.circular(8)),
      child: Text(
        plannedLabel(at, AppLocalizations.of(context)),
        style: theme.textTheme.labelMedium?.copyWith(color: scheme.onSecondaryContainer),
      ),
    );
  }
}

/// Выбор времени отправки — барабанами, сверху быстрые варианты.
Future<DateTime?> pickSendTime(BuildContext context, {DateTime? current, required String title}) {
  final l10n = AppLocalizations.of(context);
  final now = DateTime.now();
  return showWheelDateTimePicker(
    context,
    initial: current != null && current.isAfter(now) ? current : now.add(const Duration(hours: 1)),
    first: now.add(const Duration(minutes: 5)),
    last: now.add(const Duration(days: 365)),
    title: title,
    presets: [
      for (final p in SendLaterPresets.of(now))
        (l10n.tr(SendLaterPresets.labelKey(p)).replaceAll('{time}', AppDateFormat.time(context, p.at)), p.at),
    ],
  );
}

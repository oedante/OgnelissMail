// lib/features/calendar/widgets/event_tile.dart
// Карточка события в списках («Расписание», день под месяцем): цветная полоса
// ящика, время, тема, место, отметки (онлайн-встреча, повтор, участники).

import 'dart:async' show unawaited;

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import '../../../widgets/common/work_surface.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/ogneliss_look.dart';
import '../../../widgets/common/quick_long_press.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/utils/category_colors.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';

import '../../../data/database/app_database.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/calendar/meeting_link_service.dart';
import '../calendar_data.dart';
import '../join_meeting.dart';
import '../../contacts/person_names.dart' show personNamesProvider, fullPersonNameProvider, bestPersonName;
import '../../../core/utils/clock_format.dart';
import '../../../core/utils/just_added.dart';
import '../../../widgets/ui/live_rows.dart';

class EventTile extends StatelessWidget {
  final CalendarEvent event;
  /// День списка: у многодневного события показываем «весь день» или
  /// время начала/конца для этого дня.
  final DateTime day;
  final Color color;
  final bool isRussian;
  final DateTime now;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const EventTile({
    super.key,
    required this.event,
    required this.day,
    required this.color,
    required this.isRussian,
    required this.now,
    required this.onTap,
    this.onLongPress,
  });

  String _timeLabel(AppLocalizations l10n) {
    final e = event;
    final s = e.startTime.toLocal();
    final en = e.endTime.toLocal();
    final hm = ClockFormat.time(l10n.localeCode);
    // Срок без времени: «Срок сегодня» — только у сегодняшнего дня; у
    // остальных — «Срок», дата — в заголовке дня (2.6.8: в «Расписании»
    // задача на завтра тоже была «Срок сегодня»).
    final dueDay = DateUtils.isSameDay(day, now) ? l10n.tr('calDueToday') : l10n.tr('dueDate');
    if (isTaskItem(e)) {
      return e.isAllDay ? dueDay : l10n.tr('calDueAt').replaceAll('{time}', hm.format(s));
    }
    if (isAssignItem(e)) {
      // Моя роль первой: «Исполняю · срок сегодня».
      final role = (e.description ?? '').isEmpty ? null : l10n.tr(e.description!);
      final due = e.isAllDay ? dueDay : l10n.tr('calDueAt').replaceAll('{time}', hm.format(s));
      return role == null ? due : '$role · $due';
    }
    if (isMailItem(e)) return l10n.tr('calFollowUpAt').replaceAll('{time}', hm.format(s));
    if (isInviteItem(e)) {
      return '${l10n.tr('invitePendingOne')} · ${e.isAllDay ? l10n.tr('allDay') : '${hm.format(s)} – ${hm.format(en)}'}';
    }
    if (e.isAllDay) return l10n.tr('allDay');
    final d0 = CalendarViewUtils.dayOf(day);
    final d1 = DateTime(day.year, day.month, day.day + 1);
    final startsBefore = s.isBefore(d0);
    final endsAfter = en.isAfter(d1);
    if (startsBefore && endsAfter) return l10n.tr('allDay');
    if (startsBefore) return l10n.tr('calUntilTime').replaceAll('{time}', hm.format(en));
    if (endsAfter) return l10n.tr('calFromTime').replaceAll('{time}', hm.format(s));
    return '${hm.format(s)} – ${hm.format(en)}';
  }

  /// Ширина столбца времени: по самой длинной записи («10:58 PM» шире
  /// «22:58»), у всех карточек одна — полосы стоят друг под другом.
  static double _sideWidth(BuildContext context, DateFormat hm, TextStyle? style) {
    final scaler = MediaQuery.textScalerOf(context);
    final key = (hm.pattern, hm.locale, style?.fontFamily, style?.fontSize, scaler.scale(14));
    return _widths[key] ??= () {
      final p = TextPainter(
        text: TextSpan(text: hm.format(DateTime(2027, 1, 1, 22, 58)), style: style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final w = p.width.ceilToDouble();
      p.dispose();
      return w + Space.s;
    }();
  }

  static final _widths = <Object, double>{};

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Текст цветом встречи: светлый цвет Outlook (жёлтый, светло-серый) — темнее.
    final ink = CategoryColors.ink(color, dark: theme.brightness == Brightness.dark);
    final l10n = AppLocalizations.of(context);
    final e = event;
    final past = e.endTime.isBefore(now) && !e.isAllDay;
    final ongoing = !e.isAllDay && e.startTime.isBefore(now) && e.endTime.isAfter(now);
    final link = (e.onlineMeetingUrl ?? '').isNotEmpty
        ? e.onlineMeetingUrl
        : MeetingLinkService.find(location: e.location, description: e.description)?.url;
    final recurring = e.recurrence != 0 || e.id.contains('#');
    final tentative = e.showAs == 1;
    final pseudo = isTodoItem(e) || isInviteItem(e);
    final people = (isTaskItem(e) || isMailItem(e))
        ? (organizer: null, organizerName: null, organizerEmail: null, count: 0)
        : attendeeSummary(e);

    final leadIcon = isTaskItem(e)
        ? AppIcons.task_alt
        : isMailItem(e)
            ? AppIcons.flag
            : isAssignItem(e)
                ? AppIcons.assignment_ind
                : isInviteItem(e)
                    ? AppIcons.event_available
                    : null;

    // Начало и конец — столбцом слева: день читается сверху вниз (концепция
    // «Малахит», 02.01.2027). «Весь день», срок задачи, встреча через полночь
    // — словами под названием, слева — значок.
    final hm = ClockFormat.time(l10n.localeCode);
    final day0 = CalendarViewUtils.dayOf(day);
    final start = e.startTime.toLocal();
    final end = e.endTime.toLocal();
    final clock = !pseudo &&
        !e.isAllDay &&
        !start.isBefore(day0) &&
        !end.isAfter(DateTime(day.year, day.month, day.day + 1));
    final outlined = OgnelissLook.of(context).outlined;
    final clockStyle = theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700);
    final sideWidth = _sideWidth(context, hm, clockStyle);

    return Opacity(
      opacity: past ? 0.55 : 1,
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: Space.xs),
        elevation: 0,
        // Карточка — как у писем и контактов, цвет календаря — полосой; идёт
        // сейчас — мятой, как всё выбранное.
        color: ongoing ? theme.colorScheme.secondaryContainer : CanvasCard.fill(context),
        shape: RoundedRectangleBorder(
          borderRadius: Radii.fieldAll,
          side: outlined ? BorderSide(color: color) : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: JustAddedGlow(kind: Added.event, id: '${e.accountId}|${e.id}', child: QuickLongPress(
          // Удержание — 250 мс, карточка встречи (1.6.47); палец можно
          // довести до кнопки карточки.
          onLongPress: onLongPress,
          tracker: HoldPointer.instance,
          pressEffect: true,
          child: InkWell(
          onTap: onTap,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(width: Space.m),
                SizedBox(
                  width: sideWidth,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.m),
                    child: clock
                        ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(hm.format(start),
                                maxLines: 1,
                                softWrap: false,
                                style: clockStyle?.copyWith(color: ongoing ? ink : null)),
                            Text(hm.format(end),
                                maxLines: 1,
                                softWrap: false,
                                style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                          ])
                        : Align(
                            alignment: AlignmentDirectional.topStart,
                            child: Icon(leadIcon ?? AppIcons.today, size: Sizes.iconRow, color: ink),
                          ),
                  ),
                ),
                Container(
                  width: 4,
                  margin: const EdgeInsets.symmetric(vertical: Space.m),
                  decoration: BoxDecoration(
                    color: tentative ? null : color,
                    border: tentative ? Border.all(color: color) : null,
                    borderRadius: Radii.capsuleAll(4),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(Space.m),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                e.title.isEmpty ? l10n.tr('noSubject') : e.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (clock && recurring)
                              Padding(
                                padding: const EdgeInsets.only(left: Space.xs),
                                child: Icon(AppIcons.repeat, size: 14, color: theme.hintColor),
                              ),
                            if (e.isPrivate)
                              Padding(
                                padding: const EdgeInsets.only(left: Space.xs),
                                child: Icon(AppIcons.lock, size: 14, color: theme.hintColor),
                              ),
                            // Прошла — галочкой, а не только бледнее.
                            if (past && !pseudo)
                              Padding(
                                padding: const EdgeInsets.only(left: Space.xs),
                                child: Icon(AppIcons.check, size: Sizes.iconInline, color: theme.hintColor),
                              ),
                          ],
                        ),
                        if (!clock || ongoing) const SizedBox(height: 2),
                        if (!clock || ongoing) Row(
                          children: [
                            if (!clock)
                              Flexible(
                                child: Text(
                                  _timeLabel(l10n),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: ongoing ? ink : AppColors.mutedText(context),
                                  ),
                                ),
                              ),
                            if (ongoing) ...[
                              if (!clock) const SizedBox(width: 6),
                              Text(l10n.tr('calNowSuffix'),
                                  style: theme.textTheme.bodySmall?.copyWith(color: ink, fontWeight: FontWeight.w700)),
                            ],
                            if (!clock && recurring) ...[
                              const SizedBox(width: 6),
                              Icon(AppIcons.repeat, size: 13, color: theme.hintColor),
                            ],
                          ],
                        ),
                        // Организатор и число участников — без открытия встречи.
                        if (people.organizer != null || people.count > 0) ...[
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(AppIcons.group, size: 14, color: theme.hintColor),
                              const SizedBox(width: Space.xs),
                              Expanded(
                                // Организатор — полным ФИО из контактов, писем
                                // и адресной книги (1.6.4), а не логином.
                                child: Consumer(builder: (context, ref, _) {
                                  var organizer = people.organizer;
                                  final oe = people.organizerEmail;
                                  if (oe != null) {
                                    final names = ref.watch(personNamesProvider).value ?? const <String, String>{};
                                    final dir = ref
                                        .watch(fullPersonNameProvider((email: oe, accountId: e.accountId)))
                                        .value;
                                    organizer = bestPersonName(people.organizerName, [names[oe], dir]) ?? organizer;
                                  }
                                  return Text(
                                    [
                                      ?organizer,
                                      if (people.count > 0)
                                        l10n.plural('calAttendeesN', people.count),
                                    ].join(' · '),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
                                  );
                                }),
                              ),
                            ],
                          ),
                        ],
                        if ((e.location ?? '').isNotEmpty || link != null) ...[
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(link != null ? AppIcons.videocam : AppIcons.place,
                                  size: 14, color: theme.hintColor),
                              const SizedBox(width: Space.xs),
                              Expanded(
                                child: Text(
                                  (e.location ?? '').isNotEmpty
                                      ? e.location!
                                      : (MeetingLinkService.platformOf(link!) ??
                                          l10n.tr('calOnlineMeeting')),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: theme.hintColor),
                                ),
                              ),
                              // «Подключиться» прямо из списка — для ещё не
                              // закончившихся онлайн-встреч.
                              if (link != null && !past)
                                TextButton.icon(
                                  onPressed: () => unawaited(joinMeeting(link, l10n)),
                                  icon: const Icon(AppIcons.videocam, size: 16),
                                  label: Text(l10n.tr('calJoin')),
                                  style: TextButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(horizontal: Space.s),
                                    minimumSize: const Size(48, 40),
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ))),
      ),
    );
  }
}

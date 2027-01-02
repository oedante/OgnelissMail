// lib/features/assignments/assignment_widgets.dart
// Общие детали поручений: метка статуса, портрет другой стороны, карточка
// по удержанию с быстрыми действиями (решение владельца 09.11.2026: «и в
// поручениях должны срабатывать долгие нажатия с быстрыми функциями»).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/navigation/app_router.dart' show mailOpenPath;
import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/models/account_model.dart';
import '../../l10n/app_localizations.dart';
import '../../services/assignments/assignment_service.dart';
import '../../services/tasks/task_actions_service.dart' show TaskReschedule;
import '../../widgets/common/account_avatar.dart' show AccountAvatar, accountMenuEntry;
import '../../widgets/ui/app_menu_button.dart' show AppMenuButton, AppSelectField;
import '../../widgets/common/hero_email_transition.dart';
import '../../widgets/common/peek_card.dart';
import '../../widgets/ui/confirm_dialog.dart' show confirmDestructive;
import '../../widgets/ui/wheel_pickers.dart';
import '../../core/utils/text_safe.dart' show initialOf;
import 'assignment_edit.dart';
import '../compose/widgets/recipients_check.dart' show confirmOutgoing;
import '../mail/providers/mail_providers.dart' show accountsProvider;
import 'assignment_screen.dart' show assignmentAsk, assignmentReply;
import '../../widgets/common/quick_long_press.dart' show secondaryAsHold;
import '../../widgets/ui/motion_widgets.dart';

/// Поручения, по которым внешних адресатов уже подтвердили (за запуск).
final Set<String> _externalOk = {};

/// Адреса поручения [v]: постановщик, исполнитель и все участники.
Set<String> assignmentEmails(AssignmentView v) => {
      v.row.ownerEmail,
      if (v.assignee != null) v.assignee!.email,
      for (final p in v.people) p.email,
    };

/// Адреса этапа: исполнитель, соисполнители, контролирующий, наблюдатели.
List<String> stageEmails(StageDraft st) => [
      st.executor.email,
      for (final c in st.co) c.email,
      if (st.controller != null) st.controller!.email,
      for (final o in st.observers) o.email,
    ];

/// Что написано и приложено в этапе — для «Защиты данных».
String stageText(StageDraft st) => [st.title, st.description, ...st.checklist].join('\n');
List<String> stageFiles(StageDraft st) => [for (final f in st.files) f.name];

/// Действие по поручению, после которого уходит письмо. Среди участников
/// есть адреса вне организации рабочего ящика — сначала «Проверьте
/// получателей» (как у обычного письма; 15.11.2026: ответ по поручению
/// ушёл на yandex.ru без предупреждения, и Exchange Online его отклонил).
/// Подтвердили — по этому поручению больше не спрашиваем до перезапуска.
/// [extra] — новые участники (передача, права): их проверяем всегда; [text] и
/// [files] — что написал и приложил человек: «Защита данных» смотрит их при
/// каждом письме.
void assignmentGuarded(BuildContext context, AssignmentView v, Future<Object?> Function() action,
    {Iterable<String> extra = const [], String text = '', List<String> files = const []}) {
  Future<void> run() async {
    final known = assignmentEmails(v).map((e) => e.toLowerCase()).toSet();
    final added = extra.where((e) => !known.contains(e.toLowerCase())).toList();
    final account =
        ProviderScope.containerOf(context, listen: false).read(accountsProvider).where((a) => a.id == v.row.accountId).firstOrNull;
    final ask = !_externalOk.contains(v.id) || added.isNotEmpty;
    if (!await confirmOutgoing(context, account, [...known, ...added], text: text, files: files, external: ask)) return;
    _externalOk.add(v.id);
    await action();
  }

  assignmentFire(run());
}

/// Подпись статуса.
String assignmentStatusLabel(int status, AppLocalizations l10n) => l10n.tr(switch (status) {
      AssignmentStatus.inProgress => 'assignStInProgress',
      AssignmentStatus.review => 'assignStReview',
      AssignmentStatus.done => 'assignStDone',
      AssignmentStatus.cancelled => 'assignStCancelled',
      _ => 'assignStNew',
    });

Color assignmentStatusColor(int status, BuildContext context) => switch (status) {
      AssignmentStatus.inProgress => Theme.of(context).colorScheme.primary,
      AssignmentStatus.review => AppColors.warningText(context),
      AssignmentStatus.done => AppColors.successText(context),
      AssignmentStatus.cancelled => AppColors.mutedText(context),
      _ => AppColors.infoText(context),
    };

/// Метка статуса цветной плашкой.
class AssignmentStatusPill extends StatelessWidget {
  final int status;
  const AssignmentStatusPill(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final c = assignmentStatusColor(status, context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.13), borderRadius: Radii.capsuleAll(40)),
      child: Text(assignmentStatusLabel(status, AppLocalizations.of(context)),
          style: Theme.of(context).textTheme.labelMedium?.copyWith(color: c, fontWeight: FontWeight.w600)),
    );
  }
}

/// Портрет другой стороны поручения (фото из контактов или буква).
/// Ширина колонки карточки поручения и редактора проекта на планшете и
/// компьютере (во всю ширину строки читаются плохо).
const assignmentColumnWidth = 760.0;

/// Моя роль в поручении (16.11.2026, просьба владельца: «акцентировать
/// пользователю его роль»): исполняю (и помогаю), контролирую, поручил,
/// наблюдаю; нет роли — none.
enum MyAssignmentRole { execute, control, own, observe, none }

MyAssignmentRole myAssignmentRole(AssignmentView v) {
  if (v.iExecute || v.iCoExecute || (!v.outgoing && v.myRoles.isEmpty)) return MyAssignmentRole.execute;
  if (v.iControl) return MyAssignmentRole.control;
  if (v.outgoing) return MyAssignmentRole.own;
  if (v.iObserve) return MyAssignmentRole.observe;
  return MyAssignmentRole.none;
}

/// Цвет роли — одинаковый в сводке и календаре (не зависит от темы).
Color? myAssignmentRoleColor(MyAssignmentRole r) => switch (r) {
      MyAssignmentRole.execute => const Color(0xFF2A78D6),
      MyAssignmentRole.control => const Color(0xFFD08700),
      MyAssignmentRole.own => const Color(0xFF1B9E6E),
      MyAssignmentRole.observe => const Color(0xFF8A8F98),
      MyAssignmentRole.none => null,
    };

/// Ключ подписи роли: «Исполняю», «Помогаю», «Контролирую», «Поручил»,
/// «Наблюдаю».
String? myAssignmentRoleKey(AssignmentView v) => switch (myAssignmentRole(v)) {
      MyAssignmentRole.execute => v.iCoExecute ? 'filterHelp' : 'assignRoleMeExecute',
      MyAssignmentRole.control => 'filterControl',
      MyAssignmentRole.own => 'assignRoleMeOwn',
      MyAssignmentRole.observe => 'filterObserve',
      MyAssignmentRole.none => null,
    };

/// Выбор ящика, с которого уходит поручение (несколько ящиков).
class AssignmentAccountField extends StatelessWidget {
  final List<AccountModel> accounts;
  final String? selected;
  final ValueChanged<String> onChanged;
  const AssignmentAccountField({super.key, required this.accounts, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return AppSelectField<String>(
      key: const ValueKey('assign_account'),
      value: accounts.any((a) => a.id == selected) ? selected : accounts.firstOrNull?.id,
      entries: [for (final a in accounts) accountMenuEntry(a)],
      onChanged: onChanged,
      // Имя и адрес: у ящиков одного владельца имена часто совпадают.
      selectedBuilder: (context, sel) => Text(
        sel == null ? '' : [sel.label, if (sel.subtitle != null) sel.subtitle!].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: Theme.of(context).textTheme.bodyLarge,
      ),
      decoration: InputDecoration(
        labelText: l10n.tr('assignFromMailbox'),
        prefixIcon: const Icon(AppIcons.inbox),
        isDense: true,
      ),
    );
  }
}

/// Строка «Отправлено с» / «Получено на» — ящик поручения с портретом.
Widget assignmentMailboxRow(
  BuildContext context,
  AccountModel account, {
  required bool outgoing,
  required Widget Function(IconData icon, String label, Widget value, {VoidCallback? onTap}) info,
}) {
  final theme = Theme.of(context);
  final l10n = AppLocalizations.of(context);
  final name = account.displayName.trim();
  return info(
    AppIcons.inbox,
    l10n.tr(outgoing ? 'assignSentFrom' : 'assignReceivedOn'),
    Row(children: [
      AccountAvatar(account: account, radius: 10),
      const SizedBox(width: Space.s),
      Expanded(
        child: Text.rich(
          TextSpan(children: [
            if (name.isNotEmpty && name.toLowerCase() != account.email.toLowerCase())
              TextSpan(text: '$name  ', style: const TextStyle(fontWeight: FontWeight.w500)),
            TextSpan(text: account.email, style: TextStyle(color: AppColors.mutedText(context))),
          ]),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium,
        ),
      ),
    ]),
  );
}

class AssignmentAvatar extends StatelessWidget {
  final AssignmentView v;
  final double radius;
  const AssignmentAvatar(this.v, {super.key, this.radius = 18});

  @override
  Widget build(BuildContext context) {
    // Проект — значок плана, а не буква человека.
    if (v.isProject) {
      final scheme = Theme.of(context).colorScheme;
      return CircleAvatar(
        radius: radius,
        backgroundColor: scheme.primaryContainer,
        child: Icon(AppIcons.account_tree, size: radius, color: scheme.onPrimaryContainer),
      );
    }
    final email = v.otherEmail ?? '';
    final name = v.otherName;
    return HeroEmailAvatar(
      emailId: 'asg${v.id}',
      initial: initialOf(name),
      color: HeroEmailAvatar.colorForEmail(email),
      radius: radius,
      hero: false,
      email: email,
    );
  }
}

/// Карточка поручения по удержанию: быстрые действия по роли и статусу.
Future<void> showAssignmentPeek(BuildContext context, WidgetRef ref, AssignmentView v, {Rect? anchor}) {
  unawaited(HapticFeedback.mediumImpact());
  final l10n = AppLocalizations.of(context);
  final svc = ref.read(assignmentServiceProvider);
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  // Перенос на другой день сохраняет время срока (13.11.2026).
  void due(DateTime? d) => assignmentGuarded(context, v, () => svc.reschedule(v, d == null ? null : assignmentDueOn(d, v.due)));
  Future<void> pick() async {
    final cur = v.due;
    final d = await showWheelDatePicker(context,
        initial: cur == null || cur.isBefore(today) ? today : cur, first: today, title: l10n.tr('taskPickDate'));
    if (d != null) due(d);
  }

  Future<void> pickTime() async {
    final cur = v.due ?? today;
    final t = await showWheelTimePicker(context,
        initial: dueHasTime(cur) ? TimeOfDay(hour: cur.hour, minute: cur.minute) : const TimeOfDay(hour: 18, minute: 0),
        title: l10n.tr('time'),
        minuteInterval: 5);
    if (t != null && context.mounted) {
      assignmentGuarded(context, v, () => svc.reschedule(v, DateTime(cur.year, cur.month, cur.day, t.hour, t.minute)));
    }
  }

  final s = v.status;
  final actions = <PeekAction>[
    if (v.outgoing && s == AssignmentStatus.review)
      PeekAction(
          icon: AppIcons.check,
          label: l10n.tr('assignAccept'),
          onTap: () => assignmentGuarded(context, v, () => svc.setStatus(v, AssignmentStatus.done))),
    if (v.outgoing && s == AssignmentStatus.review)
      PeekAction(
          icon: AppIcons.undo,
          label: l10n.tr('assignReturn'),
          onTap: () => unawaited(assignmentReply(context, v, AssignmentStatus.inProgress))),
    if (v.outgoing && (s == AssignmentStatus.open || s == AssignmentStatus.inProgress))
      PeekAction(
          icon: AppIcons.notifications,
          label: l10n.tr('assignRemind'),
          onTap: () {
            unawaited(HapticFeedback.selectionClick());
            assignmentGuarded(context, v, () => svc.remind(v));
          }),
    if (!v.outgoing && s == AssignmentStatus.open)
      PeekAction(
          icon: AppIcons.play_arrow,
          label: l10n.tr('assignTake'),
          onTap: () => assignmentGuarded(context, v, () => svc.setStatus(v, AssignmentStatus.inProgress))),
    if (!v.outgoing && (s == AssignmentStatus.open || s == AssignmentStatus.inProgress))
      PeekAction(
          icon: AppIcons.task_alt,
          label: l10n.tr('assignDoneAction'),
          onTap: () => assignmentGuarded(context, v, () => svc.setStatus(v, AssignmentStatus.review))),
    // Письмо другой стороне в беседу поручения: исполнитель — вопрос
    // постановщику, постановщик и контролирующий — исполнителю.
    if (v.active && !v.isProject && (v.outgoing || v.iControl || v.iExecute))
      PeekAction(
          icon: v.outgoing || v.iControl ? AppIcons.edit : AppIcons.help,
          label: l10n.tr(v.outgoing || v.iControl ? 'assignWriteExecutor' : 'assignQuestion'),
          onTap: () => unawaited(assignmentAsk(context, v))),
    PeekAction(icon: AppIcons.chevron_right, label: l10n.tr('assignOpen'), onTap: () => context.push('/assignments/${v.id}')),
  ];
  final src = v.row.sourceEmailId;
  return showPeekCard(
    context,
    anchor: anchor,
    onOpen: () => context.push('/assignments/${v.id}'),
    card: _AssignmentPeekCard(v: v),
    moreLabel: l10n.tr('peekMore'),
    actions: actions.take(4).toList(),
    more: [
      PeekGroup(title: l10n.tr('assignTitle'), items: actions),
      if (v.active)
        PeekGroup(title: l10n.tr('peekGroupDue'), items: [
          PeekAction(icon: AppIcons.today, label: l10n.tr('today'), onTap: () => due(today)),
          PeekAction(icon: AppIcons.event, label: l10n.tr('tomorrow'), onTap: () => due(today.add(const Duration(days: 1)))),
          PeekAction(
              icon: AppIcons.date_range, label: l10n.tr('laterNextWeek'), onTap: () => due(TaskReschedule.nextWeek(now))),
          PeekAction(icon: AppIcons.calendar_month, label: l10n.tr('taskPickDate'), onTap: () => unawaited(pick())),
          PeekAction(icon: AppIcons.schedule, label: l10n.tr('time'), onTap: () => unawaited(pickTime())),
          if (v.due != null) PeekAction(icon: AppIcons.event_busy, label: l10n.tr('noDueDate'), onTap: () => due(null)),
        ]),
      // Изменить и права постановщика (13.11.2026): у этапа права — в
      // проекте.
      if (v.outgoing && v.active && !v.isProject)
        PeekGroup(items: [
          PeekAction(
              icon: AppIcons.edit,
              label: l10n.tr('edit'),
              onTap: () => unawaited(editAssignment(context, ref, v))),
          if (v.parentId == null || !_isStage(ref, v))
            PeekAction(
                icon: AppIcons.manage_accounts,
                label: l10n.tr('assignRights'),
                onTap: () => unawaited(showRightsSheet(context, ref, v))),
        ]),
      if (src != null)
        PeekGroup(title: l10n.tr('peekGroupMail'), items: [
          PeekAction(
            icon: AppIcons.mail,
            label: l10n.tr('openEmail'),
            onTap: () => context.push(mailOpenPath(context, src, accountId: v.row.accountId)),
          ),
        ]),
      PeekGroup(items: [
        if (v.outgoing && v.active)
          PeekAction(
            icon: AppIcons.close,
            label: l10n.tr('assignCancel'),
            color: AppColors.errorText(context),
            onTap: () => unawaited(() async {
              final ok = await confirmDestructive(context,
                  title: l10n.tr('assignCancel'),
                  message: l10n.tr('assignCancelConfirm'),
                  action: l10n.tr('assignCancel'));
              if (ok && context.mounted) assignmentGuarded(context, v, () => svc.setStatus(v, AssignmentStatus.cancelled));
            }()),
          ),
        PeekAction(
          icon: AppIcons.delete,
          label: l10n.tr('assignDeleteLocal'),
          color: AppColors.errorText(context),
          onTap: () => unawaited(() async {
            final ok = await confirmDestructive(context,
                title: l10n.tr('deleteNamedQ').replaceAll('{name}', v.row.title), action: l10n.tr('assignDeleteLocal'));
            if (ok && context.mounted) assignmentFire(svc.delete(v)); // письма нет — и вопросов о нём
          }()),
        ),
      ]),
    ],
  );
}

/// Этап проекта (права постановщика — у проекта, не у этапа).
bool _isStage(WidgetRef ref, AssignmentView v) {
  final id = v.parentId;
  if (id == null) return false;
  final all = ref.read(assignmentsProvider).value ?? const <AssignmentView>[];
  return all.where((x) => x.id == id).firstOrNull?.isProject ?? false;
}

class _AssignmentPeekCard extends StatelessWidget {
  final AssignmentView v;
  const _AssignmentPeekCard({required this.v});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final muted = AppColors.mutedText(context);
    final overdue = v.overdue(DateTime.now());
    final desc = (v.row.description ?? '').trim();
    return Padding(
      padding: const EdgeInsets.all(Space.l),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          AssignmentAvatar(v, radius: 16),
          const SizedBox(width: Space.s),
          Expanded(
            child: Text(
              '${l10n.tr(v.outgoing ? 'assignTo' : 'assignFrom')} ${v.otherName}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
          ),
          AssignmentStatusPill(v.status),
        ]),
        const SizedBox(height: Space.s),
        Text(v.row.title, maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
        if (v.due != null)
          Padding(
            padding: const EdgeInsets.only(top: Space.xs),
            child: Row(children: [
              Icon(AppIcons.schedule, size: 16, color: overdue ? AppColors.errorText(context) : muted),
              const SizedBox(width: Space.xs),
              Text(assignmentDueText(v.due!, l10n),
                  style: theme.textTheme.bodySmall?.copyWith(color: overdue ? AppColors.errorText(context) : muted)),
            ]),
          ),
        if (desc.isNotEmpty) ...[
          const SizedBox(height: Space.s),
          Text(desc, maxLines: 4, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
        ],
      ]),
    );
  }
}

/// Подзадача в карточке родительского поручения: статус, исполнитель, срок;
/// нажатие — карточка подзадачи, удержание — быстрые действия.
class AssignmentSubtaskRow extends ConsumerWidget {
  final AssignmentView v;
  const AssignmentSubtaskRow({super.key, required this.v});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final muted = AppColors.mutedText(context);
    final overdue = v.overdue(DateTime.now());
    final done = v.status == AssignmentStatus.done;
    return InkWell(
      onTap: () => context.push('/assignments/${v.id}'),
      onLongPress: () => unawaited(showAssignmentPeek(context, ref, v)),
      onSecondaryTapUp: secondaryAsHold(() => unawaited(showAssignmentPeek(context, ref, v))),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: 6),
        child: Row(children: [
          SwapIcon(done ? AppIcons.check_circle : AppIcons.radio_button_unchecked,
              size: 20, color: done ? AppColors.successText(context) : assignmentStatusColor(v.status, context)),
          const SizedBox(width: Space.m),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(v.row.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: v.active ? null : muted,
                    decoration: v.status == AssignmentStatus.cancelled ? TextDecoration.lineThrough : null,
                  )),
              Text(
                [
                  v.otherName,
                  if (v.due != null) assignmentDueText(v.due!, l10n),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(color: overdue ? AppColors.errorText(context) : muted),
              ),
            ]),
          ),
          const SizedBox(width: Space.s),
          AssignmentStatusPill(v.status),
        ]),
      ),
    );
  }
}

/// Раскрытая плашка поручения над письмом: срок и действия по роли.
class AssignmentMailCard extends ConsumerWidget {
  final AssignmentView v;
  const AssignmentMailCard({super.key, required this.v});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final svc = ref.read(assignmentServiceProvider);
    final s = v.status;
    return Padding(
      padding: const EdgeInsets.all(Space.m),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(v.row.title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        if (v.due != null)
          Text('${l10n.tr('assignDueTitle')}: ${assignmentDueText(v.due!, l10n)}',
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
        const SizedBox(height: Space.s),
        Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
          if (!v.outgoing && s == AssignmentStatus.open)
            FilledButton.icon(
                onPressed: () => assignmentGuarded(context, v, () => svc.setStatus(v, AssignmentStatus.inProgress)),
                icon: const Icon(AppIcons.play_arrow, size: 18),
                label: Text(l10n.tr('assignTake'))),
          if (!v.outgoing && (s == AssignmentStatus.open || s == AssignmentStatus.inProgress))
            OutlinedButton.icon(
                onPressed: () => assignmentGuarded(context, v, () => svc.setStatus(v, AssignmentStatus.review)),
                icon: const Icon(AppIcons.check, size: 18),
                label: Text(l10n.tr('assignDoneAction'))),
          if (!v.outgoing && v.active)
            OutlinedButton.icon(
                onPressed: () => unawaited(assignmentAsk(context, v)),
                icon: const Icon(AppIcons.help, size: 18),
                label: Text(l10n.tr('assignQuestion'))),
          if (v.outgoing && s == AssignmentStatus.review) ...[
            FilledButton(
                onPressed: () => assignmentGuarded(context, v, () => svc.setStatus(v, AssignmentStatus.done)),
                child: Text(l10n.tr('assignAccept'))),
            OutlinedButton(
                onPressed: () => unawaited(assignmentReply(context, v, AssignmentStatus.inProgress)),
                child: Text(l10n.tr('assignReturn'))),
          ],
          TextButton(onPressed: () => context.push('/assignments/${v.id}'), child: Text(l10n.tr('assignOpen'))),
        ]),
        if (!v.outgoing && v.active) ...[
          const SizedBox(height: Space.xs),
          Text(l10n.tr('assignReplyHint'),
              style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
        ],
      ]),
    );
  }
}

/// Фильтр по ящику: «Все ящики» или один ящик (портрет и имя).
class AssignmentMailboxChip extends StatelessWidget {
  final List<AccountModel> accounts;
  final String? selected;
  final ValueChanged<String?> onChanged;
  const AssignmentMailboxChip({super.key, required this.accounts, required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final a = accounts.where((x) => x.id == selected).firstOrNull;
    final name = a == null ? l10n.tr('assignAllMailboxes') : (a.displayName.trim().isNotEmpty ? a.displayName.trim() : a.email);
    return AppMenuButton<String>(
      key: const ValueKey('assign_mailbox_filter'),
      initialValue: selected ?? '',
      itemBuilder: (_) => [
        AppMenuEntry<String>(value: '', label: l10n.tr('assignAllMailboxes'), icon: AppIcons.inbox),
        for (final x in accounts) accountMenuEntry(x),
      ],
      onSelected: (id) => onChanged(id.isEmpty ? null : id),
      child: Chip(
        avatar: a == null ? const Icon(AppIcons.inbox, size: 18) : AccountAvatar(account: a, radius: 9),
        backgroundColor: a == null ? null : Theme.of(context).colorScheme.secondaryContainer,
        label: Row(mainAxisSize: MainAxisSize.min, children: [
          ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 160), child: Text(name, overflow: TextOverflow.ellipsis)),
          const Icon(AppIcons.arrow_drop_down, size: 18),
        ]),
      ),
    );
  }
}

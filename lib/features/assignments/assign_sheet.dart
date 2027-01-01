// lib/features/assignments/assign_sheet.dart
// «Поручить» (решения владельца 09.11.2026): из письма (меню письма), из
// календаря (срок — выбранный день) и из раздела «Поручения». Что сделать,
// исполнители (люди письма — подсказками, остальные — из контактов и
// адресной книги), срок одним нажатием, пояснение. Каждому исполнителю —
// своё поручение и своё письмо: у каждого свой статус.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/subject_prefix.dart';
import '../../data/database/app_database.dart';
import '../../data/models/account_model.dart';
import '../../data/models/email_model.dart';
import '../../data/providers/database_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/assignments/assignment_service.dart';
import '../../services/mail/own_addresses.dart';
import '../../services/tasks/task_actions_service.dart' show TaskReschedule;
import '../../widgets/common/app_sheet.dart';
import '../../widgets/common/hero_email_transition.dart';
import '../../widgets/ui/unsaved_guard.dart';
import '../../widgets/ui/wheel_pickers.dart';
import '../compose/widgets/people_picker_sheet.dart' show showPeoplePicker;
import '../mail/providers/mail_providers.dart' show accountsProvider, activeAccountProvider, emailModelFromRow;
import '../../core/utils/text_safe.dart' show initialOf;
import 'project_editor.dart' show pickAssignmentFiles, showProjectEditor;
import '../../services/assignments/assignment_store.dart' show AssignmentFile;
import '../compose/widgets/recipients_check.dart' show confirmOutgoing;
import 'assignment_widgets.dart' show AssignmentAccountField;
import '../../core/utils/clock_format.dart';

/// Срок подзадачи по умолчанию — срок родительского поручения, если он не
/// прошёл.
DateTime? subtaskDefaultDue(AssignmentView? parent, DateTime now) {
  final d = parent?.due;
  if (d == null) return null;
  final day = DateTime(d.year, d.month, d.day);
  return day.isBefore(DateTime(now.year, now.month, now.day)) ? null : day;
}

/// Открыть «Поручить». [sourceEmailId] — письмо-основание; [due] — срок
/// (из календаря); [parent] — подзадача этого поручения (ящик и срок — его).
/// true — поручение создано.
Future<bool> showAssignSheet(
  BuildContext context, {
  String? sourceEmailId,
  String? accountId,
  DateTime? due,
  AssignmentView? parent,
}) async {
  final ok = await showAppSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _AssignSheet(
      sourceEmailId: sourceEmailId,
      accountId: parent?.row.accountId ?? accountId,
      due: due ?? subtaskDefaultDue(parent, DateTime.now()),
      parent: parent,
    ),
  );
  return ok ?? false;
}

class _AssignSheet extends ConsumerStatefulWidget {
  final String? sourceEmailId;
  final String? accountId;
  final DateTime? due;
  final AssignmentView? parent;
  const _AssignSheet({this.sourceEmailId, this.accountId, this.due, this.parent});

  @override
  ConsumerState<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends ConsumerState<_AssignSheet> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  final List<EmailAddress> _to = [];
  List<EmailAddress> _suggest = const [];
  Email? _source;
  late DateTime? _due = widget.due;
  bool _sending = false;
  bool _important = false;
  final List<AssignmentFile> _files = [];

  /// Чек-лист (16.11.2026: был только у этапов проекта). null — поле
  /// скрыто, пока не нажали «Чек-лист».
  List<String>? _checks;
  final _checkCtrl = TextEditingController();

  void _addCheck(String t) {
    final x = t.trim();
    if (x.isEmpty) return;
    setState(() => (_checks ??= []).add(x));
    _checkCtrl.clear();
  }

  /// Ящик, выбранный вручную (несколько ящиков).
  String? _accountId;

  AccountModel? get _account {
    final accounts = ref.read(accountsProvider);
    final id = _accountId ?? _source?.accountId ?? widget.accountId ?? ref.read(activeAccountProvider)?.id;
    return accounts.where((a) => a.id == id).firstOrNull ?? accounts.firstOrNull;
  }

  @override
  void initState() {
    super.initState();
    _title.addListener(() => setState(() {}));
    final id = widget.sourceEmailId;
    if (id != null) unawaited(_loadSource(id));
  }

  Future<void> _loadSource(String id) async {
    final row = await ref.read(databaseProvider).getEmailById(id, accountId: widget.accountId);
    if (row == null || !mounted) return;
    final account = ref.read(accountsProvider).where((a) => a.id == row.accountId).firstOrNull;
    final mine = account == null ? <String>{} : {for (final m in OwnAddresses.of(account)) m.toLowerCase()};
    final people = <String, EmailAddress>{};
    void add(String? email, String? name) {
      final e = (email ?? '').trim().toLowerCase();
      if (e.isEmpty || mine.contains(e) || people.containsKey(e)) return;
      people[e] = EmailAddress(email: e, displayName: (name ?? '').trim().isEmpty ? null : name!.trim());
    }

    final m = emailModelFromRow(row);
    add(m.from.email, m.from.displayName);
    for (final a in [...m.to, ...m.cc]) {
      add(a.email, a.displayName);
    }
    setState(() {
      _source = row;
      _suggest = people.values.take(8).toList();
      if (_title.text.isEmpty) _ownTitle = _title.text = SubjectPrefix.strip(row.subject);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    _checkCtrl.dispose();
    super.dispose();
  }

  /// Название, подставленное из письма, — не набранное.
  String _ownTitle = '';

  /// Есть что терять при случайном закрытии (26.12.2026).
  bool _dirty() =>
      !_sending &&
      (_title.text != _ownTitle ||
          _note.text.isNotEmpty ||
          _checkCtrl.text.isNotEmpty ||
          _to.isNotEmpty ||
          _files.isNotEmpty ||
          (_checks?.isNotEmpty ?? false));

  void _add(EmailAddress a) {
    if (_to.any((x) => x.email.toLowerCase() == a.email.toLowerCase())) return;
    setState(() => _to.add(a));
  }

  Future<void> _pickPeople() async {
    final picked = await showPeoplePicker(context,
        account: _account, exclude: {for (final a in _to) a.email.toLowerCase()});
    for (final c in picked) {
      _add(EmailAddress(email: c.email, displayName: c.displayName.trim().isEmpty ? null : c.displayName));
    }
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = await showWheelDatePicker(context,
        initial: _due ?? today, first: today, title: AppLocalizations.of(context).tr('taskPickDate'));
    if (d != null) setState(() => _due = assignmentDueOn(d, _due));
  }

  /// Время срока (13.11.2026: «время очень важно»); без даты — сегодня.
  Future<void> _pickTime() async {
    final now = DateTime.now();
    final base = _due ?? DateTime(now.year, now.month, now.day);
    final t = await showWheelTimePicker(context,
        initial: dueHasTime(_due) ? TimeOfDay(hour: base.hour, minute: base.minute) : const TimeOfDay(hour: 18, minute: 0),
        title: AppLocalizations.of(context).tr('time'),
        minuteInterval: 5);
    if (t == null) return;
    setState(() => _due = DateTime(base.year, base.month, base.day, t.hour, t.minute));
  }

  /// Дата из чипа — со временем, выбранным раньше.
  void _setDay(DateTime day) => setState(() => _due = assignmentDueOn(day, _due));

  Future<void> _submit() async {
    final account = _account;
    if (account == null || _to.isEmpty || _title.text.trim().isEmpty || _sending) return;
    // Исполнитель вне организации рабочего ящика — «Проверьте получателей»;
    // «Защита данных» и обязательное шифрование — как у письма.
    final text = [_title.text, _note.text, ...?_checks, _checkCtrl.text].join('\n');
    if (!await confirmOutgoing(context, account, [for (final a in _to) a.email],
        text: text, files: [for (final f in _files) f.name])) {
      return;
    }
    if (!mounted) return;
    setState(() => _sending = true);
    await ref.read(assignmentServiceProvider).create(
          account: account,
          title: _title.text.trim(),
          description: _note.text,
          assignees: List.of(_to),
          due: _due,
          important: _important,
          files: List.of(_files),
          // Недописанный пункт в поле — тоже пункт.
          checklist: [...?_checks, if (_checkCtrl.text.trim().isNotEmpty) _checkCtrl.text.trim()],
          source: _source,
          parent: widget.parent,
        );
    if (mounted) Navigator.of(context).pop(true);
  }

  /// Перейти в «Новый проект» с тем, что уже введено.
  void _toProject() {
    final nav = Navigator.of(context);
    final root = Navigator.of(context, rootNavigator: true).context;
    final title = _title.text.trim(), note = _note.text.trim();
    final account = _account?.id;
    nav.pop(false);
    unawaited(showProjectEditor(root, accountId: account, title: title, description: note));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final muted = AppColors.mutedText(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final tomorrow = today.add(const Duration(days: 1));
    final week = TaskReschedule.nextWeek(now);
    bool same(DateTime? a, DateTime b) => a != null && a.year == b.year && a.month == b.month && a.day == b.day;
    final custom = _due != null && !same(_due, today) && !same(_due, tomorrow) && !same(_due, week);
    final account = _account;
    final multi = ref.watch(accountsProvider).length > 1;
    Widget label(String t) => Padding(
          padding: const EdgeInsets.only(top: Space.m, bottom: Space.xs),
          child: Text(t, style: theme.textTheme.labelLarge?.copyWith(color: muted)),
        );
    Widget person(EmailAddress a, {bool chosen = false}) {
      final name = a.label;
      final avatar = HeroEmailAvatar(
        emailId: 'asg_pick_${a.email}',
        initial: initialOf(name),
        color: HeroEmailAvatar.colorForEmail(a.email),
        radius: 12,
        hero: false,
        email: a.email,
      );
      return chosen
          ? InputChip(avatar: avatar, label: Text(name), onDeleted: () => setState(() => _to.remove(a)))
          : ActionChip(avatar: avatar, label: Text(name), onPressed: () => _add(a));
    }

    final suggest = [
      for (final a in _suggest)
        if (!_to.any((x) => x.email.toLowerCase() == a.email.toLowerCase())) a,
    ];
    return UnsavedGuard(
      isDirty: _dirty,
      listenable: Listenable.merge([_title, _note, _checkCtrl]),
      child: Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Icon(AppIcons.assignment_ind, color: theme.colorScheme.primary),
              const SizedBox(width: Space.s),
              Text(l10n.tr(widget.parent == null ? 'assignSheetTitle' : 'newSubtask'),
                  style: theme.textTheme.titleLarge),
            ]),
            if (widget.parent != null)
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  l10n.tr('assignPartOf').replaceAll('{title}', widget.parent!.row.title),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            if (_source != null)
              Padding(
                padding: const EdgeInsets.only(top: Space.xs),
                child: Text(
                  l10n.tr('assignFromMail').replaceAll('{subject}', _source!.subject),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: muted),
                ),
              ),
            // С какого ящика уйдёт поручение (просьба владельца 12.11.2026).
            if (multi && account != null) ...[
              const SizedBox(height: Space.m),
              AssignmentAccountField(
                accounts: ref.watch(accountsProvider),
                selected: account.id,
                onChanged: (id) => setState(() => _accountId = id),
              ),
            ],
            label(l10n.tr('assignWhatHint')),
            TextField(
              controller: _title,
              autofocus: widget.sourceEmailId == null,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: l10n.tr('assignWhatHint')),
            ),
            label(l10n.tr('assignWho')),
            Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
              for (final a in _to) person(a, chosen: true),
              ActionChip(
                avatar: const Icon(AppIcons.person_add, size: 18),
                label: Text(l10n.tr('assignAddPeople')),
                onPressed: () => unawaited(_pickPeople()),
              ),
            ]),
            if (suggest.isNotEmpty) ...[
              const SizedBox(height: Space.xs),
              Text(l10n.tr('assignSuggest'), style: theme.textTheme.bodySmall?.copyWith(color: muted)),
              const SizedBox(height: Space.xs),
              Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [for (final a in suggest) person(a)]),
            ],
            label(l10n.tr('assignDueTitle')),
            Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
              ChoiceChip(label: Text(l10n.tr('today')), selected: same(_due, today), onSelected: (_) => _setDay(today)),
              ChoiceChip(
                  label: Text(l10n.tr('tomorrow')), selected: same(_due, tomorrow), onSelected: (_) => _setDay(tomorrow)),
              ChoiceChip(
                  label: Text(l10n.tr('laterNextWeek')), selected: same(_due, week), onSelected: (_) => _setDay(week)),
              ChoiceChip(
                label: Text(custom ? DateFormat('EEE, d MMM', l10n.localeCode).format(_due!) : l10n.tr('taskPickDate')),
                selected: custom,
                onSelected: (_) => unawaited(_pickDate()),
              ),
              ChoiceChip(
                  label: Text(l10n.tr('noDueDate')), selected: _due == null, onSelected: (_) => setState(() => _due = null)),
            ]),
            // Время срока — отдельным чипом: снять — крестиком.
            const SizedBox(height: Space.xs),
            Align(
              alignment: Alignment.centerLeft,
              child: dueHasTime(_due)
                  ? InputChip(
                      key: const ValueKey('assign_time'),
                      avatar: const Icon(AppIcons.schedule, size: 18),
                      label: Text(l10n.tr('calUntilTime').replaceAll('{time}', ClockFormat.time(l10n.localeCode).format(_due!))),
                      onPressed: () => unawaited(_pickTime()),
                      onDeleted: () => setState(() => _due = DateTime(_due!.year, _due!.month, _due!.day)),
                    )
                  : ActionChip(
                      key: const ValueKey('assign_time'),
                      avatar: const Icon(AppIcons.schedule, size: 18),
                      label: Text(l10n.tr('time')),
                      onPressed: () => unawaited(_pickTime()),
                    ),
            ),
            label(l10n.tr('assignNote')),
            TextField(
              controller: _note,
              minLines: 2,
              maxLines: 6,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(),
            ),
            // Файлы и «Важное» (как вложения и приоритет в Jira и Битрикс24).
            const SizedBox(height: Space.s),
            Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
              FilterChip(
                key: const ValueKey('assign_important'),
                avatar: Icon(AppIcons.priority_high, size: 18, color: _important ? null : muted),
                label: Text(l10n.tr('assignImportant')),
                selected: _important,
                showCheckmark: false,
                onSelected: (v) => setState(() => _important = v),
              ),
              for (final f in _files)
                InputChip(
                  avatar: const Icon(AppIcons.attach_file, size: 16),
                  label: Text(f.name, overflow: TextOverflow.ellipsis),
                  onDeleted: () => setState(() => _files.remove(f)),
                ),
              ActionChip(
                key: const ValueKey('assign_files'),
                avatar: const Icon(AppIcons.attach_file, size: 18),
                label: Text(l10n.tr('projAddFiles')),
                onPressed: () async {
                  List<AssignmentFile> picked = const [];
                  try {
                    picked = await pickAssignmentFiles();
                  } catch (_) {}
                  if (picked.isNotEmpty && mounted) setState(() => _files.addAll(picked));
                },
              ),
              if (_checks == null)
                ActionChip(
                  key: const ValueKey('assign_checklist'),
                  avatar: const Icon(AppIcons.checklist, size: 18),
                  label: Text(l10n.tr('projChecklist')),
                  onPressed: () => setState(() => _checks = []),
                ),
            ]),
            if (_checks != null) ...[
              label(l10n.tr('projChecklist')),
              for (var i = 0; i < _checks!.length; i++)
                Row(children: [
                  Icon(AppIcons.check_box_outline_blank, size: 20, color: muted),
                  const SizedBox(width: Space.s),
                  Expanded(child: Text(_checks![i], style: theme.textTheme.bodyMedium)),
                  IconButton(
                    tooltip: l10n.tr('delete'),
                    icon: const Icon(AppIcons.close, size: 18),
                    onPressed: () => setState(() => _checks!.removeAt(i)),
                  ),
                ]),
              TextField(
                key: const ValueKey('assign_check_input'),
                controller: _checkCtrl,
                autofocus: _checks!.isEmpty,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                    hintText: l10n.tr('projAddCheck'), prefixIcon: const Icon(AppIcons.add), isDense: true),
                onSubmitted: _addCheck,
              ),
            ],
            const SizedBox(height: Space.s),
            Text(
              [
                l10n.tr('assignEachNote'),
              ].join(' '),
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            // Большая работа из частей — проект с этапами (12.11.2026).
            if (widget.parent == null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: const ValueKey('assign_to_project'),
                  onPressed: _sending ? null : _toProject,
                  icon: const Icon(AppIcons.account_tree, size: 18),
                  label: Text(l10n.tr('assignToProject')),
                ),
              ),
            const SizedBox(height: Space.s),
            FilledButton.icon(
              onPressed: _to.isEmpty || _title.text.trim().isEmpty || _sending ? null : () => unawaited(_submit()),
              icon: _sending
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(AppIcons.send, size: 18),
              label: Text(l10n.tr('assignSend')),
            ),
          ]),
        ),
      ),
    ),
    );
  }
}

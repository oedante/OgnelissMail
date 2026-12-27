// lib/features/mail/providers/peek_buttons.dart
// Кнопки карточки письма по удержанию (12.12.2026). Пользователи на форуме:
// «нашёл возможность редактирования вот этих иконок? Порядок изменить и/или
// отключить ненужные (много места занимают)»; владелец: «Давай совмести
// вариант 1 и вариант 2. Оптимизирует значки и дадим возможность
// пользователям настроить значки».
//
// - Под карточкой — до пяти кнопок ([PeekButtons.row]), порядок свой;
//   по умолчанию — как раньше: «Ответить всем» («Ответить», если отвечать
//   больше некому), «Переслать», «Прочитано», «На контроль» (без контроля —
//   флаг), «От кого».
// - В «Ещё» — всё остальное тремя группами ([mailCardGroups]); кнопки ряда
//   не повторяются; ненужное можно скрыть ([PeekButtons.hidden]).
// - Раскладка — [mailCardLayout]: общая для списка писем и беседы. Экран —
//   «Настройки → Список писем → Кнопки карточки письма»
//   (peek_buttons_screen.dart).

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_icons.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/peek_card.dart' show PeekAction, PeekGroup;

/// Действие карточки письма. Имя — ключ в настройках: не переименовывать.
enum MailCardAction {
  reply,
  replyAll,
  replyFiles,
  forward,
  sender,
  createEvent,
  createTask,
  read,
  flag,
  control,
  later,
  categories,
  pin,
  mute,
  select,
  move,
  archive,
  ognaArchive,
  junk,
  block,
  sweep,
  delete,
}

/// Группы развёрнутого «Ещё»: подпись (ключ строки; null — без подписи) и
/// действия по порядку. Ответ и «Создать» — одной группой без подписи: от
/// «Ответа» после кнопок ряда обычно оставалась одна кнопка.
const mailCardGroups = <(String?, List<MailCardAction>)>[
  (null, [
    MailCardAction.reply,
    MailCardAction.replyAll,
    MailCardAction.replyFiles,
    MailCardAction.forward,
    MailCardAction.sender,
    MailCardAction.createEvent,
    MailCardAction.createTask,
    // «Выбрать» — не перемещение (стояло в «Переместить» до 27.12.2026).
    MailCardAction.select,
  ]),
  ('peekGroupMark', [
    MailCardAction.read,
    MailCardAction.flag,
    MailCardAction.control,
    MailCardAction.later,
    MailCardAction.categories,
    MailCardAction.pin,
    MailCardAction.mute,
  ]),
  ('peekGroupMove', [
    MailCardAction.move,
    MailCardAction.archive,
    MailCardAction.ognaArchive,
    MailCardAction.junk,
    MailCardAction.block,
    MailCardAction.sweep,
    MailCardAction.delete,
  ]),
];

/// Замена кнопки ряда, которой у письма нет: письмо лично мне — «Ответить»
/// вместо «Ответить всем»; «Контроль» выключен — флаг вместо «На контроль».
const mailCardFallback = <MailCardAction, MailCardAction>{
  MailCardAction.replyAll: MailCardAction.reply,
  MailCardAction.control: MailCardAction.flag,
};

/// Значок действия — на экране настройки (в карточке значок задаёт лента:
/// «Прочитано» и «Не прочитано» — разные).
IconData mailCardIcon(MailCardAction a) => switch (a) {
      MailCardAction.reply => AppIcons.reply,
      MailCardAction.replyAll => AppIcons.reply_all,
      MailCardAction.replyFiles => AppIcons.attach_file,
      MailCardAction.forward => AppIcons.forward,
      MailCardAction.sender => AppIcons.person_search,
      MailCardAction.createEvent => AppIcons.event,
      MailCardAction.createTask => AppIcons.check_box,
      MailCardAction.read => AppIcons.mark_email_read,
      MailCardAction.flag => AppIcons.flag,
      MailCardAction.control => AppIcons.task_alt,
      MailCardAction.later => AppIcons.watch_later,
      MailCardAction.categories => AppIcons.label,
      MailCardAction.pin => AppIcons.push_pin,
      MailCardAction.mute => AppIcons.notifications_off,
      MailCardAction.select => AppIcons.checklist,
      MailCardAction.move => AppIcons.drive_file_move,
      MailCardAction.archive => AppIcons.archive,
      MailCardAction.ognaArchive => AppIcons.inventory_2,
      MailCardAction.junk => AppIcons.report,
      MailCardAction.block => AppIcons.block,
      MailCardAction.sweep => AppIcons.cleaning_services,
      MailCardAction.delete => AppIcons.delete,
    };

/// Название действия на экране настройки.
String mailCardLabel(MailCardAction a, AppLocalizations l10n) => switch (a) {
      MailCardAction.reply => l10n.tr('reply'),
      MailCardAction.replyAll => l10n.tr('replyAll'),
      MailCardAction.replyFiles => l10n.tr('replyWithAttachments'),
      MailCardAction.forward => l10n.tr('forward'),
      MailCardAction.sender => l10n.tr('searchContactFrom'),
      MailCardAction.createEvent => l10n.tr('createEvent'),
      MailCardAction.createTask => l10n.tr('createTask'),
      MailCardAction.read => l10n.tr('peekButtonsRead'),
      MailCardAction.flag => l10n.tr('flag'),
      MailCardAction.control => l10n.tr('controlSet'),
      MailCardAction.later => l10n.tr('later'),
      MailCardAction.categories => l10n.tr('categoriesTitle'),
      MailCardAction.pin => l10n.tr('pinMail'),
      MailCardAction.mute => l10n.tr('convMute'),
      MailCardAction.select => l10n.tr('selectEmails'),
      MailCardAction.move => l10n.tr('moveTo'),
      MailCardAction.archive => l10n.tr('archiveLbl'),
      MailCardAction.ognaArchive => l10n.tr('toOgnaArchive'),
      MailCardAction.junk => l10n.tr('moveToJunk'),
      MailCardAction.block => l10n.tr('blockSender'),
      MailCardAction.sweep => l10n.tr('sweepShort'),
      MailCardAction.delete => l10n.delete,
    };

/// Действие открытого письма: кнопка панели под письмом или пункт её «Ещё»
/// (2.7.21; отзыв на форуме 15.12.2026: «поправили только в списке писем, а
/// если внутри письма на нижней панели нажать „ещё“ — остаётся полный набор
/// иконок»). Что стоит на панели, в «Ещё» не повторяется. С 2.7.22
/// (владелец 16.12.2026: «эти кнопки нельзя изменить, а только изменить
/// порядок») на панель ставится любое действие: «Ответить», «Переслать»,
/// «Позже», «Удалить» — тоже отсюда, а убранные с панели уходят в «Ещё».
/// [more] — сама кнопка «Ещё»: только на панели. «Сохранить PDF» и «Печать»
/// делали одно и то же — одна кнопка. Имя — ключ в настройках: не
/// переименовывать.
enum MailMoreAction {
  replyFiles,
  quickReplies,
  asEml,
  archive,
  move,
  read,
  flag,
  importance,
  control,
  categories,
  junk,
  block,
  sweep,
  createEvent,
  createTask,
  assign,
  rule,
  ognaArchive,
  pdf,
  share,
  find,
  sender,
  window,
  translate,
  details,
  originalColors,
  senderFiles,
  redownload,
  mute,
  recall,
  reply,
  replyAll,
  forward,
  later,
  delete,
  more,
}

/// Группы «Ещё» открытого письма: подпись (ключ строки) и действия по
/// порядку — как были (1.8.8). Кнопки, стоящие на панели, пропускаются
/// ([mailMoreLayout]); [MailMoreAction.more] — ни в одной группе.
const mailMoreGroups = <(String, List<MailMoreAction>)>[
  ('actionsRespond', [
    MailMoreAction.reply,
    MailMoreAction.replyAll,
    MailMoreAction.forward,
    MailMoreAction.replyFiles,
    MailMoreAction.quickReplies,
    MailMoreAction.asEml,
  ]),
  ('actionsOrganize', [
    MailMoreAction.later,
    MailMoreAction.archive,
    MailMoreAction.move,
    MailMoreAction.read,
    MailMoreAction.flag,
    MailMoreAction.importance,
    MailMoreAction.control,
    MailMoreAction.categories,
    MailMoreAction.junk,
    MailMoreAction.block,
    MailMoreAction.sweep,
    MailMoreAction.delete,
  ]),
  ('actionsCreate', [
    MailMoreAction.createEvent,
    MailMoreAction.createTask,
    MailMoreAction.assign,
    MailMoreAction.rule,
  ]),
  ('actionsSave', [MailMoreAction.ognaArchive, MailMoreAction.pdf, MailMoreAction.share]),
  ('actionsMore', [
    MailMoreAction.find,
    MailMoreAction.sender,
    MailMoreAction.window,
    MailMoreAction.translate,
    MailMoreAction.details,
    MailMoreAction.originalColors,
    MailMoreAction.senderFiles,
    MailMoreAction.redownload,
    MailMoreAction.mute,
    MailMoreAction.recall,
  ]),
];

/// Значок действия «Ещё» открытого письма — на экране настройки.
IconData mailMoreIcon(MailMoreAction a) => switch (a) {
      MailMoreAction.replyFiles => AppIcons.attach_file,
      MailMoreAction.quickReplies => AppIcons.quickreply,
      MailMoreAction.asEml => AppIcons.attach_email,
      MailMoreAction.archive => AppIcons.archive,
      MailMoreAction.move => AppIcons.drive_file_move,
      MailMoreAction.read => AppIcons.mark_email_read,
      MailMoreAction.flag => AppIcons.flag,
      MailMoreAction.importance => AppIcons.priority_high,
      MailMoreAction.control => AppIcons.task_alt,
      MailMoreAction.categories => AppIcons.label,
      MailMoreAction.junk => AppIcons.report,
      MailMoreAction.block => AppIcons.block,
      MailMoreAction.sweep => AppIcons.cleaning_services,
      MailMoreAction.createEvent => AppIcons.event,
      MailMoreAction.createTask => AppIcons.check_box,
      MailMoreAction.assign => AppIcons.assignment_ind,
      MailMoreAction.rule => AppIcons.rule,
      MailMoreAction.ognaArchive => AppIcons.inventory_2,
      MailMoreAction.pdf => AppIcons.picture_as_pdf,
      MailMoreAction.share => AppIcons.share,
      MailMoreAction.find => AppIcons.search,
      MailMoreAction.sender => AppIcons.person_search,
      MailMoreAction.window => AppIcons.open_in_new,
      MailMoreAction.translate => AppIcons.translate,
      MailMoreAction.details => AppIcons.info,
      MailMoreAction.originalColors => AppIcons.palette,
      MailMoreAction.senderFiles => AppIcons.attach_file,
      MailMoreAction.redownload => AppIcons.sync,
      MailMoreAction.mute => AppIcons.notifications_off,
      MailMoreAction.recall => AppIcons.undo,
      MailMoreAction.reply => AppIcons.reply,
      MailMoreAction.replyAll => AppIcons.reply_all,
      MailMoreAction.forward => AppIcons.forward,
      MailMoreAction.later => AppIcons.watch_later,
      MailMoreAction.delete => AppIcons.delete,
      MailMoreAction.more => AppIcons.more_horiz,
    };

/// Название действия «Ещё» открытого письма на экране настройки.
String mailMoreLabel(MailMoreAction a, AppLocalizations l10n) => switch (a) {
      MailMoreAction.replyFiles => l10n.tr('replyWithAttachments'),
      MailMoreAction.quickReplies => l10n.tr('quickReplies'),
      MailMoreAction.asEml => l10n.tr('asEml'),
      MailMoreAction.archive => l10n.tr('archiveLbl'),
      MailMoreAction.move => l10n.tr('moveTo'),
      MailMoreAction.read => l10n.tr('peekButtonsRead'),
      MailMoreAction.flag => l10n.tr('flag'),
      MailMoreAction.importance => l10n.tr('importance'),
      MailMoreAction.control => l10n.tr('controlSet'),
      MailMoreAction.categories => l10n.tr('categoriesTitle'),
      MailMoreAction.junk => l10n.tr('moveToJunk'),
      MailMoreAction.block => l10n.tr('blockSender'),
      MailMoreAction.sweep => l10n.tr('sweepShort'),
      MailMoreAction.createEvent => l10n.tr('createEvent'),
      MailMoreAction.createTask => l10n.tr('createTask'),
      MailMoreAction.assign => l10n.tr('assignSheetTitle'),
      MailMoreAction.rule => l10n.tr('ruleShort'),
      MailMoreAction.ognaArchive => l10n.tr('toOgnaArchive'),
      MailMoreAction.pdf => l10n.tr('mailMorePdfPrint'),
      MailMoreAction.share => l10n.tr('share'),
      MailMoreAction.find => l10n.tr('findInMail'),
      MailMoreAction.sender => l10n.tr('searchContactFrom'),
      MailMoreAction.window => l10n.tr('openInNewWindow'),
      MailMoreAction.translate => l10n.tr('translate'),
      MailMoreAction.details => l10n.tr('messageDetails'),
      MailMoreAction.originalColors => l10n.tr('mailOriginalColors'),
      MailMoreAction.senderFiles => l10n.tr('senderFiles'),
      MailMoreAction.redownload => l10n.tr('redownload'),
      MailMoreAction.mute => l10n.tr('convMute'),
      MailMoreAction.recall => l10n.tr('recallMessage'),
      MailMoreAction.reply => l10n.tr('reply'),
      MailMoreAction.replyAll => l10n.tr('replyAll'),
      MailMoreAction.forward => l10n.tr('forward'),
      MailMoreAction.later => l10n.tr('later'),
      MailMoreAction.delete => l10n.delete,
      MailMoreAction.more => l10n.tr('more'),
    };

/// Частые действия «Ещё» открытого письма — видны сразу, одной группой без
/// подписи; остальные — за «Все действия» (26.12.2026, обзор интерфейса:
/// до 24 кнопок сразу — нужную долго искать). Ответ, пересылка, «Позже» и
/// «Удалить» — здесь же: в «Ещё» они, только если сняты с панели. «Отозвать»
/// бывает лишь у своих отправленных и нужно быстро.
const mailMoreMain = <MailMoreAction>[
  MailMoreAction.recall,
  MailMoreAction.reply,
  MailMoreAction.replyAll,
  MailMoreAction.forward,
  MailMoreAction.later,
  MailMoreAction.archive,
  MailMoreAction.move,
  MailMoreAction.read,
  MailMoreAction.flag,
  MailMoreAction.control,
  MailMoreAction.categories,
  MailMoreAction.junk,
  MailMoreAction.createTask,
  MailMoreAction.createEvent,
  MailMoreAction.pdf,
  MailMoreAction.find,
  MailMoreAction.delete,
];

/// Группы «Ещё» открытого письма: сначала частые ([mailMoreMain]), затем
/// редкие по группам ([PeekGroup.rare]). Скрытое пользователем ([hidden]) и
/// то, чего у письма нет ([build] вернул null), пропускаются, пустые
/// группы — тоже.
List<PeekGroup> mailMoreLayout(
  Set<MailMoreAction> hidden,
  PeekAction? Function(MailMoreAction a) build,
  AppLocalizations l10n,
) {
  final main = <PeekAction>[
    for (final a in mailMoreMain)
      if (!hidden.contains(a)) ?build(a),
  ];
  final out = <PeekGroup>[if (main.isNotEmpty) PeekGroup(items: main)];
  for (final (title, items) in mailMoreGroups) {
    final shown = <PeekAction>[
      for (final a in items)
        if (!hidden.contains(a) && !mailMoreMain.contains(a)) ?build(a),
    ];
    if (shown.isNotEmpty) out.add(PeekGroup(title: l10n.tr(title), items: shown, rare: true));
  }
  return out;
}

/// Выбор пользователя: кнопки под карточкой (по порядку, до [maxRow]),
/// действия, скрытые из «Ещё» карточки, и из «Ещё» открытого письма
/// ([mailHidden], 2.7.21).
class PeekButtons {
  final List<MailCardAction> row;
  final Set<MailCardAction> hidden;
  final Set<MailMoreAction> mailHidden;
  const PeekButtons({required this.row, this.hidden = const {}, this.mailHidden = const {}});

  static const maxRow = 5;

  /// Как было до настройки (1.6.30–2.7.19).
  static const defaultRow = [
    MailCardAction.replyAll,
    MailCardAction.forward,
    MailCardAction.read,
    MailCardAction.control,
    MailCardAction.sender,
  ];

  static const defaults = PeekButtons(row: defaultRow);

  bool get isDefault => listEquals(row, defaultRow) && hidden.isEmpty && mailHidden.isEmpty;

  /// Ряд, как его показать: действие, которого нет совсем ([available] —
  /// false: «Контроль» выключен), заменено ([mailCardFallback]) или убрано.
  List<MailCardAction> shownRow(bool Function(MailCardAction) available) {
    final out = <MailCardAction>[];
    for (final a in row) {
      var x = a;
      if (!available(x)) {
        final fb = mailCardFallback[x];
        if (fb == null || !available(fb) || row.contains(fb)) continue;
        x = fb;
      }
      if (!out.contains(x)) out.add(x);
    }
    return out;
  }
}

/// Собрать действие для карточки: null — у этого письма его нет (письмо
/// лично мне — «Ответить всем», не беседа — «Без уведомлений»…). [inRow] —
/// кнопка под карточкой (подписи короче: «От кого», а не «Письма
/// отправителя»); [alsoInRow] — действие уже в ряду, а это его вариант для
/// «Ещё» (флаг: в ряду ставит и снимает, в «Ещё» — «Срок флажка»).
typedef MailCardBuild = PeekAction? Function(MailCardAction a, {required bool inRow, bool alsoInRow});

/// Ряд под карточкой и группы «Ещё» по выбору [cfg].
({List<PeekAction> row, List<PeekGroup> more}) mailCardLayout(
  PeekButtons cfg,
  MailCardBuild build,
  AppLocalizations l10n,
) {
  final used = <MailCardAction>{};
  final row = <PeekAction>[];
  for (final a in cfg.row) {
    var eff = a;
    var x = build(a, inRow: true);
    if (x == null) {
      final fb = mailCardFallback[a];
      if (fb != null && !cfg.row.contains(fb)) {
        eff = fb;
        x = build(fb, inRow: true);
      }
    }
    if (x != null && !used.contains(eff) && row.length < PeekButtons.maxRow) {
      used.add(eff);
      row.add(x);
    }
  }
  final more = <PeekGroup>[];
  for (final (title, items) in mailCardGroups) {
    final shown = <PeekAction>[];
    for (final a in items) {
      if (cfg.hidden.contains(a)) continue;
      final x = used.contains(a)
          ? (a == MailCardAction.flag ? build(a, inRow: false, alsoInRow: true) : null)
          : build(a, inRow: false);
      if (x != null) shown.add(x);
    }
    if (shown.isNotEmpty) more.add(PeekGroup(title: title == null ? null : l10n.tr(title), items: shown));
  }
  return (row: row, more: more);
}

class PeekButtonsNotifier extends Notifier<PeekButtons> {
  static const rowKey = 'peek_buttons_row';
  static const hiddenKey = 'peek_buttons_hidden';
  static const mailHiddenKey = 'mail_more_hidden';

  static MailCardAction? _named(String name) => MailCardAction.values.where((v) => v.name == name).firstOrNull;
  static MailMoreAction? _mailNamed(String name) => MailMoreAction.values.where((v) => v.name == name).firstOrNull;

  @override
  PeekButtons build() {
    final prefs = ref.read(sharedPrefsProvider);
    final rawRow = prefs.getStringList(rowKey);
    final rawHidden = prefs.getStringList(hiddenKey) ?? const [];
    final rawMail = prefs.getStringList(mailHiddenKey) ?? const [];
    final row = rawRow == null
        ? PeekButtons.defaultRow
        : <MailCardAction>{for (final n in rawRow) ?_named(n)}.take(PeekButtons.maxRow).toList();
    return PeekButtons(
      row: List.unmodifiable(row),
      hidden: Set.unmodifiable(<MailCardAction>{for (final n in rawHidden) ?_named(n)}),
      mailHidden: Set.unmodifiable(<MailMoreAction>{for (final n in rawMail) ?_mailNamed(n)}),
    );
  }

  Future<void> setRow(List<MailCardAction> row) async {
    final clean = row.toSet().take(PeekButtons.maxRow).toList();
    state = PeekButtons(row: List.unmodifiable(clean), hidden: state.hidden, mailHidden: state.mailHidden);
    await ref.read(sharedPrefsProvider).setStringList(rowKey, [for (final a in clean) a.name]);
  }

  /// Кнопку — в конец ряда (если в нём меньше пяти).
  Future<void> add(MailCardAction a) async {
    if (state.row.contains(a) || state.row.length >= PeekButtons.maxRow) return;
    await setRow([...state.row, a]);
  }

  Future<void> remove(MailCardAction a) => setRow([for (final x in state.row) if (x != a) x]);

  /// Переставить кнопку ряда (ReorderableListView: [to] — до удаления [from]).
  Future<void> move(int from, int to) async {
    final list = [...state.row];
    if (from < 0 || from >= list.length) return;
    if (to > from) to -= 1;
    final v = list.removeAt(from);
    list.insert(to.clamp(0, list.length), v);
    await setRow(list);
  }

  /// Показывать действие в «Ещё» или нет.
  Future<void> setShown(MailCardAction a, bool shown) async {
    final hidden = {...state.hidden};
    shown ? hidden.remove(a) : hidden.add(a);
    state = PeekButtons(row: state.row, hidden: Set.unmodifiable(hidden), mailHidden: state.mailHidden);
    await ref.read(sharedPrefsProvider).setStringList(hiddenKey, [for (final a in hidden) a.name]);
  }

  /// Показывать действие в «Ещё» открытого письма или нет.
  Future<void> setMailShown(MailMoreAction a, bool shown) async {
    final hidden = {...state.mailHidden};
    shown ? hidden.remove(a) : hidden.add(a);
    state = PeekButtons(row: state.row, hidden: state.hidden, mailHidden: Set.unmodifiable(hidden));
    await ref.read(sharedPrefsProvider).setStringList(mailHiddenKey, [for (final a in hidden) a.name]);
  }

  Future<void> reset() async {
    final prefs = ref.read(sharedPrefsProvider);
    await prefs.remove(rowKey);
    await prefs.remove(hiddenKey);
    await prefs.remove(mailHiddenKey);
    state = PeekButtons.defaults;
  }
}

final peekButtonsProvider = NotifierProvider<PeekButtonsNotifier, PeekButtons>(PeekButtonsNotifier.new);

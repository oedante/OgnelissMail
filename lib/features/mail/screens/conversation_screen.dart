// lib/features/mail/screens/conversation_screen.dart
// Беседы как в OfficeMail (п. 6 проверки 05.10, фаза Ф2 UI_REDESIGN.md):
// строка беседы в списке → экран беседы (письма карточками, самое новое
// сверху) → письмо с листанием «2 / 8» и стрелками к соседним письмам.
//
// Оба экрана подписаны на БД: прочтение, удаление и новое письмо в беседе
// видны сразу, без перезагрузки.

import '../../compose/minimized_compose.dart' show MinimizedComposeButton;
import '../../../core/utils/subject_prefix.dart';
import '../../../widgets/common/paging_slop.dart';
import '../../../widgets/common/undo_strip.dart';
import '../../../widgets/common/undo_manager.dart';
import '../../../core/utils/text_safe.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter/foundation.dart' show compute, listEquals, visibleForTesting;
import 'package:html/parser.dart' as html_parser;
import 'package:material_ui/material_ui.dart';
import '../../contacts/widgets/person_card.dart';
import '../../../core/theme/app_icons.dart';
import '../../../widgets/ui/confirm_dialog.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/navigation/app_router.dart' show conversationMessagePath;
import '../../../core/theme/tokens.dart';
import '../../../core/theme/mail_page_color.dart';
import '../../../services/background/work_scheduler.dart';
import '../widgets/mail_html_view.dart' show MailHtmlView, MailWebViewPool;
import '../../../core/utils/app_date_format.dart';
import '../../../data/database/app_database.dart';
import '../../../data/models/email_model.dart';
import '../../../data/models/folder_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../services/mail/draft_sync_service.dart' show DraftSyncService;
import '../../../services/mail/special_folders.dart';
import '../../../services/mail/sent_placeholder.dart' show SentPlaceholder;
import '../../../core/security/mail_body_processor.dart' show MailBodyProcessor;
import '../../../l10n/app_localizations.dart';
import '../../../services/mail/email_actions_service.dart';
import '../../../widgets/common/hero_email_transition.dart';
import '../../../widgets/common/readable_width.dart';
import '../providers/mail_providers.dart';
import '../providers/mail_open_cache.dart';
import 'dart:async';
import 'package:flutter_slidable/flutter_slidable.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/theme/app_theme.dart';
import '../../settings/providers/settings_provider.dart';
import '../../settings/screens/swipe_settings_screen.dart' show conversationSwipeActions;
import '../widgets/control_sheet.dart' show applyControl, ControlChoice;
import '../widgets/later_sheet.dart' show postponeEmails;
import 'conversation_files_screen.dart' show openConversationFiles;
import 'mail_detail_screen.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/common/swipe_action_indicator.dart';
import '../../../widgets/common/swipe_done.dart';
import '../../../widgets/common/slidable_spring_back.dart';
import '../providers/folder_names.dart' show localizedFolderName, localizedFolderLabel;
import '../widgets/mail_peek_card.dart';
import '../widgets/move_folder_picker.dart';
import '../../../services/mail/own_addresses.dart';
import '../../../widgets/common/quick_long_press.dart';
import '../../../widgets/common/peek_card.dart' show peekAnchorOf;
import '../widgets/peek_helpers.dart';
import '../providers/delivery_status_provider.dart' show deliveryTicksProvider, deliveryTickOf;
import '../widgets/mail_find.dart';
import '../widgets/pending_send_strip.dart';
import '../widgets/quick_reply_bar.dart';
import '../providers/drawer_prefs.dart' show convChatOrderProvider, quickReplyBarProvider;
import '../providers/peek_buttons.dart';
import '../../../widgets/common/inline_notice.dart' show showActionError, showInlineError, showInlineNotice;
import '../../../services/notifications/account_notify_mode.dart' show ConversationNotify;
import '../providers/conversation_mute.dart';
import '../../../services/mail/reply_drafts.dart' show ReplyDraft, conversationReplyDrafts, replyDraftsProvider;
import '../../../widgets/ui/app_menu_button.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../../core/theme/appearance.dart' show AppearanceLook, ListDensity;
import '../../../services/rules/spam_guard.dart' show spamGuardProvider;
import '../widgets/spam_learn.dart' show junkUndoText;
import '../../../widgets/ui/empty_state.dart';
import '../widgets/mail_marks.dart';
import '../../../core/utils/motion.dart';
import '../../../widgets/common/bottom_notices.dart';
import '../../../widgets/common/glass_surface.dart';
import '../../../widgets/ui/motion_widgets.dart';

/// Письма беседы и другие копии каждого из них (письмо самому себе лежит и в
/// «Отправленных», и во «Входящих»: одна карточка с обеими метками папок;
/// «Прочитать все» и «Удалить беседу» — и для копий). Копии в служебных
/// папках Gmail не входят: это то же письмо на сервере.
typedef _ConvRows = ({List<EmailModel> emails, Map<String, List<EmailModel>> copies});

/// Письма беседы из БД, самое новое первым — строки без тел (1.5.9): раньше
/// каждое изменение таблицы писем (во время синхронизации — несколько раз в
/// секунду) перечитывало тексты всех писем длинной беседы. Изменения других
/// писем экран не перерисовывают. Превью, которого нет в строке (IMAP),
/// берётся из начала текста.
///
/// 2.6.8 (замечание владельца 21.11.2026: «карточки в беседах иногда новые
/// верхние письма отображают пустыми, а потом подгружают. Часто если только
/// отправил»):
/// - превью спрашивается заново, пока его нет: текст догружается в базу
///   «тихо» (без оповещения списков), а раньше письмо спрашивали один раз —
///   карточка оставалась пустой до постороннего изменения таблицы. Пока есть
///   пустые карточки — проверка каждые [_previewRetry], не дольше
///   [_previewRetries] раз; письмо только с HTML — начало HTML без разметки;
/// - временная строка отправленного письма ([SentPlaceholder]) не
///   показывается рядом с пришедшей серверной копией
///   ([conversationWithoutPlaceholders]).
const _previewRetry = Duration(seconds: 3);
const _previewRetries = 20;

Stream<_ConvRows> _watchConversation(AppDatabase db, String conversationId, String accountId) {
  final previews = <String, String>{};
  bool noPreview(Email r) => (r.bodyPreview ?? '').trim().isEmpty && (previews[r.id] ?? '').isEmpty;
  late final StreamController<_ConvRows> ctrl;
  StreamSubscription<List<Email>>? sub;
  Timer? retry;
  List<Email>? last;
  var tries = 0;
  var seq = 0;

  Future<void> emit(List<Email> all) async {
    final my = ++seq;
    final dropped = <String, List<Email>>{};
    final rows = conversationWithoutPlaceholders(AppDatabase.dedupCopies(all, copies: dropped));
    final need = [for (final r in rows) if (noPreview(r)) r.id];
    if (need.isNotEmpty) {
      try {
        previews.addAll(await db.previewsFromBody(accountId, need));
        final still = [for (final id in need) if ((previews[id] ?? '').isEmpty) id];
        if (still.isNotEmpty) {
          final heads = await db.htmlHeads(accountId, still);
          if (heads.isNotEmpty) {
            final plain = await MailBodyProcessor.htmlToPlainAll(heads);
            plain.forEach((id, t) {
              final p = previewOf(t);
              if (p != null) previews[id] = p;
            });
          }
        }
      } catch (e) {
        AppLogger.debug('Беседа: превью из текста — $e');
      }
    }
    if (my != seq || ctrl.isClosed) return;
    ctrl.add((
      emails: [
        for (final r in rows)
          emailModelFromRow((r.bodyPreview ?? '').trim().isEmpty && previews[r.id] != null
              ? r.copyWith(bodyPreview: Value(previews[r.id]))
              : r),
      ],
      copies: {
        for (final d in dropped.entries)
          d.key: [
            for (final c in d.value)
              if (!AppDatabase.isGmailVirtualCopy(c)) emailModelFromRow(c),
          ],
      },
    ));
    retry?.cancel();
    if (rows.any(noPreview) && tries < _previewRetries) {
      retry = Timer(_previewRetry, () {
        tries++;
        final l = last;
        if (l != null) unawaited(emit(l));
      });
    }
  }

  ctrl = StreamController<_ConvRows>(
    onListen: () {
      sub = db
          .watchConversationLight(conversationId: conversationId, accountId: accountId, dedup: false)
          .distinct((a, b) => listEquals(a, b))
          .listen((all) {
        last = all;
        tries = 0;
        unawaited(emit(all));
      }, onError: ctrl.addError);
    },
    onCancel: () async {
      retry?.cancel();
      await sub?.cancel();
    },
  );
  return ctrl.stream;
}

/// Беседа без временных строк отправленных писем ([SentPlaceholder]),
/// у которых уже есть серверная копия: то же письмо от того же адреса с той
/// же темой, не раньше чем за 5 минут до временной строки. Убирает их и
/// синхронизация, но до неё в беседе было бы два одинаковых письма
/// (замечание владельца 21.11.2026: «дублирование писем в беседах»).
@visibleForTesting
List<Email> conversationWithoutPlaceholders(List<Email> rows) {
  if (!rows.any((r) => r.id.startsWith(SentPlaceholder.prefix))) return rows;
  String subj(Email r) => r.subject.trim().toLowerCase();
  return [
    for (final r in rows)
      if (!r.id.startsWith(SentPlaceholder.prefix) ||
          !rows.any((x) =>
              !x.id.startsWith(SentPlaceholder.prefix) &&
              x.fromEmail.trim().toLowerCase() == r.fromEmail.trim().toLowerCase() &&
              subj(x) == subj(r) &&
              !x.receivedAt.isBefore(r.receivedAt.subtract(const Duration(minutes: 5)))))
        r,
  ];
}

// ─────────────────────────────────────────────────────────────────────────────
// Экран беседы
// ─────────────────────────────────────────────────────────────────────────────

class ConversationScreen extends ConsumerStatefulWidget {
  final String conversationId;
  final String accountId;

  const ConversationScreen({
    super.key,
    required this.conversationId,
    required this.accountId,
  });

  @override
  ConsumerState<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends ConsumerState<ConversationScreen> {
  late final Stream<_ConvRows> _stream;

  /// Черновики ящика (1.10.5): черновик ответа — в беседе, хоть на сервере
  /// у него своя беседа (conversationReplyDrafts).
  late final Stream<List<EmailModel>> _drafts;
  bool _busy = false;

  /// Письмо, на которое отвечает строка внизу после свайпа «Ответить» (2.0.0,
  /// план 08.11.2026, как в мессенджере); null — самое новое.
  EmailModel? _replyTo;

  // ── Поиск по беседе (2.2.0, план 08.11.2026 «из мессенджеров») ──
  // Тексты писем — из базы целиком (в карточках — только начало); письма
  // с совпадением выделены, остальные приглушены, ↑ ↓ — к соседнему
  // письму с совпадением; открытое письмо показывает тот же поиск.
  final MailFindController _find = MailFindController();
  bool _searching = false;

  /// Текст письма для поиска (тема, отправитель, текст), id → строчными.
  Map<String, String>? _texts;
  final ScrollController _scroll = ScrollController();
  final Map<String, GlobalKey> _cardKeys = {};
  String? _revealed;

  // ── «↓ N новых» (2.2.0, план 08.11.2026 «из мессенджеров»: беседа как
  // чат) ──
  // Беседа прокручена от последнего письма — кнопка «к последнему»; письма,
  // пришедшие за это время (не свои), — числом на ней. Последнее письмо — у
  // начала ленты (offset 0) в обоих порядках: «как чат» — снизу (reverse),
  // иначе — сверху.
  bool _atLatest = true;
  int _newCount = 0;
  Set<String>? _seenIds;

  static const _latestSlack = 240.0;

  void _onScroll() {
    final at = !_scroll.hasClients || _scroll.offset < _latestSlack;
    if (at == _atLatest) return;
    setState(() {
      _atLatest = at;
      if (at) _newCount = 0;
    });
  }

  /// Новые письма беседы (не свои) — к счётчику, если беседа прокручена от
  /// последнего письма.
  void _trackNew(List<EmailModel> shown, Set<String> own) {
    final seen = _seenIds;
    if (seen == null) {
      _seenIds = {for (final e in shown) e.id};
      return;
    }
    var fresh = 0;
    for (final e in shown) {
      if (seen.add(e.id) && !e.isDraft && !own.contains(e.from.email.trim().toLowerCase())) fresh++;
    }
    if (fresh == 0 || _atLatest) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_atLatest) setState(() => _newCount += fresh);
    });
  }

  void _toLatest() {
    setState(() => _newCount = 0);
    if (!_scroll.hasClients) return;
    final far = _scroll.offset > 4000;
    // Издалека — прыжком почти до конца и короткой прокруткой (не листать
    // сотни писем).
    if (far) _scroll.jumpTo(800);
    Motion.scrollTo(context, _scroll, 0);
  }

  @override
  void dispose() {
    _find.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _startSearch() async {
    setState(() => _searching = true);
    // Начало текста каждого письма, а не письма целиком (2.6.8): в длинной
    // беседе полные тексты с цитатами — десятки мегабайт.
    final sources = await ref
        .read(databaseProvider)
        .conversationSearchSources(conversationId: widget.conversationId, accountId: widget.accountId);
    final texts = await compute(conversationSearchTexts, sources);
    if (mounted) setState(() => _texts = texts);
  }

  void _stopSearch() {
    _find.setQuery('');
    setState(() {
      _searching = false;
      _revealed = null;
    });
  }

  /// Показать письмо с текущим совпадением: карточка построена — к ней;
  /// нет (далеко в ленте) — сначала примерно по номеру, потом точно.
  void _revealCard(String id, int index, int count, [int tries = 0]) {
    final ctx = _cardKeys[id]?.currentContext;
    if (ctx != null) {
      unawaited(Scrollable.ensureVisible(ctx, alignment: 0.15, duration: Motion.ms(context, Motion.scroll)));
      return;
    }
    if (tries > 3 || !_scroll.hasClients) return;
    final pos = _scroll.position;
    pos.jumpTo((pos.maxScrollExtent * index / (count > 1 ? count - 1 : 1)).clamp(0.0, pos.maxScrollExtent));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _revealCard(id, index, count, tries + 1);
    });
  }

  @override
  void initState() {
    super.initState();
    final db = ref.read(databaseProvider);
    _find.addListener(() {
      if (mounted) setState(() {});
    });
    _scroll.addListener(_onScroll);
    _stream = _watchConversation(db, widget.conversationId, widget.accountId);
    // Таблица писем меняется при каждой синхронизации — экран беседы
    // перестраивается, только когда черновики правда изменились (2.0.0,
    // план 08.11.2026, «черновики беседы — distinct»).
    _drafts = db.watchDraftsLight(widget.accountId).map((rows) {
      // Серверная копия своего черновика, который правится или ещё не
      // выгружен (2.6.8), — не второй карточкой рядом с ним.
      _shadow = _shadowOf(rows);
      return [for (final r in rows) if (!_shadow.contains('${r.accountId}|${r.id}')) emailModelFromRow(r)];
    }).distinct(sameDraftList);
  }

  Set<String> _shadow = const {};

  Set<String> _shadowOf(List<Email> rows) {
    try {
      return DraftSyncService.shadowed(ref.read(sharedPrefsProvider), rows);
    } catch (_) {
      return const {};
    }
  }

  /// Письма беседы и её черновики ответов, самое новое — первым.
  List<EmailModel> _withDrafts(List<EmailModel> emails, List<EmailModel>? drafts, Map<String, ReplyDraft> links) {
    if (drafts == null || drafts.isEmpty) return emails;
    // Копия черновика с заголовками ответа встаёт в беседу сама.
    if (_shadow.isNotEmpty) emails = [for (final e in emails) if (!_shadow.contains('${e.accountId}|${e.id}')) e];
    final found = conversationReplyDrafts(
      drafts: drafts,
      conversation: emails,
      accountId: widget.accountId,
      conversationId: widget.conversationId,
      replyDrafts: links,
    );
    if (found.isEmpty) return emails;
    return [...emails, ...found]..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
  }

  void _open(EmailModel e) {
    HapticFeedback.selectionClick();
    if (e.isDraft || e.folderId == 'drafts') {
      context.push('/compose?draftId=${Uri.encodeQueryComponent(e.id)}'
          '&accountId=${Uri.encodeQueryComponent(e.accountId)}');
      return;
    }
    // Письмо готовится, пока экран выезжает (и картинки подписи — тоже).
    ref.read(mailOpenCacheProvider).prefetch(e.accountId, e.id, images: true);
    context.push(conversationMessagePath(widget.conversationId, e.id,
        accountId: e.accountId, find: _searching && _find.active ? _find.query : null));
  }

  Future<void> _markAllRead(List<EmailModel> emails) async {
    final account = ref.read(accountsProvider).where((a) => a.id == widget.accountId).firstOrNull;
    if (account == null) return;
    final byFolder = <String, List<String>>{};
    for (final e in emails.where((e) => !e.isRead)) {
      (byFolder[e.folderId] ??= []).add(e.id);
    }
    if (byFolder.isEmpty) return;
    setState(() => _busy = true);
    try {
      final actions = ref.read(emailActionsProvider);
      for (final entry in byFolder.entries) {
        await actions.batchSetRead(account, entry.value, entry.key, true);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// [copies] — другие копии писем беседы (письмо самому себе — и в
  /// «Отправленных»): удаляются вместе с письмами, в счёт не входят.
  Future<void> _deleteAll(List<EmailModel> emails, AppLocalizations l10n,
      {List<EmailModel> copies = const []}) async {
    final account = ref.read(accountsProvider).where((a) => a.id == widget.accountId).firstOrNull;
    if (account == null) return;
    final trashId = await ref
        .read(databaseProvider)
        .folderIdOfType(widget.accountId, FolderType.trash.index);
    if (trashId == null) {
      // Плашки скрыты (19.10) — строкой на экране.
      showInlineError(l10n.tr('trashFolderNotFound'));
      return;
    }
    final toMove = emails.where((e) => e.folderId != trashId).toList();
    if (toMove.isEmpty || !mounted) return;
    final ok = await confirmDestructive(context,
        title: l10n.tr('convDeleteTitle'),
        message: l10n.tr('convDeleteBody').replaceAll('{n}', '${toMove.length}'));
    if (!ok || !mounted) return;
    setState(() => _busy = true);
    final byFolder = <String, List<String>>{};
    for (final e in [...toMove, ...copies.where((c) => c.folderId != trashId)]) {
      (byFolder[e.folderId] ??= []).add(e.id);
    }
    try {
      final actions = ref.read(emailActionsProvider);
      for (final entry in byFolder.entries) {
        await actions.batchMove(account, entry.value, entry.key, trashId);
      }
      AppLogger.info('Беседа удалена (${toMove.length})');
      if (mounted && Navigator.of(context).canPop()) Navigator.of(context).pop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ── Свайпы и меню письма в беседе ──

  ActionPane? _pane(SwipeAction a, EmailModel e, AppLocalizations l10n, {required bool fromStart}) {
    if (a == SwipeAction.none || !conversationSwipeActions.contains(a)) return null;
    final settings = ref.read(settingsProvider);
    if (a == SwipeAction.control && !settings.mailControl) return null;
    final removes = a == SwipeAction.archive || a == SwipeAction.delete || a == SwipeAction.moveToJunk;
    final (icon, label, base) = _look(a, e, l10n);
    final tone = SwipeTone.of(context, base);
    return ActionPane(
      // Панель на месте, значок у края — виден с первых миллиметров (1.6.21).
      motion: const BehindMotion(),
      extentRatio: 0.28,
      dismissible: SafeDismissiblePane(
        dismissThreshold: 0.4,
        closeOnCancel: true,
        confirmDismiss: removes
            ? null
            : () async {
                unawaited(_run(a, e, l10n));
                return false;
              },
        onDismissed: () => unawaited(_run(a, e, l10n)),
      ),
      // Не дотянули до порога — строка возвращается, кнопка не остаётся
      // открытой (одно правило свайпов, 2.2.0).
      children: [
        SlidableSpringBack(
          dismissThreshold: 0.4,
          child: CustomSlidableAction(
          onPressed: (_) => unawaited(_run(a, e, l10n)),
          backgroundColor: Colors.transparent,
          foregroundColor: tone.$2,
          padding: EdgeInsets.zero,
          child: Semantics(
            label: label,
            button: true,
            child: ExcludeSemantics(
              child: SwipeActionIndicator(
                icon: icon,
                label: label,
                color: tone.$2,
                fromStart: fromStart,
                atEdge: true,
                extentRatio: 0.28,
                armAt: 0.4,
                background: tone.$1,
                animated: settings.swipeAnimated && !Motion.off(context),
              ),
            ),
          ),
        ),
        ),
      ],
    );
  }

  (IconData, String, Color) _look(SwipeAction a, EmailModel e, AppLocalizations l10n) => switch (a) {
        SwipeAction.markRead => (
            e.isRead ? AppIcons.mark_email_unread : AppIcons.mark_email_read,
            l10n.tr(e.isRead ? 'markUnread' : 'markRead'),
            AppColors.infoBlue
          ),
        SwipeAction.flag => (AppIcons.flag, l10n.tr('flag'), AppColors.warningYellow),
        SwipeAction.archive => (AppIcons.archive, l10n.tr('archiveLbl'), AppColors.primaryBlue),
        SwipeAction.delete => (AppIcons.delete, l10n.delete, AppColors.errorRed),
        SwipeAction.moveToJunk => (AppIcons.report, l10n.tr('moveToJunk'), AppColors.accentOrange),
        SwipeAction.moveTo => (AppIcons.drive_file_move, l10n.tr('moveTo'), AppColors.primaryBlue),
        SwipeAction.snooze => (AppIcons.watch_later, l10n.tr('later'), AppColors.accentOrange),
        SwipeAction.control => (AppIcons.task_alt, l10n.tr(e.controlState == 0 ? 'controlSet' : 'controlClear'), AppColors.successGreen),
        SwipeAction.reply => (AppIcons.reply, l10n.tr('reply'), AppColors.primaryBlue),
        SwipeAction.forward => (AppIcons.forward, l10n.tr('forward'), AppColors.primaryBlue),
        _ => (AppIcons.more_horiz, '', AppColors.infoBlue),
      };

  /// Убранные свайпом письма до конца окна «Вернуть» (07.11.2026: в беседе
  /// удаление, архив и спам выполнялись сразу и без отмены, в ленте — с ней).
  final Set<String> _hidden = {};

  /// Перенос с «Вернуть», как в ленте: письмо сразу скрыто, перенос — через
  /// 7 секунд, «Вернуть» показывает его снова.
  void _moveWithUndo(EmailModel e, String text, Future<void> Function() execute) {
    setState(() => _hidden.add(e.id));
    void show() {
      if (mounted) setState(() => _hidden.remove(e.id));
    }
    EmailUndoManager.perform(
      context,
      UndoableAction(description: text, execute: execute, undo: () async {}, onUndo: show, onSettled: show),
    );
  }

  Future<void> _run(SwipeAction a, EmailModel e, AppLocalizations l10n) async {
    final account = ref.read(accountsProvider).where((x) => x.id == e.accountId).firstOrNull;
    if (account == null) return;
    final actions = ref.read(emailActionsProvider);
    final db = ref.read(databaseProvider);
    unawaited(HapticFeedback.selectionClick());
    if (mounted) {
      showSwipeDone(context, a, e, l10n, control: e.controlState, onUndo: () => unawaited(_undo(a, e)));
    }
    try {
      switch (a) {
        case SwipeAction.markRead:
          await actions.setRead(account, e.id, e.folderId, !e.isRead);
        case SwipeAction.flag:
          await actions.setFlag(account, e.id, e.folderId, !e.isFlagged);
        // «Архив» и «Спам» — с распознаванием по названию (SpecialFolders,
        // 1.7.2+106); нет папки — строкой с подсказкой, а не молча.
        case SwipeAction.archive:
          final to = await SpecialFolders.resolve(db, ref.read(sharedPrefsProvider), e.accountId, SpecialKind.archive);
          if (to == null) showInlineError(l10n.tr('archiveFolderNotFound'));
          if (to != null && to != e.folderId) {
            _moveWithUndo(e, l10n.tr('emailMoved'), () => actions.moveTo(account, e.id, e.folderId, to));
          }
        case SwipeAction.moveToJunk:
          final junk = await SpecialFolders.resolve(db, ref.read(sharedPrefsProvider), e.accountId, SpecialKind.junk);
          if (junk == null) showInlineError(l10n.tr('junkFolderNotFound'));
          if (junk != null && junk != e.folderId) {
            // Отправитель запоминается (01.12.2026, SpamGuard).
            final guard = ref.read(spamGuardProvider);
            final text = await junkUndoText(ref, account, e, l10n);
            if (mounted) {
              _moveWithUndo(e, text, () async {
                await actions.moveTo(account, e.id, e.folderId, junk);
                await guard.learnSpam(account, e);
              });
            }
          }
        case SwipeAction.delete:
          _moveWithUndo(e, l10n.tr('emailDeleted'), () => actions.delete(account, e.id, e.folderId));
        // «Переместить» (1.15.0, замечание владельца 07.11.2026: в беседе его
        // не было) — папки ящика письма.
        case SwipeAction.moveTo:
          final to = mounted ? await pickMoveFolder(context, ref, e) : null;
          if (to != null && to != e.folderId) await actions.moveTo(account, e.id, e.folderId, to);
        case SwipeAction.snooze:
          if (mounted) await postponeEmails(context, ref, [e]);
        case SwipeAction.control:
          await applyControl(ref, e, ControlChoice(clear: e.controlState != 0));
        case SwipeAction.reply:
          // Строка ответа внизу — ответ именно на это письмо (как в
          // мессенджере); без неё — редактор, как раньше.
          if (mounted && ref.read(quickReplyBarProvider)) {
            setState(() => _replyTo = e);
          } else if (mounted) {
            unawaited(context.push('/compose?replyToId=${Uri.encodeQueryComponent(e.id)}'
                '&accountId=${Uri.encodeQueryComponent(e.accountId)}'));
          }
        case SwipeAction.forward:
          if (mounted) {
            unawaited(context.push('/compose?forwardFromId=${Uri.encodeQueryComponent(e.id)}'
                '&accountId=${Uri.encodeQueryComponent(e.accountId)}'));
          }
        default:
          break;
      }
    } catch (err) {
      AppLogger.warning('Беседа — действие ${a.name}: $err');
      if (mounted) showActionError(err, AppLocalizations.of(context));
    }
  }

  /// «Отменить» на плашке свайпа (2.2.0): как было до действия.
  Future<void> _undo(SwipeAction a, EmailModel e) async {
    final account = ref.read(accountsProvider).where((x) => x.id == e.accountId).firstOrNull;
    if (account == null) return;
    final actions = ref.read(emailActionsProvider);
    try {
      switch (a) {
        case SwipeAction.markRead:
          await actions.setRead(account, e.id, e.folderId, e.isRead);
        case SwipeAction.flag:
          await actions.setFlag(account, e.id, e.folderId, e.isFlagged);
        case SwipeAction.control:
          final db = ref.read(databaseProvider);
          await db.setControlState(e.id, e.accountId, e.controlState);
          ref.read(emailsProvider.notifier).applyLocalFlags(e.id, controlState: e.controlState);
          ref.read(controlRevisionProvider.notifier).state++;
        default:
          break;
      }
    } catch (err) {
      AppLogger.warning('Беседа — отмена ${a.name}: $err');
      if (mounted) showActionError(err, AppLocalizations.of(context));
    }
  }

  /// Карточка письма по удержанию (как в ленте, 1.6.30): кнопки — те же,
  /// что выбраны для ленты (12.12.2026, [peekButtonsProvider]); действий,
  /// которых в беседе нет («От кого», «Чистка»…), здесь нет. Касание
  /// карточки — открыть письмо.
  void _peek(BuildContext cardCtx, EmailModel e, AppLocalizations l10n) {
    unawaited(HapticFeedback.mediumImpact());
    final anchor = peekAnchorOf(cardCtx);
    final own = {for (final a in ref.read(accountsProvider)) ...OwnAddresses.of(a)};
    final all = peekWantsReplyAll(e, own);
    final account = ref.read(accountsProvider).where((a) => a.id == e.accountId).firstOrNull;
    final invite = peekCanRespondInvite(account, e);
    final buttons = ref.read(peekButtonsProvider);
    // Приглашение (1.6.47): ответ прямо из карточки — и ответ письмом.
    final cfg = invite ? PeekButtons(row: const [MailCardAction.replyAll], hidden: buttons.hidden) : buttons;
    final layout = mailCardLayout(
        cfg, (a, {required inRow, alsoInRow = false}) =>
            _cardAction(e, a, l10n, inRow: inRow, alsoInRow: alsoInRow, all: all),
        l10n);
    unawaited(showMailPeek(
      context,
      email: e,
      anchor: anchor,
      previewLines: ref.read(settingsProvider).peekPreviewLines,
      onOpen: () => _open(e),
      fetchFile: (a) => peekFetchFile(ref, account, e, a, l10n),
      openFile: (a, path) => peekOpenFile(context, e, a, path),
      actions: [
        if (invite && account != null) ...peekInviteActions(context, ref, account, e, l10n),
        ...layout.row,
      ],
      // «Ещё» — все действия по группам здесь же (1.6.49+95), вместо шторки.
      moreLabel: l10n.tr('peekMore'),
      more: layout.more,
      customizeLabel: l10n.tr('peekButtonsCustomize'),
      onCustomize: () => context.push('/settings/peek-buttons'),
    ));
  }

  /// Действие карточки письма беседы; null — в беседе его нет.
  PeekAction? _cardAction(EmailModel e, MailCardAction a, AppLocalizations l10n,
      {required bool inRow, bool alsoInRow = false, required bool all}) {
    PeekAction act(SwipeAction s) {
      final (icon, label, _) = _look(s, e, l10n);
      return PeekAction(
        icon: icon,
        label: label,
        filled: (s == SwipeAction.flag && e.isFlagged) || (s == SwipeAction.control && e.controlState != 0),
        color: s == SwipeAction.delete ? AppColors.errorText(context) : null,
        onTap: () => unawaited(_run(s, e, l10n)),
      );
    }

    final q = 'replyToId=${Uri.encodeQueryComponent(e.id)}&accountId=${Uri.encodeQueryComponent(e.accountId)}';
    final draft = e.isDraft || e.folderId == 'drafts';
    return switch (a) {
      MailCardAction.reply =>
        PeekAction(icon: AppIcons.reply, label: l10n.tr('reply'), onTap: () => context.push('/compose?$q')),
      MailCardAction.replyAll => all
          ? PeekAction(
              icon: AppIcons.reply_all, label: l10n.tr('replyAll'), onTap: () => context.push('/compose?$q&replyAll=true'))
          : null,
      // Ответ с файлами исходного письма (14.11.2026).
      MailCardAction.replyFiles => e.hasFiles
          ? PeekAction(
              icon: AppIcons.attach_file,
              label: l10n.tr('replyWithAttachments'),
              onTap: () => context.push('/compose?$q&withAttachments=true'))
          : null,
      MailCardAction.forward => act(SwipeAction.forward),
      MailCardAction.read => inRow
          ? PeekAction(
              icon: e.isRead ? AppIcons.mark_email_unread : AppIcons.mark_email_read,
              label: l10n.tr(e.isRead ? 'peekUnread' : 'peekRead'),
              onTap: () => unawaited(_run(SwipeAction.markRead, e, l10n)),
            )
          : act(SwipeAction.markRead),
      // Флаг в беседе — поставить и снять, без срока: «Срока флажка» здесь
      // нет, и флаг под карточкой в «Ещё» не повторяется.
      MailCardAction.flag => alsoInRow ? null : act(SwipeAction.flag),
      MailCardAction.control => !ref.read(settingsProvider).mailControl
          ? null
          : inRow
              ? PeekAction(
                  icon: AppIcons.task_alt,
                  filled: e.controlState != 0,
                  // На контроле — кнопка снимает (1.7.2: подпись не менялась).
                  label: l10n.tr(e.controlState == 0 ? 'peekControl' : 'peekControlOff'),
                  onTap: () => unawaited(_run(SwipeAction.control, e, l10n)),
                )
              : act(SwipeAction.control),
      MailCardAction.later => act(SwipeAction.snooze),
      MailCardAction.move => draft ? null : act(SwipeAction.moveTo),
      MailCardAction.archive => act(SwipeAction.archive),
      MailCardAction.junk => act(SwipeAction.moveToJunk),
      MailCardAction.delete => act(SwipeAction.delete),
      _ => null,
    };
  }

  /// «Без уведомлений» / «Включить уведомления» (1.8.13): новые письма
  /// беседы — молча, строкой вверху — что сделано.
  Future<void> _toggleMute(AppLocalizations l10n) async {
    unawaited(HapticFeedback.selectionClick());
    final muted = await ref.read(mutedConversationsProvider.notifier).toggle(widget.accountId, widget.conversationId);
    if (mounted) showInlineNotice(l10n.tr(muted ? 'convMutedNotice' : 'convUnmutedNotice'));
  }

  /// Подпись дня между письмами (1.6.49, как в Telegram): «Сегодня»,
  /// «Вчера», «17 октября».
  String _dayLabel(DateTime d, AppLocalizations l10n) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(d.year, d.month, d.day);
    if (day == today) return l10n.tr('today');
    if (day == today.subtract(const Duration(days: 1))) return l10n.tr('yesterday');
    return DateFormat(day.year == today.year ? 'd MMMM' : 'd MMMM y', l10n.localeCode).format(day);
  }

  static bool _sameDay(DateTime a, DateTime b) {
    final x = a.toLocal(), y = b.toLocal();
    return x.year == y.year && x.month == y.month && x.day == y.day;
  }

  /// Письмо, на которое отвечает строка внизу: самое новое, не черновик.
  EmailModel? _replyTarget(List<EmailModel> emails) =>
      emails.where((e) => !e.isDraft && e.folderId != 'drafts').firstOrNull;

  /// Ответ на письмо беседы в полном редакторе.
  void _reply(EmailModel e, {bool all = false}) =>
      unawaited(context.push('/compose?replyToId=${Uri.encodeQueryComponent(e.id)}'
          '&accountId=${Uri.encodeQueryComponent(e.accountId)}${all ? '&replyAll=true' : ''}'));

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final chat = ref.watch(convChatOrderProvider);
    final quickReply = ref.watch(quickReplyBarProvider);
    final links = ref.watch(replyDraftsProvider);
    return StreamBuilder<List<EmailModel>>(
      stream: _drafts,
      builder: (context, draftSnap) => StreamBuilder<_ConvRows>(
      stream: _stream,
      builder: (context, snap) {
        // Письма беседы — для «Прочитать все», «Удалить беседу», ответа
        // внизу; показ — с черновиками ответов (1.10.5).
        // Письма, убранные свайпом и ждущие «Вернуть», — не показывать.
        final emails = snap.data?.emails.where((e) => !_hidden.contains(e.id)).toList();
        final shown = emails == null ? null : _withDrafts(emails, draftSnap.data, links);
        final copies = snap.data?.copies ?? const <String, List<EmailModel>>{};
        // Заголовок беседы — без «RE:», «FW:» (21.11.2026).
        final subject = (emails != null && emails.isNotEmpty) ? SubjectPrefix.display(emails.first.subject) : '';
        final latest = emails == null ? null : _replyTarget(emails);
        final picked = _replyTo == null || emails == null
            ? null
            : emails.where((x) => x.id == _replyTo!.id && x.accountId == _replyTo!.accountId).firstOrNull;
        final target = picked ?? latest;
        final hasUnread = emails != null && emails.any((e) => !e.isRead);
        final own = {
          for (final a in ref.watch(accountsProvider)) ...OwnAddresses.of(a),
        };
        if (shown != null) _trackNew(shown, {for (final o in own) o.toLowerCase()});
        final settings = ref.watch(settingsProvider);
        final muted = ref.watch(mutedConversationsProvider
            .select((m) => m.contains(ConversationNotify.key(widget.accountId, widget.conversationId))));

        // Письмо [i] (самое новое — 0) карточкой; над ним — подпись дня,
        // если день сменился (в порядке показа).
        // Поиск по беседе: письма с совпадением сверху вниз, как на экране.
        final q = _searching && _find.active ? _find.query.trim().toLowerCase() : '';
        final texts = _texts;
        List<String>? hitOrder;
        if (q.isNotEmpty && texts != null && shown != null) {
          final top = chat ? shown.reversed : shown;
          hitOrder = [for (final e in top) if (texts[e.id]?.contains(q) ?? false) e.id];
        }
        final hits = hitOrder?.toSet();
        final currentHit =
            hitOrder == null || hitOrder.isEmpty ? null : hitOrder[_find.current.clamp(0, hitOrder.length - 1)];
        if (_searching) {
          final order = hitOrder;
          final sig = q.isEmpty || currentHit == null ? null : '$q|$currentHit';
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_searching) return;
            if (q.isNotEmpty && texts != null) _find.report(order?.length ?? 0);
            if (sig != null && sig != _revealed && shown != null) {
              _revealed = sig;
              final idx = shown.indexWhere((e) => e.id == currentHit);
              // Номер в ленте: «чат» — снизу вверх, иначе — после счётчика.
              final listIndex = chat ? idx : idx + 1;
              _revealCard(currentHit!, listIndex, shown.length + 1);
            }
          });
        }

        // ✓/✓✓ своих писем — по отчётам о доставке и прочтении (2.2.0).
        final ticks = ref.watch(deliveryTicksProvider).value;
        final folderById = {
          for (final f in ref.watch(accountFoldersProvider(widget.accountId)).value ?? const <FolderModel>[]) f.id: f,
        };

        Widget messageAt(int i) {
          final list = shown!;
          final e = list[i];
          final mine = own.contains(e.from.email.trim().toLowerCase());
          // Над письмом в показе: в «чате» — более старое (i + 1), иначе —
          // более новое (i - 1).
          final neighbour = chat ? (i + 1 < list.length ? list[i + 1] : null) : (i > 0 ? list[i - 1] : null);
          final newDay = neighbour == null || !_sameDay(neighbour.receivedAt, e.receivedAt);
          // Свайпы в беседе — свой набор (Настройки → Свайпы → «В беседе»),
          // удержание — карточка с действиями.
          // Черновик — без свайпов и карточки действий: нажатие открывает
          // редактор, удалить — там же или в «Черновиках».
          final draft = e.isDraft || e.folderId == 'drafts';
          final card = Slidable(
            key: ValueKey('conv_${e.accountId}_${e.id}'),
            startActionPane: draft ? null : _pane(settings.swipeConvLeft, e, l10n, fromStart: true),
            endActionPane: draft ? null : _pane(settings.swipeConvRight, e, l10n, fromStart: false),
            // Касание — письмо читается из базы заранее (тело готовится при
            // нажатии).
            child: Listener(
              onPointerDown: (_) => ref.read(mailOpenCacheProvider).prefetch(e.accountId, e.id, body: false),
              child: Builder(
                builder: (cardCtx) => _MessageCard(
                  email: e,
                  mine: mine,
                  tick: mine ? deliveryTickOf(ticks, e) : null,
                  folders: conversationFolderChips([e, ...?copies[e.id]], folderById, mine: mine, l10n: l10n),
                  control: settings.mailControl ? e.controlState : 0,
                  onTap: () => _open(e),
                  // Карточка письма с быстрыми действиями, как в ленте
                  // (1.6.30); полный список — «Ещё…».
                  onLongPress: draft ? null : () => _peek(cardCtx, e, l10n),
                ),
              ),
            ),
          );
          // Поиск по беседе: письмо с совпадением — рамкой (текущее — цветом
          // акцента), без совпадения — приглушено.
          Widget shownCard = card;
          if (hits != null) {
            final hit = hits.contains(e.id);
            final current = hit && currentHit == e.id;
            shownCard = KeyedSubtree(
              key: _cardKeys.putIfAbsent(e.id, GlobalKey.new),
              child: AnimatedOpacity(
                opacity: hit ? 1 : 0.4,
                duration: Motion.ms(context, Motion.swap),
                child: !hit
                    ? card
                    : DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          borderRadius: Radii.cardAll,
                          border: Border.all(
                            color: current ? theme.colorScheme.primary : theme.colorScheme.outline,
                            width: current ? 2 : 1,
                          ),
                        ),
                        child: card,
                      ),
              ),
            );
          }
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            if (newDay) _DayChip(label: _dayLabel(e.receivedAt.toLocal(), l10n)),
            // Свои — правее, чужие — левее (1.6.49, как пузыри в чате).
            Padding(
              padding: mine ? const EdgeInsets.only(left: Space.xl) : const EdgeInsets.only(right: Space.xl),
              child: shownCard,
            ),
          ]);
        }

        final header = Padding(
          padding: const EdgeInsets.fromLTRB(Space.xs, 0, Space.xs, Space.s),
          child: Text(
            l10n.tr('convCount').replaceAll('{n}', '${shown?.length ?? 0}'),
            style: theme.textTheme.labelMedium?.copyWith(color: AppColors.threadMuted(theme)),
          ),
        );

        return Scaffold(
          // Свёрнутые письма (2.7.18) — «Вернуться к письму».
          floatingActionButton: const MinimizedComposeButton(),
          // Карточки писем отличимы от фона при любом оттенке «Оформления».
          backgroundColor: AppColors.threadFill(theme),
          appBar: TextScaleCapBar(child: AppBar(
            title: Text(
              subject.isEmpty ? l10n.tr('noSubject') : subject,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium,
            ),
            // «Прочитать все» и «Удалить беседу» — вверху (1.6.49): внизу —
            // строка ответа, как в мессенджере.
            actions: [
              // Поиск по беседе (2.2.0).
              if (!_searching && emails != null && emails.isNotEmpty)
                IconButton(
                  tooltip: l10n.tr('convFind'),
                  icon: const Icon(AppIcons.search),
                  onPressed: () => unawaited(_startSearch()),
                ),
              // Беседа без уведомлений (1.8.13) — значок на виду, как у
              // чата «без звука» в Telegram; нажатие включает уведомления.
              if (muted)
                IconButton(
                  tooltip: l10n.tr('convUnmute'),
                  icon: Icon(AppIcons.notifications_off, color: theme.colorScheme.onSurfaceVariant),
                  onPressed: () => unawaited(_toggleMute(l10n)),
                ),
              if (hasUnread)
                IconButton(
                  tooltip: l10n.tr('markAllRead'),
                  icon: const Icon(AppIcons.done_all),
                  onPressed: _busy ? null : () => _markAllRead([...emails, for (final c in copies.values) ...c]),
                ),
              if (emails != null && emails.isNotEmpty)
                AppMenuButton<String>(
                  tooltip: l10n.tr('more'),
                  onSelected: (v) {
                    switch (v) {
                      case 'files':
                        unawaited(openConversationFiles(context,
                            conversationId: widget.conversationId, accountId: widget.accountId));
                      case 'order':
                        unawaited(ref.read(convChatOrderProvider.notifier).set(!chat));
                      case 'mute':
                        unawaited(_toggleMute(l10n));
                      case 'delete':
                        if (!_busy) {
                          unawaited(_deleteAll(emails, l10n, copies: [for (final c in copies.values) ...c]));
                        }
                    }
                  },
                  itemBuilder: (_) => [
                    // Файлы и ссылки беседы (2.2.0, план 08.11.2026).
                    AppMenuEntry(value: 'files', icon: AppIcons.attach_file, label: l10n.tr('convFilesTitle')),
                    AppMenuEntry(value: 'order', icon: AppIcons.forum, label: l10n.tr('convChatOrder'), checked: chat),
                    AppMenuEntry(
                      value: 'mute',
                      icon: muted ? AppIcons.notifications_active : AppIcons.notifications_off,
                      label: l10n.tr(muted ? 'convUnmute' : 'convMute'),
                    ),
                    AppMenuEntry(value: 'delete', icon: AppIcons.delete, label: l10n.tr('convDelete'), destructive: true),
                  ],
                ),
            ],
            // Высота заголовка постоянная: полоска не сдвигает ленту.
            bottom: _searching
                ? MailFindBar(controller: _find, onClose: _stopSearch, hint: l10n.tr('convFindHint'))
                : _ReplyTopBar(
                    busy: _busy,
                    onReply: latest == null ? null : () => _reply(latest),
                    onReplyAll: latest == null || !peekWantsReplyAll(latest, own) ? null : () => _reply(latest, all: true),
                  ),
          )),
          body: Stack(fit: StackFit.expand, children: [
            shown == null
              ? const LoadingCenter()
              : shown.isEmpty
                  ? EmptyState(icon: AppIcons.forum, title: l10n.tr('convEmpty'))
                  : ReadableWidth(
                      maxWidth: ReadableWidth.mailWidth(),
                      child: ListView.separated(
                        controller: _scroll,
                        // «Как чат» — снизу вверх: экран открывается на
                        // последнем письме, новое появляется у строки ответа.
                        reverse: chat,
                        // Шире: меньше полей по краям (замечание 07.10.2026).
                        padding: const EdgeInsets.fromLTRB(Space.s, Space.s, Space.s, Space.xl),
                        itemCount: shown.length + 1,
                        // Письма не слипаются (замечание владельца
                        // 28.12.2026): было 4 точки.
                        separatorBuilder: (_, _) => SizedBox(
                            height: AppearanceLook.of(context).density == ListDensity.compact ? Space.s : Space.m),
                        itemBuilder: (context, i) {
                          // Счётчик писем — вверху экрана в обоих порядках.
                          if (chat) return i == shown.length ? header : messageAt(i);
                          return i == 0 ? header : messageAt(i - 1);
                        },
                      ),
                    ),
            // «Письмо удалено · Вернуть» — как в ленте, поверх списка внизу.
            const Positioned(left: 0, right: 0, bottom: Space.s, child: BottomObstacle(child: UndoStrip())),
            // «↓ N новых»: к последнему письму (2.2.0).
            if (!_atLatest && shown != null && shown.isNotEmpty)
              Positioned(
                right: Space.l,
                bottom: Space.l,
                child: Badge(
                  isLabelVisible: _newCount > 0,
                  label: Text('$_newCount'),
                  child: AppFab.small(
                    overWeb: true,
                    tooltip: _newCount > 0
                        ? l10n.tr('convNewMessages').replaceAll('{n}', '$_newCount')
                        : l10n.tr('convToLatest'),
                    onPressed: _toLatest,
                    icon: Icon(chat ? AppIcons.arrow_downward : AppIcons.arrow_upward),
                  ),
                ),
              ),
          ]),
          // Строка ответа на последнее письмо (1.6.49, как в мессенджере);
          // поднимается над клавиатурой.
          bottomNavigationBar: (target == null || !quickReply)
              ? null
              : BottomObstacle(child: Padding(
                  padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
                  child: WithPendingSends(
                      child: Material(
                    color: theme.colorScheme.surface,
                    // Плавающая карточка (1.7.3) — отступы у неё свои.
                    child: SafeArea(
                      top: false,
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        if (picked != null && picked.id != latest?.id)
                          _ReplyToStrip(email: picked, onClear: () => setState(() => _replyTo = null)),
                        QuickReplyBar(key: ValueKey('qr_conv_${target.accountId}_${target.id}'), email: target),
                      ]),
                    ),
                  )),
                )),
        );
      },
      ),
    );
  }
}

/// «Ответить» и «Ответить всем» под темой беседы (просьба владельца
/// 02.01.2027) — на последнее письмо; не прокручиваются. Ниже — полоска
/// занятости: её место постоянное, лента не сдвигается.
class _ReplyTopBar extends StatelessWidget implements PreferredSizeWidget {
  final bool busy;

  /// null — отвечать не на что: в беседе только черновики или она не
  /// загружена.
  final VoidCallback? onReply;

  /// null — кроме отправителя, отвечать некому.
  final VoidCallback? onReplyAll;
  const _ReplyTopBar({required this.busy, required this.onReply, required this.onReplyAll});

  @override
  Size get preferredSize => Size.fromHeight((onReply == null ? 0 : Sizes.tapTarget + Space.xs) + 2);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // Длинная подпись уменьшается, а не переносится: кнопка остаётся под палец.
    Widget button(String key, IconData icon, String label, VoidCallback onPressed) => Flexible(
          child: FilledButton.tonalIcon(
            key: ValueKey(key),
            style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: Space.m)),
            onPressed: onPressed,
            icon: Icon(icon, size: Sizes.iconInline),
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(l10n.tr(label), maxLines: 1)),
          ),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      if (onReply case final reply?)
        Container(
          height: Sizes.tapTarget + Space.xs,
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs),
          child: Row(children: [
            button('conv_reply', AppIcons.reply, 'reply', reply),
            if (onReplyAll case final all?) ...[
              const SizedBox(width: Space.s),
              button('conv_reply_all', AppIcons.reply_all, 'replyAll', all),
            ],
          ]),
        ),
      SizedBox(height: 2, child: busy ? const LinearProgressIndicator(minHeight: 2) : null),
    ]);
  }
}

/// «Ответ на письмо от …» над строкой ответа: свайпом выбрано не самое
/// новое письмо беседы; крестик — снова отвечать на последнее.
class _ReplyToStrip extends StatelessWidget {
  final EmailModel email;
  final VoidCallback onClear;
  const _ReplyToStrip({required this.email, required this.onClear});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final preview = email.preview.replaceAll(RegExp(r'\s+'), ' ').trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.xs, Space.xs, 0),
      child: Row(children: [
        Container(width: 3, height: 32, color: theme.colorScheme.primary),
        const SizedBox(width: Space.s),
        Icon(AppIcons.reply, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: Space.s),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(l10n.tr('convReplyTo').replaceAll('{name}', email.from.label),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(color: theme.colorScheme.primary)),
            if (preview.isNotEmpty)
              Text(preview,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ]),
        ),
        IconButton(
          tooltip: l10n.tr('cancel'),
          icon: const Icon(AppIcons.close, size: 20),
          onPressed: onClear,
        ),
      ]),
    );
  }
}

/// Подпись дня посередине, как в Telegram.
class _DayChip extends StatelessWidget {
  final String label;
  const _DayChip({required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      // Сверху — ещё и расстояние между письмами: дата ближе к своим письмам.
      padding: const EdgeInsets.only(top: Space.xs, bottom: Space.m),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
          decoration: BoxDecoration(
            color: AppColors.threadChip(theme),
            borderRadius: Radii.chipAll,
          ),
          child: Text(label, style: theme.textTheme.labelMedium?.copyWith(color: AppColors.threadMuted(theme))),
        ),
      ),
    );
  }
}

/// Подписи папок у письма беседы (2.2.0, снимок владельца 09.11.2026:
/// «Входящие» стояли на каждом письме, в том числе на своих, а «Sent» —
/// именем с сервера). Обычное место письма не подписывается: входящее — во
/// «Входящих», своё — в «Отправленных» или во «Входящих» (копия себе);
/// черновики и исходящие — своей строкой. Остальные папки (архив, корзина,
/// спам, свои) — названием по типу папки на языке приложения.
@visibleForTesting
List<String> conversationFolderChips(List<EmailModel> copies, Map<String, FolderModel> folderById,
    {required bool mine, required AppLocalizations l10n}) {
  final out = <String>[];
  for (final c in copies) {
    final f = folderById[c.folderId];
    final type = f?.type ?? _folderTypeByName(c.folderId, c.folderName) ?? FolderType.custom;
    if (type == FolderType.inbox || type == FolderType.drafts || type == FolderType.outbox) continue;
    if (mine && type == FolderType.sent) continue;
    final label = f != null ? localizedFolderName(f, l10n) : localizedFolderLabel((c.folderName ?? '').trim(), l10n);
    if (label.isNotEmpty && !out.contains(label)) out.add(label);
  }
  return out;
}

/// Тип папки, которой нет в списке папок ящика (ещё не прочитан): по id и
/// имени с сервера.
FolderType? _folderTypeByName(String id, String? name) {
  final n = '${name ?? ''} $id'.toLowerCase();
  if (id.toUpperCase() == 'INBOX' || n.contains('inbox') || n.contains('входящ')) return FolderType.inbox;
  if (n.contains('sent') || n.contains('отправлен')) return FolderType.sent;
  return SpecialFolders.typeByName(name ?? '');
}

/// Карточка письма в беседе: аватар, отправитель, время, три строки текста,
/// метка папки (в беседе бывают письма из «Входящих» и «Отправленных»).
/// Свои письма — фото справа и с лёгким оттенком, входящие — фото слева:
/// так в беседе сразу видно, кто кому писал.
class _MessageCard extends StatelessWidget {
  final EmailModel email;
  final bool mine;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Папки письма и его копий, которые стоит назвать
  /// ([conversationFolderChips]): без «Входящих» и без «Отправленных» у своих.
  final List<String> folders;

  /// «На контроле» (0 — нет): отметка, как в ленте.
  final int control;

  /// Своё письмо (2.2.0): false — доставлено (✓), true — прочитано (✓✓),
  /// null — отчётов нет.
  final bool? tick;

  const _MessageCard(
      {required this.email,
      required this.mine,
      required this.onTap,
      this.onLongPress,
      this.folders = const [],
      this.control = 0,
      this.tick});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final unread = !email.isRead;
    final name = email.from.label;
    // Плотность ленты (1.9.x) — и у карточек беседы: поля, портрет, строки.
    final density = AppearanceLook.of(context).density;
    final preview = email.preview.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Фото — в серой рамке (её рисует HeroEmailAvatar для всех портретов).
    // Нажатие на аватар — карточка отправителя (должность, отдел, телефоны).
    final avatar = GestureDetector(
      onTap: () => showPersonCard(context,
          email: email.from.email,
          name: email.from.displayName,
          accountId: email.accountId,
          authResults: email.authResults,
          folder: (account: email.accountId, folder: email.folderId)),
      child: HeroEmailAvatar(
        emailId: '${email.accountId}/${email.id}',
        initial: name.isNotEmpty ? initialOf(name) : '?',
        color: HeroEmailAvatar.colorForEmail(email.from.email),
        email: email.from.email,
        authResults: email.authResults,
        folder: (account: email.accountId, folder: email.folderId),
        radius: switch (density) {
          ListDensity.compact => 16,
          ListDensity.normal => Sizes.avatar / 2,
          ListDensity.comfortable => 22,
        },
        hero: false,
      ),
    );
    // Чужое письмо светлее фона, своё — с цветом акцента; непрочитанное
    // видно по точке и жирному имени.
    return Material(
      color: AppColors.threadCard(theme, mine: mine),
      shape: RoundedRectangleBorder(borderRadius: Radii.cardAll, side: AppColors.cardSide(context)),
      clipBehavior: Clip.antiAlias,
      // Удержание — 250 мс (1.6.46), палец можно довести до кнопки карточки.
      child: QuickLongPress(
        onLongPress: onLongPress,
        tracker: HoldPointer.instance,
        pressEffect: true,
        child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: Space.m,
              vertical: switch (density) {
                ListDensity.compact => Space.s,
                ListDensity.normal => Space.m,
                ListDensity.comfortable => Space.l,
              }),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            textDirection: mine ? TextDirection.rtl : TextDirection.ltr,
            children: [
              avatar,
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (unread)
                          Container(
                            width: Space.s,
                            height: Space.s,
                            margin: const EdgeInsets.only(right: Space.xs + 2),
                            decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                          ),
                        Expanded(
                          // Черновик ответа (1.10.5) — как в ленте: «Черновик»
                          // цветом ошибки и кому.
                          child: (email.isDraft || email.folderId == 'drafts')
                              ? Text.rich(
                                  TextSpan(children: [
                                    TextSpan(
                                      text: AppLocalizations.of(context).tr('draft'),
                                      style: TextStyle(color: scheme.error),
                                    ),
                                    if (email.to.isNotEmpty)
                                      TextSpan(text: '  ${email.to.map((a) => a.label).join(', ')}'),
                                  ]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
                                )
                              : Text(
                                  name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: unread ? FontWeight.w700 : FontWeight.w500,
                                  ),
                                ),
                        ),
                        if (email.hasAttachments)
                          Padding(
                            padding: const EdgeInsets.only(left: Space.xs),
                            child: Icon(AppIcons.attach_file, size: Sizes.iconInline,
                                color: AppColors.threadMuted(theme)),
                          ),
                        if (email.isFlagged)
                          Padding(
                            padding: const EdgeInsets.only(left: Space.xs),
                            child: Icon(AppIcons.flag, size: Sizes.iconInline, fill: 1, color: scheme.error),
                          ),
                        // «На контроле» (2.2.0, замечание владельца 09.11.2026:
                        // в беседе отметки не было) — как в ленте.
                        if (control != 0)
                          Padding(
                            key: const ValueKey('conv_control_mark'),
                            padding: const EdgeInsets.only(left: Space.xs),
                            child: Icon(
                              MailMarks.controlIcon(control),
                              size: Sizes.iconInline,
                              fill: 1,
                              color: MailMarks.controlColor(context, control),
                              semanticLabel: AppLocalizations.of(context).tr(MailMarks.controlLabel(control)),
                            ),
                          ),
                        const SizedBox(width: Space.s),
                        if (tick != null)
                          Padding(
                            padding: const EdgeInsets.only(right: Space.xs),
                            child: Tooltip(
                              message: AppLocalizations.of(context).tr(tick! ? 'noticeDsnRead' : 'noticeDsnDelivered'),
                              child: Icon(tick! ? AppIcons.done_all : AppIcons.check,
                                  size: Sizes.iconInline,
                                  color: tick! ? scheme.primary : AppColors.threadMuted(theme)),
                            ),
                          ),
                        // Крупный шрифт на узком экране: дата не вытесняет имя.
                        TextScaleCap(
                          max: TextScaleLimits.compact,
                          child: Text(
                            AppDateFormat.listStamp(context, email.receivedAt),
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: AppColors.threadMuted(theme)),
                          ),
                        ),
                      ],
                    ),
                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: Space.xs),
                      Text(
                        preview,
                        maxLines: switch (density) {
                          ListDensity.compact => 1,
                          ListDensity.normal => 3,
                          ListDensity.comfortable => 4,
                        },
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: AppColors.threadMuted(theme)),
                      ),
                    ],
                    if (folders.isNotEmpty) ...[
                      const SizedBox(height: Space.s),
                      Wrap(spacing: Space.xs, runSpacing: Space.xs, children: [
                        for (final f in folders)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: 2),
                            decoration: BoxDecoration(
                              // На своём письме — белая: оттенок плашки почти как у карточки.
                              color: mine ? scheme.surfaceContainerLowest : scheme.secondaryContainer,
                              borderRadius: Radii.chipAll,
                            ),
                            child: Text(
                              f,
                              style: theme.textTheme.labelSmall?.copyWith(color: scheme.onSecondaryContainer),
                            ),
                          ),
                      ]),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Письмо беседы с листанием «i / N»
// ─────────────────────────────────────────────────────────────────────────────

class ConversationPagerScreen extends ConsumerStatefulWidget {
  final String conversationId;
  final String emailId;
  final String accountId;

  /// Поиск по беседе (2.2.0): письма открываются с этим поиском.
  final String? find;

  const ConversationPagerScreen({
    super.key,
    required this.conversationId,
    required this.emailId,
    required this.accountId,
    this.find,
  });

  @override
  ConsumerState<ConversationPagerScreen> createState() => _ConversationPagerScreenState();
}

class _ConversationPagerScreenState extends ConsumerState<ConversationPagerScreen> {
  /// Только id писем беседы, и только когда их набор меняется: раньше каждое
  /// изменение таблицы писем перестраивало открытое письмо.
  late final Stream<List<String>> _stream;
  PageController? _controller;

  /// Порядок писем фиксируется при открытии: если во время чтения придёт
  /// новое письмо или текущее отметится прочитанным, страница не прыгает.
  List<String>? _ids;

  /// Страница, на которой листание остановилось: её письмо получает тело
  /// (встроенное окно браузера) и отметку «прочитано». Окно соседней
  /// страницы, созданное на ходу, давало рывок листания.
  int? _settledPage;

  void _onScrollEnd() {
    final c = _controller;
    final ids = _ids;
    if (c == null || ids == null || !c.hasClients) return;
    var p = (c.page ?? c.initialPage.toDouble()).round();
    if (p < 0) p = 0;
    if (p > ids.length - 1) p = ids.length - 1;
    if (p != _settledPage) setState(() => _settledPage = p);
    _prefetchAround(p);
  }

  /// Соседние письма — заранее: при листании шапка и текст уже готовы.
  void _prefetchAround(int p) {
    final ids = _ids;
    if (ids == null) return;
    final cache = ref.read(mailOpenCacheProvider);
    for (final i in [p - 1, p + 1]) {
      if (i >= 0 && i < ids.length) cache.prefetch(widget.accountId, ids[i]);
    }
    // Окно браузера заранее — для следующего (более раннего) письма беседы,
    // на последней странице — для предыдущего (1.5.9). В простое: запасное
    // окно забирает открытое письмо, новое создаётся после паузы открытия;
    // в той же очереди за ним — загрузка соседнего письма.
    final next = p + 1 < ids.length ? p + 1 : p - 1;
    if (next < 0 || next >= ids.length || !mounted) return;
    final theme = Theme.of(context);
    final width = MailHtmlView.bodyWidthOf(context);
    final dark = theme.brightness == Brightness.dark;
    final page = mailPageColor(theme);
    final scale = MailHtmlView.textScaleOf(context);
    final id = ids[next];
    unawaited(WorkScheduler.instance.run(WorkPriority.idle, () async {
      // Окна может ещё не быть (его забрало открытое письмо) — создать.
      await MailWebViewPool.ensureSpare(width: width, textScale: scale);
      cache.preloadWebView(widget.accountId, id, width: width, dark: dark, pageColor: page, textScale: scale);
    }));
  }

  @override
  void initState() {
    super.initState();
    _stream = ref
        .read(databaseProvider)
        .watchConversationLight(conversationId: widget.conversationId, accountId: widget.accountId)
        .map((rows) => [for (final r in rows) r.id])
        .distinct((a, b) => listEquals(a, b));
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  void _go(int page) {
    final c = _controller;
    if (c != null) Motion.toPage(context, c, page);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return StreamBuilder<List<String>>(
      stream: _stream,
      builder: (context, snap) {
        final fresh = snap.data;
        if (fresh == null) {
          return Scaffold(appBar: TextScaleCapBar(child: AppBar()), body: const LoadingCenter());
        }
        // Удалённые из беседы письма убираем, новые добавляем в конец —
        // так текущая страница остаётся на месте.
        final present = fresh.toSet();
        final known = _ids?.toSet();
        final ids = known == null
            ? fresh
            : [
                ..._ids!.where(present.contains),
                ...fresh.where((id) => !known.contains(id)),
              ];
        _ids = ids;
        if (ids.isEmpty) {
          return Scaffold(
            appBar: TextScaleCapBar(child: AppBar()),
            body: EmptyState(icon: AppIcons.forum, title: l10n.tr('convEmpty')),
          );
        }
        if (_controller == null) {
          final start = ids.indexOf(widget.emailId);
          _controller = PageController(initialPage: start < 0 ? 0 : start);
          _settledPage = start < 0 ? 0 : start;
          final first = _settledPage!;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _prefetchAround(first);
          });
        }
        final n = ids.length;
        var settled = _settledPage ?? 0;
        if (settled > n - 1) settled = n - 1;
        return NotificationListener<ScrollEndNotification>(
          // Только листание страниц (прокрутка письма внутри — глубже).
          onNotification: (note) {
            if (note.depth == 0) _onScrollEnd();
            return false;
          },
          // Листание — намеренным жестом вбок (2.3.2, paging_slop.dart).
          child: PagingSlop(
            child: PageView.builder(
              controller: _controller,
              itemCount: n,
              itemBuilder: (context, i) => PagingSlop.page(
                context,
                MailDetailScreen(
                  key: ValueKey(ids[i]),
                  emailId: ids[i],
                  accountId: widget.accountId,
                  pagerLabel: '${i + 1} / $n',
                  onPrev: i > 0 ? () => _go(i - 1) : null,
                  onNext: i < n - 1 ? () => _go(i + 1) : null,
                  active: i == settled,
                  findQuery: widget.find,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Списки черновиков одинаковы для экрана беседы: те же письма с теми же
/// темой, текстом-превью, датой и папкой.
@visibleForTesting
bool sameDraftList(List<EmailModel> a, List<EmailModel> b) {
  if (identical(a, b)) return true;
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i], y = b[i];
    if (x.id != y.id ||
        x.receivedAt != y.receivedAt ||
        x.subject != y.subject ||
        x.preview != y.preview ||
        x.folderId != y.folderId) {
      return false;
    }
  }
  return true;
}

/// Тексты писем беседы для поиска (в отдельном изоляте): тема,
/// отправитель и текст письма без разметки — строчными.
Map<String, String> conversationSearchTexts(List<({String id, String head, String? html, String? plain})> mails) {
  final out = <String, String>{};
  for (final m in mails) {
    final html = m.html;
    final body = html != null && html.trim().isNotEmpty
        ? (html_parser.parse(html).body?.text ?? '')
        : (m.plain ?? '');
    out[m.id] = '${m.head}\n$body'.toLowerCase();
  }
  return out;
}

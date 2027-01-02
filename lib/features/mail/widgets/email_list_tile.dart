// lib/features/mail/widgets/email_list_tile.dart
// Финальный тайл письма:
// - Hero-анимация аватарки
// - Цветовая метка аккаунта (полоска слева)
// - Реальный счётчик бесед
// - Optimized sub-widgets
// - Semantics для screen reader
// - Иконки: приоритет, вложения, флаг, replied, forwarded

import 'categories_sheet.dart' show CategoryChip, mailCategoriesOf;
import '../../settings/providers/categories_provider.dart' show categoryColor, categoryColorsProvider;
import '../../../services/mail/flag_due.dart';
import '../../../core/utils/subject_prefix.dart';
import '../../../core/utils/text_safe.dart';
import '../../../services/accounts/account_labels.dart';
import '../providers/delivery_status_provider.dart';
import '../providers/folder_names.dart' show localizedFolderLabel;
import '../providers/conversation_mute.dart';
import '../../../services/notifications/account_notify_mode.dart' show ConversationNotify;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import '../../../widgets/common/work_surface.dart';
import 'package:intl/intl.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/shared_mailbox_badge.dart';
import '../../../data/models/email_model.dart';
import '../../../services/rules/device_rules_service.dart' show highlightTagsProvider;
import '../../../services/mail/own_addresses.dart';
import '../../../services/mail/control_service.dart';
import 'control_sheet.dart' show controlDeadlineLabel, flagUntilLabel;
import 'row_hover_actions.dart' show isMouseHover;
import '../../../services/mail/conversation_counter.dart';
import '../../../services/mail/reply_drafts.dart';
import '../../../widgets/common/hero_email_transition.dart';
import '../../../widgets/common/animated_appearance.dart';
import '../../../widgets/common/quick_long_press.dart';
import '../../../core/utils/app_date_format.dart';
import '../providers/mail_providers.dart' show RestoredMails, accountsProvider;
import '../../../data/models/account_model.dart';
import '../../settings/providers/settings_provider.dart';
import '../providers/feed_folder_badge.dart';
import 'preview_text.dart';
import '../providers/pinned_mail.dart' show pinnedMailProvider;
import '../../../core/theme/ogneliss_look.dart';
import '../../../core/theme/appearance.dart';
import '../../../widgets/common/mail_open_motion.dart' show MailHeroTags, MailSubjectHero;
import '../../../core/utils/clock_format.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'mail_marks.dart';
import '../../../widgets/ui/motion_widgets.dart';

class EmailListTile extends ConsumerWidget {
  final EmailModel email;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  /// Палец после удержания строки (карточка письма: провести на кнопку).
  final HoldTracker? holdTracker;
  /// Палец после удержания портрета (выбор писем проведением, 1.6.47).
  final HoldTracker? avatarHoldTracker;
  /// Долгое нажатие на портрет — выбор писем (на остальной строке — меню).
  final VoidCallback? onAvatarLongPress;

  /// Режим выбора: палец повели по флажку вверх или вниз, без удержания
  /// (08.12.2026) — письмо под пальцем отмечается или снимается, дальше
  /// палец ведёт [avatarHoldTracker]. null — флажок только по касанию.
  final VoidCallback? onCheckDragStart;
  /// Правая кнопка мыши / двухпальцевое нажатие на тачпаде — меню действий.
  final VoidCallback? onSecondaryTap;
  final bool showConversationIndicator;

  /// Показывать метку папки. Включается в сводных режимах («Вся почта»,
  /// результаты поиска), где письма приходят из разных папок.
  final bool showFolderBadge;

  /// Отметить ящик письма: цветная полоса слева и имя ящика в метке.
  /// Включается в «Хабе аккаунтов» и группах, где в одной ленте письма
  /// нескольких ящиков (раньше было видно только папку — «Входящие», а чьи
  /// это входящие, нет; замечание 06.10.2026).
  final bool showAccountMark;

  /// Адрес общего ящика, если письмо принадлежит делегированному ящику.
  /// Такие письма выделяются: легко ошибиться и ответить от чужого имени.
  final String? sharedMailboxEmail;
  final bool isSelected;
  final bool isInSelectionMode;
  final bool isChecked;
  final VoidCallback? onCheckChanged;

  /// Мышь над портретом (1.11.0, как в Outlook): вместо портрета — флажок,
  /// нажатие выбирает письмо (режим выбора). null — без этого.
  final VoidCallback? onHoverSelect;
  /// Список «Позже»: справа — срок возврата вместо даты получения.
  final bool showLaterTime;

  /// «На контроле»: вместо даты получения — срок («до завтра»).
  final bool showControlDue;

  /// Дата стоит в заголовке дня над письмом — справа только время.
  final bool timeOnly;

  /// Действия для меню экранного диктора и голосового управления («Удалить»,
  /// «В архив»…): свайпом их с диктором не сделать.
  final Map<String, VoidCallback> spokenActions;

  /// Строка внутри карточки дня (телефон, концепция «Малахит»): поля 12
  /// вместо 16 и цвет карточки.
  final bool inCard;

  /// Линия под строкой от начала текста — между письмами одного дня.
  final bool divider;

  const EmailListTile({
    this.inCard = false,
    this.divider = false,
    this.showLaterTime = false,
    this.showControlDue = false,
    this.timeOnly = false,
    this.spokenActions = const {},
    this.showFolderBadge = false,
    this.showAccountMark = false,
    this.sharedMailboxEmail,
    super.key,
    required this.email,
    this.onTap,
    this.onLongPress,
    this.holdTracker,
    this.avatarHoldTracker,
    this.onSecondaryTap,
    this.showConversationIndicator = true,
    this.onAvatarLongPress,
    this.onCheckDragStart,
    this.isSelected = false,
    this.isInSelectionMode = false,
    this.isChecked = false,
    this.onCheckChanged,
    this.onHoverSelect,
  });

  /// Появляются плавно только письма, пришедшие за время работы приложения,
  /// и только один раз: строки, прокрученные в экран или подгруженные
  /// следующей страницей, показываются сразу (иначе список «мигает»).
  static final _sessionStart = DateTime.now();

  /// Переводы строк и пробелы превью — одним пробелом (компактная строка).
  static final _spaces = RegExp(r'\s+');
  static final _appeared = <String>{};

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fresh = email.receivedAt.isAfter(_sessionStart) && _appeared.add(email.id);
    final tile = ChangeGlow(
      play: RestoredMails.take('${email.accountId}|${email.id}'),
      child: AnimatedAppearance(play: fresh, child: _buildTile(context, ref)),
    );
    if (!showAccountMark) return tile;
    final mark = ref.watch(accountsProvider.select((l) => accountMarkOf(l, email.accountId, labels: ref.watch(accountLabelsProvider))));
    if (mark == null) return tile;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: Color(mark.color), width: 4)),
      ),
      child: tile,
    );
  }

  static Widget _controlMark(BuildContext context, int state, {({int replied, int total})? progress}) {
    // Моё письмо нескольким адресатам: круг заполняется по доле ответивших
    // из «Кому» (копия не считается).
    if (progress != null && state == 1) {
      return Tooltip(
        message: '${progress.replied}/${progress.total}',
        child: SizedBox(
          width: 14,
          height: 14,
          child: CustomPaint(
            painter: ControlRingPainter(
              fraction: progress.total == 0 ? 0 : progress.replied / progress.total,
              color: Theme.of(context).colorScheme.primary,
              track: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
      );
    }
    return Icon(MailMarks.controlIcon(state), size: 14, fill: 1, color: MailMarks.controlColor(context, state));
  }

  static Widget _laterMark(BuildContext context, int state) => Icon(
        MailMarks.laterIcon(state),
        size: 14,
        fill: 1,
        color: MailMarks.laterColor(context, state),
      );

  /// Цвет и короткое имя ящика для отметки в общей ленте. Имя — то, что
  /// различает ящики: домен без зоны («acmegroup», «gmail»), а если с этим
  /// доменом несколько ящиков — имя до «@».
  static ({int color, String label})? accountMarkOf(List<AccountModel> list, String accountId,
      {Map<String, String> labels = const {}}) {
    AccountModel? a;
    for (final x in list) {
      if (x.id == accountId) a = x;
    }
    if (a == null) return null;
    // Название ящика, заданное пользователем (2.6.1), — вместо логина.
    final custom = labels[a.id];
    if (custom != null) return (color: a.colorValue, label: custom);
    final at = a.email.indexOf('@');
    if (at < 0) return (color: a.colorValue, label: a.email);
    final local = a.email.substring(0, at);
    final domain = a.email.substring(at + 1).toLowerCase();
    final sameDomain = list.where((x) => x.email.toLowerCase().endsWith('@$domain')).length;
    final label = sameDomain > 1 ? local : domain.split('.').first;
    return (color: a.colorValue, label: label);
  }

  /// «Входящие» в ленте не подписываются (27.12.2026): по типу папки, а
  /// пока список папок не прочитан — по названию.
  bool _isInbox(WidgetRef ref, AppLocalizations l10n) =>
      ref.watch(inboxFolderKeysProvider
          .select((v) => v.value?.contains(inboxFolderKey(email.accountId, email.folderId)) ?? false)) ||
      localizedFolderLabel(email.folderName!, l10n) == l10n.inbox;

  Widget _buildTile(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    // Свёрнутая беседа: непрочитанная, если внутри есть непрочитанные письма
    // (а не только верхнее), и отметка «На контроле» любого письма беседы.
    final conv = showConversationIndicator && email.conversationId != null
        ? ref.watch(conversationStatsProvider.select((m) => m[conversationKey(email.accountId, email.conversationId!)]))
        : null;
    final isUnread = !email.isRead || (conv?.unread ?? 0) > 0;
    final controlState = (conv?.control ?? 0) != 0 ? conv!.control : email.controlState;
    final controlReplied = (conv?.control ?? 0) != 0 ? conv!.replied : email.controlReplied;
    final controlTo = (conv?.control ?? 0) != 0 ? conv?.to : null;
    // Закреплено вверху (1.7.2+110, пункт плана «закреплённое — значком
    // булавки в строке»): булавка среди значков строки — закреплённое видно и
    // в поиске, и после прокрутки, где полосы раздела уже нет.
    final pinned = ref.watch(pinnedMailProvider.select((l) => l.any((p) => p.accountId == email.accountId && p.emailId == email.id)));
    // Беседа без уведомлений (1.8.13) — перечёркнутый колокольчик, как у
    // чата «без звука» в Telegram.
    final convId = email.conversationId;
    final muted = convId != null &&
        convId.isNotEmpty &&
        ref.watch(mutedConversationsProvider.select((m) => m.contains(ConversationNotify.key(email.accountId, convId))));

    // Своё отправленное письмо (во «Всей почте» теперь есть и отправленные):
    // вместо собственного имени — адресаты.
    // «Своё» — любой адрес ящика (адрес входа, основной с сервера, алиасы).
    final isOwnFrom = ref.watch(accountsProvider.select((list) {
      for (final a in list) {
        if (a.id == email.accountId) {
          if (a.sharedMailboxEmail?.isNotEmpty ?? false) {
            return email.from.email.toLowerCase() == a.sharedMailboxEmail!.toLowerCase();
          }
          return OwnAddresses.isMine(a, email.from.email);
        }
      }
      return false;
    }));
    final isOwnSent = !email.isDraft && isOwnFrom && email.to.isNotEmpty;
    // Не доставлено хотя бы одному адресату — красный значок (1.9.x, отчёты
    // о доставке, 31.10.2026).
    final undelivered = isOwnSent && ref.watch(undeliveredProvider.select((v) => isUndelivered(v.value, email)));
    // ✓ доставлено / ✓✓ прочитано — по отчётам (2.2.0, план 08.11.2026).
    final tick = isOwnSent && !undelivered ? ref.watch(deliveryTicksProvider.select((v) => deliveryTickOf(v.value, email))) : null;
    final ownAddress = email.from.email.toLowerCase();

    final accountMark = showAccountMark
        ? ref.watch(accountsProvider.select((l) => accountMarkOf(l, email.accountId, labels: ref.watch(accountLabelsProvider))))
        : null;

    final showControl = ref.watch(settingsProvider.select((s) => s.mailControl));
    // Плотность ленты и анимация открытия (1.9.x) — из темы: строка и так от
    // неё зависит, новых подписок нет.
    final look = AppearanceLook.of(context);
    final dens = look.spec;
    final compact = look.density == ListDensity.compact;
    final previewLines = dens.previewFor(ref.watch(settingsProvider.select((s) => s.previewLines)));
    // Тема и превью одной строкой — «Компактная» при одной строке текста.
    final merged = previewLines == 0;
    final avatarSize = dens.avatarRadius * 2;

    // Правило «подсветить строку»: лёгкий фон цвета тега (правила на телефоне).
    final hlTags = ref.watch(highlightTagsProvider);
    final hlTag = hlTags.isEmpty ? null : mailCategoriesOf(email).where(hlTags.contains).firstOrNull;
    final hlColor =
        hlTag == null ? null : categoryColor(hlTag, ref.watch(categoryColorsProvider)).withValues(alpha: 0.08);

    // Счётчик бесед — только своей (07.11.2026, аудит микрофризов: строка
    // следила за всей картой, и при каждом её обновлении перестраивались
    // все видимые строки).
    final convKey = email.conversationId == null ? null : conversationKey(email.accountId, email.conversationId!);
    final convCount =
        convKey == null ? 1 : ref.watch(conversationCountProvider.select((m) => m[convKey] ?? 1));

    // Начат и не отправлен ответ на это письмо (на свёрнутой беседе — на
    // любое её письмо): в строке превью «Черновик: …», как в Telegram
    // (1.7.0). Пока сам черновик есть в «Черновиках».
    final convForDraft = showConversationIndicator && convCount > 1 ? email.conversationId : null;
    final replyDraft = email.isDraft
        ? null
        : ref.watch(replyDraftsProvider.select(
            (m) => m.isEmpty ? null : replyDraftFor(m, email.accountId, email.id, convForDraft)));
    final showReplyDraft = replyDraft != null &&
        ref.watch(draftSubjectsProvider.select(
            (v) => v.value?.contains(ReplyDraft.bareSubject(replyDraft.subject)) ?? true));

    // Метка папки — в строке превью, а не отдельной строкой: строка письма
    // стала на треть ниже.
    // Названия папок в ленте можно выключить (01.12.2026, решение
    // владельца: «показывать названия папок / не показывать»).
    final folderBadge = showFolderBadge &&
        (email.folderName?.isNotEmpty ?? false) &&
        ref.watch(folderBadgeModeProvider) == FolderBadgeMode.show &&
        !_isInbox(ref, AppLocalizations.of(context));
    final Widget? badge = (accountMark == null && !folderBadge)
        ? null
        : Container(
            margin: const EdgeInsets.only(left: 6),
            constraints: BoxConstraints(maxWidth: accountMark != null ? 170 : 120),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            decoration: BoxDecoration(
              color: accountMark != null
                  ? Color(accountMark.color).withValues(alpha: 0.14)
                  : theme.colorScheme.surfaceContainerHighest,
              borderRadius: Radii.tinyAll,
            ),
            child: Text.rich(
              TextSpan(children: [
                if (accountMark != null)
                  TextSpan(
                    text: accountMark.label,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      // Самая трудная подложка — выбранная строка.
                      color: AccentFit.textOn(
                          Color(accountMark.color),
                          Color.alphaBlend(
                              Color(accountMark.color).withValues(alpha: 0.14), theme.colorScheme.secondaryContainer)),
                    ),
                  ),
                if (accountMark != null && folderBadge) const TextSpan(text: ' · '),
                if (folderBadge)
                  // Стандартные папки — на языке приложения («Sent» →
                  // «Отправленные»), остальные — как на сервере (2.3.2).
                  TextSpan(text: localizedFolderLabel(email.folderName!, AppLocalizations.of(context))),
              ]),
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppColors.mutedText(context),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          );
    // Значки строки: закреплено, без уведомлений, вложения, флаг, ответ,
    // пересылка — в строке превью или (компактная плотность, 1.9.x) темы.
    final marks = <Widget>[
      // @-упоминание (2.2.0, план 08.11.2026): вас упомянули в письме.
      if (email.mentionsMe)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Tooltip(
                message: AppLocalizations.of(context).tr('mentionedYou'),
                child: Icon(AppIcons.alternate_email, size: 15, weight: 700, color: theme.colorScheme.primary))),
      if (tick != null)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Tooltip(
                message: AppLocalizations.of(context).tr(tick ? 'noticeDsnRead' : 'noticeDsnDelivered'),
                child: Icon(tick ? AppIcons.done_all : AppIcons.check, size: 15,
                    color: tick ? theme.colorScheme.primary : AppColors.mutedText(context)))),
      if (undelivered)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Tooltip(
                message: AppLocalizations.of(context).tr('dsnNotifTitle'),
                child: Icon(AppIcons.error, size: 15, fill: 1, color: AppColors.errorText(context)))),
      if (pinned)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Icon(AppIcons.push_pin, size: 15, fill: 1, color: theme.colorScheme.primary.withValues(alpha: 0.75))),
      if (muted)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Icon(AppIcons.notifications_off, size: 15, color: AppColors.mutedText(context))),
      if (email.isFlagged)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Icon(AppIcons.flag, size: 15, fill: 1, color: AppColors.errorText(context))),
      if (email.isReplied)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Icon(AppIcons.reply, size: 15, color: AppColors.mutedText(context))),
      if (email.isForwarded)
        Padding(padding: const EdgeInsets.only(left: Space.xs),
            child: Icon(AppIcons.forward, size: 15, color: AppColors.mutedText(context))),
    ];
    // Без «RE:», «FW:» — префикс виден в самом письме (21.11.2026).
    final subject = email.subject.isEmpty ? AppLocalizations.of(context).tr('noSubject') : SubjectPrefix.display(email.subject);
    final subjectStyle = theme.textTheme.bodyMedium?.copyWith(
      fontWeight: isUnread ? FontWeight.w600 : FontWeight.w400,
    );
    final previewStyle = theme.textTheme.bodySmall?.copyWith(
      color: AppColors.mutedText(context),
      fontWeight: FontWeight.w400,
    );

    final l10n = AppLocalizations.of(context);
    // «Позже» — когда вернётся (сегодня — часы,
    // иначе день и часы: одно «09:00» читалось как
    // «сегодня» и для письма через неделю);
    // «На контроле» — срок, просроченный красным
    // (обзор 12.11.2026).
    final later = showLaterTime && email.remindAt != null && email.laterState == 1;
    final due = showControlDue && email.followUpAt != null &&
        ControlState.isActive(email.controlState);
    // Флажок со сроком (2.7.2, как в Outlook):
    // «до сегодня», просроченный — со следующего
    // дня, красным.
    final flagDue = !due && showControlDue && email.isFlagged &&
        email.followUpAt != null && email.controlState == ControlState.none;
    final overdue = (due && email.followUpAt!.isBefore(DateTime.now())) ||
        (flagDue && FlagDues.overdue(email.followUpAt!));
    final timeText = later
        ? laterTimeLabel(email.remindAt!.toLocal(), l10n)
        : flagDue
            ? flagUntilLabel(email.followUpAt!, l10n)
            : due
                ? l10n.tr('controlUntil').replaceAll(
                    '{when}', controlDeadlineLabel(email.followUpAt!.toLocal(), l10n))
                : _formatTime(context, email.receivedAt);
    // Непрочитанное (14.11.2026, замечание владельца:
    // «новые письма почти незаметны»; дизайн-система,
    // «Строка списка»): время — цветом акцента, точка —
    // на портрете (имя не сдвигает).
    final fresh = isUnread && !later && !due && !flagDue;

    // Фон строки: лента — цвета поверхности (белая в светлой теме), выбранное
    // письмо — заливкой secondaryContainer, правило «подсветить» и
    // непрочитанное — лёгким оттенком поверх фона ленты.
    final edge = inCard ? Space.m : Space.l;
    final listBg = inCard ? AppColors.rowCard(context) : AppColors.listFill(context);
    final rowColor = isSelected
        ? theme.colorScheme.secondaryContainer
        : hlColor != null
            ? Color.alphaBlend(hlColor, listBg)
            // Непрочитанное — точкой, жирным и временем цвета темы, без
            // заливки (концепция «Малахит», 02.01.2027): залитая строка
            // сливалась с фоном между карточками.
            : listBg;

    // Экранному диктору — вся строка одной фразой: сначала то, что глазами
    // видно по точке и жирному (новое письмо), потом от кого, тема, начало
    // текста, время и значки (проверка доступности 27.12.2026: про новые
    // письма, флажок и вложения диктор молчал).
    final spoken = [
      if (isInSelectionMode) null else if (isUnread && !email.isDraft) l10n.tr('peekUnread'),
      if (email.isDraft) l10n.tr('draft'),
      if (isOwnSent || (email.isDraft && email.to.isNotEmpty))
        '${l10n.tr('toLbl')}: ${email.to.map((a) => a.label).join(', ')}'
      else if (!email.isDraft)
        email.from.label,
      subject,
      email.preview,
      timeText,
      if (overdue) l10n.tr('overdue'),
      if (email.isHighPriority) l10n.tr('highImportanceLabel'),
      if (email.isFlagged) l10n.tr('flagged'),
      if (email.hasAttachments) l10n.tr('ruleHasAttachment'),
      if (email.mentionsMe) l10n.tr('mentionedYou'),
      if (tick != null) l10n.tr(tick ? 'noticeDsnRead' : 'noticeDsnDelivered'),
      if (undelivered) l10n.tr('dsnNotifTitle'),
      if (email.isReplied) l10n.tr('a11yReplied'),
      if (email.isForwarded) l10n.tr('a11yForwarded'),
      if (showReplyDraft) l10n.tr('draftPrefix').replaceAll(':', ''),
      if (pinned) l10n.tr('pinnedBand'),
      if (muted) l10n.tr('convMute'),
      if (controlState != 0 && showControl) l10n.tr(MailMarks.controlLabel(controlState)),
      if (email.laterState != 0) l10n.tr('triageSumLater'),
      ...mailCategoriesOf(email).take(3),
      if (accountMark != null) accountMark.label,
      if (folderBadge) localizedFolderLabel(email.folderName!, l10n),
      if (sharedMailboxEmail != null) sharedMailboxEmail,
    ].whereType<String>().map((t) => t.trim()).where((t) => t.isNotEmpty).join('. ');

    return Semantics(
      label: spoken,
      button: true,
      selected: isSelected,
      checked: isInSelectionMode ? isChecked : null,
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      // Меню действий диктора и голосовое управление — вместо свайпов.
      customSemanticsActions: {
        for (final a in spokenActions.entries) CustomSemanticsAction(label: a.key): a.value,
      },
      // Строка непрозрачная, цвета ленты (1.6.25): под ней панель свайпа, и
      // прозрачная строка пропускала её цвет. Между строками — тонкая линия
      // от начала текста, как в настройках (лента без линий сливалась).
      child: SelectedRow(
        selected: isSelected && !isInSelectionMode,
        color: rowColor,
        behind: listBg,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Удержание — 250 мс, а не 500 (1.6.46): QuickLongPress. После
            // удержания палец можно довести до кнопки карточки ([holdTracker]).
            QuickLongPress(
              onLongPress: onLongPress,
              tracker: holdTracker,
              // «Вдавливание» строки, пока палец держит (1.6.47).
              pressEffect: true,
              child: InkWell(
              onTap: onTap,
              onSecondaryTap: onSecondaryTap,
              child: Container(
                // Без линий строки чуть свободнее (1.8.0): 10 вместо 8.
                // Компактная и просторная плотность (1.9.x) — свои поля.
                padding: EdgeInsets.symmetric(
                    vertical: look.density != ListDensity.normal
                        ? dens.padV
                        : (OgnelissLook.of(context).outlined ? Space.s : Space.s + Space.xxs)),
                child: Row(
                  children: [
                    // Цветная полоса аккаунта слева убрана (замечание 05.10:
                    // «рядом с письмами какие-то полосы»).
                    // Checkbox (в режиме выбора) или аватарка
                    Stack(clipBehavior: Clip.none, children: [
                    // Удержание портрета — выбор писем, так же быстро, как
                    // карточка: оба по 250 мс, портрет срабатывает первым (его
                    // распознаватель ближе к пальцу и заведён раньше).
                    _CheckColumnDrag(
                      onStart: isInSelectionMode ? onCheckDragStart : null,
                      tracker: avatarHoldTracker,
                      child: QuickLongPress(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: onAvatarLongPress ?? onLongPress,
                      tracker: onAvatarLongPress == null ? holdTracker : avatarHoldTracker,
                      child: Padding(
                      padding: EdgeInsets.only(left: edge, right: Space.m),
                      child: _avatarSlot(
                        compact,
                        isInSelectionMode
                          ? Checkbox(
                              value: isChecked,
                              onChanged: (_) => onCheckChanged?.call(),
                              shape: RoundedRectangleBorder(borderRadius: Radii.tinyAll),
                            )
                          : _HoverCheck(
                              onSelect: onHoverSelect,
                              child: HeroEmailAvatar(
                                // id письма уникален только внутри ящика: в «Вся
                                // почта» у двух аккаунтов может быть INBOX:123.
                                emailId: '${email.accountId}/${email.id}',
                                initial: _initial(email.from),
                                color: HeroEmailAvatar.colorForEmail(email.from.email),
                                email: email.from.email,
                                authResults: email.authResults,
                                folder: (account: email.accountId, folder: email.folderId),
                                radius: dens.avatarRadius,
                                // Летит в шапку письма (1.9.x, «Анимация
                                // открытия письма»).
                                openHero: true,
                              ),
                            ),
                      ),
                    ),
                    ),
                    ),
                    // Отметки в поле слева от портрета: вверху — «На контроле»
                    // (песочные часы — жду ответа, закладка — должен ответить,
                    // закладка с галочкой — исполнено), внизу — «Позже» (часы;
                    // колокольчик — письмо вернулось): MailMarks.
                    if (!isInSelectionMode && controlState != 0 && showControl)
                      Positioned(
                          left: 1,
                          top: 0,
                          child: _controlMark(context, controlState,
                              progress: ControlService.progress(
                                state: controlState,
                                to: controlTo != null
                                    ? ControlService.toRecipients(controlTo, ownAddress)
                                    : [for (final a in email.to) if (a.email.toLowerCase() != ownAddress) a.email.toLowerCase()],
                                replied: controlReplied,
                              ))),
                    if (!isInSelectionMode && email.laterState != 0)
                      Positioned(left: 1, bottom: 0, child: _laterMark(context, email.laterState)),
                    // Непрочитанное — точка в левом верхнем углу портрета
                    // (просьба владельца 14.11.2026: точка у имени сдвигала
                    // ФИО, пользователям не нравилось), обводка цвета строки.
                    // Центр точки — на краю круга под 45° (r·(1 − √½) от угла).
                    if (!isInSelectionMode && isUnread)
                      Positioned(
                        left: edge + dens.avatarRadius * 0.2929 - 6,
                        top: (compact ? (Sizes.tapTarget - avatarSize) / 2 : 0) + dens.avatarRadius * 0.2929 - 6,
                        child: IgnorePointer(
                          child: Container(
                            key: const ValueKey('unread_dot'),
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: theme.colorScheme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: rowColor, width: 2),
                            ),
                          ),
                        ),
                      ),
                    ]),

                    // Содержимое
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Строка 1: Имя + время
                          // Непрочитанное — жирным именем и темой. Точки перед
                          // именем нет (просьба владельца 11.11.2026): она
                          // сдвигала имя, и строки списка не совпадали.
                          Row(
                            children: [
                              Expanded(
                                // Черновик — как в Outlook: «Черновик» и адресаты
                                // (отправителя у него нет — строка была пустой).
                                child: email.isDraft
                                    ? Text.rich(
                                        TextSpan(children: [
                                          TextSpan(
                                            text: AppLocalizations.of(context).tr('draft'),
                                            style: TextStyle(color: theme.colorScheme.error),
                                          ),
                                          if (email.to.isNotEmpty)
                                            TextSpan(text: '  ${email.to.map((a) => a.label).join(', ')}'),
                                        ]),
                                        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : isOwnSent
                                        // Только адресаты, с того же края, что имя
                                        // отправителя у входящих (1.5.11): стрелка и
                                        // «Кому:» сдвигали имя вправо, лента
                                        // получалась рваной. Что письмо своё, видно
                                        // по портрету и метке папки.
                                        ? Text(
                                            email.to.map((a) => a.label).join(', '),
                                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w500),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          )
                                        : Text(
                                            email.from.label,
                                            // Прочитанное — обычным, непрочитанное — жирным
                                            // (14.11.2026: при 500 и 700 разница терялась).
                                            style: theme.textTheme.titleSmall?.copyWith(
                                              fontWeight: isUnread ? FontWeight.w700 : FontWeight.w400,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                              ),
                              const SizedBox(width: Space.s),
                              // Вложение — у времени (концепция «Малахит»): видно
                              // сразу, а строка превью длиннее.
                              if (email.hasAttachments)
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(end: Space.xs),
                                  child: Icon(AppIcons.attach_file, size: 15, color: AppColors.mutedText(context)),
                                ),
                              Text(
                                timeText,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: overdue
                                      ? AppColors.errorText(context)
                                      : fresh
                                          ? theme.colorScheme.primary
                                          : AppColors.mutedText(context),
                                  fontWeight: overdue ? FontWeight.w600 : (fresh ? FontWeight.w700 : null),
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                          SizedBox(height: dens.lineGap),

                          // Строка 2: Тема + conversation count. В компактной
                          // плотности (1.9.x) — тема и начало текста одной
                          // строкой, значки — в ней же.
                          Row(
                            children: [
                              if (email.isHighPriority)
                                Padding(
                                  padding: const EdgeInsets.only(right: Space.xs),
                                  child: Icon(AppIcons.priority_high, size: 16, color: AppColors.errorText(context)),
                                ),
                              Expanded(
                                child: merged
                                    ? Text.rich(
                                        TextSpan(children: [
                                          TextSpan(text: subject),
                                          if (showReplyDraft) ...[
                                            TextSpan(
                                              text: ' — ${AppLocalizations.of(context).tr('draftPrefix')} ',
                                              style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w400),
                                            ),
                                            TextSpan(text: replyDraft.text, style: previewStyle),
                                          ] else if (email.preview.trim().isNotEmpty)
                                            TextSpan(
                                                text: ' — ${email.preview.replaceAll(_spaces, ' ').trim()}',
                                                style: previewStyle),
                                        ]),
                                        style: subjectStyle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      )
                                    : MailSubjectHero(
                                        tag: MailHeroTags.subject(email.accountId, email.id),
                                        enabled: look.openAnimation,
                                        child: Text(
                                          subject,
                                          style: subjectStyle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                              ),
                              if (showConversationIndicator && convCount > 1)
                                Container(
                                  margin: const EdgeInsets.only(left: Space.xs),
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHighest,
                                    borderRadius: Radii.capsuleAll(20),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(AppIcons.forum, size: 10, color: AppColors.mutedText(context)),
                                      const SizedBox(width: 2),
                                      Text(
                                        '$convCount',
                                        style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w600,
                                            color: AppColors.mutedText(context)),
                                      ),
                                    ],
                                  ),
                                ),
                              if (merged) ...[
                                ?badge,
                                ...marks,
                              ],
                            ],
                          ),

                          // Строка 3: Превью + иконки. Строк превью — по
                          // настройке (1–4, 1.6.31); метка папки — у первой.
                          if (!merged) ...[
                          SizedBox(height: dens.lineGap),
                          Row(
                            crossAxisAlignment: previewLines > 1 ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                            children: [
                              Expanded(
                                child: showReplyDraft
                                    ? Text.rich(
                                        TextSpan(children: [
                                          TextSpan(
                                            text: '${AppLocalizations.of(context).tr('draftPrefix')} ',
                                            style: TextStyle(color: theme.colorScheme.error),
                                          ),
                                          TextSpan(text: replyDraft.text),
                                        ]),
                                        maxLines: previewLines,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: AppColors.mutedText(context),
                                        ),
                                      )
                                    : PreviewText(
                                        // Превью может быть пустым (IMAP-список грузит
                                        // только заголовки) — тогда без одинокого «-».
                                        email.preview,
                                        lines: previewLines,
                                        style: theme.textTheme.bodySmall?.copyWith(
                                          color: AppColors.mutedText(context),
                                        ),
                                      ),
                              ),
                              ?badge,
                              ...marks,
                            ],
                          ),
                          ],

                          // Строка 4: метка папки и теги.
                          //
                          // Метку папки показываем только в сводных режимах («Вся
                          // почта», поиск): внутри конкретной папки она очевидна и
                          // лишь занимает место. При разветвлённой структуре папок
                          // (отделы, проекты, площадки…) это заметно помогает
                          // понять контекст письма, не открывая его.
                          // Метка общего ящика — первой: она важнее папки.
                          if (sharedMailboxEmail != null) ...[
                            const SizedBox(height: 6),
                            SharedMailboxBadge(mailboxEmail: sharedMailboxEmail!),
                          ],

                          // Категории (2.7.5): категории Exchange и теги —
                          // своими цветами.
                          if (email.tags.isNotEmpty || email.categories.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Builder(builder: (_) {
                              final cats = mailCategoriesOf(email);
                              return SizedBox(
                                // Крупный шрифт — метка выше.
                                height: Space.xs + MediaQuery.textScalerOf(context).scale(16),
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: cats.length.clamp(0, 3),
                                  separatorBuilder: (_, _) => const SizedBox(width: Space.xs),
                                  itemBuilder: (_, i) => CategoryChip(cats[i]),
                                ),
                              );
                            }),
                          ],
                        ],
                      ),
                    ),

                    const SizedBox(width: Space.m),
                  ],
                ),
              ),
            )),
            // Линия между письмами одного дня — от начала текста ([divider]);
            // в высококонтрастной теме — под каждой строкой.
            if (divider || OgnelissLook.of(context).outlined)
              Padding(
                padding: EdgeInsetsDirectional.only(start: edge + avatarSize + Space.m, end: divider ? Space.m : 0),
                child: Divider(
                    height: 1,
                    thickness: 1,
                    color: OgnelissLook.of(context).outlined ? theme.colorScheme.outlineVariant : theme.dividerTheme.color),
              ),
          ],
        ),
      ),
    );
  }

  /// Портрет (флажок выбора) в компактной плотности — по центру места
  /// высотой 48 dp: удержание портрета — тоже область нажатия (1.9.x).
  static Widget _avatarSlot(bool compact, Widget child) =>
      compact ? SizedBox(height: Sizes.tapTarget, child: Center(child: child)) : child;

  String _initial(EmailAddress addr) {
    final name = addr.displayName ?? addr.email;
    return name.isNotEmpty ? initialOf(name) : '?';
  }

  // Под заголовком дня — время ([timeOnly]). Иначе локале-зависимый штамп: сегодня — время, в этом году — день и месяц, иначе
  // дата. Форматы кэшируются внутри AppDateFormat (раньше локаль 'ru' и 24-часовое
  // время были зашиты — для en это неверно).
  String _formatTime(BuildContext context, DateTime dateUtc) =>
      timeOnly ? AppDateFormat.time(context, dateUtc) : AppDateFormat.listStamp(context, dateUtc);
}


/// Круг «На контроле» для письма нескольким адресатам: кольцо и сектор по
/// доле ответивших.
class ControlRingPainter extends CustomPainter {
  final double fraction;
  final Color color;
  final Color track;
  const ControlRingPainter({required this.fraction, required this.color, required this.track});

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 1;
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..color = color);
    if (fraction > 0) {
      canvas.drawArc(Rect.fromCircle(center: c, radius: r - 1.8), -1.5708, 6.28318 * fraction.clamp(0, 1), true,
          Paint()..color = color);
    } else {
      canvas.drawCircle(c, r - 1.8, Paint()..color = track.withValues(alpha: 0.5));
    }
  }

  @override
  bool shouldRepaint(ControlRingPainter old) => old.fraction != fraction || old.color != color;
}

/// Портрет строки, который под мышью становится флажком выбора (1.11.0,
/// планшет и компьютер, как в Outlook). Пальцем — портрет, как раньше.
/// Колонка флажков в режиме выбора (08.12.2026, замечание владельца:
/// «выделение проведением пальца пересекается с перемоткой и обновлением»).
/// Раньше выбор проведением начинался только с удержания портрета, а палец,
/// просто проведённый по флажкам, прокручивал ленту и у её верха запускал
/// обновление. Здесь вертикальное движение, начатое на флажке, — выбор:
/// распознаватель ближе к пальцу, чем прокрутка ленты, и забирает движение
/// первым. Вне колонки флажков лента прокручивается как обычно; удержание
/// портрета работает по-прежнему.
class _CheckColumnDrag extends StatelessWidget {
  final VoidCallback? onStart;
  final HoldTracker? tracker;
  final Widget child;

  const _CheckColumnDrag({required this.onStart, required this.tracker, required this.child});

  @override
  Widget build(BuildContext context) {
    final start = onStart;
    final t = tracker;
    // RawGestureDetector — всегда, меняется только набор распознавателей:
    // режим выбора включается удержанием портрета, и палец в этот момент ещё
    // ведёт выбор. Обёртка, появившаяся над портретом, пересоздала бы его
    // распознаватель удержания и оборвала жест.
    return RawGestureDetector(
      gestures: <Type, GestureRecognizerFactory>{
        if (start != null && t != null)
        VerticalDragGestureRecognizer: GestureRecognizerFactoryWithHandlers<VerticalDragGestureRecognizer>(
          () => VerticalDragGestureRecognizer(debugOwner: this),
          (r) {
            // Точка начала — где палец коснулся флажка, а не где движение
            // стало заметным: первое письмо — то, на котором начали.
            r.dragStartBehavior = DragStartBehavior.start;
            r.onStart = (d) {
              start();
              t.begin(d.globalPosition);
            };
            r.onUpdate = (d) => t.move(d.globalPosition);
            r.onEnd = (_) => t.end();
            r.onCancel = t.end;
          },
        ),
      },
      child: child,
    );
  }
}

class _HoverCheck extends StatefulWidget {
  final Widget child;
  final VoidCallback? onSelect;
  const _HoverCheck({required this.child, this.onSelect});

  @override
  State<_HoverCheck> createState() => _HoverCheckState();
}

class _HoverCheckState extends State<_HoverCheck> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final select = widget.onSelect;
    if (select == null) return widget.child;
    return MouseRegion(
      onEnter: (e) {
        if (isMouseHover(e.kind)) setState(() => _hover = true);
      },
      onExit: (_) {
        if (_hover) setState(() => _hover = false);
      },
      child: _hover
          ? Checkbox(
              value: false,
              onChanged: (_) => select(),
              shape: RoundedRectangleBorder(borderRadius: Radii.tinyAll),
            )
          : widget.child,
    );
  }
}

/// Когда письмо из «Позже» вернётся: сегодня — «14:00», завтра — «завтра
/// 9:00», дальше — «пт 9:00» или «21 нояб. 9:00».
String laterTimeLabel(DateTime d, AppLocalizations l10n) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final diff = DateTime(d.year, d.month, d.day).difference(today).inDays;
  final hm = ClockFormat.time(l10n.localeCode).format(d);
  if (diff <= 0) return hm;
  if (diff == 1) return '${l10n.tr('tomorrow').toLowerCase()} $hm';
  if (diff < 7) return '${DateFormat('EEE', l10n.localeCode).format(d)} $hm';
  return '${DateFormat('d MMM', l10n.localeCode).format(d)} $hm';
}

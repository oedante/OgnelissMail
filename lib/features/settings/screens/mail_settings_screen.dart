// lib/features/settings/screens/mail_settings_screen.dart
// Настройки почты. С 12.11.2026 (замечание владельца: «раздел "Настройки
// почты" слишком крупный») — несколькими экранами, один класс с
// [MailSettingsPart]; с 05.12.2026 (разбор настроек, согласовано
// владельцем) «Лента и письма» — двумя экранами:
//   · «Список писем» — /settings/mail;
//   · «Открытое письмо» — /settings/mail/open;
//   · «Написание и подписи» — /settings/mail/compose;
//   · «Загрузка и вложения» — /settings/mail/files;
//   · «Перевод» — /settings/mail/translate;
//   · «Защита писем» (антифишинг и трекеры, 2.7.2) — /settings/mail/safety
//     (в «Конфиденциальности»).

import 'dart:async';

import '../../../core/constants/app_constants.dart' show kRulesAndCategoriesEnabled;
import '../../../widgets/navigation/app_bottom_bar.dart' show AppBottomBar;
import '../../../widgets/ui/action_sheet.dart';
import '../../../widgets/ui/app_radio_tile.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, kIsWeb, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_icons.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../core/theme/tokens.dart';
import '../../../widgets/ui/settings_group.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/feature_flags_provider.dart';
import '../widgets/doc_preview_settings_section.dart';
import '../widgets/feature_settings_sections.dart';
import '../../compose/compose_window.dart' show ComposeWindow;
import '../widgets/look_sections.dart' show ListDensityItem, StartScreenSection, WarmPageSection;
import '../widgets/settings_spot.dart' show openSettingsAt;
import '../../../services/translation/translator.dart' show translationPlatformSupported;
import '../widgets/offline_store_section.dart';
import '../widgets/translation_settings_section.dart';
import '../providers/settings_provider.dart';
import '../../../services/security/managed_config.dart' show ManagedDictation, managedPolicyProvider;
import '../../../services/security/tracker_blocker.dart' show trackerBlockerProvider;
import 'package:go_router/go_router.dart';
import '../../mail/providers/feed_folder_badge.dart' show FolderBadgeMode, folderBadgeModeProvider;
import '../../mail/providers/mail_providers.dart' show accountsProvider;
import '../../mail/providers/thread_under_mail.dart';
import '../../mail/providers/startup_folder.dart';
import '../../mail/providers/reading_pane.dart';
import '../../../widgets/common/adaptive_layout.dart' show AdaptiveLayout, PanePosition;
import '../../mail/providers/drawer_prefs.dart'
    show feedSearchProvider, quickFiltersProvider, quickReplyBarProvider, mailSwipePagerProvider, mailBarOrderProvider,
        MailBarOrderNotifier, confirmMailDeleteProvider;
import '../../mail/providers/peek_buttons.dart' show MailMoreAction, mailMoreGroups, mailMoreIcon, mailMoreLabel;
import 'peek_buttons_screen.dart' show mailMoreAvailable;
import '../../../core/theme/app_theme.dart' show AppColors;
import '../../help/faq_screen.dart' show FaqButton;
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../mail/widgets/mail_html_view.dart' show MailHtmlView;
import '../../compose/widgets/image_size_sheet.dart' show photoSizeLabel;
import '../../../services/rules/sender_rules_service.dart' show SenderAction, senderRulesProvider;
import '../../../services/rules/spam_guard.dart' show spamGuardProvider;
import '../widgets/settings_split.dart' show SettingsInSplit;
import '../../../services/speech/dictation.dart';
import '../../../widgets/common/dictation_strip.dart' show speechService;

/// Какой экран настроек почты показать.
enum MailSettingsPart { reading, open, compose, files, translate, safety }

/// Телефон или планшет (Android, iPhone, iPad): жесты пальцем.
bool get _touchPlatform =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

class MailSettingsScreen extends ConsumerWidget {
  final MailSettingsPart part;
  const MailSettingsScreen({super.key, this.part = MailSettingsPart.reading});

  static String titleKey(MailSettingsPart p) => switch (p) {
        MailSettingsPart.reading => 'setList',
        MailSettingsPart.open => 'mailOpenSettings',
        MailSettingsPart.compose => 'setCompose',
        MailSettingsPart.files => 'mailFilesSettings',
        MailSettingsPart.translate => 'translateSection',
        MailSettingsPart.safety => 'mailProtection',
      };

  String _fetchModeLabel(EmailFetchMode m, AppLocalizations l10n) {
    switch (m) {
      case EmailFetchMode.headersOnly:
        return l10n.tr('fetchHeadersOnly');
      case EmailFetchMode.noAttachments:
        return l10n.tr('fetchNoAttachments');
      case EmailFetchMode.full:
        return l10n.tr('fetchFull');
      case EmailFetchMode.partial500k:
        return l10n.tr('fetchPartial500');
      case EmailFetchMode.partial100k:
        return l10n.tr('fetchPartial100');
      case EmailFetchMode.partial50k:
        return l10n.tr('fetchPartial50');
    }
  }

  String _barOrderLabel(List<MailMoreAction> order, AppLocalizations l10n) {
    if (MailBarOrderNotifier.same(order, MailBarOrderNotifier.leftHand)) return l10n.tr('mailBarLeftHand');
    if (MailBarOrderNotifier.same(order, MailBarOrderNotifier.rightHand)) return l10n.tr('mailBarRightHand');
    // Те же кнопки по-своему — «Свой порядок», другие — «Свои кнопки» (2.7.22).
    final same = order.length == MailBarOrderNotifier.leftHand.length &&
        order.toSet().containsAll(MailBarOrderNotifier.leftHand);
    return l10n.tr(same ? 'mailBarCustom' : 'mailBarCustomSet');
  }

  String _startupLabel(StartupFolder f, AppLocalizations l10n) => switch (f) {
        StartupFolder.allMail => l10n.allMail,
        StartupFolder.inbox => l10n.inbox,
        StartupFolder.last => l10n.tr('startupLast'),
      };

  Future<void> _pickStartup(BuildContext context, WidgetRef ref, AppLocalizations l10n) async {
    final current = ref.read(startupFolderProvider);
    // Карточкой (1.8.8), как меню «⋮»; текущая — с галочкой.
    final picked = await showChoiceSheet<StartupFolder>(
      context,
      title: l10n.tr('startupFolder'),
      selected: current,
      entries: [for (final f in StartupFolder.values) AppMenuEntry(value: f, label: _startupLabel(f, l10n))],
    );
    if (picked != null) await ref.read(startupFolderProvider.notifier).set(picked);
  }

  String _threadUnderLabel(ThreadUnderMail m, AppLocalizations l10n) => switch (m) {
        ThreadUnderMail.always => l10n.tr('threadUnderAlways'),
        ThreadUnderMail.standalone => l10n.tr('threadUnderStandalone'),
        ThreadUnderMail.never => l10n.tr('threadUnderNever'),
      };

  Future<void> _pickThreadUnder(BuildContext context, WidgetRef ref, AppLocalizations l10n) async {
    final picked = await showChoiceSheet<ThreadUnderMail>(
      context,
      title: l10n.tr('threadUnderMail'),
      selected: ref.read(threadUnderMailProvider),
      entries: [
        for (final m in ThreadUnderMail.values)
          AppMenuEntry(
            value: m,
            label: _threadUnderLabel(m, l10n),
            subtitle: switch (m) {
              ThreadUnderMail.always => l10n.tr('threadUnderAlwaysDesc'),
              ThreadUnderMail.standalone => l10n.tr('threadUnderStandaloneDesc'),
              ThreadUnderMail.never => null,
            },
          ),
      ],
    );
    if (picked != null) await ref.read(threadUnderMailProvider.notifier).set(picked);
  }

  String _folderBadgeLabel(FolderBadgeMode m, AppLocalizations l10n) => switch (m) {
        FolderBadgeMode.show => l10n.tr('feedFolderNamesShow'),
        FolderBadgeMode.hide => l10n.tr('feedFolderNamesHide'),
      };

  /// «Названия папок в ленте» (01.12.2026, просьба владельца).
  Future<void> _pickFolderBadge(BuildContext context, WidgetRef ref, AppLocalizations l10n) async {
    final picked = await showChoiceSheet<FolderBadgeMode>(
      context,
      title: l10n.tr('feedFolderNames'),
      selected: ref.read(folderBadgeModeProvider),
      entries: [
        for (final m in FolderBadgeMode.values)
          AppMenuEntry(value: m, label: _folderBadgeLabel(m, l10n)),
      ],
    );
    if (picked != null) await ref.read(folderBadgeModeProvider.notifier).set(picked);
  }

  Future<void> _pickPhotoSize(BuildContext context, WidgetRef ref, AppLocalizations l10n) async {
    final current = ref.read(featureFlagsProvider).photoSize;
    // Карточкой (1.8.8), как меню «⋮»; текущий — с галочкой.
    final picked = await showChoiceSheet<int>(
      context,
      title: l10n.tr('photoSendSize'),
      selected: current,
      entries: [
        for (final v in FeatureFlags.photoSizes)
          AppMenuEntry(value: v, label: photoSizeLabel(l10n, v), subtitle: v == 0 ? l10n.tr('photoSizeAskDesc') : null),
      ],
    );
    if (picked != null) await ref.read(featureFlagsProvider.notifier).setPhotoSize(picked);
  }

  String _fetchModeDesc(EmailFetchMode m, AppLocalizations l10n) {
    switch (m) {
      case EmailFetchMode.headersOnly:
        return l10n.tr('fetchHeadersOnlyDesc');
      case EmailFetchMode.noAttachments:
        return l10n.tr('fetchNoAttachmentsDesc');
      case EmailFetchMode.full:
        return l10n.tr('fetchFullDesc');
      default:
        return l10n.tr('fetchPartialDesc');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings = ref.watch(settingsProvider);
    final notifier = ref.read(settingsProvider.notifier);

    // Основные режимы (вынесены наверх), остальные — в "ещё"
    const primaryModes = [
      EmailFetchMode.headersOnly,
      EmailFetchMode.noAttachments,
      EmailFetchMode.full,
    ];
    const partialModes = [
      EmailFetchMode.partial500k,
      EmailFetchMode.partial100k,
      EmailFetchMode.partial50k,
    ];

    final f = ref.watch(featureFlagsProvider);
    final fn = ref.read(featureFlagsProvider.notifier);
    final limited = partialModes.contains(settings.emailFetchMode);
    // Отмеченный пункт «Ограничить размер письма»: размер, «Полностью» или
    // ничего (только заголовки — тексты заранее не загружаются).
    final EmailFetchMode? limitGroup = limited
        ? settings.emailFetchMode
        : (settings.emailFetchMode == EmailFetchMode.headersOnly ? null : EmailFetchMode.noAttachments);

    Widget undoChip(String label, int seconds) => ChoiceChip(
          label: Text(label),
          selected: f.undoSendSeconds == seconds,
          onSelected: (_) => fn.setUndoSendSeconds(seconds),
        );

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(l10n.tr(titleKey(part))), actions: const [FaqButton(section: 'mail')])),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          // ── «Список писем» (05.12.2026: «Лента и письма» — двумя экранами;
          // разбор настроек, согласовано владельцем) ──
          if (part == MailSettingsPart.reading) ...[
          SettingsSectionTitle(l10n.tr('mailListFeedSection')),
          SettingsGroup(children: [
            const ListDensityItem(),
            // Поле поиска над лентой (02.01.2027) — на телефоне; на
            // компьютере оно в шапке всегда.
            if (!AppBottomBar.desktopPlatform)
              SettingsSwitchItem(
                icon: AppIcons.search,
                title: l10n.tr('feedSearch'),
                subtitle: l10n.tr('feedSearchDesc'),
                value: ref.watch(feedSearchProvider),
                onChanged: (v) => ref.read(feedSearchProvider.notifier).set(v),
              ),
            // Быстрые фильтры строкой над лентой (1.6.45).
            SettingsSwitchItem(
              icon: AppIcons.filter_list,
              title: l10n.tr('quickFilters'),
              subtitle: l10n.tr('quickFiltersDesc'),
              value: ref.watch(quickFiltersProvider),
              onChanged: (v) => ref.read(quickFiltersProvider.notifier).set(v),
            ),
            // ── Группировка в беседы ──
            SettingsSwitchItem(
              icon: AppIcons.forum,
              title: l10n.tr('threading'),
              subtitle: l10n.tr('threadingDesc'),
              value: settings.groupByConversation,
              onChanged: (v) => notifier.setGroupByConversation(v),
            ),
            // Названия папок у писем в «Вся почта» и поиске (01.12.2026):
            // показывать или не показывать.
            SettingsItem(
              key: const ValueKey('feed_folder_names'),
              icon: AppIcons.folder,
              title: l10n.tr('feedFolderNames'),
              subtitle: _folderBadgeLabel(ref.watch(folderBadgeModeProvider), l10n),
              onTap: () => _pickFolderBadge(context, ref, l10n),
            ),
            // Сколько строк текста письма показывать (1.6.31): в ленте и в
            // карточке по удержанию — отдельно. Пустые строки пропускаются.
            // Выбор 1–4 — под названием (05.12.2026): справа он сжимал
            // название в столбик по слову («Строк / текста / в / ленте»).
            _LinesItem(
              icon: AppIcons.notes,
              title: l10n.tr('previewLinesList'),
              subtitle: l10n.tr('previewLinesHint'),
              value: settings.previewLines,
              onChanged: notifier.setPreviewLines,
            ),
            _LinesItem(
              icon: AppIcons.open_in_full,
              title: l10n.tr('previewLinesPeek'),
              value: settings.peekPreviewLines,
              onChanged: notifier.setPeekPreviewLines,
            ),
            // Свайпы в ленте — строкой (раньше — на главном экране настроек).
            SettingsItem(
              key: const ValueKey('mail_list_swipes'),
              icon: AppIcons.swipe,
              title: l10n.tr('swipeSettings'),
              subtitle: l10n.tr('swipeHint'),
              onTap: () => context.push('/settings/swipes'),
            ),
            // Кнопки карточки по удержанию письма (12.12.2026, просьба
            // пользователей: порядок и ненужное скрыть).
            SettingsItem(
              key: const ValueKey('mail_list_peek_buttons'),
              icon: AppIcons.view_module,
              title: l10n.tr('peekButtons'),
              subtitle: l10n.tr('peekButtonsDesc'),
              onTap: () => context.push('/settings/peek-buttons'),
            ),
          ]),
          // Иконки организаций (2.6.1, одна настройка вместо «Логотипов
          // BIMI»): сохранённые логотипы и значки, BIMI, значок сайта
          // отправителя — org_icon.dart. Это вид ленты — здесь, а не в
          // «Антифишинге» (замечание владельца 18.11.2026).
          const SizedBox(height: Space.s),
          SettingsGroup(children: [
            SettingsSwitchItem(
              icon: AppIcons.badge,
              title: l10n.tr('orgIcons'),
              subtitle: l10n.tr('orgIconsDesc'),
              value: settings.orgIcons,
              onChanged: notifier.setOrgIcons,
            ),
          ]),
          // «Область чтения» (планшет и компьютер) — из «Оформления».
          const _ReadingPaneSection(),
          // Письмо, вложения, перевод, VIP — строками (02.01.2027; раньше —
          // на главном экране настроек).
          const SizedBox(height: Space.l),
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('settings_mail_open'),
              icon: AppIcons.mark_email_read,
              title: l10n.tr('mailOpenSettings'),
              subtitle: l10n.tr('mailOpenSettingsDesc'),
              onTap: () => context.push('/settings/mail/open'),
            ),
            SettingsItem(
              key: const ValueKey('settings_mail_files'),
              icon: AppIcons.download,
              title: l10n.tr('mailFilesSettings'),
              subtitle: l10n.tr('mailFilesSettingsDesc'),
              onTap: () => context.push('/settings/mail/files'),
            ),
            // Перевод писем на устройстве — только Android и iPhone/iPad.
            if (translationPlatformSupported)
              SettingsItem(
                key: const ValueKey('mail_open_translate'),
                icon: AppIcons.translate,
                title: l10n.tr('translateSection'),
                subtitle: l10n.tr('mailTranslateSettingsDesc'),
                onTap: () => context.push('/settings/mail/translate'),
              ),
            SettingsItem(
              key: const ValueKey('settings_vip'),
              icon: AppIcons.rule,
              title: l10n.tr('vipRulesTitle'),
              subtitle: l10n.tr('vipRulesDesc'),
              onTap: () => context.push('/vip-settings'),
            ),
            if (kRulesAndCategoriesEnabled) ...[
              SettingsItem(
                icon: AppIcons.label,
                title: l10n.tr('categories'),
                subtitle: l10n.tr('categoriesDesc'),
                onTap: () => context.push('/settings/categories'),
              ),
              SettingsItem(
                icon: AppIcons.rule,
                title: l10n.tr('automation'),
                subtitle: l10n.tr('automationDesc'),
                onTap: () => context.push('/settings/automation'),
              ),
            ],
          ]),
          // Начальный экран и папка при запуске.
          const StartScreenSection(),
          const SizedBox(height: Space.s),
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.start,
              title: l10n.tr('startupFolder'),
              subtitle: _startupLabel(ref.watch(startupFolderProvider), l10n),
              onTap: () => _pickStartup(context, ref, l10n),
            ),
          ]),
          ],
          // ── «Открытое письмо» ──
          if (part == MailSettingsPart.open) ...[
          SettingsGroup(children: [
            // Строка «Ответить…» внизу письма (1.6.49).
            SettingsSwitchItem(
              icon: AppIcons.quickreply,
              title: l10n.tr('quickReplyBar'),
              subtitle: l10n.tr('quickReplyBarDesc'),
              value: ref.watch(quickReplyBarProvider),
              onChanged: (v) => ref.read(quickReplyBarProvider.notifier).set(v),
            ),
            // Письма в отдельном окне — на Android здесь (2.7.18, владелец
            // 08.12.2026); на компьютере — в «Написании и подписях».
            if (ComposeWindow.android && ComposeWindow.supported) const ComposeWindowSwitch(),
            // Порядок кнопок под письмом (1.7.3): под правую руку (по
            // умолчанию), под левую или свой.
            SettingsItem(
              icon: AppIcons.view_week,
              title: l10n.tr('mailBarOrder'),
              subtitle: _barOrderLabel(ref.watch(mailBarOrderProvider), l10n),
              onTap: () => showMailBarOrderSheet(context),
            ),
            // Что в «Ещё» на этой панели (2.7.21): экран «Кнопки карточки
            // письма», раздел «„Ещё“ в открытом письме».
            SettingsItem(
              key: const ValueKey('mail_more_buttons'),
              icon: AppIcons.more_horiz,
              title: l10n.tr('peekButtonsMailMore'),
              onTap: () => context.push('/settings/peek-buttons'),
            ),
            // Вопрос перед удалением кнопкой «Удалить» в письме (1.7.3).
            SettingsSwitchItem(
              icon: AppIcons.delete,
              title: l10n.tr('confirmMailDelete'),
              subtitle: l10n.tr('confirmMailDeleteDesc'),
              value: ref.watch(confirmMailDeleteProvider),
              onChanged: (v) => ref.read(confirmMailDeleteProvider.notifier).set(v),
            ),
            // Соседние письма ленты свайпом влево-вправо (1.6.49+95) — жест
            // пальцем: на компьютере не показывается (2.6.4; там ↑ ↓, J, K).
            if (_touchPlatform)
              SettingsSwitchItem(
                icon: AppIcons.swipe,
                title: l10n.tr('mailSwipePager'),
                subtitle: l10n.tr('mailSwipePagerDesc'),
                value: ref.watch(mailSwipePagerProvider),
                onChanged: (v) => ref.read(mailSwipePagerProvider.notifier).set(v),
              ),
            // Беседа под письмом (2.7.5, просьба владельца 28.11.2026).
            SettingsItem(
              key: const ValueKey('thread_under_mail'),
              icon: AppIcons.view_agenda,
              title: l10n.tr('threadUnderMail'),
              subtitle: _threadUnderLabel(ref.watch(threadUnderMailProvider), l10n),
              onTap: () => _pickThreadUnder(context, ref, l10n),
            ),
            // Широкие письма (1.5.11): по умолчанию — обычный масштаб (текст
            // размера из настроек) и кнопка «По ширине экрана» над письмом.
            StatefulBuilder(
              builder: (ctx, setLocal) => SettingsSwitchItem(
                icon: AppIcons.fit_screen,
                title: l10n.tr('wideMailFit'),
                subtitle: l10n.tr('wideMailFitDesc'),
                value: MailHtmlView.fitWide,
                onChanged: (v) {
                  MailHtmlView.fitWide = v;
                  unawaited(ref.read(sharedPrefsProvider).setBool(MailHtmlView.fitWideKey, v));
                  setLocal(() {});
                },
              ),
            ),
            // Даты в тексте письма — нажимаемые (1.9.x, просьба владельца
            // 31.10.2026): встреча, напоминание, календарь.
            SettingsSwitchItem(
              icon: AppIcons.event,
              title: l10n.tr('mailDates'),
              subtitle: l10n.tr('mailDatesDesc'),
              value: settings.mailDates,
              onChanged: (v) => notifier.setMailDates(v),
            ),
          ]),
          // Тёплый фон страницы — вид письма (раньше — в «Оформлении»).
          const WarmPageSection(),
          // Картинки из интернета — в «Безопасности»; сюда — строка
          // (замечание владельца 18.11.2026: «разрешение отображения картинок
          // не там, где пользователь ожидает»).
          const SizedBox(height: Space.s),
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('mail_open_images'),
              icon: AppIcons.image,
              title: l10n.tr('setExtImages'),
              value: l10n.tr(ref.watch(trackerBlockerProvider).blockExternalImages ? 'valueOff' : 'valueOn'),
              onTap: () => openSettingsAt(context, '/settings/mail/safety', 'loadRemoteImages'),
            ),
          ]),
          // Скорость открытия (раньше — «Для опытных»).
          const MailOpeningSection(),
          ],
          // Бывшие «Возможности» (1.6.1): работа с письмами и их открытие.
          if (part == MailSettingsPart.compose) ...[
          // Подписи и адреса — у каждого ящика свои: строка ведёт к ящику
          // (несколько — сначала выбор).
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('compose_signatures'),
              icon: AppIcons.draw,
              title: l10n.tr('signatures'),
              subtitle: l10n.tr('ntfByBox'),
              onTap: () => context.push('/settings/signatures'),
            ),
            SettingsSwitchItem(
              icon: AppIcons.edit,
              title: l10n.tr('autoSignature'),
              subtitle: l10n.tr('boxAllSection'),
              value: settings.autoInsertSignature,
              onChanged: notifier.setAutoInsertSignature,
            ),
            SettingsItem(
              key: const ValueKey('compose_sender'),
              icon: AppIcons.alternate_email,
              title: l10n.tr('boxSender'),
              subtitle: l10n.tr('ntfByBox'),
              onTap: () => context.push('/settings/sender'),
            ),
            SettingsItem(
              key: const ValueKey('compose_templates'),
              icon: AppIcons.article,
              title: l10n.tr('templatesSignature'),
              subtitle: l10n.tr('templatesSignatureDesc'),
              onTap: () => context.push('/settings/templates'),
            ),
          ]),
          ],
          // «Отправка» и «Антифишинг» — здесь, в почте (раньше лежали в
          // «Возможностях» среди разделов приложения).
          if (part == MailSettingsPart.compose) ...[
          SettingsSectionTitle(l10n.tr('sending')),
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.undo,
              title: l10n.tr('undoSendWindow'),
              subtitle: l10n.tr('undoSendWindowDesc'),
              onTap: null,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l + Sizes.icon + Space.l, 0, Space.l, Space.m),
              child: Wrap(
                spacing: Space.s,
                children: [
                  undoChip(l10n.tr('off'), 0),
                  undoChip('5 ${l10n.tr('secShort')}', 5),
                  undoChip('10 ${l10n.tr('secShort')}', 10),
                  undoChip('30 ${l10n.tr('secShort')}', 30),
                  // Отзыва уже отправленного письма нет — длинное окно отмены
                  // его заменяет.
                  undoChip('60 ${l10n.tr('secShort')}', 60),
                  undoChip('120 ${l10n.tr('secShort')}', 120),
                ],
              ),
            ),
            SettingsSwitchItem(
              icon: AppIcons.groups,
              title: l10n.tr('confirmRecipients'),
              subtitle: l10n.tr('confirmRecipientsDesc'),
              value: f.confirmRecipients,
              onChanged: fn.setConfirmRecipients,
            ),
            // Уведомление о прочтении для всех писем (2.2.0, решение
            // владельца 09.11.2026: по умолчанию выключено).
            SettingsSwitchItem(
              icon: AppIcons.done_all,
              title: l10n.tr('readReceiptAll'),
              subtitle: l10n.tr('readReceiptAllDesc'),
              value: f.readReceipts,
              onChanged: fn.setReadReceipts,
            ),
            // Дата в письме — предложить задачу или встречу (01.01.2027).
            SettingsSwitchItem(
              icon: AppIcons.event,
              title: l10n.tr('planOffersSetting'),
              subtitle: l10n.tr('planOffersSettingDesc'),
              value: f.planOffers,
              onChanged: fn.setPlanOffers,
            ),
            // Фото во вложениях (1.7.2+109): спрашивать при отправке или
            // сразу как есть / 75% / 50% / 25%.
            SettingsItem(
              key: const ValueKey('compose_photo_size'),
              icon: AppIcons.photo_size_select_large,
              title: l10n.tr('photoSendSize'),
              subtitle: f.photoSize == 0
                  ? l10n.tr('photoSizeAskDesc')
                  : l10n.tr('photoSizeFixedDesc').replaceAll('{size}', photoSizeLabel(l10n, f.photoSize)),
              hint: l10n.tr('imageSizeHelp'),
              onTap: () => unawaited(_pickPhotoSize(context, ref, l10n)),
            ),
            // Согласие отправлять звук диктовки (27.12.2026); сама диктовка —
            // кнопка с микрофоном в письме.
            if (Dictation.supported)
              if (ref.watch(managedPolicyProvider).dictation != ManagedDictation.user)
                SettingsSwitchItem(
                  icon: AppIcons.mic,
                  title: l10n.tr('dictationCloudSetting'),
                  subtitle: l10n.tr('mdmBlocked'),
                  value: false,
                  onChanged: null,
                )
              else
                SettingsSwitchItem(
                  icon: AppIcons.mic,
                  title: l10n.tr('dictationCloudSetting'),
                  subtitle: l10n
                      .tr('dictationCloudSettingDesc')
                      .replaceAll('{service}', speechService(ref.watch(speechServiceProvider).value)),
                  value: ref.watch(dictationCloudProvider).isNotEmpty,
                  onChanged: (on) => ref.read(dictationCloudProvider.notifier).allowAll(
                      on ? [for (final a in ref.read(accountsProvider)) a.id] : const []),
                ),
          ]),
          const MailWorkSection(),
          // Новое письмо отдельным окном — компьютер (Android — в «Открытом
          // письме»).
          const ComposeWindowSection(),
          ],
          if (part == MailSettingsPart.safety) ...[
          SettingsSectionTitle(l10n.tr('antiPhishing')),
          SettingsGroup(children: [
            AppRadioTile<AntiPhishingLevel>(
              title: Text(l10n.tr('phishingOff')),
              value: AntiPhishingLevel.off,
              groupValue: f.antiPhishing,
              onChanged: (v) => fn.setAntiPhishing(v!),
            ),
            AppRadioTile<AntiPhishingLevel>(
              title: Text(l10n.tr('dangerOnly')),
              subtitle: Text(l10n.tr('dangerOnlyDesc')),
              value: AntiPhishingLevel.dangerOnly,
              groupValue: f.antiPhishing,
              onChanged: (v) => fn.setAntiPhishing(v!),
            ),
            AppRadioTile<AntiPhishingLevel>(
              title: Text(l10n.tr('allWarnings')),
              subtitle: Text(l10n.tr('allWarningsDesc')),
              value: AntiPhishingLevel.all,
              groupValue: f.antiPhishing,
              onChanged: (v) => fn.setAntiPhishing(v!),
            ),
          ]),
          // Блокировка трекеров — здесь же (2.7.2, замечание владельца
          // 23.11.2026: «антифишинг и блокировку можно объединить»);
          // подробности (сервисы, письма, доверенные) — отдельным экраном.
          SettingsSectionTitle(l10n.tr('trackerBlocker')),
          SettingsIntro(l10n.tr('trackerBlockerDesc')),
          SettingsGroup(children: [
            SettingsSwitchItem(
              key: const ValueKey('safety_trackers'),
              icon: AppIcons.visibility_off,
              title: l10n.tr('trackerBlocker'),
              value: ref.watch(trackerBlockerProvider).isEnabled,
              onChanged: ref.read(trackerBlockerProvider.notifier).setEnabled,
            ),
            SettingsItem(
              key: const ValueKey('safety_trackers_log'),
              icon: AppIcons.analytics,
              title: '${l10n.tr('trackersBlocked')}: ${ref.watch(trackerBlockerProvider).totalBlocked}',
              subtitle: l10n.tr('trackerDetailsDesc'),
              onTap: () => context.push('/settings/trackers'),
            ),
          ]),
          // Картинки в письмах — и здесь (01.12.2026, просьба владельца:
          // «настройку блокировки картинок дублировать в фишинге»), та же
          // настройка, что в «Ленте и письмах».
          const _MailImagesSection(),
          // Спам (01.12.2026): «В спам» запоминает отправителя, отметки
          // спама от сервера (SpamGuard).
          const _SpamSection(),
          // «Иконки организаций» — в «Чтении», у ленты (18.11.2026).
          ],
          if (part == MailSettingsPart.files) ...[
          // Просмотр документов во вложениях (1.11.x, просьба владельца
          // 04.11.2026): выключатель и виды документов.
          const DocPreviewSettingsSection(),
          // Поиск по тексту загруженных вложений (1.12.x, просьба владельца
          // 04.11.2026) — от просмотра документов не зависит.
          const SizedBox(height: Space.s),
          SettingsGroup(children: [
            SettingsSwitchItem(
              icon: AppIcons.manage_search,
              title: l10n.tr('searchAttachmentsText'),
              subtitle: l10n.tr('searchAttachmentsTextDesc'),
              value: settings.searchAttachments,
              onChanged: notifier.setSearchAttachments,
            ),
            // Размер фото — в «Написании и отправке»; здесь его искали раньше.
            SettingsItem(
              icon: AppIcons.photo_size_select_large,
              title: l10n.tr('photoSendSize'),
              subtitle: l10n.tr('setCompose'),
              onTap: () => openSettingsAt(context, '/settings/mail/compose', 'photoSendSize'),
            ),
          ]),
          SettingsSectionTitle(l10n.tr('fetchMode')),
          SettingsIntro(l10n.tr('fetchModeSubtitle')),
          SettingsGroup(children: [
            // Ограничение размера — разновидность «Письма целиком, вложения
            // по нажатию»: при нём отмечен этот режим, а размер выбран ниже.
            for (final m in primaryModes)
              AppRadioTile<EmailFetchMode>(
                title: Text(_fetchModeLabel(m, l10n)),
                subtitle: Text(_fetchModeDesc(m, l10n)),
                value: m,
                groupValue: limited ? EmailFetchMode.noAttachments : settings.emailFetchMode,
                onChanged: (v) {
                  if (v == null) return;
                  // Уже «целиком, вложения по нажатию» с ограничением — ограничение остаётся.
                  if (limited && v == EmailFetchMode.noAttachments) return;
                  notifier.setEmailFetchMode(v);
                },
              ),
            // Ограничение по сети имеет смысл только в режиме «с вложениями»:
            // в остальных вложения и так не предзагружаются.
            if (settings.emailFetchMode == EmailFetchMode.full)
              SettingsSwitchItem(
                icon: AppIcons.wifi,
                title: l10n.tr('downloadAttachmentsWifiOnly'),
                subtitle: l10n.tr('attachmentsWifiOnlyDesc'),
                value: settings.attachmentsWifiOnly,
                onChanged: notifier.setAttachmentsWifiOnly,
              ),
            ExpansionTile(
              title: Text(l10n.tr('economyModes')),
              subtitle: Text(l10n.tr('fetchPartialDesc')),
              // Выбран режим с ограничением — список открыт.
              initiallyExpanded: limited,
              shape: const Border(),
              collapsedShape: const Border(),
              children: [
                // «Полностью» — без ограничения: раньше, выбрав «до 500 КБ»,
                // вернуться к письмам любого размера отсюда было нельзя
                // (замечание 11.10.2026).
                AppRadioTile<EmailFetchMode>(
                  title: Text(l10n.tr('fetchNoLimit')),
                  subtitle: Text(l10n.tr('fetchNoLimitDesc')),
                  value: EmailFetchMode.noAttachments,
                  groupValue: limitGroup,
                  onChanged: (_) {
                    // «С вложениями» уже без ограничения — режим не меняем.
                    if (settings.emailFetchMode != EmailFetchMode.full) {
                      notifier.setEmailFetchMode(EmailFetchMode.noAttachments);
                    }
                  },
                ),
                for (final m in partialModes)
                  AppRadioTile<EmailFetchMode>(
                    title: Text(_fetchModeLabel(m, l10n)),
                    value: m,
                    groupValue: limitGroup,
                    onChanged: (v) => notifier.setEmailFetchMode(v!),
                  ),
              ],
            ),
          ]),
          // Что хранится на телефоне: текст за период синхронизации,
          // картинки — за выбранные дни (кроме «только заголовки»).
          if (settings.emailFetchMode != EmailFetchMode.headersOnly)
            const OfflineStoreSection(),
          ],
          // Перевод писем на устройстве (1.9.x): только Android и iPhone/iPad.
          if (part == MailSettingsPart.translate) const TranslationSettingsSection(),
        ],
      ),
    );
  }
}

/// Строка «сколько строк» — название, под ним выбор 1–4 (с отступом
/// текста строки: поле, значок, промежуток).
class _LinesItem extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final int value;
  final ValueChanged<int> onChanged;
  const _LinesItem({required this.icon, required this.title, this.subtitle, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SettingsItem(icon: icon, title: title, subtitle: subtitle, onTap: null),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: Space.l + Sizes.icon + Space.l, end: Space.l, bottom: Space.m),
            child: _LinesPicker(value: value, onChanged: onChanged),
          ),
        ],
      );
}

/// Выбор числа строк превью: 1–4.
class _LinesPicker extends StatelessWidget {
  final int value;
  final ValueChanged<int> onChanged;
  const _LinesPicker({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<int>(
      showSelectedIcon: false,
      style: const ButtonStyle(
        padding: WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 4)),
      ),
      segments: [for (var i = 1; i <= 4; i++) ButtonSegment(value: i, label: Text('$i'))],
      selected: {value},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

/// Кнопки под письмом (1.7.3 — порядок; 2.7.22 — набор, владелец
/// 16.12.2026: «эти кнопки нельзя изменить, а только изменить порядок»):
/// «Стандартно» (по умолчанию), «Под правую руку» или свои — перетаскиванием
/// за ≡, «⊖» убирает кнопку в «Ещё», «Добавить кнопку» ставит на панель любое
/// действие из «Ещё». Слева направо, как на экране письма; «Ещё» не убрать.
Future<void> showMailBarOrderSheet(BuildContext context) => showAppSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (_) => const _MailBarOrderSheet(),
    );

class _MailBarOrderSheet extends ConsumerWidget {
  const _MailBarOrderSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final order = ref.watch(mailBarOrderProvider);
    final notifier = ref.read(mailBarOrderProvider.notifier);
    final right = MailBarOrderNotifier.same(order, MailBarOrderNotifier.rightHand);
    final left = MailBarOrderNotifier.same(order, MailBarOrderNotifier.leftHand);
    final full = order.length >= MailBarOrderNotifier.maxBar;
    // Группа: false — стандартно («Ответить» слева, по умолчанию), true — под
    // правую руку, null — свои кнопки.
    final bool? hand = right ? true : (left ? false : null);
    final list = ReorderableListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      buildDefaultDragHandles: false,
      itemCount: order.length,
      // onReorderItem появился в Flutter 3.41; pubspec допускает 3.38.
      // ignore: deprecated_member_use
      onReorder: (from, to) => unawaited(notifier.move(from, to)),
      itemBuilder: (ctx, i) {
        final a = order[i];
        return Material(
          key: ValueKey(a),
          type: MaterialType.transparency,
          child: ListTile(
            leading: Icon(mailMoreIcon(a)),
            title: Text(mailMoreLabel(a, l10n)),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              if (a != MailMoreAction.more)
                IconButton(
                  key: ValueKey('mail_bar_remove_${a.name}'),
                  tooltip: l10n.tr('mailBarRemove'),
                  icon: Icon(AppIcons.do_not_disturb_on, color: AppColors.errorText(context)),
                  onPressed: () => unawaited(notifier.remove(a)),
                ),
              ReorderableDragStartListener(
                index: i,
                child: const Padding(
                  padding: EdgeInsets.all(Space.s),
                  child: Icon(AppIcons.drag_handle),
                ),
              ),
            ]),
          ),
        );
      },
    );
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xs),
              child: Row(children: [
                Expanded(child: Text(l10n.tr('mailBarOrder'), style: theme.textTheme.titleMedium)),
                HelpButton(title: l10n.tr('mailBarOrder'), text: l10n.tr('mailBarOrderHint')),
              ]),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                AppRadioTile<bool>(
                  value: false,
                  groupValue: hand,
                  title: Text(l10n.tr('mailBarLeftHand')),
                  onChanged: (_) => unawaited(notifier.set(MailBarOrderNotifier.leftHand)),
                ),
                AppRadioTile<bool>(
                  value: true,
                  groupValue: hand,
                  title: Text(l10n.tr('mailBarRightHand')),
                  onChanged: (_) => unawaited(notifier.set(MailBarOrderNotifier.rightHand)),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xs),
                  child: Text(l10n.tr('mailBarDragHint'),
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                ),
                list,
                ListTile(
                  key: const ValueKey('mail_bar_add'),
                  enabled: !full,
                  leading: const Icon(AppIcons.add),
                  title: Text(l10n.tr('peekButtonsAdd')),
                  subtitle: full ? Text(l10n.tr('mailBarFull')) : null,
                  onTap: full ? null : () => unawaited(_pickAdd(context, ref, order)),
                ),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.s),
              child: Align(
                alignment: Alignment.centerRight,
                child: FilledButton(onPressed: () => Navigator.of(context).pop(), child: Text(l10n.tr('done'))),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Шторка: какое действие поставить на панель — по группам, как в «Ещё»;
  /// только то, что на этом устройстве бывает, и чего на панели ещё нет.
  Future<void> _pickAdd(BuildContext context, WidgetRef ref, List<MailMoreAction> order) async {
    final l10n = AppLocalizations.of(context);
    final groups = <(String, List<MailMoreAction>)>[
      for (final (title, items) in mailMoreGroups)
        (title, [for (final a in items) if (!order.contains(a) && mailMoreAvailable(ref, a)) a]),
    ];
    final picked = await showAppSheet<MailMoreAction>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(ctx).height * 0.8),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.only(left: Space.l, right: Space.l, bottom: Space.s),
              child: Text(l10n.tr('peekButtonsAdd'), style: Theme.of(ctx).textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(shrinkWrap: true, children: [
                for (final (title, items) in groups)
                  if (items.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, Space.xs),
                      child: Text(l10n.tr(title),
                          style: Theme.of(ctx).textTheme.labelMedium?.copyWith(color: AppColors.mutedText(ctx))),
                    ),
                    for (final a in items)
                      ListTile(
                        key: ValueKey('mail_bar_pick_${a.name}'),
                        leading: Icon(mailMoreIcon(a)),
                        title: Text(mailMoreLabel(a, l10n)),
                        onTap: () => Navigator.of(ctx).pop(a),
                      ),
                  ],
              ]),
            ),
          ]),
        ),
      ),
    );
    if (picked == null) return;
    await ref.read(mailBarOrderProvider.notifier).add(picked);
  }
}

/// «Картинки в письмах»: загружать картинки из интернета сразу или по кнопке
/// «Показать изображения»; доверенные отправители — в «Блокировке трекеров».
class _MailImagesSection extends ConsumerWidget {
  const _MailImagesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final t = ref.watch(trackerBlockerProvider);
    final n = ref.read(trackerBlockerProvider.notifier);
    final blocked = t.blockExternalImages;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSectionTitle(l10n.tr('mailImagesSection')),
        SettingsGroup(children: [
          SettingsSwitchItem(
            icon: AppIcons.image,
            title: l10n.tr('loadRemoteImages'),
            subtitle: l10n.tr('loadRemoteImagesDesc'),
            value: !blocked,
            onChanged: (load) => n.setBlockExternalImages(!load),
          ),
          SettingsItem(
            icon: AppIcons.verified_user,
            title: l10n.tr('imageAllowlistDesc'),
            subtitle: '${l10n.tr('whitelistedDomains')}: ${t.whitelistedDomains.length}',
            onTap: () => context.push('/settings/trackers'),
          ),
        ]),
      ],
    );
  }
}

/// «Спам» в «Защите писем» (01.12.2026, решение владельца «делай 1 и 2»):
/// запоминать отправителей после «В спам» и переносить письма с отметкой
/// спама от сервера; заблокированные — в «VIP и правилах».
class _SpamSection extends ConsumerStatefulWidget {
  const _SpamSection();

  @override
  ConsumerState<_SpamSection> createState() => _SpamSectionState();
}

class _SpamSectionState extends ConsumerState<_SpamSection> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final guard = ref.read(spamGuardProvider);
    final blocked = ref.watch(senderRulesProvider).where((r) => r.action == SenderAction.block).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SettingsSectionTitle(l10n.spam),
      SettingsGroup(children: [
        SettingsSwitchItem(
          key: const ValueKey('safety_spam_learn'),
          icon: AppIcons.report,
          title: l10n.tr('spamLearn'),
          subtitle: l10n.tr('spamLearnDesc'),
          value: guard.learnOn,
          onChanged: (v) async {
            await guard.setLearn(v);
            if (mounted) setState(() {});
          },
        ),
        SettingsSwitchItem(
          key: const ValueKey('safety_spam_server'),
          icon: AppIcons.verified_user,
          title: l10n.tr('spamServerMarks'),
          subtitle: l10n.tr('spamServerMarksDesc'),
          value: guard.serverMarksOn,
          onChanged: (v) async {
            await guard.setServerMarks(v);
            if (mounted) setState(() {});
          },
        ),
        SettingsItem(
          key: const ValueKey('safety_spam_blocked'),
          icon: AppIcons.block,
          title: l10n.tr('senderRulesSection'),
          subtitle: blocked == 0 ? l10n.tr('none') : '$blocked',
          onTap: () => context.push('/vip-settings'),
        ),
      ]),
    ]);
  }
}

/// «Область чтения» (1.12.x, как «Вид → Область чтения» в Outlook): справа,
/// снизу или скрыта — только где лента и письмо бывают рядом: планшет и
/// компьютер. С 18.11.2026 — в «Чтении» (было в «Оформлении»).
class _ReadingPaneSection extends ConsumerWidget {
  const _ReadingPaneSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wide = SettingsInSplit.of(context) ||
        AdaptiveLayout.isTablet(context) ||
        (!kIsWeb &&
            (defaultTargetPlatform == TargetPlatform.windows ||
                defaultTargetPlatform == TargetPlatform.macOS ||
                defaultTargetPlatform == TargetPlatform.linux));
    if (!wide) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SettingsSectionTitle(l10n.tr('readingPane')),
        SettingsGroup(children: [
          for (final p in PanePosition.values)
            AppRadioTile<PanePosition>(
              title: Text(readingPaneLabel(l10n, p).label),
              subtitle: readingPaneLabel(l10n, p).hint == null ? null : Text(readingPaneLabel(l10n, p).hint!),
              value: p,
              groupValue: ref.watch(readingPaneProvider),
              onChanged: (v) => ref.read(readingPaneProvider.notifier).set(v ?? PanePosition.right),
            ),
        ]),
      ],
    );
  }
}

// lib/features/settings/settings_search.dart
// Поиск по настройкам (Ф4, docs/plan/UI_REDESIGN.md): по названию настройки
// и экрана на языке интерфейса. Нажатие открывает экран, где она лежит.
// Раньше «где включаются тихие часы» приходилось искать, открывая разделы
// по очереди.

import 'widgets/settings_split.dart';
import '../../core/constants/app_constants.dart' show kRulesAndCategoriesEnabled;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import '../../core/theme/app_icons.dart';
import 'package:go_router/go_router.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';

class _Entry {
  final String key;
  final String screenKey;
  final IconData icon;
  final String route;

  /// Настройка есть только на Android (1.6.49: фон виджетов).
  final bool androidOnly;

  /// Только на телефоне и планшете — Android и iPhone (1.7.0: тема виджетов).
  final bool mobileOnly;

  /// Только на компьютере (2.7.18: окно письма — на Android в другом экране).
  final bool desktopOnly;

  const _Entry(this.key, this.screenKey, this.icon, this.route,
      {this.androidOnly = false, this.mobileOnly = false, this.desktopOnly = false});
}

const _entries = <_Entry>[
  // Разбор настроек 05.12.2026 (docs/plan/SETTINGS_REVIEW_2026-12.md):
  // второй аргумент — экран, где настройка лежит теперь.
  // ── Почтовые ящики ──
  _Entry('manageMailboxes', 'mailboxesTitle', AppIcons.manage_accounts, '/settings/accounts'),
  _Entry('accounts', 'mailboxesTitle', AppIcons.manage_accounts, '/settings/accounts'),
  _Entry('addAccount', 'manageMailboxes', AppIcons.add, '/login?mode=add'),
  _Entry('accountGroups', 'manageMailboxes', AppIcons.folder_shared, '/settings/groups'),
  _Entry('syncPeriod', 'manageMailboxes', AppIcons.date_range, '/settings/accounts'),
  // ── Оформление ──
  _Entry('appearanceTitle', 'sectionGeneral', AppIcons.format_paint, '/settings/appearance'),
  _Entry('theme', 'appearanceTitle', AppIcons.palette, '/settings/appearance'),
  _Entry('apColorTheme', 'appearanceTitle', AppIcons.palette, '/settings/appearance'),
  _Entry('apAccent', 'appearanceTitle', AppIcons.colorize, '/settings/appearance'),
  _Entry('apListTint', 'appearanceTitle', AppIcons.format_paint, '/settings/appearance'),
  _Entry('apCorners', 'appearanceTitle', AppIcons.rounded_corner, '/settings/appearance'),
  _Entry('apDensity', 'appearanceTitle', AppIcons.density_medium, '/settings/appearance'),
  _Entry('dynamicColor', 'appearanceTitle', AppIcons.palette, '/settings/appearance'),
  _Entry('warmPage', 'appearanceTitle', AppIcons.wb_sunny, '/settings/appearance'),
  // ── Текст и экран ──
  _Entry('textScreenTitle', 'sectionGeneral', AppIcons.text_fields, '/settings/general'),
  _Entry('language', 'textScreenTitle', AppIcons.language, '/settings/general'),
  _Entry('uiFontTitle', 'textScreenTitle', AppIcons.font_download, '/settings/general'),
  _Entry('uiFontCustom', 'textScreenTitle', AppIcons.font_download, '/settings/general'),
  _Entry('fontSize', 'textScreenTitle', AppIcons.format_size, '/settings/general'),
  _Entry('uiScaleTitle', 'textScreenTitle', AppIcons.zoom_in, '/settings/general'),
  _Entry('allowRotation', 'textScreenTitle', AppIcons.screen_rotation, '/settings/general', mobileOnly: true),
  _Entry('menuSideTitle', 'textScreenTitle', AppIcons.menu, '/settings/general', mobileOnly: true),
  // Разделы бокового меню (2.7.17): «Папки», «Умные папки», «Избранное».
  _Entry('drawerSectionsTitle', 'textScreenTitle', AppIcons.menu, '/settings/general'),
  // Нижняя панель «островом» (13.12.2026).
  _Entry('barIsland', 'textScreenTitle', AppIcons.rounded_corner, '/settings/general', mobileOnly: true),
  // ── Уведомления ──
  _Entry('notifications', 'sectionGeneral', AppIcons.notifications, '/settings/notifications'),
  _Entry('notifyNewMail', 'notifications', AppIcons.notifications, '/settings/notifications'),
  _Entry('sound', 'notifications', AppIcons.volume_up, '/settings/notifications'),
  _Entry('vibration', 'notifications', AppIcons.vibration, '/settings/notifications'),
  _Entry('quietHours', 'notifications', AppIcons.bedtime, '/settings/notifications'),
  _Entry('focusMode', 'notifications', AppIcons.do_not_disturb_on, '/settings/notifications'),
  // 1.6.45: пробное уведомление.
  _Entry('ntfTestAction', 'notifications', AppIcons.notifications_active, '/settings/notifications'),
  // Беседы в уведомлениях (Android) — из «Расширенных», 05.12.2026.
  _Entry('notifyVipConversations', 'notifications', AppIcons.chat, '/settings/notifications', androidOnly: true),
  _Entry('notifyPeopleConversations', 'notifications', AppIcons.chat, '/settings/notifications', androidOnly: true),
  _Entry('notifyAllConversations', 'notifications', AppIcons.chat, '/settings/notifications', androidOnly: true),
  // ── Виджеты (телефон и планшет) ──
  _Entry('widgetsSettingsTitle', 'sectionGeneral', AppIcons.widgets, '/settings/widgets', mobileOnly: true),
  _Entry('widgetMailTitle', 'widgetsSettingsTitle', AppIcons.widgets, '/settings/widgets', mobileOnly: true),
  _Entry('widgetThemeTitle', 'widgetsSettingsTitle', AppIcons.palette, '/settings/widgets', mobileOnly: true),
  _Entry('widgetBgTitle', 'widgetsSettingsTitle', AppIcons.palette, '/settings/widgets', androidOnly: true),
  // ── Специальные возможности ──
  _Entry('highContrast', 'accessibility', AppIcons.contrast, '/settings/accessibility'),
  _Entry('colorBlind', 'accessibility', AppIcons.palette, '/settings/accessibility'),
  _Entry('dyslexiaFont', 'accessibility', AppIcons.font_download, '/settings/accessibility'),
  _Entry('reduceMotion', 'accessibility', AppIcons.animation, '/settings/accessibility'),
  // ── Список писем ──
  _Entry('mailListSettings', 'sectionMail', AppIcons.view_agenda, '/settings/mail'),
  _Entry('startScreen', 'mailListSettings', AppIcons.home, '/settings/mail'),
  _Entry('startupFolder', 'mailListSettings', AppIcons.start, '/settings/mail'),
  _Entry('quickFilters', 'mailListSettings', AppIcons.filter_list, '/settings/mail'),
  _Entry('threading', 'mailListSettings', AppIcons.forum, '/settings/mail'),
  _Entry('feedFolderNames', 'mailListSettings', AppIcons.folder, '/settings/mail'),
  _Entry('orgIcons', 'mailListSettings', AppIcons.verified, '/settings/mail'),
  _Entry('readingPane', 'mailListSettings', AppIcons.vertical_split, '/settings/mail'),
  _Entry('swipeSettings', 'mailListSettings', AppIcons.swipe, '/settings/swipes'),
  _Entry('swipeInTriage', 'swipeSettings', AppIcons.swipe, '/settings/swipes'),
  // Кнопки карточки письма по удержанию (12.12.2026).
  _Entry('peekButtons', 'mailListSettings', AppIcons.view_module, '/settings/peek-buttons'),
  // ── Открытое письмо ──
  _Entry('mailOpenSettings', 'sectionMail', AppIcons.mark_email_read, '/settings/mail/open'),
  _Entry('quickReplyBar', 'mailOpenSettings', AppIcons.quickreply, '/settings/mail/open'),
  // Письма в отдельном окне: Android — здесь (2.7.18), компьютер — ниже.
  _Entry('composeWindowTitle', 'mailOpenSettings', AppIcons.open_in_new, '/settings/mail/open', androidOnly: true),
  // Кнопки под письмом и вопрос перед удалением (1.7.3).
  _Entry('mailBarOrder', 'mailOpenSettings', AppIcons.view_week, '/settings/mail/open'),
  _Entry('peekButtonsMailMore', 'mailOpenSettings', AppIcons.more_horiz, '/settings/peek-buttons'),
  _Entry('confirmMailDelete', 'mailOpenSettings', AppIcons.delete, '/settings/mail/open'),
  _Entry('mailSwipePager', 'mailOpenSettings', AppIcons.swipe, '/settings/mail/open', mobileOnly: true),
  _Entry('threadUnderMail', 'mailOpenSettings', AppIcons.forum, '/settings/mail/open'),
  _Entry('wideMailFit', 'mailOpenSettings', AppIcons.open_in_new, '/settings/mail/open'),
  _Entry('mailDates', 'mailOpenSettings', AppIcons.date_range, '/settings/mail/open'),
  _Entry('loadRemoteImages', 'mailOpenSettings', AppIcons.image, '/settings/mail/open'),
  _Entry('translateSection', 'mailOpenSettings', AppIcons.translate, '/settings/mail/translate'),
  // ── Написание и подписи ──
  _Entry('composeSignatures', 'sectionMail', AppIcons.edit, '/settings/mail/compose'),
  _Entry('undoSendWindow', 'composeSignatures', AppIcons.undo, '/settings/mail/compose'),
  _Entry('confirmRecipients', 'composeSignatures', AppIcons.groups, '/settings/mail/compose'),
  _Entry('readReceiptAll', 'composeSignatures', AppIcons.done_all, '/settings/mail/compose'),
  // Бывшие «Возможности» (1.6.1 — в «Почте» и «Календаре»).
  _Entry('expRecipTitle', 'composeSignatures', AppIcons.group, '/settings/mail/compose'),
  // «Люди в цитатах» (1.10.5 — из «Экспериментального» в «Почту»).
  _Entry('quotePeopleTitle', 'composeSignatures', AppIcons.groups, '/settings/mail/compose'),
  _Entry('expRulesTitle', 'composeSignatures', AppIcons.rule, '/settings/mail/compose'),
  _Entry('composeWindowTitle', 'composeSignatures', AppIcons.open_in_new, '/settings/mail/compose', desktopOnly: true),
  _Entry('templatesSignature', 'composeSignatures', AppIcons.article, '/settings/templates'),
  _Entry('signatures', 'composeSignatures', AppIcons.draw, '/settings/signatures'),
  _Entry('customGreeting', 'composeSignatures', AppIcons.waving_hand, '/settings/signatures'),
  // ── Вложения и загрузка ──
  _Entry('mailFilesSettings', 'sectionMail', AppIcons.download, '/settings/mail/files'),
  _Entry('fetchMode', 'mailFilesSettings', AppIcons.download, '/settings/mail/files'),
  _Entry('downloadAttachmentsWifiOnly', 'mailFilesSettings', AppIcons.wifi, '/settings/mail/files'),
  _Entry('photoSendSize', 'mailFilesSettings', AppIcons.photo_size_select_large, '/settings/mail/files'),
  _Entry('docPreview', 'mailFilesSettings', AppIcons.description, '/settings/mail/files'),
  _Entry('searchAttachmentsText', 'mailFilesSettings', AppIcons.manage_search, '/settings/mail/files'),
  // ── VIP и правила ──
  _Entry('vipRulesTitle', 'sectionMail', AppIcons.rule, '/vip-settings'),
  _Entry('vipManage', 'vipRulesTitle', AppIcons.star, '/vip-settings'),
  _Entry('rulesSection', 'vipRulesTitle', AppIcons.rule, '/vip-settings'),
  // Фильтры на сервере — выбор ящика в «Правилах» (1.7.3), у ящика — в его настройках.
  _Entry('sieveTitle', 'vipRulesTitle', AppIcons.filter_list, '/vip-settings'),
  // Exchange на сервере (EWS, 11.10.2026)
  _Entry('srvRulesTitle', 'vipRulesTitle', AppIcons.rule, '/settings/server-rules'),
  _Entry('srvRecoverTitle', 'vipRulesTitle', AppIcons.restore, '/settings/recover-deleted'),
  _Entry('autoReplies', 'sectionMail', AppIcons.beach_access, '/settings/auto-reply'),
  // Категории и автоматизация скрыты (kRulesAndCategoriesEnabled).
  if (kRulesAndCategoriesEnabled) _Entry('categories', 'categories', AppIcons.label, '/settings/categories'),
  if (kRulesAndCategoriesEnabled) _Entry('automation', 'automation', AppIcons.rule, '/settings/automation'),
  // ── Разделы: что показывать и настройки разделов ──
  _Entry('sectionModules', 'sectionApp', AppIcons.dashboard, '/settings/profile'),
  _Entry('tasksTab', 'sectionModules', AppIcons.check_box, '/settings/profile'),
  _Entry('myDay', 'sectionModules', AppIcons.myDay, '/settings/profile'),
  _Entry('controlFilter', 'sectionModules', AppIcons.task_alt, '/settings/profile'),
  _Entry('digestSetting', 'sectionModules', AppIcons.notifications_active, '/settings/profile'),
  _Entry('defaultView', 'calendar', AppIcons.view_module, '/settings/calendar'),
  _Entry('phoneMirrorCalendar', 'calendar', AppIcons.calendar_today, '/settings/calendar', mobileOnly: true),
  _Entry('weekStartsOn', 'calendar', AppIcons.today, '/settings/calendar'),
  _Entry('weekNumbers', 'calendar', AppIcons.format_list_numbered, '/settings/calendar'),
  _Entry('defaultReminder', 'calendar', AppIcons.notifications, '/settings/calendar'),
  _Entry('eventFallbackReminder', 'calendar', AppIcons.notifications_active, '/settings/calendar'),
  _Entry('eventAlarmClock', 'calendar', AppIcons.alarm, '/settings/calendar'),
  _Entry('deviceCalendar', 'calendar', AppIcons.upload, '/settings/calendar'),
  _Entry('meetingPrepTitle', 'calendar', AppIcons.groups, '/settings/calendar'),
  _Entry('expHubTitle', 'calendar', AppIcons.calendar_today, '/settings/calendar'),
  _Entry('sortOrder', 'contacts', AppIcons.sort_by_alpha, '/settings/contacts'),
  _Entry('showPhotos', 'contacts', AppIcons.account_circle, '/settings/contacts'),
  _Entry('deviceAddressBook', 'contacts', AppIcons.import_contacts, '/settings/contacts'),
  _Entry('phoneMirrorContacts', 'contacts', AppIcons.contacts, '/settings/contacts', mobileOnly: true),
  _Entry('defaultView', 'toDo', AppIcons.filter_list, '/settings/tasks'),
  _Entry('defaultReminder', 'toDo', AppIcons.notification_add, '/settings/tasks'),
  _Entry('textPreview', 'notes', AppIcons.notes, '/settings/notes'),
  // ── Синхронизация и фон ──
  _Entry('syncBgTitle', 'sectionApp', AppIcons.sync, '/settings/sync'),
  _Entry('sync', 'syncBgTitle', AppIcons.sync, '/settings/sync'),
  // Режимы проверки почты всех ящиков — здесь (06.12.2026).
  _Entry('checkMail', 'syncBgTitle', AppIcons.sync, '/settings/sync'),
  _Entry('scheduleTitle', 'syncBgTitle', AppIcons.schedule, '/settings/delivery-schedule'),
  _Entry('checkScheduled', 'syncBgTitle', AppIcons.schedule, '/settings/delivery-schedule'),
  _Entry('syncConflicts', 'syncBgTitle', AppIcons.sync_problem, '/settings/conflicts'),
  _Entry('permissions', 'syncBgTitle', AppIcons.admin_panel_settings, '/settings/permissions'),
  _Entry('runInBackground', 'permissions', AppIcons.cloud_sync, '/settings/permissions'),
  _Entry('bgNotifHide', 'permissions', AppIcons.notifications_off, '/settings/permissions'),
  // ── Безопасность ──
  _Entry('security', 'sectionApp', AppIcons.shield, '/settings/privacy'),
  _Entry('pinLock', 'security', AppIcons.pin, '/settings/privacy'),
  // Названия в виджетах при PIN-коде (19.12.2026).
  _Entry('pinWidgetTitles', 'security', AppIcons.widgets, '/settings/privacy', mobileOnly: true),
  _Entry('mailProtection', 'security', AppIcons.phishing, '/settings/mail/safety'),
  _Entry('antiPhishing', 'mailProtection', AppIcons.phishing, '/settings/mail/safety'),
  _Entry('trackerBlocker', 'mailProtection', AppIcons.visibility_off, '/settings/mail/safety'),
  _Entry('blockExternalImages', 'mailProtection', AppIcons.image_not_supported, '/settings/trackers'),
  // ── Данные и место ──
  _Entry('sectionStorageData', 'sectionApp', AppIcons.storage, '/settings/data'),
  // Архив Ogneliss (1.7.3).
  _Entry('ognaArchive', 'sectionStorageData', AppIcons.inventory_2, '/settings/archive'),
  _Entry('archiveAuto', 'ognaArchive', AppIcons.schedule, '/settings/archive'),
  _Entry('archiveCopySave', 'ognaArchive', AppIcons.cloud_upload, '/settings/archive'),
  _Entry('archiveAppSection', 'ognaArchive', AppIcons.settings_backup_restore, '/settings/archive'),
  _Entry('backupTitle', 'sectionStorageData', AppIcons.settings_backup_restore, '/settings/backup'),
  _Entry('storage', 'sectionStorageData', AppIcons.storage, '/settings/storage'),
  // ── Справка ──
  _Entry('faqTitle', 'sectionHelp', AppIcons.help, '/settings/faq'),
  _Entry('about', 'sectionHelp', AppIcons.info, '/settings/about'),
  // «Для опытных» (бывшие «Расширенные настройки»): скорость открытия писем,
  // безопасность соединения, защита данных, журнал, сброс.
  _Entry('forExperts', 'sectionHelp', AppIcons.tune, '/settings/advanced'),
  _Entry('speedSection', 'forExperts', AppIcons.bolt, '/settings/advanced'),
  _Entry('expSpareTitle', 'forExperts', AppIcons.bolt, '/settings/advanced'),
  _Entry('expNativeTitle', 'forExperts', AppIcons.article, '/settings/advanced'),
  _Entry('expInlineReqTitle', 'forExperts', AppIcons.image, '/settings/advanced'),
  _Entry('expEasSessionTitle', 'forExperts', AppIcons.bolt, '/settings/advanced'),
  _Entry('connectionSecurity', 'forExperts', AppIcons.verified_user, '/settings/security'),
  _Entry('dlpTitle', 'forExperts', AppIcons.shield, '/settings/dlp'),
  _Entry('logsTitle', 'forExperts', AppIcons.bug_report, '/settings/logs'),
  _Entry('resetApp', 'forExperts', AppIcons.delete_forever, '/settings/advanced'),
  // На пробе в «Экспериментальном» с 05.12.2026; с 06.12.2026 включены по
  // умолчанию и стоят в «Специальных возможностях → Движение».
  _Entry('uiAnimations', 'accessibility', AppIcons.auto_awesome, '/settings/accessibility'),
];

class SettingsSearchDelegate extends SearchDelegate<void> {
  final AppLocalizations l10n;

  /// Настройки в две колонки: найденный раздел — справа, вместо открытого.
  final bool split;
  SettingsSearchDelegate(this.l10n, {this.split = false}) : super(searchFieldLabel: l10n.tr('settingsSearchHint'));

  @override
  List<Widget> buildActions(BuildContext context) => [
        if (query.isNotEmpty)
          IconButton(
            tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
            icon: const Icon(AppIcons.clear),
            onPressed: () => query = '',
          ),
      ];

  @override
  Widget buildLeading(BuildContext context) => IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        icon: const Icon(AppIcons.arrow_back),
        onPressed: () => close(context, null),
      );

  @override
  Widget buildResults(BuildContext context) => _list(context);

  @override
  Widget buildSuggestions(BuildContext context) => _list(context);

  Widget _list(BuildContext context) {
    final q = query.trim().toLowerCase();
    final router = GoRouter.of(context);
    final android = defaultTargetPlatform == TargetPlatform.android;
    final mobile = android || defaultTargetPlatform == TargetPlatform.iOS;
    final hits = [
      for (final e in _entries)
        if ((android || !e.androidOnly) && (mobile || !e.mobileOnly) && (!mobile || !e.desktopOnly) &&
            (q.isEmpty ||
                l10n.tr(e.key).toLowerCase().contains(q) ||
                l10n.tr(e.screenKey).toLowerCase().contains(q)))
          e,
    ];
    if (hits.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(Space.xl),
          child: Text(l10n.tr('noResults'), style: Theme.of(context).textTheme.bodyLarge),
        ),
      );
    }
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      itemCount: hits.length,
      itemBuilder: (context, i) {
        final e = hits[i];
        final title = l10n.tr(e.key);
        final screen = l10n.tr(e.screenKey);
        return ListTile(
          leading: Icon(e.icon, color: scheme.primary),
          title: Text(title),
          subtitle: screen == title ? null : Text(screen),
          trailing: const Icon(AppIcons.chevron_right),
          onTap: () {
            final nav = Navigator.of(context, rootNavigator: true);
            close(context, null);
            // Настройка на главном экране настроек — поиск открыт с него,
            // достаточно закрыть поиск.
            if (e.route != '/settings') openSettingsSectionWith(router, nav, e.route, split: split);
          },
        );
      },
    );
  }
}

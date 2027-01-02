// lib/features/settings/settings_search.dart
// Поиск по настройкам: прямо в списке разделов (02.01.2027,
// docs/plan/SETTINGS_MALACHITE.md). Находит настройку по названию, экрану и
// обычным словам ([kSettingsKeywords]), показывает путь «Раздел › Экран» и
// открывает страницу сразу на нужной строке ([SettingsSpot]). Настройка
// ящика — по строке на ящик, с тем, что у него выбрано.

import 'dart:math' show max;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import 'package:material_ui/material_ui.dart';

import '../../core/constants/app_constants.dart' show kRulesAndCategoriesEnabled;
import '../../core/theme/app_icons.dart';
import '../../data/models/account_model.dart';
import '../../l10n/app_localizations.dart';
import '../../services/accounts/account_labels.dart' show accountLabelsProvider;
import '../../services/mail/auto_reply_status.dart' show autoReplyStatusProvider;
import '../../services/notifications/account_notify_mode.dart' show AccountNotify;
import '../../widgets/common/account_avatar.dart' show AccountAvatar;
import '../../widgets/ui/empty_state.dart';
import '../../widgets/ui/settings_group.dart';
import '../mail/providers/mail_providers.dart' show accountsProvider;
import 'screens/account_screen.dart' show AccountScreen;
import 'screens/exchange_tools_screen.dart' show serverToolsAccount;
import 'screens/sieve_rules_screen.dart' show sieveAccount;
import 'settings_keywords.dart';
import 'settings_sections.dart';
import 'widgets/box_gate.dart';
import 'widgets/box_notify.dart' show notifyModeProvider;

/// Запрос поиска. Один на все страницы настроек: в две колонки список слева
/// у каждой страницы свой. Закрыли настройки — запроса нет.
final settingsQueryProvider = StateProvider.autoDispose<String>((_) => '');

/// Строка поиска: настройка и страница, где она лежит.
typedef SettingsEntry = ({String key, String route, bool page, String? near});

/// Все строки для этого устройства — тесту: каждую он открывает и проверяет,
/// что страница её показала.
@visibleForTesting
List<SettingsEntry> get settingsEntries => [for (final e in _here()) (key: e.key, route: e.route, page: e.page, near: e.near)];

class _Entry {
  /// Ключ перевода названия.
  final String key;

  /// Ключ названия экрана, на котором строка лежит.
  final String screenKey;
  final IconData icon;

  /// Адрес страницы; {id} — страница ящика.
  final String route;

  /// Это сама страница, а не строка на ней.
  final bool page;

  /// Строка видна не всегда (ждёт другой настройки) — тогда показать эту.
  final String? near;

  /// Настройка есть только на Android (1.6.49: фон виджетов).
  final bool androidOnly;

  /// Только на телефоне и планшете — Android и iPhone (1.7.0: тема виджетов).
  final bool mobileOnly;

  /// Только на компьютере (2.7.18: окно письма — на Android в другом экране).
  final bool desktopOnly;

  const _Entry(this.key, this.screenKey, this.icon, this.route,
      {this.page = false, this.near, this.androidOnly = false, this.mobileOnly = false, this.desktopOnly = false});

  bool get box => route.contains('{id}');

  /// Каким ящикам подходит.
  bool fits(AccountModel a) => switch (key) {
        'sieveTitle' => sieveAccount(a),
        'srvRulesTitle' || 'srvRecoverTitle' => serverToolsAccount(a),
        _ => !a.isOnlineArchive || key == 'boxReceive' || key == 'syncPeriod' || key == 'folderSync',
      };
}

const _entries = <_Entry>[
  // ── Почтовые ящики ── ({id} — строка на каждый подходящий ящик)
  _Entry('manageMailboxes', 'mailboxesTitle', AppIcons.manage_accounts, '/settings/accounts', page: true),
  _Entry('boxReceive', 'mailboxesTitle', AppIcons.inbox, '/settings/account/{id}/receiving', page: true),
  _Entry('syncPeriod', 'boxReceive', AppIcons.date_range, '/settings/account/{id}/receiving'),
  _Entry('folderSync', 'boxReceive', AppIcons.folder_copy, '/settings/folder-sync?accountId={id}', page: true),
  _Entry('boxSender', 'mailboxesTitle', AppIcons.send, '/settings/account/{id}/sending', page: true),
  _Entry('accNotify', 'mailboxesTitle', AppIcons.notifications, '/settings/account/{id}'),
  _Entry('signatures', 'mailboxesTitle', AppIcons.draw, '/settings/signatures?accountId={id}', page: true),
  _Entry('customGreeting', 'signatures', AppIcons.waving_hand, '/settings/signatures?accountId={id}'),
  _Entry('autoReplies', 'mailboxesTitle', AppIcons.beach_access, '/settings/auto-reply?accountId={id}', page: true),
  _Entry('sieveTitle', 'mailboxesTitle', AppIcons.filter_list, '/settings/sieve?accountId={id}', page: true),
  _Entry('srvRulesTitle', 'mailboxesTitle', AppIcons.rule, '/settings/server-rules?accountId={id}', page: true),
  _Entry('srvRecoverTitle', 'mailboxesTitle', AppIcons.restore, '/settings/recover-deleted?accountId={id}', page: true),
  _Entry('addAccount', 'manageMailboxes', AppIcons.add, '/login?mode=add', page: true),
  _Entry('accountGroups', 'manageMailboxes', AppIcons.folder_shared, '/settings/groups', page: true),
  // ── Оформление и текст ──
  _Entry('setLook', 'setLook', AppIcons.format_paint, '/settings/appearance', page: true),
  _Entry('theme', 'setLook', AppIcons.palette, '/settings/appearance'),
  _Entry('apColorTheme', 'setLook', AppIcons.palette, '/settings/appearance'),
  _Entry('apAccent', 'setLook', AppIcons.colorize, '/settings/appearance'),
  _Entry('apListTint', 'setLook', AppIcons.format_paint, '/settings/appearance'),
  _Entry('apCorners', 'setLook', AppIcons.rounded_corner, '/settings/appearance'),
  _Entry('dynamicColor', 'setLook', AppIcons.palette, '/settings/appearance'),
  _Entry('language', 'setLook', AppIcons.language, '/settings/appearance'),
  _Entry('uiFontTitle', 'setLook', AppIcons.font_download, '/settings/appearance'),
  _Entry('uiFontAdd', 'setLook', AppIcons.font_download, '/settings/appearance'),
  _Entry('fontSize', 'setLook', AppIcons.format_size, '/settings/appearance'),
  _Entry('uiScaleTitle', 'setLook', AppIcons.zoom_in, '/settings/appearance'),
  // ── Уведомления ──
  _Entry('ntfWhy', 'notifications', AppIcons.help, '/settings/notify-check', page: true),
  _Entry('notifications', 'notifications', AppIcons.notifications, '/settings/notifications', page: true),
  _Entry('notifyNewMail', 'notifications', AppIcons.notifications, '/settings/notifications'),
  _Entry('sound', 'notifications', AppIcons.volume_up, '/settings/notifications'),
  _Entry('vibration', 'notifications', AppIcons.vibration, '/settings/notifications', mobileOnly: true),
  _Entry('quietHours', 'notifications', AppIcons.bedtime, '/settings/notifications'),
  _Entry('focusMode', 'notifications', AppIcons.do_not_disturb_on, '/settings/notifications'),
  _Entry('notifyMessengerStyle', 'notifications', AppIcons.chat, '/settings/notifications', androidOnly: true),
  _Entry('notifyLinesTitle', 'notifications', AppIcons.notes, '/settings/notifications'),
  // 1.6.45: пробное уведомление.
  _Entry('ntfTestAction', 'notifications', AppIcons.notifications_active, '/settings/notifications'),
  // Беседы в уведомлениях (Android) — из «Расширенных», 05.12.2026.
  _Entry('notifyVipConversations', 'notifications', AppIcons.chat, '/settings/notifications', androidOnly: true),
  _Entry('notifyPeopleConversations', 'notifications', AppIcons.chat, '/settings/notifications', androidOnly: true),
  _Entry('notifyAllConversations', 'notifications', AppIcons.chat, '/settings/notifications', androidOnly: true),
  // ── Виджеты (телефон и планшет) ──
  _Entry('widgetsSettingsTitle', 'setPanels', AppIcons.widgets, '/settings/widgets', mobileOnly: true, page: true),
  _Entry('widgetMailTitle', 'widgetsSettingsTitle', AppIcons.widgets, '/settings/widgets', mobileOnly: true),
  _Entry('widgetThemeTitle', 'widgetsSettingsTitle', AppIcons.palette, '/settings/widgets', mobileOnly: true),
  _Entry('widgetBgTitle', 'widgetsSettingsTitle', AppIcons.palette, '/settings/widgets', androidOnly: true),
  // ── Специальные возможности ──
  _Entry('highContrast', 'accessibility', AppIcons.contrast, '/settings/accessibility'),
  _Entry('accessibility', 'accessibility', AppIcons.accessibility_new, '/settings/accessibility', page: true),
  _Entry('gestureNav', 'accessibility', AppIcons.gesture, '/settings/accessibility', mobileOnly: true),
  _Entry('colorBlind', 'accessibility', AppIcons.palette, '/settings/accessibility'),
  _Entry('dyslexiaFont', 'accessibility', AppIcons.font_download, '/settings/accessibility'),
  _Entry('actionTimeTitle', 'accessibility', AppIcons.undo, '/settings/accessibility'),
  // ── Список и чтение ──
  _Entry('setList', 'setList', AppIcons.view_agenda, '/settings/mail', page: true),
  _Entry('apDensity', 'setList', AppIcons.density_medium, '/settings/mail'),
  _Entry('startScreen', 'setList', AppIcons.home, '/settings/mail'),
  _Entry('startupFolder', 'setList', AppIcons.start, '/settings/mail'),
  _Entry('feedSearch', 'setList', AppIcons.search, '/settings/mail', mobileOnly: true),
  _Entry('quickFilters', 'setList', AppIcons.filter_list, '/settings/mail'),
  _Entry('threading', 'setList', AppIcons.forum, '/settings/mail'),
  _Entry('previewLinesList', 'setList', AppIcons.notes, '/settings/mail'),
  _Entry('previewLinesPeek', 'setList', AppIcons.notes, '/settings/mail'),
  _Entry('feedFolderNames', 'setList', AppIcons.folder, '/settings/mail'),
  _Entry('orgIcons', 'setList', AppIcons.verified, '/settings/mail'),
  _Entry('readingPane', 'setList', AppIcons.vertical_split, '/settings/mail'),
  _Entry('swipeSettings', 'setList', AppIcons.swipe, '/settings/swipes', page: true),
  _Entry('swipeInTriage', 'swipeSettings', AppIcons.swipe, '/settings/swipes'),
  // Кнопки карточки письма по удержанию (12.12.2026).
  _Entry('peekButtons', 'setList', AppIcons.view_module, '/settings/peek-buttons', page: true),
  // ── Открытое письмо ──
  _Entry('mailOpenSettings', 'setList', AppIcons.mark_email_read, '/settings/mail/open', page: true),
  _Entry('quickReplyBar', 'mailOpenSettings', AppIcons.quickreply, '/settings/mail/open'),
  // Письма в отдельном окне: Android — здесь (2.7.18), компьютер — ниже.
  _Entry('composeWindowTitle', 'mailOpenSettings', AppIcons.open_in_new, '/settings/mail/open', androidOnly: true),
  // Кнопки под письмом и вопрос перед удалением (1.7.3).
  _Entry('mailBarOrder', 'mailOpenSettings', AppIcons.view_week, '/settings/mail/open'),
  _Entry('peekButtonsMailMore', 'mailOpenSettings', AppIcons.more_horiz, '/settings/peek-buttons', page: true),
  _Entry('confirmMailDelete', 'mailOpenSettings', AppIcons.delete, '/settings/mail/open'),
  _Entry('mailSwipePager', 'mailOpenSettings', AppIcons.swipe, '/settings/mail/open', mobileOnly: true),
  _Entry('threadUnderMail', 'mailOpenSettings', AppIcons.forum, '/settings/mail/open'),
  _Entry('wideMailFit', 'mailOpenSettings', AppIcons.open_in_new, '/settings/mail/open'),
  _Entry('warmPage', 'mailOpenSettings', AppIcons.wb_sunny, '/settings/mail/open'),
  _Entry('speedSection', 'mailOpenSettings', AppIcons.bolt, '/settings/mail/open'),
  _Entry('expSpareTitle', 'mailOpenSettings', AppIcons.bolt, '/settings/mail/open'),
  _Entry('expNativeTitle', 'mailOpenSettings', AppIcons.article, '/settings/mail/open'),
  _Entry('expInlineReqTitle', 'mailOpenSettings', AppIcons.image, '/settings/mail/open'),
  _Entry('mailDates', 'mailOpenSettings', AppIcons.date_range, '/settings/mail/open'),
  _Entry('translateSection', 'setList', AppIcons.translate, '/settings/mail/translate', page: true),
  // ── Написание и отправка ──
  _Entry('setCompose', 'setCompose', AppIcons.edit, '/settings/mail/compose', page: true),
  _Entry('autoSignature', 'setCompose', AppIcons.draw, '/settings/mail/compose'),
  _Entry('photoSendSize', 'setCompose', AppIcons.photo_size_select_large, '/settings/mail/compose'),
  _Entry('undoSendWindow', 'setCompose', AppIcons.undo, '/settings/mail/compose'),
  _Entry('confirmRecipients', 'setCompose', AppIcons.groups, '/settings/mail/compose'),
  _Entry('readReceiptAll', 'setCompose', AppIcons.done_all, '/settings/mail/compose'),
  _Entry('planOffersSetting', 'setCompose', AppIcons.event, '/settings/mail/compose'),
  _Entry('dictationCloudSetting', 'setCompose', AppIcons.mic, '/settings/mail/compose', mobileOnly: true),
  // Бывшие «Возможности» (1.6.1 — в «Почте» и «Календаре»).
  _Entry('expRecipTitle', 'setCompose', AppIcons.group, '/settings/mail/compose'),
  // «Люди в цитатах» (1.10.5 — из «Экспериментального» в «Почту»).
  _Entry('quotePeopleTitle', 'setCompose', AppIcons.groups, '/settings/mail/compose'),
  _Entry('expRulesTitle', 'setCompose', AppIcons.rule, '/settings/mail/compose'),
  _Entry('composeWindowTitle', 'setCompose', AppIcons.open_in_new, '/settings/mail/compose', desktopOnly: true),
  _Entry('templatesSignature', 'setCompose', AppIcons.article, '/settings/templates', page: true),
  // ── Вложения и загрузка ──
  _Entry('mailFilesSettings', 'setList', AppIcons.download, '/settings/mail/files', page: true),
  _Entry('fetchMode', 'mailFilesSettings', AppIcons.download, '/settings/mail/files'),
  _Entry('downloadAttachmentsWifiOnly', 'mailFilesSettings', AppIcons.wifi, '/settings/mail/files', near: 'fetchMode'),
  _Entry('docPreview', 'mailFilesSettings', AppIcons.description, '/settings/mail/files'),
  _Entry('searchAttachmentsText', 'mailFilesSettings', AppIcons.manage_search, '/settings/mail/files'),
  // ── VIP и правила ──
  _Entry('vipRulesTitle', 'setList', AppIcons.rule, '/vip-settings', page: true),
  _Entry('vipManage', 'vipRulesTitle', AppIcons.star, '/vip-settings', page: true),
  _Entry('senderRulesSection', 'vipRulesTitle', AppIcons.block, '/vip-settings'),
  _Entry('rulesSection', 'vipRulesTitle', AppIcons.rule, '/vip-settings'),
  // Категории и автоматизация скрыты (kRulesAndCategoriesEnabled).
  if (kRulesAndCategoriesEnabled) _Entry('categories', 'categories', AppIcons.label, '/settings/categories', page: true),
  if (kRulesAndCategoriesEnabled) _Entry('automation', 'automation', AppIcons.rule, '/settings/automation', page: true),
  // ── Панели и разделы ──
  _Entry('setPanels', 'setPanels', AppIcons.dashboard, '/settings/profile', page: true),
  _Entry('orderTitle', 'setPanels', AppIcons.swap_vert, '/settings/menu-order', page: true),
  _Entry('weatherLook', 'setPanels', AppIcons.wb_sunny, '/settings/profile', near: 'myDay'),
  _Entry('menuSideTitle', 'setPanels', AppIcons.menu, '/settings/profile', mobileOnly: true),
  _Entry('drawerSectionsTitle', 'setPanels', AppIcons.menu, '/settings/profile'),
  _Entry('barIsland', 'setPanels', AppIcons.rounded_corner, '/settings/profile', mobileOnly: true),
  _Entry('barSettingsTitle', 'setPanels', AppIcons.view_week, '/settings/profile', mobileOnly: true),
  _Entry('allowRotation', 'setPanels', AppIcons.screen_rotation, '/settings/profile', mobileOnly: true),
  _Entry('tasksTab', 'setPanels', AppIcons.check_box, '/settings/profile'),
  _Entry('myDay', 'setPanels', AppIcons.myDay, '/settings/profile'),
  _Entry('controlFilter', 'setPanels', AppIcons.task_alt, '/settings/profile'),
  _Entry('digestSetting', 'setPanels', AppIcons.notifications_active, '/settings/profile'),
  _Entry('fileHub', 'setPanels', AppIcons.folder, '/settings/profile'),
  _Entry('markSyncTitle', 'setPanels', AppIcons.sync, '/settings/profile', near: 'controlFilter'),
  _Entry('defaultView', 'calendar', AppIcons.view_module, '/settings/calendar'),
  _Entry('phoneMirrorCalendar', 'calendar', AppIcons.calendar_today, '/settings/calendar', mobileOnly: true),
  _Entry('weekStartsOn', 'calendar', AppIcons.today, '/settings/calendar'),
  _Entry('weekNumbers', 'calendar', AppIcons.format_list_numbered, '/settings/calendar'),
  _Entry('defaultReminder', 'calendar', AppIcons.notifications, '/settings/calendar'),
  _Entry('eventFallbackReminder', 'calendar', AppIcons.notifications_active, '/settings/calendar'),
  _Entry('eventAlarmClock', 'calendar', AppIcons.alarm, '/settings/calendar', androidOnly: true),
  _Entry('deviceCalendar', 'calendar', AppIcons.upload, '/settings/calendar'),
  _Entry('meetingPrepTitle', 'calendar', AppIcons.groups, '/settings/calendar'),
  _Entry('expHubTitle', 'calendar', AppIcons.calendar_today, '/settings/calendar'),
  _Entry('sortOrder', 'contacts', AppIcons.sort_by_alpha, '/settings/contacts'),
  _Entry('showPhotos', 'contacts', AppIcons.account_circle, '/settings/contacts'),
  _Entry('deviceAddressBook', 'contacts', AppIcons.import_contacts, '/settings/contacts'),
  _Entry('callViaSetting', 'contacts', AppIcons.phone, '/settings/contacts', androidOnly: true),
  _Entry('phoneMirrorContacts', 'contacts', AppIcons.contacts, '/settings/contacts', mobileOnly: true),
  _Entry('defaultView', 'toDo', AppIcons.filter_list, '/settings/tasks'),
  _Entry('defaultReminder', 'toDo', AppIcons.notification_add, '/settings/tasks'),
  _Entry('textPreview', 'notes', AppIcons.notes, '/settings/notes'),
  // ── Синхронизация ──
  _Entry('setSync', 'setSync', AppIcons.sync, '/settings/sync', page: true),
  _Entry('expEasSessionTitle', 'setSync', AppIcons.bolt, '/settings/sync'),
  // Режимы проверки почты всех ящиков — здесь (06.12.2026).
  _Entry('checkMail', 'setSync', AppIcons.sync, '/settings/sync'),
  _Entry('scheduleTitle', 'setSync', AppIcons.schedule, '/settings/delivery-schedule', page: true),
  _Entry('syncConflicts', 'setSync', AppIcons.sync_problem, '/settings/conflicts', page: true),
  _Entry('permissions', 'setSync', AppIcons.admin_panel_settings, '/settings/permissions', mobileOnly: true, page: true),
  _Entry('runInBackground', 'permissions', AppIcons.cloud_sync, '/settings/permissions', mobileOnly: true),
  _Entry('bgNotifHide', 'permissions', AppIcons.notifications_off, '/settings/permissions', mobileOnly: true),
  // ── Безопасность ──
  _Entry('connectionSecurity', 'security', AppIcons.verified_user, '/settings/security', page: true),
  _Entry('dlpTitle', 'security', AppIcons.shield, '/settings/dlp', page: true),
  _Entry('loadRemoteImages', 'mailProtection', AppIcons.image, '/settings/mail/safety'),
  _Entry('security', 'security', AppIcons.shield, '/settings/privacy', page: true),
  _Entry('pinLock', 'security', AppIcons.pin, '/settings/privacy'),
  // Названия в виджетах при PIN-коде (19.12.2026).
  _Entry('pinWidgetTitles', 'security', AppIcons.widgets, '/settings/privacy', mobileOnly: true, near: 'pinLock'),
  _Entry('mailProtection', 'security', AppIcons.phishing, '/settings/mail/safety', page: true),
  _Entry('antiPhishing', 'mailProtection', AppIcons.phishing, '/settings/mail/safety'),
  _Entry('spamLearn', 'mailProtection', AppIcons.report, '/settings/mail/safety'),
  _Entry('spamServerMarks', 'mailProtection', AppIcons.report, '/settings/mail/safety'),
  _Entry('trackerBlocker', 'mailProtection', AppIcons.visibility_off, '/settings/mail/safety'),
  _Entry('blockExternalImages', 'mailProtection', AppIcons.image_not_supported, '/settings/trackers'),
  // ── Данные и память ──
  _Entry('setData', 'setData', AppIcons.storage, '/settings/data', page: true),
  _Entry('resetApp', 'setData', AppIcons.delete_forever, '/settings/data'),
  // Архив Ogneliss (1.7.3).
  _Entry('ognaArchive', 'setData', AppIcons.inventory_2, '/settings/archive', page: true),
  _Entry('archiveAuto', 'ognaArchive', AppIcons.schedule, '/settings/archive'),
  _Entry('archiveCopySave', 'ognaArchive', AppIcons.cloud_upload, '/settings/archive'),
  _Entry('archiveAppSection', 'ognaArchive', AppIcons.settings_backup_restore, '/settings/archive'),
  _Entry('backupTitle', 'setData', AppIcons.settings_backup_restore, '/settings/backup', page: true),
  _Entry('storage', 'setData', AppIcons.storage, '/settings/storage', page: true),
  _Entry('clearCache', 'storage', AppIcons.delete_sweep, '/settings/storage'),
  _Entry('optimizeStorage', 'storage', AppIcons.compress, '/settings/storage'),
  // ── Помощь и диагностика ──
  _Entry('setHelp', 'setHelp', AppIcons.help, '/settings/help', page: true),
  _Entry('faqTitle', 'setHelp', AppIcons.help, '/settings/faq', page: true),
  _Entry('about', 'setHelp', AppIcons.info, '/settings/about', page: true),
  _Entry('logsTitle', 'setHelp', AppIcons.bug_report, '/settings/logs', page: true),
  _Entry('logDetailed', 'logsTitle', AppIcons.bug_report, '/settings/logs'),
  // Прежнее название экрана — в поиске; там ссылки на новые места.
  _Entry('forExperts', 'setHelp', AppIcons.tune, '/settings/advanced', page: true),
  // На пробе в «Экспериментальном» с 05.12.2026; с 06.12.2026 включены по
  // умолчанию и стоят в «Специальных возможностях → Движение».
  _Entry('motionSpeed', 'accessibility', AppIcons.animation, '/settings/accessibility'),
];

/// Прежние названия экранов: находятся по-старому.
const _before = <String, List<String>>{
  'manageMailboxes': ['accounts'],
  'boxReceive': ['accSectionSync'],
  'boxSender': ['accSending'],
  'setLook': ['appearanceTitle', 'textScreenTitle'],
  'setList': ['mailListSettings'],
  'setCompose': ['composeSignatures'],
  'setPanels': ['sectionModules'],
  'setSync': ['syncBgTitle', 'sync'],
  'scheduleTitle': ['checkScheduled'],
  'setData': ['sectionStorageData'],
  'setHelp': ['sectionHelp'],
};

List<_Entry> _here() {
  final android = defaultTargetPlatform == TargetPlatform.android;
  final mobile = android || defaultTargetPlatform == TargetPlatform.iOS;
  return [
    for (final e in _entries)
      if ((android || !e.androidOnly) && (mobile || !e.mobileOnly) && (!mobile || !e.desktopOnly)) e,
  ];
}

String _plain(String s) => s.toLowerCase().replaceAll('ё', 'е');

List<String> _words(String q) =>
    _plain(q).split(RegExp(r'[\s,.;:!?«»"()-]+')).where((w) => w.isNotEmpty).toList();

/// Каждое слово запроса — внутри названия настройки или её экрана либо
/// началом одного из слов [kSettingsKeywords].
bool _matches(_Entry e, List<String> words, AppLocalizations l10n) {
  final old = _before[e.key] ?? const <String>[];
  final name = [e.key, e.screenKey, ...old].map((k) => _plain(l10n.tr(k))).join(' ');
  final keys = _words([
    kSettingsKeywords['${e.key}|${e.screenKey}'] ?? kSettingsKeywords[e.key] ?? '',
    for (final k in old) kSettingsKeywords[k] ?? '',
    name,
  ].join(' '));
  return words.every((w) => name.contains(w) || keys.any((k) => k.startsWith(w)));
}

List<_Entry> _find(String query, AppLocalizations l10n) {
  final words = _words(query);
  if (words.isEmpty) return const [];
  final all = _here();
  var hits = [for (final e in all) if (_matches(e, words, l10n)) e];
  // Ничего — ещё раз без окончаний: «картинка» вместо «картинки».
  if (hits.isEmpty) {
    final stems = [for (final w in words) w.length > 4 ? w.substring(0, max(4, w.length - 2)) : w];
    hits = [for (final e in all) if (_matches(e, stems, l10n)) e];
  }
  // Сначала те, у кого слово в названии, потом найденные по смыслу.
  bool named(_Entry e) => words.every(_plain(l10n.tr(e.key)).contains);
  return [...hits.where(named), ...hits.where((e) => !named(e))];
}

/// Найденное по [query] — строками вместо списка разделов. [open] — открыть
/// страницу и показать на ней строку с одним из названий [spot].
List<Widget> settingsSearchResults(
  BuildContext context,
  WidgetRef ref,
  String query, {
  required void Function(String route, {List<String> spot}) open,
}) {
  final l10n = AppLocalizations.of(context);
  final accounts = ref.watch(accountsProvider);
  final labels = ref.watch(accountLabelsProvider);
  final replies = ref.watch(autoReplyStatusProvider);

  // Что выбрано у ящика: видно, не открывая его.
  String? value(_Entry e, AccountModel a) => switch (e.key) {
        'boxReceive' => AccountScreen.intervalLabel(a.syncInterval, l10n),
        'accNotify' => l10n.tr(AccountNotify.labelKey(ref.watch(notifyModeProvider(a.id)))),
        'autoReplies' => replies[a.id] == null ? null : l10n.tr(replies[a.id]!.on ? 'valueOn' : 'valueOff'),
        _ => null,
      };

  final words = _words(query);
  final rows = <Widget>[
    // Сам ящик — по имени или адресу.
    for (final a in accounts)
      if (words.isNotEmpty && words.every(_plain('${boxTitle(a, labels)} ${a.displayName} ${a.email}').contains))
        BoxItem(
          key: ValueKey('found_box_${a.id}'),
          account: a,
          onTap: () => open('/settings/account/${Uri.encodeComponent(a.id)}'),
        ),
    for (final e in _find(query, l10n))
      if (e.box)
        for (final a in accounts)
          if (e.fits(a))
            SettingsItem(
              key: ValueKey('found_${e.key}_${a.id}'),
              leading: AccountAvatar(account: a, radius: 14),
              title: l10n.tr(e.key),
              subtitle: accounts.length > 1 ? boxTitle(a, labels) : _path(e, l10n),
              subtitleOneLine: true,
              value: value(e, a),
              onTap: () => open(
                  e.route.replaceAll('{id}',
                      e.route.contains('?') ? Uri.encodeQueryComponent(a.id) : Uri.encodeComponent(a.id)),
                  spot: _spot(e, l10n)),
            )
          else
            const SizedBox.shrink()
      else
        SettingsItem(
          key: ValueKey('found_${e.key}_${e.screenKey}'),
          icon: e.icon,
          title: l10n.tr(e.key),
          subtitle: _path(e, l10n),
          subtitleOneLine: true,
          onTap: () => open(e.route, spot: _spot(e, l10n)),
        ),
  ].where((w) => w is! SizedBox).toList();

  if (rows.isEmpty) {
    return [
      EmptyState(icon: AppIcons.search_off, title: l10n.tr('noResults'), message: l10n.tr('setSearchHint')),
    ];
  }
  return [SettingsGroup(key: const ValueKey('settings_found'), children: rows)];
}

/// Названия строки на странице, по порядку; страница целиком — ничего.
List<String> _spot(_Entry e, AppLocalizations l10n) =>
    e.page ? const [] : [l10n.tr(e.key), if (e.near != null) l10n.tr(e.near!)];

/// «Раздел › Экран»; сам раздел — без пути.
String? _path(_Entry e, AppLocalizations l10n) {
  final section = l10n.tr(settingsSectionOf(e.route).titleKey), screen = l10n.tr(e.screenKey), title = l10n.tr(e.key);
  final parts = {section, screen}..remove(title);
  return parts.isEmpty ? null : parts.join(' › ');
}

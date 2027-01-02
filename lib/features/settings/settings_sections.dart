// lib/features/settings/settings_sections.dart
// Разделы настроек («Настройки «Малахит»», 02.01.2027,
// docs/plan/SETTINGS_MALACHITE.md): название, значок и адрес раздела, и в
// каком разделе лежит каждая страница. Один источник для списка, поиска и
// выделения строки в две колонки.

import 'package:flutter/widgets.dart' show IconData;

import '../../core/theme/app_icons.dart';

enum SettingsSection {
  mailboxes('mailboxesTitle', '/settings/accounts', AppIcons.manage_accounts),
  list('setList', '/settings/mail', AppIcons.view_agenda),
  compose('setCompose', '/settings/mail/compose', AppIcons.edit),
  notify('notifications', '/settings/notifications', AppIcons.notifications),
  sync('setSync', '/settings/sync', AppIcons.sync),
  look('setLook', '/settings/appearance', AppIcons.format_paint),
  panels('setPanels', '/settings/profile', AppIcons.dashboard),
  access('accessibility', '/settings/accessibility', AppIcons.accessibility_new),
  security('security', '/settings/privacy', AppIcons.shield),
  data('setData', '/settings/data', AppIcons.storage),
  help('setHelp', '/settings/help', AppIcons.help);

  const SettingsSection(this.titleKey, this.route, this.icon);

  /// Ключ перевода названия.
  final String titleKey;
  final String route;
  final IconData icon;
}

/// Страницы глубже раздела. Остальные — страницы ящика.
const _inside = <String, SettingsSection>{
  '/settings': SettingsSection.look,
  '/settings/general': SettingsSection.look,
  '/settings/mail/open': SettingsSection.list,
  '/settings/mail/files': SettingsSection.list,
  '/settings/mail/translate': SettingsSection.list,
  '/settings/swipes': SettingsSection.list,
  '/settings/peek-buttons': SettingsSection.list,
  '/vip-settings': SettingsSection.list,
  '/settings/categories': SettingsSection.list,
  '/settings/automation': SettingsSection.list,
  '/settings/templates': SettingsSection.compose,
  '/settings/notify-check': SettingsSection.notify,
  '/settings/delivery-schedule': SettingsSection.sync,
  '/settings/conflicts': SettingsSection.sync,
  '/settings/permissions': SettingsSection.sync,
  '/settings/calendar': SettingsSection.panels,
  '/settings/contacts': SettingsSection.panels,
  '/settings/tasks': SettingsSection.panels,
  '/settings/notes': SettingsSection.panels,
  '/settings/widgets': SettingsSection.panels,
  '/settings/menu-order': SettingsSection.panels,
  '/settings/mail/safety': SettingsSection.security,
  '/settings/trackers': SettingsSection.security,
  '/settings/security': SettingsSection.security,
  '/settings/dlp': SettingsSection.security,
  '/settings/archive': SettingsSection.data,
  '/settings/backup': SettingsSection.data,
  '/settings/storage': SettingsSection.data,
  '/settings/faq': SettingsSection.help,
  '/settings/about': SettingsSection.help,
  '/settings/logs': SettingsSection.help,
  '/settings/advanced': SettingsSection.help,
  '/settings/experimental': SettingsSection.help,
};

/// Раздел, в котором лежит страница [location].
SettingsSection settingsSectionOf(String location) {
  final path = Uri.parse(location).path;
  for (final s in SettingsSection.values) {
    if (s.route == path) return s;
  }
  return _inside[path] ?? SettingsSection.mailboxes;
}

/// Ящик, о котором страница [location]; null — страница не про один ящик.
String? settingsBoxOf(String location) {
  final uri = Uri.parse(location);
  final parts = uri.pathSegments;
  if (parts.length > 2 && parts[0] == 'settings' && parts[1] == 'account') return parts[2];
  return settingsSectionOf(location) == SettingsSection.mailboxes ? uri.queryParameters['accountId'] : null;
}

// lib/features/settings/screens/settings_screen.dart
// Главный экран настроек. С 05.12.2026 (разбор: «многим пользователям экран
// настроек кажется сложным и непонятным, что и где находится»; согласовано
// владельцем, docs/plan/SETTINGS_REVIEW_2026-12.md) — 5 групп вместо 8:
// почтовые ящики, основное, почта, приложение, справка; поиск — полем
// сверху. Каждая настройка — в одном месте; редкое и техническое — в «Для
// опытных» (advanced_settings_screen.dart).

import '../../../core/utils/text_safe.dart';
import '../../../widgets/common/readable_width.dart';
import '../../../core/theme/app_icons.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';
import '../../../widgets/common/hero_email_transition.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../l10n/app_localizations.dart';
import '../../mail/providers/mail_providers.dart';
import '../providers/settings_provider.dart';
import '../../../services/security/pin_lock_service.dart';
import '../../../services/mail/focus_mode_service.dart';
import '../widgets/settings_split.dart';
import '../../../services/background/foreground_sync_controller.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/settings_group.dart';
import '../settings_search.dart';
import '../../../core/theme/tokens.dart';
import '../widgets/managed_policy_section.dart';
import '../../../services/security/managed_config.dart';
import '../../../core/utils/clock_format.dart';
import '../../../widgets/common/ui_zoom.dart';


/// Телефон или планшет (Android, iPhone, iPad): у компьютера нет поворота
/// экрана и виджетов.
bool get _touch =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

class SettingsScreen extends ConsumerWidget {
  /// Список разделов слева в две колонки (компьютер, планшет —
  /// [SettingsSplitFrame]): строки без пояснений, выбранный раздел выделен,
  /// раздел открывается справа.
  final bool pane;

  /// Раздел, открытый справа ([currentSettingsSection]).
  final String selected;

  const SettingsScreen({super.key, this.pane = false, this.selected = '/settings'});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final accounts = ref.watch(accountsProvider);
    final settings = ref.watch(settingsProvider);
    final pinState = ref.watch(pinLockProvider);
    final mdmPin = ref.watch(managedPolicyProvider.select((p) => p.requireAppLock));
    final focusState = ref.watch(focusModeProvider);
    // Из списка раздел открывается с отметкой: в две колонки — справа
    // вместо открытого, без «Назад».
    void open(String location) => openSettingsSectionWith(
        GoRouter.of(context), Navigator.of(context, rootNavigator: true), location,
        split: pane);
    bool sel(String location) => pane && settingsSectionSelected(location, selected);

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(
        leading: IconButton(
            tooltip: l10n.tr('back'),
            icon: const Icon(AppIcons.arrow_back),
            onPressed: () => pane ? closeSettings(context) : Navigator.of(context).pop()),
        title: Text(l10n.settingsLabel),
      )),
      body: _list([
          // ── Поиск — полем сверху, а не значком в углу (05.12.2026, решение
          // владельца по разбору настроек: «многим пользователям экран кажется
          // сложным и непонятным, что и где находится»).
          _SearchField(
            label: l10n.tr('settingsSearchField'),
            onTap: () => showSearch(context: context, delegate: SettingsSearchDelegate(l10n, split: pane)),
          ),
          // ── Управляется организацией (MDM, 1.10.5) — только если задано.
          const ManagedPolicySection(),
          // ── Почтовые ящики: настройки ящика (подпись, адреса,
          // синхронизация папок, автоответ, правила, удаление) — на экране
          // ящика; добавить, основной, порядок и группы — «Управление ящиками».
          SettingsSectionTitle(l10n.tr('mailboxesTitle')),
          SettingsGroup(children: [
            for (final a in accounts)
              SettingsItem(
                leading: HeroEmailAvatar(
                  emailId: 'settings/${a.id}',
                  radius: 20,
                  color: Color(a.colorValue),
                  initial: a.displayName.isNotEmpty ? initialOf(a.displayName) : '?',
                  hero: false,
                  email: a.email,
                  photo: a.avatarUrl,
                ),
                title: a.displayName,
                subtitle: a.email,
                subtitleOneLine: true,
                selected: sel('/settings/account/${Uri.encodeComponent(a.id)}'),
                onTap: () => open('/settings/account/${Uri.encodeComponent(a.id)}'),
              ),
            // Сборка без Exchange (1.8.5): добавленные ящики Exchange скрыты.
            if (hiddenExchangeAccounts > 0)
              SettingsItem(
                icon: AppIcons.info,
                title: l10n.tr('exchangeHiddenTitle').replaceAll('{n}', '$hiddenExchangeAccounts'),
                subtitle: l10n.tr('exchangeHiddenDesc'),
                onTap: null,
              ),
            // Правила организации (MDM allowed_domains, план 08.11.2026 п. 1):
            // ящики чужих доменов скрыты, данные остаются.
            if (hiddenByPolicyAccounts.isNotEmpty)
              SettingsItem(
                icon: AppIcons.info,
                title: l10n.tr('policyHiddenTitle').replaceAll('{n}', '${hiddenByPolicyAccounts.length}'),
                subtitle: l10n.tr('policyHiddenDesc').replaceAll('{list}', hiddenByPolicyAccounts.join(', ')),
                onTap: null,
              ),
            // «Аккаунты» и «Группы аккаунтов» — одной строкой (группы —
            // строкой на экране ящиков).
            SettingsItem(
              key: const ValueKey('settings_manage_mailboxes'),
              icon: AppIcons.manage_accounts,
              title: l10n.tr('manageMailboxes'),
              subtitle: l10n.tr('manageMailboxesDesc'),
              selected: sel('/settings/accounts'),
              onTap: () => open('/settings/accounts'),
            ),
          ]),

          // ── Основное ──
          SettingsSectionTitle(l10n.tr('sectionGeneral')),
          SettingsGroup(children: [
            // «Оформление»: тема, цвета, скругление, плотность ленты. Шрифт,
            // размер и масштаб — в «Тексте и экране», виджеты — отдельно.
            SettingsItem(
              icon: AppIcons.format_paint,
              title: l10n.tr('appearanceTitle'),
              subtitle: l10n.tr('appearanceDescShort'),
              selected: sel('/settings/appearance'),
              onTap: () => open('/settings/appearance'),
            ),
            // «Текст и экран» (бывшие «Общие»): язык, шрифт, размер, масштаб,
            // поворот экрана, меню и нижняя панель.
            SettingsItem(
              key: const ValueKey('settings_text_screen'),
              icon: AppIcons.text_fields,
              title: l10n.tr('textScreenTitle'),
              // Поворот экрана — только у телефона (2.6.4).
              subtitle: l10n.tr(_touch ? 'textScreenDesc' : 'textScreenDescDesktop'),
              selected: sel('/settings/general'),
              onTap: () => open('/settings/general'),
            ),
            // Уведомления, тихие часы, режим фокуса, беседы Android — на
            // одном экране (беседы — из «Расширенных», 05.12.2026).
            SettingsItem(
              icon: AppIcons.notifications,
              title: l10n.tr('notifications'),
              subtitle: !settings.notificationsEnabled
                  ? l10n.tr('disabled')
                  : focusState.isEnabled
                      ? '${l10n.tr('focusMode')}: ${focusState.deliveryTimes.map((t) => ClockFormat.stored(t, l10n.localeCode)).join(', ')}'
                      : l10n.tr('notificationsDescShort'),
              selected: sel('/settings/notifications'),
              onTap: () => open('/settings/notifications'),
            ),
            // Виджеты (телефон и планшет): что показывать, тема и фон —
            // раньше в «Общих» и в «Оформлении».
            if (_touch)
              SettingsItem(
                key: const ValueKey('settings_widgets'),
                icon: AppIcons.widgets,
                title: l10n.tr('widgetsSettingsTitle'),
                subtitle: l10n.tr('widgetsSettingsDesc'),
                selected: sel('/settings/widgets'),
                onTap: () => open('/settings/widgets'),
              ),
            SettingsItem(
              icon: AppIcons.accessibility_new,
              title: l10n.tr('accessibility'),
              subtitle: l10n.tr('a11yDescShort'),
              selected: sel('/settings/accessibility'),
              onTap: () => open('/settings/accessibility'),
            ),
          ]),

          // ── Почта ──
          SettingsSectionTitle(l10n.tr('sectionMail')),
          SettingsGroup(children: [
            // «Лента и письма» — двумя экранами (05.12.2026): список писем и
            // открытое письмо. Свайпы — строкой в «Списке писем», перевод —
            // в «Открытом письме», шаблоны — в «Написании и подписях».
            SettingsItem(
              key: const ValueKey('settings_mail_list'),
              icon: AppIcons.view_agenda,
              title: l10n.tr('mailListSettings'),
              subtitle: l10n.tr('mailListSettingsDesc'),
              selected: sel('/settings/mail'),
              onTap: () => open('/settings/mail'),
            ),
            SettingsItem(
              key: const ValueKey('settings_mail_open'),
              icon: AppIcons.mark_email_read,
              title: l10n.tr('mailOpenSettings'),
              subtitle: l10n.tr('mailOpenSettingsDesc'),
              selected: sel('/settings/mail/open'),
              onTap: () => open('/settings/mail/open'),
            ),
            SettingsItem(
              icon: AppIcons.edit,
              title: l10n.tr('composeSignatures'),
              subtitle: l10n.tr('composeSignaturesDesc'),
              selected: sel('/settings/mail/compose'),
              onTap: () => open('/settings/mail/compose'),
            ),
            SettingsItem(
              icon: AppIcons.download,
              title: l10n.tr('mailFilesSettings'),
              subtitle: l10n.tr('mailFilesSettingsDesc'),
              selected: sel('/settings/mail/files'),
              onTap: () => open('/settings/mail/files'),
            ),
            // Правила на телефоне и VIP.
            SettingsItem(
              icon: AppIcons.rule,
              title: l10n.tr('vipRulesTitle'),
              subtitle: l10n.tr('vipRulesDesc'),
              selected: sel('/vip-settings'),
              onTap: () => open('/vip-settings'),
            ),
            if (kRulesAndCategoriesEnabled) ...[
              SettingsItem(
                icon: AppIcons.label,
                title: l10n.tr('categories'),
                subtitle: l10n.tr('categoriesDesc'),
                selected: sel('/settings/categories'),
                onTap: () => open('/settings/categories'),
              ),
              SettingsItem(
                icon: AppIcons.rule,
                title: l10n.tr('automation'),
                subtitle: l10n.tr('automationDesc'),
                selected: sel('/settings/automation'),
                onTap: () => open('/settings/automation'),
              ),
            ],
          ]),

          // ── Приложение ──
          SettingsSectionTitle(l10n.tr('sectionApp')),
          SettingsGroup(children: [
            // «Разделы»: что показывать (было в «Расширенных → Разделы
            // приложения») и настройки Календаря, Контактов, Задач, Заметок
            // (было четырьмя строками здесь).
            SettingsItem(
              key: const ValueKey('settings_sections'),
              icon: AppIcons.dashboard,
              title: l10n.tr('sectionModules'),
              // Раздел «Задачи» выключен — подсказка, где включить (2.7.7).
              subtitle: l10n.tr('sectionsSettingsDesc'),
              selected: sel('/settings/profile'),
              onTap: () => open('/settings/profile'),
            ),
            // Синхронизация, проверка почты в фоне, разрешения, конфликты —
            // одним экраном. Система замораживает приложение — подсказка
            // прямо в строке.
            SettingsItem(
              key: const ValueKey('settings_sync_bg'),
              icon: AppIcons.sync,
              title: l10n.tr('syncBgTitle'),
              subtitle: ForegroundSyncController.frozenRecently(ref.read(sharedPrefsProvider))
                  ? '⚠ ${l10n.tr('bgFrozenTitle')}'
                  : l10n.tr('syncBgDesc'),
              selected: sel('/settings/sync'),
              onTap: () => open('/settings/sync'),
            ),
            // PIN-код и «Защита писем» (фишинг и трекеры).
            SettingsItem(
              key: const ValueKey('settings_security'),
              icon: AppIcons.shield,
              title: l10n.tr('security'),
              subtitle: pinState.isPinSet || mdmPin
                  ? '${l10n.tr('pinLock')} · ${l10n.tr('enabled')}'
                  : l10n.tr('securitySettingsDesc'),
              selected: sel('/settings/privacy'),
              onTap: () => open('/settings/privacy'),
            ),
            // Архив, резервная копия, хранилище — одним экраном.
            SettingsItem(
              key: const ValueKey('settings_data'),
              icon: AppIcons.storage,
              title: l10n.tr('sectionStorageData'),
              subtitle: l10n.tr('dataPlaceDesc'),
              selected: sel('/settings/data'),
              onTap: () => open('/settings/data'),
            ),
          ]),

          // ── Справка ──
          SettingsSectionTitle(l10n.tr('sectionHelp')),
          SettingsGroup(children: [
            // Вопросы и ответы по разделам приложения и настройкам (1.7.1).
            SettingsItem(
              icon: AppIcons.help,
              title: l10n.tr('faqTitle'),
              subtitle: l10n.tr('faqDesc'),
              selected: sel('/settings/faq'),
              onTap: () => open('/settings/faq'),
            ),
            SettingsItem(
              icon: AppIcons.info,
              title: l10n.tr('about'),
              subtitle: '${AppConstants.appName} v${AppConstants.appVersion}',
              selected: sel('/settings/about'),
              onTap: () => open('/settings/about'),
            ),
            // «Для опытных» (бывшие «Расширенные настройки»): скорость
            // открытия писем, сертификаты, защита данных, журнал, сброс.
            SettingsItem(
              key: const ValueKey('settings_advanced'),
              icon: AppIcons.tune,
              title: l10n.tr('forExperts'),
              subtitle: l10n.tr('forExpertsDesc'),
              selected: sel('/settings/advanced'),
              onTap: () => open('/settings/advanced'),
            ),
            // Функции на пробе (1.10.3), по умолчанию выключены.
            SettingsItem(
              icon: AppIcons.science,
              title: l10n.tr('experimentalTitle'),
              subtitle: l10n.tr('experimentalDesc'),
              selected: sel('/settings/experimental'),
              onTap: () => open('/settings/experimental'),
            ),
          ]),
      ]),
    );
  }

  Widget _list(List<Widget> children) {
    const padding = EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl);
    if (pane) return SettingsNavList(child: _PaneList(padding: padding, children: children));
    // На широком экране форма настроек в одну колонку во всю ширину читается
    // плохо — ограничиваем (для форм комфортнее уже, чем для текста письма).
    return ReadableWidth(maxWidth: 720, child: ListView(padding: padding, children: children));
  }
}

/// Поле поиска по настройкам вверху списка: нажатие открывает поиск.
class _SearchField extends StatelessWidget {
  const _SearchField({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.xs, Space.xs, Space.xs, Space.s),
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        onTap: onTap,
        child: Material(
          color: theme.colorScheme.surfaceContainerHigh,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const ValueKey('settings_search_field'),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: UiZoom.tap(context)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
                child: Row(children: [
                  Icon(AppIcons.search, color: muted),
                  const SizedBox(width: Space.m),
                  Expanded(
                    child: Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(color: muted)),
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Список слева: место прокрутки общее для всех страниц настроек — выбор
/// раздела внизу списка не возвращает список к началу.
class _PaneList extends StatefulWidget {
  final EdgeInsets padding;
  final List<Widget> children;
  const _PaneList({required this.padding, required this.children});

  @override
  State<_PaneList> createState() => _PaneListState();
}

class _PaneListState extends State<_PaneList> {
  static double _offset = 0;
  late final ScrollController _c = ScrollController(initialScrollOffset: _offset);

  @override
  void initState() {
    super.initState();
    _c.addListener(() {
      if (_c.hasClients) _offset = _c.offset;
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      ListView(controller: _c, padding: widget.padding, children: widget.children);
}

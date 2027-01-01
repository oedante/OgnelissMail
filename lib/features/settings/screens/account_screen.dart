// lib/features/settings/screens/account_screen.dart
// Экран одного аккаунта (этап 4, Ф4 UI_REDESIGN.md): все настройки ящика в
// одном месте — тип, подпись, адреса отправки, синхронизация папок, правила,
// автоответ и категории Exchange, пароль календаря, удаление. Раньше они были
// разбросаны по общему меню настроек и меню ⋮ строки аккаунта и работали с
// «активным» ящиком, а не с тем, который хотели настроить.

import '../../../widgets/ui/action_sheet.dart';
import '../../../services/sync/sync_schedule.dart';
import '../../../services/notifications/account_notify_mode.dart';
import 'delivery_schedule_screen.dart' show scheduleDaysLabel;
import '../../../core/constants/app_constants.dart' show kRulesAndCategoriesEnabled;
import '../../../core/utils/text_safe.dart';
import 'dart:async';
import '../../../services/mail/oauth/cross_platform_oauth.dart' show crossPlatformOAuthProvider;
import '../../auth/providers/auth_provider.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import '../../../core/theme/app_icons.dart';
import 'dart:convert';
import 'dart:typed_data';
import '../../../core/logging/app_logger.dart';

import 'package:material_ui/material_ui.dart';
import '../../../core/platform/file_pick.dart' show FilePick, FileType;
import '../../../widgets/common/inline_notice.dart' show quietNotice, showInlineError, showInlineNotice;
import '../../mail/providers/account_look.dart';
import '../../../widgets/common/person_photo.dart' show photoImage, PhotoRing;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/security/certificate_pinning_service.dart';
import '../../../core/security/trusted_ca_store.dart';
import '../../../services/sync/sync_service.dart';
import '../../../widgets/common/sync_progress_indicator.dart' show syncStatusProvider;
import '../../../services/background/foreground_sync_controller.dart';
import '../../../widgets/common/eas_compat_switch.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/utils/app_date_format.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../services/mail/shared_access.dart';
import '../widgets/graph_status_item.dart';
import '../widgets/shared_graph_item.dart';
import '../../../services/mail/graph/graph_boxes.dart';
import '../widgets/online_archive_item.dart';
import '../widgets/special_folder_item.dart';
import '../widgets/server_filters_item.dart' show serverFilterItems;
import '../../../services/mail/special_folders.dart' show SpecialKind;
import '../../../services/mail/engine/mail_engine_service.dart';
import '../../../services/mail/signature_service.dart';
import '../../../services/mail/compose_style_service.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../../widgets/common/account_avatar.dart' show AccountAvatar;
import '../../../services/security/eas_policy_store.dart';
import '../../../services/security/device_security_service.dart';
import '../../../services/security/managed_config.dart' show ManagedPolicy;
import '../../../services/security/policy_compliance.dart' show DemandState, policyDemands;
import '../../../services/sync/imap_push_service.dart';
import '../../../data/models/account_model.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/accounts/account_labels.dart';
import '../widgets/account_label_dialog.dart';
import '../../compose/screens/image_edit_screen.dart' show ImageEditScreen;
import '../../../services/mail/dav/dav_pim_service.dart';
import '../../../services/contacts/google_people_photos.dart' show GooglePeoplePhotos;
import '../../../widgets/common/hero_email_transition.dart';
import '../../mail/providers/mail_providers.dart';
import '../../mail/widgets/account_auth_banner.dart' show reauthenticateFlow;
import '../providers/settings_provider.dart';
import 'accounts_settings_screen.dart';
import '../widgets/box_services.dart';
import '../widgets/dav_pim_item.dart';
import '../widgets/own_dav_items.dart';
import '../../../widgets/common/text_scale_cap.dart';
import '../../../widgets/ui/app_menu_button.dart' show AppMenuEntry, AppSelectField;
import '../../../widgets/ui/confirm_dialog.dart' show confirmDestructive;
import '../../contacts/person_names.dart' show personNamesProvider;
import 'package:flutter_riverpod/legacy.dart' show StateProvider;
import '../../../widgets/ui/settings_group.dart';
import '../widgets/smime_section.dart';
import '../../../widgets/ui/empty_state.dart';
import '../../mail/widgets/auto_reply_strip.dart' show activeAutoReplies;
import 'package:intl/intl.dart' show DateFormat;
import '../../../core/theme/app_theme.dart' show AppColors;
import '../../../services/mail/letter_fonts.dart';
import '../../../core/theme/ui_font_loader.dart' show UiFontLoader;
import '../widgets/own_font_pick.dart';
import '../../../widgets/common/ui_zoom.dart';
import '../../../widgets/ui/app_dialog.dart';

/// Пересинхронизация запущена — строка у пункта вместо всплывающего
/// уведомления (всплывающих сообщений в приложении нет).
final _resyncStartedProvider = StateProvider.family<bool, String>((ref, id) => false);

/// Режим уведомлений ящика (1.6.45) — из prefs, меняется в [_pickNotifyMode].
final _notifyModeProvider = StateProvider.family<AccountNotifyMode, String>(
    (ref, id) => AccountNotify.of(ref.read(sharedPrefsProvider), id));

/// Чего Google не дал ящику (2.6.8, случай пользователя 21.11.2026): на
/// странице входа Google галочки календаря и контактов можно не отметить —
/// календарь и фото собеседников молчали, а здесь было «подключены». Текст
/// для пункта «Календарь и контакты Google» или null — всё выдано.
@visibleForTesting
String? googleDenied(String accountId, SharedPreferences prefs, AppLocalizations l10n,
    {({bool calendar, bool contacts})? dav}) {
  final d = dav ?? DavPimService.accessDenied(accountId);
  final photos = prefs.getBool('${GooglePeoplePhotos.prefsKey}:$accountId:denied') ?? false;
  final what = [
    if (d.calendar) l10n.tr('googleAccessCalendar'),
    if (d.contacts) l10n.tr('googleAccessContacts'),
    if (photos) l10n.tr('googleAccessPhotos'),
  ];
  return what.isEmpty ? null : l10n.tr('googleServicesDenied').replaceAll('{what}', what.join(', '));
}

/// Экраны настроек ящика: главный и вложенные.
enum AccountPage { main, receiving, sending, advanced }

class AccountScreen extends ConsumerWidget {
  final String accountId;

  /// «Расширенные настройки» ящика (1.8.0, решение владельца 26.10.2026:
  /// «часть настроек аккаунта … вынести в разделы „Расширенные
  /// настройки“»): подключение, сервер и сертификаты, папки «Архив» и
  /// «Спам», общий ящик, синхронизация с телефоном, S/MIME, полная
  /// пересинхронизация. На основном экране — почта, синхронизация и вид.
  ///
  /// С 26.12.2026 и сам экран разделён: «Получение», «Отправка» и вид ящика.
  final AccountPage page;
  const AccountScreen({super.key, required this.accountId, this.page = AccountPage.main});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final account = ref.watch(accountsProvider).where((a) => a.id == accountId).firstOrNull;
    if (account == null) {
      // Аккаунт удалили (в том числе с этого экрана) — показывать нечего.
      return Scaffold(appBar: TextScaleCapBar(child: AppBar()), body: EmptyState(icon: AppIcons.mail, title: l10n.tr('noAccounts')));
    }
    final isPrimary = account.isPrimary;

    switch (page) {
      case AccountPage.receiving:
        return _receiving(context, ref, account, l10n, theme);
      // У архива Exchange отправки нет: писем из него не шлют, а «Автоответ»
      // менял бы автоответ основного ящика (адрес у них один).
      case AccountPage.sending when !account.isOnlineArchive:
        return _sending(context, ref, account, l10n, theme);
      case AccountPage.advanced:
        return _advanced(context, ref, account, l10n, theme);
      default:
    }
    final path = '/settings/account/${Uri.encodeComponent(account.id)}';
    final all = ref.watch(signaturesProvider);
    final signature =
        SignatureChoicesNotifier.resolve(all, ref.watch(signatureChoicesProvider), account.id, reply: false)?.name;

    return Scaffold(
      appBar: TextScaleCapBar(child: AppBar(title: BarTitle(account.displayName.isNotEmpty ? account.displayName : account.email))),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          // Несколько ящиков — переключение прямо здесь (16.11.2026).
          _AccountSwitcher(current: account),
          _Header(account: account, typeLabel: accountTypeLabel(account.type, l10n), isPrimary: isPrimary),
          const SizedBox(height: Space.l),

          // Получение и отправка — отдельными экранами (решение владельца
          // 26.12.2026): 16–19 строк подряд было трудно просмотреть. Подписи
          // показывают, что выбрано сейчас.
          SettingsGroup(children: [
            SettingsItem(
              key: const ValueKey('account_receiving'),
              icon: AppIcons.inbox,
              title: l10n.tr('accSectionSync'),
              subtitle: '${intervalLabel(account.syncInterval, l10n)} · ${_periodLabel(account.syncDays, l10n)}',
              onTap: () => context.push('$path/receiving'),
            ),
            if (!account.isOnlineArchive)
              SettingsItem(
                key: const ValueKey('account_sending'),
                icon: AppIcons.send,
                title: l10n.tr('accSending'),
                // Включённый автоответ важнее имени и подписи.
                subtitle: _autoReplyText(ref, account, l10n) ??
                    [
                      if (account.displayName.trim().isNotEmpty) account.displayName.trim(),
                      signature ?? l10n.tr('noSignature'),
                    ].join(' · '),
                onTap: () => context.push('$path/sending'),
              ),
          ]),

          // ── Вид ящика ──
          SettingsSectionTitle(l10n.tr('accSectionLook')),
          SettingsGroup(children: [
            // Название ящика (2.6.1): вместо логина в уведомлениях и под
            // заголовком почты.
            Builder(builder: (context) {
              final label = ref.watch(accountLabelsProvider)[account.id];
              return SettingsItem(
                key: const Key('account_label_item'),
                icon: AppIcons.label,
                title: l10n.tr('accountLabel'),
                subtitle: label ?? l10n.tr('accountLabelEmpty'),
                onTap: () => showAccountLabelDialog(context, ref, account),
              );
            }),
            SettingsItem(
              icon: AppIcons.palette,
              title: l10n.tr('accountColor'),
              trailing: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(color: Color(account.colorValue), shape: BoxShape.circle),
              ),
              onTap: () => _pickColor(context, ref, account),
            ),
            SettingsItem(
              icon: AppIcons.account_circle,
              title: l10n.tr('accountPhoto'),
              subtitle: l10n.tr(ref.watch(manualPhotosProvider).contains(account.id)
                  ? 'accountPhotoManual'
                  : (account.avatarUrl != null ? 'accountPhotoAuto' : 'accountPhotoNone')),
              trailing: PhotoRing(
                child: CircleAvatar(
                  radius: 14,
                  backgroundColor: Color(account.colorValue),
                  foregroundImage: photoImage(account.avatarUrl),
                  child: Text(initialOf(account.displayName.isNotEmpty ? account.displayName : account.email),
                      style: TextStyle(fontSize: 12, color: onAccountColor(Color(account.colorValue)))),
                ),
              ),
              onTap: () => _pickPhoto(context, ref, account),
            ),
            if (!isPrimary && !account.isOnlineArchive)
              SettingsItem(
                icon: AppIcons.star,
                title: l10n.tr('makePrimary'),
                trailing: const SizedBox.shrink(),
                onTap: () async {
                  await ref.read(accountsProvider.notifier).setPrimary(account.id);
                },
              ),
          ]),

          const SizedBox(height: Space.l),
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.tune,
              title: l10n.tr('advancedSettings'),
              subtitle: l10n.tr('accAdvancedDesc'),
              onTap: () => context.push('$path/advanced'),
            ),
          ]),
          const SizedBox(height: Space.l),

          // Ящик организации закреплён (MDM account_locked, 2.2.0) — не
          // удалить: вместо кнопки — пояснение.
          if (ManagedPolicy.current.lockedAccount(account.email))
            SettingsGroup(children: [
              SettingsItem(
                icon: AppIcons.lock,
                title: l10n.tr('mdmAccountLocked'),
                subtitle: l10n.tr('mdmAccountLockedDesc'),
                onTap: null,
              ),
            ])
          else
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.delete,
              title: l10n.tr('deleteAccount'),
              color: theme.colorScheme.error,
              onTap: () async {
                final ok = await confirmDeleteAccount(context, account.email);
                if (ok != true || !context.mounted) return;
                // Сразу назад: ящик исчезает из списка мгновенно, данные
                // стираются следом (раньше экран ждал сети и базы, и казалось,
                // что первое нажатие не сработало).
                final notifier = ref.read(accountsProvider.notifier);
                if (Navigator.of(context).canPop()) Navigator.of(context).pop();
                unawaited(notifier.removeAccount(account.id));
              },
            ),
          ]),
        ],
      ),
    );
  }

  /// Шапка вложенного экрана: раздел и чей ящик.
  static PreferredSizeWidget _subBar(AccountModel account, String title, ThemeData theme) => TextScaleCapBar(
          child: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          BarTitle(title),
          Text(account.email,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
        ]),
      ));

  /// «Автоответ включён до 12 янв.» — или null, когда он не работает.
  static String? _autoReplyText(WidgetRef ref, AccountModel account, AppLocalizations l10n) {
    final on = activeAutoReplies(ref).where((r) => r.$1.id == account.id).firstOrNull?.$2;
    if (on == null) return null;
    final until = on.until;
    return until == null
        ? l10n.tr('oofStripOn')
        : '${l10n.tr('oofStripOn')} · ${l10n.tr('oofStripUntil').replaceAll('{date}', DateFormat('d MMM', l10n.localeCode).format(until))}';
  }

  /// «Получение»: как часто проверять, что загружать, куда складывать.
  Widget _receiving(BuildContext context, WidgetRef ref, AccountModel account, AppLocalizations l10n, ThemeData theme) {
    final q = '?accountId=${Uri.encodeQueryComponent(account.id)}';
    final dav = DavPimService.providerOf(account);
    final filters = [
            if (kRulesAndCategoriesEnabled)
            SettingsItem(
              icon: AppIcons.rule,
              title: l10n.tr('rules'),
              onTap: () => context.push('/settings/rules$q'),
            ),
            // Фильтры на сервере — у каждого ящика свои (1.7.3): Sieve у
            // IMAP, правила Exchange через EWS, у служб без фильтров по
            // протоколу — где их настроить.
            ...serverFilterItems(context, ref, account),
    ];
    return Scaffold(
      appBar: _subBar(account, l10n.tr('accSectionSync'), theme),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.schedule,
              title: l10n.tr('checkMail'),
              subtitle: account.syncInterval == SyncInterval.scheduled
                  ? '${intervalLabel(account.syncInterval, l10n)} · ${scheduleSummary(l10n)}'
                  : intervalLabel(account.syncInterval, l10n),
              onTap: () => pickInterval(context, account),
            ),
            // Уведомления этого ящика (1.6.45): все, без звука, только VIP.
            Builder(builder: (context) {
              final mode = ref.watch(_notifyModeProvider(account.id));
              return SettingsItem(
                icon: AppIcons.notifications,
                title: l10n.tr('accNotify'),
                subtitle: l10n.tr(AccountNotify.labelKey(mode)),
                onTap: () => _pickNotifyMode(context, ref, account, mode),
              );
            }),
            SettingsSwitchItem(
              icon: AppIcons.wifi,
              title: l10n.tr('wifiOnlyAcc'),
              subtitle: l10n.tr('wifiOnlyAccDesc'),
              value: account.syncOnlyWifi,
              onChanged: (v) => ref
                  .read(accountsProvider.notifier)
                  .updateAccount(account.copyWith(syncOnlyWifi: v)),
            ),
          ]),
          const SizedBox(height: Space.l),
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.date_range,
              title: l10n.tr('syncPeriod'),
              subtitle: _periodLabel(account.syncDays, l10n),
              onTap: () => _pickPeriod(context, ref, account),
            ),
            SettingsItem(
              icon: AppIcons.folder_copy,
              title: l10n.tr('folderSync'),
              onTap: () => context.push('/settings/folder-sync$q'),
            ),
            // Пароль приложения для календаря и контактов — только у ящиков,
            // которым он нужен (1.7.2+110; раньше — у всех, с текстом про
            // Яндекс).
            if (dav != null && dav != 'google') DavPimItem(account: account),
          ]),
          if (!account.isOnlineArchive || filters.isNotEmpty) ...[
            const SizedBox(height: Space.l),
            SettingsGroup(children: [
            // Куда «В архив» и «В спам» (1.7.2+106): Exchange не помечает эти
            // папки — узнаём по названию, можно выбрать вручную.
            if (!account.isOnlineArchive) ...[
              SpecialFolderItem(account: account, kind: SpecialKind.archive),
              SpecialFolderItem(account: account, kind: SpecialKind.junk),
            ],
              ...filters,
            ]),
          ],
        ],
      ),
    );
  }

  /// «Отправка»: от кого, с какой подписью и шрифтом, автоответ.
  Widget _sending(BuildContext context, WidgetRef ref, AccountModel account, AppLocalizations l10n, ThemeData theme) {
    final q = '?accountId=${Uri.encodeQueryComponent(account.id)}';
    return Scaffold(
      appBar: _subBar(account, l10n.tr('accSending'), theme),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          SettingsGroup(children: [
            // Имя отправителя: в поле «От» и в подписи ({name}). У Gmail и
            // Яндекса адресной книги организации нет — имя задаётся здесь.
            // Заданное вручную синхронизация не перезаписывает (она меняет
            // имя, только пока оно совпадает с логином).
            SettingsItem(
              icon: AppIcons.badge,
              title: l10n.tr('senderName'),
              subtitle: account.displayName.trim().isNotEmpty &&
                      account.displayName.trim().toLowerCase() != account.email.toLowerCase()
                  ? account.displayName
                  : l10n.tr('senderNameEmpty'),
              onTap: () => _editSenderName(context, ref, account),
            ),
            // «Отвечать от имени» (1.6.27): адреса отправки — общий ящик
            // отдела, диспетчерская, ящик руководителя у секретаря.
            SettingsItem(
              icon: AppIcons.alternate_email,
              title: l10n.tr('aliases'),
              subtitle: l10n.tr('aliasesSub'),
              onTap: () => manageAliases(context, ref, account),
            ),
          ]),
          const SizedBox(height: Space.l),
          SettingsGroup(children: [
            Builder(builder: (context) {
              // Какие подписи вставляются: для новых писем и для ответов.
              final all = ref.watch(signaturesProvider);
              final ch = ref.watch(signatureChoicesProvider);
              String name(bool reply) =>
                  SignatureChoicesNotifier.resolve(all, ch, account.id, reply: reply)?.name ??
                  l10n.tr('noSignature');
              return SettingsItem(
                icon: AppIcons.draw,
                title: l10n.tr('signatures'),
                // Одна подпись на всё — один раз; разные — где какая.
                subtitle: name(false) == name(true)
                    ? name(false)
                    : l10n.tr('sigInReplies').replaceAll('{a}', name(false)).replaceAll('{b}', name(true)),
                onTap: () => context.push('/settings/signatures$q'),
              );
            }),
            Builder(builder: (context) {
              final style = ComposeStylesNotifier.styleFor(ref.watch(composeStylesProvider), account.id);
              return SettingsItem(
                icon: AppIcons.text_fields,
                title: l10n.tr('composeStyle'),
                subtitle: style.label,
                onTap: () => _pickComposeStyle(context, ref, account.id),
              );
            }),
          ]),
          const SizedBox(height: Space.l),
          SettingsGroup(children: [
            // Автоответ — у всех ящиков: Exchange — на сервере, остальные —
            // телефоном и ссылкой на настройки сайта.
            SettingsItem(
              icon: AppIcons.beach_access,
              title: l10n.tr('autoReply'),
              subtitle: _autoReplyText(ref, account, l10n),
              onTap: () => context.push('/settings/auto-reply$q'),
            ),
          ]),
        ],
      ),
    );
  }

  /// «Расширенные настройки» ящика: подключение, папки, общий ящик,
  /// синхронизация с телефоном, защита и S/MIME, полная пересинхронизация.
  Widget _advanced(BuildContext context, WidgetRef ref, AccountModel account, AppLocalizations l10n, ThemeData theme) {
    final policy = account.usesEas
        ? EasPolicyStore(ref.watch(sharedPrefsProvider)).effective([account.id])
        : null;
    return Scaffold(
      appBar: _subBar(account, l10n.tr('advancedSettings'), theme),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.m, Space.s, Space.m, Space.xl),
        children: [
          // ── Подключение ──
          SettingsSectionTitle(l10n.tr('accSectionConnection')),
          SettingsGroup(children: [
            SettingsItem(
              icon: AppIcons.dns,
              title: l10n.tr('server'),
              subtitle: _serverText(account, l10n),
              // Сервер и вход ящика организации меняет только она (MDM).
              onTap: account.usesOAuthTokens || ManagedPolicy.current.lockedAccount(account.email)
                  ? null
                  : () => _editServer(context, ref, account),
            ),
            SettingsItem(
              icon: AppIcons.key,
              title: l10n.tr('signInAgain'),
              subtitle: account.usesOAuthTokens ? null : l10n.tr('signInAgainDesc'),
              onTap: () => reauthenticateFlow(context, ref, account),
            ),
            SettingsItem(
              icon: AppIcons.checklist,
              title: l10n.tr('svcTitle'),
              subtitle: l10n.tr('svcSub'),
              onTap: () => unawaited(showBoxServices(context, account)),
            ),
            // Gmail (2.6.7): почта — по паролю приложения; календарь, контакты
            // и фото собеседников — через вход Google, здесь (или сразу при
            // входе). Подключено — повторный вход обновляет разрешения.
            if (_isGmail(account) && !kIsWeb && ref.read(crossPlatformOAuthProvider).available('google'))
              SettingsItem(
                icon: AppIcons.calendar_month,
                title: l10n.tr('gmailConnectGoogleServices'),
                subtitle: account.type == AccountType.google
                    ? (googleDenied(account.id, ref.read(sharedPrefsProvider), l10n) ??
                        l10n.tr('googleServicesConnected'))
                    : l10n.tr('gmailConnectGoogleServicesHint'),
                onTap: () => _connectGoogle(context, ref, account),
              ),
            // Exchange Online: дала ли организация согласие на Microsoft Graph
            // (1.8.10, вместо EWS, который Microsoft отключает).
            // У общего ящика — свой: разрешение даётся основному ящику (B5).
            if (GraphBoxes.eligible(account))
              SharedGraphItem(account: account)
            else if (account.isExchangeOnlineOAuth && !account.isOnlineArchive)
              GraphStatusItem(account: account),
            // Совместимость со шлюзом — рядом с остальными данными подключения
            // (раньше только в списке ящиков и на экране входа).
            if (account.isMsExchange || account.usesEas || account.usesEws)
              EasCompatSwitch(
                accountId: account.id,
                contentPadding: const EdgeInsets.symmetric(horizontal: Space.l),
                onChanged: () {
                  ref.read(mailEngineServiceProvider).disconnect(account.id);
                  quietNotice(l10n.tr('easCompatUaReconnect'));
                },
              ),
            // ЦС Минцифры — только для серверов этого ящика. На других
            // языках интерфейса — только если уже включено (чтобы можно было
            // выключить): пункт о российских сертификатах пугал пользователей
            // из других стран (1.7.3, решение владельца 25.10.2026).
            if (TrustedCaStore.instance case final store?
                // Организация запретила доверять самому (MDM) — пункта нет.
                when store.userTrustAllowed &&
                    (l10n.isRussian || store.bundledEnabled || store.mincifryForAccount(account.id)))
              StatefulBuilder(
                builder: (ctx, setLocal) => SwitchListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Space.l),
                  secondary: Icon(AppIcons.verified_user, color: theme.colorScheme.primary),
                  title: Text(l10n.tr('caMincifry')),
                  subtitle: Text(store.bundledEnabled
                      ? l10n.tr('caMincifryOnForAll')
                      : l10n.tr('caMincifryAccountDesc')),
                  value: store.bundledEnabled || store.mincifryForAccount(account.id),
                  onChanged: store.bundledEnabled
                      ? null
                      : (v) async {
                          await store.setMincifryForAccount(account.id, v);
                          if (!ctx.mounted) return;
                          setLocal(() {});
                          // Подключение с новым доверием — сразу проверка почты.
                          if (v) unawaited(ref.read(syncServiceProvider).syncAccount(account));
                        },
                ),
              ),
          ]),

          // ── Календарь и контакты: вместе с почтой или свой сервер (A5) ──
          if (OwnDavItems.available(account)) ...[
            SettingsSectionTitle(l10n.tr('davPim')),
            OwnDavItems(account: account),
          ],

          // ── Ящик ──
          SettingsSectionTitle(l10n.tr('accSectionAccount')),
          SettingsGroup(children: [
            SettingsItem(
              icon: account.isWork ? AppIcons.work : AppIcons.person,
              title: l10n.tr('accountKind'),
              subtitle: l10n.tr(account.accountKind == null
                  ? 'accountKindAuto'
                  : account.isWork ? 'accountKindWork' : 'accountKindPersonal'),
              onTap: () => pickAccountKind(context, ref, account),
            ),
            // Общий или делегированный ящик целиком (папки, письма): раньше
            // экран был, но открыть его было неоткуда.
            if (account.isMsExchange && !account.isSharedMailbox && !account.isOnlineArchive) ...[
              SettingsItem(
                icon: AppIcons.supervisor_account,
                title: l10n.tr('addSharedMailbox'),
                subtitle: l10n.tr('sharedMailboxSub'),
                onTap: () => context.push(Uri(path: '/settings/shared-mailbox', queryParameters: {'parent': account.id}).toString()),
              ),
              // Архив Exchange отдельным ящиком (1.6.49).
              OnlineArchiveItem(account: account),
            ],
            // Общий ящик без доступа к почте — только календарь (1.6.49).
            if (account.isSharedMailbox &&
                !account.isOnlineArchive &&
                SharedAccess.calendarOnly(ref.read(sharedPrefsProvider), account.id))
              SettingsItem(
                icon: AppIcons.event,
                title: l10n.tr('sharedCalendarOnlyTitle'),
                subtitle: l10n.tr('sharedCalendarOnlySub'),
                onTap: null,
              ),
            if (account.isMsExchange && kRulesAndCategoriesEnabled)
              // Список своих категорий скрыт вместе с «Категориями»
              // (kRulesAndCategoriesEnabled); категории в письме остаются.
              SettingsItem(
                icon: AppIcons.label,
                title: l10n.tr('outlookCategories'),
                onTap: () => context.push('/settings/categories'),
              ),
          ]),

          // Контакты и календарь ящика в телефоне — по умолчанию, без
          // переключателей здесь (2.7.0, замечание владельца 22.11.2026);
          // общий выключатель — «Настройки → Контакты» и «→ Календарь».

          // ── Безопасность ──
          SettingsSectionTitle(l10n.tr('accSectionSecurity')),
          SettingsGroup(children: [
            if (policy != null)
              SettingsItem(
                icon: AppIcons.policy,
                title: l10n.tr('orgPolicy'),
                subtitle: _policyText(policy, l10n, ref.watch(deviceSecurityStatusProvider).value),
                onTap: null,
              ),
            _ServerCertItem(account: account),
            SettingsItem(
              icon: AppIcons.verified_user,
              title: l10n.tr('connectionSecurity'),
              onTap: () => context.push('/settings/security'),
            ),
          ]),

          // ── Подпись и шифрование писем (S/MIME) ──
          SmimeSection(account: account),

          // ── Данные ──
          SettingsSectionTitle(l10n.tr('accSectionData')),
          SettingsGroup(children: [
            // Полная пересинхронизация — красная и с подтверждением: она
            // удаляет данные ящика на устройстве (09.10.2026).
            SettingsItem(
              icon: AppIcons.sync,
              color: theme.colorScheme.error,
              title: l10n.tr('fullResync'),
              // Ошибка последней синхронизации — здесь, у ящика: раньше её
              // было видно только в журнале.
              subtitle: '${ref.watch(_resyncStartedProvider(account.id)) ? '${l10n.tr('resyncStarted')}\n' : ''}'
                  '${l10n.tr('lastSynced')}: ${_lastSync(context, ref.watch(lastSyncAtProvider(account.id)).value, l10n)}'
                  '${(() {
                    ref.watch(syncStatusProvider); // обновлять после синхронизации
                    final err = ref.read(syncServiceProvider).accountError(account.id);
                    return err == null ? '' : '\n⚠ $err';
                  })()}',
              onTap: () async {
                final ok = await confirmDestructive(context,
                    title: l10n.tr('fullResyncConfirmTitle'),
                    message: l10n.tr('fullResyncConfirmBody').replaceAll('{email}', account.email),
                    action: l10n.tr('fullResyncConfirmAction'));
                if (!ok || !context.mounted) return;
                // Контейнер — до ожидания: пересинхронизация меняет список
                // ящиков, экран за это время перестраивается, и ref после
                // await бросал «Using ref when a widget is unmounted»
                // (журнал 11.10.2026, 17:17).
                final container = ProviderScope.containerOf(context, listen: false);
                await container.read(accountsProvider.notifier).fullResync(account.id);
                container.invalidate(personNamesProvider);
                container.read(_resyncStartedProvider(account.id).notifier).state = true;
              },
            ),
          ]),
        ],
      ),
    );
  }

  /// Название режима «Проверки почты».
  static String intervalLabel(SyncInterval i, AppLocalizations l10n) => switch (i) {
        SyncInterval.push => l10n.tr('checkInstant'),
        SyncInterval.minutes5 => l10n.tr('checkEvery').replaceAll('{n}', '5'),
        SyncInterval.minutes15 => l10n.tr('checkEvery').replaceAll('{n}', '15'),
        SyncInterval.minutes30 => l10n.tr('checkEvery').replaceAll('{n}', '30'),
        SyncInterval.hour1 => l10n.tr('checkHourly'),
        SyncInterval.manual => l10n.tr('checkManual'),
        SyncInterval.scheduled => l10n.tr('checkScheduled'),
      };

  /// Пояснение к «По расписанию»: «Мгновенно 7:00–19:00 пн–пт, иначе раз в 15 мин».
  static String scheduleSummary(AppLocalizations l10n) => l10n
      .tr('checkScheduledDesc')
      .replaceAll('{window}', SyncSchedule.windowLabel(l10n.localeCode))
      .replaceAll('{days}', scheduleDaysLabel(SyncSchedule.days, l10n))
      .replaceAll('{n}', '${SyncSchedule.offMinutes}');

  Future<void> _pickNotifyMode(
      BuildContext context, WidgetRef ref, AccountModel account, AccountNotifyMode current) async {
    final l10n = AppLocalizations.of(context);
    // Контейнер — до ожиданий: после выбора экран мог перестроиться, и ref
    // строки уже нельзя использовать (журнал 02.11.2026: «Using ref when a
    // widget is unmounted»).
    final container = ProviderScope.containerOf(context, listen: false);
    // Карточкой (1.8.8), как меню «⋮»; текущий — с галочкой.
    final picked = await showChoiceSheet<AccountNotifyMode>(
      context,
      title: l10n.tr('accNotify'),
      headerTrailing: HelpButton(text: l10n.tr('accNotifyHint'), title: l10n.tr('accNotify')),
      selected: current,
      entries: [
        for (final m in AccountNotifyMode.values)
          AppMenuEntry(
            value: m,
            label: l10n.tr(AccountNotify.labelKey(m)),
            subtitle: l10n.tr('${AccountNotify.labelKey(m)}Desc'),
          ),
      ],
    );
    if (picked == null || picked == current) return;
    await AccountNotify.set(container.read(sharedPrefsProvider), account.id, picked);
    container.read(_notifyModeProvider(account.id).notifier).state = picked;
  }

  /// Выбор «Проверки почты» ящика — и здесь, и в «Синхронизации и фоне»
  /// (06.12.2026: общего выключателя больше нет, режимы — у ящиков).
  static Future<void> pickInterval(BuildContext context, AccountModel account) async {
    final l10n = AppLocalizations.of(context);
    // Контейнер — до первого ожидания (меню): экран могли закрыть или
    // перестроить, пока меню было открыто (журнал 02.11.2026).
    final container = ProviderScope.containerOf(context, listen: false);
    // Карточкой (1.8.8), как меню «⋮»; текущий — с галочкой. Последний
    // пункт — настройка расписания (значение null в меню — не выбор).
    const setup = -1;
    const options = [
      SyncInterval.push,
      SyncInterval.scheduled,
      SyncInterval.minutes15,
      SyncInterval.minutes30,
      SyncInterval.hour1,
      SyncInterval.manual,
    ];
    final v = await showChoiceSheet<int>(
      context,
      title: l10n.tr('checkMail'),
      headerTrailing: HelpButton(text: l10n.tr('checkMailHint'), title: l10n.tr('checkMail')),
      selected: account.syncInterval.index,
      entries: [
        for (final i in options)
          AppMenuEntry(
            value: i.index,
            label: intervalLabel(i, l10n),
            // «По расписанию» — с текущим окном; настройка — в своём экране.
            subtitle: i == SyncInterval.scheduled ? scheduleSummary(l10n) : null,
          ),
        const AppMenuEntry.divider(),
        AppMenuEntry(value: setup, label: l10n.tr('scheduleSetup'), icon: AppIcons.schedule),
      ],
    );
    if (v == setup) {
      if (context.mounted) unawaited(context.push('/settings/delivery-schedule'));
      return;
    }
    final picked = v == null ? null : SyncInterval.values[v];
    if (picked == null || picked == account.syncInterval) return;
    final updated = account.copyWith(syncInterval: picked);
    await container.read(accountsProvider.notifier).updateAccount(updated);
    // Push включаем и выключаем сразу, не дожидаясь перезапуска.
    final push = container.read(imapPushServiceProvider);
    if (SyncSchedule.pushNow(updated)) {
      await push.start();
    } else {
      await push.stopForAccount(account.id);
    }
    // Фоновый сервис нужен только ящикам с мгновенной доставкой.
    final st = container.read(settingsProvider);
    final ctl = container.read(foregroundSyncControllerProvider);
    if (keepAliveNeeded(
        keepAliveSetting: st.backgroundKeepAlive,
        globalInterval: st.syncIntervalMinutes,
        accounts: container.read(accountsProvider))) {
      await ctl.start();
    } else {
      await ctl.stop();
    }
  }

  static String _serverText(AccountModel a, AppLocalizations l10n) {
    if (a.isOAuth) {
      return l10n.tr('serverViaProvider').replaceAll('{name}', accountTypeLabel(a.type, l10n));
    }
    if (a.isExchangeOnlineOAuth) {
      return l10n.tr('serverViaProvider').replaceAll('{name}', 'Microsoft 365');
    }
    if (a.isMsExchange || a.usesEas || a.usesEws) {
      return a.exchangeServer ?? a.ewsUrl ?? '—';
    }
    final imap = '${a.imapServer ?? '—'}${a.imapPort != null ? ':${a.imapPort}' : ''}';
    final smtp = '${a.smtpServer ?? '—'}${a.smtpPort != null ? ':${a.smtpPort}' : ''}';
    return 'IMAP $imap · SMTP $smtp';
  }

  /// Адрес сервера Exchange или серверы, порты и шифрование IMAP/SMTP.
  /// Пароль и логин меняются пунктом «Войти снова». 15.11.2026: подписи
  /// полей налезали на заголовки «Входящая почта» и «Исходящая почта», а
  /// шифрование изменить было нельзя.
  /// Ящик Gmail или Google Workspace (серверы Gmail).
  static bool _isGmail(AccountModel a) =>
      a.type == AccountType.google || (a.isImap && (a.imapServer ?? '').trim().toLowerCase() == 'imap.gmail.com');

  /// Календарь и контакты Google для ящика Gmail — вход Google (2.6.7).
  Future<void> _connectGoogle(BuildContext context, WidgetRef ref, AccountModel a) async {
    final l10n = AppLocalizations.of(context);
    final err = await ref.read(authProvider.notifier).connectGoogleServices(a);
    if (err == null) {
      showInlineNotice(l10n.tr('googleServicesConnected'));
    } else if (err.startsWith('mismatch:')) {
      showInlineError(l10n.tr('reauthMismatch').replaceAll('{email}', err.substring(9)));
    } else if (err != AuthNotifier.reauthCancelled) {
      showInlineError(err);
    }
  }

  Future<void> _editServer(BuildContext context, WidgetRef ref, AccountModel a) async {
    final l10n = AppLocalizations.of(context);
    final exchange = a.isMsExchange || a.usesEas || a.usesEws;
    final host = TextEditingController(text: exchange ? (a.exchangeServer ?? '') : (a.imapServer ?? ''));
    final port = TextEditingController(text: a.imapPort?.toString() ?? '');
    final sHost = TextEditingController(text: a.smtpServer ?? '');
    final sPort = TextEditingController(text: a.smtpPort?.toString() ?? '');
    var imapEnc = a.imapEncryption ?? EncryptionType.ssl;
    var smtpEnc = a.smtpEncryption ?? EncryptionType.starttls;
    InputDecoration dec(String label, [String? error]) =>
        InputDecoration(labelText: label, errorText: error, errorMaxLines: 2);
    // Проверка — после «Сохранить»: раньше пустой сервер и неверный порт
    // закрывали окно молча, ничего не сохранив.
    var tried = false;
    String? hostError(TextEditingController c) => tried && c.text.trim().isEmpty ? l10n.tr('serverHostEmpty') : null;
    bool portOk(TextEditingController c) {
      if (c.text.trim().isEmpty) return true;
      final n = int.tryParse(c.text.trim());
      return n != null && n > 0 && n < 65536;
    }
    const encEntries = [
      AppMenuEntry(value: EncryptionType.ssl, label: 'SSL/TLS'),
      AppMenuEntry(value: EncryptionType.starttls, label: 'STARTTLS'),
    ];
    // Организация запретила — не предлагаем; уже выбранное видно, чтобы его
    // можно было поменять.
    List<AppMenuEntry<EncryptionType>> entriesFor(EncryptionType current) => [
          ...encEntries,
          if (current == EncryptionType.none || !ManagedPolicy.current.requireTls)
            AppMenuEntry(value: EncryptionType.none, label: l10n.tr('encryptionNone')),
        ];
    Future<bool> plaintextOk(BuildContext ctx) => confirmDestructive(ctx,
        title: l10n.tr('plaintextTitle'), message: l10n.tr('plaintextBody'), action: l10n.tr('plaintextAction'));
    final ok = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) {
        final head = Theme.of(ctx).textTheme.titleSmall;
        Widget section(String title, TextEditingController h, TextEditingController p, EncryptionType enc,
                ValueChanged<EncryptionType> onEnc) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Text(title, style: head),
              const SizedBox(height: Space.m),
              TextField(
                  controller: h,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: dec(l10n.tr('serverHostLbl'), hostError(h))),
              const SizedBox(height: Space.m),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(
                    width: 104,
                    child: TextField(
                        controller: p, keyboardType: TextInputType.number, decoration: dec(l10n.tr('port')))),
                const SizedBox(width: Space.m),
                Expanded(
                  child: AppSelectField<EncryptionType>(
                    value: enc,
                    decoration: InputDecoration(labelText: l10n.tr('encryption')),
                    entries: entriesFor(enc),
                    onChanged: (v) async {
                      // Без шифрования пароль уходит открытым текстом — только
                      // после явного согласия (как на экране входа).
                      if (v == EncryptionType.none && !await plaintextOk(ctx)) return;
                      setLocal(() => onEnc(v));
                    },
                  ),
                ),
              ]),
              if (tried && !portOk(p))
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text(l10n.tr('serverPortBad'),
                      style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: AppColors.errorText(ctx))),
                ),
            ]);
        void save() {
          final ok = exchange
              ? host.text.trim().isNotEmpty
              : host.text.trim().isNotEmpty && sHost.text.trim().isNotEmpty && portOk(port) && portOk(sPort);
          if (ok) {
            Navigator.pop(ctx, true);
          } else {
            setLocal(() => tried = true);
          }
        }

        return AlertDialog(
          title: Text(l10n.tr('server')),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: exchange
                  ? TextField(
                      controller: host,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      enableSuggestions: false,
                      onSubmitted: (_) => save(),
                      decoration: dec(l10n.tr('serverHostLbl'), hostError(host)))
                  : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      section(l10n.tr('incomingServer'), host, port, imapEnc, (v) => imapEnc = v),
                      const SizedBox(height: Space.xl),
                      section(l10n.tr('outgoingServer'), sHost, sPort, smtpEnc, (v) => smtpEnc = v),
                    ]),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.tr('cancel'))),
            FilledButton(onPressed: save, child: Text(l10n.tr('save'))),
          ],
        );
      }),
    );
    if (ok != true) return;
    final h = host.text.trim();
    if (h.isEmpty) return;
    final updated = exchange
        ? a.copyWith(exchangeServer: h)
        : a.copyWith(
            imapServer: h,
            imapPort: int.tryParse(port.text.trim()) ?? a.imapPort,
            smtpServer: sHost.text.trim().isEmpty ? a.smtpServer : sHost.text.trim(),
            smtpPort: int.tryParse(sPort.text.trim()) ?? a.smtpPort,
            imapEncryption: imapEnc,
            smtpEncryption: smtpEnc,
          );
    await ref.read(accountsProvider.notifier).updateAccount(updated);
    ref.read(mailEngineServiceProvider).disconnect(a.id);
    if (context.mounted) {
      showInlineNotice(l10n.tr('serverSettingsSaved'));
    }
  }

  /// Хосты аккаунта (Exchange или IMAP/SMTP) без схемы и порта.
  static Set<String> _hostsOf(AccountModel a) {
    String? h(String? v) {
      if (v == null || v.trim().isEmpty) return null;
      final t = v.trim();
      final u = Uri.tryParse(t.contains('://') ? t : 'https://$t');
      return u?.host.toLowerCase();
    }
    return {h(a.exchangeServer), h(a.ewsUrl), h(a.imapServer), h(a.smtpServer)}.whereType<String>().toSet();
  }

  /// Сертификаты, принятые вручную для серверов этого аккаунта.
  static List<PinRule> _pinsFor(CertificatePinningService svc, AccountModel a) {
    final hosts = _hostsOf(a);
    return svc.rules.where((r) {
      final d = r.domain.toLowerCase();
      if (d.startsWith('=')) return hosts.contains(d.substring(1));
      return hosts.any((h) => h == d || (r.includeSubdomains && h.endsWith('.$d')));
    }).toList();
  }

  static String _hex(String b64) {
    try {
      final bytes = base64.decode(b64);
      return bytes.map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase()).join(':');
    } catch (_) {
      return b64;
    }
  }

  static Future<void> _showPins(BuildContext context, WidgetRef ref, List<PinRule> pins) async {
    final l10n = AppLocalizations.of(context);
    final revoke = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(l10n.tr('serverCert')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final r in pins) ...[
                Text(r.domain.replaceFirst('=', ''), style: Theme.of(ctx).textTheme.titleSmall),
                const SizedBox(height: Space.xs),
                for (final f in r.sha256Fingerprints)
                  SelectableText('SHA-256 ${_hex(f)}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                const SizedBox(height: Space.m),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: Text(l10n.tr('serverCertRevoke'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, false), child: Text(l10n.tr('close'))),
        ],
      ),
    );
    if (revoke != true) return;
    final svc = ref.read(certPinningProvider);
    for (final r in pins) {
      await svc.removeRule(r.domain);
    }
    if (context.mounted) {
      showInlineNotice(l10n.tr('serverCertRevoked'));
    }
  }

  /// Цвет ящика и стиль окраски: 32 цвета и образец верхней панели почты,
  /// который сразу показывает выбор (нижняя панель — по теме, 1.6.4). Стиль — общий для всех
  /// ящиков, цвет — у каждого свой.
  Future<void> _pickColor(BuildContext context, WidgetRef ref, AccountModel account) async {
    final l10n = AppLocalizations.of(context);
    var color = account.colorValue;
    await showAppSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Consumer(builder: (ctx, ref, _) {
        final theme = Theme.of(ctx);
        final style = ref.watch(accountHeaderStyleProvider);
        return StatefulBuilder(builder: (ctx, setLocal) {
          final c = Color(color);
          final look = headerLook(style, c, theme);
          final fg = look.foreground ?? theme.colorScheme.onSurface;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(l10n.tr('accountColor'), style: theme.textTheme.titleMedium),
                  const SizedBox(height: Space.m),
                  // Образец шапки — как она будет выглядеть в списке писем.
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 56),
                      decoration: ShapeDecoration(
                        // Цвет и градиент вместе ShapeDecoration не принимает.
                        color: look.gradient == null ? (look.background ?? theme.colorScheme.surface) : null,
                        gradient: look.gradient,
                        shape: look.shape ?? const Border(),
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.xs),
                      child: Row(children: [
                        CircleAvatar(radius: 16, backgroundColor: c,
                            child: Text(initialOf(account.displayName.isNotEmpty ? account.displayName : account.email),
                                style: TextStyle(color: onAccountColor(c), fontSize: 14))),
                        const SizedBox(width: Space.m),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(l10n.inbox, style: theme.textTheme.titleSmall?.copyWith(color: fg)),
                              Text(account.email, maxLines: 1, overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(color: fg.withValues(alpha: 0.7))),
                            ],
                          ),
                        ),
                        Icon(AppIcons.search, color: fg),
                        const SizedBox(width: Space.m),
                        Icon(AppIcons.more_vert, color: fg),
                      ]),
                    ),
                  ),
                  const SizedBox(height: Space.l),
                  Wrap(
                    spacing: Space.m,
                    runSpacing: Space.m,
                    children: [
                      for (final (i, p) in AccountsNotifier.accountPalette.indexed)
                        Semantics(
                          label: '${l10n.tr('accountColor')} ${i + 1}',
                          button: true,
                          selected: p == color,
                          child: InkResponse(
                          onTap: () async {
                            setLocal(() => color = p);
                            await ref.read(accountsProvider.notifier).setAccountColor(account.id, p);
                          },
                          radius: 24,
                          child: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: Color(p),
                              shape: BoxShape.circle,
                              border: p == color
                                  ? Border.all(color: theme.colorScheme.onSurface, width: 2)
                                  : null,
                            ),
                            child: p == color ? Icon(AppIcons.check, color: onAccountColor(Color(p))) : null,
                          ),
                        )),
                    ],
                  ),
                  const SizedBox(height: Space.l),
                  TitleWithHelp(l10n.tr('headerStyle'),
                      hint: l10n.tr('headerStyleHint'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: Space.s),
                  Wrap(
                    spacing: Space.s,
                    runSpacing: Space.s,
                    children: [
                      for (final (st, key) in const [
                        (AccountHeaderStyle.none, 'headerStyleNone'),
                        (AccountHeaderStyle.tint, 'headerStyleTint'),
                        (AccountHeaderStyle.stripe, 'headerStyleStripe'),
                        (AccountHeaderStyle.gradient, 'headerStyleGradient'),
                        (AccountHeaderStyle.full, 'headerStyleFull'),
                      ])
                        ChoiceChip(
                          label: Text(l10n.tr(key)),
                          selected: style == st,
                          onSelected: (_) => ref.read(accountHeaderStyleProvider.notifier).set(st),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        });
      }),
    );
  }

  /// Фото ящика: своё из галереи или файлов, либо сброс (снова фото из
  /// адресной книги организации или инициалы).
  Future<void> _pickPhoto(BuildContext context, WidgetRef ref, AccountModel account) async {
    final l10n = AppLocalizations.of(context);
    final manual = ref.read(manualPhotosProvider).contains(account.id);
    // Карточкой (1.8.8), как меню «⋮».
    final action = await showActionSheet<String>(
      context,
      title: l10n.tr('accountPhoto'),
      items: [
        ActionSheetItem(icon: AppIcons.photo_library, label: l10n.tr('accountPhotoChoose'), value: 'pick'),
        if (account.avatarUrl != null || manual)
          ActionSheetItem(
            icon: AppIcons.hide_image,
            label: l10n.tr('accountPhotoReset'),
            subtitle: l10n.tr('accountPhotoResetDesc'),
            value: 'reset',
          ),
      ],
    );
    if (action == null) return;
    final notifier = ref.read(accountsProvider.notifier);
    if (action == 'reset') {
      await ref.read(manualPhotosProvider.notifier).mark(account.id, false);
      await notifier.setAccountPhoto(account.id, null);
      return;
    }
    // Раньше при пустом bytes (часть галерей и «Фото» Android отдают только
    // путь) выбор молча ничего не делал. Теперь: байты или чтение по пути,
    // ошибки — в журнал и сообщением.
    Uint8List? bytes;
    var name = 'photo.jpg';
    try {
      final f = await FilePick.file(type: FileType.image);
      if (f == null) return; // выбор отменён
      bytes = await f.readBytes();
      name = f.name;
      AppLogger.info('Фото аккаунта: выбран файл (${AppLogger.file(f.name)}), ${bytes.length} байт');
    } catch (e) {
      AppLogger.warning('Фото аккаунта: выбор не удался — $e');
    }
    if (bytes != null && bytes.isNotEmpty && context.mounted) {
      // Обрезка и поворот с просмотром в круге (1.15.1, просьба владельца
      // 07.11.2026). «×» — фото не меняется.
      final edited = await ImageEditScreen.open(context, bytes: bytes, name: name, circle: true);
      if (edited == null) return;
      bytes = edited.bytes;
    }
    if (bytes == null || bytes.isEmpty) {
      // Строкой вверху экрана: чёрные плашки в приложении выключены, и
      // сообщение о негодном файле раньше не показывалось.
      showInlineError(l10n.tr('accountPhotoBad'));
      return;
    }
    String? uri;
    try {
      uri = await photoToDataUri(bytes);
    } catch (e) {
      AppLogger.warning('Фото аккаунта: не удалось обработать — $e');
    }
    if (uri == null) {
      if (context.mounted) {
        showInlineError(l10n.tr('accountPhotoBad'));
      }
      return;
    }
    await ref.read(manualPhotosProvider.notifier).mark(account.id, true);
    await notifier.setAccountPhoto(account.id, uri);
  }


  /// Период в месяцах (1–24) из дней настройки и обратно. Год — 365 дней,
  /// два — 730, остальное — по средней длине месяца.
  static int _monthsOf(int days) => (days / 30.44).round().clamp(1, 24);
  static int _daysOf(int months) =>
      months == 12 ? 365 : months == 24 ? 730 : (months * 30.44).round();

  static String _periodLabel(int days, AppLocalizations l10n) {
    if (days <= 0) return l10n.tr('syncPeriodAll');
    final m = _monthsOf(days);
    if (m == 12) return l10n.plural('periodYearsN', 1);
    if (m == 24) return l10n.plural('periodYearsN', 2);
    if (m == 18) return l10n.tr('periodYearAndHalf');
    return l10n.plural('periodMonthsN', m);
  }

  static String _lastSync(BuildContext context, DateTime? at, AppLocalizations l10n) =>
      at == null ? l10n.tr('lastSyncNever') : AppDateFormat.dayMonthTime(context, at);

  static String _policyText(StoredEasPolicy p, AppLocalizations l10n, DeviceSecurityStatus? device) {
    final parts = <String>[
      if (p.pinRequired)
        l10n.tr('orgPolicyLock').replaceAll('{n}', '${p.minPasswordLength > 0 ? p.minPasswordLength : p.minPinLength}'),
      if (p.maxInactivitySeconds > 0)
        l10n.tr('orgPolicyIdle').replaceAll('{n}', '${(p.maxInactivitySeconds / 60).ceil()}'),
      if (p.requireEncryption) l10n.tr('orgPolicyEncrypt'),
    ];
    final t = parts.join(', ');
    final partly = device != null && policyDemands(p, device).values.contains(DemandState.unverifiable);
    return [
      if (parts.isNotEmpty) '${t[0].toUpperCase()}${t.substring(1)}.',
      if (p.signMail) '${l10n.tr('mdmRuleSmimeSign')}.',
      if (p.encryptMail) '${l10n.tr('mdmRuleSmimeEncrypt')}.',
      if (parts.isEmpty && !p.signMail && !p.encryptMail) l10n.tr('orgPolicyNone'),
      if (partly) l10n.tr('orgPolicyUnverified'),
      // Ревью 1: чем «стереть ящик» отличается от «стереть всё».
      l10n.tr('wipeScopeHint'),
    ].join('\n');
  }

  Future<void> _editSenderName(BuildContext context, WidgetRef ref, AccountModel account) async {
    final l10n = AppLocalizations.of(context);
    final ctl = TextEditingController(
        text: account.displayName.toLowerCase() == account.email.toLowerCase() ? '' : account.displayName);
    final name = await showAppDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: Text(l10n.tr('senderName')),
        content: TextField(
          controller: ctl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(hintText: l10n.tr('senderNameHint'), helperText: account.email),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(l10n.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: Text(l10n.tr('save'))),
        ],
      ),
    );
    ctl.dispose();
    if (name == null) return;
    final v = name.trim();
    await ref.read(accountsProvider.notifier)
        .updateAccount(account.copyWith(displayName: v.isEmpty ? account.email : v));
  }

  /// Период синхронизации: ползунок от месяца до двух лет и отдельный
  /// переключатель «Весь период», который блокирует ползунок. Раньше — четыре
  /// пункта (месяц, полгода, год, всё): двух-трёх месяцев не было, а
  /// подпись «полгода» показывалась и для трёх месяцев.
  Future<void> _pickPeriod(BuildContext context, WidgetRef ref, AccountModel account) async {
    final l10n = AppLocalizations.of(context);
    // Предел организации (MDM max_sync_days, 2.2.0): «весь период» нельзя,
    // ползунок — не дальше предела.
    final cap = ManagedPolicy.current.maxSyncDays;
    final capMonths = cap == null ? 24 : _monthsOf(cap).clamp(1, 24);
    var all = cap == null && account.syncDays <= 0;
    var months = (all || account.syncDays <= 0 ? 12.0 : _monthsOf(account.syncDays).toDouble())
        .clamp(1.0, capMonths.toDouble());
    final picked = await showAppSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: StatefulBuilder(
          builder: (ctx, setLocal) {
            final theme = Theme.of(ctx);
            final days = all ? 0 : _daysOf(months.round());
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ListTile(
                  title: Text(l10n.tr('syncPeriod'), style: theme.textTheme.titleMedium),
                  trailing: HelpButton(text: l10n.tr('syncPeriodHint'), title: l10n.tr('syncPeriod')),
                ),
                SwitchListTile(
                  title: Text(l10n.tr('syncPeriodAll')),
                  subtitle: Text(cap == null
                      ? l10n.tr('syncPeriodAllDesc')
                      : l10n.tr('mdmSyncLimit').replaceAll('{period}', _periodLabel(cap, l10n))),
                  value: all,
                  onChanged: cap != null ? null : (v) => setLocal(() => all = v),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
                  child: Row(
                    children: [
                      Text(l10n.tr('syncPeriodWindow'), style: theme.textTheme.bodyMedium),
                      const Spacer(),
                      Text(
                        all ? '—' : _periodLabel(days, l10n),
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: all ? theme.disabledColor : theme.colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
                Slider(
                  value: months,
                  min: 1,
                  max: capMonths.toDouble(),
                  divisions: capMonths > 1 ? capMonths - 1 : null,
                  label: _periodLabel(_daysOf(months.round()), l10n),
                  onChanged: all || capMonths <= 1 ? null : (v) => setLocal(() => months = v),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.xl),
                  child: Row(
                    children: [
                      Text(_periodLabel(_daysOf(1), l10n), style: theme.textTheme.bodySmall),
                      const Spacer(),
                      Text(_periodLabel(_daysOf(capMonths), l10n), style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, Space.s),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, days),
                      child: Text(l10n.tr('save')),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
    if (picked == null || picked == account.syncDays) return;
    await ref.read(accountsProvider.notifier).updateAccount(account.copyWith(syncDays: picked));
    // Окно ActiveSync задаётся при подключении — переподключаемся с новым.
    ref.read(mailEngineServiceProvider).disconnect(account.id);
    // Период расширили — догружаем историю сразу, а не при плановой проверке.
    if (picked <= 0 || picked > account.syncDays) {
      final fresh = ref.read(accountsProvider).where((a) => a.id == account.id).firstOrNull;
      if (fresh != null) unawaited(ref.read(syncServiceProvider).syncAccount(fresh));
    }
  }
}

/// Сертификат сервера аккаунта: принят ли вручную по отпечатку; отзыв доверия.
class _ServerCertItem extends ConsumerStatefulWidget {
  final AccountModel account;
  const _ServerCertItem({required this.account});

  @override
  ConsumerState<_ServerCertItem> createState() => _ServerCertItemState();
}

class _ServerCertItemState extends ConsumerState<_ServerCertItem> {
  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pins = AccountScreen._pinsFor(ref.read(certPinningProvider), widget.account);
    return SettingsItem(
      icon: pins.isEmpty ? AppIcons.verified : AppIcons.push_pin,
      title: l10n.tr('serverCert'),
      subtitle: pins.isEmpty
          ? l10n.tr('serverCertSystem')
          : l10n.tr('serverCertPinned').replaceAll('{n}', pins.map((r) => r.domain.replaceFirst('=', '')).join(', ')),
      onTap: pins.isEmpty
          ? null
          : () async {
              await AccountScreen._showPins(context, ref, pins);
              if (mounted) setState(() {});
            },
    );
  }
}


/// Ящики — портретами в ряд (как у почтовых служб): нажатие открывает
/// настройки другого ящика на месте этого экрана. Один ящик — ничего.
class _AccountSwitcher extends ConsumerWidget {
  final AccountModel current;
  const _AccountSwitcher({required this.current});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    if (accounts.length < 2) return const SizedBox.shrink();
    final labels = ref.watch(accountLabelsProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.m),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final a in accounts)
            Padding(
              padding: const EdgeInsets.only(right: Space.xs),
              child: Semantics(
                selected: a.id == current.id,
                button: true,
                child: InkWell(
                  key: ValueKey('account_switch_${a.id}'),
                  borderRadius: BorderRadius.circular(Radii.chip),
                  onTap: a.id == current.id
                      ? null
                      : () => context.replace('/settings/account/${Uri.encodeComponent(a.id)}',
                          // Широкое окно: без лишней стрелки «Назад».
                          extra: GoRouterState.of(context).extra),
                  child: Container(
                    constraints: BoxConstraints(minHeight: UiZoom.tap(context)),
                    padding: const EdgeInsets.fromLTRB(Space.s, Space.xs, Space.m, Space.xs),
                    decoration: BoxDecoration(
                      color: a.id == current.id ? scheme.secondaryContainer : null,
                      borderRadius: BorderRadius.circular(Radii.chip),
                      border: Border.all(color: a.id == current.id ? scheme.secondaryContainer : scheme.outlineVariant),
                    ),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      AccountAvatar(account: a, radius: 12),
                      const SizedBox(width: Space.s),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          _shortName(a, labels[a.id]),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                              fontWeight: a.id == current.id ? FontWeight.w700 : FontWeight.w500,
                              color: a.id == current.id ? scheme.onSecondaryContainer : null),
                        ),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }

  /// Название ящика (если задано) или имя, иначе адрес.
  static String _shortName(AccountModel a, String? name) {
    final label = (name ?? '').trim();
    if (label.isNotEmpty) return label;
    final n = a.displayName.trim();
    return n.isNotEmpty && n.toLowerCase() != a.email.toLowerCase() ? n : a.email;
  }
}

class _Header extends StatelessWidget {
  final AccountModel account;
  final String typeLabel;
  final bool isPrimary;
  const _Header({required this.account, required this.typeLabel, required this.isPrimary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final name = account.displayName.isNotEmpty ? account.displayName : account.email;
    return Row(
      children: [
        HeroEmailAvatar(
          emailId: 'account/${account.id}',
          initial: initialOf(name),
          color: Color(account.colorValue),
          radius: Sizes.avatarLarge / 2,
          hero: false,
          email: account.email,
          photo: account.avatarUrl,
        ),
        const SizedBox(width: Space.l),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(account.email, style: theme.textTheme.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 2),
              Text(
                isPrimary ? '$typeLabel · ${AppLocalizations.of(context).tr('primaryChip')}' : typeLabel,
                style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Стиль текста писем аккаунта: шрифт и размер, с образцом.
void _pickComposeStyle(BuildContext context, WidgetRef ref, String accountId) {
  final l10n = AppLocalizations.of(context);
  final prefs = ref.read(sharedPrefsProvider);
  var style = ComposeStylesNotifier.styleFor(ref.read(composeStylesProvider), accountId);
  var bad = false;
  // Свои шрифты — их же начертанием (27.12.2026).
  unawaited(UiFontLoader.loadOwn());
  showAppSheet(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setLocal) => ValueListenableBuilder<int>(
      valueListenable: UiFontLoader.revision,
      builder: (ctx, _, _) {
      final theme = Theme.of(ctx);
      final own = LetterFonts.own;
      final ownFamily = {for (final f in UiFontLoader.own.reversed) if (f.isLoaded) f.css: f.family};
      void pick(ComposeStyle s) {
        setLocal(() => style = s);
        ref.read(composeStylesProvider.notifier).set(accountId, s);
      }
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.m),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              TitleWithHelp(l10n.tr('composeStyle'),
                  hint: l10n.tr('composeStyleHint'), style: theme.textTheme.titleMedium),
              const SizedBox(height: Space.m),
              Text(l10n.tr('font'), style: theme.textTheme.labelLarge),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.s,
                runSpacing: Space.xs,
                children: [
                  for (final f in {
                    for (final f in own) f.css,
                    ...ComposeStyle.fonts.keys,
                    // Свой шрифт с другого устройства: файла здесь нет.
                    style.font,
                  })
                    ChoiceChip(
                      label: Text(f, style: TextStyle(fontFamily: ownFamily[f])),
                      selected: style.font == f,
                      onSelected: (_) => pick(ComposeStyle(font: f, sizePt: style.sizePt)),
                    ),
                  ActionChip(
                    key: const ValueKey('letter_font_add'),
                    avatar: const Icon(AppIcons.add, size: Sizes.iconRow),
                    label: Text(l10n.tr('uiFontAdd')),
                    onPressed: () async {
                      final r = await pickOwnFont(prefs);
                      if (!ctx.mounted) return;
                      setLocal(() => bad = r.bad);
                      if (r.font != null) pick(ComposeStyle(font: r.font!.css, sizePt: style.sizePt));
                    },
                  ),
                ],
              ),
              if (bad)
                Padding(
                  padding: const EdgeInsets.only(top: Space.xs),
                  child: Text(l10n.tr('uiFontFileBad'),
                      style: theme.textTheme.bodySmall?.copyWith(color: AppColors.errorText(ctx))),
                ),
              const SizedBox(height: Space.m),
              Text(l10n.tr('fontSize'), style: theme.textTheme.labelLarge),
              const SizedBox(height: Space.xs),
              Wrap(
                spacing: Space.s,
                children: [
                  for (final sz in ComposeStyle.sizes)
                    ChoiceChip(
                      label: Text('$sz'),
                      selected: style.sizePt == sz,
                      onSelected: (_) => pick(ComposeStyle(font: style.font, sizePt: sz)),
                    ),
                ],
              ),
              const SizedBox(height: Space.m),
              // Образец — примерно так письмо увидит получатель.
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(Space.m),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  l10n.tr('composeStyleSample'),
                  style: TextStyle(
                    fontFamily: LetterFonts.viewFamily(style.font, theme.platform) ?? style.font,
                    fontFamilyFallback: const ['Carlito', 'Arial', 'Roboto'],
                    fontSize: style.sizePt * 4 / 3,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(height: Space.s),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => pick(ComposeStyle.fallback),
                  child: Text(l10n.tr('resetToDefault')),
                ),
              ),
            ],
          ),
        ),
      );
    })),
  );
}

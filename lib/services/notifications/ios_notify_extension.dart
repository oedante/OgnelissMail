// lib/services/notifications/ios_notify_extension.dart
// iPhone: расширение уведомлений (этап C1 разбора работы в фоне,
// docs/plan/BACKGROUND_REVIEW_2026-12.md; цель OgnelissNotifications,
// ios/OgnelissNotifications/README.md).
//
// Сервер-«будильник» (server/push-relay) в режиме alert раз в 15 минут шлёт
// пустой видимый push. Его принимает расширение — отдельная программа без
// Flutter, без базы и без SharedPreferences приложения. Оно само заходит в
// «Входящие» ящиков IMAP и показывает уведомления о новых письмах; нет
// новых — ничего (нужно право фильтрации Apple).
//
// Что расширению нужно знать, приложение кладёт в общий контейнер App Group
// (UserDefaults group.com.ogneliss.mail, канал ogneliss/widget «save», как у
// виджетов) — ключ [configKey]:
//  · ящики IMAP: сервер, порт, шифрование, логин, вход по паролю или OAuth
//    (адрес обновления токена и клиент — секретов нет; пароли и токены
//    расширение читает из связки ключей приложения), папка «Входящие» и до
//    какого UID приложение письма уже видело;
//  · как показывать: уведомления включены, звук, тихие часы, фокус-режим и
//    VIP, правила на устройстве и блокировка отправителей, режим ящика
//    («все», «без звука», «только VIP»), папка без уведомлений, политика
//    организации «скрывать текст», тексты на языке приложения;
//  · приложение открыто (fg) — тогда расширение молчит: письма покажет
//    само приложение.
// Обратно — ключ [doneKey]: о каких письмах (Message-ID) расширение уже
// сообщило; приложение не повторяет эти уведомления (SyncService).
//
// Без цели расширения в Xcode всё это безвредно: данные никто не читает.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:drift/drift.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/logging/app_logger.dart';
import '../../core/security/secure_storage_service.dart';
import '../../data/database/app_database.dart';
import '../../data/models/account_model.dart';
import '../../data/models/folder_model.dart';
import '../../data/providers/database_provider.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../features/mail/providers/mail_providers.dart' show accountsProvider;
import '../../features/settings/providers/settings_provider.dart' show settingsProvider;
import '../accounts/account_labels.dart';
import '../mail/imap/imap_service.dart' show ImapService, ImapFolderState;
import '../mail/oauth/direct_oauth.dart';
import '../mail/own_addresses.dart';
import '../rules/device_rules_service.dart';
import '../rules/sender_rules_service.dart';
import '../security/managed_config.dart' show ManagedPolicy;
import 'account_notify_mode.dart';
import 'notification_action_handler.dart' show NotificationPinGuard;
import 'notification_service.dart';
import 'notification_text.dart';

/// Чтение провайдера — `ref.read` и у Ref, и у WidgetRef.
typedef ProviderReader = T Function<T>(ProviderListenable<T> provider);

/// Ящик для расширения: модель, папка «Входящие» на сервере, состояние
/// приложения (UIDVALIDITY и последний увиденный UID) и отметка клиента OAuth.
typedef ExtMailbox = ({AccountModel account, String box, bool muted, int? uv, int? uid, String? marker});

class IosNotifyExtension {
  IosNotifyExtension._();

  static const configKey = 'notif_ext_v1';
  static const doneKey = 'notif_ext_done_v1';
  static const _channel = MethodChannel('ogneliss/widget');

  static bool _foreground = false;
  static bool _busy = false;
  static bool _again = false;

  static bool get _ios => !kIsWeb && Platform.isIOS;

  /// Приложение на экране или свёрнуто (MainShell): на экране расширение
  /// молчит — иначе письмо пришло бы дважды, от приложения и от расширения.
  static void setForeground(bool on, ProviderReader read) {
    if (!_ios) return;
    _foreground = on;
    unawaited(publish(read));
  }

  /// Записать настройки для расширения (после проверки почты и при
  /// сворачивании). Вызовы подряд сливаются в одну запись.
  static Future<void> publish(ProviderReader read) async {
    if (!_ios) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    try {
      do {
        _again = false;
        final json = jsonEncode(await _collect(read));
        await _channel.invokeMethod<void>('save', {'key': configKey, 'json': json});
      } while (_again);
    } catch (e) {
      // Только журнал: без расширения уведомления придут как раньше.
      AppLogger.debug('Расширение уведомлений: настройки не записаны — $e');
    } finally {
      _busy = false;
    }
  }

  static Future<Map<String, Object?>> _collect(ProviderReader read) async {
    final prefs = read(sharedPrefsProvider);
    final db = read(databaseProvider);
    final storage = read(secureStorageProvider);
    final policy = ManagedPolicy.fromPrefs(prefs);
    final active = [for (final a in read(accountsProvider)) if (a.isActive) a];
    final boxes = <ExtMailbox>[];
    for (final a in active) {
      if (!eligible(a, requireTls: policy.requireTls)) continue;
      final box = await _inbox(db, a.id) ?? 'INBOX';
      final state = ImapFolderState.fromJson(prefs.getString('imap_state:${a.id}:$box'));
      boxes.add((
        account: a,
        box: box,
        muted: FolderNotify.isMuted(prefs, a.id, box),
        uv: state?.uidValidity,
        uid: state?.maxUid,
        marker: a.mailUsesOAuth ? await storage.getOAuthClient(a.id) : null,
      ));
    }
    return build(
      prefs: prefs,
      active: active,
      boxes: boxes,
      notificationsOn: read(settingsProvider).notificationsEnabled,
      texts: read(notificationServiceProvider).extensionTexts(),
      foreground: _foreground,
      now: DateTime.now(),
    );
  }

  /// Папка «Входящие» на сервере (у IMAP id папки — её путь): настоящий
  /// INBOX, иначе первая такая папка.
  static Future<String?> _inbox(AppDatabase db, String accountId) async {
    final rows = await (db.select(db.folders)
          ..where((f) => f.accountId.equals(accountId) & f.type.equals(FolderType.inbox.index)))
        .get();
    if (rows.isEmpty) return null;
    return rows.firstWhere((r) => r.id.toUpperCase() == 'INBOX', orElse: () => rows.first).id;
  }

  /// Ящик, который расширение может проверить: IMAP (не Exchange), вход
  /// в порядке, не «только вручную», шифрование — если его требует
  /// организация.
  static bool eligible(AccountModel a, {bool requireTls = false}) {
    if (!a.isActive || a.authFailedAt != null) return false;
    if (a.usesEas || a.usesEws || a.isExchange || a.isSharedMailbox || a.isOnlineArchive) return false;
    if (a.syncInterval == SyncInterval.manual) return false;
    return !(requireTls && _encryption(a) == EncryptionType.none);
  }

  static EncryptionType _encryption(AccountModel a) {
    final port = a.imapPort ?? AppConstants.defaultImapPort;
    return a.imapEncryption ?? (port == 143 ? EncryptionType.starttls : EncryptionType.ssl);
  }

  /// Настройки для расширения (чистая функция — проверяется тестом).
  @visibleForTesting
  static Map<String, Object?> build({
    required SharedPreferences prefs,
    required List<AccountModel> active,
    required List<ExtMailbox> boxes,
    required bool notificationsOn,
    required Map<String, Object?> texts,
    required bool foreground,
    required DateTime now,
  }) {
    final emails = [for (final a in active) a.email];
    final rulesOn = prefs.getBool('device_rules_on') != false;
    return {
      'v': 1,
      'at': now.millisecondsSinceEpoch,
      'on': notificationsOn,
      'fg': foreground,
      'sound': prefs.getBool('s_notif_sound') ?? true,
      'hide': ManagedPolicy.fromPrefs(prefs).hideNotificationContent,
      // «Копировать код» (19.12.2026) — как у уведомлений приложения: нет
      // при PIN, запрете копирования и скрытом содержимом.
      'code': !NotificationPinGuard.pinSet(prefs) &&
          !ManagedPolicy.fromPrefs(prefs).blockCopy &&
          !ManagedPolicy.fromPrefs(prefs).hideNotificationContent,
      'quiet': _quietHours(prefs),
      'focus': _focus(prefs),
      'rules': rulesOn ? _deviceRules(prefs) : const <Object>[],
      'block': _blocked(prefs),
      'texts': texts,
      'accounts': [for (final b in boxes) _account(prefs, b, emails)],
    };
  }

  static Map<String, Object?> _account(SharedPreferences prefs, ExtMailbox b, List<String> emails) {
    final a = b.account;
    final port = a.imapPort ?? AppConstants.defaultImapPort;
    final client = b.marker == null ? null : DirectOAuth.fromMarker(b.marker!);
    final custom = AccountLabels.of(prefs, a.id);
    final others = [for (final e in emails) if (e != a.email) e];
    return {
      'id': a.id,
      'email': a.email,
      'host': ImapService.imapHostFor(a),
      'port': port,
      'tls': _encryption(a).name,
      'user': a.username.isNotEmpty ? a.username : a.email,
      'auth': a.mailUsesOAuth ? 'oauth' : 'password',
      // Обновление токена — у самой службы, тем же клиентом, что при входе
      // (DirectOAuth.refresh). Вход через сервер входа — без обновления:
      // расширение берёт токен, пока он не истёк.
      if (client != null)
        'oauth': {
          'url': client.tokenEndpoint.toString(),
          'client': client.clientId,
          if (client.clientSecret != null) 'secret': client.clientSecret,
          if (client.provider == 'microsoft' || client.provider == 'exchange') 'scope': client.scopes.join(' '),
        },
      'box': b.box,
      if (b.uv != null) 'uv': b.uv,
      if (b.uid != null) 'uid': b.uid,
      'mode': switch (AccountNotify.of(prefs, a.id)) {
        AccountNotifyMode.all => 'all',
        AccountNotifyMode.quiet => 'quiet',
        AccountNotifyMode.vipOnly => 'vip',
      },
      'muted': b.muted,
      'wifi': a.syncOnlyWifi,
      'own': OwnAddresses.of(a).toList(),
      // Подпись ящика — как у уведомлений приложения: своя или короткая,
      // когда ящиков несколько.
      'label': custom ?? (emails.length > 1 ? NotificationText.shortMailbox(a.email, others) : null),
      'thread': NotificationService.mailGroupKey(a.id),
    };
  }

  static Map<String, Object?> _quietHours(SharedPreferences p) => {
        'on': p.getBool('qh_enabled') ?? false,
        'from': (p.getInt('qh_start_h') ?? 22) * 60 + (p.getInt('qh_start_m') ?? 0),
        'to': (p.getInt('qh_end_h') ?? 8) * 60 + (p.getInt('qh_end_m') ?? 0),
        'days': (p.getString('qh_days') ?? '')
            .split(',')
            .map((e) => int.tryParse(e.trim()))
            .whereType<int>()
            .where((d) => d >= 1 && d <= 7)
            .toList(),
      };

  static Map<String, Object?> _focus(SharedPreferences p) {
    Map<String, dynamic> m = const {};
    try {
      final raw = p.getString('focus_mode');
      if (raw != null) m = jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {}
    List<String> list(String k) => [for (final v in (m[k] as List?) ?? const []) '$v'];
    return {
      'on': m['isEnabled'] as bool? ?? false,
      'times': m['deliveryTimes'] == null ? const ['10:00', '14:00', '18:00'] : list('deliveryTimes'),
      'weekends': m['disableOnWeekends'] as bool? ?? true,
      'vip': [for (final e in list('vipEmails')) e.toLowerCase()],
      'kw': [for (final k in list('vipKeywords')) if (k.trim().isNotEmpty) k.toLowerCase()],
    };
  }

  /// Правила на устройстве, которые меняют уведомление: «не уведомлять»,
  /// «без звука», «всегда», переложить или прочитать (тогда уведомления нет).
  static List<Map<String, Object?>> _deviceRules(SharedPreferences p) {
    final out = <Map<String, Object?>>[];
    try {
      final raw = p.getString(DeviceRulesNotifier.key);
      if (raw == null) return out;
      for (final m in jsonDecode(raw) as List) {
        final r = DeviceRule.fromJson(Map<String, dynamic>.from(m as Map));
        if (!r.enabled || !r.hasCondition) continue;
        final handled = r.markRead || r.moveFolderId != null;
        if (r.notify == RuleNotify.keep && !handled) continue;
        out.add({
          if (r.accountId != null) 'acc': r.accountId,
          'from': [for (final s in r.senders) if (s.trim().isNotEmpty) s.trim().toLowerCase()],
          if (r.subject.trim().isNotEmpty) 'subj': r.subject.trim().toLowerCase(),
          if (r.ccOnly) 'cc': true,
          if (r.hasAttachment) 'att': true,
          if (r.mailingList) 'list': true,
          'notify': r.notify.name,
          if (r.markRead) 'read': true,
          // Перекладывается только в своём ящике (DeviceRulesNotifier.apply).
          if (r.moveFolderId != null && r.accountId != null) 'move': true,
        });
      }
    } catch (_) {}
    return out;
  }

  /// Заблокированные отправители и «удалять будущие» — без уведомления.
  static List<Map<String, Object?>> _blocked(SharedPreferences p) {
    final out = <Map<String, Object?>>[];
    try {
      final raw = p.getString(SenderRulesNotifier.key);
      if (raw == null) return out;
      for (final m in jsonDecode(raw) as List) {
        final r = SenderRule.fromJson(Map<String, dynamic>.from(m as Map));
        if (r == null) continue;
        if (r.action != SenderAction.block && r.action != SenderAction.deleteFuture) continue;
        out.add({if (r.accountId != null) 'acc': r.accountId, 'p': r.pattern.trim().toLowerCase()});
      }
    } catch (_) {}
    return out;
  }

  /// О каких письмах ящика [accountId] расширение уже сообщило (Message-ID в
  /// нижнем регистре): приложение не показывает их второй раз.
  static Future<List<String>> notifiedBy(String accountId) async {
    if (!_ios) return const [];
    try {
      final raw = await _channel.invokeMethod<String>('read', {'key': doneKey});
      return parseNotified(raw)[accountId] ?? const [];
    } catch (_) {
      return const [];
    }
  }

  @visibleForTesting
  static Map<String, List<String>> parseNotified(String? raw) {
    if (raw == null || raw.isEmpty) return const {};
    try {
      final m = jsonDecode(raw);
      if (m is! Map) return const {};
      return {
        for (final e in m.entries)
          if (e.value is Map)
            '${e.key}': [
              for (final v in ((e.value as Map)['mids'] as List?) ?? const [])
                if ('$v'.contains('@')) '$v'.trim().toLowerCase(),
            ],
      };
    } catch (_) {
      return const {};
    }
  }
}

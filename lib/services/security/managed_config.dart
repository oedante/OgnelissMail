// lib/services/security/managed_config.dart
//
// Управление со стороны организации через MDM (1.10.5, просьба владельца
// 03.11.2026). Настройки приходят от системы управления устройствами:
//   · Android — управляемые настройки Android Enterprise
//     (RestrictionsManager; список ключей — android/app/src/main/res/xml/
//     app_restrictions.xml, MdmBridge.kt);
//   · iPhone и iPad — Managed App Configuration (словарь
//     com.apple.configuration.managed в UserDefaults, AppDelegate.swift).
// Компьютеры MDM не поддерживают — политика пустая.
//
// Ключи и что они делают — docs/guides/MDM.md (для ИТ-службы). Политика
// дублируется в настройках телефона (prefs): её читают фоновые задачи и
// уведомления, где канала к нативу нет, и первый кадр до ответа натива.
// Политику сняли в MDM — копия очищается при следующем запуске или сразу,
// если приложение открыто.

import '../../core/security/trusted_ca_store.dart' show TrustedCaStore;
import '../../core/security/client_cert_store.dart' show ClientCertStore;
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'package:crypto/crypto.dart' show sha256;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../core/utils/mail_domains.dart' show kPublicMailDomains;
import '../../data/providers/shared_prefs_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../widgets/common/inline_notice.dart';

/// Ключи управляемых настроек — те же имена в app_restrictions.xml (Android)
/// и в конфигурации для iOS. Не менять: их вводят в консолях MDM.
class ManagedKeys {
  ManagedKeys._();

  // Организация
  static const orgName = 'org_name';
  static const supportContact = 'support_contact';

  // Ящик (заранее заполненный вход)
  static const accountEmail = 'account_email';
  static const accountProtocol = 'account_protocol'; // auto | exchange | imap (eas, ews — как exchange)
  static const accountServer = 'account_server';
  static const accountUsername = 'account_username';
  static const accountDomain = 'account_domain';
  static const imapServer = 'imap_server';
  static const imapPort = 'imap_port';
  static const smtpServer = 'smtp_server';
  static const smtpPort = 'smtp_port';
  static const allowedDomains = 'allowed_domains';

  // Защита
  static const requireAppLock = 'require_app_lock';
  static const minPinLength = 'min_pin_length';
  static const blockScreenshots = 'block_screenshots';
  static const blockShare = 'block_share';
  static const blockOpenIn = 'block_open_in';
  static const blockCopy = 'block_copy';
  static const hideNotificationContent = 'hide_notification_content';

  /// Погода в «Моём дне» — запрос к внешним сервисам (MET Norway,
  /// OpenStreetMap); 1.15.1.
  static const blockWeather = 'block_weather';

  // 2.2.0 (план 08.11.2026 п. 1, запросы ИТ-служб)
  /// Сколько дней почты держать на устройстве — не больше (ящики с
  /// периодом «всё» или длиннее получают этот).
  static const maxSyncDays = 'max_sync_days';

  /// Вложения нельзя открыть, сохранить, перетащить или поделиться ими
  /// (пересылка писем с вложениями — можно: файлы не попадают к человеку).
  static const blockAttachmentDownload = 'block_attachment_download';

  /// Блокировка приложения после бездействия — не позже, минут (1–60).
  static const pinTimeoutMinutes = 'pin_timeout_minutes';

  /// Вход в приложение по отпечатку или лицу (по умолчанию — да).
  static const allowBiometrics = 'allow_biometrics';

  /// Без внешних служб Ogneliss и третьих сторон: погода, логотипы
  /// отправителей (BIMI) и значки сайтов, сигналы о новой почте через
  /// сервер Ogneliss, вход Яндекса через сервер входа, модели перевода
  /// (Windows) с сайта Ogneliss.
  static const blockExternalServices = 'block_external_services';

  /// Диктовка письма (31.12.2026): user — решает пользователь, device — только
  /// распознавание на самом телефоне (звук никуда не уходит), off — нет.
  static const dictationMode = 'dictation_mode';

  /// Ящик организации ([accountEmail]) нельзя удалить и нельзя менять его
  /// сервер и имя для входа.
  static const accountLocked = 'account_locked';

  /// Способ подключения к Exchange: eas (ActiveSync) или ews; не задано —
  /// приложение выбирает само.
  static const accountTransport = 'account_transport';

  /// Только шифрованные соединения: IMAP/SMTP без SSL/STARTTLS и http://
  /// для Exchange не используются.
  static const requireTls = 'require_tls';

  /// Сертификаты ЦС организации (PEM, можно несколько) — доверять им.
  static const trustedCaPem = 'trusted_ca_pem';

  /// Может ли пользователь сам доверять сертификатам: импорт ЦС, ЦС,
  /// установленные на устройство, «Доверять этому сертификату» (по
  /// умолчанию — да).
  static const allowUserCertTrust = 'allow_user_cert_trust';

  /// Контакты и календарь ящиков не переносятся в системные «Контакты» и
  /// «Календарь» устройства.
  static const blockDeviceContacts = 'block_device_contacts';
  static const blockDeviceCalendar = 'block_device_calendar';

  // 2.6.5 (план 08.11.2026 п. 1: «в корпоративном Wi-Fi с обязательным
  // прокси EAS/EWS/IMAP не работают»)
  /// Прокси для почтовых серверов: «узел:порт» (можно «логин:пароль@узел:порт»
  /// для входа Basic). Не задан — прокси системы (и PAC), как у браузера.
  static const httpProxy = 'http_proxy';

  /// Узлы без прокси: через запятую или «;», «*.corp.local», «10.*»,
  /// «10.0.0.0/8», «<local>» — имена без точки.
  static const proxyBypass = 'proxy_bypass';

  /// Сценарий автонастройки прокси (PAC) организации: https://…/proxy.pac.
  /// Выполняет система: iPhone, iPad и Mac (CFNetwork), Windows (WinHTTP).
  /// На Android PAC задаётся политикой устройства (recommendedGlobalProxy),
  /// приложение берёт его из системы.
  static const pacUrl = 'pac_url';

  // 2.6.5: сертификат клиента TLS (сервер требует сертификат — mTLS).
  /// Файл PKCS#12 (.p12/.pfx) в base64.
  static const clientCertPkcs12 = 'client_cert_pkcs12';

  /// Пароль файла [clientCertPkcs12].
  static const clientCertPassword = 'client_cert_password';

  /// Для каких серверов: домены через запятую («corp.ru» — и его
  /// поддомены). Пусто — домен account_email и серверы account_server,
  /// imap_server, smtp_server.
  static const clientCertDomains = 'client_cert_domains';

  /// Android: псевдоним сертификата устройства в KeyChain, к которому
  /// организация открыла приложению доступ (Android Enterprise:
  /// DevicePolicyManager.grantKeyPairToApp или делегированный выбор
  /// сертификата). TLS с ним — сетевой стек Android, для Exchange ActiveSync.
  static const clientCertAlias = 'client_cert_alias';

  /// Отпечаток файла в копии политики (prefs): сам файл и пароль туда не
  /// пишутся, их копия — в защищённом хранилище (ClientCertStore).
  static const clientCertSha256 = 'client_cert_sha256';

  // A6 (01.01.2027): письма рабочих ящиков ([ManagedPolicy.governs]).
  /// Каждое письмо рабочего ящика — с подписью S/MIME; без сертификата
  /// письмо не уходит.
  static const requireSmimeSign = 'require_smime_sign';

  /// Каждое письмо рабочего ящика — зашифровано S/MIME; нет сертификата хотя
  /// бы одного адресата — письмо не уходит.
  static const requireSmimeEncrypt = 'require_smime_encrypt';

  /// Удостоверяющие центры организации для S/MIME (PEM): у рабочих ящиков
  /// годны только сертификаты от них и не отозванные.
  static const smimeCaPem = 'smime_ca_pem';

  /// «Защита данных» для рабочих ящиков включена всегда, со всеми проверками.
  static const requireDlp = 'require_dlp';

  /// Домены организации для «Защиты данных»: свои, не внешние. При
  /// [requireDlp] список пользователя не действует.
  static const internalDomains = 'internal_domains';

  /// Стереть ящик организации ([accountEmail]) с устройства.
  static const wipeAccount = 'wipe_account';

  static const all = [
    orgName, supportContact, accountEmail, accountProtocol, accountServer, accountUsername, accountDomain,
    imapServer, imapPort, smtpServer, smtpPort, allowedDomains, requireAppLock, minPinLength,
    blockScreenshots, blockShare, blockOpenIn, blockCopy, hideNotificationContent, blockWeather,
    maxSyncDays, blockAttachmentDownload, pinTimeoutMinutes, allowBiometrics, blockExternalServices,
    accountLocked, accountTransport, requireTls, trustedCaPem, allowUserCertTrust, blockDeviceContacts,
    blockDeviceCalendar, httpProxy, proxyBypass, pacUrl, clientCertPkcs12, clientCertPassword,
    clientCertDomains, clientCertAlias, dictationMode,
    requireSmimeSign, requireSmimeEncrypt, smimeCaPem, requireDlp, internalDomains, wipeAccount,
  ];
}

/// Что организация разрешает диктовке ([ManagedKeys.dictationMode]).
enum ManagedDictation { user, device, off }

/// Что запрещает политика — для проверки в местах действий.
enum ManagedRule { share, openIn, copy, attachments, certTrust, deviceContacts, deviceCalendar }

@immutable
class ManagedPolicy {
  const ManagedPolicy({
    this.orgName,
    this.supportContact,
    this.accountEmail,
    this.accountProtocol,
    this.accountServer,
    this.accountUsername,
    this.accountDomain,
    this.imapServer,
    this.imapPort,
    this.smtpServer,
    this.smtpPort,
    this.allowedDomains = const [],
    this.requireAppLock = false,
    this.minPinLength = 4,
    this.blockScreenshots = false,
    this.blockShare = false,
    this.blockOpenIn = false,
    this.blockCopy = false,
    this.hideNotificationContent = false,
    this.blockWeather = false,
    this.maxSyncDays,
    this.blockAttachmentDownload = false,
    this.pinTimeoutMinutes,
    this.allowBiometrics = true,
    this.blockExternalServices = false,
    this.accountLocked = false,
    this.accountTransport,
    this.requireTls = false,
    this.trustedCaPem,
    this.allowUserCertTrust = true,
    this.blockDeviceContacts = false,
    this.blockDeviceCalendar = false,
    this.httpProxy,
    this.proxyBypass,
    this.pacUrl,
    this.clientCertPkcs12,
    this.clientCertPassword,
    this.clientCertDomains,
    this.clientCertSha256,
    this.clientCertAlias,
    this.dictation = ManagedDictation.user,
    this.requireSmimeSign = false,
    this.requireSmimeEncrypt = false,
    this.smimeCaPem,
    this.requireDlp = false,
    this.internalDomains = const [],
    this.wipeAccount = false,
  });

  static const none = ManagedPolicy();

  final String? orgName;
  final String? supportContact;
  final String? accountEmail;
  final String? accountProtocol;
  final String? accountServer;
  final String? accountUsername;
  final String? accountDomain;
  final String? imapServer;
  final int? imapPort;
  final String? smtpServer;
  final int? smtpPort;

  /// Домены, ящики которых можно добавить (пусто — любые). Поддомены
  /// подходят: «example.ru» разрешает и «mail.example.ru».
  final List<String> allowedDomains;
  final bool requireAppLock;

  /// Длина PIN приложения: 4–6 (поле ввода рассчитано на 6 цифр).
  final int minPinLength;
  final bool blockScreenshots;

  /// «Поделиться», сохранить в файлы, PDF и печать — данные уходят из
  /// приложения.
  final bool blockShare;

  /// Открыть вложение в другом приложении.
  final bool blockOpenIn;

  /// Копировать текст писем (выделение и «Копировать»).
  final bool blockCopy;

  /// Уведомление без отправителя, темы и текста — «Новое сообщение».
  final bool hideNotificationContent;

  /// Погоды в «Моём дне» нет (запросы к внешним сервисам запрещены);
  /// и при [blockExternalServices].
  final bool blockWeather;

  /// Почта на устройстве — не больше стольких дней; null — без предела.
  final int? maxSyncDays;

  /// Вложения не открываются, не сохраняются и не отдаются другим
  /// приложениям.
  final bool blockAttachmentDownload;

  /// Блокировка после бездействия — не позже, минут; null — как задано
  /// политикой Exchange или не задано.
  final int? pinTimeoutMinutes;

  /// Можно ли разблокировать приложение отпечатком или лицом.
  final bool allowBiometrics;

  /// Без внешних служб: погода, BIMI, сигналы сервера Ogneliss.
  final bool blockExternalServices;

  /// Ящик организации закреплён: не удалить, сервер и вход не менять.
  final bool accountLocked;

  /// eas | ews — способ подключения к Exchange; null — выбирает приложение.
  final String? accountTransport;

  /// Только шифрованные соединения с серверами почты.
  final bool requireTls;

  /// ЦС организации (PEM).
  final String? trustedCaPem;

  /// Пользователь может сам доверять сертификатам.
  final bool allowUserCertTrust;

  final bool blockDeviceContacts;
  final bool blockDeviceCalendar;

  /// Прокси организации «узел:порт» ([ManagedKeys.httpProxy]); null — прокси
  /// системы.
  final String? httpProxy;

  /// Узлы без прокси ([ManagedKeys.proxyBypass]).
  final String? proxyBypass;

  /// Сценарий PAC организации ([ManagedKeys.pacUrl]).
  final String? pacUrl;

  /// Сертификат клиента организации (base64 PKCS#12) и его пароль — только
  /// в политике, прочитанной у MDM (в копии в prefs их нет).
  final String? clientCertPkcs12;
  final String? clientCertPassword;

  /// Домены серверов для сертификата клиента ([ManagedKeys.clientCertDomains]).
  final String? clientCertDomains;

  /// Отпечаток SHA-256 файла сертификата клиента (есть и в копии в prefs).
  final String? clientCertSha256;

  /// Псевдоним сертификата устройства (Android KeyChain, [ManagedKeys.clientCertAlias]).
  final String? clientCertAlias;

  /// Диктовка; при [blockExternalServices] — не больше, чем на телефоне.
  final ManagedDictation dictation;

  /// Письма рабочих ящиков — только с подписью ([ManagedKeys.requireSmimeSign]).
  final bool requireSmimeSign;

  /// … и только зашифрованными ([ManagedKeys.requireSmimeEncrypt]).
  final bool requireSmimeEncrypt;

  /// Удостоверяющие центры для S/MIME ([ManagedKeys.smimeCaPem]).
  final String? smimeCaPem;

  /// «Защита данных» рабочих ящиков обязательна ([ManagedKeys.requireDlp]).
  final bool requireDlp;

  /// Домены организации ([ManagedKeys.internalDomains]).
  final List<String> internalDomains;

  /// Ящик организации отозван ([ManagedKeys.wipeAccount]).
  final bool wipeAccount;

  /// Требования к письмам относятся к ящику [email]: его адрес — на домене
  /// организации (из `account_email` и `allowed_domains`). Ничего из этого не
  /// задано — к рабочим ящикам ([work]).
  bool governs(String email, {required bool work}) {
    final e = email.trim().toLowerCase();
    if (hasAccount && e == accountEmail) return true;
    final own = hasAccount ? accountEmail!.split('@').last : null;
    final domains = [
      ...allowedDomains,
      // Ящик организации на общей почте (gmail.com) не делает рабочими
      // личные ящики того же сервиса.
      if (own != null && !kPublicMailDomains.contains(own)) own,
    ];
    if (domains.isEmpty) return !hasAccount && work;
    return _onDomain(e, domains);
  }

  /// Ящик [email] отозван организацией: стереть и не добавлять снова.
  bool revoked(String email) => wipeAccount && hasAccount && email.trim().toLowerCase() == accountEmail;

  static bool _onDomain(String email, List<String> domains) {
    final at = email.lastIndexOf('@');
    if (at < 0) return false;
    final d = email.substring(at + 1).trim().toLowerCase();
    return domains.any((a) => d == a || d.endsWith('.$a'));
  }

  /// Организация задала сертификат клиента (файлом или на устройстве).
  bool get hasClientCert => clientCertSha256 != null || clientCertAlias != null;

  /// Ящик [email] — ящик организации, закреплённый политикой.
  bool lockedAccount(String email) =>
      accountLocked && hasAccount && email.trim().toLowerCase() == accountEmail;

  /// Период синхронизации ящика с учётом [maxSyncDays] (0 — «вся почта»).
  int capSyncDays(int days) {
    final max = maxSyncDays;
    if (max == null) return days;
    return days <= 0 || days > max ? max : days;
  }

  /// Пауза до блокировки после бездействия: меньшая из политики Exchange
  /// ([exchange], null — нет) и [pinTimeoutMinutes].
  Duration? idleTimeout(Duration? exchange) {
    final m = pinTimeoutMinutes;
    final mdm = m == null ? null : Duration(minutes: m);
    if (mdm == null) return exchange;
    if (exchange == null) return mdm;
    return exchange < mdm ? exchange : mdm;
  }

  /// Организация задала хоть что-то.
  bool get isManaged => this != none;

  /// Ящик настроен организацией (вход заполнен заранее).
  bool get hasAccount => (accountEmail ?? '').contains('@');

  bool blocks(ManagedRule r) => switch (r) {
        ManagedRule.share => blockShare,
        ManagedRule.openIn => blockOpenIn,
        ManagedRule.copy => blockCopy,
        ManagedRule.attachments => blockAttachmentDownload,
        ManagedRule.certTrust => !allowUserCertTrust,
        ManagedRule.deviceContacts => blockDeviceContacts,
        ManagedRule.deviceCalendar => blockDeviceCalendar,
      };

  /// Можно ли добавить ящик [email].
  bool allowsAccount(String email) {
    if (allowedDomains.isEmpty) return true;
    return _onDomain(email, allowedDomains);
  }

  // ── Разбор: значения из Bundle (Android) и plist (iOS) ──

  /// Отпечаток SHA-256 (hex) содержимого base64; неверный base64 — от строки.
  static String _sha256B64(String b64) {
    List<int> bytes;
    try {
      bytes = base64.decode(b64);
    } catch (_) {
      bytes = utf8.encode(b64);
    }
    return sha256.convert(bytes).toString();
  }

  static String? _str(Object? v) {
    if (v == null) return null;
    final s = '$v'.trim();
    return s.isEmpty ? null : s;
  }

  static bool _bool(Object? v) {
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = '${v ?? ''}'.trim().toLowerCase();
    return s == 'true' || s == '1' || s == 'yes' || s == 'да' || s == 'on';
  }

  static int? _int(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse('${v ?? ''}'.trim());
  }

  static List<String> _domains(Object? v) {
    final parts = v is List ? [for (final x in v) '$x'] : '${v ?? ''}'.split(RegExp(r'[,;\s]+'));
    return [
      for (final p in parts)
        if (p.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase().contains('.'))
          p.trim().replaceFirst(RegExp(r'^@'), '').toLowerCase(),
    ];
  }

  /// Протокол ящика: exchange — ActiveSync или EWS (какой — приложение
  /// выбирает само, как при обычном входе), imap — IMAP/SMTP.
  static String? _protocol(String? v) => switch (v) {
        'exchange' || 'eas' || 'ews' => 'exchange',
        'imap' => 'imap',
        'auto' => 'auto',
        _ => null,
      };

  factory ManagedPolicy.fromMap(Map<Object?, Object?>? m) {
    if (m == null || m.isEmpty) return none;
    Object? v(String k) => m[k];
    final proto = _str(v(ManagedKeys.accountProtocol))?.toLowerCase();
    final pin = _int(v(ManagedKeys.minPinLength));
    // Сертификат клиента: base64 без пробелов и переносов (консоли MDM
    // переносят длинные строки).
    final p12 = _str(v(ManagedKeys.clientCertPkcs12))?.replaceAll(RegExp(r'\s+'), '');
    return ManagedPolicy(
      orgName: _str(v(ManagedKeys.orgName)),
      supportContact: _str(v(ManagedKeys.supportContact)),
      accountEmail: _str(v(ManagedKeys.accountEmail))?.toLowerCase(),
      accountProtocol: _protocol(proto),
      accountServer: _str(v(ManagedKeys.accountServer)),
      accountUsername: _str(v(ManagedKeys.accountUsername)),
      accountDomain: _str(v(ManagedKeys.accountDomain)),
      imapServer: _str(v(ManagedKeys.imapServer)),
      imapPort: _int(v(ManagedKeys.imapPort)),
      smtpServer: _str(v(ManagedKeys.smtpServer)),
      smtpPort: _int(v(ManagedKeys.smtpPort)),
      allowedDomains: _domains(v(ManagedKeys.allowedDomains)),
      requireAppLock: _bool(v(ManagedKeys.requireAppLock)),
      minPinLength: (pin ?? 4).clamp(4, 6),
      blockScreenshots: _bool(v(ManagedKeys.blockScreenshots)),
      blockShare: _bool(v(ManagedKeys.blockShare)),
      blockOpenIn: _bool(v(ManagedKeys.blockOpenIn)),
      blockCopy: _bool(v(ManagedKeys.blockCopy)),
      hideNotificationContent: _bool(v(ManagedKeys.hideNotificationContent)),
      blockWeather: _bool(v(ManagedKeys.blockWeather)) || _bool(v(ManagedKeys.blockExternalServices)),
      maxSyncDays: switch (_int(v(ManagedKeys.maxSyncDays))) { final d? when d > 0 => d.clamp(1, 3650), _ => null },
      blockAttachmentDownload: _bool(v(ManagedKeys.blockAttachmentDownload)),
      pinTimeoutMinutes: switch (_int(v(ManagedKeys.pinTimeoutMinutes))) { final m? when m > 0 => m.clamp(1, 60), _ => null },
      // Ключа нет — можно (как без MDM).
      allowBiometrics: v(ManagedKeys.allowBiometrics) == null || _bool(v(ManagedKeys.allowBiometrics)),
      blockExternalServices: _bool(v(ManagedKeys.blockExternalServices)),
      accountLocked: _bool(v(ManagedKeys.accountLocked)),
      accountTransport: switch (_str(v(ManagedKeys.accountTransport))?.toLowerCase()) {
        'eas' || 'activesync' => 'eas',
        'ews' => 'ews',
        _ => null,
      },
      requireTls: _bool(v(ManagedKeys.requireTls)),
      trustedCaPem: _str(v(ManagedKeys.trustedCaPem)),
      allowUserCertTrust: v(ManagedKeys.allowUserCertTrust) == null || _bool(v(ManagedKeys.allowUserCertTrust)),
      blockDeviceContacts: _bool(v(ManagedKeys.blockDeviceContacts)),
      blockDeviceCalendar: _bool(v(ManagedKeys.blockDeviceCalendar)),
      httpProxy: _str(v(ManagedKeys.httpProxy)),
      proxyBypass: _str(v(ManagedKeys.proxyBypass)),
      pacUrl: _str(v(ManagedKeys.pacUrl)),
      clientCertPkcs12: p12,
      clientCertPassword: p12 == null ? null : (v(ManagedKeys.clientCertPassword)?.toString() ?? ''),
      clientCertDomains: _str(v(ManagedKeys.clientCertDomains)),
      clientCertSha256: p12 != null ? _sha256B64(p12) : _str(v(ManagedKeys.clientCertSha256)),
      clientCertAlias: _str(v(ManagedKeys.clientCertAlias)),
      dictation: switch (_str(v(ManagedKeys.dictationMode))?.toLowerCase()) {
        'off' => ManagedDictation.off,
        'device' => ManagedDictation.device,
        // Непонятное значение — строже, а не свободнее.
        final m? when m != 'user' => ManagedDictation.device,
        _ => _bool(v(ManagedKeys.blockExternalServices)) ? ManagedDictation.device : ManagedDictation.user,
      },
      requireSmimeSign: _bool(v(ManagedKeys.requireSmimeSign)),
      requireSmimeEncrypt: _bool(v(ManagedKeys.requireSmimeEncrypt)),
      smimeCaPem: _str(v(ManagedKeys.smimeCaPem)),
      requireDlp: _bool(v(ManagedKeys.requireDlp)),
      internalDomains: _domains(v(ManagedKeys.internalDomains)),
      wipeAccount: _bool(v(ManagedKeys.wipeAccount)),
    );
  }

  Map<String, Object?> toJson() => {
        if (orgName != null) ManagedKeys.orgName: orgName,
        if (supportContact != null) ManagedKeys.supportContact: supportContact,
        if (accountEmail != null) ManagedKeys.accountEmail: accountEmail,
        if (accountProtocol != null) ManagedKeys.accountProtocol: accountProtocol,
        if (accountServer != null) ManagedKeys.accountServer: accountServer,
        if (accountUsername != null) ManagedKeys.accountUsername: accountUsername,
        if (accountDomain != null) ManagedKeys.accountDomain: accountDomain,
        if (imapServer != null) ManagedKeys.imapServer: imapServer,
        if (imapPort != null) ManagedKeys.imapPort: imapPort,
        if (smtpServer != null) ManagedKeys.smtpServer: smtpServer,
        if (smtpPort != null) ManagedKeys.smtpPort: smtpPort,
        if (allowedDomains.isNotEmpty) ManagedKeys.allowedDomains: allowedDomains.join(','),
        if (requireAppLock) ManagedKeys.requireAppLock: true,
        if (minPinLength != 4) ManagedKeys.minPinLength: minPinLength,
        if (blockScreenshots) ManagedKeys.blockScreenshots: true,
        if (blockShare) ManagedKeys.blockShare: true,
        if (blockOpenIn) ManagedKeys.blockOpenIn: true,
        if (blockCopy) ManagedKeys.blockCopy: true,
        if (hideNotificationContent) ManagedKeys.hideNotificationContent: true,
        if (blockWeather) ManagedKeys.blockWeather: true,
        if (maxSyncDays != null) ManagedKeys.maxSyncDays: maxSyncDays,
        if (blockAttachmentDownload) ManagedKeys.blockAttachmentDownload: true,
        if (pinTimeoutMinutes != null) ManagedKeys.pinTimeoutMinutes: pinTimeoutMinutes,
        if (!allowBiometrics) ManagedKeys.allowBiometrics: false,
        if (blockExternalServices) ManagedKeys.blockExternalServices: true,
        if (accountLocked) ManagedKeys.accountLocked: true,
        if (accountTransport != null) ManagedKeys.accountTransport: accountTransport,
        if (requireTls) ManagedKeys.requireTls: true,
        if (trustedCaPem != null) ManagedKeys.trustedCaPem: trustedCaPem,
        if (!allowUserCertTrust) ManagedKeys.allowUserCertTrust: false,
        if (blockDeviceContacts) ManagedKeys.blockDeviceContacts: true,
        if (blockDeviceCalendar) ManagedKeys.blockDeviceCalendar: true,
        if (httpProxy != null) ManagedKeys.httpProxy: httpProxy,
        if (proxyBypass != null) ManagedKeys.proxyBypass: proxyBypass,
        if (pacUrl != null) ManagedKeys.pacUrl: pacUrl,
        if (clientCertDomains != null) ManagedKeys.clientCertDomains: clientCertDomains,
        if (clientCertSha256 != null) ManagedKeys.clientCertSha256: clientCertSha256,
        if (clientCertAlias != null) ManagedKeys.clientCertAlias: clientCertAlias,
        if (dictation != ManagedDictation.user) ManagedKeys.dictationMode: dictation.name,
        if (requireSmimeSign) ManagedKeys.requireSmimeSign: true,
        if (requireSmimeEncrypt) ManagedKeys.requireSmimeEncrypt: true,
        if (smimeCaPem != null) ManagedKeys.smimeCaPem: smimeCaPem,
        if (requireDlp) ManagedKeys.requireDlp: true,
        if (internalDomains.isNotEmpty) ManagedKeys.internalDomains: internalDomains.join(','),
        if (wipeAccount) ManagedKeys.wipeAccount: true,
      };

  @override
  bool operator ==(Object other) =>
      other is ManagedPolicy && mapEquals(other.toJson(), toJson());

  @override
  int get hashCode => Object.hashAll(toJson().entries.map((e) => Object.hash(e.key, e.value)));

  // ── Копия в prefs: фон, уведомления, первый кадр ──

  static const prefKey = 'mdm_policy_v1';

  static ManagedPolicy fromPrefs(SharedPreferences? p) {
    final raw = p?.getString(prefKey);
    if (raw == null || raw.isEmpty) return none;
    try {
      return ManagedPolicy.fromMap(jsonDecode(raw) as Map<String, Object?>);
    } catch (_) {
      return none;
    }
  }

  /// Нынешняя политика — для кода без дерева виджетов (открыть файл,
  /// «Поделиться»). Обновляет [ManagedPolicyNotifier].
  static ManagedPolicy current = none;

  /// Список разрешённых доменов изменился (план 08.11.2026 п. 1): список
  /// ящиков перечитывается — `allowed_domains` действует и на добавленные.
  static final allowedDomainsChanged = ValueNotifier<int>(0);

  /// Действие запрещено политикой: строка «Запрещено организацией» вверху
  /// экрана; true — действие не выполнять.
  static bool deny(ManagedRule rule) {
    if (!current.blocks(rule)) return false;
    AppLogger.info('MDM: действие запрещено политикой (${rule.name})');
    unawaited(_showDenied());
    return true;
  }

  static String _lang = PlatformDispatcher.instance.locale.languageCode;

  /// Язык приложения — для строки запрета без дерева виджетов.
  static set language(String code) => _lang = code;

  static Future<void> _showDenied() async {
    try {
      final l10n = await AppLocalizations.load(_lang);
      showInlineError(l10n.tr('mdmBlocked'));
    } catch (_) {}
  }
}

/// Чтение управляемых настроек у натива и слежение за изменениями.
class ManagedConfigService {
  ManagedConfigService(this._prefs);

  final SharedPreferences _prefs;
  static const _channel = MethodChannel('ogneliss/mdm');

  static bool get supported => debugSupported ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  /// Для тестов: считать платформу поддерживающей MDM.
  @visibleForTesting
  static bool? debugSupported;

  /// Настройки, как их прислал MDM (до разбора) — для отчёта консоли
  /// (managed_feedback.dart): там видно и нераспознанные значения.
  static Map<Object?, Object?> lastRaw = const {};

  /// Политика из MDM (сейчас); копия — в prefs.
  Future<ManagedPolicy> load() async {
    if (!supported) return _store(ManagedPolicy.none);
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('get');
      lastRaw = raw ?? const {};
      return _store(ManagedPolicy.fromMap(raw));
    } on MissingPluginException {
      return ManagedPolicy.fromPrefs(_prefs);
    } catch (e) {
      AppLogger.warning('MDM: настройки организации не прочитаны: $e');
      return ManagedPolicy.fromPrefs(_prefs);
    }
  }

  ManagedPolicy _store(ManagedPolicy p) {
    final prev = ManagedPolicy.fromPrefs(_prefs);
    if (p != prev) {
      if (p.isManaged) {
        unawaited(_prefs.setString(ManagedPolicy.prefKey, jsonEncode(p.toJson())));
        AppLogger.info('MDM: политика организации — ${p.toJson().keys.join(', ')}');
      } else {
        unawaited(_prefs.remove(ManagedPolicy.prefKey));
        if (prev.isManaged) AppLogger.info('MDM: политика организации снята');
      }
    }
    return p;
  }

  /// Натив сообщает об изменении настроек (MDM прислал новые).
  void listen(void Function() onChanged) {
    if (!supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') onChanged();
      return null;
    });
  }

  /// Запрет снимков экрана (Android — FLAG_SECURE окна; iPhone такого
  /// запрета не даёт — там заслонка в списке недавних приложений).
  static Future<void> setSecureWindow(bool on) => secureFor('mdm', on);

  /// Причины запрета снимков: организация (MDM) и PIN приложения
  /// (08.11.2026, аудит безопасности: с PIN почта была видна в списке
  /// недавних приложений). Запрет действует, пока есть хоть одна причина.
  static final Set<String> _secureReasons = {};

  static Future<void> secureFor(String reason, bool on) async {
    final before = _secureReasons.isNotEmpty;
    if (on) {
      _secureReasons.add(reason);
    } else {
      _secureReasons.remove(reason);
    }
    final now = _secureReasons.isNotEmpty;
    if (now == before || kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      await const MethodChannel('ogneliss/secure_window').invokeMethod<void>('setSecure', now);
    } catch (e) {
      AppLogger.debug('Запрет снимков экрана: $e');
    }
  }
}

class ManagedPolicyNotifier extends Notifier<ManagedPolicy> {
  late ManagedConfigService _svc;

  @override
  ManagedPolicy build() {
    final prefs = ref.watch(sharedPrefsProvider);
    _svc = ManagedConfigService(prefs);
    final cached = ManagedPolicy.fromPrefs(prefs);
    ManagedPolicy.current = cached;
    TrustedCaStore.instance?.applyPolicy(cached);
    unawaited(ClientCertStore.instance?.applyPolicy(cached));
    _svc.listen(() => unawaited(refresh()));
    unawaited(Future.microtask(refresh));
    return cached;
  }

  /// Запрет снимков уже выставлен окну (снимаем только свой).
  bool _secure = false;

  Future<void> refresh() async {
    final p = await _svc.load();
    final domainsChanged = !listEquals(ManagedPolicy.current.allowedDomains, p.allowedDomains);
    ManagedPolicy.current = p;
    // ЦС организации и право доверять сертификатам самому (2.2.0).
    TrustedCaStore.instance?.applyPolicy(p);
    // Сертификат клиента организации (2.6.5).
    await ClientCertStore.instance?.applyPolicy(p);
    if (domainsChanged) ManagedPolicy.allowedDomainsChanged.value++;
    if (p.blockScreenshots != _secure) {
      _secure = p.blockScreenshots;
      await ManagedConfigService.setSecureWindow(_secure);
    }
    if (p != state) state = p;
  }
}

final managedPolicyProvider = NotifierProvider<ManagedPolicyNotifier, ManagedPolicy>(ManagedPolicyNotifier.new);

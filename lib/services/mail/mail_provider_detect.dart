// lib/services/mail/mail_provider_detect.dart
// Почта по адресу (1.8.0, п. 6 плана: «адрес почты первым, тип ящика по
// домену»). Человек вводит только адрес — приложение само выбирает способ
// входа: Google, Microsoft и Яндекс — страница входа службы с уже
// подставленным адресом, Mail.ru и iCloud — пароль приложения, известные
// почтовые службы — IMAP с готовыми серверами, рабочая почта — Exchange.
//
// Известные домены узнаются сразу. Для остальных — короткая проверка без
// учётных данных (не дольше нескольких секунд):
//  · записи DNS домена (2.6.0) через DNS устройства (system_dns.dart): MX —
//    где лежит почта (Google Workspace, Яндекс 360, VK WorkMail, Microsoft
//    365, iCloud+), SRV по RFC 6186 — серверы IMAP и отправки, которые
//    опубликовал администратор (_imaps, _imap, _submissions, _submission),
//    и _autodiscover — Exchange;
//  · настройки почты на сервере самого домена (autoconfig —
//    autoconfig.<домен>/mail/config-v1.1.xml и
//    <домен>/.well-known/autoconfig/mail/config-v1.1.xml);
//  · имена в DNS устройства: autodiscover.<домен> (Exchange), imap.<домен>,
//    smtp.<домен>, mail.<домен>, узел почты Microsoft 365 для домена
//    (<домен-через-дефисы>.mail.protection.outlook.com).
// Адрес и домен не уходят посторонним службам — только DNS устройства и
// сервер самого домена. Узнать не удалось — Exchange с выбором «Другой
// способ» (приложение — прежде всего для рабочей почты).

import 'dart:async';
import 'dart:io' show InternetAddress;
import 'dart:math';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:mail_engine/mail_engine.dart' show asciiDomainOf;
import 'package:xml/xml.dart';

import '../../core/constants/app_constants.dart';
import '../../core/logging/app_logger.dart';
import '../../core/utils/mail_domains.dart' show sameOrgDomain;
import '../../data/models/account_model.dart' show EncryptionType;
import '../net/system_dns.dart';

/// Способ входа.
enum MailKind {
  /// Exchange (EWS и ActiveSync): пароль, сервер — автообнаружение.
  exchange,
  /// Google (Gmail и Google Workspace): страница входа Google.
  google,
  /// Microsoft (Outlook.com, Hotmail, Live, Microsoft 365): страница входа Microsoft.
  microsoft,
  /// Яндекс: страница входа Яндекса.
  yandex,
  /// Mail.ru: пароль для внешнего приложения.
  mailru,
  /// iCloud: пароль приложения Apple.
  icloud,
  /// Любая другая почта по IMAP и SMTP.
  imap,
}

/// Серверы IMAP и SMTP.
class ImapPreset {
  final String imapHost;
  final int imapPort;
  final EncryptionType imapEncryption;
  final String smtpHost;
  final int smtpPort;
  final EncryptionType smtpEncryption;

  const ImapPreset({
    required this.imapHost,
    required this.imapPort,
    required this.imapEncryption,
    required this.smtpHost,
    required this.smtpPort,
    required this.smtpEncryption,
  });

  /// Шифрование по стандартному порту. Без шифрования не бывает никогда: так
  /// подключаться решает только человек и только вручную.
  static EncryptionType imapEncryptionFor(int port) =>
      port == 143 ? EncryptionType.starttls : EncryptionType.ssl;
  static EncryptionType smtpEncryptionFor(int port) =>
      port == 465 ? EncryptionType.ssl : EncryptionType.starttls;

  /// Из таблицы известных служб ([AppConstants.imapServers]).
  static ImapPreset? fromTable(Map<String, dynamic>? cfg) {
    if (cfg == null) return null;
    final imap = cfg['imap'] as String?;
    final smtp = cfg['smtp'] as String?;
    if (imap == null || smtp == null) return null;
    final ip = (cfg['imapPort'] as int?) ?? 993;
    final sp = (cfg['smtpPort'] as int?) ?? 587;
    return ImapPreset(
      imapHost: imap,
      imapPort: ip,
      imapEncryption: imapEncryptionFor(ip),
      smtpHost: smtp,
      smtpPort: sp,
      smtpEncryption: smtpEncryptionFor(sp),
    );
  }

  @override
  String toString() => 'IMAP $imapHost:$imapPort ${imapEncryption.name}, SMTP $smtpHost:$smtpPort ${smtpEncryption.name}';
}

/// Откуда узнали серверы IMAP и SMTP.
enum ServerSource {
  /// Файл настроек на сервере домена (autoconfig).
  domainFile,

  /// Записи SRV в DNS (RFC 6186).
  dns,

  /// Имя imap.<домен> нашлось в DNS: никто его не объявлял, это догадка.
  name,
}

/// Вариант серверов IMAP и SMTP для адреса. Пароля здесь нет: он уходит только
/// на сервер, который выбрал человек.
class ServerOption {
  final ImapPreset preset;
  final ServerSource source;

  /// Можно войти, не показывая серверы: их объявил сам домен.
  final bool sure;

  const ServerOption(this.preset, this.source, {this.sure = true});

  @override
  String toString() => '$preset (${source.name}${sure ? '' : ', проверить'})';
}

/// Что узнали по адресу.
class MailGuess {
  final MailKind kind;

  /// Узнали уверенно (известный домен, настройки на сервере домена, узел
  /// Microsoft 365). Иначе — догадка: экран входа предлагает выбрать тип.
  final bool sure;

  /// Серверы IMAP и SMTP — и когда предлагается другой способ: человек может
  /// выбрать IMAP сам.
  final ImapPreset? imap;

  /// Все найденные варианты серверов, [imap] — первый из них.
  final List<ServerOption> servers;

  /// Серверы [imap] объявил сам домен; false — их стоит показать человеку.
  bool get imapSure => servers.isEmpty ? sure : servers.first.sure;

  /// Служба принимает только пароль приложения (Yahoo, AOL, iCloud,
  /// Mail.ru, QQ…) — подсказка у поля пароля.
  final bool appPassword;

  /// Домен — на Microsoft 365 (не Outlook.com): подпись «Microsoft 365».
  final bool microsoft365;

  const MailGuess(
    this.kind, {
    this.sure = true,
    this.imap,
    this.servers = const [],
    this.appPassword = false,
    this.microsoft365 = false,
  });

  /// То же решение с вариантами серверов.
  MailGuess withServers(List<ServerOption> options) => options.isEmpty
      ? this
      : MailGuess(kind,
          sure: sure,
          imap: options.first.preset,
          servers: options,
          appPassword: appPassword,
          microsoft365: microsoft365);

  @override
  String toString() => 'MailGuess(${kind.name}${sure ? '' : ', догадка'}${imap != null ? ', $imap' : ''}'
      '${appPassword ? ', пароль приложения' : ''}${microsoft365 ? ', Microsoft 365' : ''}'
      '${servers.length > 1 ? ', вариантов ${servers.length}' : ''})';
}

typedef HostResolver = Future<bool> Function(String host);
typedef TextFetcher = Future<String?> Function(Uri url);

class MailProviderDetect {
  MailProviderDetect._();

  static const _google = {'gmail.com', 'googlemail.com'};
  static const _yandex = {
    'yandex.ru', 'ya.ru', 'yandex.com', 'yandex.by', 'yandex.kz', 'yandex.ua', 'yandex.uz', 'yandex.com.tr',
    'narod.ru',
  };
  static const _mailru = {'mail.ru', 'bk.ru', 'inbox.ru', 'list.ru', 'internet.ru'};
  static const _icloud = {'icloud.com', 'me.com', 'mac.com'};

  /// Outlook.com и его старые домены: outlook.com, hotmail.co.uk, live.fr,
  /// msn.com…
  static final _microsoft = RegExp(r'^(outlook|hotmail|live)\.(com|[a-z]{2}|co\.[a-z]{2}|com\.[a-z]{2})$');

  /// Службы, которые пускают сторонние программы только по паролю
  /// приложения.
  static const _appPasswordDomains = {
    'yahoo.com', 'ymail.com', 'rocketmail.com', 'aol.com', 'qq.com', 'foxmail.com',
    '163.com', '126.com', 'yeah.net', 'yahoo.co.jp', 'gmx.net', 'gmx.de', 'gmx.at', 'gmx.ch',
    'gmx.com', 'web.de',
  };

  /// Домен адреса (строчными, не латиница — как «xn--…» для DNS) или null.
  static String? domainOf(String email) {
    final e = asciiDomainOf(email.trim().toLowerCase());
    final at = e.lastIndexOf('@');
    if (at <= 0 || at == e.length - 1) return null;
    final d = e.substring(at + 1);
    if (!d.contains('.') || d.startsWith('.') || d.endsWith('.') || d.contains('..')) return null;
    if (!RegExp(r'^[a-z0-9.\-]+$').hasMatch(d)) return null;
    return d;
  }

  /// Известный домен — сразу, без сети. null — домен не известен.
  static MailGuess? byDomain(String email) {
    final d = domainOf(email);
    if (d == null) return null;
    if (_google.contains(d)) return const MailGuess(MailKind.google);
    if (_microsoft.hasMatch(d) || d == 'msn.com' || d == 'office365.com') return const MailGuess(MailKind.microsoft);
    if (_yandex.contains(d)) return const MailGuess(MailKind.yandex);
    if (_mailru.contains(d)) return const MailGuess(MailKind.mailru, appPassword: true);
    if (_icloud.contains(d)) return const MailGuess(MailKind.icloud, appPassword: true);
    final preset = ImapPreset.fromTable(AppConstants.imapServers[d]);
    if (preset != null) {
      return MailGuess(MailKind.imap,
          imap: preset, appPassword: _appPasswordDomains.contains(d) || d.startsWith('yahoo.'));
    }
    if (d.startsWith('yahoo.')) {
      return const MailGuess(MailKind.imap,
          appPassword: true,
          imap: ImapPreset(
            imapHost: 'imap.mail.yahoo.com',
            imapPort: 993,
            imapEncryption: EncryptionType.ssl,
            smtpHost: 'smtp.mail.yahoo.com',
            smtpPort: 465,
            smtpEncryption: EncryptionType.ssl,
          ));
    }
    return null;
  }

  /// Страница службы, где создают пароль приложения (null — не знаем).
  static String? appPasswordUrl(String email) {
    final d = domainOf(email);
    if (d == null) return null;
    if (_mailru.contains(d)) return 'https://account.mail.ru/user/2-step-auth/passwords/';
    if (_icloud.contains(d)) return 'https://account.apple.com/account/manage';
    if (_yandex.contains(d)) return 'https://id.yandex.ru/security/app-passwords';
    if (_google.contains(d)) return 'https://myaccount.google.com/apppasswords';
    if (d.startsWith('yahoo.') || d == 'ymail.com' || d == 'rocketmail.com') {
      return 'https://login.yahoo.com/account/security';
    }
    if (d == 'aol.com') return 'https://login.aol.com/account/security';
    return null;
  }

  /// Где у службы включают доступ почтовых программ (IMAP).
  static String? imapSettingsUrl(String email) {
    final d = domainOf(email);
    if (d == null) return null;
    if (_yandex.contains(d)) return 'https://mail.yandex.ru/#setup/client';
    if (_mailru.contains(d)) return 'https://e.mail.ru/settings/security';
    return null;
  }

  /// Узнать способ входа по адресу. Известный домен — сразу; иначе —
  /// проверка не дольше [timeout]. Ошибок не бросает: не узнали — Exchange
  /// с `sure: false`. [resolve] и [fetch] — подмена сети в тестах.
  @visibleForTesting
  static Future<MailGuess> Function(String email)? debugDetect;

  static Future<MailGuess> detect(
    String email, {
    Duration timeout = const Duration(seconds: 5),
    HostResolver? resolve,
    TextFetcher? fetch,
    DnsLookup? dns,
  }) async {
    if (debugDetect case final f?) return f(email);
    final known = byDomain(email);
    if (known != null) return known;
    final d = domainOf(email);
    if (d == null || (kIsWeb && resolve == null)) return const MailGuess(MailKind.exchange, sure: false);
    final res = resolve ?? _resolve;
    final get = fetch ?? _fetch;
    // В тестах с подменой сети и без подмены DNS — без записей DNS.
    final look = dns ?? (resolve == null ? SystemDns.lookup : _noDns);
    try {
      return await _probe(d, res, get, look).timeout(timeout,
          onTimeout: () => const MailGuess(MailKind.exchange, sure: false));
    } catch (e) {
      AppLogger.info('Почта по адресу: проверка $d не удалась — $e');
      return const MailGuess(MailKind.exchange, sure: false);
    }
  }

  static Future<List<List<DnsRecord>?>> _noDns(List<DnsQuestion> q) async => List.filled(q.length, null);

  static Future<MailGuess> _probe(String d, HostResolver res, TextFetcher get, DnsLookup dns) async {
    Future<List<List<DnsRecord>?>> records() async {
      final q = [
        DnsQuestion(d, DnsType.mx),
        DnsQuestion('_imaps._tcp.$d', DnsType.srv),
        DnsQuestion('_imap._tcp.$d', DnsType.srv),
        DnsQuestion('_submissions._tcp.$d', DnsType.srv),
        DnsQuestion('_submission._tcp.$d', DnsType.srv),
        DnsQuestion('_autodiscover._tcp.$d', DnsType.srv),
      ];
      try {
        return await dns(q).timeout(const Duration(seconds: 4), onTimeout: () => List.filled(q.length, null));
      } catch (_) {
        return List.filled(q.length, null);
      }
    }

    Future<bool> safe(String host) async {
      try {
        return await res(host).timeout(const Duration(seconds: 3), onTimeout: () => false);
      } catch (_) {
        return false;
      }
    }

    final dashed = d.replaceAll('.', '-');
    final undashed = d.replaceAll('-', '').replaceAll('.', '-');
    // Случайное имя в той же зоне: если оно тоже находится, зона отвечает
    // на любые имена и узел Microsoft 365 ничего не доказывает.
    final probe = 'ogn${Random().nextInt(1 << 30).toRadixString(36)}-check';
    final results = await Future.wait<Object?>([
      records(),
      autoconfig(d, get),
      safe('autodiscover.$d'),
      safe('imap.$d'),
      safe('smtp.$d'),
      safe('mail.$d'),
      safe('$dashed.mail.protection.outlook.com'),
      if (undashed != dashed) safe('$undashed.mail.protection.outlook.com') else Future.value(false),
      safe('$probe.mail.protection.outlook.com'),
    ]);
    final rec = results[0] as List<List<DnsRecord>?>;
    final cfg = results[1] as ImapPreset?;
    final autodiscover = results[2] as bool;
    final imap = results[3] as bool;
    final smtp = results[4] as bool;
    final mail = results[5] as bool;
    final m365 = ((results[6] as bool) || (results[7] as bool)) && !(results[8] as bool);
    final guess = decide(
      domain: d,
      mx: SystemDns.mxHosts(rec[0] ?? const []),
      srv: presetsFromSrv(
        imaps: SystemDns.srvInOrder(rec[1]),
        imap: SystemDns.srvInOrder(rec[2]),
        submissions: SystemDns.bestSrv(rec[3]),
        submission: SystemDns.bestSrv(rec[4]),
        smtpFallback: smtp ? 'smtp.$d' : (mail ? 'mail.$d' : null),
      ),
      autoconfig: cfg,
      autodiscover: autodiscover || SystemDns.bestSrv(rec[5]) != null,
      imap: imap,
      smtp: smtp,
      mail: mail,
      microsoft365: m365,
    );
    AppLogger.info('Почта по адресу: $d → $guess');
    return guess;
  }

  /// Решение по результатам проверки (отдельно — для тестов): способ входа и
  /// все найденные серверы IMAP. Серверы остаются при любом способе: MX ведёт
  /// на фильтр спама, autodiscover — на другой продукт, а почта — на своём
  /// IMAP, и выбрать его человек должен с верными адресами (A3, 01.01.2027).
  @visibleForTesting
  static MailGuess decide({
    required String domain,
    List<String> mx = const [],
    List<ImapPreset> srv = const [],
    ImapPreset? autoconfig,
    bool autodiscover = false,
    bool imap = false,
    bool smtp = false,
    bool mail = false,
    bool microsoft365 = false,
  }) {
    final smtpName = smtp ? 'smtp.$domain' : (mail ? 'mail.$domain' : null);
    // В файле настроек есть IMAP, но нет отправки — сервер отправки из SRV
    // или по имени: человек должен его проверить.
    var file = autoconfig;
    final fileFull = file != null && file.smtpHost.isNotEmpty;
    if (file != null && !fileFull) {
      final s = srv.firstOrNull;
      file = ImapPreset(
        imapHost: file.imapHost,
        imapPort: file.imapPort,
        imapEncryption: file.imapEncryption,
        smtpHost: s?.smtpHost ?? smtpName ?? file.imapHost,
        smtpPort: s?.smtpPort ?? 587,
        smtpEncryption: s?.smtpEncryption ?? EncryptionType.starttls,
      );
    }
    final options = <ServerOption>[];
    void add(ImapPreset p, ServerSource source, {required bool sure}) {
      if (options.any((o) => o.preset.imapHost == p.imapHost && o.preset.imapPort == p.imapPort)) return;
      options.add(ServerOption(p, source, sure: sure));
    }

    if (file != null) add(file, ServerSource.domainFile, sure: fileFull);
    for (final p in srv) {
      // Записи SRV не подписаны: в чужой сети их могут подменить и увести
      // пароль на чужой сервер с настоящим сертификатом (RFC 6186, раздел 6).
      // Сервер вне домена адреса — не «уверенно»: серверы показаны человеку
      // в «Расширенных настройках» до входа.
      add(p, ServerSource.dns, sure: sameOrgDomain(p.imapHost, domain) && sameOrgDomain(p.smtpHost, domain));
    }
    if (imap) {
      add(
          ImapPreset(
            imapHost: 'imap.$domain',
            imapPort: 993,
            imapEncryption: EncryptionType.ssl,
            smtpHost: smtpName ?? 'imap.$domain',
            smtpPort: 587,
            smtpEncryption: EncryptionType.starttls,
          ),
          ServerSource.name,
          sure: false);
    }
    return _method(
      options: options,
      mx: mx,
      autoconfig: file,
      published: srv.isNotEmpty,
      autodiscover: autodiscover,
      microsoft365: microsoft365,
    ).withServers(options);
  }

  static MailGuess _method({
    required List<ServerOption> options,
    required List<String> mx,
    required ImapPreset? autoconfig,
    required bool published,
    required bool autodiscover,
    required bool microsoft365,
  }) {
    // Почта домена лежит у известной службы (MX): вход через неё.
    final byMx = kindByMx(mx);
    if (byMx != null) return byMx;
    // Почта домена — у Microsoft 365: вход через Microsoft.
    if (microsoft365) return const MailGuess(MailKind.microsoft, microsoft365: true);
    // Сервер домена сам сообщил настройки IMAP.
    if (autoconfig != null) {
      // Gmail и Яндекс на своём домене публикуют свои серверы — вход
      // через страницу службы надёжнее пароля.
      final h = autoconfig.imapHost.toLowerCase();
      if (h.endsWith('.gmail.com') || h.endsWith('.googlemail.com')) return const MailGuess(MailKind.google);
      if (h.endsWith('.yandex.ru') || h.endsWith('.yandex.com') || h.endsWith('.yandex.net')) {
        return const MailGuess(MailKind.yandex);
      }
      if (h.endsWith('.office365.com') || h.endsWith('.outlook.com')) {
        return const MailGuess(MailKind.microsoft, microsoft365: true);
      }
      return MailGuess(MailKind.imap, sure: options.first.sure);
    }
    // Администратор опубликовал серверы IMAP (SRV, RFC 6186). Если есть и
    // autodiscover (Exchange с IMAP) — Exchange, а серверы IMAP — в запасе
    // (сборка без Exchange и переключатель «Exchange | IMAP»).
    if (published) {
      return autodiscover
          ? const MailGuess(MailKind.exchange)
          : MailGuess(MailKind.imap, sure: options.first.sure);
    }
    // Есть autodiscover — почти наверняка Exchange.
    if (autodiscover) return const MailGuess(MailKind.exchange);
    // Есть imap.<домен> — IMAP; SMTP — smtp.<домен> или тот же узел.
    if (options.isNotEmpty) return const MailGuess(MailKind.imap, sure: false);
    // mail.<домен> есть у Exchange (Outlook в браузере) и у IMAP — не знаем.
    return const MailGuess(MailKind.exchange, sure: false);
  }

  /// Служба по узлам MX (по предпочтению — первый узнанный): Google
  /// Workspace, Яндекс 360, VK WorkMail (Mail.ru), Microsoft 365, iCloud+.
  /// null — почта на своём сервере организации или у неизвестной службы.
  @visibleForTesting
  static MailGuess? kindByMx(List<String> mx) {
    bool under(String h, String zone) => h == zone || h.endsWith('.$zone');
    for (final raw in mx.take(3)) {
      final h = raw.toLowerCase().replaceAll(RegExp(r'\.$'), '');
      if (under(h, 'google.com') || under(h, 'googlemail.com')) return const MailGuess(MailKind.google);
      if (under(h, 'yandex.net') || under(h, 'yandex.ru')) return const MailGuess(MailKind.yandex);
      if (under(h, 'mail.ru')) return const MailGuess(MailKind.mailru, appPassword: true);
      if (under(h, 'protection.outlook.com') || under(h, 'outlook.com')) {
        return const MailGuess(MailKind.microsoft, microsoft365: true);
      }
      if (under(h, 'icloud.com')) return const MailGuess(MailKind.icloud, appPassword: true);
    }
    return null;
  }

  /// Серверы из записей SRV (RFC 6186), лучшие — первыми: IMAP — _imaps
  /// (SSL), затем _imap (STARTTLS); отправка — _submissions (SSL), иначе
  /// _submission (STARTTLS), иначе [smtpFallback] или сервер IMAP на 587.
  /// Пусто — IMAP не опубликован.
  @visibleForTesting
  static List<ImapPreset> presetsFromSrv({
    List<DnsRecord> imaps = const [],
    List<DnsRecord> imap = const [],
    DnsRecord? submissions,
    DnsRecord? submission,
    String? smtpFallback,
  }) {
    final s = submissions ?? submission;
    ImapPreset of(DnsRecord i, EncryptionType enc) => ImapPreset(
          imapHost: i.target.toLowerCase(),
          imapPort: i.port,
          imapEncryption: enc,
          smtpHost: s?.target.toLowerCase() ?? smtpFallback ?? i.target.toLowerCase(),
          smtpPort: s?.port ?? 587,
          smtpEncryption:
              submissions != null || s?.port == 465 ? EncryptionType.ssl : EncryptionType.starttls,
        );
    return [
      for (final r in imaps.take(3)) of(r, EncryptionType.ssl),
      for (final r in imap.take(3)) of(r, EncryptionType.starttls),
    ];
  }

  /// Настройки IMAP с сервера домена (формат autoconfig Thunderbird).
  @visibleForTesting
  static Future<ImapPreset?> autoconfig(String domain, TextFetcher get) async {
    final urls = [
      Uri.parse('https://autoconfig.$domain/mail/config-v1.1.xml'),
      Uri.parse('https://$domain/.well-known/autoconfig/mail/config-v1.1.xml'),
    ];
    // Оба адреса сразу: сервер, который молчит, занимал 4 секунды на каждый —
    // общий срок проверки выходил, и пропадало всё, что уже ответил DNS.
    Future<ImapPreset?> one(Uri u) async {
      try {
        final body = await get(u).timeout(const Duration(seconds: 4), onTimeout: () => null);
        return body == null || body.isEmpty ? null : parseAutoconfig(body, domain);
      } catch (_) {
        return null; // Нет сервера, нет сертификата, не XML.
      }
    }

    final found = await Future.wait(urls.map(one));
    return found[0] ?? found[1];
  }

  /// Разбор config-v1.1.xml: первый сервер IMAP и первый SMTP. Отправки в
  /// файле нет или она записана с ошибкой — [ImapPreset.smtpHost] пуст.
  @visibleForTesting
  static ImapPreset? parseAutoconfig(String xml, String domain) {
    final XmlDocument doc;
    try {
      doc = XmlDocument.parse(xml);
    } catch (_) {
      return null;
    }
    String sub(String v) => v
        .replaceAll('%EMAILDOMAIN%', domain)
        .replaceAll('%EMAILLOCALPART%', '')
        .trim()
        .toLowerCase();
    XmlElement? server(String tag, String type) {
      for (final e in doc.findAllElements(tag)) {
        if ((e.getAttribute('type') ?? '').toLowerCase() == type) return e;
      }
      return null;
    }

    String? text(XmlElement e, String name) {
      final n = e.findElements(name).firstOrNull;
      final t = n?.innerText.trim();
      return (t == null || t.isEmpty) ? null : t;
    }

    EncryptionType enc(String? socket, EncryptionType fallback) => switch ((socket ?? '').toUpperCase()) {
          'SSL' => EncryptionType.ssl,
          'STARTTLS' => EncryptionType.starttls,
          // «PLAIN» из файла настроек домена — не повод отправить пароль
          // открытым текстом: пробуем STARTTLS.
          'PLAIN' => EncryptionType.starttls,
          _ => fallback,
        };

    final inc = server('incomingServer', 'imap');
    final out = server('outgoingServer', 'smtp');
    if (inc == null) return null;
    final ih = text(inc, 'hostname');
    final oh = out == null ? null : text(out, 'hostname');
    if (ih == null) return null;
    final ip = int.tryParse(text(inc, 'port') ?? '') ?? 993;
    final op = int.tryParse((out == null ? null : text(out, 'port')) ?? '') ?? 587;
    final imapHost = sub(ih);
    final smtpHost = oh == null ? '' : sub(oh);
    final hostOk = RegExp(r'^[a-z0-9.\-]+$');
    bool portOk(int p) => p > 0 && p < 65536;
    if (!hostOk.hasMatch(imapHost) || !portOk(ip)) return null;
    final smtpOk = hostOk.hasMatch(smtpHost) && portOk(op);
    return ImapPreset(
      imapHost: imapHost,
      imapPort: ip,
      imapEncryption: enc(text(inc, 'socketType'), ImapPreset.imapEncryptionFor(ip)),
      smtpHost: smtpOk ? smtpHost : '',
      smtpPort: smtpOk ? op : 587,
      smtpEncryption: smtpOk
          ? enc(text(out!, 'socketType'), ImapPreset.smtpEncryptionFor(op))
          : EncryptionType.starttls,
    );
  }

  static Future<bool> _resolve(String host) async {
    final r = await InternetAddress.lookup(host);
    return r.isNotEmpty;
  }

  static Future<String?> _fetch(Uri url) async {
    final client = http.Client();
    try {
      final r = await client.get(url, headers: const {'Accept': 'application/xml, text/xml'});
      if (r.statusCode != 200 || r.bodyBytes.length > 64 * 1024) return null;
      return r.body;
    } finally {
      client.close();
    }
  }
}

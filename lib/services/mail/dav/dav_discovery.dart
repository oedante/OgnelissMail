// lib/services/mail/dav/dav_discovery.dart
// Календарь и контакты рабочей почты по IMAP (2.6.0): где у организации
// CalDAV и CardDAV — по RFC 6764.
//
// Для почты на своём сервере организации (Nextcloud, SOGo, Zimbra, Kerio,
// Communigate, Radicale, Baïkal…) адрес календаря и контактов не известен
// заранее. Ищем так, как велит RFC 6764:
//  1. записи SRV _caldavs._tcp.<домен> / _carddavs._tcp.<домен> (DNS
//     устройства, system_dns.dart) и путь из TXT («path=/dav/»), иначе
//     /.well-known/caldav на найденном узле;
//  2. /.well-known/caldav (carddav) на сервере IMAP ящика, на mail.<домен>
//     и на самом домене.
// Сначала адрес проверяется без учётных данных (ответ DAV: 207, 401 после
// перенаправления с .well-known, заголовок DAV), и только потом — с
// логином и паролем ящика (principal пользователя). Пароль уходит лишь
// серверам домена организации (и серверу IMAP ящика), и только тем, что
// ответили как сервер DAV, — не сайту на чужом хостинге и не узлу из
// подменённой записи SRV.
// Серверы Ogneliss и посторонние службы не участвуют.
//
// Найденное хранится по ящику (AccountServices), у календаря и контактов —
// своё: нашлось одно — второе ищется дальше. Не дозвонились (нет VPN, другая
// сеть) — повтор через минуты, служба не нашлась — через неделю.

import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:mail_engine/mail_engine.dart' show AuthOrigins, ServiceState;

import '../../../core/logging/app_logger.dart';
import '../../../core/utils/mail_domains.dart' show isPublicMailDomain, mailDomainOf, sameOrgDomain;
import '../../../data/models/account_model.dart';
import '../../net/system_dns.dart';
import '../account_services.dart';
import 'dav_client.dart';
import 'dav_store.dart';

/// Итог поиска одной службы: адрес, если нашлась, и почему не нашлась.
typedef DavProbe = ({String? url, ServiceState state});

class DavDiscovery {
  DavDiscovery._();

  static final Set<String> _running = {};

  static String? calendarFor(AccountModel a) => AccountServices.endpoint(a, MailService.calendar);
  static String? contactsFor(AccountModel a) => AccountServices.endpoint(a, MailService.contacts);
  static bool has(AccountModel a) => calendarFor(a) != null || contactsFor(a) != null;

  @visibleForTesting
  static Future<void> put(AccountModel a, ({String? cal, String? card}) f) async {
    for (final (s, url) in [(MailService.calendar, f.cal), (MailService.contacts, f.card)]) {
      await AccountServices.found(a, s, url == null ? ServiceState.unknown : ServiceState.available, endpoint: url);
    }
  }

  /// Ящик IMAP с паролем, у которого календарь и контакты не известны по
  /// домену ([knownProvider] — провайдер по домену или null), — найти то,
  /// чего ещё нет и чему подошёл срок. [authorization] — заголовок входа
  /// (Basic с логином ящика). Ошибок не бросает.
  static Future<void> ensure(AccountModel account, String? knownProvider, Future<String?> Function() authorization,
      {DnsLookup? dns, http.Client? client}) async {
    await AccountServices.load();
    if (account.type != AccountType.imap || account.isOAuth || knownProvider != null) return;
    final due = {for (final s in MailService.values) if (AccountServices.due(account, s)) s};
    if (due.isEmpty || !_running.add(account.id)) return;
    try {
      // Сервер или логин ящика сменили: записи прежнего сервера — чужие.
      if (AccountServices.moved(account)) {
        await DavStore.forget(account.id,
            services: MailService.values.where((s) => AccountServices.own(account.id, s) == null));
      }
      final auth = await authorization();
      if (auth == null) return;
      final found = await discover(account, auth, services: due, dns: dns, client: client);
      for (final e in found.entries) {
        await AccountServices.found(account, e.key, e.value.state, endpoint: e.value.url);
      }
      AppLogger.info('Календарь и контакты рабочей почты: '
          '${[for (final e in found.entries) '${e.key.name} — ${e.value.state.name}'].join(', ')}');
    } catch (e) {
      AppLogger.info('Календарь и контакты рабочей почты: поиск не удался — $e');
    } finally {
      _running.remove(account.id);
    }
  }

  /// Узлы рабочей почты, которым можно отдать пароль ящика: найденный адрес
  /// [start], домен организации и сервер IMAP. Общедоступная почта (домен
  /// rambler.ru и подобные) — не организация: поддомены не в счёт.
  /// Свой сервер службы ([own]) — только он сам: узлы почты ни при чём.
  static AuthOrigins originsFor(AccountModel account, String start, {bool own = false}) {
    if (own) return AuthOrigins.of(start);
    final domain = mailDomainOf(account.email);
    return AuthOrigins.of(start,
        orgDomain: isPublicMailDomain(domain) ? null : domain, hosts: [?account.imapServer]);
  }

  /// Поиск [services] по RFC 6764 (см. описание файла) — независимо: своё
  /// время и свой итог у каждой.
  static Future<Map<MailService, DavProbe>> discover(AccountModel account, String authorization,
      {Set<MailService> services = const {MailService.calendar, MailService.contacts},
      DnsLookup? dns,
      http.Client? client,
      Duration timeout = const Duration(seconds: 40)}) async {
    const none = (url: null, state: ServiceState.unknown);
    final domain = mailDomainOf(account.email);
    if (domain.isEmpty) return {for (final s in services) s: none};
    final look = dns ?? SystemDns.lookup;
    final c = client ?? http.Client();
    try {
      final rec = await look([
        DnsQuestion('_caldavs._tcp.$domain', DnsType.srv),
        DnsQuestion('_caldavs._tcp.$domain', DnsType.txt),
        DnsQuestion('_carddavs._tcp.$domain', DnsType.srv),
        DnsQuestion('_carddavs._tcp.$domain', DnsType.txt),
      ]);
      final imapHost = (account.imapServer ?? '').trim().toLowerCase();
      Future<DavProbe> find(String kind, DnsRecord? srv, List<DnsRecord>? txt) async {
        // Записи SRV не подписаны (в чужой сети их могут подменить): узел
        // из SRV годится, только если он в домене организации или это сервер
        // IMAP ящика, — иначе пароль ушёл бы на чужой сервер.
        final srvHost = srv?.target.toLowerCase() ?? '';
        final srvOk = srv != null && (sameOrgDomain(srvHost, domain) || srvHost == imapHost);
        final candidates = <({String url, bool trusted})>[
          if (srvOk) (url: _srvUrl(srv, kind, _txtPath(txt)), trusted: true),
          if (imapHost.isNotEmpty) (url: 'https://$imapHost/.well-known/$kind', trusted: true),
          if ('mail.$domain' != imapHost) (url: 'https://mail.$domain/.well-known/$kind', trusted: false),
          (url: 'https://$domain/.well-known/$kind', trusted: false),
        ];
        // «Нет службы» — только если свои серверы организации ответили: сайт
        // домена отвечает отовсюду, а сервер календаря — может быть, за VPN.
        var silent = false, refused = false;
        for (final cand in candidates) {
          final start = await davStart(c, cand.url, domain: domain, trusted: cand.trusted, onSilent: () {
            if (cand.trusted) silent = true;
          });
          if (start == null) continue;
          final dav = DavClient(authorization, origins: originsFor(account, start), httpClient: c);
          if (await dav.principalOf(start) != null) return (url: start, state: ServiceState.available);
          if (dav.denied) refused = true;
          if (dav.unreachable) silent = true;
        }
        return (
          url: null,
          state: refused
              ? ServiceState.needsAuth
              : silent
                  ? ServiceState.unreachable
                  : ServiceState.unknown
        );
      }

      Future<DavProbe> limited(Future<DavProbe> f) =>
          f.timeout(timeout, onTimeout: () => (url: null, state: ServiceState.unreachable));
      final asked = services.toList();
      final got = await Future.wait([
        for (final s in asked)
          limited(switch (s) {
            MailService.calendar => find('caldav', SystemDns.bestSrv(rec[0]), rec[1]),
            MailService.contacts => find('carddav', SystemDns.bestSrv(rec[2]), rec[3]),
          }),
      ]);
      return {for (var i = 0; i < asked.length; i++) asked[i]: got[i]};
    } finally {
      if (client == null) c.close();
    }
  }

  static String _srvUrl(DnsRecord srv, String kind, String? path) {
    final host = srv.target.toLowerCase();
    final port = srv.port == 443 ? '' : ':${srv.port}';
    final p = (path == null || path.isEmpty) ? '/.well-known/$kind' : (path.startsWith('/') ? path : '/$path');
    return 'https://$host$port$p';
  }

  /// «path=/dav/» из TXT (RFC 6764, 4).
  static String? _txtPath(List<DnsRecord>? txt) {
    for (final t in txt ?? const <DnsRecord>[]) {
      final m = RegExp(r'(?:^|\s)path=(\S+)').firstMatch(t.target);
      if (m != null) return m.group(1);
    }
    return null;
  }

  /// Адрес начала DAV по [url] — без учётных данных: PROPFIND, переходы по
  /// перенаправлениям (только HTTPS и только в домене организации или на
  /// том же узле), ответ сервера DAV. [trusted] — узел, которому пароль и
  /// так доверен (сервер IMAP, запись SRV): там достаточно 401. null — не
  /// DAV; [onSilent] — узел не ответил или ответил ошибкой сервера.
  static Future<String?> davStart(http.Client c, String url,
      {required String domain, required bool trusted, void Function()? onSilent}) async {
    var u = Uri.tryParse(url);
    if (u == null || !AuthOrigins.isSafe(u)) return null;
    final firstHost = u.host;
    var redirected = false;
    for (var hop = 0; hop < 4; hop++) {
      final req = http.Request('PROPFIND', u!)
        ..followRedirects = false
        ..headers['Depth'] = '0'
        ..headers['Content-Type'] = 'application/xml; charset=utf-8'
        ..body = '<d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/></d:prop></d:propfind>';
      http.StreamedResponse r;
      try {
        r = await c.send(req).timeout(const Duration(seconds: 8));
      } catch (_) {
        onSilent?.call();
        return null;
      }
      final code = r.statusCode;
      unawaited(r.stream.drain<void>().catchError((_) {}));
      if (code >= 300 && code < 400) {
        final loc = r.headers['location'];
        if (loc == null) return null;
        final next = u.resolve(loc);
        final sameOrg = next.host == firstHost || sameOrgDomain(next.host, domain);
        if (!AuthOrigins.isSafe(next) || !sameOrg) return null;
        u = next;
        redirected = true;
        continue;
      }
      final dav = r.headers.containsKey('dav');
      if (code == 207 || (dav && (code == 401 || code == 200))) return u.toString();
      if (code == 401 && (trusted || redirected)) return u.toString();
      if (code >= 500) onSilent?.call();
      return null;
    }
    return null;
  }
}

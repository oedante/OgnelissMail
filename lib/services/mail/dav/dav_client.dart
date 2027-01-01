// lib/services/mail/dav/dav_client.dart
// Клиент CalDAV/CardDAV поверх HTTP (WebDAV: PROPFIND/REPORT). Заголовок
// авторизации готовит DavCredentials: «Bearer» (Google), «OAuth» (Яндекс),
// «Basic» с паролем приложения (Mail.ru, Yahoo, Яндекс без OAuth).
// Обнаружение коллекций (principal → home-set → collections) и выборка данных
// (calendar-data / address-data). Парсинг — ICalParser / VCardParser.

import 'dart:async' show TimeoutException;
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:http/http.dart' as http;
import 'package:mail_engine/mail_engine.dart' show AuthOrigins;
import 'package:xml/xml.dart';

import '../../../core/logging/app_logger.dart';

class DavClient {
  /// Полное значение заголовка Authorization.
  final String authorization;

  /// Кому её можно отдать: проверяется перед каждым запросом.
  final AuthOrigins origins;
  final http.Client _http;
  DavClient(this.authorization, {required this.origins, http.Client? httpClient})
      : _http = httpClient ?? http.Client();

  /// Логин или пароль не подошёл на первом же запросе: остальные с ними же
  /// сервер посчитал бы подбором и мог закрыть учётную запись. Хоть раз
  /// принят — отказ относится к одному разделу, остальные читаем.
  bool _unauthorized = false, _accepted = false;
  bool get _lockedOut => _unauthorized && !_accepted;

  /// Сервер отказал в доступе (401/403) хотя бы на одном запросе — обычно у
  /// токена нет scope календаря/контактов или API не включён в консоли.
  /// 404 сюда не относится: это неверный адрес, а не отказ, и прежде из-за
  /// него синхронизация замолкала на 6 часов.
  bool denied = false;

  /// Почему не удался последний запрос (null — удался).
  DavFailure? lastFailure;

  /// Код ответа последнего чтения или записи ресурса (0 — ответа нет).
  int lastStatus = 0;

  /// Ресурса на сервере точно нет — в отличие от «не удалось прочитать».
  bool get gone => lastStatus == 404 || lastStatus == 410;

  /// Последняя выгрузка раздела неполная: часть записей сервер назвал, но не
  /// отдал (207 с отказами внутри или «слишком много»). Чего в ней нет, на
  /// сервере может быть — удалять по ней нельзя.
  bool partial = false;

  /// Сервер назвал запись, но содержимое не отдал. 404 и 410 — её нет.
  static bool _withheld(List<XmlElement> els) {
    for (final e in els.where((e) => e.name.local == 'status')) {
      final code = int.tryParse(RegExp(r'\s(\d{3})(\s|$)').firstMatch(e.innerText.trim())?.group(1) ?? '');
      if (code != null && code >= 400 && code != 404 && code != 410) return true;
    }
    return false;
  }

  /// Последний запрос остался без ответа: истекло время или оборвалась связь.
  bool get unreachable => lastFailure == DavFailure.timeout || lastFailure == DavFailure.network;

  Map<String, String> _headers({int? depth, String contentType = 'application/xml; charset=utf-8'}) => {
        'Authorization': authorization,
        'Content-Type': contentType,
        if (depth != null) 'Depth': '$depth',
      };

  /// Сервер ответил, что ему сейчас не до нас (429, 5xx).
  bool _busy = false;

  /// Список разделов не получен: сервер промолчал или занят. Разделы тогда — запасные,
  /// остальные на сервере могут быть: удалять по ним и запоминать их нельзя.
  bool undiscovered = false;

  /// Можно ли идти по адресу с авторизацией. Адреса коллекций приходят от
  /// сервера и хранятся на устройстве: только HTTPS (1.8.13) и только узлы
  /// этой службы ([origins], ТЗ A1).
  bool _allowed(String method, String url) {
    if (origins.allowsUrl(url)) return true;
    lastFailure = DavFailure.blocked;
    AppLogger.warning('DAV $method: узел не относится к службе — запрос не отправлен '
        '(${Uri.tryParse(url)?.host ?? ''})');
    return false;
  }

  Future<String?> _dav(String method, String url, {String? body, int? depth}) async {
    if (_lockedOut || !_allowed(method, url)) return null;
    try {
      // Перенаправления сетевой слой сам не выполняет: новый адрес тоже
      // нужно проверить.
      final req = http.Request(method, Uri.parse(url))..followRedirects = false;
      req.headers.addAll(_headers(depth: depth));
      if (body != null) req.body = body;
      final streamed = await _http.send(req).timeout(const Duration(seconds: 25));
      // Тело — тоже с пределом: медленная сеть отдавала ответ минутами.
      final resp = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 60));
      if (resp.statusCode == 207 || resp.statusCode == 200) {
        lastFailure = null;
        _accepted = true;
        return utf8Body(resp);
      }
      lastFailure = DavFailure.http;
      _busy = resp.statusCode == 429 || resp.statusCode >= 500;
      if (resp.statusCode == 401) _unauthorized = true;
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        denied = true;
      }
      // Адрес без e-mail и пути: в журнал не попадают персональные данные.
      // Для отказа — начало ответа сервера: Google, например, пишет здесь
      // причину («CalDAV API has not been used in project …»).
      var reason = '';
      if (resp.statusCode >= 400 && resp.statusCode < 500) {
        final b = utf8Body(resp).replaceAll(RegExp(r'\s+'), ' ').trim();
        if (b.isNotEmpty) reason = ': ${b.length > 300 ? '${b.substring(0, 300)}…' : b}';
      }
      AppLogger.warning('DAV $method ${Uri.parse(url).host} → HTTP ${resp.statusCode}$reason');
      return null;
    } catch (e) {
      lastFailure = e is TimeoutException ? DavFailure.timeout : DavFailure.network;
      AppLogger.warning('DAV $method ${Uri.tryParse(url)?.host ?? ''} ошибка: $e');
      return null;
    }
  }

  /// Тело ответа. Без charset в Content-Type пакет http декодирует latin1 —
  /// кириллица в событиях и контактах превращалась в «Ð¾Ñ», а правка
  /// (GET → изменение → PUT) записывала испорченный текст обратно на сервер.
  /// CalDAV/CardDAV по стандарту в UTF-8: декодируем его, если сервер явно не
  /// назвал другую кодировку.
  static String utf8Body(http.Response r) {
    try {
      final ct = (r.headers['content-type'] ?? '').toLowerCase();
      final m = RegExp(r'charset=\s*"?([\w-]+)').firstMatch(ct);
      final cs = m?.group(1);
      if (cs != null && cs != 'utf-8' && cs != 'utf8') return r.body;
      return utf8.decode(r.bodyBytes, allowMalformed: true);
    } catch (_) {
      return '';
    }
  }

  // ── Обнаружение коллекций ──

  /// Principal пользователя на [url] (с учётными данными) — проверка, что
  /// по адресу действительно CalDAV/CardDAV и вход подходит (поиск
  /// календаря рабочей почты, 2.6.0). null — нет.
  Future<String?> principalOf(String url) async {
    final xml = await _dav('PROPFIND', url, depth: 0, body:
        '<d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/></d:prop></d:propfind>');
    final href = _href(xml, 'current-user-principal');
    if (href == null) return null;
    final principal = _abs(Uri.parse(url), href);
    // Сервер отправляет на посторонний узел — эта служба не подходит.
    return origins.allowsUrl(principal) ? principal : null;
  }

  /// Есть ли на [url] эта служба: сервер знает, где у человека календари
  /// (или адресные книги), либо по адресу сразу лежит такой раздел.
  Future<bool> serves(String url, {required bool contacts}) async {
    final xml = await _dav('PROPFIND', url, depth: 0, body:
        '<d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/><d:resourcetype/></d:prop></d:propfind>');
    if (xml == null) return false;
    final principal = _href(xml, 'current-user-principal');
    if (principal != null && await _homeOf(_abs(Uri.parse(url), principal), contacts: contacts) != null) return true;
    final type = contacts ? 'addressbook' : 'calendar';
    try {
      return XmlDocument.parse(xml)
          .descendants
          .whereType<XmlElement>()
          .any((e) => e.name.local == type && e.parentElement?.name.local == 'resourcetype');
    } catch (_) {
      return false;
    }
  }

  /// Где у человека календари или адресные книги; null — сервер не сказал.
  Future<String?> _homeOf(String principalUrl, {required bool contacts}) async {
    final prop = contacts ? 'addressbook-home-set' : 'calendar-home-set';
    final ns = contacts ? 'urn:ietf:params:xml:ns:carddav' : 'urn:ietf:params:xml:ns:caldav';
    final xml = await _dav('PROPFIND', principalUrl, depth: 0, body:
        '<d:propfind xmlns:d="DAV:" xmlns:x="$ns"><d:prop><x:$prop/></d:prop></d:propfind>');
    final home = _href(xml, prop);
    return home == null ? null : _abs(Uri.parse(principalUrl), home);
  }

  /// Адресные книги человека и можно ли в них писать.
  /// [fallback] — известные адреса на случай, если сервер не отдал список (у
  /// Google — книга по умолчанию).
  Future<List<DavBook>> discoverBooks(String baseUrl, {List<String> fallback = const []}) async {
    // Адреса в ответе — относительно адреса запроса (RFC 4918), а не начала
    // обнаружения: у iCloud они лежат на другом узле (1.8.13).
    undiscovered = false;
    final principalUrl = await principalOr(baseUrl);
    // Сервер промолчал — следующий вопрос ждал бы ещё 25 с (журнал владельца
    // 01.01.2027: четыре подряд, 100 с, и так каждый час).
    final homeUrl = unreachable ? principalUrl : await _homeOf(principalUrl, contacts: true) ?? principalUrl;
    // Сервер молчит, а известного адреса нет — спрашивать корень сайта незачем
    // (iCloud на это отвечал «invalid collection ID»).
    List<DavBook> known() =>
        [for (final u in fallback.isNotEmpty || unreachable ? fallback : [homeUrl]) DavBook(u)];
    if (unreachable) {
      undiscovered = true;
      return known();
    }
    final listXml = await _dav('PROPFIND', homeUrl, depth: 1, body:
        '<d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:displayname/><d:current-user-privilege-set/>'
        '</d:prop></d:propfind>');
    undiscovered = listXml == null && (unreachable || _busy);
    if (listXml == null) return known();
    final out = <DavBook>[];
    final listBase = Uri.parse(homeUrl);
    final doc = XmlDocument.parse(listXml);
    for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'response')) {
      final els = resp.descendants.whereType<XmlElement>().toList();
      if (!els.any((e) => e.name.local == 'addressbook')) continue;
      final href = els.where((e) => e.name.local == 'href').firstOrNull?.innerText.trim();
      if (href == null) continue;
      final url = _abs(listBase, href);
      final directory = els.any((e) => e.name.local == 'directory');
      out.add(DavBook(url, directory: directory, writable: !directory && origins.allowsUrl(url) && _writable(els)));
    }
    if (out.isEmpty) return known();
    // Книга на постороннем узле остаётся в списке (без неё её контакты
    // пропали бы из телефона как удалённые), но последней.
    bool mine(DavBook b) => origins.allowsUrl(b.url);
    return [...out.where(mine), ...out.whereNot(mine)];
  }

  /// Справочники организации для поиска: те, что сервер назвал сам
  /// (directory-gateway), и книги только для чтения — так их отдают SOGo и
  /// Nextcloud. null — сервер не ответил.
  Future<List<String>?> discoverDirectories(String baseUrl, {List<String> fallback = const []}) async {
    final principalUrl = await principalOr(baseUrl);
    final xml = await _dav('PROPFIND', principalUrl, depth: 0, body:
        '<d:propfind xmlns:d="DAV:" xmlns:x="urn:ietf:params:xml:ns:carddav">'
        '<d:prop><x:directory-gateway/></d:prop></d:propfind>');
    final out = <String>{};
    if (xml != null) {
      try {
        for (final e in XmlDocument.parse(xml).descendants.whereType<XmlElement>()) {
          if (e.name.local != 'directory-gateway') continue;
          for (final h in e.descendants.whereType<XmlElement>().where((e) => e.name.local == 'href')) {
            if (h.innerText.trim().isNotEmpty) out.add(_abs(Uri.parse(principalUrl), h.innerText.trim()));
          }
        }
      } catch (_) {}
    }
    for (final b in await discoverBooks(baseUrl, fallback: fallback)) {
      if (!b.writable) out.add(b.url);
    }
    if (out.isEmpty && lastFailure != null) return null;
    return out.where(origins.allowsUrl).toList();
  }

  /// Найти карточки по [word] в имени или адресе — отбирает сервер, книга
  /// целиком не скачивается. Фото не запрашивается. null — не ответил или
  /// искать не умеет.
  Future<List<String>?> searchCards(String bookUrl, String word, {required int limit}) async {
    final w = _xmlEscape(word);
    String has(String prop) => '<c:prop-filter name="$prop">'
        '<c:text-match collation="i;unicode-casemap" match-type="contains">$w</c:text-match></c:prop-filter>';
    final props = [
      for (final p in const ['VERSION', 'UID', 'KIND', 'X-ADDRESSBOOKSERVER-KIND', 'FN', 'N', 'EMAIL', 'ORG', 'TITLE', 'TEL'])
        '<c:prop name="$p"/>',
    ].join();
    final xml = await _dav('REPORT', bookUrl, depth: 1, body:
        '<c:addressbook-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:carddav">'
        '<d:prop><d:getetag/><c:address-data>$props</c:address-data></d:prop>'
        '<c:filter test="anyof">${has('FN')}${has('EMAIL')}</c:filter>'
        '<c:limit><c:nresults>$limit</c:nresults></c:limit></c:addressbook-query>');
    if (xml == null) return null;
    final found = _extractItems(xml, 'address-data', Uri.parse(bookUrl)).take(limit).toList();
    // SOGo на поиск отвечает карточками без имени (стенд, 01.01.2027) —
    // целиком он отдаёт их по адресам.
    final bare = [for (final i in found) if (!_named.hasMatch(i.data) && i.href.isNotEmpty) i.href];
    final full = bare.isEmpty ? null : await _multiget(bookUrl, [for (final h in bare) Uri.parse(h).path]);
    final byHref = {for (final i in full ?? const <DavItem>[]) Uri.decodeFull(i.href): i.data};
    return [for (final i in found) byHref[Uri.decodeFull(i.href)] ?? i.data];
  }

  static final _named = RegExp(r'^(?:[\w-]+\.)?FN[;:]', multiLine: true, caseSensitive: false);

  /// Principal человека, а если сервер его не назвал — сам [baseUrl].
  Future<String> principalOr(String baseUrl) async {
    final xml = await _dav('PROPFIND', baseUrl, depth: 0, body:
        '<d:propfind xmlns:d="DAV:"><d:prop><d:current-user-principal/></d:prop></d:propfind>');
    return _abs(Uri.parse(baseUrl), _href(xml, 'current-user-principal') ?? baseUrl);
  }

  /// Можно ли писать в раздел — по current-user-privilege-set. Сервер прав не
  /// сообщил (свойства нет или оно пустое) — считаем, что можно.
  static bool _writable(List<XmlElement> els) {
    final privs = els.where((e) => e.name.local == 'current-user-privilege-set').firstOrNull;
    if (privs == null) return true;
    final names = {for (final p in privs.descendants.whereType<XmlElement>()) p.name.local};
    return names.length <= 1 || const ['write', 'write-content', 'all', 'bind'].any(names.contains);
  }

  /// Календари пользователя со свойствами: какие компоненты принимает
  /// (VEVENT/VTODO — у Яндекса списки дел тоже календари), можно ли писать
  /// (подписки на праздники у Google только для чтения).
  Future<List<DavCalendar>> discoverCalendars(String baseUrl, {List<String> fallback = const []}) async {
    undiscovered = false;
    final principalUrl = await principalOr(baseUrl);
    final homeUrl = unreachable ? principalUrl : await _homeOf(principalUrl, contacts: false) ?? principalUrl;
    List<DavCalendar> fb() =>
        [for (final u in fallback.isNotEmpty || unreachable ? fallback : [homeUrl]) DavCalendar(url: u)];
    if (unreachable) {
      undiscovered = true;
      return fb();
    }
    final listXml = await _dav('PROPFIND', homeUrl, depth: 1, body:
        '<d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
        '<d:prop><d:resourcetype/><d:displayname/><d:current-user-privilege-set/>'
        '<c:supported-calendar-component-set/></d:prop></d:propfind>');
    undiscovered = listXml == null && (unreachable || _busy);
    if (listXml == null) return fb();
    final listBase = Uri.parse(homeUrl);
    final out = <DavCalendar>[];
    try {
      final doc = XmlDocument.parse(listXml);
      for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'response')) {
        final els = resp.descendants.whereType<XmlElement>().toList();
        if (!els.any((e) => e.name.local == 'calendar')) continue;
        final href = els.where((e) => e.name.local == 'href').firstOrNull?.innerText.trim();
        if (href == null) continue;
        final comps = [
          for (final c in els.where((e) => e.name.local == 'comp'))
            (c.getAttribute('name') ?? '').toUpperCase()
        ];
        final url = _abs(listBase, href);
        out.add(DavCalendar(
          url: url,
          name: els.where((e) => e.name.local == 'displayname').firstOrNull?.innerText.trim(),
          events: comps.isEmpty || comps.contains('VEVENT'),
          todos: comps.contains('VTODO'),
          // Календарь на постороннем узле: не читаем и не пишем, но из списка
          // не убираем — иначе его события удалились бы как пропавшие.
          writable: origins.allowsUrl(url) && _writable(els),
        ));
      }
    } catch (_) {}
    return out.isEmpty ? fb() : out;
  }

  /// События коллекции с адресом и ETag ресурса. [from]/[to] — период
  /// (серии возвращаются целиком, если хоть одно вхождение попадает в
  /// период). Сервер не понял фильтр по времени — повтор без него.
  /// null — запрос не удался (в отличие от пустого календаря).
  Future<List<DavItem>?> reportCalendarItems(String calendarUrl,
      {DateTime? from, DateTime? to, String component = 'VEVENT'}) async {
    String body(bool range) => '<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
        '<d:prop><d:getetag/><c:calendar-data/></d:prop>'
        '<c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="$component">'
        '${range && from != null && to != null ? '<c:time-range start="${_utcStamp(from)}" end="${_utcStamp(to)}"/>' : ''}'
        '</c:comp-filter></c:comp-filter></c:filter></c:calendar-query>';
    partial = false;
    var xml = await _dav('REPORT', calendarUrl, depth: 1, body: body(true));
    // Без диапазона — только если сервер отверг запрос с диапазоном. На
    // тайм-аут запрос всех событий за все годы (он больше) тоже не успевал
    // (журнал 17.11.2026: Google, каждые 15 минут по 50 секунд).
    if (xml == null && !denied && from != null && lastFailure == DavFailure.http) {
      xml = await _dav('REPORT', calendarUrl, depth: 1, body: body(false));
    }
    if (xml == null) return null;
    final base = Uri.parse(calendarUrl);
    final out = <DavItem>[];
    try {
      final doc = XmlDocument.parse(xml);
      for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'response')) {
        final els = resp.descendants.whereType<XmlElement>().toList();
        final data = els.where((e) => e.name.local == 'calendar-data').firstOrNull?.innerText.replaceFirst('\uFEFF', '') ?? '';
        if (data.trim().isEmpty) {
          if (_withheld(els)) partial = true;
          continue;
        }
        final href = els.where((e) => e.name.local == 'href').firstOrNull?.innerText.trim() ?? '';
        out.add(DavItem(
          href: href.isEmpty ? '' : _abs(base, href),
          etag: els.where((e) => e.name.local == 'getetag').firstOrNull?.innerText.trim(),
          data: data,
        ));
      }
    } catch (_) {
      return null;
    }
    return out;
  }

  static String _utcStamp(DateTime d) {
    final u = d.toUtc();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${u.year}${two(u.month)}${two(u.day)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
  }

  /// Метка изменений коллекции: CS:getctag (Apple/Яндекс/Mail.ru) или
  /// DAV:sync-token (RFC 6578, Google). Меняется при любом изменении
  /// содержимого — если совпала с прошлой, коллекцию можно не выгружать.
  /// null — сервер метку не дал.
  Future<String?> collectionTag(String url) async {
    final xml = await _dav('PROPFIND', url, depth: 0, body:
        '<d:propfind xmlns:d="DAV:" xmlns:cs="http://calendarserver.org/ns/">'
        '<d:prop><cs:getctag/><d:sync-token/></d:prop></d:propfind>');
    if (xml == null) return null;
    try {
      final doc = XmlDocument.parse(xml);
      String? pick(String local) {
        for (final e in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == local)) {
          // Свойство в блоке 404 («не найдено») приходит пустым.
          final v = e.innerText.trim();
          if (v.isNotEmpty) return v;
        }
        return null;
      }

      return pick('getctag') ?? pick('sync-token');
    } catch (_) {
      return null;
    }
  }

  // ── Запись: GET / PUT / DELETE ресурса ──

  static const _moved = {301, 302, 303, 307, 308};
  static const _maxHops = 4;

  Future<http.Response?> _raw(String method, String url,
      {String? body, Map<String, String> headers = const {}}) async {
    if (_lockedOut) return null;
    lastStatus = 0;
    var at = url;
    try {
      for (var hop = 0;; hop++) {
        if (!_allowed(method, at)) return null;
        final req = http.Request(method, Uri.parse(at))..followRedirects = false;
        req.headers['Authorization'] = authorization;
        req.headers.addAll(headers);
        if (body != null) req.body = body;
        final streamed = await _http.send(req).timeout(const Duration(seconds: 25));
        final resp = await http.Response.fromStream(streamed).timeout(const Duration(seconds: 60));
        // Чтение переехавшего ресурса — по перенаправлению; каждый новый
        // адрес проверяется так же. Запись по перенаправлению не идёт.
        final loc = resp.headers['location'];
        if (method == 'GET' && _moved.contains(resp.statusCode) && loc != null && hop < _maxHops) {
          at = Uri.parse(at).resolve(loc).toString();
          continue;
        }
        lastFailure = resp.statusCode >= 300 ? DavFailure.http : null;
        lastStatus = resp.statusCode;
        if (resp.statusCode == 401) _unauthorized = true;
        if (resp.statusCode < 300) _accepted = true;
        if (resp.statusCode == 401 || resp.statusCode == 403) denied = true;
        if (resp.statusCode >= 400) {
          AppLogger.warning('DAV $method ${Uri.parse(at).host} → HTTP ${resp.statusCode}');
        }
        return resp;
      }
    } catch (e) {
      lastFailure = e is TimeoutException ? DavFailure.timeout : DavFailure.network;
      AppLogger.warning('DAV $method ${Uri.tryParse(url)?.host ?? ''} ошибка: $e');
      return null;
    }
  }

  /// Куда отправлять вопрос о занятости (RFC 6638) и адрес человека в
  /// календаре. '' — сервер этого не умеет; null — не ответил.
  Future<({String outbox, String? me})?> scheduling(String baseUrl) async {
    final principalUrl = await principalOr(baseUrl);
    final xml = await _dav('PROPFIND', principalUrl, depth: 0, body:
        '<d:propfind xmlns:d="DAV:" xmlns:x="urn:ietf:params:xml:ns:caldav">'
        '<d:prop><x:schedule-outbox-URL/><x:calendar-user-address-set/></d:prop></d:propfind>');
    if (xml == null) return null;
    final box = _href(xml, 'schedule-outbox-URL');
    String? me;
    try {
      me = XmlDocument.parse(xml).descendants.whereType<XmlElement>()
          .where((e) => e.name.local == 'calendar-user-address-set')
          .expand((e) => e.descendants.whereType<XmlElement>())
          .where((e) => e.name.local == 'href')
          .map((e) => e.innerText.trim())
          .where((h) => h.toLowerCase().startsWith('mailto:'))
          .firstOrNull;
    } catch (_) {}
    return (outbox: box == null ? '' : _abs(Uri.parse(principalUrl), box), me: me);
  }

  /// Сервер сам рассылает приглашения и ответы (RFC 6638, 2): так он
  /// называет себя в заголовке DAV.
  Future<bool> autoSchedules(String url) async {
    final r = await _raw('OPTIONS', url);
    return r != null &&
        r.statusCode < 300 &&
        (r.headers['dav'] ?? '').toLowerCase().split(RegExp(r'[,\s]+')).contains('calendar-auto-schedule');
  }

  /// Вопрос о занятости (POST в schedule-outbox): адрес строчными →
  /// VFREEBUSY. Кого сервер не знает, в ответе нет. null — не ответил.
  Future<Map<String, String>?> askFreeBusy(String outboxUrl, String ics) async {
    final r = await _raw('POST', outboxUrl, body: ics, headers: {'Content-Type': 'text/calendar; charset=utf-8'});
    if (r == null || r.statusCode != 200) return null;
    final out = <String, String>{};
    try {
      for (final e in XmlDocument.parse(utf8Body(r)).descendants.whereType<XmlElement>()) {
        if (e.name.local != 'response') continue;
        String? pick(String local) =>
            e.descendants.whereType<XmlElement>().where((x) => x.name.local == local).firstOrNull?.innerText.trim();
        final who = (pick('recipient') ?? '').toLowerCase().replaceFirst('mailto:', '');
        final data = pick('calendar-data') ?? '';
        if (who.isNotEmpty && data.isNotEmpty && (pick('request-status') ?? '').startsWith('2')) out[who] = data;
      }
    } catch (_) {
      return null;
    }
    return out;
  }

  /// Прочитать ресурс: текст и ETag. null — нет ресурса или ошибка.
  Future<({String body, String? etag, String? modified})?> getResource(String url) async {
    final r = await _raw('GET', url);
    if (r == null || r.statusCode != 200) return null;
    return (body: utf8Body(r), etag: r.headers['etag'], modified: r.headers['last-modified']);
  }

  /// Записать ресурс. [create] — только если его ещё нет (If-None-Match: *),
  /// [ifMatch] — только если не изменился с прочитанной версии.
  /// Возвращает HTTP-статус (0 — сеть), новый ETag, если сервер его дал, и
  /// причину отказа его словами ([refusalText]).
  Future<({int status, String? etag, String? reason})> putResource(String url, String body,
      {String? ifMatch, bool create = false, String contentType = 'text/calendar; charset=utf-8'}) async {
    final r = await _raw('PUT', url, body: body, headers: {
      'Content-Type': contentType,
      if (create) 'If-None-Match': '*',
      if (ifMatch != null && ifMatch.isNotEmpty) 'If-Match': ifMatch,
    });
    return (
      status: r?.statusCode ?? 0,
      etag: r?.headers['etag'],
      reason: r != null && r.statusCode >= 400 ? refusalText(utf8Body(r)) : null,
    );
  }

  /// Причина отказа, написанная сервером для человека: SOGo на занятую
  /// переговорную отвечает 409 и {"reject": "…"} внутри DAV:error
  /// (стенд, 01.01.2027). Остальные ответы — технические, их не показываем.
  @visibleForTesting
  static String? refusalText(String body) {
    try {
      final j = jsonDecode(XmlDocument.parse(body).rootElement.innerText.trim());
      final t = j is Map ? j['reject'] : null;
      if (t is! String || t.trim().isEmpty) return null;
      final s = t.replaceAll(RegExp(r'\s+'), ' ').trim();
      return s.length > 300 ? '${s.substring(0, 300)}…' : s;
    } catch (_) {
      return null;
    }
  }

  /// Удалить ресурс. Возвращает HTTP-статус (0 — сеть); 404 — уже удалён.
  /// [ifUnmodifiedSince] — когда метка «слабая» и в If-Match не годится: дата
  /// изменения прочитанной версии (RFC 9110, 13.1.4).
  Future<int> deleteResource(String url, {String? ifMatch, String? ifUnmodifiedSince}) async {
    final r = await _raw('DELETE', url, headers: {
      if (ifMatch != null && ifMatch.isNotEmpty) 'If-Match': ifMatch,
      if (ifUnmodifiedSince != null && ifUnmodifiedSince.isNotEmpty) 'If-Unmodified-Since': ifUnmodifiedSince,
    });
    return r?.statusCode ?? 0;
  }

  /// Выгрузить сырые блоки calendar-data из коллекции (REPORT calendar-query).
  Future<List<String>> reportCalendarData(String calendarUrl) async {
    const body = '<c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">'
        '<d:prop><c:calendar-data/></d:prop>'
        '<c:filter><c:comp-filter name="VCALENDAR">'
        '<c:comp-filter name="VEVENT"/></c:comp-filter></c:filter></c:calendar-query>';
    final xml = await _dav('REPORT', calendarUrl, depth: 1, body: body);
    return _extractData(xml, 'calendar-data');
  }

  /// Выгрузить сырые блоки address-data (REPORT addressbook-query).
  Future<List<String>> reportAddressData(String addressbookUrl) async =>
      [for (final i in await reportAddressItems(addressbookUrl) ?? const <DavItem>[]) i.data];

  /// Карточки адресной книги с адресом и ETag (для правки и удаления).
  /// null — запрос не удался.
  /// Серверы, отвечающие 400 на addressbook-query (Google, Яндекс): дальше —
  /// сразу PROPFIND + multiget, без заведомо неудачного запроса и строки
  /// WARN в журнале на каждой синхронизации (журнал 09.10.2026).
  static final Set<String> _noAddressQuery = {'www.googleapis.com', 'carddav.yandex.ru'};

  Future<List<DavItem>?> reportAddressItems(String addressbookUrl) async {
    partial = false;
    final host = Uri.parse(addressbookUrl).host;
    if (_noAddressQuery.contains(host)) return _multigetAddressItems(addressbookUrl);
    const body = '<c:addressbook-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:carddav">'
        '<d:prop><d:getetag/><c:address-data/></d:prop></c:addressbook-query>';
    final xml = await _dav('REPORT', addressbookUrl, depth: 1, body: body);
    if (xml != null) return _extractItems(xml, 'address-data', Uri.parse(addressbookUrl));
    if (denied) return null;
    _noAddressQuery.add(host);
    // Google CardDAV не поддерживает addressbook-query (HTTP 400) — только
    // addressbook-multiget и sync-collection. Тогда: список карточек через
    // PROPFIND и выгрузка порциями через multiget.
    return _multigetAddressItems(addressbookUrl);
  }

  /// Отпечаток коллекции по меткам её записей (2.7.16): для книги, у которой
  /// сервер не даёт общей метки изменений (getctag / sync-token). Раньше одна
  /// такая книга отключала пропуск «без изменений» для всех: у ящика Яндекса
  /// с десятками адресных книг все контакты выгружались на каждой проверке.
  /// Здесь — один короткий PROPFIND со списком меток, без самих карточек.
  /// null — сервер не ответил.
  Future<String?> etagFingerprint(String url) async {
    final xml = await _dav('PROPFIND', url, depth: 1, body:
        '<d:propfind xmlns:d="DAV:"><d:prop><d:getetag/></d:prop></d:propfind>');
    if (xml == null) return null;
    try {
      return fingerprintOf(XmlDocument.parse(xml));
    } catch (_) {
      return null;
    }
  }

  /// Пары «адрес=метка» ответа PROPFIND, по порядку адресов, — хэш FNV-1a
  /// (32 бита) и число записей.
  @visibleForTesting
  static String fingerprintOf(XmlDocument doc) {
    final pairs = <String>[];
    for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'response')) {
      String? pick(String local) =>
          resp.descendants.whereType<XmlElement>().where((e) => e.name.local == local).firstOrNull?.innerText.trim();
      pairs.add('${pick('href') ?? ''}=${pick('getetag') ?? ''}');
    }
    pairs.sort();
    var h = 0x811c9dc5;
    for (final unit in utf8.encode(pairs.join('\n'))) {
      h ^= unit;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return 'etags:${pairs.length}:${h.toRadixString(16)}';
  }

  /// Карточки по адресам (RFC 6352, 8.7). null — запрос не удался.
  Future<List<DavItem>?> _multiget(String bookUrl, List<String> hrefs) async {
    final xml = await _dav('REPORT', bookUrl, depth: 1, body: [
      '<c:addressbook-multiget xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:carddav">'
          '<d:prop><d:getetag/><c:address-data/></d:prop>',
      for (final h in hrefs) '<d:href>${_xmlEscape(h)}</d:href>',
      '</c:addressbook-multiget>',
    ].join());
    return xml == null ? null : _extractItems(xml, 'address-data', Uri.parse(bookUrl));
  }

  Future<List<DavItem>?> _multigetAddressItems(String addressbookUrl) async {
    final base = Uri.parse(addressbookUrl);
    final listXml = await _dav('PROPFIND', addressbookUrl, depth: 1, body:
        '<d:propfind xmlns:d="DAV:"><d:prop><d:getetag/><d:getcontenttype/></d:prop></d:propfind>');
    if (listXml == null) return null;
    final hrefs = <String>[];
    try {
      final doc = XmlDocument.parse(listXml);
      final self = base.path.endsWith('/') ? base.path : '${base.path}/';
      for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'response')) {
        final href = resp.descendants.whereType<XmlElement>()
            .where((e) => e.name.local == 'href').firstOrNull?.innerText.trim();
        if (href == null || href.isEmpty) continue;
        final path = Uri.parse(_abs(base, href)).path;
        if (path == self || path == base.path) continue; // сама коллекция
        hrefs.add(href);
      }
    } catch (_) {
      return null;
    }
    final out = <DavItem>[];
    for (var i = 0; i < hrefs.length; i += 100) {
      final part = hrefs.sublist(i, i + 100 > hrefs.length ? hrefs.length : i + 100);
      final items = await _multiget(addressbookUrl, part);
      if (items == null) {
        partial = true;
        return out.isEmpty ? null : out;
      }
      out.addAll(items);
    }
    AppLogger.info('CardDAV multiget: карточек ${hrefs.length}, получено ${out.length}');
    return out;
  }

  List<DavItem> _extractItems(String xml, String localName, Uri base) {
    final out = <DavItem>[];
    try {
      final doc = XmlDocument.parse(xml);
      for (final resp in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == 'response')) {
        final els = resp.descendants.whereType<XmlElement>().toList();
        final data = els.where((e) => e.name.local == localName).firstOrNull?.innerText.replaceFirst('\uFEFF', '') ?? '';
        if (data.trim().isEmpty) {
          if (_withheld(els)) partial = true;
          continue;
        }
        final href = els.where((e) => e.name.local == 'href').firstOrNull?.innerText.trim() ?? '';
        out.add(DavItem(
          href: href.isEmpty ? '' : _abs(base, href),
          etag: els.where((e) => e.name.local == 'getetag').firstOrNull?.innerText.trim(),
          data: data,
        ));
      }
    } catch (_) {}
    return out;
  }

  static String _xmlEscape(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;');

  // ── Вспомогательные ──

  static List<String> _extractData(String? xml, String localName) {
    if (xml == null) return [];
    try {
      final doc = XmlDocument.parse(xml);
      return doc.descendants.whereType<XmlElement>()
          .where((e) => e.name.local == localName)
          .map((e) => e.innerText)
          .where((s) => s.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String? _href(String? xml, String propLocalName) {
    if (xml == null) return null;
    try {
      final doc = XmlDocument.parse(xml);
      for (final el in doc.descendants.whereType<XmlElement>().where((e) => e.name.local == propLocalName)) {
        final href = el.descendants.whereType<XmlElement>()
            .where((e) => e.name.local == 'href').firstOrNull;
        if (href != null) return href.innerText.trim();
      }
    } catch (_) {}
    return null;
  }

  static String _abs(Uri base, String href) {
    if (href.startsWith('https://') || href.startsWith('http://')) return href;
    return base.resolve(href).toString();
  }

  void dispose() => _http.close();
}

/// Почему не удался запрос DAV.
enum DavFailure { http, timeout, network, blocked }

/// Адресная книга (коллекция CardDAV).
class DavBook {
  final String url;
  final bool writable;

  /// Справочник организации (RFC 6352, 4.3): в нём ищут, а не хранят у себя.
  /// SOGo отдаёт его среди книг человека и с правом «всё» (стенд, 01.01.2027).
  final bool directory;
  const DavBook(this.url, {this.writable = true, this.directory = false});
}

/// Календарь (коллекция CalDAV).
class DavCalendar {
  final String url;
  final String? name;
  final bool events;
  final bool todos;
  final bool writable;
  const DavCalendar({required this.url, this.name, this.events = true, this.todos = false, this.writable = true});
}

/// Ресурс календаря: адрес, версия и содержимое.
class DavItem {
  final String href;
  final String? etag;
  final String data;
  const DavItem({required this.href, this.etag, required this.data});
}

extension _FirstOrNull<E> on Iterable<E> {
  Iterable<E> whereNot(bool Function(E) test) => where((e) => !test(e));

  E? get firstOrNull {
    final it = iterator;
    return it.moveNext() ? it.current : null;
  }
}

// lib/src/transport/graph_engine.dart
// Microsoft Graph для ящиков Exchange Online (1.8.11, решение владельца
// 29.10.2026: Graph — часть движка, как EAS и EWS).
//
// Microsoft выключает EWS в Exchange Online: с 1 октября 2026 — по
// организациям, окончательно — в апреле 2027. Почта, календарь, контакты и
// автоответ ящика Exchange Online идут по ActiveSync (EasEngine), а то, что
// шло по EWS, — здесь:
//   • своя карточка и фото — User.Read (/me);
//   • должность, отдел, кабинет и телефоны коллег — People.Read
//     (/me/people); с User.Read.All (выдаёт администратор) — ещё каталог
//     (/users) и руководитель;
//   • фото коллег — User.ReadBasic.All;
//   • подсказки MailTips — Mail.Read / Mail.ReadWrite (/me/getMailTips);
//   • переговорные — Place.Read.All (администратор, /places);
//   • состав рассылок — GroupMember.Read.All (администратор);
//   • категории Outlook и правила «Входящих» — MailboxSettings.ReadWrite;
//   • «Восстановить удалённые» — Mail.ReadWrite (recoverableitemsdeletions).
//
// Токен. Отдельный от токена ActiveSync (у токена Microsoft один ресурс):
// права — [consentScopes] при входе, сам токен — [tokenScopes]. Получает и
// обновляет его приложение, движок просит его через [GraphTokenSource]
// (при первом запросе и после ответа 401 — с force), как EasEngine просит
// токен ActiveSync (AccountConfig.oauthTokenSource).
//
// Нет токена или права — GraphException (forbidden): приложение берёт то же
// из EWS (пока он открыт) или обходится без этого.

import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate;
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../debug_log.dart';
import '../models/graph_models.dart';

/// Действующий токен Graph; null — Graph для ящика недоступен (нет
/// согласия, нет токена). [force] — прежний токен сервер отверг.
typedef GraphTokenSource = Future<String?> Function({bool force});

/// Ответ Graph с ошибкой. [status] 0 — токена нет, запрос не отправлялся.
class GraphException implements Exception {
  final int status;
  final String code;
  final String message;

  /// Сервер назвал срок (Retry-After): раньше запросы не повторять. null —
  /// срока нет.
  final DateTime? retryAt;
  const GraphException(this.status, this.code, [this.message = '', this.retryAt]);

  /// Нет прав или токена — функцию стоит взять из EWS.
  bool get forbidden => status == 403 || status == 0;
  bool get notFound => status == 404;

  /// Итог неизвестен: сервер или шлюз сбился, а сам запрос мог выполниться.
  bool get uncertain => status >= 500;

  @override
  String toString() => 'Graph $status $code${message.isEmpty ? '' : ': $message'}';
}

class GraphEngine {
  final GraphTokenSource _token;
  final http.Client? _httpOverride;
  final DebugLog? _log;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _sleep;

  /// До этого срока сервер просил не обращаться (Retry-After).
  DateTime? _holdUntil;

  /// [now] и [sleep] — только для тестов (без настоящих ожиданий).
  GraphEngine({
    required GraphTokenSource tokenSource,
    http.Client? httpClient,
    DebugLog? logger,
    DateTime Function()? now,
    Future<void> Function(Duration)? sleep,
  })  : _token = tokenSource,
        _httpOverride = httpClient,
        _log = logger,
        _now = now ?? DateTime.now,
        _sleep = sleep ?? Future<void>.delayed;

  static const base = 'https://graph.microsoft.com/v1.0';

  /// Дольше запрос не ждёт: срок больше — ошибка с [GraphException.retryAt].
  static const maxWait = Duration(seconds: 30);

  /// Сколько ждать заголовки ответа и отдельно — всё тело.
  static const headersTimeout = Duration(seconds: 30);
  static const bodyTimeout = Duration(seconds: 60);

  /// Предел страниц там, где неполный список опасен ([_all]).
  static const allPages = 50;

  /// Права, на которые просится согласие при входе в Exchange Online. Все —
  /// без согласия администратора (иначе обычный сотрудник не смог бы войти).
  static const consentScopes = [
    'https://graph.microsoft.com/User.Read',
    'https://graph.microsoft.com/User.ReadBasic.All',
    'https://graph.microsoft.com/People.Read',
    'https://graph.microsoft.com/Mail.ReadWrite',
    'https://graph.microsoft.com/MailboxSettings.ReadWrite',
  ];

  /// Общие ящики и чужие календари: эти права просятся только тогда, когда
  /// человек подключает общий ящик (решение владельца 01.01.2027), — по
  /// умолчанию согласия администратора они не требуют.
  static const sharedScopes = [
    'https://graph.microsoft.com/Mail.ReadWrite.Shared',
    'https://graph.microsoft.com/Mail.Send.Shared',
    'https://graph.microsoft.com/Calendars.ReadWrite.Shared',
    'https://graph.microsoft.com/Contacts.ReadWrite.Shared',
  ];

  /// Все ли права [sharedScopes] есть среди выданных (поле scope ответа с
  /// токеном: через пробел, с адресом ресурса или без него).
  static bool hasSharedScopes(String? granted) {
    final got = {
      for (final s in (granted ?? '').toLowerCase().split(RegExp(r'\s+'))) s.split('/').last,
    };
    return sharedScopes.every((s) => got.contains(s.split('/').last.toLowerCase()));
  }

  /// id письма не меняется при переносе в другую папку: черновик после
  /// отправки находится в «Отправленных» по тому же id. Такие id годятся
  /// только для запросов с этим же заголовком.
  static const immutableIds = {'Prefer': 'IdType="ImmutableId"'};

  /// Токен Graph — со всеми правами, на которые есть согласие (свои при входе
  /// и выданные администратором организации).
  static const tokenScopes = ['https://graph.microsoft.com/.default', 'offline_access'];

  static const _userSelect =
      'displayName,givenName,surname,mail,userPrincipalName,jobTitle,department,companyName,officeLocation,'
      'businessPhones,mobilePhone,city';

  /// Путь пользователя по адресу.
  static String userPath(String email) => '/users/${Uri.encodeComponent(email.trim().toLowerCase())}';

  // ════════════════════════ Адресная книга ════════════════════════

  /// Своя карточка (User.Read).
  Future<GraphUser?> me() async {
    final m = await get('/me', query: {r'$select': _userSelect});
    return m is Map<String, dynamic> ? parseUser(m) : null;
  }

  /// Карточка коллеги: люди организации (People.Read), поверх — каталог
  /// (/users), если право на него есть, тогда и руководитель
  /// ([withManager]). null — такого адреса не нашлось.
  Future<GraphUser?> person(String email, {bool withManager = true}) async {
    final e = email.trim().toLowerCase();
    if (!e.contains('@')) return null;
    GraphUser? out;
    try {
      final list = await list_('/me/people', query: {r'$search': '"$e"', r'$top': '10'}, maxPages: 1);
      out = pickPerson(list.items, e);
    } on GraphException catch (err) {
      if (!err.forbidden && !err.notFound && err.status != 400) rethrow;
    }
    try {
      final m = await get(userPath(e), query: {r'$select': _userSelect});
      if (m is Map<String, dynamic>) {
        final u = parseUser(m);
        if (u != null) out = out == null ? u : out.mergedWith(u);
      }
      final found = out;
      if (withManager && found != null) {
        final mgr = await get('${userPath(e)}/manager', query: {r'$select': 'displayName,mail'});
        final name = mgr is Map ? '${mgr['displayName'] ?? ''}'.trim() : '';
        if (name.isNotEmpty) out = found.withManager(name);
      }
    } on GraphException catch (err) {
      // Нет права на каталог (только User.ReadBasic.All) или руководителя нет.
      if (!err.forbidden && !err.notFound && err.status != 400) rethrow;
    }
    return out;
  }

  /// Фото в высоком качестве; [own] — своё (/me). null — фото нет.
  Future<Uint8List?> photo(String email, {bool own = false}) async {
    final root = own ? '/me' : userPath(email);
    final big = await getBytes('$root/photos/240x240/\$value');
    if (big != null) return big;
    return getBytes('$root/photo/\$value');
  }

  /// Подсказки MailTips для адресатов (до 100 за раз).
  Future<List<GraphMailTip>> mailTips(List<String> emails) async => parseMailTips(_json(await _send(
        'POST',
        '/me/getMailTips',
        body: {
          'EmailAddresses': emails.take(100).toList(),
          'MailTipsOptions': 'automaticReplies, mailboxFullStatus, totalMemberCount, externalMemberCount',
        },
        safe: true, // POST, но только чтение
      )));

  /// Списки переговорных (здания, этажи) — Place.Read.All.
  Future<List<GraphPlace>> roomLists() async =>
      parsePlaces((await list_('/places/microsoft.graph.roomlist', query: {r'$top': '100'})).items);

  /// Переговорные списка [listEmail].
  Future<List<GraphPlace>> rooms(String listEmail) async => parsePlaces((await list_(
          '/places/${Uri.encodeComponent(listEmail.trim())}/microsoft.graph.roomlist/rooms',
          query: {r'$top': '100'}))
      .items);

  /// Участники рассылки [email] (GroupMember.Read.All). null — такой группы
  /// в каталоге нет. Список — целиком или ошибка: им заменяют рассылку в
  /// письме, и пропавших адресатов никто бы не заметил.
  Future<List<GraphUser>?> groupMembers(String email) async {
    final e = email.trim().toLowerCase().replaceAll("'", "''");
    final groups = await list_('/groups', query: {r'$filter': "mail eq '$e'", r'$select': 'id'}, maxPages: 1);
    final id = groups.items.isEmpty ? null : groups.items.first['id'];
    if (id is! String || id.isEmpty) return null;
    final members = await _all('/groups/${Uri.encodeComponent(id)}/transitiveMembers',
        query: {r'$select': 'displayName,mail,jobTitle,department,officeLocation', r'$top': '999'});
    return [
      for (final m in members)
        if (parseUser(m) case final u?) u,
    ];
  }

  /// Главный список категорий Outlook (MailboxSettings.Read) — целиком: чего
  /// в нём нет, приложение добавляет.
  Future<List<GraphCategory>> masterCategories() async => parseCategories(await _all('/me/outlook/masterCategories'));

  /// Цвет категории в главном списке Outlook (MailboxSettings.ReadWrite,
  /// 2.7.5): есть — новый цвет, нет — добавить с ним. [color] — номер цвета
  /// Outlook 0–24 (preset0…preset24).
  Future<void> setMasterCategoryColor(String name, int color) async {
    final key = name.trim().toLowerCase();
    bool same(GraphCategory c) => c.name.trim().toLowerCase() == key;
    final found = (await masterCategories()).where(same).firstOrNull;
    final preset = 'preset$color';
    await _settle(
      () => found?.id != null
          ? patch('/me/outlook/masterCategories/${Uri.encodeComponent(found!.id!)}', {'color': preset})
          : post('/me/outlook/masterCategories', {'displayName': name.trim(), 'color': preset}),
      () async => (await masterCategories()).any((c) => same(c) && c.color == color),
    );
  }

  // ════════════════════════ Правила «Входящих» ════════════════════════

  static const _rules = '/me/mailFolders/inbox/messageRules';

  /// Правила — все или ошибка: по списку сверяются записи и считается место
  /// нового правила.
  Future<List<GraphRule>> rules() async => parseRules(await _all(_rules));

  /// Включить или выключить правило (меняется только isEnabled — правило не
  /// заменяется целиком, как в EWS).
  Future<void> setRuleEnabled(String id, bool enabled) => _settle(
        () => patch('$_rules/${Uri.encodeComponent(id)}', {'isEnabled': enabled}),
        () async => (await rules()).any((r) => r.id == id && r.enabled == enabled),
      );

  Future<void> createRule(GraphRuleSpec spec) => _settle(
        () => post(_rules, spec.toJson()),
        () async => (await rules()).any((r) => sameRule(r, spec)),
      );

  Future<void> deleteRule(String id) => _settle(
        () => delete('$_rules/${Uri.encodeComponent(id)}'),
        () async => !(await rules()).any((r) => r.id == id),
      );

  /// То же ли правило: имя, включено ли, условия и действия. Порядковый номер
  /// не сравнивается — его сервер может сдвинуть.
  static bool sameRule(GraphRule r, GraphRuleSpec spec) {
    final want = spec.toJson();
    return r.name.trim() == want['displayName'] &&
        r.enabled == want['isEnabled'] &&
        jsonEncode(_essence(r.raw['conditions'])) == jsonEncode(_essence(want['conditions'])) &&
        jsonEncode(_essence(r.raw['actions'])) == jsonEncode(_essence(want['actions']));
  }

  /// Условия или действия без того, что сервер дописывает сам: выключенные и
  /// пустые поля, имя у адреса; ключи — по алфавиту.
  static Object? _essence(Object? v) {
    if (v is List) return [for (final x in v) _essence(x)];
    if (v is! Map) return v;
    if (v['address'] case final String a) return a.trim().toLowerCase();
    return {
      for (final k in v.keys.map((k) => '$k').toList()..sort())
        if (_essence(v[k]) case final Object x when x != false && !(x is List && x.isEmpty) && !(x is Map && x.isEmpty))
          k: x,
    };
  }

  /// Папки почты для «Переложить в папку»: путь «Папка/Подпапка», без
  /// «Черновиков» и «Исходящих», не глубже 4 уровней и не больше 300.
  Future<List<GraphFolder>> mailFolders() async {
    final skip = <String>{};
    for (final name in const ['drafts', 'outbox']) {
      try {
        final f = await get('/me/mailFolders/$name', query: {r'$select': 'id'});
        if (f is Map && f['id'] is String) skip.add(f['id'] as String);
      } catch (_) {}
    }
    final out = <GraphFolder>[];
    var level = <GraphFolder>[];
    void take(List<Map<String, dynamic>> list, String prefix, List<GraphFolder> next) {
      for (final f in list) {
        final id = f['id'];
        if (id is! String) continue;
        final path = '$prefix${f['displayName'] ?? ''}';
        if (!skip.contains(id)) out.add(GraphFolder(id: id, path: path));
        if ((f['childFolderCount'] as num? ?? 0) > 0) next.add(GraphFolder(id: id, path: path));
      }
    }

    const sel = {r'$select': 'id,displayName,childFolderCount', r'$top': '100'};
    take((await list_('/me/mailFolders', query: sel)).items, '', level);
    for (var depth = 0; depth < 3 && level.isNotEmpty && out.length < 300; depth++) {
      final next = <GraphFolder>[];
      for (final p in level) {
        final sub =
            await list_('/me/mailFolders/${Uri.encodeComponent(p.id)}/childFolders', query: sel, maxPages: 2);
        take(sub.items, '${p.path}/', next);
      }
      level = next;
    }
    out.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return out;
  }

  // ════════════════════════ Восстановить удалённые ════════════════════════

  /// Письма, удалённые из «Удалённых» (Exchange хранит их ~14 дней).
  Future<List<GraphMessageInfo>> recoverableItems({int max = 100}) async =>
      parseMessages((await list_('/me/mailFolders/recoverableitemsdeletions/messages',
              query: {
                r'$select': 'subject,from,receivedDateTime',
                r'$orderby': 'receivedDateTime desc',
                r'$top': '${max.clamp(1, 100)}',
              },
              maxPages: 1))
          .items);

  /// Вернуть письма во «Входящие». Возвращает, сколько вернулось.
  Future<int> restoreToInbox(List<String> ids) async {
    var n = 0;
    for (final id in ids) {
      try {
        await post('/me/messages/${Uri.encodeComponent(id)}/move', {'destinationId': 'inbox'});
        n++;
      } catch (e) {
        _log?.warn('GRAPH', 'письмо не восстановлено: $e');
      }
    }
    return n;
  }

  // ════════════════════════ Запросы ════════════════════════

  Future<Object?> get(String path, {Map<String, String>? query, Map<String, String>? headers}) async =>
      _json(await _send('GET', path, query: query, headers: headers));

  /// Запрос по ссылке из ответа (@odata.nextLink, @odata.deltaLink). Ссылка
  /// ведёт не на [base] — ошибка: туда ушёл бы токен.
  Future<Object?> follow(String link, {Map<String, String>? headers}) async {
    final uri = nextPage(link);
    if (uri == null) throw const GraphException(400, 'badLink');
    return _json(await _sendTo('GET', uri, headers: headers));
  }

  /// Двоичный ответ (фото). null — нет (404).
  Future<Uint8List?> getBytes(String path, {Duration? bodyLimit}) async {
    try {
      final r = await _send('GET', path, bodyLimit: bodyLimit);
      return r.bodyBytes.isEmpty ? null : r.bodyBytes;
    } on GraphException catch (e) {
      if (e.notFound) return null;
      rethrow;
    }
  }

  Future<Object?> post(String path, Object? body, {Map<String, String>? headers}) async =>
      _json(await _send('POST', path, body: body, headers: headers));

  /// Готовое письмо (MIME) — телом запроса в base64.
  Future<Object?> postMime(String path, Uint8List mime, {Map<String, String>? headers}) async =>
      _json(await _send('POST', path, body: _Mime(base64Encode(mime)), headers: headers));

  /// Размер одной части файла в [upload] (кратен 320 КБ, не больше 4 МБ).
  static const uploadChunk = 320 * 1024 * 10;

  /// Файл частями по адресу сессии загрузки. Адрес уже содержит своё право
  /// доступа: токен туда не отправляется.
  Future<void> upload(String url, Uint8List bytes) async {
    final uri = Uri.parse(url);
    if (uri.scheme != 'https') throw const GraphException(400, 'badLink');
    final client = _httpOverride ?? http.Client();
    try {
      for (var at = 0; at < bytes.length; at += uploadChunk) {
        final end = at + uploadChunk > bytes.length ? bytes.length : at + uploadChunk;
        final r = await client.put(uri,
            headers: {
              'Content-Type': 'application/octet-stream',
              'Content-Range': 'bytes $at-${end - 1}/${bytes.length}',
            },
            body: Uint8List.sublistView(bytes, at, end)).timeout(const Duration(minutes: 3));
        if (r.statusCode < 200 || r.statusCode >= 300) {
          final err = parseError(r.body);
          throw GraphException(r.statusCode, err.code, err.message);
        }
      }
    } finally {
      if (_httpOverride == null) client.close();
    }
  }

  Future<Object?> patch(String path, Object body, {Map<String, String>? headers}) async =>
      _json(await _send('PATCH', path, body: body, headers: headers));

  Future<void> delete(String path) async {
    await _send('DELETE', path);
  }

  /// Страницы списка (@odata.nextLink), не больше [maxPages]. complete —
  /// false: на сервере есть ещё. [maxPages] 1 — нужно только начало списка,
  /// тогда это не сбой и в журнал не пишется.
  Future<({List<Map<String, dynamic>> items, bool complete})> list_(String path,
      {Map<String, String>? query, int maxPages = 5}) async {
    final out = <Map<String, dynamic>>[];
    var complete = false;
    var r = await get(path, query: query);
    for (var page = 1; r is Map; page++) {
      final v = r['value'];
      if (v is List) out.addAll(v.whereType<Map<String, dynamic>>());
      final next = r['@odata.nextLink'];
      if (next == null) {
        complete = true;
        break;
      }
      final uri = nextPage(next);
      if (uri == null || page >= maxPages) break;
      r = _json(await _sendTo('GET', uri));
    }
    if (!complete && maxPages > 1) _log?.warn('GRAPH', 'список $path неполный: получено ${out.length}');
    return (items: out, complete: complete);
  }

  /// Список целиком. Не дочитан — ошибка, а не часть списка.
  Future<List<Map<String, dynamic>>> _all(String path, {Map<String, String>? query}) async {
    final r = await list_(path, query: query, maxPages: allPages);
    if (!r.complete) throw const GraphException(200, 'incompleteList');
    return r.items;
  }

  /// Адрес следующей страницы, если он ведёт туда же, куда [base] (по нему
  /// уходит токен); иначе null.
  static Uri? nextPage(Object? link) {
    final u = link is String ? Uri.tryParse(link) : null;
    final b = Uri.parse(base);
    if (u == null || u.scheme != b.scheme || u.host != b.host || u.port != b.port || u.userInfo.isNotEmpty) return null;
    return u.path.startsWith('${b.path}/') ? u : null;
  }

  static Object? _json(http.Response r) => r.bodyBytes.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));

  /// Через сколько сверяться с сервером после неизвестного итога записи:
  /// запрос мог ещё выполняться.
  static const _settlePauses = [Duration(seconds: 2), Duration(seconds: 5)];

  /// Запись [write]. Итог неизвестен (5xx, тайм-аут, обрыв) — вслепую не
  /// повторяется: второе такое же правило или отмена чужой правки хуже
  /// ошибки. Вместо повтора — [done]: видно ли на сервере то, что записывали.
  /// Видно — готово, нет (или сверить не удалось) — исходная ошибка.
  Future<void> _settle(Future<void> Function() write, Future<bool> Function() done) async {
    try {
      await write();
    } on Exception catch (e) {
      if (e is GraphException && !e.uncertain) rethrow;
      var ok = false;
      for (final pause in _settlePauses) {
        await _sleep(pause);
        try {
          ok = await done();
        } on Exception catch (_) {
          break;
        }
        if (ok) break;
      }
      if (!ok) rethrow;
      _log?.info('GRAPH', 'ответа на запись не было, но на сервере она есть');
    }
  }

  Future<http.Response> _send(String method, String path,
      {Map<String, String>? query, Object? body, bool? safe, Map<String, String>? headers, Duration? bodyLimit}) {
    final uri = Uri.parse('$base$path');
    return _sendTo(method, query == null || query.isEmpty ? uri : uri.replace(queryParameters: query),
        body: body, safe: safe, headers: headers, bodyLimit: bodyLimit);
  }

  /// [safe] — запрос ничего не меняет (по умолчанию — только GET).
  Future<http.Response> _sendTo(String method, Uri uri,
      {Object? body, bool? safe, Map<String, String>? headers, Duration? bodyLimit}) async {
    // Сколько этот запрос ещё может ждать.
    var left = maxWait;
    Future<void> holdOff() async {
      for (var until = _holdUntil; until != null; until = _holdUntil) {
        final wait = until.difference(_now());
        if (wait <= Duration.zero) {
          _holdUntil = null;
          return;
        }
        // 429 — запрос не выполнялся: так же, как при ответе сервера.
        if (wait > left) throw GraphException(429, 'TooManyRequests', '', until);
        left -= wait;
        await _sleep(wait);
      }
    }

    await holdOff();
    var at = await _token();
    if (at == null || at.isEmpty) throw const GraphException(0, 'unavailable');
    Future<http.Response> once(String t) async {
      final req = http.Request(method, uri)
        ..headers['Authorization'] = 'Bearer $t'
        ..headers['Accept'] = 'application/json';
      if (headers != null) req.headers.addAll(headers);
      if (body is _Mime) {
        req.headers['Content-Type'] = 'text/plain';
        req.body = body.base64;
      } else if (body != null) {
        req.headers['Content-Type'] = 'application/json';
        req.body = jsonEncode(body);
      }
      final client = _httpOverride ?? http.Client();
      try {
        // Письмо с файлами по мобильной сети уходит дольше обычного запроса.
        final wait = headersTimeout + Duration(seconds: req.bodyBytes.length ~/ 30000);
        final s = await client.send(req).timeout(wait);
        // Предел и на тело: заголовки могли прийти, а данные — остановиться.
        return await http.Response.fromStream(s).timeout(bodyLimit ?? bodyTimeout);
      } finally {
        if (_httpOverride == null) client.close();
      }
    }

    // Срок из ответа — всем запросам ящика, не только этому.
    DateTime? noteRetryAfter(http.Response r) {
      if (!_busy(r.statusCode)) return null;
      final wait = retryAfter(r.headers['retry-after'], now: _serverTime(r) ?? _now());
      if (wait == null) return null;
      final until = _now().add(wait);
      final was = _holdUntil;
      if (was == null || until.isAfter(was)) _holdUntil = until;
      return until;
    }

    final t0 = DateTime.now();
    var r = await once(at);
    if (r.statusCode == 401) {
      at = await _token(force: true);
      if (at == null || at.isEmpty) throw const GraphException(0, 'unavailable');
      r = await once(at);
    }
    // Ограничение запросов (429) и перегрузка сервиса (503, 504) — одна
    // повторная попытка (1.8.13), не раньше срока Retry-After (без него —
    // через 2 с). 429 — запрос не выполнен, повторить можно любой; после 503
    // и 504 запись могла выполниться — повторяется только чтение.
    var retryAt = noteRetryAfter(r);
    if (r.statusCode == 429 || (_busy(r.statusCode) && (safe ?? method == 'GET'))) {
      final wait = retryAt?.difference(_now()) ?? defaultRetryDelay;
      if (wait <= left) {
        _log?.info('GRAPH', '$method ${_where(uri)} → ${r.statusCode}, повтор через ${wait.inSeconds} с');
        if (retryAt == null) {
          left -= wait;
          await _sleep(wait);
        }
        await holdOff();
        r = await once(at);
        retryAt = noteRetryAfter(r);
      }
    }
    final ms = DateTime.now().difference(t0).inMilliseconds;
    if (r.statusCode >= 200 && r.statusCode < 300) {
      _log?.debug('GRAPH', '$method ${_where(uri)} → ${r.statusCode} (${ms}ms)');
      return r;
    }
    final err = parseError(r.body);
    final e = GraphException(r.statusCode, err.code, err.message, retryAt);
    final pause = retryAt == null ? '' : ', не раньше чем через ${retryAt.difference(_now()).inSeconds} с';
    _log?.info('GRAPH', '$method ${_where(uri)} → $e$pause (${ms}ms)');
    throw e;
  }

  /// Путь запроса для журнала: без адреса ящика, длинные id — началом.
  static String _where(Uri uri) => uri.path
      .replaceFirst(RegExp(r'/users/[^/]+'), '/users/…')
      .replaceAllMapped(RegExp(r'/([^/]{24})[^/]+'), (m) => '/${m[1]}…');

  static bool _busy(int status) => status == 429 || status == 503 || status == 504;

  /// Пауза перед повтором, если сервер срок не назвал.
  static const defaultRetryDelay = Duration(seconds: 2);

  /// Retry-After — секунды или дата HTTP (от [now]) — в паузу. null —
  /// заголовка нет или он непонятен.
  static Duration? retryAfter(String? header, {required DateTime now}) {
    final h = header?.trim() ?? '';
    if (h.isEmpty) return null;
    final sec = int.tryParse(h);
    final wait = sec != null ? Duration(seconds: sec) : _httpDate(h)?.difference(now);
    return wait != null && wait.isNegative ? Duration.zero : wait;
  }

  /// Часы сервера (Date ответа): срок датой — по ним, часы телефона могут
  /// врать.
  static DateTime? _serverTime(http.Response r) => _httpDate(r.headers['date']);

  static DateTime? _httpDate(String? s) {
    try {
      return s == null ? null : HttpDate.parse(s.trim());
    } catch (_) {
      return null;
    }
  }

  // ════════════════════════ Разбор ответов ════════════════════════

  /// Ошибка Graph: {"error": {"code": "...", "message": "..."}}.
  static ({String code, String message}) parseError(String body) {
    try {
      final m = jsonDecode(body);
      if (m is Map && m['error'] is Map) {
        final e = m['error'] as Map;
        var msg = '${e['message'] ?? ''}'.trim();
        if (msg.length > 200) msg = '${msg.substring(0, 200)}…';
        return (code: '${e['code'] ?? ''}', message: msg);
      }
    } catch (_) {}
    return (code: '', message: '');
  }

  static String? _s(Object? v) {
    final t = v is String ? v.trim() : '';
    return t.isEmpty ? null : t;
  }

  /// Пользователь каталога (/me, /users, участник группы). null — без адреса.
  static GraphUser? parseUser(Map<String, dynamic> m) {
    final email = (_s(m['mail']) ?? _s(m['userPrincipalName']) ?? '').toLowerCase();
    if (!email.contains('@')) return null;
    final phones = m['businessPhones'];
    String? work;
    if (phones is List) {
      for (final p in phones.whereType<String>()) {
        if (p.trim().isNotEmpty) {
          work = p.trim();
          break;
        }
      }
    }
    return GraphUser(
      email: email,
      displayName: _s(m['displayName']) ?? email,
      givenName: _s(m['givenName']),
      surname: _s(m['surname']),
      jobTitle: _s(m['jobTitle']),
      department: _s(m['department']),
      company: _s(m['companyName']),
      office: _s(m['officeLocation']),
      businessPhone: work,
      mobilePhone: _s(m['mobilePhone']),
      city: _s(m['city']),
    );
  }

  /// Человек из /me/people с адресом [email]: сначала сотрудник организации.
  static GraphUser? pickPerson(List<Map<String, dynamic>> people, String email) {
    final e = email.trim().toLowerCase();
    Map<String, dynamic>? hit;
    for (final p in people) {
      final addrs = p['scoredEmailAddresses'];
      final has = addrs is List && addrs.whereType<Map>().any((x) => '${x['address'] ?? ''}'.trim().toLowerCase() == e);
      if (!has) continue;
      final type = p['personType'];
      final org = type is Map && type['subclass'] == 'OrganizationUser';
      if (hit == null || org) hit = p;
      if (org) break;
    }
    final h = hit;
    if (h == null) return null;
    String? phone(String type) {
      final list = h['phones'];
      if (list is! List) return null;
      for (final x in list.whereType<Map>()) {
        if (x['type'] == type) return _s(x['number']);
      }
      return null;
    }

    return GraphUser(
      email: e,
      displayName: _s(h['displayName']) ?? e,
      givenName: _s(h['givenName']),
      surname: _s(h['surname']),
      jobTitle: _s(h['jobTitle']),
      department: _s(h['department']),
      company: _s(h['companyName']),
      office: _s(h['officeLocation']),
      businessPhone: phone('business'),
      mobilePhone: phone('mobile'),
    );
  }

  /// Ответ /me/getMailTips → подсказки.
  static List<GraphMailTip> parseMailTips(Object? r) {
    final list = r is Map ? r['value'] : null;
    if (list is! List) return const [];
    final out = <GraphMailTip>[];
    for (final t in list.whereType<Map>()) {
      final addr = t['emailAddress'];
      final email = (addr is Map ? '${addr['address'] ?? ''}' : '').trim().toLowerCase();
      if (!email.contains('@')) continue;
      final ar = t['automaticReplies'];
      final text = ar is Map ? plainText('${ar['message'] ?? ''}') : '';
      int? n(Object? v) => v is num ? v.toInt() : null;
      final end = ar is Map ? ar['scheduledEndTime'] : null;
      out.add(GraphMailTip(
        email: email,
        name: addr is Map ? '${addr['name'] ?? ''}'.trim() : '',
        autoReply: text.isEmpty ? null : text,
        mailboxFull: t['mailboxFull'] == true,
        totalMembers: n(t['totalMemberCount']),
        externalMembers: n(t['externalMemberCount']),
        autoReplyUntil: text.isEmpty ? null : utcTime(end),
      ));
    }
    return out;
  }

  /// Время Graph (dateTimeTimeZone: dateTime и timeZone) → UTC. Пояс не UTC
  /// (без заголовка Prefer Graph отвечает в UTC) — null: перевод из пояса
  /// Windows здесь не нужен ради одной подсказки.
  static DateTime? utcTime(Object? v) {
    if (v is! Map) return null;
    final zone = '${v['timeZone'] ?? 'UTC'}'.trim().toLowerCase();
    if (zone != 'utc' && zone != 'tzone://microsoft/utc') return null;
    var s = '${v['dateTime'] ?? ''}'.trim();
    if (s.isEmpty) return null;
    if (!s.endsWith('Z') && !s.endsWith('z')) s = '${s}Z';
    return DateTime.tryParse(s)?.toUtc();
  }

  /// Текст из HTML одной строкой, не длиннее 240 знаков (автоответ).
  static String plainText(String html) {
    var s = html
        .replaceAll(RegExp(r'<(br|/p|/div|/li)[^>]*>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>', caseSensitive: false), ' ')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&quot;', '"')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (s.length > 240) s = '${s.substring(0, 239).trimRight()}…';
    return s;
  }

  /// Места (/places) → переговорные или их списки.
  static List<GraphPlace> parsePlaces(List<Map<String, dynamic>> list) => [
        for (final p in list)
          if (_s(p['emailAddress']) case final email?) GraphPlace(name: _s(p['displayName']) ?? email, email: email),
      ];

  static List<GraphCategory> parseCategories(List<Map<String, dynamic>> list) => [
        for (final c in list)
          if (_s(c['displayName']) case final name?)
            GraphCategory(
                name: name,
                color: int.tryParse('${c['color'] ?? ''}'.replaceFirst('preset', '')) ?? -1,
                id: _s(c['id'])),
      ];

  /// Действия messageRule → коды.
  static const _actionMap = {
    'moveToFolder': 'move',
    'copyToFolder': 'copy',
    'delete': 'delete',
    'permanentDelete': 'delete',
    'forwardTo': 'forward',
    'forwardAsAttachmentTo': 'forward',
    'redirectTo': 'redirect',
    'markAsRead': 'read',
    'markImportance': 'importance',
    'assignCategories': 'category',
    'stopProcessingRules': 'stop',
  };

  /// messageRules → правила по порядку выполнения.
  static List<GraphRule> parseRules(List<Map<String, dynamic>> list) {
    final out = <GraphRule>[];
    for (final r in list) {
      final id = r['id'];
      if (id is! String || id.isEmpty) continue;
      final actions = <String>{};
      final a = r['actions'];
      if (a is Map) {
        for (final e in a.entries) {
          final v = e.value;
          final on = v == true || (v is String && v.isNotEmpty) || (v is List && v.isNotEmpty);
          final code = _actionMap[e.key];
          if (on && code != null) actions.add(code);
        }
      }
      out.add(GraphRule(
        id: id,
        name: '${r['displayName'] ?? ''}',
        enabled: r['isEnabled'] != false,
        sequence: (r['sequence'] as num?)?.toInt() ?? 1,
        readOnly: r['isReadOnly'] == true,
        hasError: r['hasError'] == true,
        actions: actions,
        raw: r,
      ));
    }
    out.sort((a, b) => a.sequence.compareTo(b.sequence));
    return out;
  }

  /// Письма (subject, from, receivedDateTime).
  static List<GraphMessageInfo> parseMessages(List<Map<String, dynamic>> list) => [
        for (final m in list)
          if (m['id'] case final String id when id.isNotEmpty)
            GraphMessageInfo(
              id: id,
              subject: '${m['subject'] ?? ''}',
              from: () {
                final f = m['from'];
                final e = f is Map ? f['emailAddress'] : null;
                if (e is! Map) return '';
                final name = '${e['name'] ?? ''}'.trim();
                return name.isNotEmpty ? name : '${e['address'] ?? ''}'.trim();
              }(),
              received: DateTime.tryParse('${m['receivedDateTime'] ?? ''}')?.toLocal(),
            ),
      ];
}

/// Тело запроса — письмо в base64, а не JSON.
class _Mime {
  final String base64;
  const _Mime(this.base64);
}

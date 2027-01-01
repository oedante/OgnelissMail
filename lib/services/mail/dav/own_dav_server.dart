// lib/services/mail/dav/own_dav_server.dart
//
// Свой сервер календаря и контактов (01.01.2027, ТЗ A5, просьба с форума):
// почта на одном сервере, а календарь — на другом, например в Nextcloud.
// Человек вводит адрес, логин и пароль; службы проверяются по отдельности, и
// ящик переходит на новый сервер только с тем, что там действительно нашлось.
//
// Сначала узел спрашиваем без пароля (DavDiscovery.davStart), пароль уходит
// только ответившему как DAV и только на тот же узел или его поддомен.
// Отказали во входе — остальные адреса с этим паролем не пробуем: серверы
// блокируют за подбор.

import 'package:drift/drift.dart' hide JsonKey;
import 'package:http/http.dart' as http;
import 'package:mail_engine/mail_engine.dart' show AuthOrigins, ServiceState, asciiDomainOf;
import 'package:uuid/uuid.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/security/secure_storage_service.dart';
import '../../../data/database/app_database.dart';
import '../../../data/models/account_model.dart';
import '../../../data/models/contact_model.dart' show ContactSource;
import '../account_services.dart';
import 'dav_client.dart';
import 'dav_credentials.dart';
import 'dav_discovery.dart';
import 'dav_pim_service.dart';

abstract final class OwnDavServer {
  /// Адрес, который ввёл человек, — к виду «https://узел/путь»; null — не
  /// годится (не https, нет узла, «логин@»).
  static Uri? parse(String input) {
    final t = input.trim();
    if (t.contains('://') && !t.toLowerCase().startsWith('https://')) return null;
    final m = RegExp(r'^(?:https://)?([^/:?#\s@]+)(:\d+)?(/[^?#\s]*)?(?:[?#].*)?$', caseSensitive: false).firstMatch(t);
    if (m == null) return null;
    // Домен кириллицей — в вид для сервера (Punycode).
    final host = asciiDomainOf('x@${m[1]}').substring(2);
    final u = Uri.tryParse('https://$host${m[2] ?? ''}${m[3] ?? '/'}');
    return u != null && AuthOrigins.isSafe(u) ? u : null;
  }

  /// Где искать службу: введённый адрес, Nextcloud в этой папке, адреса по
  /// стандарту (RFC 6764) и корень узла.
  static List<String> candidates(Uri u, MailService s) {
    final origin = u.origin;
    final path = u.path.replaceFirst(RegExp(r'/+$'), '');
    return {
      if (path.isNotEmpty) '$u',
      '$origin/.well-known/${s == MailService.calendar ? 'caldav' : 'carddav'}',
      if (!path.contains('/remote.php')) '$origin$path/remote.php/dav/',
      '$origin/',
    }.toList();
  }

  static Future<({String? url, ServiceState state})> _probe(
      http.Client c, Uri u, MailService s, String authorization) async {
    // Один адрес мог не ответить из-за настройки сайта, два — не отвечает узел.
    var silent = 0;
    for (final cand in candidates(u, s)) {
      final start = await DavDiscovery.davStart(c, cand,
          domain: u.host, trusted: true, onSilent: () => silent++);
      if (silent > 1) return (url: null, state: ServiceState.unreachable);
      if (start == null) continue;
      final dav = DavClient(authorization, origins: AuthOrigins.of(start), httpClient: c);
      if (await dav.serves(start, contacts: s == MailService.contacts)) {
        return (url: start, state: ServiceState.available);
      }
      if (dav.denied) return (url: null, state: ServiceState.needsAuth);
      if (dav.unreachable) return (url: null, state: ServiceState.unreachable);
    }
    return (url: null, state: silent > 0 ? ServiceState.unreachable : ServiceState.unknown);
  }

  /// Проверить сервер и перевести на него найденные из [services]. Итог — по
  /// каждой службе; чего не нашлось, то остаётся как было.
  static Future<Map<MailService, ServiceState>> connect(
    AccountModel account,
    SecureStorageService storage, {
    required Uri address,
    required String login,
    required String password,
    required Set<MailService> services,
    http.Client? client,
  }) async {
    await AccountServices.load();
    final c = client ?? http.Client();
    final out = <MailService, ServiceState>{};
    try {
      final auth = DavCredentials.basic(login, password);
      for (final s in MailService.values.where(services.contains)) {
        // Отказ во входе или молчание сервера — общие для обеих служб.
        final stop = out.values.where((v) => v == ServiceState.needsAuth || v == ServiceState.unreachable).firstOrNull;
        if (stop != null) {
          out[s] = stop;
          continue;
        }
        final r = await _probe(c, address, s, auth);
        out[s] = r.state;
        if (r.url == null) continue;
        final before = AccountServices.endpoint(account, s);
        final sameLogin = AccountServices.own(account.id, s)?.login == login;
        await DavCredentials.saveOwnServer(storage, account.id, s, url: r.url!, login: login, password: password);
        if (before != r.url || !sameLogin) await _leave(account.id, s);
      }
    } finally {
      if (client == null) c.close();
    }
    AppLogger.info('Свой сервер календаря и контактов: '
        '${[for (final e in out.entries) '${e.key.name} — ${e.value.name}'].join(', ')}');
    return out;
  }

  /// Вернуть службу туда, где почта.
  static Future<void> disconnect(AccountModel account, SecureStorageService storage, MailService s) async {
    await DavCredentials.removeOwnServer(storage, account.id, s);
    await _leave(account.id, s);
  }

  /// Записи прежнего сервера — с телефона: они остаются на нём, а смешанные с
  /// новыми нельзя ни изменить, ни удалить. Избранные и VIP остаются;
  /// неотправленная правка уйдёт на новый сервер новой записью.
  static Future<void> _leave(String accountId, MailService s) async {
    await DavPimService.movedTo(accountId, s);
    final db = AppDatabase.current;
    if (db == null) return;
    final pending = db.selectOnly(db.syncQueue)
      ..addColumns([db.syncQueue.targetId])
      ..where(db.syncQueue.accountId.equals(accountId));
    await db.transaction(() async {
      switch (s) {
        case MailService.calendar:
          await (db.delete(db.calendarEvents)
                ..where((t) => t.accountId.equals(accountId) & t.id.like(r'dav\_%', escapeChar: r'\')))
              .go();
          final dav = db.tasks.accountId.equals(accountId) & db.tasks.id.like(r'davt\_%', escapeChar: r'\');
          final unsent = await (db.select(db.tasks)..where((t) => dav & t.id.isInQuery(pending))).get();
          for (final t in unsent) {
            final id = const Uuid().v4();
            await (db.update(db.tasks)..where((x) => x.id.equals(t.id) & x.accountId.equals(accountId)))
                .write(TasksCompanion(id: Value(id)));
            await (db.update(db.syncQueue)..where((q) => q.targetId.equals(t.id) & q.accountId.equals(accountId)))
                .write(SyncQueueCompanion(targetId: Value(id)));
          }
          await (db.delete(db.tasks)..where((_) => dav)).go();
        case MailService.contacts:
          await (db.delete(db.contacts)
                ..where((t) =>
                    t.accountId.equals(accountId) &
                    t.id.like(r'dav\_%', escapeChar: r'\') &
                    t.isFavorite.equals(false) &
                    t.isVip.equals(false) &
                    t.source.equals(ContactSource.personal.index) &
                    t.id.isNotInQuery(pending)))
              .go();
      }
    });
  }
}

// lib/services/mail/dav/dav_store.dart
//
// Где на сервере CalDAV/CardDAV лежит каждая запись, какую версию видело
// приложение и докуда синхронизировано — в базе (01.01.2027, ТЗ 6.1 и 6.3).
//
// Раньше это были строки JSON в настройках: одна на ящик, целиком
// переписывалась при каждой правке и загружалась при каждом запуске. Две
// правки подряд могли затереть друг друга, а сбой чтения выглядел как «записей
// нет» — и удаление шло без проверки версии.
//
// Старые строки переносятся один раз и удаляются из настроек, только когда
// перенос записан в базу. Прервали — повторится: вставка не трогает то, что
// уже есть.

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';
import '../../../data/database/app_database.dart';
import '../account_services.dart' show MailService;

/// Запись на сервере: адрес, версия, можно ли менять (null — неизвестно) и
/// отпечаток полей.
typedef DavRes = ({String href, String? etag, bool? writable, String? print});

enum DavKind {
  event('dav_res_', MailService.calendar),
  contact('dav_card_', MailService.contacts),
  task('dav_todo_', MailService.calendar);

  /// Начало ключа в старых настройках.
  final String oldKey;

  /// Чья это запись: задачи лежат там же, где календарь.
  final MailService service;
  const DavKind(this.oldKey, this.service);
}

abstract final class DavStore {
  static String _moved(DavKind k) => 'moved:${k.name}';

  /// Папка ресурса — всё до последней «/».
  static String collectionOf(String href) {
    final h = href.endsWith('/') ? href.substring(0, href.length - 1) : href;
    final i = h.lastIndexOf('/');
    return i < 0 ? '' : h.substring(0, i + 1);
  }

  static DavResourcesCompanion _row(String accountId, DavKind kind, String key, DavRes r) =>
      DavResourcesCompanion.insert(
        accountId: accountId,
        kind: kind.name,
        collection: collectionOf(r.href),
        itemKey: key,
        href: r.href,
        etag: Value(r.etag),
        writable: Value(r.writable),
        fieldPrint: Value(r.print),
      );

  static Future<AppDatabase> _db(String accountId, DavKind kind) async {
    final db = AppDatabase.current;
    if (db == null) throw StateError('DAV: база не открыта');
    final prefs = await SharedPreferences.getInstance();
    final key = '${kind.oldKey}$accountId';
    final raw = prefs.getString(key);
    if (raw == null) return db;
    await db.transaction(() async {
      // Второй изолят мог держать старую копию настроек: перенос — один раз.
      if (await _cursor(db, accountId, _moved(kind)) != null) return;
      Map<String, dynamic> old;
      try {
        old = jsonDecode(raw) as Map<String, dynamic>;
      } catch (_) {
        old = const {}; // испорчено — соберётся заново при синхронизации
      }
      await db.batch((b) {
        for (final e in old.entries) {
          final m = e.value;
          final h = m is Map ? m['h'] : null;
          if (h is! String || h.isEmpty) continue;
          b.insert(
              db.davResources,
              _row(accountId, kind, e.key, (
                href: h,
                etag: (m as Map)['e'] as String?,
                writable: m['w'] as bool?,
                print: m['f'] as String?,
              )),
              mode: InsertMode.insertOrIgnore);
        }
      });
      await _setCursor(db, accountId, _moved(kind), '1');
    });
    await prefs.remove(key);
    // Прежние метки не переносятся: первая синхронизация выгрузит всё.
    await prefs.remove('dav_caltag_$accountId');
    await prefs.remove('dav_cardtag_$accountId');
    return db;
  }

  /// Записи ящика: ключ (UID события и задачи, адрес или имя контакта) → где
  /// лежит. Базу прочитать не удалось — исключение, а не «записей нет».
  static Future<Map<String, DavRes>> load(String accountId, DavKind kind) async {
    final db = await _db(accountId, kind);
    final rows = await (db.select(db.davResources)
          ..where((t) => t.accountId.equals(accountId) & t.kind.equals(kind.name)))
        .get();
    return {for (final r in rows) r.itemKey: _of(r)};
  }

  static DavRes _of(DavResource r) => (href: r.href, etag: r.etag, writable: r.writable, print: r.fieldPrint);

  static Future<DavRes?> get(String accountId, DavKind kind, String key) async {
    final db = await _db(accountId, kind);
    final rows = await (db.select(db.davResources)
          ..where((t) => t.accountId.equals(accountId) & t.kind.equals(kind.name) & t.itemKey.equals(key)))
        .get();
    return rows.isEmpty ? null : _of(rows.last);
  }

  /// Выгрузка прошла: [all] — целиком (чего в ней нет, того нет на сервере),
  /// иначе — только прочитанная часть.
  static Future<void> saveFetched(String accountId, DavKind kind, Map<String, DavRes> items,
      {required bool all}) async {
    final db = await _db(accountId, kind);
    await db.transaction(() async {
      if (all) {
        await (db.delete(db.davResources)
              ..where((t) => t.accountId.equals(accountId) & t.kind.equals(kind.name)))
            .go();
      }
      await db.batch((b) {
        for (final e in items.entries) {
          b.insert(db.davResources, _row(accountId, kind, e.key, e.value), mode: InsertMode.insertOrReplace);
        }
      });
    });
  }

  /// Одна запись изменилась на сервере по воле человека. [was] — прежний ключ
  /// (у контакта сменился адрес). Правка уже принята — сбой базы её не
  /// отменяет: следующая выгрузка всё исправит.
  static Future<void> put(String accountId, DavKind kind, String key, DavRes r, {String? was}) async {
    try {
      final db = await _db(accountId, kind);
      await db.transaction(() async {
        if (was != null && was != key) await _delete(db, accountId, kind, was);
        await _delete(db, accountId, kind, key);
        await db.into(db.davResources).insert(_row(accountId, kind, key, r));
      });
    } catch (e) {
      AppLogger.warning('DAV: версия записи не сохранена — $e');
    }
  }

  static Future<void> remove(String accountId, DavKind kind, String key) async {
    try {
      await _delete(await _db(accountId, kind), accountId, kind, key);
    } catch (e) {
      AppLogger.warning('DAV: удалённая запись осталась в списке — $e');
    }
  }

  static Future<void> _delete(AppDatabase db, String accountId, DavKind kind, String key) =>
      (db.delete(db.davResources)
            ..where((t) => t.accountId.equals(accountId) & t.kind.equals(kind.name) & t.itemKey.equals(key)))
          .go();

  // ── Метки синхронизации ──

  static const calendarScope = 'dav:cal';
  static const contactsScope = 'dav:card';

  static Future<SyncCursor?> _cursor(AppDatabase db, String accountId, String scope) => (db.select(db.syncCursors)
        ..where((t) => t.accountId.equals(accountId) & t.scope.equals(scope)))
      .getSingleOrNull();

  static Future<void> _setCursor(AppDatabase db, String accountId, String scope, String value) =>
      db.into(db.syncCursors).insertOnConflictUpdate(SyncCursorsCompanion.insert(
          accountId: accountId, scope: scope, value: value, updatedAt: DateTime.now()));

  /// Прошлая метка; null — нет или не прочиталась (тогда — полная выгрузка).
  static Future<({String tag, DateTime at})?> cursor(String accountId, String scope) async {
    try {
      final db = AppDatabase.current;
      final c = db == null ? null : await _cursor(db, accountId, scope);
      return c == null ? null : (tag: c.value, at: c.updatedAt);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveCursor(String accountId, String scope, String tag) async {
    final db = AppDatabase.current;
    if (db != null) await _setCursor(db, accountId, scope, tag);
  }

  static String scopeOf(MailService s) => s == MailService.calendar ? calendarScope : contactsScope;

  static Future<void> clearCursors(String accountId, {Iterable<MailService> services = MailService.values}) async {
    try {
      final db = AppDatabase.current;
      if (db == null) return;
      await (db.delete(db.syncCursors)
            ..where((t) => t.accountId.equals(accountId) & t.scope.isIn([for (final s in services) scopeOf(s)])))
          .go();
    } catch (e) {
      AppLogger.warning('DAV: метки синхронизации не сброшены — $e');
    }
  }

  /// Ящик удалён, пересобирается или его службы ([services]) переехали на
  /// другой сервер.
  static Future<void> forget(String accountId, {Iterable<MailService> services = MailService.values}) async {
    final kinds = [for (final k in DavKind.values) if (services.contains(k.service)) k];
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in [
        for (final kind in kinds) '${kind.oldKey}$accountId',
        if (services.contains(MailService.contacts)) 'dav_cardtag_$accountId',
        if (services.contains(MailService.calendar)) 'dav_caltag_$accountId',
      ]) {
        await prefs.remove(k);
      }
      final db = AppDatabase.current;
      if (db == null) return;
      await (db.delete(db.davResources)
            ..where((t) => t.accountId.equals(accountId) & t.kind.isIn([for (final k in kinds) k.name])))
          .go();
      await clearCursors(accountId, services: services);
    } catch (e) {
      AppLogger.warning('DAV: записи ящика не стёрты — $e');
    }
  }
}

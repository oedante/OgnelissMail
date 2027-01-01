// lib/services/mail/account_services.dart
//
// Службы ящика (01.01.2027, ТЗ 6.1): адрес и состояние — по id ящика, у
// каждой службы своё. Отказ контактов не мешает календарю; «не дозвонились» не
// путается с «службы нет»; сменился сервер или логин ящика — прежние сведения
// не действуют.
//
// Читать — из памяти (экранам нужно сразу), хранится в базе. Сведения без
// базы (тесты) живут до закрытия.

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:mail_engine/mail_engine.dart' show ServiceState;
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../data/database/app_database.dart';
import '../../data/models/account_model.dart';

enum MailService { calendar, contacts }

abstract final class AccountServices {
  static const _oldPrefix = 'dav_found_';

  static final Map<(String, MailService), ServiceBinding> _map = {};
  static Future<void>? _loading;

  @visibleForTesting
  static void reset() {
    _map.clear();
    _loading = null;
  }

  /// Один раз за запуск; не удалось — в следующий вызов ещё раз.
  static Future<void> load() => _loading ??= _load();

  static Future<void> _load() async {
    final db = AppDatabase.current;
    try {
      if (db != null) {
        for (final r in await db.select(db.serviceBindings).get()) {
          final s = MailService.values.asNameMap()[r.service];
          if (s != null) _map.putIfAbsent((r.accountId, s), () => r);
        }
      }
      await _moveOld();
    } catch (e) {
      _loading = null;
      AppLogger.warning('Службы ящиков не прочитаны — $e');
    }
  }

  /// Найденное прежними версиями — из настроек. «Не нашлось» не переносится:
  /// раньше так записывалась и недоступная сеть.
  static Future<void> _moveOld() async {
    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().where((k) => k.startsWith(_oldPrefix)).toList()) {
      final id = key.substring(_oldPrefix.length);
      Object? m;
      try {
        m = jsonDecode(prefs.getString(key) ?? '{}');
      } catch (_) {}
      if (m is Map) {
        for (final (s, url) in [(MailService.calendar, m['cal']), (MailService.contacts, m['card'])]) {
          if (url is! String || url.isEmpty || _map.containsKey((id, s))) continue;
          await _save(ServiceBinding(
              accountId: id,
              service: s.name,
              endpoint: url,
              state: ServiceState.available.name,
              profile: '',
              checkedAt: DateTime.tryParse('${m['at']}'),
              failures: 0));
        }
      }
      await prefs.remove(key);
    }
  }

  static Future<void> _save(ServiceBinding b) async {
    final s = MailService.values.byName(b.service);
    _map[(b.accountId, s)] = b;
    final db = AppDatabase.current;
    if (db != null) await db.into(db.serviceBindings).insertOnConflictUpdate(b);
  }

  /// Настройки ящика, от которых зависит, где его службы.
  static String profileOf(AccountModel a) =>
      [a.type.name, a.email, a.username, a.imapServer ?? ''].map((v) => v.trim().toLowerCase()).join('|');

  static ServiceBinding? of(AccountModel a, MailService s) {
    final b = _map[(a.id, s)];
    return b == null || (b.profile.isNotEmpty && !_isOwn(b) && b.profile != profileOf(a)) ? null : b;
  }

  // ── Свой сервер службы (01.01.2027, A5) ──
  // Календарь или контакты живут не там, где почта (Nextcloud и подобные):
  // адрес и логин указал человек. От сервера и логина почты они не зависят, и
  // поиск их не заменяет. Пароль — в защищённом хранилище (DavCredentials).

  static const _ownMark = 'own|';
  static bool _isOwn(ServiceBinding b) => b.profile.startsWith(_ownMark) && b.endpoint != null;

  static ({String url, String login})? own(String accountId, MailService s) {
    final b = _map[(accountId, s)];
    return b == null || !_isOwn(b) ? null : (url: b.endpoint!, login: b.profile.substring(_ownMark.length));
  }

  static Future<void> setOwn(String accountId, MailService s, {required String url, required String login}) =>
      _save(ServiceBinding(
          accountId: accountId,
          service: s.name,
          endpoint: url,
          state: ServiceState.available.name,
          profile: '$_ownMark$login',
          checkedAt: DateTime.now(),
          failures: 0));

  /// Забыть всё о службе: искать заново.
  static Future<void> clear(String accountId, MailService s) async {
    _map.remove((accountId, s));
    final db = AppDatabase.current;
    if (db != null) {
      await (db.delete(db.serviceBindings)..where((t) => t.accountId.equals(accountId) & t.service.equals(s.name))).go();
    }
  }

  static String? endpoint(AccountModel a, MailService s) => of(a, s)?.endpoint;

  static ServiceState state(String accountId, MailService s) => ServiceState.of(_map[(accountId, s)]?.state);

  /// Сведения ящика собраны с другим сервером или логином.
  static bool moved(AccountModel a) =>
      MailService.values.any((s) => _map.containsKey((a.id, s)) && of(a, s) == null);

  /// Пора ли искать службу, адрес которой ещё не известен.
  static bool due(AccountModel a, MailService s) {
    final b = of(a, s);
    if (b == null) return true;
    if (b.endpoint != null) return false;
    return b.retryAt == null || !DateTime.now().isBefore(b.retryAt!);
  }

  /// Не дозвонились — скоро ещё раз, потом всё реже: у многих серверов IMAP
  /// порт 443 закрыт навсегда.
  static const _again = [
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(hours: 1),
    Duration(hours: 6),
    Duration(hours: 24),
  ];

  /// Итог поиска службы.
  static Future<void> found(AccountModel a, MailService s, ServiceState state, {String? endpoint}) async {
    // Пока искали, человек мог указать свой сервер — он главнее.
    if (own(a.id, s) != null) return;
    final failures = state == ServiceState.unreachable ? (of(a, s)?.failures ?? 0) + 1 : 0;
    final now = DateTime.now();
    await _save(ServiceBinding(
      accountId: a.id,
      service: s.name,
      endpoint: endpoint,
      state: state.name,
      profile: profileOf(a),
      checkedAt: now,
      retryAt: switch (state) {
        ServiceState.available => null,
        ServiceState.unreachable => now.add(_again[(failures - 1).clamp(0, _again.length - 1)]),
        ServiceState.needsAuth || ServiceState.forbidden => now.add(const Duration(days: 1)),
        _ => now.add(const Duration(days: 7)),
      },
      failures: failures,
    ));
  }

  // ── Отказ в доступе: пауза ──

  static bool paused(String accountId, MailService s) {
    final b = _map[(accountId, s)];
    return b != null &&
        b.state == ServiceState.forbidden.name &&
        b.retryAt != null &&
        DateTime.now().isBefore(b.retryAt!);
  }

  /// Ответ сервера при работе: [pause] — отказал, столько не спрашивать;
  /// null — отвечает. Найденный адрес остаётся.
  static Future<void> note(String accountId, MailService s, {Duration? pause}) async {
    final b = _map[(accountId, s)];
    final next = pause == null ? ServiceState.available : ServiceState.forbidden;
    if (pause == null && (b == null || b.state == next.name)) return;
    final now = DateTime.now();
    final row = ServiceBinding(
        accountId: accountId,
        service: s.name,
        endpoint: b?.endpoint,
        state: next.name,
        profile: b?.profile ?? '',
        checkedAt: now,
        retryAt: pause == null ? null : now.add(pause),
        failures: 0);
    try {
      await _save(row);
    } catch (e) {
      AppLogger.warning('Состояние службы не сохранено — $e');
    }
  }

  /// Человек обновил вручную, сменил пароль или появилась другая сеть
  /// ([onlyUnreachable]) — не ждать срока. Только что проверенное (5 минут)
  /// при смене сети не трогаем: сеть «моргает».
  static Future<void> retryNow({String? accountId, bool onlyUnreachable = false}) async {
    await load();
    final now = DateTime.now();
    for (final b in _map.values.toList()) {
      if (accountId != null && b.accountId != accountId || b.retryAt == null) continue;
      if (onlyUnreachable &&
          (b.state != ServiceState.unreachable.name ||
              b.checkedAt != null && now.difference(b.checkedAt!) < _again.first)) {
        continue;
      }
      try {
        await _save(b.copyWith(retryAt: const Value(null), failures: 0));
      } catch (_) {}
    }
  }

  /// [keepOwn] — пересинхронизация: указанное человеком остаётся.
  static Future<void> forget(String accountId, {bool keepOwn = false}) async {
    _map.removeWhere((k, b) => k.$1 == accountId && !(keepOwn && _isOwn(b)));
    try {
      await (await SharedPreferences.getInstance()).remove('$_oldPrefix$accountId');
      final db = AppDatabase.current;
      if (db != null) {
        await (db.delete(db.serviceBindings)
              ..where((t) =>
                  t.accountId.equals(accountId) & (keepOwn ? t.profile.like('$_ownMark%').not() : const Constant(true))))
            .go();
      }
    } catch (e) {
      AppLogger.warning('Службы ящика не стёрты — $e');
    }
  }
}

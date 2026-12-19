// lib/services/contacts/person_name_directory.dart
// Полное ФИО человека по адресу (1.5.9): в редакторе получатель показывался
// так, как его записал Exchange в адресной книге или прежнем письме —
// «Смирнов, Андрей». Здесь ищется самое полное написание того же имени:
//  1. контакты на телефоне (фамилия, имя, отчество);
//  2. письма этого человека в ящике (имя отправителя — у корпоративной
//     почты обычно полное ФИО);
//  3. адресная книга организации (Exchange), если выше не нашлось ФИО.
// Результат запоминается на время работы приложения; ответ адресной книги —
// ещё и на неделю (2.7.23): раньше при каждом запуске ФИО участников встреч
// спрашивались заново, вместе с фото — по 30–60 КБ на человека (журнал
// владельца 17.12.2026: один коллега — до 15 запросов за день).

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/person_names.dart';
import '../../core/logging/app_logger.dart';
import '../../data/models/account_model.dart';
import '../../data/providers/database_provider.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../mail/engine/mail_engine_service.dart';
import '../mail/own_addresses.dart';
import '../../features/mail/providers/mail_providers.dart' show accountsProvider;

final personNameDirectoryProvider = Provider<PersonNameDirectory>((ref) => PersonNameDirectory(ref));

class PersonNameDirectory {
  PersonNameDirectory(this._ref);
  final Ref _ref;

  /// Адрес (нижний регистр) → найденное ФИО.
  final Map<String, String?> _known = {};
  final Map<String, Future<String?>> _inflight = {};

  // ── Ответы адресной книги между запусками ──
  // Адрес → (когда спросили, имя из книги; '' — в книге нет). Найденное
  // помнится неделю, «нет в книге» — сутки. В настройках, не больше
  // [_dirMax] адресов.
  static const dirKey = 'person_dir_names';
  static const _dirMax = 600;
  static const dirFoundTtl = Duration(days: 7);
  static const dirMissTtl = Duration(days: 1);
  Map<String, (int, String)>? _dir;
  Timer? _dirSave;

  Map<String, (int, String)> _dirLoad() {
    final cached = _dir;
    if (cached != null) return cached;
    final out = <String, (int, String)>{};
    try {
      final raw = _ref.read(sharedPrefsProvider).getString(dirKey);
      if (raw != null) {
        (jsonDecode(raw) as Map).forEach((k, v) {
          if (v is List && v.length == 2 && v[0] is num && v[1] is String) out['$k'] = ((v[0] as num).toInt(), v[1] as String);
        });
      }
    } catch (_) {}
    return _dir = out;
  }

  /// Имя из адресной книги, спрошенное недавно: null — не спрашивали или
  /// давно; '' — в книге нет.
  @visibleForTesting
  String? savedDirectoryName(String email, {DateTime? now}) {
    final hit = _dirLoad()[email];
    if (hit == null) return null;
    final age = (now ?? DateTime.now()).millisecondsSinceEpoch - hit.$1;
    final ttl = hit.$2.isEmpty ? dirMissTtl : dirFoundTtl;
    return age >= 0 && age < ttl.inMilliseconds ? hit.$2 : null;
  }

  void _dirRemember(String email, String name) {
    final m = _dirLoad();
    m.remove(email);
    m[email] = (DateTime.now().millisecondsSinceEpoch, name);
    while (m.length > _dirMax) {
      m.remove(m.keys.first);
    }
    // Запись — одна на серию: ФИО участников встречи приходят пачкой.
    _dirSave?.cancel();
    _dirSave = Timer(const Duration(seconds: 2), () {
      try {
        unawaited(_ref.read(sharedPrefsProvider).setString(dirKey, jsonEncode({
          for (final e in m.entries) e.key: [e.value.$1, e.value.$2],
        })));
      } catch (e) {
        AppLogger.debug('ФИО из адресной книги: не записано — $e');
      }
    });
  }

  /// Самое полное написание имени для [email]; null — не найдено.
  /// [account] — ящик, в письмах и адресной книге которого искать.
  Future<String?> fullName(String email, {AccountModel? account}) {
    final e = email.trim().toLowerCase();
    if (e.isEmpty || !e.contains('@')) return Future<String?>.value();
    if (_known.containsKey(e)) return Future<String?>.value(_known[e]);
    // Блок, а не «=> _inflight.remove(e)»: remove вернул бы этот же Future, и
    // whenComplete ждал бы сам себя — первый запрос не завершался никогда
    // (находилось только со второго раза, из _known; 14.11.2026).
    return _inflight[e] ??= _lookup(e, email.trim(), account).whenComplete(() {
      _inflight.remove(e);
    });
  }

  Future<String?> _lookup(String e, String original, AccountModel? account) async {
    String? best;
    void take(String? v) {
      // Текст вместо имени (спам с подделанным отправителем: «Вам перевод …
      // получить тут https://…») — не имя (2.3.2).
      if (v != null && PersonNames.plausible(v) && PersonNames.better(best, v)) best = PersonNames.clean(v);
    }

    // Свой адрес (письмо себе, 1.5.10) — имя ящика. С 2.3.2 — адрес любого
    // своего ящика, и имена из писем для него не берутся: письмо с
    // подделанным отправителем — вашим же адресом — подписывало плашку
    // получателя чужим текстом (замечание владельца 11.11.2026).
    AccountModel? owner = (account != null && OwnAddresses.isMine(account, e)) ? account : null;
    if (owner == null) {
      try {
        for (final a in _ref.read(accountsProvider)) {
          if (OwnAddresses.isMine(a, e)) {
            owner = a;
            break;
          }
        }
      } catch (_) {}
    }
    if (owner != null) {
      final name = PersonNames.clean(owner.displayName);
      final own = name.isEmpty || name.contains('@') ? null : name;
      _known[e] = own;
      return own;
    }

    try {
      final db = _ref.read(databaseProvider);
      final rows = await (db.select(db.contacts)
            ..where((c) => c.email.lower().equals(e))
            ..limit(5))
          .get();
      for (final r in rows) {
        take([r.lastName, r.firstName, r.middleName].where((s) => s != null && s.trim().isNotEmpty).join(' '));
        take(r.displayName);
      }
      if (account != null) {
        // По индексу idx_emails_sender (ящик + адрес отправителя).
        final q = db.selectOnly(db.emails)
          ..addColumns([db.emails.fromName])
          ..where(db.emails.accountId.equals(account.id) &
              db.emails.fromEmail.isIn({e, original}.toList()) &
              db.emails.fromName.isNotNull())
          ..orderBy([OrderingTerm(expression: db.emails.receivedAt, mode: OrderingMode.desc)])
          ..limit(5);
        var found = await q.get();
        // Адрес в письмах записан другим регистром («I.Petrov@…» при
        // вставленном «i.petrov@…», 1.5.10): без индекса, но LIMIT без
        // сортировки останавливает просмотр на первых совпадениях.
        if (found.isEmpty) {
          final q2 = db.selectOnly(db.emails)
            ..addColumns([db.emails.fromName])
            ..where(db.emails.accountId.equals(account.id) &
                db.emails.fromEmail.lower().equals(e) &
                db.emails.fromName.isNotNull())
            ..limit(5);
          found = await q2.get();
        }
        for (final r in found) {
          take(r.read(db.emails.fromName));
        }
      }
    } catch (_) {}

    if (PersonNames.words(best) < 3 &&
        account != null &&
        (account.usesEas || account.hasEwsExtras || account.isExchange)) {
      final saved = savedDirectoryName(e);
      if (saved != null) {
        if (saved.isNotEmpty) take(saved);
      } else {
        try {
          // Запись книги без фото (2.7.23): для имени фото не нужно, а с ним
          // ответ на человека — 30–60 КБ вместо одного.
          final p = await _ref
              .read(mailEngineServiceProvider)
              .directoryEntry(account, e)
              .timeout(const Duration(seconds: 6));
          String? dir;
          for (final v in [p?.fullName, p?.displayName]) {
            if (v != null && PersonNames.plausible(v) && PersonNames.better(dir, v)) dir = PersonNames.clean(v);
          }
          take(dir);
          _dirRemember(e, dir ?? '');
        } catch (_) {
          // Нет связи, книга молчит после сбоя — не «нет в книге»: спросим
          // в другой раз.
        }
      }
    }
    // Последнее: этому человеку писали — имя из адресатов своих писем
    // («Иванов Иван Иванович <ivanov@…>» в «Кому»). Без индекса, первые
    // совпадения.
    if ((best ?? '').isEmpty && account != null) {
      try {
        final db = _ref.read(databaseProvider);
        final q = db.selectOnly(db.emails)
          ..addColumns([db.emails.toRecipients, db.emails.ccJson])
          ..where(db.emails.accountId.equals(account.id) &
              (db.emails.toRecipients.lower().like('%$e%') | db.emails.ccJson.lower().like('%$e%')))
          ..limit(3);
        for (final r in await q.get()) {
          for (final raw in [r.read(db.emails.toRecipients), r.read(db.emails.ccJson)]) {
            if (raw == null || raw.isEmpty) continue;
            try {
              for (final m in (jsonDecode(raw) as List).whereType<Map>()) {
                if ((m['email'] as String? ?? '').trim().toLowerCase() != e) continue;
                take((m['displayName'] ?? m['name']) as String?);
              }
            } catch (_) {}
          }
        }
      } catch (_) {}
    }
    // «Не нашли» не запоминаем (1.5.10): адресная книга могла не ответить
    // (нет сети), а письма этого человека — ещё не загрузиться.
    if (best != null) _known[e] = best;
    return best;
  }
}

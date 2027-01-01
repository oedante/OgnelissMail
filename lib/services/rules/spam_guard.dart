// lib/services/rules/spam_guard.dart
// Защита от спама на устройстве (01.12.2026, решение владельца: «делай 1 и
// 2» — без внешних служб и списков, по ресурсам почти даром):
//
//  1. «В спам» запоминает отправителя: адрес блокируется правилом
//     отправителя (как «Заблокировать», SenderRulesNotifier) — следующие
//     письма с него сразу уходят в «Спам», без уведомления. Только адрес, не
//     домен. Не блокируются надёжные ([isProtected]): контакты, VIP, свои
//     адреса, коллеги по корпоративному домену, люди, которым вы писали, и
//     те, кого отметили «Не спам». «Не спам» снимает блокировку адреса и
//     запоминает его надёжным. Блокировка — в «Заблокированных отправителях»
//     (Настройки → VIP и правила), её можно снять там.
//  2. Отметки спама сервера (server_spam.dart): письмо, которое сервер
//     пометил спамом, но оставил во «Входящих», — в «Спам», кроме надёжных.
//
// Оба шага выключаются в «Настройки → Защита писем → Спам».

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../data/models/account_model.dart';
import '../../data/models/contact_model.dart' show ContactSource;
import '../../data/models/email_model.dart';
import '../../data/models/folder_model.dart';
import '../../data/providers/database_provider.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../mail/email_actions_service.dart';
import '../mail/focus_mode_service.dart' show focusModeProvider;
import '../mail/own_addresses.dart';
import '../mail/server_spam.dart';
import '../mail/special_folders.dart';
import 'device_rules_service.dart' show RuleNotify, RuleOutcome;
import 'sender_rules_service.dart';

final spamGuardProvider = Provider<SpamGuard>((ref) => SpamGuard(ref));

class SpamGuard {
  /// «Запоминать отправителей спама» (по умолчанию — да).
  static const learnKey = 'spam_learn_v1';

  /// «Отметки спама от сервера» (по умолчанию — да).
  static const serverMarksKey = 'spam_server_marks_v1';

  /// Отмеченные «Не спам» — надёжные (последние [_maxTrusted]).
  static const trustedKey = 'spam_trusted_v1';
  static const _maxTrusted = 500;

  final Ref _ref;
  SpamGuard(this._ref);

  SharedPreferences get _prefs => _ref.read(sharedPrefsProvider);

  bool get learnOn => _prefs.getBool(learnKey) ?? true;
  bool get serverMarksOn => _prefs.getBool(serverMarksKey) ?? true;
  Future<void> setLearn(bool on) => _prefs.setBool(learnKey, on);
  Future<void> setServerMarks(bool on) => _prefs.setBool(serverMarksKey, on);

  List<String> get trusted => _prefs.getStringList(trustedKey) ?? const [];

  static String _addr(String email) => email.trim().toLowerCase();

  /// Надёжный отправитель: его адрес не блокируется после «В спам», его
  /// письма не переносятся в «Спам» по отметке сервера.
  Future<bool> isProtected(AccountModel account, String fromEmail) async {
    final a = _addr(fromEmail);
    final at = a.lastIndexOf('@');
    if (at <= 0 || at == a.length - 1) return true; // без адреса — не трогаем
    if (OwnAddresses.isMine(account, a)) return true;
    final domain = a.substring(at + 1);
    final own = _addr(account.email);
    final ownDomain = own.contains('@') ? own.substring(own.lastIndexOf('@') + 1) : '';
    // Коллеги по корпоративному домену (не gmail.com и т. п.).
    if (domain == ownDomain && !publicMailDomains.contains(domain)) return true;
    if (trusted.contains(a)) return true;
    try {
      if (_ref.read(focusModeProvider).vipEmails.any((v) => _addr(v) == a)) return true;
    } catch (_) {}
    try {
      final db = _ref.read(databaseProvider);
      // Контакты (Exchange, Google, телефон) и VIP; «из переписки» — нет:
      // настойчивый рассыльщик набирает счёт сам.
      final rows = await (db.select(db.contacts)..where((c) => c.email.lower().equals(a))).get();
      if (rows.any((r) => r.source != ContactSource.fromMail.index || r.isVip)) return true;
      // Вы ему писали — письмо от него в «Отправленных».
      final sent = await db.folderIdOfType(account.id, FolderType.sent.index);
      if (sent != null) {
        // Адрес — целиком и буквально: в LIKE «_» значит «любой знак», и
        // похожий чужой адрес считался бы знакомым.
        final hit = await db
            .customSelect(
              'SELECT 1 FROM emails WHERE account_id = ? AND folder_id = ? AND instr(lower(to_recipients), ?) > 0 LIMIT 1',
              variables: [
                Variable.withString(account.id),
                Variable.withString(sent),
                Variable.withString('"email":${jsonEncode(a)}'),
              ],
              readsFrom: {db.emails},
            )
            .get();
        if (hit.isNotEmpty) return true;
      }
    } catch (e) {
      AppLogger.debug('Спам: проверка отправителя — $e');
    }
    return false;
  }

  /// Запомнит ли «В спам» отправителя [email] (для подписи «Вернуть»).
  Future<bool> willLearn(AccountModel account, EmailModel email) async =>
      learnOn && !await isProtected(account, email.from.email);

  /// После «В спам»: заблокировать адрес отправителя в этом ящике. true —
  /// заблокирован (раньше не был).
  Future<bool> learnSpam(AccountModel account, EmailModel email) async {
    final a = _addr(email.from.email);
    // Сам отправил в спам — больше не «надёжный».
    final t = trusted;
    if (t.contains(a)) await _prefs.setStringList(trustedKey, [for (final x in t) if (x != a) x]);
    if (!learnOn || await isProtected(account, a)) return false;
    final rules = _ref.read(senderRulesProvider.notifier);
    if (rules.blockFor(a, accountId: account.id) != null) return false;
    rules.add(a, SenderAction.block, accountId: account.id);
    AppLogger.info('Спам: отправитель ${AppLogger.mask(a)} запомнен — следующие письма сразу в «Спам»');
    return true;
  }

  /// «Не спам»: снять блокировку именно этого адреса (блокировки домена,
  /// заданные вручную, остаются) и запомнить отправителя надёжным.
  Future<void> learnNotSpam(EmailModel email) async {
    final a = _addr(email.from.email);
    if (!a.contains('@')) return;
    final rules = _ref.read(senderRulesProvider.notifier);
    for (final r in [..._ref.read(senderRulesProvider)]) {
      if (r.action == SenderAction.block && r.pattern == a) rules.remove(r.id);
    }
    final t = [for (final x in trusted) if (x != a) x, a];
    await _prefs.setStringList(trustedKey, t.length > _maxTrusted ? t.sublist(t.length - _maxTrusted) : t);
  }

  /// Новые письма «Входящих» с отметкой спама сервера — в «Спам», без
  /// уведомления. Нет папки «Спам» — письмо остаётся (не удаляем).
  Future<Map<String, RuleOutcome>> applyServerMarks(AccountModel account, List<EmailModel> mails) async {
    final marked = [for (final e in mails) if (ServerSpamHints.take(account.id, e.id)) e];
    if (marked.isEmpty || !serverMarksOn) return const {};
    final db = _ref.read(databaseProvider);
    final junk = await SpecialFolders.resolve(db, _prefs, account.id, SpecialKind.junk);
    if (junk == null) return const {};
    final actions = _ref.read(emailActionsProvider);
    final out = <String, RuleOutcome>{};
    for (final e in marked) {
      if (e.folderId == junk || await isProtected(account, e.from.email)) continue;
      try {
        await actions.moveTo(account, e.id, e.folderId, junk, keepUnread: true);
        out[e.id] = const RuleOutcome(RuleNotify.none, true);
        AppLogger.info('Спам: сервер пометил письмо от ${AppLogger.mask(e.from.email)} — перенесено в «Спам»');
      } catch (err) {
        AppLogger.warning('Спам: перенос по отметке сервера не удался — $err');
      }
    }
    return out;
  }
}

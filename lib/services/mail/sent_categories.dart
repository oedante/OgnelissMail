// lib/services/mail/sent_categories.dart
// Категории своего письма — сразу при написании (29.11.2026, просьба
// владельца: «можем категорию выбирать сразу при отправке?»).
//
// Id отправленного письма заранее неизвестен (его даёт сервер, когда копия
// ложится в «Отправленные»). Окно письма запоминает тему, первого адресата,
// время и категории; когда письмо появляется в «Отправленных», оно получает
// эти категории — у Exchange на сервере (видны в Outlook), у остальных — на
// телефоне. Так же, как отметка «На контроле» при отправке (ControlService).

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../data/models/email_model.dart';

class SentCategories {
  SentCategories._();

  static const _key = 'sent_categories_pending_v1';

  /// Запомнить категории письма, которое уходит. [notBefore] — отправка
  /// по расписанию: копия в «Отправленных» появится не раньше.
  static Future<void> addPending({
    required String accountId,
    required String subject,
    required String firstTo,
    required List<String> categories,
    DateTime? notBefore,
  }) async {
    final cats = [for (final c in categories) if (c.trim().isNotEmpty) c.trim()];
    if (cats.isEmpty) return;
    try {
      final p = await SharedPreferences.getInstance();
      final list = _read(p)
        ..add({
          'a': accountId,
          's': _norm(subject),
          't': firstTo.trim().toLowerCase(),
          'at': (notBefore ?? DateTime.now()).millisecondsSinceEpoch,
          'c': cats,
        });
      await p.setString(_key, jsonEncode(list));
    } catch (_) {}
  }

  static List<Map<String, dynamic>> _read(SharedPreferences p) {
    try {
      final raw = p.getString(_key);
      if (raw == null) return [];
      final now = DateTime.now().millisecondsSinceEpoch;
      // Старше трёх дней от планового времени — уже не найдётся.
      return (jsonDecode(raw) as List)
          .map((e) => Map<String, dynamic>.from(e as Map))
          .where((e) => now - (e['at'] as int) < const Duration(days: 3).inMilliseconds)
          .toList();
    } catch (_) {
      return [];
    }
  }

  static String _norm(String s) => s.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  /// Новые письма «Отправленных»: совпавшие с запомненными — письмо и его
  /// категории (каждое запомненное — один раз).
  static Future<List<({EmailModel email, List<String> categories})>> matchSent(
      String accountId, List<EmailModel> sent) async {
    if (sent.isEmpty) return const [];
    try {
      final p = await SharedPreferences.getInstance();
      final list = _read(p);
      if (!list.any((e) => e['a'] == accountId)) return const [];
      final out = <({EmailModel email, List<String> categories})>[];
      for (final m in sent) {
        final subj = _norm(m.subject);
        final to = m.to.isEmpty ? '' : m.to.first.email.trim().toLowerCase();
        final i = list.indexWhere((e) =>
            e['a'] == accountId &&
            e['s'] == subj &&
            e['t'] == to &&
            m.receivedAt.millisecondsSinceEpoch >= (e['at'] as int) - const Duration(minutes: 5).inMilliseconds);
        if (i < 0) continue;
        out.add((email: m, categories: [for (final c in (list[i]['c'] as List)) '$c']));
        list.removeAt(i);
      }
      if (out.isNotEmpty) await p.setString(_key, jsonEncode(list));
      return out;
    } catch (err) {
      AppLogger.debug('Категории отправленного: $err');
      return const [];
    }
  }
}

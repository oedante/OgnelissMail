// lib/services/notifications/handled_mail.dart
// Уведомление о письме, прочитанном или удалённом не в приложении
// (12.12.2026, владелец: «Если письмо прочитано на компьютере, а не в
// приложении, то уведомление о новом письме сохраняется. Можно ли его
// убирать, если с сервера приходит информация о прочтении письма?»).
//
// После синхронизации ящика уведомления о его письмах сверяются с базой:
// письмо прочитано (в папке, о которой уведомляем) или удалено с сервера —
// уведомление снимается. Что именно видно в шторке, ОС сообщает по-разному:
// - Android — только номер уведомления (содержимое плагин не отдаёт); номер
//   письма — NotificationService.notificationIdForEmail(ящик, письмо),
//   поэтому номера считаются от прочитанных и удалённых писем ящика;
// - iPhone и Mac — содержимое (payload): ящик, письмо, а у уведомлений
//   расширения iPhone (C1) — Message-ID вместо письма.

import 'dart:convert';

import 'package:flutter_local_notifications/flutter_local_notifications.dart' show ActiveNotification;

import 'notification_service.dart';

/// Уведомление о письме, которое сейчас видно.
class ShownMail {
  const ShownMail({required this.id, this.accountId, this.emailId, this.mid});

  /// Номер уведомления (для снятия).
  final int id;

  /// Ящик, письмо и Message-ID — только iPhone и Mac (из payload).
  final String? accountId;
  final String? emailId;
  final String? mid;

  /// Содержимого нет (Android): чьё это письмо, видно только по номеру.
  bool get bare => accountId == null;

  /// Уведомление о письме из ответа ОС; null — не о письме (напоминание,
  /// встреча, сводное «N новых писем»).
  static ShownMail? of(ActiveNotification n) {
    final payload = n.payload;
    if (payload != null && payload.isNotEmpty) {
      final Object? m;
      try {
        m = jsonDecode(payload);
      } catch (_) {
        return null;
      }
      if (m is! Map || m['type'] != 'email') return null;
      final acc = m['accountId'];
      if (acc is! String || acc.isEmpty) return null;
      final email = m['emailId'] is String ? m['emailId'] as String : '';
      final mid = m['mid'] is String ? (m['mid'] as String).trim() : '';
      if (email.isNotEmpty) {
        // Только уведомление о новом письме (и «не доставлено» — под тем же
        // номером): у напоминания «Посмотреть позже» о том же письме свой
        // номер, его не трогаем.
        final id = NotificationService.notificationIdForEmail(acc, email);
        if (n.id != null && n.id != 0 && n.id != id) return null;
        return ShownMail(id: id, accountId: acc, emailId: email);
      }
      // Уведомление расширения iPhone: номер — от Message-ID (MailCheck.post).
      if (mid.isNotEmpty) return ShownMail(id: NotificationService.stableId('ext|$acc|$mid'), accountId: acc, mid: mid);
      return null;
    }
    final id = n.id;
    if (id == null) return null;
    final ch = n.channelId;
    final mail = ch == null
        ? (n.groupKey ?? '').startsWith('email_')
        : ch.startsWith('email_default') || ch.startsWith('email_vip') || ch == 'email_quiet';
    return mail ? ShownMail(id: id) : null;
  }
}

/// Письмо ящика из базы — для сверки.
typedef MailRowState = ({String id, String folderId, bool read, String? mid});

abstract final class HandledMail {
  /// Message-ID для сравнения: без пробелов, скобок и регистра (в базе и у
  /// расширения iPhone он может быть записан со скобками и без).
  static String midKey(String mid) {
    var m = mid.trim().toLowerCase();
    if (m.startsWith('<')) m = m.substring(1);
    if (m.endsWith('>')) m = m.substring(0, m.length - 1);
    return m.trim();
  }

  /// Номера уведомлений ящика [accountId], которые пора снять.
  ///
  /// [rows] — письма ящика: недавние (для Android) и все, найденные по
  /// письмам и Message-ID из [shown] (нет в [rows] — нет в базе). [gone] —
  /// удалены с сервера в этой
  /// синхронизации. [notifies] — папка, о письмах которой уведомляем:
  /// прочитанное в «Отправленных» не снимает уведомление «письмо не
  /// доставлено» (оно под номером отправленного письма).
  static Set<int> pick({
    required String accountId,
    required List<ShownMail> shown,
    required List<MailRowState> rows,
    Set<String> gone = const {},
    required bool Function(String folderId) notifies,
  }) {
    if (shown.isEmpty) return const {};
    final byId = {for (final r in rows) r.id: r};
    final byMid = <String, List<MailRowState>>{};
    for (final r in rows) {
      final m = r.mid == null ? '' : midKey(r.mid!);
      if (m.isNotEmpty) (byMid[m] ??= []).add(r);
    }
    bool handled(MailRowState r) => r.read && notifies(r.folderId);
    // Android: номера уведомлений прочитанных и удалённых писем ящика.
    Set<int>? bareIds;
    Set<int> bare() => bareIds ??= {
          for (final r in rows)
            if (handled(r)) NotificationService.notificationIdForEmail(accountId, r.id),
          for (final g in gone) NotificationService.notificationIdForEmail(accountId, g),
        };

    final out = <int>{};
    for (final s in shown) {
      if (s.bare) {
        if (bare().contains(s.id)) out.add(s.id);
        continue;
      }
      if (s.accountId != accountId) continue;
      final email = s.emailId;
      if (email != null) {
        final r = byId[email];
        // Письма в базе больше нет ([rows] ищет и по письмам из [shown]) —
        // удалили или переложили не в приложении: уведомление вело бы в
        // никуда.
        if (r == null || handled(r)) out.add(s.id);
        continue;
      }
      // Расширение iPhone: письмо по Message-ID. Ещё не загружено — ждём;
      // в двух папках (ярлыки Gmail) — снимаем, когда прочитано везде.
      final same = byMid[midKey(s.mid ?? '')];
      if (same != null && same.isNotEmpty && same.every((r) => r.read)) out.add(s.id);
    }
    return out;
  }
}

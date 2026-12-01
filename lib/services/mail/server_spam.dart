// lib/services/mail/server_spam.dart
// Отметки спама от сервера (01.12.2026, решение владельца: «делай 1 и 2»).
//
// Многие серверы — корпоративные, хостинги, свои — не переносят спам в
// папку, а помечают письмо заголовком и кладут во «Входящие»: SpamAssassin
// (X-Spam-Flag: YES, X-Spam-Status: Yes, …), rspamd (X-Spam: Yes), Яндекс
// (X-Yandex-Spam: 4), Microsoft (X-Forefront-Antispam-Report: …SFV:SPM).
// Решение принял сервер — приложение лишь доделывает перенос в «Спам»
// (SpamGuard.applyServerMarks), до уведомления. Заголовки читаются тем же
// запросом, что Authentication-Results и List-Unsubscribe, — почти даром.

/// Заголовки отметок спама — для запроса заголовков IMAP.
const serverSpamHeaders = [
  'X-SPAM-FLAG',
  'X-SPAM-STATUS',
  'X-SPAM',
  'X-YANDEX-SPAM',
  'X-FOREFRONT-ANTISPAM-REPORT',
];

class ServerSpamMark {
  ServerSpamMark._();

  /// Сервер пометил письмо как спам. [header] — значение заголовка по имени
  /// (без учёта регистра имени); null — заголовка нет.
  static bool isSpam(String? Function(String name) header) {
    bool yes(String? v) {
      final s = (v ?? '').trim().toLowerCase();
      return s == 'yes' || s == 'true' || s.startsWith('yes,') || s.startsWith('yes ');
    }

    if (yes(header('x-spam-flag'))) return true;
    if (yes(header('x-spam-status'))) return true;
    if (yes(header('x-spam'))) return true;
    // Яндекс: 1 — не спам, 4 — спам.
    if ((header('x-yandex-spam') ?? '').trim() == '4') return true;
    // Microsoft 365: вердикт фильтра — SFV:SPM (спам), SFV:BLK (заблокирован).
    final ms = (header('x-forefront-antispam-report') ?? '').toUpperCase().replaceAll(' ', '');
    if (ms.contains('SFV:SPM') || ms.contains('SFV:BLK')) return true;
    return false;
  }
}

/// Письма с отметкой спама за последнюю синхронизацию: их видит разбор
/// новых писем «Входящих» (sync_service → SpamGuard) — без столбца в базе,
/// как DeliveryReportHints.
class ServerSpamHints {
  ServerSpamHints._();

  static final _ids = <String>[];

  static void add(String accountId, String emailId) {
    _ids.add('$accountId|$emailId');
    if (_ids.length > 300) _ids.removeRange(0, _ids.length - 300);
  }

  static bool take(String accountId, String emailId) => _ids.remove('$accountId|$emailId');
}

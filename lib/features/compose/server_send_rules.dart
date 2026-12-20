// Когда ответ или пересылку можно отдать серверу Exchange (ActiveSync
// SmartReply / SmartForward, EWS ReplyToItem / ForwardItem): исходное письмо
// с вложениями и картинками сервер добавит сам, телефон ничего не качает и
// не загружает заново. Только когда результат совпадёт с тем, что на экране.
//
// Решает редактор, отправляют «Исходящие» ([ServerSend] в
// offline_send_service.dart). С 26.11.2026 до 2.7.24 этот путь не
// вызывался, а из окна письма (Android) его не было с 2.5.4 (журнал
// владельца 20.12.2026: пересылка мегабайтного файла скачала его и
// отправила обратно).
import 'package:flutter/foundation.dart' show listEquals;

/// Картинки, вставленные в текст (data:/cid:). Серверные ответ и пересылка
/// берут только новый текст: такие картинки до адресата не дошли бы.
bool hasInlineImages(String html) =>
    RegExp(r'''<img[^>]+src\s*=\s*["']?\s*(?:data:|cid:)''', caseSensitive: false).hasMatch(html);

/// Почему ответ или пересылку нельзя отдать серверу (для журнала); null —
/// можно.
///
/// [reply] — ответ (иначе пересылка); [ews] — ящик Exchange по EWS (иначе
/// ActiveSync). [body] — только новый текст, без цитаты. [hasQuote] —
/// цитата под редактором (не в тексте); [quoteChanged] — её правили,
/// убрали или в ней только выделенный фрагмент. [files] — вложения на
/// экране (приложенные и не скачанные), [originalFiles] — вложения
/// исходного письма без встроенных картинок, по именам.
String? serverSendBlocker({
  required bool reply,
  required bool ews,
  required String body,
  required bool hasQuote,
  required bool quoteChanged,
  required bool smime,
  required bool otherFrom,
  required bool receipts,
  required bool sameAccount,
  required bool fromSearch,
  required List<String> files,
  required List<String> originalFiles,
  required bool bcc,
  required bool recipientsChanged,
}) {
  // Подписанное или зашифрованное письмо сервер дополнить не может.
  if (smime) return 'подпись или шифрование';
  // Сервер добавляет оригинал целиком: цитату правили или убрали —
  // отправляем то, что на экране.
  if (quoteChanged) return 'цитату меняли';
  if (hasInlineImages(body)) return 'картинки в тексте';
  // Другой адрес «От» и запросы отчётов о доставке и прочтении серверные
  // ответ и пересылка не передают.
  if (otherFrom) return 'другой адрес отправителя';
  if (receipts) return 'запрошен отчёт';
  // Исходное письмо в другом ящике («От» сменили) или найдено поиском по
  // серверу (его нет в папке).
  if (!sameAccount) return 'другой ящик';
  if (fromSearch) return 'письмо из поиска';
  if (reply) {
    if (!hasQuote) return 'нет цитаты';
    // Файлы («Ответить с вложениями») сервер в ответ не положит.
    if (files.isNotEmpty) return 'вложения';
    if (bcc) return 'скрытая копия';
    // Exchange (EWS) выбирает получателей ответа сам: только если на
    // экране те же, что предложили при открытии.
    if (ews && recipientsChanged) return 'получателей меняли';
    return null;
  }
  // Простой редактор: цитата уже в тексте — сервер добавил бы оригинал
  // второй раз. Ради вложений это терпимо (как и до 1.5.12), без них —
  // обычная отправка.
  if (!hasQuote && originalFiles.isEmpty) return 'нет цитаты';
  // Набор вложений — тот же, что у оригинала (по именам): сервер приложит
  // именно оригинальные файлы. Не скачанные на телефон тоже считаются —
  // их как раз и приложит сервер.
  if (!listEquals([...files]..sort(), [...originalFiles]..sort())) return 'набор вложений изменён';
  return null;
}

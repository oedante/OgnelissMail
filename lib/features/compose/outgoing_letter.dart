// lib/features/compose/outgoing_letter.dart
// Письмо, собранное к отправке: вложения прочитаны, тело с цитатой, адресаты.
// Вынесено из редактора (01.01.2027): «Отправить» и «Отправить позже» собирали
// его каждая по-своему и расходились. Проверяется без экрана —
// test/unit/outgoing_letter_test.dart.

import 'dart:convert';
import 'dart:typed_data';

import '../../core/logging/app_logger.dart';
import '../../core/platform/file_pick.dart' show ChosenFile;
import '../../data/models/email_model.dart';
import '../../services/mail/image_shrink.dart';
import '../../services/mail/letter_plan.dart';
import '../../services/mail/offline_send_service.dart';

/// Вложение письма: имя, тип и содержимое.
typedef LetterFile = ({String name, String? contentType, Uint8List bytes});

class OutgoingLetter {
  final String accountId;

  /// Адрес, который видно в «Исходящих»; [from] — другой отправитель в самом
  /// письме (псевдоним, общий ящик).
  final String fromEmail;
  final EmailAddress? from;
  final List<EmailAddress> to, cc, bcc;
  final String subject;
  final String bodyHtml;
  final String bodyPlain;
  final String? inReplyTo;
  final List<LetterFile> attachments;
  final List<RemoteAttachment> remoteAttachments;
  final String importance;
  final String? sensitivity;
  final bool requestDeliveryReport, requestReadReceipt;
  final ({String accountId, String emailId})? quoteImages;
  final ({String accountId, String id, String folderId})? dropDraft;

  /// Задача или встреча, которая создаётся, когда письмо ушло.
  final LetterPlan? plan;

  const OutgoingLetter({
    required this.accountId,
    required this.fromEmail,
    this.from,
    required this.to,
    this.cc = const [],
    this.bcc = const [],
    required this.subject,
    required this.bodyHtml,
    this.bodyPlain = '',
    this.inReplyTo,
    this.attachments = const [],
    this.remoteAttachments = const [],
    this.importance = 'Normal',
    this.sensitivity,
    this.requestDeliveryReport = false,
    this.requestReadReceipt = false,
    this.quoteImages,
    this.dropDraft,
    this.plan,
  });

  /// В «Исходящие» на время [at].
  Future<void> queueAt(OfflineSendService queue, DateTime at) => queue.scheduleSend(
        accountId: accountId,
        from: from,
        to: to,
        cc: cc,
        bcc: bcc,
        subject: subject,
        bodyHtml: bodyHtml,
        inReplyTo: inReplyTo,
        attachments: attachments,
        remoteAttachments: remoteAttachments,
        importance: importance,
        sensitivity: sensitivity,
        requestDeliveryReport: requestDeliveryReport,
        requestReadReceipt: requestReadReceipt,
        quoteImages: quoteImages,
        dropDraft: dropDraft,
        plan: plan,
        scheduledAt: at,
      );

  /// В «Исходящие» сейчас, с отсчётом «Отменить» [window]. Возвращает номер
  /// письма в «Исходящих».
  Future<String> queueWithUndo(OfflineSendService queue, Duration window, {ServerSend? server}) =>
      queue.scheduleUndoSend(
        accountId: accountId,
        fromEmail: fromEmail,
        from: from,
        to: to,
        cc: cc,
        bcc: bcc,
        subject: subject,
        bodyHtml: bodyHtml,
        bodyPlain: bodyPlain,
        inReplyTo: inReplyTo,
        attachments: attachments,
        remoteAttachments: remoteAttachments,
        importance: importance,
        sensitivity: sensitivity,
        requestDeliveryReport: requestDeliveryReport,
        requestReadReceipt: requestReadReceipt,
        quoteImages: quoteImages,
        dropDraft: dropDraft,
        plan: plan,
        window: window,
        server: server,
      );
}

/// Файла письма нет на телефоне (кэш очистила система, файл удалили) — письмо
/// без него не уходит.
class MissingFile implements Exception {
  final String name;
  const MissingFile(this.name);

  @override
  String toString() => 'нет файла';
}

/// Прочитать [files] для отправки. Фото уменьшаются до [scale], кроме тех, на
/// которые указал [keep] (уже уменьшены человеком). Файла нет — [MissingFile].
Future<List<LetterFile>> readAttachments(List<ChosenFile> files,
    {double scale = 1, bool Function(ChosenFile f)? keep}) async {
  final result = <LetterFile>[];
  var before = 0, after = 0, count = 0;
  for (final f in files) {
    Uint8List? data;
    try {
      data = await f.readBytes();
    } catch (_) {}
    if (data == null) throw MissingFile(f.name);
    var name = f.name;
    var bytes = data;
    if (scale < 1 && ImageShrink.isShrinkable(name) && !(keep?.call(f) ?? false)) {
      final r = await ImageShrink.shrink(name, bytes, scale);
      before += bytes.length;
      after += r.bytes.length;
      count++;
      name = r.name;
      bytes = r.bytes;
    }
    result.add((name: name, contentType: mimeForName(name), bytes: bytes));
  }
  if (count > 0) {
    AppLogger.info('Фото уменьшены до ${(scale * 100).round()}%: $count шт., '
        '${(before / 1048576).toStringAsFixed(1)} → ${(after / 1048576).toStringAsFixed(1)} МБ');
  }
  return result;
}

/// Тип файла по расширению; null — неизвестен.
String? mimeForName(String name) {
  final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
  // Без типа файл уходит как application/octet-stream: фото HEIC и WebP,
  // видео и приглашения у получателя не открывались просмотром (1.8.13 —
  // добавлены частые типы).
  const m = {
    'pdf': 'application/pdf', 'png': 'image/png', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg',
    'gif': 'image/gif', 'txt': 'text/plain', 'zip': 'application/zip', 'csv': 'text/csv',
    'doc': 'application/msword', 'xls': 'application/vnd.ms-excel',
    'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
    'ppt': 'application/vnd.ms-powerpoint', 'rtf': 'application/rtf',
    'odt': 'application/vnd.oasis.opendocument.text',
    'ods': 'application/vnd.oasis.opendocument.spreadsheet',
    'odp': 'application/vnd.oasis.opendocument.presentation',
    'heic': 'image/heic', 'heif': 'image/heif', 'webp': 'image/webp', 'bmp': 'image/bmp',
    'tif': 'image/tiff', 'tiff': 'image/tiff', 'svg': 'image/svg+xml',
    'mp4': 'video/mp4', 'mov': 'video/quicktime', 'mp3': 'audio/mpeg', 'm4a': 'audio/mp4',
    'wav': 'audio/wav', 'ogg': 'audio/ogg',
    // .eml — без message/rfc822: такую часть нельзя кодировать base64
    // (RFC 2046), и часть серверов отклоняет письмо.
    'ics': 'text/calendar', 'vcf': 'text/vcard',
    'html': 'text/html', 'htm': 'text/html', 'xml': 'application/xml', 'json': 'application/json',
    '7z': 'application/x-7z-compressed', 'rar': 'application/vnd.rar', 'gz': 'application/gzip',
  };
  return m[ext];
}

/// Имена вложений исходного письма (без встроенных картинок), по порядку.
List<String> originalAttachmentNames(String? raw) {
  if (raw == null || raw.isEmpty) return const [];
  try {
    return [
      for (final m in (jsonDecode(raw) as List).whereType<Map>())
        if (!isInlineImage(m)) EmailAttachment.fromMap(Map<String, dynamic>.from(m)).name,
    ]..sort();
  } catch (_) {
    return const [];
  }
}

/// Встроенная картинка (уже в тексте цитаты), а не вложение. Outlook
/// помечает «встроенными» и обычные файлы (PDF, документы с Content-ID) —
/// такие при пересылке терялись (1.6.12): встроенной считаем только
/// картинку.
bool isInlineImage(Map m) {
  if (m['isInline'] != true) return false;
  final mime = (m['mimeType'] ?? m['contentType'] ?? '').toString().toLowerCase();
  if (mime.startsWith('image/')) return true;
  if (mime.isNotEmpty) return false;
  final name = (m['name'] ?? '').toString().toLowerCase();
  return RegExp(r'\.(png|jpe?g|gif|bmp|webp|tiff?)$').hasMatch(name);
}

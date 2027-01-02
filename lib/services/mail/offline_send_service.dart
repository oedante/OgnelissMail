// lib/services/mail/offline_send_service.dart
// Отправка писем через offline queue:
// - Если нет сети → сохраняем в sync_queue
// - При восстановлении связи → отправляем
// - Статус: pending / sending / sent / failed
// - Уведомление при успешной отправке

import 'dart:math' as math;
import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, immutable, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/errors/error_text.dart';
import '../../core/logging/app_logger.dart';
import '../../core/platform/finish_in_background.dart';
import '../notifications/notification_service.dart';
import '../security/mail_classification.dart' show MailLabel;
import '../security/smime_service.dart' show smimeServiceProvider;
import '../../core/network/connectivity_service.dart';
import '../../data/database/app_database.dart';
import '../../data/models/account_model.dart';
import '../../data/models/email_model.dart';
import '../../data/providers/database_provider.dart';
import 'transport/mail_transport.dart';
import '../../features/mail/providers/mail_open_cache.dart' show mailOpenCacheProvider;
import '../../features/mail/providers/mail_providers.dart';
import '../../features/compose/providers/attachment_limit_provider.dart';
import '../../features/settings/providers/settings_provider.dart';
import '../../l10n/app_localizations.dart';
import '../assignments/assignment_service.dart' show assignmentServiceProvider;
import '../calendar/quick_create_service.dart' show quickCreateProvider;
import '../sync/sync_service.dart';
import 'attachment_cache_service.dart' show attachmentCacheProvider;
import 'draft_files.dart';
import 'letter_plan.dart';
import 'sent_placeholder.dart';
import 'engine/mail_engine_service.dart' show MailEngineService, mailEngineServiceProvider;
import 'draft_autosave_service.dart' show DraftData, draftAutosaveProvider;
import 'draft_sync_service.dart' show draftSyncServiceProvider;
import 'email_actions_service.dart' show emailActionsProvider;
import 'package:mail_engine/mail_engine.dart' as me show GatewayBlocked, GatewaySizeRejected, SendOutcomeUnknown, SmtpNotSentException;
import 'package:enough_mail/enough_mail.dart' show SmtpException;
import 'package:uuid/uuid.dart';

/// Письмо не ушло из-за размера: сервер назвал лимит или шлюз перед
/// Exchange не пропустил большое письмо (1.7.2+114). Повтор того же письма
/// не поможет. Редактор письма ловит это исключение и оставляет письмо
/// открытым (раньше письмо, отклонённое по размеру, не попадало ни в
/// очередь, ни в черновики — редактор закрывался, и письмо пропадало).
class MessageTooLargeException implements Exception {
  /// Размер письма, которое не пропустили (байт), если известен.
  final int? sizeBytes;

  /// Лимит, который назвал сервер (байт), если назвал.
  final int? limitBytes;

  /// Не пропустил шлюз перед сервером (а не сам сервер).
  final bool gateway;

  const MessageTooLargeException({this.sizeBytes, this.limitBytes, this.gateway = false});

  @override
  String toString() => 'message_too_large${gateway ? ' (шлюз)' : ''}'
      '${sizeBytes != null ? ', письмо $sizeBytes байт' : ''}'
      '${limitBytes != null ? ', лимит $limitBytes байт' : ''}';
}

/// Вложение письма с сервера, которое ещё не скачано на телефон (1.6.18):
/// пересылка письма, файлы которого не открывали. Скачивается перед
/// отправкой — сразу или из очереди, когда появится связь.
typedef RemoteAttachment = ({
  String accountId,
  String emailId,
  String attachmentId,
  String name,
  String? contentType,
});

final offlineSendProvider = Provider<OfflineSendService>((ref) {
  final service = OfflineSendService(ref);
  ref.onDispose(service.dispose);
  return service;
});

/// Письмо, которое отправляется прямо сейчас без очереди (окно отмены
/// выключено): в «Исходящих» — «Отправляется…», пока сервер не принял.
class OutboxSending {
  final String id;
  final String accountId;
  final String subject;
  final String to;
  final DateTime startedAt;
  const OutboxSending({required this.id, required this.accountId, required this.subject, required this.to, required this.startedAt});
}

/// Ответ или пересылка силами сервера Exchange (ActiveSync SmartReply /
/// SmartForward, EWS ReplyToItem / ForwardItem): исходное письмо с его
/// вложениями и картинками добавляет сервер, телефон ничего не качает и не
/// загружает заново. Решение принимает редактор — только когда результат
/// совпадёт с тем, что на экране; отправляет очередь «Исходящих».
@immutable
class ServerSend {
  const ServerSend({
    required this.reply,
    required this.itemId,
    required this.folderId,
    required this.bodyHtml,
    this.quoteHeader,
    this.replyAll = false,
    this.clientId,
  });

  /// true — ответ, false — пересылка.
  final bool reply;

  /// Исходное письмо: id и папка в базе.
  final String itemId;
  final String folderId;

  /// Только новый текст, без цитаты: оригинал добавит сервер.
  final String bodyHtml;

  /// Шапка цитаты для ActiveSync (сервер дописывает оригинал без неё).
  final String? quoteHeader;
  final bool replyAll;

  /// ClientId ActiveSync: повтор той же отправки сервер не выполнит дважды.
  final String? clientId;

  Map<String, dynamic> toJson() => {
        'kind': reply ? 'reply' : 'forward',
        'itemId': itemId,
        'folderId': folderId,
        'bodyHtml': bodyHtml,
        'quoteHeader': ?quoteHeader,
        if (replyAll) 'replyAll': true,
        'clientId': ?clientId,
      };

  static ServerSend? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final itemId = raw['itemId'], folderId = raw['folderId'], body = raw['bodyHtml'];
    if (itemId is! String || folderId is! String || body is! String) return null;
    return ServerSend(
      reply: raw['kind'] == 'reply',
      itemId: itemId,
      folderId: folderId,
      bodyHtml: body,
      quoteHeader: raw['quoteHeader'] as String?,
      replyAll: raw['replyAll'] == true,
      clientId: raw['clientId'] as String?,
    );
  }
}

enum _ServerOutcome { sent, fallback, skipped }

class OfflineSendService {
  final Ref _ref;

  /// Предельный суммарный размер офлайн-очереди (base64 вложений хранится в
  /// БД). 200 МБ — компромисс: письма с вложениями при недельной работе без
  /// связи поместятся, но база не разрастётся до опасных величин, а чтение
  /// payload не исчерпает память на слабом устройстве.
  static const int maxQueueBytes = 200 * 1024 * 1024;

  OfflineSendService(this._ref);

  /// Отправляемые сейчас без очереди — для «Исходящих» (21.11.2026).
  final ValueNotifier<List<OutboxSending>> sendingNow = ValueNotifier(const []);

  /// Строки для пользователя (уведомления, причина в «не отправлено») на языке
  /// интерфейса: BuildContext в сервисе нет, язык берём из настроек.
  AppLocalizations _l10n() => AppLocalizations(_ref.read(settingsProvider).locale);

  /// Отправить письмо (если онлайн — сразу, если офлайн — в очередь).
  /// iPhone (1.6.44): свернули сразу после «Отправить» — iOS даёт время
  /// доделать отправку ([FinishInBackground]), а не морозит её до открытия.
  Future<bool> sendOrQueue({
    required String accountId,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    /// Метка письма с отметками S/MIME ([MailLabel]) — выбор человека в
    /// редакторе; null — по настройкам ящика ([_labelFor]).
    String? sensitivity,
    List<RemoteAttachment> remoteAttachments = const [],
    /// Адрес отправки «от имени» (1.6.27); null — адрес ящика.
    EmailAddress? from,
    /// Письмо, не принятое по размеру, — исключением
    /// [MessageTooLargeException] (редактор письма оставляет его открытым).
    /// false — в «не отправлено» с причиной и уведомлением.
    bool keepTooLarge = false,
    /// «Запросить подтверждение доставки» (1.9.x, DSN NOTIFY=SUCCESS у SMTP).
    bool requestDeliveryReport = false,
    /// «Запросить уведомление о прочтении» (2.2.0): Disposition-Notification-To
    /// (SMTP, ActiveSync), IsReadReceiptRequested (EWS).
    bool requestReadReceipt = false,
    /// Отправленное — сразу в беседе временной строкой с текстом (2.6.8,
    /// [SentPlaceholder]). Быстрый ответ ставит свою строку сам (с набранным
    /// текстом) — передаёт false.
    bool showInConversation = true,
  }) =>
      FinishInBackground.guard(() async => _sendOrQueue(
            accountId: accountId,
            to: to,
            cc: cc,
            bcc: bcc,
            subject: subject,
            bodyHtml: bodyHtml,
            inReplyTo: inReplyTo,
            attachments: attachments,
            importance: importance,
            sensitivity: sensitivity ?? await _labelFor(accountId, [...to, ...cc, ...bcc]),
            remoteAttachments: remoteAttachments,
            from: from,
            keepTooLarge: keepTooLarge,
            requestDeliveryReport: requestDeliveryReport,
            requestReadReceipt: requestReadReceipt,
            showInConversation: showInConversation,
          ));

  /// Подпись и шифрование письма без выбора человека — по настройкам ящика,
  /// тем же расчётом, что в редакторе. Решается до записи в очередь: письмо
  /// уйдёт таким, каким его отправили, даже если настройки потом поменяли.
  Future<String> _labelFor(String accountId, List<EmailAddress> recipients) async {
    final smime = _ref.read(smimeServiceProvider);
    final account = _ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull;
    if (account != null) return smime.sensitivityFor(account, [for (final r in recipients) r.email]);
    // Ящика в списке нет — защита остаётся требованием, а не снимается молча.
    return const MailLabel()
        .withSmime(sign: smime.signByDefault(accountId), encrypt: smime.encryptByDefault(accountId))
        .encode();
  }

  /// Постоянный id отправки: ClientId у ActiveSync, Message-ID у SMTP.
  static String newClientId() => 'm${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}'
      '${math.Random().nextInt(0x7fffffff).toRadixString(36).padLeft(6, '0')}';

  Future<bool> _sendOrQueue({
    required String accountId,
    required List<EmailAddress> to,
    required List<EmailAddress> cc,
    required List<EmailAddress> bcc,
    required String subject,
    required String bodyHtml,
    required String? inReplyTo,
    required List<({String name, String? contentType, Uint8List bytes})> attachments,
    required String importance,
    required String sensitivity,
    required List<RemoteAttachment> remoteAttachments,
    required EmailAddress? from,
    required bool keepTooLarge,
    required bool requestDeliveryReport,
    required bool requestReadReceipt,
    bool showInConversation = true,
  }) async {
    final connectivity = _ref.read(connectivityServiceProvider);
    // Один ClientId на письмо с первой попытки (07.11.2026, аудит): сервер
    // ActiveSync по нему узнаёт повтор (Status 118) и не отправит дважды.
    // Раньше первая отправка шла без ClientId, а очередь — с новым «q<id>»:
    // при обрыве VPN после приёма письма получатель мог получить дубль.
    final clientId = newClientId();

    if (connectivity.isConnected) {
      int? held;
      // Онлайн — отправляем сразу
      try {
        final accounts = _ref.read(accountsProvider);
        // Аккаунт мог быть удалён (уведомление/очередь пережили удаление) —
        // firstWhere без orElse бросал бы StateError и ронял операцию.
        final account = accounts.where((a) => a.id == accountId).firstOrNull;
        if (account == null) {
          AppLogger.warning('Аккаунт $accountId не найден — операция пропущена');
          return false;
        }
        // Обязательные подпись и шифрование организации.
        sensitivity = _ref.read(smimeServiceProvider).enforce(account, sensitivity);

        // Файлы пересылаемого письма, которых нет на телефоне: качаем сейчас.
        // Не вышло (нет связи с сервером) — письмо ждёт в очереди и уйдёт
        // вместе с ними, а не без них (1.6.18).
        var all = attachments;
        if (remoteAttachments.isNotEmpty) {
          try {
            all = [...attachments, ...await fetchRemoteAttachments(remoteAttachments)];
          } catch (e) {
            AppLogger.warning('Вложения пересылаемого письма не скачаны — письмо в очереди: $e');
            await _enqueue(accountId, to, cc, bcc, subject, bodyHtml, inReplyTo,
                attachments: attachments, importance: importance, sensitivity: sensitivity,
                remoteAttachments: remoteAttachments, from: from, dsn: requestDeliveryReport, mdn: requestReadReceipt);
            _wakeAt(accountId, DateTime.now().add(const Duration(seconds: 60)));
            return false;
          }
        }

        final transport = _ref.read(mailTransportFactoryProvider).forAccount(account);
        // В «Исходящих» — пока сервер не принял (как в Outlook).
        final now = OutboxSending(
          id: clientId,
          accountId: accountId,
          subject: subject,
          to: [for (final r in to) (r.displayName ?? '').trim().isNotEmpty ? r.displayName!.trim() : r.email].join(', '),
          startedAt: DateTime.now(),
        );
        // Письмо — на телефоне до первой попытки (A4, 01.01.2027): раньше
        // закрытое посреди отправки приложение теряло его совсем. Не записалось
        // (очередь полна) — отправляем без записи.
        try {
          held = await _enqueue(accountId, to, cc, bcc, subject, bodyHtml, inReplyTo,
              attachments: all, importance: importance, sensitivity: sensitivity, from: from,
              dsn: requestDeliveryReport, mdn: requestReadReceipt, clientId: clientId, operationType: _inflight);
        } catch (e) {
          AppLogger.info('Письмо не записано на время отправки: $e');
          // Строки в очереди нет — «Исходящие» показывают письмо отсюда.
          sendingNow.value = [...sendingNow.value, now];
        }
        try {
          await _deliver(
              transport,
              account,
              Letter(
                  to: to, cc: cc, bcc: bcc, subject: subject, bodyHtml: bodyHtml, inReplyTo: inReplyTo,
                  attachments: all, importance: importance, sensitivity: sensitivity, from: from,
                  requestDeliveryReport: requestDeliveryReport, requestReadReceipt: requestReadReceipt),
              clientId: clientId,
              queueId: held);
        } finally {
          sendingNow.value = [for (final x in sendingNow.value) if (x.id != clientId) x];
        }

        AppLogger.info('Email sent (${AppLogger.chars(subject)})');
        if (showInConversation) {
          unawaited(_showSentInConversation(account,
              to: to, cc: cc, subject: subject, html: bodyHtml, inReplyTo: inReplyTo, hasAttachments: all.isNotEmpty));
        }
        _afterSent(account);
        return true;
      } catch (e) {
        // Сервер или шлюз не принял письмо по размеру: повторная отправка
        // того же письма не поможет — в очередь не ставим. Лимит, если
        // сервер его назвал, запоминаем. Раньше на этом письмо пропадало:
        // ни очереди, ни черновика, а редактор закрывался.
        final tooLarge = tooLargeOf(e);
        if (tooLarge != null) {
          AppLogger.error('Send failed (размер письма), в очередь не ставим: $e');
          final limit = tooLarge.limitBytes;
          if (limit != null) await _ref.read(attachmentLimitProvider).setLimit(accountId, limit);
          if (keepTooLarge) {
            if (held != null) await _dropRow(held);
            throw tooLarge;
          }
          await _enqueue(replace: held, accountId, to, cc, bcc, subject, bodyHtml, inReplyTo,
              attachments: attachments, importance: importance, sensitivity: sensitivity,
              remoteAttachments: remoteAttachments, from: from, dsn: requestDeliveryReport, mdn: requestReadReceipt,
              operationType: 'send_failed',
              errorMessage: tooLargeText(_l10n(), tooLarge));
          await _notifyNotSent(accountId, 'toolarge_${DateTime.now().millisecondsSinceEpoch}', subject);
          return false;
        }
        AppLogger.error('Send failed, queuing: $e');
        // Шлюз отклонил запрос (18.11.2026): в очередь с понятной причиной,
        // повтор — как у других сбоев, после смены сети — сразу.
        if (e is me.GatewayBlocked) {
          final id = await _enqueue(replace: held, accountId, to, cc, bcc, subject, bodyHtml, inReplyTo,
              attachments: attachments, importance: importance, sensitivity: sensitivity,
              remoteAttachments: remoteAttachments, from: from, dsn: requestDeliveryReport, mdn: requestReadReceipt,
              clientId: clientId, errorMessage: _l10n().tr('offlineErrGateway'));
          _gatewayRefused.add(id);
          _wakeAt(accountId, DateTime.now().add(const Duration(seconds: 30)));
          return false;
        }
        // Таймаут ожидания ответа: сервер мог письмо уже принять. Повторная
        // отправка из очереди дала бы получателю дубль. Кладём письмо в
        // «не отправлено» (видно и можно отправить заново) и просим проверить
        // «Отправленные».
        // ActiveSync — повтор безопасен: тот же ClientId, сервер узнает
        // уже принятое письмо.
        final eas = _ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull?.usesEas ?? false;
        if (_isUncertain(e) && !eas) {
          await _enqueue(replace: held, accountId, to, cc, bcc, subject, bodyHtml, inReplyTo,
              attachments: attachments, importance: importance, sensitivity: sensitivity,
              remoteAttachments: remoteAttachments, from: from, dsn: requestDeliveryReport, mdn: requestReadReceipt,
              operationType: 'send_failed',
              errorMessage: _l10n().tr('offlineErrTimeout'));
          await _notifyUncertain(accountId, 'timeout_${DateTime.now().millisecondsSinceEpoch}',
              jsonEncode({'subject': subject}));
          return false;
        }
        await _enqueue(replace: held, accountId, to, cc, bcc, subject, bodyHtml, inReplyTo, attachments: attachments, importance: importance, sensitivity: sensitivity,
            remoteAttachments: remoteAttachments, from: from, dsn: requestDeliveryReport, mdn: requestReadReceipt, clientId: clientId);
        // Раньше письмо из очереди уходило только со следующей полной
        // синхронизацией (до 15 минут). Теперь — повтор через 30 секунд.
        _wakeAt(accountId, DateTime.now().add(const Duration(seconds: 30)));
        return false;
      }
    } else {
      // Офлайн — в очередь
      await _enqueue(accountId, to, cc, bcc, subject, bodyHtml, inReplyTo, attachments: attachments, importance: importance, sensitivity: sensitivity,
          remoteAttachments: remoteAttachments, from: from, dsn: requestDeliveryReport, mdn: requestReadReceipt);
      AppLogger.info('Email queued (offline, ${AppLogger.chars(subject)})');
      return false;
    }
  }

  /// Предел очереди — для любого письма (01.01.2027: обычная отправка его
  /// обходила). Вложения лежат в базе как base64: несколько писем по 25 МБ
  /// без связи раздули бы её на сотни мегабайт, а чтение очереди могло
  /// исчерпать память слабого телефона.
  Future<void> _checkRoom(
      AppDatabase db, List<({String name, String? contentType, Uint8List bytes})> attachments) async {
    final queued = await db.queuePayloadBytes();
    final incoming = attachments.fold<int>(0, (sum, a) => sum + (a.bytes.length * 4 ~/ 3));
    if (queued + incoming <= maxQueueBytes) return;
    AppLogger.warning(
        'Очередь офлайн-отправки переполнена: ${queued ~/ (1024 * 1024)} МБ + '
        '${incoming ~/ (1024 * 1024)} МБ > лимит ${maxQueueBytes ~/ (1024 * 1024)} МБ');
    throw StateError('offline_queue_full');
  }

  static List<Map<String, dynamic>> _addrsJson(List<EmailAddress> a) =>
      [for (final r in a) {'email': r.email, 'displayName': r.displayName}];

  /// Письмо в очереди — одинаково для «сейчас» и «позже».
  Map<String, Object?> _letterJson({
    required List<EmailAddress> to,
    required List<EmailAddress> cc,
    required List<EmailAddress> bcc,
    required String subject,
    required String bodyHtml,
    required String? inReplyTo,
    required List<({String name, String? contentType, Uint8List bytes})> attachments,
    required String importance,
    required String? label,
    required EmailAddress? from,
    required List<RemoteAttachment> remoteAttachments,
    required ({String accountId, String emailId})? quoteImages,
    required ({String accountId, String id, String folderId})? dropDraft,
    required DateTime at,
    required bool dsn,
    required bool mdn,
    ServerSend? server,
    LetterPlan? plan,
  }) =>
      {
        'to': _addrsJson(to),
        'cc': _addrsJson(cc),
        'bcc': _addrsJson(bcc),
        'subject': subject,
        'bodyHtml': bodyHtml,
        'inReplyTo': inReplyTo,
        'attachments': [
          for (final a in attachments) {'name': a.name, 'contentType': a.contentType, 'base64': base64Encode(a.bytes)},
        ],
        'importance': importance,
        'sensitivity': label,
        if (from != null) 'from': {'email': from.email, 'displayName': from.displayName},
        if (remoteAttachments.isNotEmpty) 'remoteAttachments': _remoteToJson(remoteAttachments),
        // Картинки цитаты, которых не было на телефоне (25.11.2026):
        // докачиваются перед отправкой ([_embedQuoteImages]).
        if (quoteImages != null) 'quoteImages': {'accountId': quoteImages.accountId, 'emailId': quoteImages.emailId},
        // Серверный черновик, из которого берутся не скачанные файлы, —
        // удалить после отправки ([_dropSentDraft]).
        if (dropDraft != null)
          'dropDraft': {'accountId': dropDraft.accountId, 'id': dropDraft.id, 'folderId': dropDraft.folderId},
        'scheduledAt': at.toIso8601String(),
        'clientId': newClientId(),
        if (dsn) 'dsn': true,
        if (mdn) 'mdn': true,
        // Ответ или пересылка силами Exchange ([ServerSend]); остальное
        // письмо — запасной путь, если сервер откажет.
        if (server != null) 'server': server.toJson(),
        // Задача или встреча при письме: создаётся, когда оно ушло.
        if (plan != null) 'plan': plan.toJson(),
      };

  /// Запланировать отправку письма на заданное время [scheduledAt].
  /// Письмо ставится в очередь и не отправляется, пока время не наступит
  /// (проверяется в processQueue). Хранится в том же sync_queue без миграции БД.
  Future<void> scheduleSend({
    required String accountId,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String? sensitivity,
    required DateTime scheduledAt,
    List<RemoteAttachment> remoteAttachments = const [],
    EmailAddress? from,
    bool requestDeliveryReport = false,
    bool requestReadReceipt = false,
    ({String accountId, String emailId})? quoteImages,
    ({String accountId, String id, String folderId})? dropDraft,
    LetterPlan? plan,
  }) async {
    final label = sensitivity ?? await _labelFor(accountId, [...to, ...cc, ...bcc]);
    final db = _ref.read(databaseProvider);
    await _checkRoom(db, attachments);
    await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
          accountId: accountId,
          operationType: 'send_email',
          targetId: 'scheduled_${DateTime.now().millisecondsSinceEpoch}',
          payloadJson: jsonEncode(_letterJson(
            to: to, cc: cc, bcc: bcc,
            subject: subject, bodyHtml: bodyHtml, inReplyTo: inReplyTo,
            attachments: attachments, importance: importance, label: label,
            from: from, remoteAttachments: remoteAttachments,
            quoteImages: quoteImages, dropDraft: dropDraft, at: scheduledAt,
            dsn: requestDeliveryReport, mdn: requestReadReceipt, plan: plan,
          )),
          priority: const Value(10),
          createdAt: DateTime.now(),
        ));
    AppLogger.info('Email scheduled for $scheduledAt (${AppLogger.chars(subject)})');
    // Пока приложение живо — отправляем точно в срок, а не при ближайшей
    // синхронизации после него.
    _wakeAt(accountId, scheduledAt);
  }

  /// Новое время отложенного письма (1.6.49, «Запланированные» над лентой).
  /// [at] не в будущем — «Отправить сейчас»: очередь разбирается сразу.
  /// false — строки уже нет (письмо ушло или отменено).
  Future<bool> rescheduleQueued(int queueId, DateTime at) async {
    final db = _ref.read(databaseProvider);
    final row = await (db.select(db.syncQueue)..where((q) => q.id.equals(queueId))).getSingleOrNull();
    if (row == null) return false;
    final Map<String, dynamic> payload;
    try {
      payload = jsonDecode(row.payloadJson) as Map<String, dynamic>;
    } catch (_) {
      return false;
    }
    final now = DateTime.now();
    final when = at.isAfter(now) ? at : now;
    payload['scheduledAt'] = when.toIso8601String();
    rescheduled.add(queueId);
    await (db.update(db.syncQueue)..where((q) => q.id.equals(queueId)))
        .write(SyncQueueCompanion(payloadJson: Value(jsonEncode(payload))));
    AppLogger.info(at.isAfter(now) ? 'Отложенное письмо перенесено на $when' : 'Отложенное письмо — отправить сейчас');
    if (at.isAfter(now)) {
      _wakeAt(row.accountId, when);
    } else if (_ref.read(connectivityServiceProvider).isConnected) {
      unawaited(processQueue(row.accountId).catchError((Object e) {
        AppLogger.warning('Очередь отправки: $e');
        return 0;
      }));
    }
    return true;
  }

  /// Письма очереди, у которых сменилось время: длина содержимого та же
  /// (12:00 → 13:00), и список «Исходящих» перечитывает их по этой отметке.
  static final Set<int> rescheduled = {};

  /// «Удалить» в «Исходящих» (27.12.2026): письмо не уйдёт и в «Черновики» не
  /// вернётся. false — оно уже отправляется или ушло.
  Future<bool> deleteQueued(SyncQueueData op) async {
    final db = _ref.read(databaseProvider);
    final n = await (db.delete(db.syncQueue)
          ..where((q) => q.id.equals(op.id) & takable(q, const ['send_email', 'send_pending', 'send_failed'])))
        .go();
    if (n == 0) return false;
    _undoTimers.remove(op.targetId)?.cancel();
    await (db.delete(db.emails)..where((e) => e.id.equals(op.targetId))).go();
    // Серверный черновик, из которого письмо брало файлы, — тоже не нужен.
    try {
      await _dropSentDraft((jsonDecode(op.payloadJson) as Map)['dropDraft']);
    } catch (_) {}
    AppLogger.info('Исходящие: письмо удалено');
    return true;
  }

  // ─────────────────────── Отказ шлюза организации ───────────────────────
  /// Письма очереди, которые шлюз перед Exchange не пропустил (id строк).
  final Set<int> _gatewayRefused = {};

  /// Из них — повторить без ожидания: сеть сменилась.
  final Set<int> _gatewayRetryNow = {};

  /// Сколько повторять письмо, которое шлюз не пропускает, до «не отправлено».
  static const gatewayRetryWindow = Duration(hours: 2);

  /// Сеть сменилась (Wi-Fi ↔ мобильная, VPN): шлюз мог отказывать прежнему
  /// адресу — письма, которые он не пропустил, повторяются сразу.
  void onNetworkChanged() {
    if (_gatewayRefused.isEmpty) return;
    AppLogger.info('Сеть сменилась — повторяем письма, которые не пропустил шлюз (${_gatewayRefused.length})');
    _gatewayRetryNow.addAll(_gatewayRefused);
    unawaited(() async {
      final db = _ref.read(databaseProvider);
      final rows = await (db.select(db.syncQueue)..where((q) => q.id.isIn(_gatewayRefused.toList()))).get();
      for (final accountId in {for (final r in rows) r.accountId}) {
        _wakeAt(accountId, DateTime.now());
      }
    }());
  }

  // ─────────────────────────── Пробуждение очереди ───────────────────────────
  final Map<String, Timer> _wakeTimers = {};
  final Map<String, DateTime> _wakeAtTime = {};

  /// Таймеры повторов и окна отмены — не пережить сервис.
  void dispose() {
    for (final t in _wakeTimers.values) {
      t.cancel();
    }
    for (final t in _undoTimers.values) {
      t.cancel();
    }
    _wakeTimers.clear();
    _wakeAtTime.clear();
    _undoTimers.clear();
  }

  /// Разобрать очередь аккаунта в момент [at] (берётся самый ранний из
  /// запрошенных). Без связи таймер не крутится впустую: при восстановлении
  /// сети очередь разбирает синхронизация.
  void _wakeAt(String accountId, DateTime at) {
    final prev = _wakeAtTime[accountId];
    if (prev != null && !at.isBefore(prev) && _wakeTimers[accountId]?.isActive == true) return;
    _wakeTimers[accountId]?.cancel();
    _wakeAtTime[accountId] = at;
    var delay = at.difference(DateTime.now());
    if (delay.isNegative) delay = Duration.zero;
    _wakeTimers[accountId] = Timer(delay + const Duration(milliseconds: 500), () async {
      _wakeTimers.remove(accountId);
      _wakeAtTime.remove(accountId);
      if (!_ref.read(connectivityServiceProvider).isConnected) return;
      try {
        await processQueue(accountId);
      } catch (e) {
        AppLogger.warning('Очередь отправки: $e');
      }
    });
  }

  /// Ответ — сразу в беседе письма, на которое отвечали (2.6.8, замечание
  /// владельца 21.11.2026: «карточки в беседах… пустыми, а потом
  /// подгружают. Часто если только отправил»): временная строка с текстом
  /// до прихода серверной копии ([SentPlaceholder]). Новое письмо (не
  /// ответ) — без неё: беседы ещё нет.
  Future<void> _showSentInConversation(AccountModel account,
      {required List<EmailAddress> to,
      required List<EmailAddress> cc,
      required String subject,
      required String html,
      required String? inReplyTo,
      bool hasAttachments = false}) async {
    try {
      final db = _ref.read(databaseProvider);
      final conv = await SentPlaceholder.conversationOf(db, account.id, inReplyTo);
      if (conv == null) return;
      await SentPlaceholder.insert(db, account,
          conversationId: conv, to: to, cc: cc, subject: subject, html: html, hasAttachments: hasAttachments);
    } catch (e) {
      AppLogger.debug('Отправленное в беседе: $e');
    }
  }

  /// Приглашение на встречу при письме — файлом, если у ящика нет календаря
  /// на сервере (приглашения рассылать некому). Номер встречи — по письму:
  /// повтор отправки и копия в «Отправленных» — о той же встрече.
  ({String name, String? contentType, Uint8List bytes})? _inviteFile(
      Map<String, dynamic> payload, AccountModel account) {
    final plan = LetterPlan.fromJson(payload['plan']);
    if (plan == null || !plan.isEvent || _ref.read(mailEngineServiceProvider).canWriteCalendar(account)) return null;
    return plan.invite(organizer: account.email, uid: '${payload['clientId'] ?? plan.start.millisecondsSinceEpoch}@ogneliss');
  }

  /// Письмо ушло — создать прикреплённую к нему задачу или встречу
  /// (letter_plan.dart). Сбой письма не касается: встреча ждёт в своей
  /// очереди, поручение появится из копии в «Отправленных».
  Future<void> _createPlan(AccountModel account, Map<String, dynamic> payload) async {
    final plan = LetterPlan.fromJson(payload['plan']);
    if (plan == null) return;
    try {
      final id = plan.taskId;
      var created = true;
      if (!plan.isEvent && plan.shared && id != null && plan.people.isNotEmpty) {
        await _ref.read(assignmentServiceProvider).recordLetter(
            account: account,
            id: id,
            title: plan.title,
            to: plan.people,
            due: plan.start,
            subject: payload['subject'] as String? ?? '');
      } else {
        created = await _ref.read(quickCreateProvider).add(plan.request(accountId: account.id)) > 0;
      }
      AppLogger.info('При письме ${created ? 'создано' : 'ждёт в очереди'}: ${plan.isEvent ? 'встреча' : 'задача'}'
          '${plan.shared ? ', участников ${plan.people.length}' : ''}');
    } catch (e) {
      AppLogger.warning('Задача или встреча при письме: $e');
    }
  }

  void _afterSent(AccountModel account) {
    try {
      _ref.read(syncServiceProvider).refreshSentSoon(account);
    } catch (_) {}
  }

  // ─────────────────────────── Undo Send (через Исходящие) ───────────────────────────
  // Письмо кладётся в папку Исходящие (видно, можно отменить/отредактировать) и
  // ставится в очередь с отложенным временем. По истечении окна отправляется;
  // переживает перезапуск (очередь обработается при следующей синхронизации).
  final Map<String, Timer> _undoTimers = {};

  /// Запланировать отправку с окном отмены. Возвращает id письма в Исходящих.
  Future<String> scheduleUndoSend({
    required String accountId,
    required String fromEmail,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? bodyPlain,
    String? inReplyTo,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String? sensitivity,
    required Duration window,
    List<RemoteAttachment> remoteAttachments = const [],
    EmailAddress? from,
    bool requestDeliveryReport = false,
    bool requestReadReceipt = false,
    ({String accountId, String emailId})? quoteImages,
    ({String accountId, String id, String folderId})? dropDraft,
    ServerSend? server,
    LetterPlan? plan,
  }) async {
    final label = sensitivity ?? await _labelFor(accountId, [...to, ...cc, ...bcc]);
    final db = _ref.read(databaseProvider);
    await _checkRoom(db, attachments);
    final outboxId = 'undosend_${DateTime.now().millisecondsSinceEpoch}';
    final scheduledAt = DateTime.now().add(window);

    // 1. Материализуем письмо в папке Исходящие (для видимости/отмены/правки).
    await db.into(db.emails).insertOnConflictUpdate(EmailsCompanion.insert(
          id: outboxId,
          accountId: accountId,
          folderId: 'outbox',
          folderName: const Value('Outbox'),
          fromEmail: fromEmail,
          toRecipients: jsonEncode(_addrsJson(to)),
          ccJson: Value(cc.isNotEmpty ? jsonEncode(_addrsJson(cc)) : null),
          bccJson: Value(bcc.isNotEmpty ? jsonEncode(_addrsJson(bcc)) : null),
          subject: subject,
          bodyPlain: Value(bodyPlain),
          bodyHtml: Value(bodyHtml),
          receivedAt: DateTime.now(),
          // Когда уйдёт: строка «Отправка через N с · Отменить» в ленте.
          sentAt: Value(scheduledAt),
          isDraft: const Value(false),
          status: const Value(0),
          cachedAt: Value(DateTime.now()),
        ));

    // 2. Отложенная отправка в очередь (targetId = id письма в Исходящих —
    //    по нему processQueue уберёт письмо из Исходящих после отправки).
    await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
          accountId: accountId,
          operationType: 'send_email',
          targetId: outboxId,
          payloadJson: jsonEncode(_letterJson(
            to: to, cc: cc, bcc: bcc,
            subject: subject, bodyHtml: bodyHtml, inReplyTo: inReplyTo,
            attachments: attachments, importance: importance, label: label,
            from: from, remoteAttachments: remoteAttachments,
            quoteImages: quoteImages, dropDraft: dropDraft, at: scheduledAt,
            dsn: requestDeliveryReport, mdn: requestReadReceipt, server: server, plan: plan,
          )),
          priority: const Value(10),
          createdAt: DateTime.now(),
        ));

    // 3. Таймер на своевременную отправку (если приложение закроют — письмо всё
    //    равно уйдёт при следующей синхронизации, т.к. лежит в очереди).
    _undoTimers[outboxId]?.cancel();
    _undoTimers[outboxId] = Timer(window + const Duration(milliseconds: 300), () {
      _undoTimers.remove(outboxId);
      processQueue(accountId);
    });
    return outboxId;
  }

  /// Отменить отложенную отправку: убрать из очереди, письмо вернуть в Черновики
  /// (чтобы можно было отредактировать). true, если успели до фактической отправки.
  Future<bool> cancelUndoSend(String outboxId) async {
    final db = _ref.read(databaseProvider);
    _undoTimers[outboxId]?.cancel();
    _undoTimers.remove(outboxId);
    // Файлы письма — из очереди, пока запись не удалена (1.7.2+111: раньше
    // письмо возвращалось в «Черновики» без вложений).
    final queued = await (db.select(db.syncQueue)
          ..where((q) =>
              q.targetId.equals(outboxId) &
              takable(q, const ['send_email', 'send_pending'])))
        .get();
    // Удаляем только ещё не начатую отправку: если запись уже захвачена
    // («отправляется»), письмо может уйти — сообщать «отменено» нельзя.
    final removed = await (db.delete(db.syncQueue)
          ..where((q) =>
              q.targetId.equals(outboxId) &
              takable(q, const ['send_email', 'send_pending'])))
        .go();
    if (removed == 0) return false;
    // Письмо → в Черновики для правки (если ещё существует в Исходящих).
    // Локальный черновик хранит содержимое редактора в bodyPlain — туда
    // кладётся HTML письма, иначе при правке терялось оформление.
    final row = await (db.select(db.emails)..where((e) => e.id.equals(outboxId))).getSingleOrNull();
    final files = _draftFilesOf(queued.firstOrNull?.payloadJson);
    String? filesJson;
    try {
      filesJson = await DraftFiles.store(outboxId, files);
    } catch (e) {
      AppLogger.warning('Отмена отправки: файлы письма не сохранены в черновик — $e');
    }
    await (db.update(db.emails)..where((e) => e.id.equals(outboxId))).write(
      EmailsCompanion(
        folderId: const Value('drafts'),
        folderName: const Value('Drafts'),
        isDraft: const Value(true),
        sentAt: const Value(null),
        bodyPlain: row?.bodyHtml == null ? const Value.absent() : Value(row!.bodyHtml),
        attachmentsJson: filesJson == null ? const Value.absent() : Value(filesJson),
        hasAttachments: filesJson == null ? const Value.absent() : Value(files.isNotEmpty),
      ),
    );
    await _replaceHeldDraft(outboxId, queued.firstOrNull);
    return true;
  }

  /// Файлы письма из записи очереди: приложенные — байтами, не скачанные
  /// вложения пересылки — ссылками.
  static List<DraftFile> _draftFilesOf(String? payloadJson) {
    if (payloadJson == null) return const [];
    try {
      final p = jsonDecode(payloadJson) as Map<String, dynamic>;
      return [
        for (final a in (p['attachments'] as List?) ?? const [])
          if (a is Map && a['base64'] is String)
            () {
              final bytes = base64Decode(a['base64'] as String);
              final ct = a['contentType'] as String?;
              return DraftFile.local(
                  name: (a['name'] as String?) ?? 'attachment',
                  size: bytes.length,
                  mimeType: ct,
                  bytes: bytes);
            }(),
        for (final r in _remoteFromPayload(p['remoteAttachments']))
          DraftFile.remote(
              name: r.name,
              size: 0,
              mimeType: r.contentType,
              accountId: r.accountId,
              emailId: r.emailId,
              attachmentId: r.attachmentId),
      ];
    } catch (e) {
      AppLogger.warning('Отмена отправки: файлы письма не прочитаны — $e');
      return const [];
    }
  }

  Future<int> _enqueue(
    String accountId,
    List<EmailAddress> to,
    List<EmailAddress> cc,
    List<EmailAddress> bcc,
    String subject,
    String bodyHtml,
    String? inReplyTo, {
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    String operationType = 'send_email',
    String? errorMessage,
    List<RemoteAttachment> remoteAttachments = const [],
    EmailAddress? from,
    bool dsn = false,
    bool mdn = false,
    String? clientId,
    // Строка, в которой письмо уже записано на время отправки: меняется она.
    int? replace,
  }) async {
    final db = _ref.read(databaseProvider);
    if (replace != null) {
      await (db.update(db.syncQueue)..where((q) => q.id.equals(replace))).write(
          SyncQueueCompanion(operationType: Value(operationType), errorMessage: Value(errorMessage)));
      return replace;
    }
    await _checkRoom(db, attachments);
    return db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
          accountId: accountId,
          operationType: operationType,
          targetId: 'outbox_${DateTime.now().millisecondsSinceEpoch}',
          errorMessage: Value(errorMessage),
          // Идущая отправка — «жива» с этой минуты.
          lastAttemptAt: Value(operationType == _inflight ? DateTime.now() : null),
          payloadJson: jsonEncode({
            'to': to.map((r) => {'email': r.email, 'displayName': r.displayName}).toList(),
            'cc': cc.map((r) => {'email': r.email, 'displayName': r.displayName}).toList(),
            'bcc': bcc.map((r) => {'email': r.email, 'displayName': r.displayName}).toList(),
            'subject': subject,
            'bodyHtml': bodyHtml,
            'inReplyTo': inReplyTo,
            'attachments': [for (final a in attachments) {'name': a.name, 'contentType': a.contentType, 'base64': base64Encode(a.bytes)}],
            if (remoteAttachments.isNotEmpty) 'remoteAttachments': _remoteToJson(remoteAttachments),
            'importance': importance,
            'sensitivity': sensitivity,
            if (from != null) 'from': {'email': from.email, 'displayName': from.displayName},
            if (dsn) 'dsn': true,
            if (mdn) 'mdn': true,
            'clientId': clientId ?? newClientId(),
          }),
          priority: const Value(10),
          createdAt: DateTime.now(),
        ));
  }

  /// Скачать вложения с сервера (из кэша, если уже есть) — от имени ящика,
  /// где лежит исходное письмо. Любой сбой — исключение: отправлять письмо
  /// без части файлов молча нельзя.
  Future<List<({String name, String? contentType, Uint8List bytes})>> fetchRemoteAttachments(
      List<RemoteAttachment> refs) async {
    final out = <({String name, String? contentType, Uint8List bytes})>[];
    final cache = _ref.read(attachmentCacheProvider);
    final engine = _ref.read(mailEngineServiceProvider);
    for (final r in refs) {
      final account = _ref.read(accountsProvider).where((a) => a.id == r.accountId).firstOrNull;
      if (account == null) throw StateError('ящик письма с вложением удалён');
      final key = MailEngineService.attachmentCacheKey(r.accountId, r.emailId, r.attachmentId);
      Uint8List? bytes;
      try {
        final path = await cache.get(key);
        if (path != null) bytes = await File(path).readAsBytes();
      } catch (_) {}
      if (bytes == null || bytes.isEmpty) {
        bytes = await engine.getAttachmentBytes(account, r.attachmentId, emailId: r.emailId);
        if (bytes.isEmpty) throw StateError('сервер вернул пустое вложение');
        try {
          await cache.put(key, r.name, bytes);
        } catch (_) {}
      }
      out.add((name: r.name, contentType: r.contentType, bytes: bytes));
    }
    return out;
  }

  static List<Map<String, dynamic>> _remoteToJson(List<RemoteAttachment> refs) => [
        for (final r in refs)
          {
            'accountId': r.accountId,
            'emailId': r.emailId,
            'attachmentId': r.attachmentId,
            'name': r.name,
            'contentType': r.contentType,
          }
      ];

  static List<RemoteAttachment> _remoteFromPayload(Object? raw) => [
        for (final m in (raw as List?) ?? const [])
          (
            accountId: (m as Map)['accountId'] as String,
            emailId: m['emailId'] as String,
            attachmentId: m['attachmentId'] as String,
            name: (m['name'] as String?) ?? 'attachment',
            contentType: m['contentType'] as String?,
          ),
      ];

  /// Обработать очередь отправки (вызывается из sync_service, таймера
  /// «Отправляется через N с», восстановления сети). Отправка — работа,
  /// которую доделывают после сворачивания ([FinishInBackground], 2.7.5:
  /// с 2.7.4 все письма уходят через «Исходящие», и эта отправка не была
  /// отмечена — свёрнутое приложение замерзало посреди неё).
  Future<int> processQueue(String accountId) => FinishInBackground.guard(() => _processQueue(accountId));

  /// Отправить письмо строки очереди [queueId] (null — строки нет) и убрать её.
  /// Принятое сервером письмо больше не отправляется: не сохранилась копия в
  /// «Отправленных» — строка остаётся как [sentCopyPending], и повторяется
  /// только копия.
  Future<void> _deliver(MailTransport transport, AccountModel account, Letter l,
      {required String clientId, required int? queueId}) async {
    final db = _ref.read(databaseProvider);
    Timer? beat;
    if (queueId != null) {
      _sendingHere.add(queueId);
      beat = Timer.periodic(inflightBeat, (_) => _touchInflight(db, queueId));
    }
    var accepted = false;
    Future<void> onAccepted() async {
      accepted = true;
      if (queueId == null) return;
      try {
        await (db.update(db.syncQueue)..where((q) => q.id.equals(queueId))).write(SyncQueueCompanion(
            operationType: const Value(sentCopyPending),
            retryCount: const Value(0),
            lastAttemptAt: Value(DateTime.now()),
            errorMessage: const Value(null)));
      } catch (e) {
        AppLogger.warning('Отправка принята сервером, но это не записано: $e');
      }
    }

    try {
      if (transport is StagedTransport) {
        final staged = transport as StagedTransport;
        bool copied;
        try {
          copied = await staged.sendStaged(account, l, clientId: clientId, onAccepted: onAccepted);
        } catch (e) {
          if (accepted) {
            // Письмо ушло; сбой — уже после него.
            AppLogger.warning('Письмо отправлено, копия — позже: $e');
            copied = false;
          } else if (_isUncertain(e) && await _foundInSent(staged, account, l, clientId)) {
            copied = true;
          } else {
            rethrow;
          }
        }
        if (!copied && queueId != null) {
          _wakeAt(account.id, DateTime.now().add(copyRetryDelay(0)));
          return;
        }
      } else {
        await transport.send(account,
            to: l.to, cc: l.cc, bcc: l.bcc,
            subject: l.subject, bodyHtml: l.bodyHtml, inReplyTo: l.inReplyTo, attachments: l.attachments,
            importance: l.importance, sensitivity: l.sensitivity,
            clientId: clientId, from: l.from,
            requestDeliveryReport: l.requestDeliveryReport,
            requestReadReceipt: l.requestReadReceipt);
      }
      if (queueId != null) await _dropRow(queueId);
    } finally {
      beat?.cancel();
      if (queueId != null) _sendingHere.remove(queueId);
    }
  }

  Future<void> _dropRow(int id) async {
    final db = _ref.read(databaseProvider);
    await (db.delete(db.syncQueue)..where((q) => q.id.equals(id))).go();
  }

  /// Ответ сервера не пришёл, но письмо уже лежит в «Отправленных»: принято.
  /// Нет в папке — ещё ничего не значит.
  Future<bool> _foundInSent(StagedTransport transport, AccountModel account, Letter l, String clientId) async {
    try {
      final there = await transport.sentHas(account, l, clientId: clientId).timeout(const Duration(seconds: 30));
      if (there == true) AppLogger.info('Ответа сервера нет, но письмо уже в «Отправленных» — отправлено');
      return there == true;
    } catch (e) {
      AppLogger.info('Проверить «Отправленные» не удалось: $e');
      return false;
    }
  }

  /// Письмо принято сервером, копия в «Отправленных» ещё не сохранена.
  static const sentCopyPending = 'sent_copy';

  /// Пауза перед повтором копии: 2, 4, 8… минут, не больше часа.
  @visibleForTesting
  static Duration copyRetryDelay(int attempts) =>
      Duration(minutes: math.min(60, 2 << math.min(attempts, 5)));

  /// Сколько добиваться копии: дальше — только запись в журнал, письмо ушло.
  static const _copyTries = 12;

  /// Дописать копии отправленных писем. Сами письма не отправляются.
  Future<void> _saveSentCopies(AppDatabase db, AccountModel account) async {
    final rows = await (db.select(db.syncQueue)
          ..where((q) => q.accountId.equals(account.id) & q.operationType.equals(sentCopyPending)))
        .get();
    if (rows.isEmpty) return;
    final transport = _ref.read(mailTransportFactoryProvider).forAccount(account);
    for (final op in rows) {
      if (_sendingHere.contains(op.id)) continue;
      // Приложение закрылось сразу после приёма: строка «Исходящих» осталась.
      await (db.delete(db.emails)..where((e) => e.id.equals(op.targetId) & e.folderId.equals('outbox'))).go();
      if (transport is! StagedTransport || op.retryCount >= _copyTries) {
        AppLogger.warning('Копия отправленного письма не сохранена (queueId=${op.id}) — больше не пробуем');
        await _dropRow(op.id);
        continue;
      }
      final staged = transport as StagedTransport;
      final accepted = op.lastAttemptAt ?? op.createdAt;
      final due = accepted.add(copyRetryDelay(op.retryCount));
      if (DateTime.now().isBefore(due)) {
        _wakeAt(account.id, due);
        continue;
      }
      // Захват: очередь разбирает и фоновый процесс.
      final mine = await (db.update(db.syncQueue)
            ..where((q) =>
                q.id.equals(op.id) &
                q.operationType.equals(sentCopyPending) &
                q.retryCount.equals(op.retryCount)))
          .write(SyncQueueCompanion(retryCount: Value(op.retryCount + 1), lastAttemptAt: Value(DateTime.now())));
      if (mine != 1) continue;
      try {
        final payload = jsonDecode(op.payloadJson) as Map<String, dynamic>;
        // Время приёма — с первой попытки: дальше его сдвигают повторы.
        final date = DateTime.tryParse(payload['acceptedAt'] as String? ?? '') ?? accepted;
        if (payload['acceptedAt'] == null) {
          payload['acceptedAt'] = date.toIso8601String();
          await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id)))
              .write(SyncQueueCompanion(payloadJson: Value(jsonEncode(payload))));
        }
        final clientId = payload['clientId'] as String?;
        if (clientId == null) {
          // Старая запись: Message-ID письма неизвестен, копия была бы другой.
          await _dropRow(op.id);
          continue;
        }
        await staged.saveCopy(account, await _letterOf(payload, account), clientId: clientId, date: date);
        await _dropRow(op.id);
        AppLogger.info('Копия отправленного письма сохранена (queueId=${op.id})');
      } catch (e) {
        AppLogger.info('Копия отправленного письма пока не сохранена (queueId=${op.id}): $e');
        _wakeAt(account.id, DateTime.now().add(copyRetryDelay(op.retryCount + 1)));
      }
    }
  }

  /// Письмо из строки очереди — с картинками цитаты и файлами.
  Future<Letter> _letterOf(Map<String, dynamic> payload, AccountModel account) async {
    List<EmailAddress> people(Object? v) => [
          for (final m in (v as List?) ?? const [])
            EmailAddress(email: (m as Map)['email'] as String, displayName: m['displayName'] as String?),
        ];
    final from = payload['from'] as Map<String, dynamic>?;
    return Letter(
      to: people(payload['to']),
      cc: people(payload['cc']),
      bcc: people(payload['bcc']),
      subject: payload['subject'] as String,
      bodyHtml: await _embedQuoteImages(payload['quoteImages'], payload['bodyHtml'] as String),
      inReplyTo: payload['inReplyTo'] as String?,
      attachments: [
        for (final a in (payload['attachments'] as List?) ?? const [])
          (
            name: (a as Map)['name'] as String,
            contentType: a['contentType'] as String?,
            bytes: base64Decode(a['base64'] as String),
          ),
        ...await fetchRemoteAttachments(_remoteFromPayload(payload['remoteAttachments'])),
        ?_inviteFile(payload, account),
      ],
      importance: payload['importance'] as String? ?? 'Normal',
      sensitivity: payload['sensitivity'] as String? ?? 'Normal',
      from: from == null
          ? null
          : EmailAddress(email: from['email'] as String, displayName: from['displayName'] as String?),
      requestDeliveryReport: payload['dsn'] == true,
      requestReadReceipt: payload['mdn'] == true,
    );
  }

  Future<int> _processQueue(String accountId) async {
    final db = _ref.read(databaseProvider);
    // Прерванные отправки — сразу, до выборки: письмо ActiveSync вернулось в
    // очередь и уходит в этом же проходе. Чужая отправка ещё идёт —
    // проверим, когда её срок выйдет (иначе после падения строка висела бы
    // «отправляется» до следующей синхронизации).
    final recheck = await _resolveStaleInflight(db, accountId);
    if (recheck != null) _wakeAt(accountId, recheck);
    final mine = _ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull;
    if (mine != null) await _saveSentCopies(db, mine);
    final ops = await (db.select(db.syncQueue)
          ..where((q) => q.accountId.equals(accountId))
          ..where((q) => q.operationType.equals('send_email') | q.operationType.equals('send_pending'))
          ..orderBy([(q) => OrderingTerm(expression: q.createdAt, mode: OrderingMode.asc)]))
        .get();

    if (ops.isEmpty) return 0;

    int sent = 0;
    final accounts = _ref.read(accountsProvider);
    // Аккаунт мог быть удалён (уведомление/очередь пережили удаление) —
    // firstWhere без orElse бросал бы StateError и ронял операцию.
    final account = accounts.where((a) => a.id == accountId).firstOrNull;
    if (account == null) {
      // Ящик удалён — его письма к отправке отправить уже нечем (1.6.12).
      await (db.delete(db.syncQueue)..where((q) => q.accountId.equals(accountId))).go();
      AppLogger.info('Очередь отправки удалённого ящика $accountId очищена');
      return 0;
    }
    final transport = _ref.read(mailTransportFactoryProvider).forAccount(account);
    final now = DateTime.now();
    DateTime? nextWake;
    void wakeNoLaterThan(DateTime t) {
      if (nextWake == null || t.isBefore(nextWake!)) nextWake = t;
    }

    for (final op in ops) {
      // Запись уже разбирает другой проход этого же изолята (возврат в
      // приложение и закрытое окно письма запускают очередь почти разом):
      // раньше оба качали вложения пересылаемого письма, и мегабайтный файл
      // скачивался дважды (журнал владельца 20.12.2026). Отправить дважды
      // не давал и прежде захват записи ниже.
      if (!_preparing.add(op.id)) continue;
      try {
        // Пауза между попытками растёт: 30 с, 1, 2, 4, 8 мин, дальше — 10 мин.
        // Письмо, которое не пропускал шлюз, после смены сети не ждёт.
        final networkChanged = _gatewayRetryNow.remove(op.id);
        if (!networkChanged && op.lastAttemptAt != null && op.retryCount > 0) {
          final nextAllowed = op.lastAttemptAt!.add(retryDelay(op.retryCount));
          if (now.isBefore(nextAllowed)) {
            wakeNoLaterThan(nextAllowed);
            continue; // ещё рано повторять — пропускаем до следующего прохода
          }
        }
        _gatewayRefused.remove(op.id);

        final payload = jsonDecode(op.payloadJson) as Map<String, dynamic>;

        // Отложенная отправка: если задано время и оно ещё не наступило — пропускаем.
        final scheduledStr = payload['scheduledAt'] as String?;
        if (scheduledStr != null) {
          final scheduledAt = DateTime.tryParse(scheduledStr);
          if (scheduledAt != null && now.isBefore(scheduledAt)) {
            wakeNoLaterThan(scheduledAt);
            continue; // ещё не время отправлять
          }
        }

        final to = (payload['to'] as List).map((m) =>
            EmailAddress(email: m['email'] as String, displayName: m['displayName'] as String?)).toList();
        final cc = (payload['cc'] as List?)?.map((m) =>
            EmailAddress(email: m['email'] as String, displayName: m['displayName'] as String?)).toList() ?? [];
        final bcc = (payload['bcc'] as List?)?.map((m) =>
            EmailAddress(email: m['email'] as String, displayName: m['displayName'] as String?)).toList() ?? [];
        final subject = payload['subject'] as String;
        final importance = payload['importance'] as String? ?? 'Normal';
        // Требование организации могло появиться, пока письмо ждало.
        final sensitivity =
            _ref.read(smimeServiceProvider).enforce(account, payload['sensitivity'] as String? ?? 'Normal');

        // Ответ или пересылка силами сервера (Exchange: SmartReply /
        // SmartForward, ReplyToItem / ForwardItem): исходное письмо с
        // вложениями сервер добавит сам — ничего не качаем и не загружаем
        // заново. С 26.11.2026 этот путь не вызывался вовсе, а из окна
        // письма (Android) — с 2.5.4: пересылка мегабайтного файла его
        // скачивала и отправляла обратно (журнал владельца 20.12.2026).
        final server = ServerSend.fromJson(payload['server']);
        if (server != null) {
          final r = await _sendViaServer(db, account, op, payload, server,
              to: to, cc: cc, bcc: bcc, subject: subject, sensitivity: sensitivity, importance: importance);
          if (r == _ServerOutcome.skipped) continue;
          if (r == _ServerOutcome.sent) {
            sent++;
            continue;
          }
          // Сервер отказал — обычная отправка ниже, запись уже без «server».
        }

        // Картинки цитаты, которых при «Отправить» не было на телефоне
        // (25.11.2026: окно письма закрывается сразу) — докачиваются здесь.
        final bodyHtml = await _embedQuoteImages(payload['quoteImages'], payload['bodyHtml'] as String);
        final inReplyTo = payload['inReplyTo'] as String?;
        final attachments = (((payload['attachments'] as List?) ?? []).map((a) => (
              name: a['name'] as String,
              contentType: a['contentType'] as String?,
              bytes: base64Decode(a['base64'] as String),
            ))).toList();
        final fromMap = payload['from'] as Map<String, dynamic>?;
        final from = fromMap == null
            ? null
            : EmailAddress(email: fromMap['email'] as String, displayName: fromMap['displayName'] as String?);

        // Файлы пересылаемого письма, не скачанные при отправке (1.6.18):
        // качаем до захвата записи — сбой здесь не значит, что письмо ушло.
        final remote = _remoteFromPayload(payload['remoteAttachments']);
        if (remote.isNotEmpty) {
          try {
            attachments.addAll(await fetchRemoteAttachments(remote));
          } catch (e) {
            // Сообщение без «timed out»: это не таймаут отправки, а сбой
            // скачивания — повтор безопасен (письмо ещё не отправлялось).
            throw StateError('network: вложения пересылаемого письма не скачаны (${e.runtimeType})');
          }
        }

        if (_inviteFile(payload, account) case final invite?) attachments.add(invite);

        // Отправка через единый транспорт (EWS/EAS/IMAP)
        // Окно риска: если приложение будет закрыто МЕЖДУ отправкой и
        // удалением записи, письмо уйдёт повторно (получатель увидит дубликат).
        // Полностью это решается только идемпотентностью на стороне сервера,
        // поэтому здесь мы делаем ситуацию хотя бы диагностируемой: в журнале
        // видно, что отправка началась, но не завершилась.
        // Захват записи: отправляет только тот, кто атомарно перевёл её в
        // «отправляется». Очередь разбирают несколько участников — синхронизация,
        // таймер отмены отправки, восстановление сети и фоновый процесс
        // WorkManager (отдельный изолят со своим подключением к БД). Раньше все
        // они могли взять одну запись, и письмо уходило дважды. SQLite
        // сериализует записи между соединениями, поэтому захват работает и
        // между изолятами.
        if (!await _claim(db, op.id)) continue; // уже отправляет другой участник (или отменено)

        AppLogger.info('Отправка из очереди: начало (queueId=${op.id})');
        // Пока письмо уходит — отметка «жив» раз в [inflightBeat]: по ней
        // другие участники отличают идущую отправку от прерванной падением
        // ([_resolveStaleInflight]).
        // ClientId из id записи: повтор той же записи EAS-сервер опознает
        // (Status 118) и не отправит письмо второй раз.
        await _deliver(
            transport,
            account,
            Letter(
                to: to, cc: cc, bcc: bcc, subject: subject, bodyHtml: bodyHtml, inReplyTo: inReplyTo,
                attachments: attachments, importance: importance, sensitivity: sensitivity, from: from,
                requestDeliveryReport: payload['dsn'] == true, requestReadReceipt: payload['mdn'] == true),
            clientId: (payload['clientId'] as String?) ?? 'q${op.id}',
            queueId: op.id);

        // Для undo-send targetId = id письма в Исходящих — убираем его после
        // отправки (для обычных outbox_/scheduled_ id совпадения нет — no-op).
        await (db.delete(db.emails)..where((e) => e.id.equals(op.targetId))).go();
        sent++;
        AppLogger.info('Письмо из очереди отправлено (queueId=${op.id})');
        await _dropSentDraft(payload['dropDraft']);
        unawaited(_createPlan(account, payload));
        unawaited(_showSentInConversation(account,
            to: to, cc: cc, subject: subject, html: bodyHtml, inReplyTo: inReplyTo, hasAttachments: attachments.isNotEmpty));
        _afterSent(account);
      } catch (e) {
        // Таймаут ожидания ответа: сервер мог письмо уже принять. У EAS
        // повтор безопасен (тот же ClientId), у EWS и SMTP — нет: повтор дал
        // бы получателю дубль. Такое письмо — в «не отправлено» с уведомлением
        // «проверьте Отправленные», как и при отправке без очереди.
        if (_isUncertain(e) && !account.usesEas) {
          AppLogger.warning('Отправка из очереди: таймаут без подтверждения — не повторяем (queueId=${op.id})');
          await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id)))
              .write(SyncQueueCompanion(
            operationType: const Value('send_failed'),
            lastAttemptAt: Value(DateTime.now()),
            errorMessage: Value(_l10n().tr('offlineErrTimeout')),
          ));
          await _notifyUncertain(op.accountId, op.targetId, op.payloadJson);
          continue;
        }
        // Не принято по размеру — повторять бессмысленно: сразу «не
        // отправлено» с понятной причиной (раньше — три попытки и
        // «EAS SendMail: HTTP 403» в списке очереди).
        final tooLarge = tooLargeOf(e);
        if (tooLarge != null) {
          AppLogger.warning('Отправка из очереди: письмо не принято по размеру — не повторяем (queueId=${op.id}): $e');
          final limit = tooLarge.limitBytes;
          if (limit != null) await _ref.read(attachmentLimitProvider).setLimit(op.accountId, limit);
          await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id))).write(SyncQueueCompanion(
            operationType: const Value('send_failed'),
            retryCount: Value(op.retryCount + 1),
            lastAttemptAt: Value(DateTime.now()),
            errorMessage: Value(tooLargeText(_l10n(), tooLarge)),
          ));
          await _notifyNotSent(op.accountId, op.targetId, _subjectOf(op.payloadJson), queueId: op.id);
          continue;
        }
        // Шлюз отклонил запрос (VPN, чужой адрес): дело не в письме — оно
        // остаётся в очереди и повторяется само, без «Отправить снова»
        // (18.11.2026: пять нажатий).
        if (e is me.GatewayBlocked) {
          AppLogger.warning('Отправка из очереди: шлюз организации не пропустил запрос — '
              'повтор позже (queueId=${op.id})');
          _gatewayRefused.add(op.id);
          await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id))).write(SyncQueueCompanion(
            operationType: const Value('send_email'),
            retryCount: Value(op.retryCount + 1),
            lastAttemptAt: Value(DateTime.now()),
            errorMessage: Value(_l10n().tr('offlineErrGateway')),
          ));
          // Два часа отказов — «не отправлено» с уведомлением, как после
          // других сбоев.
          if (DateTime.now().difference(retryWindowStart(op)) >= gatewayRetryWindow) {
            _gatewayRefused.remove(op.id);
            await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id)))
                .write(const SyncQueueCompanion(operationType: Value('send_failed')));
            AppLogger.warning('Письмо помечено как НЕ доставленное: шлюз не пропускал ${op.retryCount + 1} попыток');
            await _notifyNotSent(op.accountId, op.targetId, _subjectOf(op.payloadJson), queueId: op.id);
            continue;
          }
          wakeNoLaterThan(DateTime.now().add(retryDelay(op.retryCount + 1)));
          continue;
        }
        // 4xx у SMTP — «попробуйте позже» (серые списки, занятый ящик).
        final isTransient = _isTransientError('$e') || (e is SmtpException && (e.response.code ?? 0) ~/ 100 == 4);
        AppLogger.error('Отправка из очереди не удалась (${isTransient ? "временная" : "постоянная"}): $e');
        // Возвращаем запись в очередь (она могла быть захвачена выше).
        await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id)))
            .write(SyncQueueCompanion(
          operationType: const Value('send_email'),
          retryCount: Value(op.retryCount + 1),
          lastAttemptAt: Value(DateTime.now()),
          errorMessage: Value(queueErrorText(e, _l10n(), transient: isTransient)),
        ));

        // Постоянные ошибки (4xx, кроме 408/429) — три попытки. Временные
        // (сеть, таймаут, 5xx) — сутки (25.11.2026, мобильный интернет: сервер
        // по нескольку часов не пускал, а через 10 попыток за 20 минут
        // письмо считалось не отправленным и уходило только вручную).
        final giveUp = isTransient
            ? DateTime.now().difference(retryWindowStart(op)) >= transientRetryWindow
            : op.retryCount + 1 >= 3;
        if (!giveUp) wakeNoLaterThan(DateTime.now().add(retryDelay(op.retryCount + 1)));
        if (giveUp) {
          // «Не отправлено» — без «уйдёт само»: дальше только «Отправить снова».
          await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id))).write(SyncQueueCompanion(
              operationType: const Value('send_failed'),
              errorMessage: Value(queueErrorText(e, _l10n(), transient: false))));
          AppLogger.warning('Письмо помечено как НЕ доставленное после ${op.retryCount + 1} попыток: ${op.targetId}');
          // Сообщаем пользователю: письмо помечалось недоставленным только в
          // БД, и человек продолжал считать его отправленным. Для деловой
          // переписки это недопустимо — уведомляем явно.
          // Тему берём из payload заново: переменная subject объявлена внутри
          // try и в catch-блоке недоступна.
          await _notifyNotSent(op.accountId, op.targetId, _subjectOf(op.payloadJson), queueId: op.id);
        }
      } finally {
        _preparing.remove(op.id);
      }
    }

    if (nextWake != null) _wakeAt(accountId, nextWake!);
    return sent;
  }

  /// Записи очереди, которые разбирает проход этого изолята (от проверки
  /// до конца отправки).
  final Set<int> _preparing = {};

  /// Захват записи: отправляет только тот, кто атомарно перевёл её в
  /// «отправляется».
  Future<bool> _claim(AppDatabase db, int id) async =>
      await (db.update(db.syncQueue)
            ..where((q) => q.id.equals(id) & q.operationType.isIn(const ['send_email', 'send_pending'])))
          .write(SyncQueueCompanion(
        operationType: const Value(_inflight),
        lastAttemptAt: Value(DateTime.now()),
      )) ==
      1;

  /// Ответ или пересылка силами сервера ([ServerSend]).
  ///  · sent — письмо ушло, запись очереди и строка «Исходящих» убраны;
  ///  · fallback — сервер так не может или отказал: запись переписана без
  ///    «server», письмо уходит обычной отправкой (с цитатой и файлами);
  ///  · skipped — запись взял другой участник.
  /// Временный сбой (сеть, таймаут, 5xx, шлюз) — исключение: запись остаётся
  /// в очереди и повторяется тем же путём, без скачивания вложений. Повтор
  /// ActiveSync безопасен — тот же ClientId сервер опознает (Status 118).
  Future<_ServerOutcome> _sendViaServer(
    AppDatabase db,
    AccountModel account,
    SyncQueueData op,
    Map<String, dynamic> payload,
    ServerSend server, {
    required List<EmailAddress> to,
    required List<EmailAddress> cc,
    required List<EmailAddress> bcc,
    required String subject,
    required String sensitivity,
    required String importance,
  }) async {
    if (!await _claim(db, op.id)) return _ServerOutcome.skipped;
    AppLogger.info('Отправка из очереди: начало, ${server.reply ? 'ответ' : 'пересылка'} силами сервера '
        '(queueId=${op.id})');
    final engine = _ref.read(mailEngineServiceProvider);
    _sendingHere.add(op.id);
    final beat = Timer.periodic(inflightBeat, (_) => _touchInflight(db, op.id));
    var ok = false;
    String? refused;
    try {
      ok = server.reply
          ? await engine.replyOnServer(account,
              itemId: server.itemId,
              folderId: server.folderId,
              to: to,
              cc: cc,
              subject: subject,
              bodyHtml: server.bodyHtml,
              clientId: server.clientId,
              sensitivity: sensitivity,
              importance: importance,
              replyAll: server.replyAll,
              easQuoteHeader: server.quoteHeader,
              rethrowErrors: true)
          : await engine.forwardOnServer(account,
              itemId: server.itemId,
              folderId: server.folderId,
              to: to,
              cc: cc,
              bcc: bcc,
              subject: subject,
              bodyHtml: server.bodyHtml,
              clientId: server.clientId,
              sensitivity: sensitivity,
              importance: importance,
              easQuoteHeader: server.quoteHeader,
              rethrowErrors: true);
    } catch (e) {
      if (e is me.GatewayBlocked || _isUncertain(e) || _isTransientError('$e')) rethrow;
      refused = '$e';
    } finally {
      beat.cancel();
      _sendingHere.remove(op.id);
    }
    if (!ok) {
      payload.remove('server');
      await (db.update(db.syncQueue)..where((q) => q.id.equals(op.id) & q.operationType.equals(_inflight)))
          .write(SyncQueueCompanion(operationType: const Value('send_email'), payloadJson: Value(jsonEncode(payload))));
      AppLogger.warning('Сервер не выполнил ${server.reply ? 'ответ' : 'пересылку'}'
          '${refused == null ? '' : ' ($refused)'} — письмо уходит обычной отправкой (queueId=${op.id})');
      return _ServerOutcome.fallback;
    }
    await (db.delete(db.syncQueue)..where((q) => q.id.equals(op.id))).go();
    await (db.delete(db.emails)..where((e) => e.id.equals(op.targetId))).go();
    AppLogger.info(server.reply
        ? 'Ответ собран сервером: исходное письмо не скачивалось (queueId=${op.id})'
        : 'Пересылка выполнена сервером: вложения не скачивались (queueId=${op.id})');
    await _dropSentDraft(payload['dropDraft']);
    unawaited(_createPlan(account, payload));
    unawaited(_showSentInConversation(account,
        to: to,
        cc: cc,
        subject: subject,
        html: payload['bodyHtml'] as String? ?? server.bodyHtml,
        inReplyTo: payload['inReplyTo'] as String?,
        hasAttachments: (payload['attachments'] as List?)?.isNotEmpty == true ||
            (payload['remoteAttachments'] as List?)?.isNotEmpty == true));
    _afterSent(account);
    return _ServerOutcome.sent;
  }

  static const _inflight = 'send_inflight';

  /// Отправка «отправляется», а её участник молчит дольше этого, — прервана
  /// (14.12.2026, журнал владельца: приложение упало посреди отправки, и
  /// письмо 15 минут висело «отправляется» без «Удалить» и «Отправить
  /// сейчас»). Идущая отправка отмечается раз в [inflightBeat].
  static const inflightStaleAfter = Duration(seconds: 60);

  /// Как часто идущая отправка отмечает «жива».
  static const inflightBeat = Duration(seconds: 15);

  /// Строка очереди «отправляется», но отправка прервана (процесс упал,
  /// приложение закрыли): отметки «жива» нет дольше [inflightStaleAfter].
  static bool inflightInterrupted(String type, DateTime? lastAttemptAt, DateTime now) =>
      type == _inflight && (lastAttemptAt == null || now.difference(lastAttemptAt) > inflightStaleAfter);

  /// Идёт ли отправка строки очереди прямо сейчас (не прервана).
  static bool inflightLive(String type, DateTime? lastAttemptAt, DateTime now) =>
      type == _inflight && !inflightInterrupted(type, lastAttemptAt, now);

  /// Условие SQL «строку можно взять или отменить»: ждёт отправки или
  /// отправка прервана ([inflightInterrupted]).
  static Expression<bool> takable($SyncQueueTable q, List<String> types) =>
      q.operationType.isIn(types) |
      (q.operationType.equals(_inflight) &
          (q.lastAttemptAt.isNull() |
              q.lastAttemptAt.isSmallerThanValue(DateTime.now().subtract(inflightStaleAfter))));

  /// Отправки этого изолята, которые идут сейчас: их не считаем прерванными,
  /// даже если отметка «жива» не записалась.
  final Set<int> _sendingHere = {};

  void _touchInflight(AppDatabase db, int id) {
    unawaited((db.update(db.syncQueue)..where((q) => q.id.equals(id) & q.operationType.equals(_inflight)))
        .write(SyncQueueCompanion(lastAttemptAt: Value(DateTime.now())))
        .then((_) {}, onError: (Object e) => AppLogger.debug('Отправка: отметка «жива» не записана: $e')));
  }

  /// Текст ошибки в карточке «Ожидают отправки»: понятная причина вместо
  /// «Exception: EAS SendMail: HTTP 0 (письмо не отправлено)» (диагностика
  /// 04.12.2026: сеть обрывала защищённое подключение); при временном сбое —
  /// что письмо уйдёт само.
  @visibleForTesting
  static String queueErrorText(Object e, AppLocalizations l10n, {required bool transient}) {
    final reason = shortErrorText(e, l10n);
    if (!transient || reason.isEmpty) return reason;
    final cap = reason[0].toUpperCase() + reason.substring(1);
    return '$cap — ${l10n.tr('offlineWillRetry')}';
  }

  /// Сколько повторять отправку при временных сбоях (сеть, таймаут, 5xx).
  static const transientRetryWindow = Duration(hours: 24);

  /// Пауза перед попыткой номер [retry] (считая с 1): 30 с, 1, 2, 4, 8 мин,
  /// дальше — 10 мин. Повторы ещё и при смене сети и каждой синхронизации.
  static Duration retryDelay(int retry) {
    if (retry <= 0) return Duration.zero;
    final secs = 30 * (1 << (retry - 1).clamp(0, 5));
    return Duration(seconds: secs > 600 ? 600 : secs);
  }

  /// Начало окна повторов: время постановки в очередь, у отложенного
  /// письма — назначенное время, после «Отправить сейчас» — это нажатие.
  @visibleForTesting
  static DateTime retryWindowStart(SyncQueueData op) {
    var start = op.createdAt;
    try {
      final p = jsonDecode(op.payloadJson) as Map;
      for (final k in const ['scheduledAt', 'retryFrom']) {
        final at = DateTime.tryParse(p[k] as String? ?? '');
        if (at != null && at.isAfter(start)) start = at;
      }
    } catch (_) {}
    return start;
  }

  /// Письмо ушло — серверный черновик, из которого брались не скачанные
  /// файлы, больше не нужен (на телефоне его строку убрало окно письма).
  /// Без связи удаление встаёт в очередь действий.
  Future<void> _dropSentDraft(Object? ref) async {
    if (ref is! Map) return;
    final accountId = ref['accountId'], id = ref['id'], folderId = ref['folderId'];
    if (accountId is! String || id is! String || folderId is! String) return;
    final account = _ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull;
    if (account == null) return;
    try {
      await _ref.read(emailActionsProvider).delete(account, id, folderId, hard: true);
    } catch (e) {
      AppLogger.warning('Отправка: черновик на сервере не удалён — $e');
    }
  }

  /// Письмо из «Исходящих» вернулось в «Черновики» ([draftId]): серверный
  /// черновик, из которого оно брало файлы, заменится им при выгрузке —
  /// без второй копии в «Черновиках».
  Future<void> _replaceHeldDraft(String draftId, SyncQueueData? op) async {
    if (op == null) return;
    try {
      final ref = (jsonDecode(op.payloadJson) as Map)['dropDraft'];
      if (ref is! Map || ref['accountId'] != op.accountId) return;
      final id = ref['id'], folderId = ref['folderId'];
      if (id is! String || folderId is! String) return;
      await _ref.read(draftSyncServiceProvider).rememberReplace(draftId, (id: id, folderId: folderId), accountId: op.accountId);
    } catch (e) {
      AppLogger.debug('Черновик из «Исходящих»: связь с серверной копией не записана — $e');
    }
  }

  /// Картинки исходного письма в цитате (cid:) — в письмо перед отправкой
  /// ([ref] — {accountId, emailId} исходного письма). Исходного письма нет
  /// или картинку не скачать — ссылка остаётся (письмо уходит как раньше).
  Future<String> _embedQuoteImages(Object? ref, String html) async {
    if (ref is! Map || !html.toLowerCase().contains('cid:')) return html;
    final accountId = ref['accountId'];
    final emailId = ref['emailId'];
    if (accountId is! String || emailId is! String) return html;
    try {
      final row = await _ref.read(databaseProvider).getEmailById(emailId, accountId: accountId);
      if (row == null) return html;
      return await _ref
          .read(mailOpenCacheProvider)
          .embedInlineImages(accountId, emailModelFromRow(row), html)
          .timeout(const Duration(minutes: 2));
    } catch (e) {
      AppLogger.warning('Отправка: картинки цитаты не вложены — $e');
      return html;
    }
  }

  /// Прерванные отправки ящика ([inflightInterrupted]: процесс упал или его
  /// закрыли посреди отправки — раньше ждали 15 минут, и всё это время
  /// письмо висело «отправляется» без кнопок). Ушло письмо или нет —
  /// неизвестно. ActiveSync — снова в очередь: повтор с тем же ClientId,
  /// принятое письмо сервер второй раз не отправит (Status 118). Остальные —
  /// «не отправлено» с просьбой проверить «Отправленные»: повтор SMTP или
  /// EWS вслепую мог бы дать получателю дубль делового письма.
  /// Возвращает, когда проверить снова: чужая отправка ещё отмечается.
  Future<DateTime?> _resolveStaleInflight(AppDatabase db, String accountId) async {
    final rows = await (db.select(db.syncQueue)
          ..where((q) => q.accountId.equals(accountId) & q.operationType.equals(_inflight)))
        .get();
    if (rows.isEmpty) return null;
    final now = DateTime.now();
    final account = _ref.read(accountsProvider).where((a) => a.id == accountId).firstOrNull;
    final eas = account?.usesEas ?? false;
    final transport = account == null ? null : _ref.read(mailTransportFactoryProvider).forAccount(account);
    DateTime? recheck;
    for (final op in rows) {
      if (_sendingHere.contains(op.id)) continue;
      if (!inflightInterrupted(op.operationType, op.lastAttemptAt, now)) {
        final at = op.lastAttemptAt!.add(inflightStaleAfter + const Duration(seconds: 2));
        if (recheck == null || at.isBefore(recheck)) recheck = at;
        continue;
      }
      // Только если строка всё ещё прервана: отметка «жива» между чтением и
      // записью значит, что отправка идёт.
      final stillStale = db.update(db.syncQueue)
        ..where((q) =>
            q.id.equals(op.id) &
            q.operationType.equals(_inflight) &
            (q.lastAttemptAt.isNull() | q.lastAttemptAt.isSmallerThanValue(now.subtract(inflightStaleAfter))));
      if (eas) {
        final n = await stillStale.write(const SyncQueueCompanion(
          operationType: Value('send_email'),
          errorMessage: Value(null),
        ));
        if (n == 1) {
          AppLogger.warning('Отправка прервана (queueId=${op.id}) — ActiveSync: повтор с тем же ClientId, '
              'принятое письмо сервер второй раз не отправит');
        }
        continue;
      }
      final n = await stillStale.write(SyncQueueCompanion(
        operationType: const Value('send_failed'),
        errorMessage: Value(_l10n().tr('offlineErrInterrupted')),
      ));
      if (n != 1) continue;
      if (transport is StagedTransport) {
        final payload = jsonDecode(op.payloadJson) as Map<String, dynamic>;
        final clientId = payload['clientId'] as String?;
        final from = payload['from'] as Map<String, dynamic>?;
        final l = Letter(
            to: const [],
            subject: '',
            bodyHtml: '',
            from: from == null ? null : EmailAddress(email: from['email'] as String));
        if (clientId != null && await _foundInSent(transport as StagedTransport, account!, l, clientId)) {
          await _dropRow(op.id);
          await (db.delete(db.emails)..where((e) => e.id.equals(op.targetId))).go();
          continue;
        }
      }
      AppLogger.warning('Отправка прервана, статус неизвестен: queueId=${op.id}');
      await _notifyUncertain(op.accountId, op.targetId, op.payloadJson);
    }
    return recheck;
  }

  Future<void> _notifyUncertain(String accountId, String targetId, String payloadJson) async {
    var subject = '';
    try {
      subject = (jsonDecode(payloadJson) as Map<String, dynamic>)['subject'] as String? ?? '';
    } catch (_) {}
    try {
      final l10n = _l10n();
      await _ref.read(notificationServiceProvider).showReminderNotification(
            id: targetId.hashCode & 0x7FFFFFFF,
            title: l10n.tr('offlineCheckSentTitle'),
            body: subject.isEmpty
                ? l10n.tr('offlineUnknownIfSent')
                : l10n.tr('offlineUnknownIfSentSubject').replaceAll('{subject}', subject),
            payload: 'outbox:$accountId:$targetId',
          );
    } catch (_) {}
  }

  /// Уведомление «Письмо не отправлено» (нажатие открывает список очереди).
  Future<void> _notifyNotSent(String accountId, String targetId, String subject, {int? queueId}) async {
    try {
      final l10n = _l10n();
      await _ref.read(notificationServiceProvider).showReminderNotification(
            id: (queueId ?? targetId).hashCode & 0x7FFFFFFF,
            title: l10n.tr('offlineNotSentTitle'),
            body: subject.isEmpty ? l10n.tr('offlineNotDelivered') : subject,
            payload: 'outbox:$accountId:$targetId',
          );
    } catch (e) {
      AppLogger.warning('Уведомление о недоставке не показано: $e');
    }
  }

  static String _subjectOf(String payloadJson) {
    try {
      return (jsonDecode(payloadJson) as Map<String, dynamic>)['subject'] as String? ?? '';
    } catch (_) {
      return '';
    }
  }

  /// Письмо не принято по размеру? Шлюз перед Exchange не пропустил большое
  /// письмо или сервер назвал лимит в тексте ошибки. null — другая ошибка.
  static MessageTooLargeException? tooLargeOf(Object e) {
    if (e is MessageTooLargeException) return e;
    if (e is me.GatewaySizeRejected) return MessageTooLargeException(sizeBytes: e.bytes, gateway: true);
    final limit = AttachmentLimitStore.parseLimitFromError('$e');
    return limit == null ? null : MessageTooLargeException(limitBytes: limit);
  }

  /// Причина для человека: что не пропустили и что сделать.
  static String tooLargeText(AppLocalizations l10n, MessageTooLargeException e) {
    String mb(int b) => (b / 1048576).toStringAsFixed(1).replaceAll('.', l10n.localeCode == 'en' ? '.' : ',');
    if (e.gateway) {
      return l10n.tr('sendTooLargeGateway').replaceAll('{mb}', e.sizeBytes == null ? '?' : mb(e.sizeBytes!));
    }
    return l10n.tr('sendTooLargeServer').replaceAll('{mb}', e.limitBytes == null ? '?' : mb(e.limitBytes!));
  }

  /// «Отменить» в «Исходящих» (21.11.2026): письмо больше не отправляется и
  /// возвращается в «Черновики» — с адресатами, текстом и файлами. Письмо,
  /// которое уже отправляется, отменить нельзя — null.
  /// Возвращает id черновика.
  Future<String?> cancelToDraft(SyncQueueData op) async {
    // Отсчёт перед отправкой: письмо уже лежит в «Исходящих» строкой
    // базы — она и становится черновиком.
    if (op.targetId.startsWith('undosend_') && op.operationType != 'send_failed') {
      return await cancelUndoSend(op.targetId) ? op.targetId : null;
    }
    _undoTimers.remove(op.targetId)?.cancel();
    final db = _ref.read(databaseProvider);
    // Сначала убрать из очереди — только если отправка ещё не началась.
    final removed = await (db.delete(db.syncQueue)
          ..where((q) => q.id.equals(op.id) & takable(q, const ['send_email', 'send_pending', 'send_failed'])))
        .go();
    if (removed == 0) return null;
    final id = await _queuedToDraft(op);
    if (id == null) {
      // Черновик не записался — письмо не теряем: обратно в «Исходящие»
      // неотправленным, чтобы его было видно.
      await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
            accountId: op.accountId,
            operationType: 'send_failed',
            targetId: op.targetId,
            payloadJson: op.payloadJson,
            createdAt: op.createdAt,
            errorMessage: Value(op.errorMessage),
          ));
      return null;
    }
    await (db.delete(db.emails)..where((e) => e.id.equals(op.targetId))).go();
    return id;
  }

  /// «Отменить» у письма «Исходящих» в ленте (01.12.2026): по id строки
  /// письма — как кнопка в папке «Исходящие» (и для неотправленного). null —
  /// письмо уже уходит или ушло.
  Future<String?> cancelOutboxEmail(String outboxId) async {
    final db = _ref.read(databaseProvider);
    final op = await (db.select(db.syncQueue)
          ..where((q) => q.targetId.equals(outboxId))
          ..limit(1))
        .getSingleOrNull();
    if (op == null) return null;
    return cancelToDraft(op);
  }

  /// «В черновики» для неотправленного письма (1.7.2+114): письмо из
  /// очереди становится черновиком того же ящика — с адресатами, текстом и
  /// файлами; там его можно поправить (уменьшить фото) и отправить снова.
  /// Возвращает id черновика или null, если не вышло.
  Future<String?> failedToDraft(SyncQueueData op) async {
    final db = _ref.read(databaseProvider);
    final id = await _queuedToDraft(op);
    if (id == null) return null;
    await (db.delete(db.syncQueue)..where((q) => q.id.equals(op.id))).go();
    await (db.delete(db.emails)..where((e) => e.id.equals(op.targetId))).go();
    AppLogger.info('Неотправленное письмо — в черновики: queueId=${op.id} → $id');
    return id;
  }

  /// Черновик из записи очереди; не вышло — null.
  Future<String?> _queuedToDraft(SyncQueueData op) async {
    try {
      final p = jsonDecode(op.payloadJson) as Map<String, dynamic>;
      List<Map<String, String>> rcpt(Object? v) => [
            for (final r in (v as List?) ?? const [])
              if (r is Map && r['email'] is String)
                {
                  'email': r['email'] as String,
                  if (r['displayName'] is String && (r['displayName'] as String).isNotEmpty)
                    'name': r['displayName'] as String,
                },
          ];
      final id = 'draft-${const Uuid().v4()}';
      final draft = DraftData(
        id: id,
        accountId: op.accountId,
        to: rcpt(p['to']),
        cc: rcpt(p['cc']),
        bcc: rcpt(p['bcc']),
        subject: p['subject'] as String? ?? '',
        body: p['bodyHtml'] as String? ?? '',
        sensitivity: p['sensitivity'] as String?,
        savedAt: DateTime.now(),
        files: _draftFilesOf(op.payloadJson),
      );
      if (!await _ref.read(draftAutosaveProvider).saveStandalone(draft)) return null;
      final db = _ref.read(databaseProvider);
      // Файлы не записались (нет места) — письмо остаётся в «Исходящих», а не
      // возвращается без вложений.
      if (draft.files.isNotEmpty) {
        final row = await (db.select(db.emails)..where((e) => e.id.equals(id))).getSingleOrNull();
        if ((row?.attachmentsJson ?? '').isEmpty) {
          await (db.delete(db.emails)..where((e) => e.id.equals(id))).go();
          return null;
        }
      }
      // Ответ остаётся в своей переписке: цепочка — в черновик.
      final chain = p['inReplyTo'];
      if (chain is String && chain.isNotEmpty) {
        await (db.update(db.emails)..where((e) => e.id.equals(id))).write(EmailsCompanion(referencesStr: Value(chain)));
      }
      await _replaceHeldDraft(id, op);
      return id;
    } catch (e) {
      AppLogger.warning('Неотправленное письмо в черновики не перенесено: $e');
      return null;
    }
  }

  /// Ошибка «ответ не дождались»: письмо могло уже уйти на сервере.
  /// Сбой подключения или входа SMTP ([me.SmtpNotSentException]) — не
  /// «неясный» тайм-аут: письмо до сервера не дошло, повтор безопасен.
  static bool _isUncertain(Object e) =>
      e is me.SendOutcomeUnknown ||
      e is! me.SmtpNotSentException && (e is TimeoutException || '$e'.toLowerCase().contains('timed out'));

  /// Временная ли ошибка (стоит повторять) — 502/503/таймаут/нет сети.
  bool _isTransientError(String error) {
    final e = error.toLowerCase();
    return e.contains('502') || e.contains('503') || e.contains('504') ||
        e.contains('429') || e.contains('408') ||
        e.contains('timeout') || e.contains('timed out') ||
        e.contains('socket') || e.contains('connection') ||
        e.contains('network') || e.contains('bad gateway') ||
        e.contains('unavailable') ||
        // Нет ответа сервера (обрыв VPN, Wi-Fi): «HTTP 0» у ActiveSync.
        e.contains('http 0');
  }

  /// Количество писем в очереди отправки
  Future<int> pendingCount(String accountId) async {
    final db = _ref.read(databaseProvider);
    final result = await db.customSelect(
      'SELECT COUNT(*) as c FROM sync_queue WHERE account_id = ? AND operation_type = ?',
      variables: [Variable.withString(accountId), Variable.withString('send_email')],
    ).getSingle();
    return result.data['c'] as int? ?? 0;
  }
}

// lib/services/mail/imap/imap_service.dart
// Полная IMAP/SMTP реализация через enough_mail:
// - IMAP IDLE для push-уведомлений
// - Получение папок, писем с пагинацией
// - Отправка через SMTP
// - Обработка charset (CP1251, KOI8-R)
// - Chunked download для больших вложений
// - Reconnect при разрыве

import 'dart:isolate';
import '../../../core/utils/text_safe.dart';
import '../../../core/errors/app_exceptions.dart'
    show looksLikeAuthError, PushAuthFailure, OAuthRefreshFailure, TlsRequiredException;
import '../../security/managed_config.dart' show ManagedPolicy;
import 'dart:async';
import 'dart:math' show Random;
import 'dart:io';
import 'dart:convert';
import '../unsubscribe_service.dart' show encodeListUnsubscribe;
import '../server_spam.dart' show ServerSpamHints, ServerSpamMark;
import '../mime_attach.dart';
import '../mail_search_query.dart';
import '../../security/mail_classification.dart' show MailLabel;
import '../delivery/delivery_report.dart' show DeliveryReportHints;
import '../../security/smime_mime.dart' show SmimeMime;
import '../../security/bimi/bimi_rules.dart' show ownAuthResultsHeader;
import 'dart:typed_data';
import 'package:enough_mail/enough_mail.dart';
import 'package:mail_engine/mail_engine.dart'
    show
        asciiDomainOf,
        DsnRequest,
        ImapNoRight,
        ImapNotifyChange,
        ImapNotifyRejected,
        ImapRights,
        MimeInlineImages,
        NotifyImapClient,
        Preheader,
        SmtpNotSentException,
        TolerantImapClient,
        TolerantSmtpClient,
        WireMailboxPaths;
import 'package:drift/drift.dart' show Value, BooleanExpressionOperators;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/logging/app_logger.dart';
import '../../sync/push_health.dart';
import 'idle_tuner.dart';
import '../../../core/security/secure_storage_service.dart';
import '../oauth/oauth_service.dart';
import '../../../core/utils/charset_handler.dart';
import '../../../core/utils/encoded_words.dart';
import '../../../data/database/app_database.dart' show EmailsCompanion;
import '../../../data/providers/database_provider.dart';
import '../../../data/models/account_model.dart';
import '../../../data/models/email_model.dart';
import '../../../data/models/folder_model.dart';
import '../../../core/network/certificate_pinning_bridge.dart';
import '../../../data/models/mail_quota.dart';
import '../../../features/settings/providers/settings_provider.dart' show EmailFetchMode;

final imapServiceProvider = Provider<ImapService>((ref) {
  final secureStorage = ref.watch(secureStorageProvider);
  final service = ImapService(secureStorage);
  // Подключаем обновление OAuth-токена (refresh при истечении).
  service.tokenRefresher =
      (account, force) => ref.read(oauthServiceProvider).ensureValidToken(account, force: force);
  // После переноса на сервере у письма НОВЫЙ UID в папке назначения, а
  // локальная строка осталась со старым id («из_папки:UID»). Действия над ней
  // ушли бы с чужим UID. Переименовываем строку (если сервер сообщил новый
  // UID) или убираем — синхронизация папки назначения принесёт её заново.
  service.onMoved = (accountId, oldId, toFolderId, newId) async {
    try {
      final db = ref.read(databaseProvider);
      if (newId != null) {
        await (db.update(db.emails)
              ..where((e) => e.accountId.equals(accountId) & e.id.equals(oldId)))
            .write(EmailsCompanion(id: Value(newId), folderId: Value(toFolderId)));
        final row = await db.getEmailById(newId, accountId: accountId);
        if (row != null) {
          // Текст вложений — с письмом под новым номером (1.15.1).
          await db.renameEmailFts(accountId, oldId, newId,
              subject: row.subject,
              fromText: '${row.fromName ?? ''} ${row.fromEmail}',
              body: row.bodyPlain ?? row.bodyPreview ?? '');
        } else {
          await db.removeEmailFts(oldId, accountId: accountId);
        }
      } else {
        // Письмо придёт синхронизацией папки назначения — текст его вложений
        // вернётся к нему по Message-ID (1.15.1).
        await db.keepAttachmentsTextForReturn(accountId, oldId);
        await db.removeEmailFts(oldId, accountId: accountId);
        await (db.delete(db.emails)
              ..where((e) => e.accountId.equals(accountId) & e.id.equals(oldId)))
            .go();
      }
    } catch (e) {
      AppLogger.debug('IMAP onMoved: $e');
    }
  };
  // Закрываем все соединения при пересоздании провайдера (logout/смена аккаунта),
  // чтобы не оставлять висящие IMAP/SMTP-сокеты.
  ref.onDispose(service.dispose);
  return service;
});

/// Операция IMAP не завершилась за отведённое время (см. ImapService._withClient).
class ImapOperationHung implements Exception {
  final Duration limit;
  const ImapOperationHung(this.limit);
  @override
  String toString() => 'IMAP: операция не завершилась за ${describe(limit)}';

  /// «45 с», «5 мин» — срок для журнала.
  static String describe(Duration d) => d.inSeconds < 120 ? '${d.inSeconds} с' : '${d.inMinutes} мин';
}

class ImapService {
  final SecureStorageService _secureStorage;
  final Map<String, ImapClient> _imapClients = {};
  final Map<String, SmtpClient> _smtpClients = {};

  // ── Мьютекс на аккаунт (КРИТИЧНО) ────────────────────────────────────────
  // IMAP имеет СОСТОЯНИЕ: сначала SELECT папки, потом FETCH/STORE в ней.
  // Клиент у аккаунта один и общий. Внутренняя очередь enough_mail сериализует
  // отдельные команды, но НЕ группирует их в транзакцию. Поэтому две
  // параллельные операции чередуются так:
  //     SELECT «Отправленные» · SELECT «Входящие» · FETCH · FETCH
  // и FETCH первой операции читает ЧУЖУЮ папку — письма сохраняются не туда.
  // Сценарий реальный: фоновый синк идёт по одной папке, пользователь тянет
  // вниз в другой. Ниже — последовательная очередь на аккаунт: пара
  // «выбрать папку + работа с ней» выполняется целиком.
  final Map<String, Future<void>> _accountLocks = {};

  Future<T> _withAccountLock<T>(String accountId, Future<T> Function() action) async {
    final previous = _accountLocks[accountId];
    final gate = Completer<void>();
    _accountLocks[accountId] = gate.future;
    if (previous != null) {
      try {
        await previous; // ждём завершения предыдущей операции этого аккаунта
      } catch (_) {
        // ошибка предыдущей операции не должна блокировать следующую
      }
    }
    try {
      return await action();
    } finally {
      gate.complete();
      if (identical(_accountLocks[accountId], gate.future)) {
        unawaited(_accountLocks.remove(accountId));
      }
    }
  }


  /// Операция на общем клиенте аккаунта — под мьютексом и с ОДНИМ повтором
  /// на новом соединении, если старое оборвалось.
  ///
  /// Сервер закрывает простаивающее IMAP-соединение (обычно через 30 минут),
  /// мобильная сеть меняет адрес, ноутбук просыпается — а клиент в пуле
  /// по-прежнему считает себя «вошедшим». Раньше после этого любая операция
  /// падала до перезапуска приложения.
  ///
  /// [limit] — потолок времени одной операции. Операции аккаунта идут по
  /// очереди, и одна зависшая (сокет не закрыт, ответ не пришёл, таймаут
  /// клиента не сработал) раньше останавливала ВСЕ следующие: синхронизация
  /// Яндекса 06.10 не завершилась ни разу за два часа, а пересинхронизация и
  /// обновление жестом становились в очередь за ней. Теперь по истечении
  /// срока соединение закрывается, операция падает с таймаутом, очередь идёт.
  ///
  /// [retryHung] — для лёгких команд с коротким сроком (список папок, 2.3.2):
  /// не ответившее за срок соединение, скорее всего, мертво (сервер закрыл
  /// его, а телефон об этом не узнал) — один повтор на новом. Журнал
  /// владельца 11.11.2026: «список папок» Яндекса шёл больше минуты, а срок
  /// операции был общий, 5 минут, — всё это время ящик не обновлялся.
  ///
  /// [download] — скачивание вложения (2.7.2, журнал владельца 23.11.2026:
  /// при плохой связи вложение качалось без конца, синхронизация ящика всё
  /// это время стояла в очереди за ним — до 20 минут): своё соединение и своя
  /// очередь, синхронизация его не ждёт.
  ///
  /// [stall] — приём встал: столько времени от сервера не пришло ни байта —
  /// соединение закрывается, операция повторяется на новом (один раз).
  ///
  /// Обрыв соединения (сеть, сервер, смена сети — [dropConnections]) операция
  /// узнаёт сразу ([TolerantImapClient.lost]), а не по тайм-ауту: enough_mail
  /// команды на закрытом сокете не завершает.
  Future<T> _withClient<T>(AccountModel account, Future<T> Function(ImapClient client) action,
      {Duration limit = const Duration(minutes: 5),
      bool Function()? canRetry,
      bool retryHung = false,
      bool download = false,
      Duration? stall}) {
    void drop() => download ? _dropDownloadClient(account.id, 'обрыв') : _dropClient(account.id);
    return _withAccountLock(download ? '${account.id}#dl' : account.id, () async {
      if (download) _downloadIdle.remove(account.id)?.cancel();
      try {
        for (var attempt = 0;; attempt++) {
          final client = await (download ? _getDownloadClient(account) : _getImapClient(account))
              .timeout(const Duration(seconds: 90));
          try {
            return await _guarded(client, action(client), stall: stall, email: account.email, check: stallCheck)
                .timeout(limit, onTimeout: () {
              AppLogger.warning('IMAP ${account.email}: операция не завершилась за '
                  '${ImapOperationHung.describe(limit)} — соединение закрыто');
              drop();
              throw ImapOperationHung(limit);
            });
          } on ImapOperationHung {
            // Обычно не повторяем: зависание — не обрыв, повтор ждал бы снова.
            if (!retryHung || attempt > 0) rethrow;
            AppLogger.info('IMAP ${account.email}: повтор на новом соединении');
          } catch (e) {
            // [canRetry] — для APPEND: обрыв после начала записи мог случиться,
            // когда сервер письмо уже сохранил, и повтор дал бы дубль. Обрыв
            // мёртвого соединения ДО записи (простой пула) повторяем как обычно.
            if (attempt > 0 || !(canRetry?.call() ?? true) || !_isConnectionError(e)) rethrow;
            AppLogger.info('IMAP ${account.email}: соединение потеряно ($e) — переподключаюсь');
            drop();
          }
        }
      } finally {
        // Соединение вложений закрывается, если 2 минуты не нужно: сервер
        // держит его наравне с основным.
        if (download) {
          _downloadIdle[account.id] =
              Timer(const Duration(minutes: 2), () => _dropDownloadClient(account.id, ''));
        }
      }
    });
  }

  /// Операция наперегонки с обрывом соединения и (если задано [stall]) с
  /// остановкой приёма; [check] — как часто смотреть на приём.
  @visibleForTesting
  static Future<T> guarded<T>(ImapClient client, Future<T> op,
          {Duration? stall, String email = '', Duration check = const Duration(seconds: 5)}) =>
      _guarded(client, op, stall: stall, email: email, check: check);

  static Future<T> _guarded<T>(ImapClient client, Future<T> op,
      {Duration? stall, String email = '', Duration check = const Duration(seconds: 5)}) {
    if (client is! TolerantImapClient) return op;
    client.touch();
    final done = Completer<T>();
    Timer? watch;
    if (stall != null) {
      watch = Timer.periodic(check, (_) {
        if (done.isCompleted) return;
        final quiet = DateTime.now().difference(client.lastDataAt);
        if (quiet < stall) return;
        watch?.cancel();
        AppLogger.info('IMAP $email: данные не идут ${quiet.inSeconds} с — соединение закрыто');
        unawaited(client.abort('данные не идут ${quiet.inSeconds} с'));
      });
    }
    op.then((v) {
      if (!done.isCompleted) done.complete(v);
    }, onError: (Object e, StackTrace st) {
      if (!done.isCompleted) done.completeError(e, st);
    });
    client.lost.then((_) {}, onError: (Object e, StackTrace st) {
      if (!done.isCompleted) done.completeError(e, st);
    });
    return done.future.whenComplete(() => watch?.cancel());
  }

  // ── Соединение для вложений (2.7.2) ──
  final Map<String, ImapClient> _downloadClients = {};
  final Map<String, DateTime> _downloadUsed = {};
  final Map<String, Timer> _downloadIdle = {};

  Future<ImapClient> _getDownloadClient(AccountModel account) async {
    final c = _downloadClients[account.id];
    final idle = DateTime.now().difference(_downloadUsed[account.id] ?? DateTime(2000));
    if (c != null && c.isLoggedIn && !(c is TolerantImapClient && c.isLost) && idle < const Duration(minutes: 2)) {
      _downloadUsed[account.id] = DateTime.now();
      return c;
    }
    if (c != null) _dropDownloadClient(account.id, '');
    final client = await _connectAndLogin(account);
    _downloadClients[account.id] = client;
    _downloadUsed[account.id] = DateTime.now();
    AppLogger.info('IMAP подключён ✓ (вложения): ${account.email}');
    return client;
  }

  void _dropDownloadClient(String accountId, String reason) {
    _downloadIdle.remove(accountId)?.cancel();
    final c = _downloadClients.remove(accountId);
    if (c != null) _close(c, reason.isEmpty ? 'не нужно' : reason);
  }

  /// Закрыть соединение; ждущие ответа команды — сразу с ошибкой.
  static void _close(ImapClient c, String reason) {
    if (c is TolerantImapClient) {
      unawaited(c.abort(reason));
    } else {
      unawaited(c.disconnect().catchError((Object _) {}));
    }
  }

  static bool _isConnectionError(Object e) {
    if (e is SocketException || e is TimeoutException || e is HandshakeException || e is StateError) {
      return true;
    }
    final s = e.toString().toLowerCase();
    return s.contains('socket') ||
        s.contains('connection') ||
        s.contains('closed') ||
        s.contains('broken pipe') ||
        s.contains('not connected') ||
        s.contains('timeout') ||
        s.contains('timed out');
  }

  void _dropClient(String accountId) {
    final c = _imapClients.remove(accountId);
    // disconnect() асинхронный: ошибку закрытия мёртвого сокета ловим в
    // самом Future (_close), иначе она всплывала бы как необработанная.
    if (c != null) _close(c, 'закрыто');
  }

  // Папки по пути сервера (modified UTF-7) — selectWirePath и wireMailbox
  // (packages/mail_engine/lib/src/transport/wire_mailbox.dart): enough_mail
  // 3 сам кодирует путь-строку, и готовый путь сервера закодировался бы
  // второй раз. До 20.12.2026 (enough_mail 2.1) здесь был _pathForEnoughMail:
  // раскодировать последний сегмент для MOVE/APPEND.

  /// Раскодировать modified UTF-7 (RFC 3501, 5.1.3).
  static String decodeMutf7(String s) {
    if (!s.contains('&')) return s;
    final out = StringBuffer();
    var i = 0;
    while (i < s.length) {
      final c = s[i];
      if (c != '&') {
        out.write(c);
        i++;
        continue;
      }
      final end = s.indexOf('-', i + 1);
      if (end < 0) {
        out.write(s.substring(i));
        break;
      }
      final chunk = s.substring(i + 1, end);
      if (chunk.isEmpty) {
        out.write('&');
      } else {
        var b64 = chunk.replaceAll(',', '/');
        while (b64.length % 4 != 0) {
          b64 += '=';
        }
        try {
          final bytes = base64Decode(b64);
          final units = <int>[
            for (var k = 0; k + 1 < bytes.length; k += 2) (bytes[k] << 8) | bytes[k + 1],
          ];
          out.write(String.fromCharCodes(units));
        } catch (_) {
          out.write(s.substring(i, end + 1));
        }
      }
      i = end + 1;
    }
    return out.toString();
  }

  /// Колбэк обновления OAuth-токена (устанавливается из провайдера, где есть ref).
  /// Вызывается перед использованием access-токена, чтобы обновить истёкший.
  /// (аккаунт, принудительно) — обновление OAuth-токена (OAuthService:
  /// через прокси или напрямую у провайдера).
  Future<void> Function(AccountModel account, bool force)? _ensureToken;
  set tokenRefresher(Future<void> Function(AccountModel account, bool force)? cb) => _ensureToken = cb;

  ImapService(this._secureStorage);

  // ════════════════════════ CONNECT ════════════════════════

  /// Когда общий клиент аккаунта последний раз выдавался в работу.
  final Map<String, DateTime> _lastUsed = {};

  /// Соединение, простоявшее дольше, не проверяется NOOP — сразу новое.
  static const staleAfter = Duration(minutes: 10);

  /// Общий клиент аккаунта для обычных операций (под мьютексом _withAccountLock).
  Future<ImapClient> _getImapClient(AccountModel account) async {
    if (_imapClients.containsKey(account.id)) {
      final client = _imapClients[account.id]!;
      final idle = DateTime.now().difference(_lastUsed[account.id] ?? DateTime(2000));
      if (client.isLoggedIn && idle < const Duration(minutes: 2)) {
        _lastUsed[account.id] = DateTime.now();
        return client;
      }
      // Соединение простояло: сервер или NAT могли его закрыть, а сокет об
      // этом не знает. Без проверки первая команда ждала ответа весь таймаут
      // (3 минуты: «IMAP getFolders error: timeout» в журнале 06.10, Яндекс
      // после паузы). NOOP с коротким таймаутом — и, если молчит, новое.
      // Простояло дольше [staleAfter] — сразу новое (2.2.0, журнал владельца
      // 10.11.2026): после 15 минут сна NOOP не отвечал ни разу, и каждая
      // фоновая проверка ждала по 10 с на ящик — 30–40 с лишних. Живой
      // сервер отвечает на NOOP за доли секунды — ждём 5 с.
      if (client.isLoggedIn && idle < staleAfter) {
        try {
          await client.noop().timeout(const Duration(seconds: 5));
          _lastUsed[account.id] = DateTime.now();
          return client;
        } catch (_) {
          AppLogger.info('IMAP ${account.email}: простоявшее соединение не отвечает — новое');
        }
      } else if (client.isLoggedIn) {
        AppLogger.debug('IMAP ${account.email}: соединение простояло ${idle.inMinutes} мин — новое');
      }
      _imapClients.remove(account.id);
      unawaited(client.disconnect().catchError((Object _) {}));
    }
    final client = await _connectAndLogin(account);
    _imapClients[account.id] = client;
    _lastUsed[account.id] = DateTime.now();
    AppLogger.info('IMAP подключён ✓: ${account.email}');
    return client;
  }

  /// Ошибка входа XOAUTH2 — отказ сервера (тогда токен стоит обновить), а
  /// не обрыв связи или тайм-аут ответа (2.6.0; журнал Samsung S24
  /// 16.11.2026: на «timeout» токен Яндекса обновлялся принудительно,
  /// Яндекс без секрета клиента обновление не принял, и ящик с действующим
  /// токеном мог получить «Требуется вход»).
  static bool isAuthRejection(Object e) {
    if (e is TimeoutException || e is SocketException || e is TlsException) return false;
    final message = switch (e) {
      ImapException(:final message) => message,
      SmtpException(:final message) => message,
      _ => null,
    };
    if ((message ?? '').trim().toLowerCase() == 'timeout') return false;
    final t = e.toString().toLowerCase();
    return !(t.contains('ondone not expected') ||
        t.contains('socket') ||
        t.contains('connection closed') ||
        t.contains('connection reset') ||
        t.contains('timed out'));
  }

  /// Новое соединение + вход. Вынесено, чтобы IDLE мог держать ОТДЕЛЬНЫЙ клиент:
  /// IDLE занимает соединение постоянно, и на общем клиенте он блокировал бы
  /// обычные операции (или конфликтовал с их SELECT).
  /// Срок ответа сервера на вход (2.7.5, журнал пользователя 27.11.2026:
  /// на мобильном интернете ответ на вход Яндекса терялся, и проверка ящика
  /// ждала общий срок ответа — 3 минуты — до обрыва этапа через 90 с; ящик
  /// не обновлялся). Живой сервер отвечает за секунды; не ответил — новое
  /// соединение, один раз.
  @visibleForTesting
  static Duration loginTimeout = const Duration(seconds: 25);

  /// Срок подключения и приветствия сервера.
  @visibleForTesting
  static Duration connectTimeout = const Duration(seconds: 20);

  Future<ImapClient> _connectAndLogin(AccountModel account,
      {bool forIdle = false, bool tokenRetried = false, bool loginRetried = false}) async {
    // Таймаут ответа — только для обычного клиента: IDLE по определению
    // ждёт ответа сервера долго.
    final host = _imapHost(account);
    final port = account.imapPort ?? AppConstants.defaultImapPort;
    // Сертификат, не прошедший системную проверку, — по тем же правилам, что
    // и для HTTPS: принятый пользователем по отпечатку (экран аккаунта →
    // «Безопасность») или корпоративный домен. Раньше IMAP и SMTP эти
    // правила не учитывали, и сервер с собственным сертификатом не работал.
    // Клиент push — с командой NOTIFY (RFC 5465): пока NOTIFY не включён,
    // он ничем не отличается от ImapClient.
    final client = forIdle
        ? NotifyImapClient(
            isLogEnabled: false,
            onBadCertificate: (c) => _acceptCert(c, host, port),
            onParseFailure: AppLogger.info,
          )
        // Ответ, который enough_mail не разобрал, не подвешивает команду до
        // тайм-аута (TolerantImapClient, 2.6.0; см. _fetchSafe).
        : TolerantImapClient(
            isLogEnabled: false,
            defaultWriteTimeout: const Duration(seconds: 30),
            // С запасом: полное письмо с вложениями по медленной сети.
            defaultResponseTimeout: const Duration(minutes: 3),
            onBadCertificate: (c) => _acceptCert(c, host, port),
            onParseFailure: AppLogger.info,
          );

    // Шифрование не задано (аккаунты OAuth его не сохраняют) — по порту:
    // 993 — неявный TLS. Раньше null означал «без TLS», и подключение к 993
    // открытым текстом зависало до таймаута.
    final enc = account.imapEncryption ??
        (port == 143 ? EncryptionType.starttls : EncryptionType.ssl);
    // Организация требует шифрование (MDM require_tls, 2.2.0): открытым
    // текстом не подключаемся.
    if (enc == EncryptionType.none && ManagedPolicy.current.requireTls) throw TlsRequiredException(host: host);
    final useSSL = enc == EncryptionType.ssl;
    AppLogger.info('IMAP → подключение $host:$port (SSL=$useSSL)');

    try {
      await client
          .connectToServer(host, port, isSecure: useSSL)
          .timeout(connectTimeout);
    } catch (e) {
      // «Чёрная дыра» (2.7.16): соединение принято, приветствия нет — сокет
      // закрываем, иначе каждая попытка оставляла его открытым.
      unawaited(client.disconnect().catchError((Object _) {}));
      // Обрыв при установке защищённого соединения — ещё одна попытка через
      // 2 с (журнал пользователя 25.11.2026: на мобильном интернете сервер
      // обрывал часть подключений, следующее нередко проходило).
      if (!isDroppedHandshake(e)) {
        AppLogger.warning('IMAP: не удалось подключиться к $host:$port — $e '
            '(проверьте сервер/порт/сеть)');
        if (e is TimeoutException) throw connectTimedOut(host, port);
        rethrow;
      }
      AppLogger.info('IMAP: $host:$port оборвал защищённое соединение — повтор через 2 с');
      await Future<void>.delayed(const Duration(seconds: 2));
      try {
        await client
            .connectToServer(host, port, isSecure: useSSL)
            .timeout(connectTimeout);
      } catch (e2) {
        unawaited(client.disconnect().catchError((Object _) {}));
        AppLogger.warning('IMAP: не удалось подключиться к $host:$port — $e2 '
            '(проверьте сервер/порт/сеть)');
        if (e2 is TimeoutException) throw connectTimedOut(host, port);
        rethrow;
      }
    }

    if (enc == EncryptionType.starttls) {
      AppLogger.info('IMAP: STARTTLS...');
      await client.startTls();
    }
    // Возможности до входа — чтобы понять, прислал ли сервер новые при входе.
    final capsBeforeLogin = client.serverInfo.capabilitiesText;

    // Аутентификация
    try {
      if (account.mailUsesOAuth) {
        // Обновляем access-токен, если он истёк (иначе IMAP-вход упадёт через ~1 час).
        if (_ensureToken != null) {
          try { await _ensureToken!(account, false); } catch (e) {
            AppLogger.warning('IMAP: не удалось обновить OAuth-токен — $e');
            // Отозванный вход или истёкший токен — в IMAP не входим: вход
            // заведомо плохим токеном засчитывается как неудачный.
            final exp = await _secureStorage.getTokenExpiry(account.id);
            final expired = exp == null || DateTime.now().isAfter(exp);
            if ((e is OAuthRefreshFailure && e.needsSignIn) || expired) {
              unawaited(client.disconnect().catchError((Object _) {}));
              rethrow;
            }
          }
        }
        final token = await _secureStorage.getAccessToken(account.id);
        if (token != null) {
          try {
            await client.authenticateWithOAuth2(account.email, token).timeout(loginTimeout);
          } catch (e) {
            // Обрыв связи или тайм-аут ответа — не отказ: токен не трогаем.
            if (tokenRetried || !isAuthRejection(e)) rethrow;
            // Токен мог быть отозван/просрочен, хотя срок ещё «не истёк»
            // (смена пароля, выход на всех устройствах). Один раз
            // принудительно обновляем и пробуем снова.
            AppLogger.warning('IMAP XOAUTH2 отклонён — обновляю токен: $e');
            unawaited(client.disconnect().catchError((Object _) {}));
            await _ensureToken?.call(account, true);
            final fresh = await _secureStorage.getAccessToken(account.id);
            if (fresh == null || fresh == token) rethrow;
            return await _connectAndLogin(account, forIdle: forIdle, tokenRetried: true, loginRetried: true);
          }
        } else {
          throw Exception('IMAP: No OAuth token');
        }
      } else {
        final password = await _secureStorage.getAccountPassword(account.id);
        // Ящик Google, вошедший через Google до 2.6.7: пароля приложения ещё
        // нет — это ошибка входа («Войти снова» спросит пароль приложения).
        if (password == null && account.type == AccountType.google) {
          throw Exception('IMAP: Gmail authentication failed — app password required');
        }
        if (password == null) throw Exception('IMAP: No password');
        // Логин IMAP — полный email; fallback на email, если username пуст.
        final loginName = account.username.isNotEmpty ? account.username : account.email;
        try {
          await client.login(loginName, password).timeout(loginTimeout);
        } catch (e) {
          if (e is! TimeoutException) {
            AppLogger.warning('IMAP: вход не удался для $loginName — $e '
                '(неверный логин/пароль или требуется пароль приложения)');
          }
          rethrow;
        }
      }
    } on TimeoutException {
      // Сервер не ответил на вход — соединение, скорее всего, мёртвое.
      unawaited(client.disconnect().catchError((Object _) {}));
      if (loginRetried) rethrow;
      AppLogger.info('IMAP ${account.email}: сервер не ответил на вход за '
          '${loginTimeout.inSeconds} с — новое подключение');
      return _connectAndLogin(account, forIdle: forIdle, tokenRetried: tokenRetried, loginRetried: true);
    }

    await _afterLogin(account, client, capsBeforeLogin, forIdle: forIdle);
    return client;
  }

  /// После входа (1.9.x, просьба владельца 31.10.2026): возможности сервера
  /// и ENABLE QRESYNC.
  ///
  /// До входа сервер называет не все возможности (Dovecot — без CONDSTORE и
  /// NOTIFY). Обычно полный список приходит в ответе на вход; не пришёл —
  /// спрашиваем CAPABILITY. ENABLE разрешён только до первого SELECT,
  /// поэтому — здесь, для общего клиента. Клиенту push QRESYNC не нужен:
  /// с ним сервер сообщал бы об удалении иначе (VANISHED вместо EXPUNGE).
  Future<void> _afterLogin(AccountModel account, ImapClient client, String? capsBefore,
      {required bool forIdle}) async {
    final caps = client.serverInfo.capabilitiesText;
    if (caps == null || caps == capsBefore) {
      try {
        await client.capability().timeout(const Duration(seconds: 15));
      } catch (e) {
        AppLogger.debug('IMAP ${account.email}: CAPABILITY — $e');
      }
    }
    if (forIdle || !client.serverInfo.supportsQresync || _qresyncOff.contains(account.id)) return;
    try {
      await client.enable([ImapServerInfo.capabilityQresync]).timeout(const Duration(seconds: 15));
    } catch (e) {
      // Обрыв — не отказ: на следующем соединении попробуем снова.
      if (_isConnectionError(e)) {
        AppLogger.debug('IMAP ${account.email}: ENABLE QRESYNC — $e');
      } else if (_qresyncOff.add(account.id)) {
        AppLogger.warning('IMAP ${account.email}: ENABLE QRESYNC не принят — $e; синхронизация без QRESYNC');
      }
    }
  }

  /// Серверы по умолчанию для почтовых сервисов (аккаунты OAuth хранят
  /// только тип, без адресов). Раньше при пустом адресе подставлялся Gmail —
  /// и ящик Яндекса/Mail.ru пытался войти на imap.gmail.com.
  static const _providerHosts = <AccountType, ({String imap, String smtp})>{
    AccountType.google: (imap: 'imap.gmail.com', smtp: 'smtp.gmail.com'),
    AccountType.yandex: (imap: 'imap.yandex.ru', smtp: 'smtp.yandex.ru'),
    AccountType.mailru: (imap: 'imap.mail.ru', smtp: 'smtp.mail.ru'),
    // Outlook.com/Hotmail/Live и Office 365 — один сервер; SMTP только 587 STARTTLS.
    AccountType.outlook: (imap: 'outlook.office365.com', smtp: 'smtp.office365.com'),
    AccountType.yahoo: (imap: 'imap.mail.yahoo.com', smtp: 'smtp.mail.yahoo.com'),
  };

  String _imapHost(AccountModel account) => imapHostFor(account);

  /// Сервер IMAP ящика: заданный, по типу ящика или по домену адреса
  /// (и для расширения уведомлений iPhone, 2.7.16).
  static String imapHostFor(AccountModel account) {
    final h = account.imapServer?.trim() ?? '';
    if (h.isNotEmpty) return h;
    final byType = _providerHosts[account.type]?.imap;
    if (byType != null) return byType;
    final byDomain = AppConstants.serverConfigForEmail(account.email)?['imap'] as String?;
    return byDomain ?? 'imap.${account.email.split('@').last}';
  }

  String _smtpHost(AccountModel account) {
    final h = account.smtpServer?.trim() ?? '';
    if (h.isNotEmpty) return h;
    final byType = _providerHosts[account.type]?.smtp;
    if (byType != null) return byType;
    final byDomain = AppConstants.serverConfigForEmail(account.email)?['smtp'] as String?;
    return byDomain ?? 'smtp.${account.email.split('@').last}';
  }

  /// Новое SMTP-соединение с входом — НА КАЖДУЮ отправку.
  ///
  /// Раньше SMTP-клиент хранился в пуле. SMTP-серверы закрывают простаивающее
  /// соединение через несколько минут, а клиент продолжал считать себя
  /// «вошедшим»: каждая следующая отправка падала, письмо уходило в очередь и
  /// падало снова — до перезапуска приложения. Отправка редкая, лишнее
  /// TLS-рукопожатие на неё ничего не стоит.
  /// Решение по сертификату, отклонённому системой (см. CertificatePinningService).
  static bool _acceptCert(X509Certificate cert, String host, int port) =>
      CertificatePinningBridge.instance?.evaluate(cert, host, port) ?? false;

  Future<SmtpClient> _openSmtp(AccountModel account, {bool tokenRetried = false}) async {
    final smtpServer = _smtpHost(account);
    if (account.smtpEncryption == EncryptionType.none && ManagedPolicy.current.requireTls) {
      throw TlsRequiredException(host: smtpServer);
    }
    // Терпимый к голому «334» Яндекса (см. TolerantSmtpClient).
    final client = TolerantSmtpClient(
      account.email.split('@').last,
      isLogEnabled: false,
      onBadCertificate: (c) => _acceptCert(c, smtpServer, account.smtpPort ?? 465),
    );

    // Для сервисов OAuth и при незаданном порте — 465 (неявный TLS): он
    // работает у всех четырёх провайдеров и не зависит от STARTTLS.
    final smtpPort = account.smtpPort ?? (account.isOAuth ? 465 : AppConstants.defaultSmtpPort);
    // Порт 465 = неявный SSL; 587/25 = STARTTLS.
    var useSSL = smtpPort == 465 ||
        (account.smtpEncryption == EncryptionType.ssl && smtpPort != 587);

    var connectedPort = smtpPort;
    try {
      await client.connectToServer(smtpServer, smtpPort, isSecure: useSSL)
          .timeout(const Duration(seconds: 15));
      await client.ehlo().timeout(const Duration(seconds: 10));
      if (!useSSL && account.smtpEncryption != EncryptionType.none) {
        // enough_mail 3 после STARTTLS сам повторяет EHLO (новые возможности
        // сервера — уже по защищённому соединению).
        await client.startTls().timeout(const Duration(seconds: 20));
      }
    } catch (e) {
      // Fallback: если 465 (SSL) не подключился — пробуем 587 STARTTLS
      AppLogger.warning('SMTP $smtpServer:$smtpPort (SSL=$useSSL) не удался: $e — пробуем 587 STARTTLS');
      if (smtpPort == 465) {
        try { await client.disconnect(); } catch (_) {}
        useSSL = false;
        connectedPort = 587;
        await client.connectToServer(smtpServer, 587, isSecure: false)
            .timeout(const Duration(seconds: 15));
        await client.ehlo().timeout(const Duration(seconds: 10));
        await client.startTls().timeout(const Duration(seconds: 20));
      } else {
        // Соединение закрыть сразу: иначе сервер держит его до своего
        // тайм-аута (Mercury — 30 с после «554 Invalid HELO format»).
        try { await client.disconnect(); } catch (_) {}
        rethrow;
      }
    }

    if (account.mailUsesOAuth) {
      try { await _ensureToken?.call(account, false); } catch (_) {}
      final token = await _secureStorage.getAccessToken(account.id);
      if (token == null) {
        try { await client.disconnect(); } catch (_) {}
        throw Exception('SMTP: нет OAuth-токена — войдите в аккаунт заново');
      }
      try {
        await client.authenticate(account.email, token, AuthMechanism.xoauth2)
            .timeout(const Duration(seconds: 15));
      } catch (e) {
        try { await client.disconnect(); } catch (_) {}
        if (tokenRetried || !isAuthRejection(e)) rethrow;
        // Токен отозван раньше срока — принудительно обновляем один раз.
        AppLogger.warning('SMTP XOAUTH2 отклонён — обновляю токен: $e');
        await _ensureToken?.call(account, true);
        final fresh = await _secureStorage.getAccessToken(account.id);
        if (fresh == null || fresh == token) rethrow;
        return _openSmtp(account, tokenRetried: true);
      }
    } else {
      final password = await _secureStorage.getAccountPassword(account.id);
      if (password == null) {
        try { await client.disconnect(); } catch (_) {}
        throw Exception('SMTP: пароль не найден');
      }
      // Логин SMTP (2.6.0): логин ящика, если он задан (рабочая почта:
      // «ivanov», «CORP\\ivanov»), затем адрес. Пароль тот же и верный,
      // поэтому вторая попытка не приближает блокировку учётной записи:
      // сервер просто не узнаёт имя в другой форме. Удачный — запоминаем.
      final users = <String>{
        ?_smtpUserOk[account.id],
        if (account.username.trim().isNotEmpty) account.username.trim(),
        account.email,
      }.toList();
      for (var i = 0; i < users.length; i++) {
        try {
          await _smtpAuth(client, users[i], password);
          _smtpUserOk[account.id] = users[i];
          break;
        } catch (e) {
          if (i == users.length - 1) rethrow;
          AppLogger.info('SMTP: вход под логином ящика не принят — пробую адрес');
        }
      }
    }

    AppLogger.info('SMTP connected: ${account.email} ($smtpServer:$connectedPort, SSL=$useSSL)');
    return client;
  }

  /// Отправка работает: сервер отвечает и принимает вход (экран «Службы
  /// ящика»). Писем не шлёт; не вышло — исключение.
  Future<void> checkSmtp(AccountModel account) async {
    final client = await _openSmtp(account);
    try {
      await client.quit().timeout(const Duration(seconds: 5));
    } catch (_) {
      try { await client.disconnect(); } catch (_) {}
    }
  }

  /// Логин SMTP, под которым вход удался (ящик → логин), — до перезапуска.
  static final Map<String, String> _smtpUserOk = {};

  /// AUTH PLAIN, а если сервер его не принял и умеет AUTH LOGIN — LOGIN.
  Future<void> _smtpAuth(TolerantSmtpClient client, String user, String password) async {
    try {
      await client.authenticate(user, password, AuthMechanism.plain).timeout(const Duration(seconds: 15));
    } catch (e) {
      // Часть серверов принимает только AUTH LOGIN.
      if (!client.serverInfo.supportsAuth(AuthMechanism.login)) rethrow;
      AppLogger.info('SMTP: AUTH PLAIN не принят ($e) — пробую AUTH LOGIN');
      await client.authenticate(user, password, AuthMechanism.login).timeout(const Duration(seconds: 15));
    }
  }

  /// Текст последней ошибки входа (для сообщения на экране входа).
  String? lastConnectError;

  /// Тест подключения
  /// [freshToken] — проверка сразу после входа OAuth (2.7.23): токен только
  /// что выдан, и если IMAP его не принял, обновление не поможет. Раньше
  /// после отказа токен обновлялся принудительно, Яндекс без секрета клиента
  /// обновление не принимал, и вместо настоящей причины (обычно — в
  /// настройках Яндекс Почты не разрешён доступ почтовым программам)
  /// показывалось «Вход отозван … invalid_client: Wrong client secret»
  /// (отзыв пользователя на форуме: «нет не заходит»).
  Future<bool> testConnection(AccountModel account, {bool freshToken = false}) async {
    lastConnectError = null;
    try {
      final ImapClient client;
      if (freshToken) {
        _dropClient(account.id);
        client = await _connectAndLogin(account, tokenRetried: true);
        _imapClients[account.id] = client;
        _lastUsed[account.id] = DateTime.now();
      } else {
        client = await _getImapClient(account);
      }
      final mailboxes = await client.listMailboxes(recursive: true);
      AppLogger.info('IMAP test: ${mailboxes.length} mailboxes');
      return mailboxes.isNotEmpty;
    } catch (e) {
      AppLogger.error('IMAP test failed', e);
      lastConnectError = '$e';
      _dropClient(account.id);
      return false;
    }
  }

  // ════════════════════════ FOLDERS ════════════════════════

  Future<List<FolderModel>> getFolders(AccountModel account) async {
    // Последовательно на аккаунт: SELECT+операция не должны перемешаться
    // с параллельным запросом к другой папке (см. _withAccountLock).
    // Список папок — лёгкая команда: 45 секунд и один повтор на новом
    // соединении вместо общих пяти минут ожидания (2.3.2).
    return _withClient(account, limit: const Duration(seconds: 45), retryHung: true, (client) async {
    try {
      final mailboxes = await client.listMailboxes(recursive: true);
      final trash = mailboxes.where((mb) => mb.isTrash).firstOrNull;
      if (trash != null) _trashPath[account.id] = trash.encodedPath;

      // Рекурсивный список: у Gmail «Отправленные», «Корзина» и др. лежат
      // внутри [Gmail]/. Сам [Gmail] — контейнер с \Noselect: открыть его
      // нельзя («Unknown Mailbox»), в список папок не берём.
      final selectable = {
        for (final mb in mailboxes)
          if (!mb.flags.contains(MailboxFlag.noSelect)) mb.encodedPath,
      };
      return mailboxes
          .where((mb) => !mb.flags.contains(MailboxFlag.noSelect))
          .map((mb) {
        final name = mb.name;
        // Родитель — папка уровнем выше, если её можно открыть (контейнер
        // Gmail «[Gmail]» с \Noselect — не родитель: папки в нём — корневые).
        // Раньше дерева у IMAP не было: подпапки шли плоским списком.
        final sep = mb.pathSeparator;
        final cut = mb.encodedPath.lastIndexOf(sep);
        final parentPath = cut > 0 ? mb.encodedPath.substring(0, cut) : null;
        final type = _mapMailboxType(mb);

        // Виртуальные папки Gmail («Вся почта» \All, «Помеченные» \Flagged)
        // повторяют письма из других папок — не синхронизируем, иначе в
        // «Вся почта» приложения каждое письмо будет дважды.
        final virtual = mb.flags.contains(MailboxFlag.all) ||
            mb.flags.contains(MailboxFlag.flagged);
        return FolderModel(
          id: mb.encodedPath,
          accountId: account.id,
          parentId: parentPath != null && selectable.contains(parentPath) ? parentPath : null,
          displayName: name,
          type: type,
          serverPath: mb.encodedPath,
          isSynced: !virtual,
          showInUnified: !virtual && FolderModel.unifiedByDefault(type),
          sortOrder: _folderOrder(type),
        );
      }).toList();
    } catch (e) {
      AppLogger.error('IMAP getFolders error', e);
      rethrow;
    }
  });
  }

  // ════════════════════════ ПАПКИ НА СЕРВЕРЕ ════════════════════════
  // Раньше у IMAP-ящиков создание папки всегда «не удавалось»: движок
  // поддерживал только Exchange. Пути — как в getFolders (encodedPath);
  // в CREATE и RENAME enough_mail кодирует последний сегмент сам, поэтому
  // новое имя передаётся раскодированным, а путь родителя — как у сервера.

  /// Создать папку в корне или внутри [parentPath]. Возвращает её путь.
  Future<String?> createFolder(AccountModel account, String name, {String? parentPath}) =>
      _withClient(account, (client) async {
        final sep = client.serverInfo.pathSeparator ?? '/';
        final path = (parentPath == null || parentPath.isEmpty) ? name : '$parentPath$sep$name';
        final box = await client.createMailbox(path);
        AppLogger.info('IMAP: папка создана ${box.encodedPath}');
        return box.encodedPath;
      }, canRetry: () => false);

  /// Переименовать и/или переместить папку: [newName] — новое имя (null —
  /// прежнее), [newParentPath] — новый родитель ('' — корень, null — прежний).
  Future<bool> renameFolder(AccountModel account,
          {required String path, String? newName, String? newParentPath}) =>
      _withClient(account, (client) async {
        final sep = client.serverInfo.pathSeparator ?? '/';
        final boxes = await client.listMailboxes(recursive: true);
        final box = boxes.where((b) => b.encodedPath == path).firstOrNull;
        if (box == null) return false;
        final i = path.lastIndexOf(sep);
        final parent = newParentPath ?? (i < 0 ? '' : path.substring(0, i));
        final last = newName ?? decodeMutf7(i < 0 ? path : path.substring(i + sep.length));
        final target = parent.isEmpty ? last : '$parent$sep$last';
        await _leaveSelected(client);
        await client.renameMailbox(box, target);
        AppLogger.info('IMAP: папка $path → $target');
        return true;
      }, canRetry: () => false);

  /// Удалить папку на сервере.
  Future<bool> deleteFolder(AccountModel account, {required String path}) =>
      _withClient(account, (client) async {
        final boxes = await client.listMailboxes(recursive: true);
        final box = boxes.where((b) => b.encodedPath == path).firstOrNull;
        if (box == null) return false;
        await _leaveSelected(client);
        await client.deleteMailbox(box);
        return true;
      }, canRetry: () => false);

  /// Выйти из открытой (SELECT) папки перед её удалением или
  /// переименованием. Dovecot, удаляя открытую в этом соединении папку,
  /// разрывает соединение («Selected mailbox was deleted, have to
  /// disconnect»), и следующие операции ящика ждали тайм-аута (проверка на
  /// настоящем сервере, 01.11.2026). Переход во «Входящие», а не UNSELECT:
  /// в enough_mail 2.1.7 ответ на UNSELECT падает при разборе (тип
  /// Response<void>), и команда не завершается; CLOSE удалил бы письма,
  /// помеченные к удалению.
  Future<void> _leaveSelected(ImapClient client) async {
    try {
      await client.selectInbox();
    } catch (_) {
      // Не вышло — удаление всё равно попробуем: хуже, чем было, не станет.
    }
  }

  FolderType _mapMailboxType(Mailbox mb) {
    if (mb.isInbox) return FolderType.inbox;
    if (mb.isSent) return FolderType.sent;
    if (mb.isDrafts) return FolderType.drafts;
    if (mb.isTrash) return FolderType.trash;
    if (mb.isJunk) return FolderType.junk;
    if (mb.isArchive) return FolderType.archive;
    // Без SPECIAL-USE «Архив» и «Спам» узнаются по названию на разных языках
    // при сохранении списка папок (SpecialFolders, 1.7.2+106). Раньше архивом
    // считалась любая папка со словом «archive» или «архив» в имени — и
    // «Архив 2019» внутри проекта тоже, а «В архив» выбирала из них первую.
    // «Исходящие» — так же (2.6.8): раньше ею была любая папка со словом
    // «outbox» или «исходящие» в имени и на любом уровне, и только на двух
    // языках.
    return FolderType.custom;
  }

  int _folderOrder(FolderType type) {
    switch (type) {
      case FolderType.inbox: return 0;
      case FolderType.drafts: return 1;
      case FolderType.sent: return 2;
      case FolderType.outbox: return 3;
      case FolderType.archive: return 4;
      case FolderType.junk: return 5;
      case FolderType.trash: return 6;
      case FolderType.custom: return 10;
    }
  }

  // ════════════════════════ EMAILS ════════════════════════

  Future<List<EmailModel>> getEmails(
    AccountModel account, {
    required String folderId,
    int pageSize = 50,
    int page = 1,
  }) async {
    // Последовательно на аккаунт: SELECT и операция не должны перемешаться с
    // параллельным запросом к другой папке — IMAP-сессия одна на соединение,
    // и чужой SELECT переключит текущую папку посреди работы.
    return _withClient(account, (client) async {
    try {
      final mailbox = await client.selectWirePath(folderId);

      final total = mailbox.messagesExists;
      if (total <= 0) {
        AppLogger.info('IMAP: папка $folderId пуста (total=0)');
        return [];
      }
      final start = total - (page * pageSize) + 1;
      final end = total - ((page - 1) * pageSize);

      if (end < 1) return [];

      final sequence = MessageSequence.fromRange(start.clamp(1, total), end.clamp(1, total));

      FetchImapResult messages;
      try {
        // UID обязателен: id письма строится из него, а действия (прочитано,
        // перенос, удаление) выполняются UID-командами. Без UID в запросе
        // поле оставалось пустым, вместо него брался порядковый номер, и
        // действие применялось к ДРУГОМУ письму.
        messages = await _fetchSafe(client, sequence, _listSpec);
      } catch (e) {
        // Некоторые серверы (Яндекс/Mail.ru) капризны к составному FETCH —
        // пробуем упрощённый запрос, чтобы письма всё же загрузились.
        AppLogger.warning('IMAP: расширенный FETCH не прошёл, упрощаю: $e');
        messages = await client.fetchMessages(sequence, '(UID FLAGS INTERNALDATE ENVELOPE RFC822.SIZE)');
      }

      final result = messages.messages
          .map((msg) => _parseMessage(msg, account.id, folderId))
          .whereType<EmailModel>()
          .toList()
        ..sort((a, b) => b.receivedAt.compareTo(a.receivedAt));
      AppLogger.info('IMAP: загружено ${result.length} писем из $folderId');
      return result;
    } catch (e) {
      AppLogger.error('IMAP getEmails error ($folderId)', e);
      rethrow;
    }
    });
  }

  static const _listSpec =
      '(UID FLAGS INTERNALDATE ENVELOPE BODYSTRUCTURE RFC822.SIZE BODY.PEEK[HEADER.FIELDS (SUBJECT REFERENCES IN-REPLY-TO AUTHENTICATION-RESULTS LIST-UNSUBSCRIBE LIST-UNSUBSCRIBE-POST LIST-ID SENSITIVITY X-OGNELISS-CLASSIFICATION X-OGNELISS-HANDLING '
      // Отметки спама от сервера (01.12.2026) — server_spam.dart, serverSpamHeaders.
      'X-SPAM-FLAG X-SPAM-STATUS X-SPAM X-YANDEX-SPAM X-FOREFRONT-ANTISPAM-REPORT)])';

  /// Заголовки писем по последовательности (UID или порядковые номера) с
  /// упрощённым запросом для капризных серверов (Яндекс/Mail.ru).
  Future<List<EmailModel>> _fetchList(
      ImapClient client, MessageSequence seq, AccountModel account, String folderId) async {
    FetchImapResult r;
    try {
      r = await _fetchSafe(client, seq, _listSpec);
    } catch (e) {
      AppLogger.warning('IMAP: расширенный FETCH не прошёл, упрощаю: $e');
      const simple = '(UID FLAGS INTERNALDATE ENVELOPE RFC822.SIZE)';
      r = seq.isUidSequence
          ? await client.uidFetchMessages(seq, simple)
          : await client.fetchMessages(seq, simple);
    }
    return r.messages
        .map((m) => _parseMessage(m, account.id, folderId))
        .whereType<EmailModel>()
        .toList();
  }

  /// Сколько писем за проход догружать по одному (сверка и [fetchByUids]).
  static const maxRecover = 50;

  /// FETCH с BODYSTRUCTURE, устойчивый к ответу, который enough_mail не
  /// разобрал (2.6.0; журнал S24 16.11.2026: RangeError в разборе структуры
  /// одного письма — папка «висела» 5 мин на каждой проверке). Клиент
  /// [TolerantImapClient] ловит сбой и называет такие письма; их частичный
  /// разбор отбрасывается, и они загружаются ещё раз запросом [fallback]
  /// (по умолчанию — тот же без BODYSTRUCTURE): тема, отправитель и флаги
  /// есть, нет только списка вложений из структуры.
  @visibleForTesting
  static Future<FetchImapResult> fetchSafe(ImapClient client, MessageSequence seq, String spec, {String? fallback}) =>
      _fetchSafe(client, seq, spec, fallback: fallback);

  static Future<FetchImapResult> _fetchSafe(ImapClient client, MessageSequence seq, String spec,
      {String? fallback}) async {
    final tolerant = client is TolerantImapClient ? client : null;
    tolerant?.takeParseFailures();
    final r = seq.isUidSequence ? await client.uidFetchMessages(seq, spec) : await client.fetchMessages(seq, spec);
    final failed = tolerant?.takeParseFailures() ?? const [];
    final bad = {for (final f in failed) if (f.sequenceId != null) f.sequenceId!};
    if (bad.isEmpty) return r;
    final kept = [for (final m in r.messages) if (!bad.contains(m.sequenceId)) m];
    final again = fallback ?? withoutStructure(spec);
    final uids = [for (final f in failed) if (f.sequenceId != null && f.uid != null) f.uid!];
    AppLogger.info('IMAP: структура ${bad.length} писем не разобралась — загружаю их без неё');
    if (again != spec) {
      try {
        // По UID, если он есть у всех таких писем, иначе — по номерам в
        // выбранной папке (папка между запросами не менялась).
        final r2 = uids.length == bad.length
            ? await client.uidFetchMessages(MessageSequence.fromIds(uids, isUid: true), again)
            : await client.fetchMessages(MessageSequence.fromIds(bad.toList()), again);
        tolerant?.takeParseFailures();
        kept.addAll(r2.messages);
      } catch (e) {
        AppLogger.info('IMAP: повторная загрузка писем без структуры не удалась — $e');
      }
    }
    return FetchImapResult(kept, r.vanishedMessagesUidSequence, modifiedSequence: r.modifiedSequence);
  }

  /// Тот же запрос FETCH без BODYSTRUCTURE.
  @visibleForTesting
  static String withoutStructure(String spec) =>
      spec.replaceAll(RegExp(r'\s*\bBODYSTRUCTURE\b', caseSensitive: false), '').replaceAll('( ', '(');

  /// Новые письма папки (UID больше [after]) — со сверкой (2.3.2): все ли
  /// письма, которые назвал сервер, есть в разобранном ответе. Список новых
  /// UID — [expected] (полный способ берёт его из запроса флагов) или ответ
  /// UID SEARCH. Письмо из списка, которого в ответе нет (сервер пропустил
  /// его в общем ответе или ответ не разобрался), запрашивается отдельно.
  /// Раньше такое письмо терялось: известный UID уходил дальше, и к нему
  /// приложение уже не возвращалось.
  Future<List<EmailModel>> _fetchNew(
      ImapClient client, AccountModel account, String folderId, int after,
      {Set<int>? expected}) async {
    final list = (await _fetchList(
            client, MessageSequence.fromRangeToLast(after + 1, isUidSequence: true), account, folderId))
        .where((e) => _uidOf(e.id) > after)
        .toList();
    final want = expected ?? await _uidsAbove(client, folderId, after);
    if (want == null) return list;
    final got = {for (final e in list) _uidOf(e.id)};
    final lost = want.difference(got).toList()..sort();
    if (lost.isEmpty) return list;
    AppLogger.warning('IMAP $folderId: сервер назвал новых писем ${want.length}, в ответе ${got.length} — '
        'догружаю по одному: UID ${briefUids(lost)}');
    final more = await _fetchEach(client, account, folderId, lost);
    return [...list, ...more];
  }

  /// UID писем больше [after] по словам сервера (UID SEARCH «after+1:*»;
  /// «n:*» всегда называет хотя бы последнее письмо — меньшие отбрасываем).
  /// null — сервер не выполнил поиск (ошибка не связи).
  Future<Set<int>?> _uidsAbove(ImapClient client, String folderId, int after) async {
    try {
      final found = await client.uidSearchMessages(
          searchCriteria: 'UID ${after + 1}:*',
          returnOptions: client.serverInfo.supports('ESEARCH') ? [ReturnOption.all()] : null);
      final seq = found.matchingSequence;
      return {
        if (seq != null && !seq.isNil && seq.isNotEmpty)
          for (final u in seq.toList())
            if (u > after) u,
      };
    } catch (e) {
      if (_isConnectionError(e)) rethrow;
      AppLogger.debug('IMAP $folderId: сверка новых писем (UID SEARCH) — $e');
      return null;
    }
  }

  /// Письма по одному UID на запрос: одно «трудное» письмо не мешает
  /// остальным. Не получилось с полным набором полей — упрощённый запрос.
  Future<List<EmailModel>> _fetchEach(
      ImapClient client, AccountModel account, String folderId, Iterable<int> uids) async {
    final out = <EmailModel>[];
    for (final uid in uids.take(maxRecover)) {
      final one = MessageSequence.fromId(uid, isUid: true);
      try {
        var got = (await _fetchList(client, one, account, folderId)).where((e) => _uidOf(e.id) == uid).toList();
        if (got.isEmpty) {
          final r = await client.uidFetchMessages(one, '(UID FLAGS INTERNALDATE ENVELOPE RFC822.SIZE)');
          got = r.messages
              .map((m) => _parseMessage(m, account.id, folderId))
              .whereType<EmailModel>()
              .where((e) => _uidOf(e.id) == uid)
              .toList();
        }
        if (got.isEmpty) {
          AppLogger.warning('IMAP $folderId: письмо UID $uid сервер назвал, но не отдал');
        } else {
          out.add(got.first);
        }
      } catch (e) {
        if (_isConnectionError(e)) rethrow;
        AppLogger.warning('IMAP $folderId: письмо UID $uid не загрузилось — $e');
      }
    }
    return out;
  }

  /// Письма папки по списку UID (2.3.2): догрузка писем, которые есть на
  /// сервере, а на устройстве их нет (см. SyncService: сверка окна папки).
  Future<List<EmailModel>> fetchByUids(AccountModel account, {required String folderId, required List<int> uids}) {
    if (uids.isEmpty) return Future.value(const <EmailModel>[]);
    return _withClient(account, (client) async {
      await client.selectWirePath(folderId);
      return _fetchEach(client, account, folderId, uids);
    });
  }

  /// Письма папки по списку UID — пачками по 100 одним запросом на пачку
  /// (22.12.2026, сверка истории папки: сотни писем, по одному — долго).
  /// Письма, которые сервер не отдал, в ответе просто отсутствуют.
  Future<List<EmailModel>> fetchUidBatch(AccountModel account,
      {required String folderId, required List<int> uids}) {
    if (uids.isEmpty) return Future.value(const <EmailModel>[]);
    return _withClient(account, (client) async {
      await client.selectWirePath(folderId);
      final want = uids.toSet();
      final out = <EmailModel>[];
      for (var i = 0; i < uids.length; i += 100) {
        final part = uids.sublist(i, i + 100 > uids.length ? uids.length : i + 100);
        final got = await _fetchList(client, uidRanges(part), account, folderId);
        out.addAll(got.where((e) => want.contains(_uidOf(e.id))));
      }
      return out;
    });
  }

  /// UID одним набором диапазонов: «51:90,120,130:135», а не каждый номер.
  @visibleForTesting
  static MessageSequence uidRanges(Iterable<int> uids) {
    final sorted = uids.toSet().toList()..sort();
    final seq = MessageSequence(isUidSequence: true);
    var i = 0;
    while (i < sorted.length) {
      var j = i;
      while (j + 1 < sorted.length && sorted[j + 1] == sorted[j] + 1) {
        j++;
      }
      if (j == i) {
        seq.add(sorted[i]);
      } else {
        seq.addRange(sorted[i], sorted[j]);
      }
      i = j + 1;
    }
    return seq;
  }

  /// «6901, 6905, 6910 и ещё 12» — номера писем для журнала.
  static String briefUids(List<int> uids) =>
      uids.length <= 5 ? uids.join(', ') : '${uids.take(5).join(', ')} и ещё ${uids.length - 5}';

  /// Инкрементальная синхронизация папки по UID (ENGINE_AUDIT P1-11).
  ///
  /// Раньше каждый проход брал 50 последних писем по порядковым номерам: всё
  /// старше пропадало из приложения, флаги и удаления за окном не были видны,
  /// а смена UIDVALIDITY (пересоздание папки) не замечалась.
  ///
  /// Теперь: первый проход — [initial] последних писем; дальше — только
  /// новые (UID больше известного), флаги и наличие писем во всём уже
  /// загруженном диапазоне (один лёгкий FETCH FLAGS) и догрузка истории
  /// порциями по [backfill], пока в папке меньше [keep] писем.
  ///
  /// Сервер с CONDSTORE/QRESYNC (RFC 7162), история загружена — быстрый
  /// способ ([_syncFolderFast]): вместо флагов всего окна — только
  /// изменённые с прошлого HIGHESTMODSEQ (1.9.x, просьба владельца
  /// 31.10.2026). Не получилось — этот же полный способ.
  Future<ImapFolderDelta> syncFolderDelta(
    AccountModel account, {
    required String folderId,
    ImapFolderState? known,
    int initial = 200,
    int backfill = 100,
    int keep = 10000,
    /// Полный способ и при загруженной истории: нужны номера всех писем окна
    /// (сверка истории папки, [SyncService] — «дыра» после 2.7.22).
    bool full = false,
  }) {
    return _withClient(account, (client) async {
      if (!full && known != null && _canSyncFast(client, account, folderId, known, backfill)) {
        try {
          final fast = await _syncFolderFast(client, account, folderId, known);
          if (fast != null) return fast;
        } catch (e) {
          // Обрыв — повтор на новом соединении (_withClient); отказ или
          // непонятный ответ сервера — полный способ, без потери писем.
          if (_isConnectionError(e)) rethrow;
          _fastSyncFailed(account, folderId, e);
        }
      }
      // SELECT с CONDSTORE: сервер сообщит HIGHESTMODSEQ, и следующий проход
      // пойдёт быстрым способом. Без CONDSTORE — как раньше.
      final condStore = _condStore(client) && !_fastOff.contains('${account.id}|$folderId');
      Mailbox box;
      try {
        box = await client.selectWirePath(folderId, enableCondStore: condStore);
      } catch (e) {
        if (!condStore || _isConnectionError(e)) rethrow;
        _fastSyncFailed(account, folderId, e);
        box = await client.selectWirePath(folderId);
      }
      final total = box.messagesExists;
      final validity = box.uidValidity ?? 0;
      final reset = known == null || known.uidValidity != validity || known.maxUid <= 0;
      final modSeq = condStore ? box.highestModSequence : null;
      final checkedAt = DateTime.now().millisecondsSinceEpoch ~/ 1000;
      ImapFolderState stateOf(int minUid, int maxUid) => ImapFolderState(
            uidValidity: validity,
            minUid: minUid,
            maxUid: maxUid,
            highestModSeq: modSeq,
            exists: total,
            uidNext: box.uidNext,
            fullAt: checkedAt,
          );
      if (total <= 0) {
        return ImapFolderDelta(
          added: const [], flags: const {}, present: const {},
          state: stateOf(0, 0),
          reset: reset, empty: true, complete: true,
        );
      }

      if (reset) {
        final start = (total - initial + 1).clamp(1, total);
        final list = await _fetchList(client, MessageSequence.fromRange(start, total), account, folderId);
        final uids = list.map((e) => _uidOf(e.id)).where((u) => u > 0);
        final st = stateOf(
          uids.isEmpty ? 0 : uids.reduce((a, b) => a < b ? a : b),
          uids.isEmpty ? 0 : uids.reduce((a, b) => a > b ? a : b),
        );
        AppLogger.info('IMAP $folderId: первичная загрузка — ${list.length} из $total');
        return ImapFolderDelta(
            added: list, flags: const {}, present: uids.toSet(), state: st, reset: true,
            complete: start <= 1);
      }

      // 1. Флаги и наличие во всём загруженном диапазоне И ВЫШЕ него
      // («min:*») — только UID и FLAGS, один лёгкий запрос. Письма с UID
      // больше известного — новые: их список называет сам сервер.
      // До 2.3.2 новые письма запрашивались, только если UIDNEXT из ответа
      // на SELECT был больше известного UID, а флаги — в диапазоне «min:max».
      // Журналы Яндекса 10–11.11.2026: письмо лежало во «Входящих» на
      // сервере, а приложение его не видело до поиска, и копии отправленных
      // не появлялись в «Отправленных» — счётчику сервера верить нельзя.
      // «n:*» всегда возвращает хотя бы последнее письмо, даже если его UID
      // меньше n, — такие отбрасываем.
      final flags = <int, ({bool read, bool flagged, int marks})>{};
      final above = <int>{};
      final r = await client.uidFetchMessages(
          MessageSequence.fromRangeToLast(known.minUid, isUidSequence: true), '(UID FLAGS)');
      for (final m in r.messages) {
        final uid = m.uid;
        if (uid == null || uid < known.minUid) continue;
        if (uid > known.maxUid) {
          above.add(uid);
          continue;
        }
        flags[uid] = (
          read: m.flags?.contains(MessageFlags.seen) ?? false,
          flagged: m.flags?.contains(MessageFlags.flagged) ?? false,
          marks: marksOf(m.flags),
        );
      }

      // 2. Новые письма: UID больше известного — со сверкой, что разобраны
      // все названные сервером ([_fetchNew]).
      var added = <EmailModel>[];
      final next = box.uidNext;
      if (above.isNotEmpty || next == null || next > known.maxUid + 1) {
        if (above.isNotEmpty && next != null && next <= known.maxUid + 1) {
          AppLogger.info('IMAP $folderId: UIDNEXT сервера ($next) отстал — новых писем ${above.length}');
        }
        added = await _fetchNew(client, account, folderId, known.maxUid, expected: above);
      }

      // 3. История: порция писем старше загруженных, пока их немного.
      var minUid = known.minUid;
      var older = <EmailModel>[];
      var complete = known.minUid <= 1;
      final kept = flags.length + added.length;
      if (backfill > 0 && known.minUid > 1 && kept < keep) {
        // Порядковый номер последнего письма старше окна: все письма окна и
        // новые идут подряд в конце папки.
        final seqEnd = total - kept;
        if (seqEnd < 1) complete = true;
        if (seqEnd >= 1) {
          final seqStart = (seqEnd - backfill + 1).clamp(1, seqEnd);
          if (seqStart <= 1) complete = true;
          older = (await _fetchList(client, MessageSequence.fromRange(seqStart, seqEnd), account, folderId))
              .where((e) => _uidOf(e.id) < known.minUid)
              .toList();
          if (older.isNotEmpty) {
            added = [...added, ...older];
            minUid = older.map((e) => _uidOf(e.id)).reduce((a, b) => a < b ? a : b);
          }
        }
      }

      final maxUid = added.isEmpty
          ? known.maxUid
          : [known.maxUid, ...added.map((e) => _uidOf(e.id))].reduce((a, b) => a > b ? a : b);
      return ImapFolderDelta(
        added: added,
        backfilled: older,
        flags: flags,
        present: {...flags.keys, ...added.map((e) => _uidOf(e.id))},
        state: stateOf(minUid, maxUid),
        checkedFrom: known.minUid,
        checkedTo: known.maxUid,
        reset: false,
        complete: complete,
      );
    });
  }

  // ════════════════════ CONDSTORE / QRESYNC (RFC 7162) ════════════════════
  // 1.9.x, просьба владельца 31.10.2026. Полный способ на каждом проходе
  // запрашивает флаги ВСЕХ писем окна (до 10 000 строк FETCH): так видны
  // прочитанные на другом устройстве и удалённые письма. Сервер с CONDSTORE
  // хранит номер изменения (MODSEQ) каждого письма и отдаёт только
  // изменённые после известного номера; с QRESYNC — ещё и UID удалённых
  // (VANISHED) прямо в ответе на SELECT, одним обменом. Поддержку смотрим
  // только по CAPABILITY сервера: Gmail — CONDSTORE без QRESYNC, Dovecot и
  // Fastmail — оба, у остальных бывает по-разному.

  /// Полная сверка окна не реже раза в сутки: страховка от ошибок сервера и
  /// от изменений, пропущенных из-за локальных правок.
  static const _fullCheckEvery = Duration(hours: 24);

  /// Папки («аккаунт|папка»), где быстрый способ не удался: до перезапуска
  /// приложения — полным способом, в журнал — один раз.
  final Set<String> _fastOff = {};

  /// Аккаунты, где сервер не принял ENABLE QRESYNC (повторять не будем).
  final Set<String> _qresyncOff = {};

  static bool _condStore(ImapClient c) =>
      c.serverInfo.supports('CONDSTORE') || c.serverInfo.supportsQresync;

  bool _canSyncFast(
      ImapClient client, AccountModel account, String folderId, ImapFolderState known, int backfill) {
    final modSeq = known.highestModSeq;
    final fullAt = known.fullAt;
    // История ещё догружается — нужен полный способ: место догрузки
    // считается по числу всех писем окна.
    if (modSeq == null || fullAt == null || known.maxUid <= 0 || backfill > 0) return false;
    if (!_condStore(client) || _fastOff.contains('${account.id}|$folderId')) return false;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return now >= fullAt && now - fullAt < _fullCheckEvery.inSeconds;
  }

  void _fastSyncFailed(AccountModel account, String folderId, Object e) {
    if (_fastOff.add('${account.id}|$folderId')) {
      AppLogger.warning('IMAP ${account.email} / $folderId: быстрая синхронизация (CONDSTORE/QRESYNC) '
          'не удалась — $e; папка синхронизируется полным способом');
    }
  }

  /// Быстрый проход по папке с известным HIGHESTMODSEQ. null — нужен полный
  /// способ: сменился UIDVALIDITY (там же папка загружается заново) или
  /// сервер не ведёт MODSEQ для этой папки.
  Future<ImapFolderDelta?> _syncFolderFast(
      ImapClient client, AccountModel account, String folderId, ImapFolderState known) async {
    final qresync = client.serverInfo.isEnabled(ImapServerInfo.capabilityQresync);
    final changed = <int, ({bool read, bool flagged, int marks})>{};
    void take(MimeMessage m) {
      final uid = m.uid;
      final f = m.flags;
      if (uid == null || f == null || uid < known.minUid || uid > known.maxUid) return;
      changed[uid] = (read: f.contains(MessageFlags.seen), flagged: f.contains(MessageFlags.flagged), marks: marksOf(f));
    }

    Set<int>? vanished;
    final Mailbox box;
    if (qresync) {
      // SELECT (QRESYNC (UIDVALIDITY MODSEQ окно-UID)): изменённые флаги
      // приходят строками FETCH, удалённые — VANISHED (EARLIER). enough_mail
      // передаёт их событиями клиента (eventStream), а не в результате SELECT.
      final gone = vanished = <int>{};
      final subs = [
        client.eventStream.listen((e) {
          if (e is ImapFetchEvent) {
            take(e.message);
          } else if (e is ImapVanishedEvent) {
            final seq = e.vanishedMessages;
            if (seq != null && !seq.isNil && seq.isNotEmpty) gone.addAll(seq.toList());
          }
        }),
      ];
      try {
        box = await client.selectWirePath(folderId,
            qresync: QResyncParameters(known.uidValidity, known.highestModSeq)
              ..knownUids = MessageSequence.fromRange(known.minUid, known.maxUid, isUidSequence: true));
        // События доставляются асинхронно — даём им дойти.
        await Future<void>.delayed(Duration.zero);
      } finally {
        for (final s in subs) {
          await s.cancel();
        }
      }
    } else {
      box = await client.selectWirePath(folderId, enableCondStore: true);
    }
    final validity = box.uidValidity ?? 0;
    final modSeq = box.highestModSequence;
    if (validity != known.uidValidity || modSeq == null) return null;
    final total = box.messagesExists;
    final next = box.uidNext;
    if (total <= 0) {
      return ImapFolderDelta(
        added: const [], flags: const {}, present: const {},
        state: ImapFolderState(uidValidity: validity, minUid: 0, maxUid: 0,
            highestModSeq: modSeq, exists: 0, uidNext: next, fullAt: known.fullAt),
        reset: false, empty: true, complete: true, fast: true,
      );
    }

    // 1. Новые письма — как в полном способе; список новых UID для сверки
    // даёт UID SEARCH (только когда новые письма есть).
    var added = <EmailModel>[];
    if (next == null || next > known.maxUid + 1) {
      added = await _fetchNew(client, account, folderId, known.maxUid);
    } else if (known.exists == null || total + (vanished?.length ?? 0) > known.exists!) {
      // UIDNEXT прежний, а писем стало больше: UIDNEXT отстал (журнал
      // владельца 01.12.2026, Gmail: IDLE сообщил о письме, проход сразу
      // после — «новых 0», уведомление пришло через 20 минут со следующей
      // проверкой). Новые UID называет сам сервер — один короткий UID
      // SEARCH, как в полном способе. Только флаги или удаления — без
      // лишнего запроса.
      final above = await _uidsAbove(client, folderId, known.maxUid);
      if (above != null && above.isNotEmpty) {
        AppLogger.info('IMAP $folderId: UIDNEXT сервера ($next) отстал — новых писем ${above.length}');
        added = await _fetchNew(client, account, folderId, known.maxUid, expected: above);
      }
    }

    // 2. Флаги: с QRESYNC они уже пришли в ответе на SELECT; иначе —
    // UID FETCH окна (FLAGS) (CHANGEDSINCE). HIGHESTMODSEQ не изменился —
    // не менялось ничего, запрос не нужен.
    if (!qresync && modSeq != known.highestModSeq) {
      final r = await client.uidFetchMessages(
          MessageSequence.fromRange(known.minUid, known.maxUid, isUidSequence: true), '(UID FLAGS)',
          changedSinceModSequence: known.highestModSeq);
      r.messages.forEach(take);
    }

    // 3. Удаления без QRESYNC. Число писем и UIDNEXT те же, что в прошлом
    // SELECT, — писем не добавлялось и не удалялось (удаление уменьшило бы
    // число, а новое письмо — сдвинуло UIDNEXT). Иначе — UID SEARCH окна:
    // только номера писем, а не строки с флагами.
    // Пришли только новые письма (2.6.8, журнал владельца 21.11.2026: сверка
    // номеров всего окна шла при каждом новом письме — тысячи номеров у
    // Gmail, разбор в главном потоке и подтормаживание ленты): писем стало
    // ровно «было + новые» — значит, ничего не удалено (_fetchNew забирает
    // все новые письма и сверяет их сам).
    final onlyAdded = known.exists != null && known.exists! + added.length == total;
    Set<int>? present;
    if (!qresync && !onlyAdded && !(known.exists == total && known.uidNext != null && known.uidNext == next)) {
      final r = await client.uidSearchMessages(
          searchCriteria: 'UID ${known.minUid}:${known.maxUid}',
          returnOptions: client.serverInfo.supports('ESEARCH') ? [ReturnOption.all()] : null);
      final seq = r.matchingSequence;
      present = {if (seq != null && !seq.isNil && seq.isNotEmpty) ...seq.toList()};
    }

    final addedUids = added.map((e) => _uidOf(e.id)).toList();
    final maxUid = addedUids.isEmpty ? known.maxUid : [known.maxUid, ...addedUids].reduce((a, b) => a > b ? a : b);
    AppLogger.debug('IMAP $folderId: ${qresync ? 'QRESYNC' : 'CONDSTORE'} — новых ${added.length}, '
        'флаги ${changed.length}'
        '${vanished != null ? ', удалено ${vanished.length}' : present != null ? ', сверены номера писем' : ''}');
    return ImapFolderDelta(
      added: added,
      flags: changed,
      present: present == null ? const <int>{} : {...present, ...addedUids},
      vanished: vanished,
      state: ImapFolderState(
        uidValidity: validity,
        minUid: known.minUid,
        maxUid: maxUid,
        highestModSeq: modSeq,
        exists: total,
        uidNext: next,
        fullAt: known.fullAt,
      ),
      checkedFrom: present == null ? null : known.minUid,
      checkedTo: present == null ? null : known.maxUid,
      reset: false,
      complete: known.minUid <= 1,
      fast: true,
    );
  }

  /// Вернуть вложениям параметры типа, которые MediaType отбрасывает:
  /// ответ на приглашение должен идти как «text/calendar; method=REPLY» —
  /// по этому параметру Outlook и Exchange узнают ответ участника.
  static void _applyPartParams(MimeMessage message,
      List<({String name, String? contentType, Uint8List bytes})> files) {
    for (final a in files) {
      final ct = a.contentType;
      if (ct == null || !ct.contains(';')) continue;
      try {
        // Через dynamic: эти методы enough_mail нигде больше не используются, и
        // при их отсутствии письмо уйдёт как раньше (без параметра), а не
        // сломает сборку.
        final dynamic msg = message;
        for (final dynamic part in msg.allPartsFlat as Iterable) {
          final dynamic disp = part.getHeaderContentDisposition();
          final dynamic type = part.getHeaderContentType();
          final fn = (disp?.filename as String?) ?? ((type?.parameters as Map?)?['name'] as String?);
          if (fn != a.name) continue;
          part.setHeader('Content-Type', '$ct; name="${a.name}"');
        }
      } catch (e) {
        AppLogger.debug('Параметры вложения (${AppLogger.file(a.name)}) не заданы: $e');
      }
    }
  }

  static int _uidOf(String id) => int.tryParse(id.substring(id.lastIndexOf(':') + 1)) ?? -1;

  /// Серверный поиск: находит письма вне загруженного окна (старше
  /// нескольких сотен последних). Раньше у IMAP-ящиков (Gmail, Яндекс,
  /// Mail.ru…) искалось только среди писем на телефоне.
  ///
  /// Gmail — по всей почте («Вся почта», X-GM-RAW: тот же синтаксис, что в
  /// веб-интерфейсе, включая текст письма). Остальные — до 12 папок
  /// («Входящие», «Отправленные», «Архив» первыми; без корзины, спама и
  /// черновиков): тема, отправитель, получатели. Возвращает новые письма
  /// первыми. Нужен для писем, которых нет в телефоне (загружена только часть
  /// ящика).
  ///
  /// Кириллица и прочий не-ASCII текст — ЛИТЕРАЛОМ `{N}` с CHARSET UTF-8
  /// (RFC 3501, 6.4.4): в кавычках 8-битный текст сервер принимать не обязан —
  /// Gmail отвечал «BAD Could not parse command» (журнал 09.10.2026).
  /// enough_mail отправляет части команды, разделённые переводом строки,
  /// после приглашения сервера «+» — так и передаётся литерал.
  Future<List<EmailModel>> searchMailbox(AccountModel account, String query,
          {int limit = 50, MailSearchQuery? scoped}) async =>
      (await searchMailboxPage(account, query, limit: limit, scoped: scoped)).emails;

  /// Начатые поиски на сервере: ящик → курсор (следующие порции).
  final Map<String, _ImapSearchCursor> _searchCursors = {};

  /// Поиск на сервере порциями (22.12.2026, просьба владельца: «снять
  /// ограничения и догружать при прокрутке» — найденное раньше обрезалось
  /// до 50 самых новых писем, и старые письма не показывались никогда).
  /// [restart] — новый поиск (SEARCH в папках); иначе — следующие [limit]
  /// писем того же запроса. Порядок — по дате, новые первыми, по всем
  /// папкам вместе: из каждой папки письма берутся по UID сверху вниз, и
  /// следующим идёт самое новое из голов папок. [more] — на сервере есть ещё.
  Future<({List<EmailModel> emails, bool more})> searchMailboxPage(AccountModel account, String query,
          {int limit = 50, MailSearchQuery? scoped, bool restart = true}) =>
      _withClient(account, (client) async {
        final q = (scoped?.freeText ?? query).replaceAll(RegExp(r'["\\\r\n]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
        if (q.length < 2) return (emails: const <EmailModel>[], more: false);
        final key = [query, ...?scoped?.from, '|', ...?scoped?.to, '|', scoped?.text ?? ''].join('\u0001');
        var cur = restart ? null : _searchCursors[account.id];
        if (cur != null && cur.key != key) cur = null;
        if (cur == null) {
          cur = await _startSearch(client, account, q, key, scoped);
          _searchCursors[account.id] = cur;
        }
        final out = <EmailModel>[];
        while (out.length < limit) {
          for (final b in cur.boxes) {
            if (b.buf.isNotEmpty || b.next >= b.uids.length) continue;
            // Первая порция папки — поменьше: папок до 12, письма нужны не все.
            final n = b.next == 0 ? 25 : limit;
            final part = b.uids.sublist(b.next, b.next + n > b.uids.length ? b.uids.length : b.next + n);
            b.next += part.length;
            try {
              await client.selectMailbox(b.box);
              b.buf
                ..addAll(await _fetchList(client, uidRanges(part), account, b.box.encodedPath))
                ..sort((x, y) => y.receivedAt.compareTo(x.receivedAt));
            } catch (e) {
              if (_isConnectionError(e)) rethrow;
              AppLogger.warning('IMAP поиск в ${b.box.name}: $e');
              b.next = b.uids.length;
            }
          }
          _ImapBoxCursor? best;
          for (final b in cur.boxes) {
            if (b.buf.isEmpty) continue;
            if (best == null || b.buf.first.receivedAt.isAfter(best.buf.first.receivedAt)) best = b;
          }
          if (best == null) break;
          out.add(best.buf.removeAt(0));
        }
        final more = cur.boxes.any((b) => b.buf.isNotEmpty || b.next < b.uids.length);
        if (!more) _searchCursors.remove(account.id);
        AppLogger.info('IMAP поиск: папок ${cur.boxes.length}, порция ${out.length}${more ? ', есть ещё' : ''}');
        return (emails: out, more: more);
      });

  /// SEARCH во всех папках поиска: номера найденных писем, новые первыми.
  Future<_ImapSearchCursor> _startSearch(
      ImapClient client, AccountModel account, String q, String key, MailSearchQuery? scoped) async {
    final boxes = (await client.listMailboxes(recursive: true))
        .where((b) => !b.flags.contains(MailboxFlag.noSelect))
        .toList();
    final domain = account.email.split('@').last.toLowerCase();
    final gmail = account.type == AccountType.google || domain == 'gmail.com' || domain == 'googlemail.com';
    final allMail = gmail ? boxes.where((b) => b.flags.contains(MailboxFlag.all)).firstOrNull : null;
    bool skip(Mailbox b) => b.isTrash || b.isJunk || b.isDrafts;
    final targets = allMail != null
        ? [allMail]
        : [
            ...boxes.where((b) => b.isInbox),
            ...boxes.where((b) => b.isSent || b.isArchive),
            ...boxes.where((b) => !b.isInbox && !b.isSent && !b.isArchive && !skip(b)),
          ].take(12).toList();
    final ascii = q.codeUnits.every((c) => c < 128);
    final variants = scoped != null
        ? imapScopedVariants(scoped, gmail: allMail != null)
        : imapSearchVariants(q, gmail: allMail != null);
    if (!ascii) AppLogger.debug('IMAP поиск: запрос не латиницей — литералом, CHARSET UTF-8');
    final out = <_ImapBoxCursor>[];
    for (final box in targets) {
      try {
        await client.selectMailbox(box);
        SearchImapResult? found;
        Object? lastError;
        for (final v in [...variants]) {
          try {
            found = await client.uidSearchMessages(searchCriteria: v);
            variants
              ..clear()
              ..add(v);
            break;
          } catch (e) {
            lastError = e;
          }
        }
        if (found == null) throw lastError ?? StateError('SEARCH не выполнен');
        final seq = found.matchingSequence;
        if (seq == null || seq.isEmpty) continue;
        out.add(_ImapBoxCursor(box, seq.toList()..sort((a, b) => b.compareTo(a))));
      } catch (e) {
        if (_isConnectionError(e)) rethrow;
        AppLogger.warning('IMAP поиск в ${box.name}: $e');
      }
    }
    AppLogger.info('IMAP поиск: папок ${targets.length}, найдено ${out.fold<int>(0, (n, b) => n + b.uids.length)}');
    return _ImapSearchCursor(key, out);
  }

  /// Получить полное тело письма
  Future<EmailModel?> getEmailDetail(AccountModel account,
      {required String folderId,
      required int uid,
      EmailFetchMode fetchMode = EmailFetchMode.noAttachments}) async {
    // Последовательно на аккаунт: SELECT+операция не должны перемешаться
    // с параллельным запросом к другой папке (см. _withAccountLock).
    return _withClient(account, (client) async {
    try {
      await client.selectWirePath(folderId);

      final sequence = MessageSequence.fromId(uid, isUid: true);

      // ЧТО именно просим у сервера — зависит от режима загрузки.
      // Раньше здесь всегда стоял BODY[] — «всё сообщение целиком, включая
      // вложения». Письмо с вложением на 20 МБ незаметно качало 20 МБ, а при
      // нажатии на вложение качало его ВТОРОЙ раз. Именно это и обещает
      // предотвращать режим «без вложений» (он по умолчанию).
      //
      // ВАЖНО: этот метод вызывается, когда пользователь ОТКРЫЛ письмо — тело
      // нужно ВСЕГДА. Поэтому headersOnly здесь не означает «не грузить тело»:
      // режим экономит трафик на СПИСКЕ (там и так тянутся только заголовки), а
      // открытое письмо обязано показать текст. Иначе экран был бы пустым.
      final String fetchSpec;
      switch (fetchMode) {
        case EmailFetchMode.full:
          // BODYSTRUCTURE — и здесь: список вложений берётся из структуры
          // (msg.body). Без неё в режиме «целиком» у открытого письма не было
          // ни одного вложения (проверка на настоящем сервере, 01.11.2026).
          fetchSpec = '(UID FLAGS INTERNALDATE ENVELOPE BODYSTRUCTURE BODY.PEEK[] RFC822.SIZE)';
          break;
        // Частичные режимы прежде запрашивали BODY.PEEK[]<0.N>: сервер
        // отвечает «BODY[]<0>», а разборщик enough_mail такой ключ не
        // принимает — тело терялось. Тексты письма малы и без вложений,
        // поэтому все режимы, кроме «целиком», берут структуру и только
        // текстовые части.
        case EmailFetchMode.partial500k:
        case EmailFetchMode.partial100k:
        case EmailFetchMode.partial50k:
        case EmailFetchMode.headersOnly:
        case EmailFetchMode.noAttachments:
          fetchSpec = '(UID FLAGS INTERNALDATE ENVELOPE BODYSTRUCTURE RFC822.SIZE)';
          break;
      }

      // Структура не разобралась (_fetchSafe) — письмо целиком: без неё
      // текстовые части не найти.
      final messages = await _fetchSafe(client, sequence, fetchSpec,
          fallback: '(UID FLAGS INTERNALDATE ENVELOPE BODY.PEEK[] RFC822.SIZE)');

      if (messages.messages.isEmpty) return null;

      final msg = messages.messages.first;
      final whole = fetchMode == EmailFetchMode.full || (msg.body == null && msg.mimeData != null);

      final email = _parseMessage(msg, account.id, folderId);

      if (email == null) return null;

      String? bodyHtml;
      String? bodyPlain;

      if (!whole) {
        // Письмо без вложений: по структуре тянем только text/html и
        // text/plain — вложения остаются на сервере до явного запроса.
        final texts = await _fetchTextBodies(client, sequence, msg);
        bodyHtml = texts.html;
        bodyPlain = texts.plain;
      } else {
        // Письмо целиком (BODY[]): enough_mail сам разбирает MIME и charset.
        try { bodyHtml = msg.decodeTextHtmlPart(); } catch (_) {}
        try { bodyPlain = msg.decodeTextPlainPart(); } catch (_) {}
      }

      // 2) Fallback: через реконструкцию MIME, если напрямую пусто
      if ((bodyHtml == null || bodyHtml.isEmpty) && (bodyPlain == null || bodyPlain.isEmpty)) {
        try {
          final mime = msg.decodeContentMessage();
          if (mime != null) {
            bodyHtml ??= mime.decodeTextHtmlPart();
            bodyPlain ??= mime.decodeTextPlainPart();
          }
        } catch (_) {}
      }

      // 3) Последний fallback: plain-часть ещё раз (на случай гонок декодера)
      if ((bodyHtml == null || bodyHtml.isEmpty) && (bodyPlain == null || bodyPlain.isEmpty)) {
        try { bodyPlain = msg.decodeTextPlainPart(); } catch (_) {}
      }

      // Вложения
      final attachments = <EmailAttachment>[];
      final structure = msg.body;
      if (structure != null) {
        _collectAttachments(structure, attachments);
      } else if (whole) {
        // Структура не разобралась, письмо загружено целиком (_fetchSafe):
        // вложения — по разобранному MIME.
        attachments.addAll(attachmentsFromMime(msg));
      }

      return email.copyWith(
        bodyHtml: bodyHtml,
        bodyPlain: bodyPlain,
        attachments: attachments,
      );
    } catch (e) {
      AppLogger.error('IMAP getEmailDetail error', e);
      rethrow;
    }
  });
  }

  // ignore: unused_element
  String _extractCharset(MimeMessage mime, String contentType) {
    try {
      final ct = mime.getHeaderValue('content-type') ?? '';
      return CharsetHandler.detectCharset(ct);
    } catch (_) {
      return 'utf-8';
    }
  }

  /// Имя из конверта: битое при раскодировании («Ол�» — закодированное
  /// слово разорвано посреди буквы) не сохраняем — подставится имя из
  /// контактов (1.6.33). Слово, разрезанное шлюзом между «?» и «=» конца
  /// («Олег Рябини?  =?utf8?QD0=BD?=», 12.11.2026), восстанавливается
  /// (encoded_words.dart); не вышло — имени тоже нет.
  static String? _cleanName(String? n) => repairedDisplayName(n);

  /// Имя вложения: почтовые программы (Mail.ru, Outlook) кодируют
  /// кириллицу по RFC 2047 — «=?UTF-8?B?…?=». Прежде имя показывалось как есть.
  @visibleForTesting
  static String? decodeFileName(String? raw) => _decodeFileName(raw);

  static String? _decodeFileName(String? raw) {
    if (raw == null) return null;
    var v = raw.trim();
    if (v.length > 1 && v.startsWith('"') && v.endsWith('"')) v = v.substring(1, v.length - 1);
    // RFC 2231 («filename*=utf-8''%D0%9A…»): сервер отдаёт значение как есть,
    // а кавычки между кодировкой и текстом иногда теряются наполовину —
    // «utf-8"%D0%9A…» (снимок владельца 21.11.2026: имя вложения так и
    // показывалось).
    final ext = RegExp(r"""^([A-Za-z0-9_-]+)(?:''|'[A-Za-z-]*'|")(.*%[0-9A-Fa-f]{2}.*)$""").firstMatch(v);
    if (ext != null) {
      final decoded = _percentDecode(ext.group(2)!, ext.group(1)!);
      if (decoded != null && decoded.isNotEmpty) return decoded;
    }
    if (!v.contains('=?')) return v;
    try {
      final d = decodeEncodedWords(v);
      return d.isEmpty ? v : d;
    } catch (_) {
      return v;
    }
  }

  /// Текст «%D0%9A%D0%B0…» в кодировке [charset] (UTF-8 и однобайтовые
  /// кириллические); не вышло — null.
  static String? _percentDecode(String text, String charset) {
    final bytes = <int>[];
    for (var i = 0; i < text.length; i++) {
      final c = text.codeUnitAt(i);
      if (c == 0x25 && i + 2 < text.length) {
        final b = int.tryParse(text.substring(i + 1, i + 3), radix: 16);
        if (b != null) {
          bytes.add(b);
          i += 2;
          continue;
        }
      }
      if (c > 0x7F) return null;
      bytes.add(c);
    }
    try {
      final cs = charset.toLowerCase();
      if (cs == 'utf-8' || cs == 'utf8' || cs == 'us-ascii') return utf8.decode(bytes);
      return MailCodec.decodeAsText(Uint8List.fromList(bytes), null, cs);
    } catch (_) {
      return null;
    }
  }

  void _collectAttachments(BodyPart part, List<EmailAttachment> result) => collectAttachments(part, result);

  /// Есть ли в письме файлы, кроме встроенных в текст картинок.
  static bool hasFiles(BodyPart? root) {
    if (root == null) return false;
    final list = <EmailAttachment>[];
    collectAttachments(root, list);
    return list.any((a) => !a.isInline);
  }

  /// Вложения письма, загруженного целиком, когда структура
  /// (BODYSTRUCTURE) не разобралась: файлы и встроенные картинки с
  /// Content-ID — по разобранному MIME; номер части — тот же, что у
  /// сервера, и скачивание работает как обычно.
  @visibleForTesting
  static List<EmailAttachment> attachmentsFromMime(MimeMessage msg) {
    final out = <EmailAttachment>[];
    try {
      for (final info in msg.findContentInfo()) {
        out.add(EmailAttachment(
          id: info.fetchId,
          name: info.fileName ?? 'attachment',
          mimeType: info.mediaType?.text ?? 'application/octet-stream',
          size: info.size ?? 0,
          isInline: false,
          contentId: EmailAttachment.normalizeCid(info.cid),
        ));
      }
      for (final info in msg.findContentInfo(disposition: ContentDisposition.inline)) {
        if (info.isText || out.any((a) => a.id == info.fetchId)) continue;
        out.add(EmailAttachment(
          id: info.fetchId,
          name: info.fileName ?? 'image',
          mimeType: info.mediaType?.text ?? 'application/octet-stream',
          size: info.size ?? 0,
          isInline: info.cid != null,
          contentId: EmailAttachment.normalizeCid(info.cid),
        ));
      }
    } catch (e) {
      AppLogger.debug('IMAP: вложения по MIME не собраны — $e');
    }
    return out;
  }

  /// Вложения письма по дереву BODYSTRUCTURE.
  @visibleForTesting
  static void collectAttachments(BodyPart part, List<EmailAttachment> result) {
    final top = part.contentType?.mediaType.top;
    final leaf = part.parts == null || part.parts!.isEmpty;
    final fileName = part.contentDisposition?.filename ?? part.contentType?.parameters['name'];
    // Файл, помеченный «встроенным» (Content-Disposition: inline), без
    // ссылки из текста: фото с iPhone, пересланное из веб-почты Яндекса,
    // приходит частью image/jpeg; inline; filename=image0.jpeg без
    // Content-ID (12.11.2026: Gmail показывал вложение, приложение — нет).
    // Любая конечная часть с именем файла или не-текстовая (кроме
    // приглашения) — вложение.
    final looseFile = leaf &&
        top != MediaToptype.multipart &&
        part.cid == null &&
        (fileName != null || (top != null && top != MediaToptype.text));
    final isAttachment = part.contentDisposition?.disposition == ContentDisposition.attachment ||
        (part.contentType?.mediaType.sub == MediaSubtype.applicationOctetStream) ||
        looseFile;
    // Встроенная часть с Content-ID (картинка в подписи/теле, на которую
    // ссылается HTML как cid:) — прежде не собиралась вовсе, и картинки
    // в письмах были «битыми».
    final isInlineWithCid = !isAttachment &&
        part.cid != null &&
        top != MediaToptype.text &&
        top != MediaToptype.multipart;
    // Приглашение на встречу внутри письма (text/calendar в multipart/
    // alternative, как шлют Outlook и Яндекс) — как встроенное вложение,
    // чтобы карточка приглашения могла его прочитать и ответить.
    final isCalendar = !isAttachment &&
        (part.contentType?.mediaType.text.toLowerCase().startsWith('text/calendar') ?? false) &&
        !result.any((a) => a.mimeType.toLowerCase().contains('calendar'));
    if (isAttachment || isInlineWithCid || isCalendar) {
      result.add(EmailAttachment(
        id: part.fetchId ?? part.contentType?.parameters['name'] ?? '',
        name: _decodeFileName(part.contentDisposition?.filename ?? part.contentType?.parameters['name']) ??
            (isInlineWithCid ? 'image' : (isCalendar ? 'invite.ics' : 'attachment')),
        mimeType: part.contentType?.mediaType.text ?? 'application/octet-stream',
        size: part.size ?? 0,
        // Встроенная — только картинка с Content-ID (её показывает текст
        // письма) и приглашение; «inline» без Content-ID показать в тексте
        // нечем — это обычное вложение.
        isInline: isInlineWithCid ||
            isCalendar ||
            (part.cid != null && part.contentDisposition?.disposition == ContentDisposition.inline),
        contentId: EmailAttachment.normalizeCid(part.cid),
      ));
    }

    if (part.parts != null) {
      for (final child in part.parts!) {
        collectAttachments(child, result);
      }
    }
  }

  EmailModel? _parseMessage(MimeMessage msg, String accountId, String folderId) {
    try {
      final envelope = msg.envelope;
      final uid = msg.uid;
      if (envelope == null || uid == null) {
        // Строка ответа без заголовков или UID: чужое обновление флагов
        // посреди ответа или письмо, разобранное не полностью (2.3.2: в
        // подробный журнал; пропущенное письмо догрузит сверка — [_fetchNew]).
        AppLogger.debug('IMAP $folderId: в ответе сервера строка без '
            '${envelope == null ? 'заголовков (ENVELOPE)' : 'UID'}'
            '${uid == null ? '' : ', UID $uid'} — пропущена');
        return null; // без UID письмо нельзя адресовать
      }
      final from = envelope.from?.isNotEmpty == true
          ? EmailAddress(email: envelope.from!.first.email, displayName: _cleanName(envelope.from!.first.personalName))
          : const EmailAddress(email: '');

      final to = (envelope.to ?? []).map((a) => EmailAddress(email: a.email, displayName: _cleanName(a.personalName))).toList();
      final cc = (envelope.cc ?? []).map((a) => EmailAddress(email: a.email, displayName: _cleanName(a.personalName))).toList();
      // Скрытые получатели есть только в своих черновиках и «Отправленных»:
      // без них черновик, открытый с сервера, терял часть адресатов.
      final bcc = (envelope.bcc ?? []).map((a) => EmailAddress(email: a.email, displayName: _cleanName(a.personalName))).toList();
      final replyTo =
          (envelope.replyTo ?? []).map((a) => EmailAddress(email: a.email, displayName: _cleanName(a.personalName))).toList();

      // Библиотека уже раскодировала тему из ENVELOPE и между словами разных
      // видов (B и Q) оставила лишний пробел — точнее заголовок, как он есть.
      final rawSubject = msg.getHeader('subject')?.map((h) => h.value ?? '').where((v) => v.contains('=?')).firstOrNull;
      final exact = rawSubject == null ? null : decodeEncodedWords(rawSubject.replaceAll(RegExp(r'\r?\n(?=[ \t])'), ''));
      final subject = exact != null && exact.isNotEmpty && !hasEncodedWordLeftovers(exact)
          ? exact
          : envelope.subject != null
              ? repairEncodedWordText(CharsetHandler.decodeMimeEncodedWord(envelope.subject!))
              : '';

      final isRead = msg.flags?.contains(MessageFlags.seen) ?? false;
      final isFlagged = msg.flags?.contains(MessageFlags.flagged) ?? false;
      final isReplied = msg.flags?.contains(MessageFlags.answered) ?? false;

      // Время прихода на сервер (INTERNALDATE), а не дата из заголовка
      // письма (14.11.2026, замечание владельца: лента перемешивалась по
      // датам) — см. [arrivalDate].
      final dateReceived = arrivalDate(internal: parseInternalDate(msg.internalDate), header: envelope.date);
      final messageId = envelope.messageId;
      final inReplyTo = msg.getHeaderValue('in-reply-to');
      final references = msg.getHeaderValue('references');
      // Все заголовки Authentication-Results сервера ящика, а не только
      // верхний (2.6.1: iCloud пишет DMARC, DKIM и SPF разными заголовками).
      final authResults = ownAuthResultsHeader([
            for (final h in msg.getHeader('authentication-results') ?? const <Header>[]) h.value ?? '',
          ]) ??
          msg.getHeaderValue('received-spf');
      // Пометка Outlook и гриф в MIME (X-Ogneliss-*) — одной строкой, см. MailLabel.
      final sensitivity = MailLabel.fromHeaders(
        sensitivity: msg.getHeaderValue('sensitivity'),
        classification: msg.getHeaderValue('x-ogneliss-classification'),
        handling: msg.getHeaderValue('x-ogneliss-handling'),
      );
      // Рассылка: как отписаться (RFC 2369) и «в одно нажатие» (RFC 8058).
      final listUnsubscribe = encodeListUnsubscribe(
        unsubscribe: msg.getHeaderValue('list-unsubscribe'),
        post: msg.getHeaderValue('list-unsubscribe-post'),
        listId: msg.getHeaderValue('list-id'),
      );

      final size = msg.size;

      // Preview
      String? preview;
      try {
        // Прехедер рассылки — задуманное отправителем превью (2.2.0).
        preview = Preheader.of(msg.decodeTextHtmlPart());
      } catch (_) {}
      try {
        final text = preview == null ? msg.decodeTextPlainPart() : null;
        if (text != null) {
          // Без сущностей HTML и невидимых символов прехедера рассылок:
          // иначе первые 200 знаков бывали сплошным «&zwnj; &zwnj; …».
          preview = previewKeepingLines(text);
        }
      } catch (_) {}

      // Отчёт о доставке (1.9.x): корень — multipart/report; report-type=
      // delivery-status. Подсказка синхронизации: проверить письмо и от
      // необычного отправителя (DeliveryReportService).
      final rootType = msg.body?.contentType;
      if (DeliveryReportHints.isReportType(rootType?.mediaType.text, rootType?.parameters['report-type'])) {
        DeliveryReportHints.add(accountId, '$folderId:$uid');
      }
      // Отметка спама от сервера (01.12.2026): письмо оставлено во
      // «Входящих» с X-Spam-Flag и т. п. — перенесёт SpamGuard.
      if (ServerSpamMark.isSpam(msg.getHeaderValue)) ServerSpamHints.add(accountId, '$folderId:$uid');
      // «На контроле» и «Позже» с другого устройства (13.11.2026).
      final marks = marksOf(msg.flags);
      if (marks != 0) ImapMarkHints.add(accountId, '$folderId:$uid', marks);

      return EmailModel(
        // UID уникален только внутри папки → делаем глобально-уникальный id
        // вида "folderId:uid", иначе письма из разных папок с одинаковым UID
        // конфликтуют по первичному ключу {id, accountId}.
        id: '$folderId:$uid',
        accountId: accountId,
        folderId: folderId,
        internetMessageId: messageId,
        references: imapReferenceIds(references, inReplyTo),
        conversationId: imapConversationId(references, inReplyTo, messageId),
        from: from,
        to: to,
        cc: cc,
        bcc: bcc,
        replyTo: replyTo,
        subject: subject,
        bodyPreview: preview,
        authResults: authResults,
        listUnsubscribe: listUnsubscribe,
        receivedAt: dateReceived,
        isRead: isRead,
        isFlagged: isFlagged,
        isReplied: isReplied,
        // Скрепка в ленте — по тем же правилам, что список вложений (и
        // вложенные части, и файлы «inline» без Content-ID).
        hasAttachments: hasFiles(msg.body),
        size: size,
        sensitivity: sensitivity,
      );
    } catch (e) {
      AppLogger.warning('IMAP parse message error: $e');
      return null;
    }
  }

  /// Тексты письма по структуре BODYSTRUCTURE: первая text/html и первая
  /// text/plain часть, не являющиеся вложением.
  ///
  /// Раньше обход шёл по MimePart.parts, а после FETCH BODYSTRUCTURE это поле
  /// пустое (структура лежит в msg.body — дереве BodyPart). Поэтому всегда
  /// скачивалась только часть «1»: у multipart/alternative (почти вся почта
  /// Gmail) это text/plain без HTML, у multipart/mixed — вложенный multipart
  /// без текста, у одночастного text/html — данные без заголовков, которые
  /// никто не декодировал. Итог — «тело письма не отображается».
  ///
  /// Теперь номер части берётся из дерева BodyPart, а кодировка передачи и
  /// charset — из той же структуры: часть, скачанная отдельно, своих
  /// заголовков не содержит.
  Future<({String? html, String? plain})> _fetchTextBodies(
    ImapClient client,
    MessageSequence sequence,
    MimeMessage msg,
  ) async {
    final found = <({String id, bool html, String? encoding, String? charset})>[];
    void walk(BodyPart part) {
      final ct = part.contentType;
      final top = ct?.mediaType.top;
      final sub = ct?.mediaType.sub;
      if (top == MediaToptype.multipart) {
        for (final child in part.parts ?? const <BodyPart>[]) {
          walk(child);
        }
        return;
      }
      // Вложенное письмо (message/rfc822) — вложение, его текст не наш.
      if (sub == MediaSubtype.messageRfc822) return;
      if (part.contentDisposition?.disposition == ContentDisposition.attachment) return;
      if (sub == MediaSubtype.textHtml || sub == MediaSubtype.textPlain) {
        // У одночастного письма корень без родителя: fetchId == null, а тело —
        // часть «1» (RFC 3501, 6.4.5).
        found.add((
          id: part.fetchId ?? '1',
          html: sub == MediaSubtype.textHtml,
          encoding: part.encoding,
          charset: ct?.charset,
        ));
      }
    }

    final root = msg.body;
    if (root != null) walk(root);
    // Структура не пришла (редкие серверы) — пробуем часть «1» как текст.
    if (found.isEmpty) found.add((id: '1', html: false, encoding: null, charset: null));

    final html = found.where((t) => t.html).firstOrNull;
    final plain = found.where((t) => !t.html).firstOrNull;
    final wanted = [?html, ?plain];
    try {
      final spec = '(${wanted.map((t) => 'BODY.PEEK[${t.id}]').join(' ')})';
      final res = await client.uidFetchMessages(sequence, spec);
      if (res.messages.isEmpty) return (html: null, plain: null);
      final loaded = res.messages.first;
      String? decode(({String id, bool html, String? encoding, String? charset})? t) {
        if (t == null) return null;
        final data = loaded.getPart(t.id)?.mimeData;
        try {
          if (data is TextMimeData) return MailCodec.decodeAnyText(data.text, t.encoding, t.charset);
          if (data is BinaryMimeData) return MailCodec.decodeAsText(data.data, t.encoding, t.charset);
        } catch (e) {
          AppLogger.debug('IMAP: часть ${t.id} не декодирована — $e');
        }
        return null;
      }

      return (html: decode(html), plain: decode(plain));
    } catch (e) {
      AppLogger.warning('IMAP: не удалось загрузить текст письма — $e');
      return (html: null, plain: null);
    }
  }

  // ════════════════════════ IDLE (PUSH) ════════════════════════
  //
  // IDLE занимает соединение ПОСТОЯННО. Поэтому у него СВОЙ клиент на аккаунт:
  //  · на общем клиенте IDLE блокировал бы обычные операции (или конфликтовал
  //    с их SELECT — см. _withAccountLock);
  //  · состояние — на аккаунт, а не глобальный флаг: раньше `bool _isIdling`
  //    был один на весь сервис, поэтому IDLE работал бы лишь для ОДНОГО ящика;
  //  · при обрыве переподключаем ТОЛЬКО idle-клиент, не трогая общий пул
  //    (раньше ошибка IDLE выбрасывала из пула общий клиент, ломая чужие
  //    операции).

  final Map<String, ImapClient> _idleClients = {};

  /// Номер цикла IDLE ящика (1.6.44). Раньше признаком «слушаем» был общий
  /// набор ящиков: остановленный цикл, который в этот момент подключался,
  /// после перезапуска push видел флаг НОВОГО цикла и продолжал работать —
  /// два цикла на одном ящике делили одно соединение и роняли друг друга.
  /// Теперь цикл работает, пока номер ящика — его собственный.
  final Map<String, int> _idleGen = {};
  int _idleSeq = 0;

  /// «Толчок» циклу IDLE ящика: завершить текущее ожидание и проверить связь.
  final Map<String, StreamController<void>> _idlePokes = {};

  // Плановый перезапуск IDLE — IdleTuner.cycleFor (2.7.16): 9 минут, пока
  // сеть не показала другое (от 3 до 25). Было 20 минут: NAT мобильных
  // операторов забывает молчащее соединение и за 10 минут, после чего сервер
  // уже не может сообщить о письме, а приложение об обрыве не знает.

  /// Таймаут ответа на команды IDLE-соединения. У IDLE-клиента нет общего
  /// таймаута (IDLE по определению ждёт долго), поэтому раньше DONE/NOOP на
  /// оборванном соединении ждали ВЕЧНО: цикл стоял, push молчал до
  /// перезапуска приложения. Это и был «push через какое-то время пропадает».
  @visibleForTesting
  static Duration idleStep = const Duration(seconds: 30);

  /// Соединение, закрытое раньше, — обрыв с паузой, а не сразу новое
  /// (сервер, закрывающий IDLE сразу, не должен получать подключения
  /// очередью).
  @visibleForTesting
  static Duration idleMinLife = const Duration(seconds: 20);

  /// Разбудить IDLE ящика: прервать ожидание, выполнить DONE + NOOP (с
  /// таймаутом) и начать заново; мёртвое соединение при этом обнаружится и
  /// переподключится. Зовёт сторож push — по будильнику ОС, при смене сети,
  /// при возврате в приложение. В глубоком сне собственный таймер цикла не
  /// срабатывает, будит только будильник.
  void pokeIdle(String accountId) {
    final c = _idlePokes[accountId];
    if (c != null && !c.isClosed) c.add(null);
  }

  /// Закрыть IDLE-соединение, не дожидаясь мёртвого сокета.
  static Future<void> _closeIdleClient(ImapClient? c, {bool dead = false}) async {
    if (c == null) return;
    // Оборванное — без LOGOUT: ответа не будет, ждали бы 5 с. [dead] —
    // сервер уже не ответил в срок («чёрная дыра», 2.7.16): сокет «жив»,
    // но и LOGOUT ответа не дождётся.
    final lost = dead || !c.isConnected || (c is TolerantImapClient && c.isLost);
    if (!lost) {
      try { await c.logout().timeout(const Duration(seconds: 5)); } catch (_) {}
    }
    try { await c.disconnect(); } catch (_) {}
  }

  /// Аккаунты, где сервер не принял NOTIFY: до перезапуска — обычный IDLE.
  final Set<String> _notifyOff = {};

  /// Аккаунты, о включении NOTIFY у которых уже написано в журнал.
  final Set<String> _notifyLogged = {};

  /// Push ящика следит и за остальными папками (сервер принял NOTIFY), а не
  /// только за «Входящими» (2.0.0: от этого зависит интервал плановой
  /// проверки остальных папок, SyncService).
  bool notifyCovers(String accountId) => _notifyLogged.contains(accountId) && !_notifyOff.contains(accountId);

  /// Push для папки: поток отдаёт событие с числом писем в папке при
  /// EXISTS, [ImapPushEvent.expunged] при EXPUNGE и
  /// [ImapPushEvent.reconnected] после переподключения (письма, пришедшие
  /// за время обрыва, IDLE не сообщит — их забирает синхронизация папки).
  /// Держится сам: при обрыве переподключается с растущей паузой (15 с → 10 мин).
  /// Отказ во входе — поток завершается ошибкой [PushAuthFailure]: повторять
  /// вход с неверным паролем нельзя (раньше — каждые 15 с, бесконечно).
  ///
  /// [watch] — остальные папки, за которыми следить. Сервер умеет NOTIFY
  /// (RFC 5465; 1.9.x, просьба владельца 31.10.2026) — то же соединение
  /// сообщает и об их изменениях ([ImapPushEvent.changed] с путём папки), и
  /// об изменении флагов в [folderId]. Без NOTIFY — IDLE как раньше.
  ///
  /// Остановка — [stopIdle] (номер цикла снимается, ожидание прерывается):
  /// отмена подписки на async*-поток сама по себе срабатывает лишь на
  /// следующем yield, то есть при следующем письме.
  Stream<ImapPushEvent> startIdle(AccountModel account, String folderId,
      {Future<List<String>> Function()? watch}) async* {
    if (_idleGen.containsKey(account.id)) return; // уже слушаем этот ящик
    final gen = ++_idleSeq;
    _idleGen[account.id] = gen;
    bool alive() => _idleGen[account.id] == gen;
    final poke = StreamController<void>.broadcast();
    _idlePokes[account.id] = poke;
    AppLogger.info('IMAP IDLE: старт ${account.email} / $folderId');
    var failures = 0;
    var connectedOnce = false;
    // Соединение этого цикла (в _idleClients — только пока цикл свой).
    ImapClient? client;
    // NOTIFY этого соединения: папки, за которыми следим (null — не включён).
    List<String>? notifying;
    StreamSubscription<ImapNotifyChange>? notifySub;
    // События NOTIFY, пришедшие между командами, ждут ближайшего ожидания.
    final notifyEarly = <ImapNotifyChange>[];
    StreamController<Object?>? waiting;
    // Подбор цикла по сети (2.7.16, IdleTuner): последний обмен с сервером,
    // сеть на начале ожидания и «умерло молча?» — DONE/NOOP без ответа;
    // подтверждается, если новое соединение поднялось с первой попытки.
    var lastTraffic = DateTime.now();
    Duration? suspect;
    ({String kind, int id})? suspectNet;
    // Состояние папки (UIDVALIDITY, UIDNEXT, EXISTS, HIGHESTMODSEQ) на SELECT,
    // до которого приложение уже догнало; null — неизвестно (было событие).
    // Новое соединение видит то же — «догонять» нечего (2.7.17: журнал OPPO,
    // Яндекс через VPN, 07.12.2026 — соединение закрывали каждые 2–3 минуты,
    // и каждый раз синхронизировались «Входящие»).
    String? caughtUp;
    // Когда началось ожидание этого цикла (null — до IDLE не дошли).
    DateTime? idleSince;

    Future<void> drop({bool dead = false}) async {
      final c = client;
      client = null;
      notifying = null;
      notifyEarly.clear();
      final ns = notifySub;
      notifySub = null;
      await ns?.cancel();
      if (c != null && identical(_idleClients[account.id], c)) _idleClients.remove(account.id);
      await _closeIdleClient(c, dead: dead);
    }

    try {
      while (alive()) {
        // Соединение в этой сети не живёт и 3 минут (IdleTuner) — push
        // ящика стоит, проверка по расписанию; сторож поднимет его позже.
        final paused = IdleTuner.pausedUntil(account.id);
        if (paused != null) throw IdleUnsuitable(paused);
        idleSince = null;
        try {
          var c = client;
          var fresh = false;
          if (c == null || !c.isLoggedIn) {
            if (c != null) await drop();
            c = await _connectAndLogin(account, forIdle: true) // ОТДЕЛЬНОЕ соединение
                .timeout(const Duration(seconds: 60));
            if (!alive()) {
              // Остановили, пока подключались, — соединение не нужно.
              await _closeIdleClient(c);
              break;
            }
            client = c;
            _idleClients[account.id] = c;
            fresh = true;
            if (c is NotifyImapClient) {
              notifySub = c.notifyChanges.listen((e) {
                final w = waiting;
                if (w != null && !w.isClosed) {
                  w.add(e);
                } else {
                  notifyEarly.add(e);
                }
              });
            }
          }
          final box = await c.selectWirePath(folderId).timeout(idleStep);
          final state = box.uidValidity == null || box.uidNext == null
              ? null
              : '${box.uidValidity}/${box.uidNext}/${box.messagesExists}/${box.highestModSequence}';
          if (watch != null && c is NotifyImapClient && c.supportsNotify && !_notifyOff.contains(account.id)) {
            final want = await watch();
            final now = notifying;
            // Список папок изменился (включили ещё одну) — NOTIFY заново.
            if (now == null || !_sameFolders(now, want)) {
              notifying = await _notifySet(account, c, want);
            }
          }
          await c.idleStart().timeout(idleStep);
          markPushAlive(account.id);
          final idleAt = idleSince = DateTime.now();
          lastTraffic = idleAt;
          final net = IdleTuner.network();
          if (suspect != null) {
            if (failures <= 1 && suspectNet == net) IdleTuner.died(account.id, suspect, kind: net.kind, who: account.email);
            suspect = null;
            if (IdleTuner.pausedUntil(account.id) != null) continue; // в начале цикла — стоп
          }
          final cycleLen = IdleTuner.cycleFor(account.id);
          var byTimer = false;
          final same = state != null && state == caughtUp;
          if (fresh && connectedOnce) {
            if (same) {
              AppLogger.info('IMAP IDLE (${account.email}): переподключён — в папке без изменений');
            } else {
              AppLogger.info('IMAP IDLE (${account.email}): переподключён — догоняем пропущенное');
              yield ImapPushEvent(folderId, ImapPushEvent.reconnected);
            }
            caughtUp = state;
          } else if (!fresh && caughtUp != null && !same) {
            // Изменилось между циклами (письмо пришло между DONE и новым IDLE):
            // события не было — синхронизируем сами.
            AppLogger.info('IMAP IDLE (${account.email}): папка изменилась между циклами — синхронизирую');
            yield ImapPushEvent(folderId, ImapPushEvent.changed);
            caughtUp = state;
          }
          // Первое соединение: синхронизировано ли приложение до этого
          // состояния, неизвестно — первое переподключение догонит как раньше.
          connectedOnce = true;

          // Ждём событие сервера, плановый перезапуск или «толчок» сторожа.
          final wake = waiting = StreamController<Object?>();
          final subs = <StreamSubscription<dynamic>>[
            c.eventStream.listen((e) {
              if (!wake.isClosed) wake.add(e);
            }),
            poke.stream.listen((_) {
              if (!wake.isClosed) wake.add(null);
            }),
          ];
          notifyEarly
            ..forEach(wake.add)
            ..clear();
          final cycle = Timer(cycleLen, () {
            byTimer = true;
            if (!wake.isClosed) wake.add(null);
          });
          var lost = false;
          try {
            await for (final event in wake.stream) {
              if (event == null || !alive()) break;
              // Сервер или сеть закрыли соединение посреди ожидания. Раньше
              // это событие пропускалось (и ещё отмечалось как «push жив»):
              // push молчал до планового перезапуска (9 мин), до будильника
              // или до возврата в приложение — журнал OPPO, два ящика
              // Яндекса, 06.12.2026: «idleDone(): not connected or logged
              // in!» только при открытии, письма — тогда же.
              if (event is ImapConnectionLostEvent) {
                lost = true;
                break;
              }
              markPushAlive(account.id);
              lastTraffic = DateTime.now();
              caughtUp = null; // папка менялась: на следующем SELECT — неизвестно
              if (event is ImapMessagesExistEvent) {
                AppLogger.info('IMAP IDLE: новое письмо (EXISTS ${event.newMessagesExists})');
                yield ImapPushEvent(folderId, event.newMessagesExists);
              } else if (event is ImapExpungeEvent) {
                AppLogger.info('IMAP IDLE: письмо удалено (EXPUNGE)');
                yield ImapPushEvent(folderId, ImapPushEvent.expunged);
              } else if (event is ImapFetchEvent) {
                // Флаги письма этой папки изменились: NOTIFY FlagChange или
                // обычный IDLE (строка FETCH). Раньше без NOTIFY это
                // пропускалось, и прочитанное на компьютере письмо
                // оставалось в шторке телефона (12.12.2026, владелец: «Если
                // письмо прочитано на компьютере, а не в приложении, то
                // уведомление о новом письме сохраняется»). Пачка строк
                // (отметили сразу много) — одна синхронизация
                // (ImapPushService._syncCoalesced).
                yield ImapPushEvent(folderId, ImapPushEvent.changed);
              } else if (event is ImapNotifyChange) {
                final box = event.mailbox;
                if (box != null) {
                  yield ImapPushEvent(box, ImapPushEvent.changed);
                } else if (!event.overflow) {
                  // Изменение этой папки пришло в ответ на саму команду NOTIFY.
                  yield ImapPushEvent(folderId, ImapPushEvent.changed);
                } else {
                  // Сервер не успевал сообщать и перестал: синхронизировать
                  // всё, что слушали, и включить NOTIFY заново.
                  AppLogger.info('IMAP NOTIFY (${account.email}): переполнение — синхронизирую все папки');
                  final all = notifying ?? const <String>[];
                  notifying = null;
                  yield ImapPushEvent(folderId, ImapPushEvent.reconnected);
                  for (final f in all) {
                    yield ImapPushEvent(f, ImapPushEvent.changed);
                  }
                  break;
                }
              }
            }
          } finally {
            waiting = null;
            cycle.cancel();
            for (final sub in subs) {
              await sub.cancel();
            }
            await wake.close();
          }
          final silent = DateTime.now().difference(lastTraffic);
          // Та же сеть, что на начале ожидания: обрыв при смене сети — не
          // признак короткой жизни соединения в ней.
          final sameNet = IdleTuner.network() == net;
          if (lost) {
            await drop();
            if (!alive()) break;
            // Закрыли сразу после начала ожидания — не бьёмся о сервер:
            // как обрыв, с паузой.
            if (DateTime.now().difference(idleAt) < idleMinLife) {
              throw const SocketException('IDLE: соединение закрыто сразу после начала');
            }
            // Закрытие видно сразу — письма не потеряны: push не выключать
            // (IdleTuner: closed), только цикл короче.
            if (sameNet) IdleTuner.died(account.id, silent, kind: net.kind, who: account.email, closed: true);
            AppLogger.info('IMAP IDLE (${account.email}): соединение закрыто сервером или сетью — переподключаюсь');
            failures = 0;
            continue; // сразу: новое соединение, «догоняем пропущенное»
          }
          // Перезапуск: DONE и NOOP с таймаутом — заодно проверка, что
          // соединение живо. Мёртвое даст TimeoutException → переподключение.
          if (alive()) {
            try {
              await c.idleDone().timeout(idleStep);
              await c.noop().timeout(idleStep);
            } catch (_) {
              // Разбудил таймер цикла или «толчок» при известной сети
              // Android (пульс, будильник): «толчок» при смене сети на
              // других системах сеть не различает.
              if (sameNet && (byTimer || net.id != 0)) {
                suspect = silent;
                suspectNet = net;
              }
              rethrow;
            }
            markPushAlive(account.id);
            if (sameNet) IdleTuner.survived(account.id, silent, kind: net.kind, who: account.email);
          }
          failures = 0; // цикл IDLE прошёл целиком — связь в порядке
        } catch (e) {
          // Роняем ТОЛЬКО idle-соединение этого цикла; общий пул не трогаем.
          await drop(dead: e is TimeoutException);
          if (!alive()) break;
          if (looksLikeAuthError(e)) {
            AppLogger.warning('IMAP IDLE (${account.email}): отказ во входе — push остановлен');
            throw const PushAuthFailure();
          }
          // Соединение проработало в IDLE — это новый обрыв, а не серия
          // неудачных подключений: пауза с начала (15 с). Раньше счёт не
          // сбрасывался, если каждый цикл кончался обрывом, и пауза застывала
          // на 10 минутах (журнал OPPO, Яндекс, 07.12.2026: «повтор через
          // 600 с» после каждого цикла — письма через 10 минут).
          final since = idleSince;
          if (since != null && DateTime.now().difference(since) >= idleMinLife) failures = 0;
          failures++;
          final pause = (15 << (failures - 1).clamp(0, 6)).clamp(15, 600);
          AppLogger.warning('IMAP IDLE (${account.email}): обрыв — $e; повтор через $pause с');
          // Пауза прерывается «толчком»: сменилась сеть или сработал будильник —
          // нет смысла ждать до 10 минут.
          await Future.any([
            Future<void>.delayed(Duration(seconds: pause)),
            poke.stream.first.catchError((Object _) {}),
          ]);
          markPushAlive(account.id); // пауза — штатное состояние, не зависание
        }
      }
    } finally {
      if (alive()) _idleGen.remove(account.id);
      if (identical(_idlePokes[account.id], poke)) _idlePokes.remove(account.id);
      await poke.close();
      // Соединение могло остаться в IDLE: LOGOUT без DONE сервер не примет.
      await drop(dead: true);
      AppLogger.info('IMAP IDLE: остановлен ${account.email}');
    }
  }

  static bool _sameFolders(List<String> a, List<String> b) =>
      a.length == b.length && a.toSet().containsAll(b);

  /// NOTIFY SET на соединении push. Возвращает папки, за которыми теперь
  /// следим, или null — сервер отказал (тогда до перезапуска — обычный IDLE).
  /// Сначала — с изменением флагов; не принят — без него. Нет ответа —
  /// соединение в неясном состоянии: ошибка наверх, цикл переподключится
  /// уже без NOTIFY.
  Future<List<String>?> _notifySet(AccountModel account, NotifyImapClient c, List<String> folders) async {
    Object? refused;
    for (final flags in const [true, false]) {
      try {
        await c.notifySet(folders, flagChanges: flags, timeout: idleStep);
        final msg = 'IMAP NOTIFY (${account.email}): слежу за папками — ${folders.length + 1}'
            '${flags ? '' : ' (без изменений флагов)'}';
        if (_notifyLogged.add(account.id)) {
          AppLogger.info(msg);
        } else {
          AppLogger.debug(msg);
        }
        return List.of(folders);
      } on ImapNotifyRejected catch (e) {
        refused = e;
      } on TimeoutException catch (e) {
        _notifyOff.add(account.id);
        AppLogger.warning('IMAP NOTIFY (${account.email}): сервер не ответил ($e) — дальше обычный IDLE');
        rethrow;
      }
    }
    _notifyOff.add(account.id);
    AppLogger.warning('IMAP NOTIFY (${account.email}): $refused — дальше обычный IDLE');
    return null;
  }

  /// Остановить IDLE конкретного ящика: цикл выходит из ожидания сразу, не
  /// дожидаясь события сервера.
  Future<void> stopIdle(String accountId) async {
    _idleGen.remove(accountId);
    pokeIdle(accountId); // выйти из ожидания, не дожидаясь события
    final client = _idleClients.remove(accountId);
    if (client == null) return;
    // Сразу закрыть, без DONE и LOGOUT (2.7.16): цикл, выйдя из ожидания,
    // слал LOGOUT посреди IDLE — сервер его не принимает, и остановка ждала
    // 5 + 5 с; перезапуск push при смене сети — столько на каждый ящик.
    // Сервер видит закрытое соединение так же сразу.
    await _closeIdleClient(client, dead: true);
  }

  /// Остановить IDLE всех ящиков (выход из приложения, смена аккаунтов).
  Future<void> stopAllIdle() async {
    for (final id in _idleGen.keys.toList()) {
      await stopIdle(id);
    }
  }

  // ════════════════════════ SEND ════════════════════════

  /// Письмо целиком (BODY.PEEK[], флаг «прочитано» не меняется) — для
  /// проверки подписи S/MIME.
  /// UID писем папки [folderId], полученных раньше [before] (поиск на
  /// сервере, `UID SEARCH BEFORE`), по возрастанию. Для архива Ogneliss:
  /// письма старше периода синхронизации на устройстве не лежат (29.10.2026).
  Future<List<int>> uidsBefore(AccountModel account, {required String folderId, required DateTime before}) =>
      _withClient<List<int>>(account, (client) async {
        await client.selectWirePath(folderId);
        final r = await client.uidSearchMessages(searchCriteria: 'BEFORE ${imapSearchDate(before)} NOT DELETED');
        final seq = r.matchingSequence;
        if (seq == null || seq.isEmpty) return const <int>[];
        return seq.toList()..sort();
      });

  /// Дата для поиска IMAP (RFC 3501): «29-Apr-2026». BEFORE сравнивает
  /// только дату, без времени и часового пояса.
  static String imapSearchDate(DateTime d) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day}-${months[d.month - 1]}-${d.year}';
  }

  /// Список вложений письма по структуре (BODYSTRUCTURE, без текста и
  /// файлов): для писем, тело которых уже на телефоне, а список вложений
  /// собран прежними правилами (13.11.2026, «Fwd: Занавеси»: фото «inline»
  /// без Content-ID). null — письма нет на сервере.
  Future<List<EmailAttachment>?> fetchAttachmentList(AccountModel account,
          {required String folderId, required int uid}) =>
      _withClient<List<EmailAttachment>?>(account, (client) async {
        await client.selectWirePath(folderId);
        final r = await _fetchSafe(client, MessageSequence.fromId(uid, isUid: true), '(UID BODYSTRUCTURE)');
        if (r.messages.isEmpty) return null;
        final structure = r.messages.first.body;
        final list = <EmailAttachment>[];
        if (structure != null) collectAttachments(structure, list);
        return list;
      });

  /// Стоит ли спросить у сервера список вложений письма, тело которого уже
  /// на телефоне: списка нет, а письмо заметно больше своего текста — значит,
  /// в нём есть файлы, которые прежние правила не посчитали вложениями.
  static bool attachmentsMayBeMissing({required int? size, required String? attachmentsJson,
      required String? bodyHtml, required String? bodyPlain, bool hasAttachments = false}) {
    final list = (attachmentsJson ?? '').trim();
    if (list.isNotEmpty && list != '[]') return false;
    // Скрепка в ленте (по структуре письма при синхронизации), а списка нет.
    if (hasAttachments) return true;
    final total = size ?? 0;
    if (total <= 0) return false;
    final text = (bodyHtml?.length ?? 0) + (bodyPlain?.length ?? 0);
    // Заголовки, кодировка base64/quoted-printable и вторая версия текста
    // (HTML и простой) — с большим запасом.
    return total > text * 2 + 16 * 1024;
  }

  Future<Uint8List?> fetchRawMessage(AccountModel account,
      {required String folderId, required int uid}) async {
    return _withClient<Uint8List?>(account, (client) async {
      await client.selectWirePath(folderId);
      final r = await client.uidFetchMessages(MessageSequence.fromId(uid, isUid: true), '(BODY.PEEK[])');
      final m = r.messages.firstOrNull;
      if (m == null) return null;
      return Uint8List.fromList(utf8.encode(m.renderMessage()));
    });
  }

  /// Соединение оборвано во время TLS-рукопожатия (сеть или сервер), а не
  /// отклонён сертификат.
  @visibleForTesting
  /// Сервер не ответил на подключение (2.7.16): пакеты пропадают — белый
  /// список оператора, «Wi-Fi без интернета», сервер недоступен. Раньше это
  /// был TimeoutException: проверка ящика не считала его сбоем подключения и
  /// пробовала каждую папку по 20 с (12 папок — 4 минуты). Теперь — сбой
  /// сети, как «не найден адрес» или «отказ в соединении».
  @visibleForTesting
  static SocketException connectTimedOut(String host, int port) =>
      SocketException('Connection timed out: $host:$port не ответил за 20 с');

  static bool isDroppedHandshake(Object e) {
    final l = '$e'.toLowerCase();
    if (l.contains('certificate') || l.contains('cert_')) return false;
    return (e is HandshakeException || l.contains('handshakeexception')) &&
        (l.contains('terminated') || l.contains('connection reset') || l.contains('closed'));
  }

  /// Исходящее письмо (MIME) — общее для SMTP и для отправки готовым
  /// текстом через EWS (S/MIME): текст и HTML, вложения, цепочка, важность,
  /// гриф.
  static MimeMessage buildOutgoingMessage({
    required String fromName,
    required String fromEmail,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    /// «Запросить уведомление о прочтении» (2.2.0): Disposition-Notification-To
    /// (RFC 8098) — программа адресата спросит, отправить ли отчёт.
    bool readReceipt = false,
    /// Постоянный Message-ID и дата: повтор и копия — то же самое письмо.
    String? messageId,
    DateTime? date,
  }) {
    // «ivan@почта.рф» — в заголовках и для сервера как «ivan@xn--…».
    List<EmailAddress> ascii(List<EmailAddress> l) =>
        [for (final a in l) EmailAddress(email: asciiDomainOf(a.email), displayName: a.displayName)];
    fromEmail = asciiDomainOf(fromEmail);
    to = ascii(to);
    cc = ascii(cc);
    bcc = ascii(bcc);
    final files = attachments.where((a) => a.bytes.isNotEmpty).toList();
    final plain = bodyHtml
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .trim();

    // С вложениями — multipart/mixed, внутри которого multipart/alternative
    // (текст + HTML) и файлы. Раньше файлы добавлялись прямо в
    // multipart/alternative: почтовые программы считали вложение «ещё одним
    // вариантом текста» и показывали его вместо письма либо прятали.
    // Картинки data: в тексте (вставленный скриншот, картинки цитаты) —
    // частями multipart/related с Content-ID: Outlook и Gmail картинки data:
    // в письмах не показывают (24.11.2026, пропавшая картинка в цитате).
    final domain = fromEmail.contains('@') ? fromEmail.split('@').last : 'ogneliss';
    final inl = MimeInlineImages.extract(bodyHtml, domain: domain);
    // Текст HTML: с картинками — multipart/related (HTML + картинки).
    void addHtml(PartBuilder alt) {
      if (inl.parts.isEmpty) {
        alt.addTextHtml(bodyHtml);
        return;
      }
      final rel = alt.addPart(mediaSubtype: MediaSubtype.multipartRelated);
      rel.addTextHtml(inl.html);
      for (final p in inl.parts) {
        rel.addBinary(
          p.bytes,
          MediaType.fromText(p.mimeType),
          filename: p.name,
          disposition: ContentDispositionHeader.from(ContentDisposition.inline, filename: p.name, size: p.bytes.length),
        ).setHeader('Content-ID', '<${p.cid}>');
      }
    }

    final MessageBuilder builder;
    if (files.isEmpty && inl.parts.isEmpty) {
      builder = MessageBuilder.prepareMultipartAlternativeMessage(
          plainText: plain, htmlText: bodyHtml);
    } else if (files.isEmpty) {
      builder = MessageBuilder.prepareMultipartAlternativeMessage();
      builder.addTextPlain(plain);
      addHtml(builder);
    } else {
      builder = MessageBuilder.prepareMultipartMixedMessage();
      final alt = builder.addPart(mediaSubtype: MediaSubtype.multipartAlternative);
      alt.addTextPlain(plain);
      addHtml(alt);
      for (final a in files) {
        // Параметры типа («; method=REPLY») — отдельно: MediaType их не хранит.
        final type = (a.contentType != null && a.contentType!.isNotEmpty)
            ? MediaType.fromText(a.contentType!.split(';').first.trim())
            : MediaType.guessFromFileName(a.name);
        addFileAttachment(builder, a.bytes, type, a.name);
      }
    }
    builder.from = [MailAddress(fromName, fromEmail)];
    builder.to = to.map((a) => MailAddress(a.displayName, a.email)).toList();
    if (cc.isNotEmpty) builder.cc = cc.map((a) => MailAddress(a.displayName, a.email)).toList();
    if (bcc.isNotEmpty) builder.bcc = bcc.map((a) => MailAddress(a.displayName, a.email)).toList();
    builder.subject = subject;
    if (messageId != null) builder.messageId = messageId;
    if (date != null) builder.date = date;

    final thread = replyThreadHeaders(inReplyTo);
    if (thread != null) {
      builder.setHeader('In-Reply-To', thread.inReplyTo);
      builder.setHeader('References', thread.references);
    }
    if (importance == 'High') {
      builder.setHeader('Importance', 'High');
      builder.setHeader('X-Priority', '1');
    } else if (importance == 'Low') {
      builder.setHeader('Importance', 'Low');
      builder.setHeader('X-Priority', '5');
    }
    // Гриф: пометка Outlook и заголовки Ogneliss (гриф в MIME, MailLabel).
    final label = MailLabel.decode(sensitivity);
    if (label.outlook == 'Personal') {
      builder.setHeader('Sensitivity', 'Personal');
    } else if (label.outlook == 'Private') {
      builder.setHeader('Sensitivity', 'Private');
    } else if (label.outlook == 'Confidential') {
      builder.setHeader('Sensitivity', 'Company-Confidential');
    }
    label.headers.forEach((k, v) => builder.setHeader(k, v));
    if (readReceipt) builder.setHeader('Disposition-Notification-To', '<$fromEmail>');

    final message = builder.buildMimeMessage();
    _applyPartParams(message, files);
    applyAddressHeaders(message,
        fromName: fromName,
        fromEmail: fromEmail,
        to: [for (final a in to) (name: a.displayName, email: a.email)],
        cc: [for (final a in cc) (name: a.displayName, email: a.email)]);
    return message;
  }

  /// Отправить письмо и сохранить копию в «Отправленных».
  ///
  /// [clientId] — постоянный id отправки: из него Message-ID. [onAccepted] —
  /// сервер принял письмо (250 после DATA): отправлено, что бы ни случилось
  /// дальше с копией. Возвращает, в порядке ли копия в «Отправленных»: false —
  /// сохранить её не удалось, письмо отправлять заново НЕЛЬЗЯ ([saveCopyOf]).
  Future<bool> sendEmail(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    /// S/MIME: обработка готового письма перед отправкой (подпись,
    /// шифрование). Письмо тогда уходит готовым текстом.
    Future<Uint8List> Function(Uint8List mime)? mimeTransform,
    /// Адрес отправки (псевдоним, 1.6.27); null — адрес ящика.
    EmailAddress? from,
    /// «Запросить подтверждение доставки» (1.9.x): DSN NOTIFY=SUCCESS — сервер
    /// получателя сообщит и об успешной доставке.
    bool requestDeliveryReport = false,
    /// «Запросить уведомление о прочтении» (2.2.0).
    bool requestReadReceipt = false,
    String? clientId,
    Future<void> Function()? onAccepted,
  }) async {
    final message = buildOutgoingMessage(
      fromName: from == null ? account.displayName : (from.displayName ?? ''),
      fromEmail: from?.email ?? account.email,
      to: to,
      cc: cc,
      bcc: bcc,
      subject: subject,
      bodyHtml: bodyHtml,
      inReplyTo: inReplyTo,
      attachments: attachments,
      importance: importance,
      sensitivity: sensitivity,
      readReceipt: requestReadReceipt,
      messageId: stableMessageId(clientId, from?.email ?? account.email),
    );
    // S/MIME: письмо собрано — подписываем/шифруем его текст и отправляем
    // как есть (заголовок Bcc получателям не уходит, адреса — в конверте).
    final protectedText = mimeTransform == null ? null : await _protect(message, mimeTransform);
    final SmtpClient client;
    try {
      client = await _openSmtp(account);
    } catch (e) {
      // Подключение или вход не прошли — письмо точно не отправлено, и
      // очередь может повторить его без риска дубля (1.8.12: тайм-аут входа
      // считался «сервер мог принять», и письмо сразу падало в «не
      // отправлено» без повтора).
      throw SmtpNotSentException(e);
    }
    Future<void> deliver(SmtpClient c) async {
      if (c is TolerantSmtpClient) {
        c.prepareAddresses([
          for (final e in [from?.email ?? account.email, for (final a in [...to, ...cc, ...bcc]) a.email]) asciiDomainOf(e),
        ]);
      }
      if (protectedText != null) {
        await c.sendMessageText(
          protectedText,
          MailAddress(from == null ? account.displayName : (from.displayName ?? ''), asciiDomainOf(from?.email ?? account.email)),
          [for (final a in [...to, ...cc, ...bcc]) MailAddress(a.displayName, asciiDomainOf(a.email))],
          use8BitEncoding: c.serverInfo.supports8BitMime,
        );
      } else {
        await c.sendMessage(message,
            use8BitEncoding: c.serverInfo.supports8BitMime);
      }
    }

    Future<void> knowing(SmtpClient c) =>
        c is TolerantSmtpClient ? c.knowingOutcome(() => deliver(c)) : deliver(c);

    // DSN (RFC 3461, 1.9.x, просьба владельца 31.10.2026): если сервер его
    // объявил — отчёты о недоставке и задержке приходят машинными, с ENVID =
    // Message-ID письма (по нему отчёт находит своё письмо); по просьбе
    // пользователя — и об успешной доставке.
    final envId = (message.getHeaderValue('message-id') ?? '').trim().replaceAll(RegExp(r'^<|>$'), '');
    if (client is TolerantSmtpClient) {
      client.dsn = DsnRequest(envelopeId: envId.isEmpty ? null : envId, notifySuccess: requestDeliveryReport);
    }
    try {
      try {
        await knowing(client);
      } on SmtpException catch (e) {
        // Сервер объявил DSN, но отверг его параметры до DATA (501/504/555):
        // письмо не ушло — один раз повторяем без DSN на новом соединении.
        if (client is! TolerantSmtpClient ||
            !client.dsnUsed ||
            client.dataStarted ||
            !const {501, 504, 555}.contains(e.response.code)) {
          rethrow;
        }
        AppLogger.warning('SMTP: параметры DSN отвергнуты (${e.response.code}) — отправка без DSN');
        try { await client.quit(); } catch (_) {}
        final plain = await _openSmtp(account);
        try {
          await knowing(plain);
        } finally {
          try { await plain.quit(); } catch (_) {}
        }
      }
      AppLogger.info('SMTP sent (${AppLogger.chars(subject)})');
    } catch (e) {
      AppLogger.error('SMTP send error', e);
      rethrow;
    } finally {
      // Не ждём: сервер, который молчит, держал бы готовое письмо
      // «отправляется».
      unawaited(client.quit().then<void>((_) {}, onError: (Object _) {}));
    }
    await onAccepted?.call();

    // Копия в «Отправленные». Обычный IMAP-сервер её не кладёт — сохраняем
    // сами (иначе отправленные письма «исчезали»). Gmail и Outlook.com
    // кладут всегда. Яндекс, Mail.ru и Yahoo — не всегда (2.3.2; до этого
    // считалось, что кладут: журналы двух ящиков Яндекса 10–11.11.2026 —
    // после отправки копии в «Отправленных» нет, пользователь: «там нет
    // писем, отправленных через Ogneliss»). Для них — проверка: копия есть
    // (по Message-ID) — ничего не делаем, нет — сохраняем.
    final verify = sentCopyNeedsCheck(account.type);
    if (account.type == AccountType.imap || verify) {
      try {
        await saveSentCopy(account, message, protectedText: protectedText, verify: verify);
      } catch (e) {
        AppLogger.warning('IMAP: копия в «Отправленные» не сохранена — $e');
        return false;
      }
    }
    return true;
  }

  static Future<String> _protect(MimeMessage message, Future<Uint8List> Function(Uint8List mime) transform) async {
    final raw = Uint8List.fromList(utf8.encode(message.renderMessage()));
    return utf8.decode(await transform(SmimeMime.withoutHeaders(raw, const {'bcc'})), allowMalformed: true);
  }

  /// Message-ID из постоянного id отправки (A4, 01.01.2027): повтор уходит с
  /// тем же Message-ID, и по нему письмо узнаётся в «Отправленных». null —
  /// id старой записи очереди («q12») не уникален: Message-ID случайный.
  static String? stableMessageId(String? clientId, String from) {
    if (clientId == null || !RegExp(r'^m[a-z0-9]{12,}$').hasMatch(clientId)) return null;
    final d = from.split('@').last.trim().toLowerCase();
    return '<$clientId@${RegExp(r'^[a-z0-9.\-]+$').hasMatch(d) ? d : 'ogneliss'}>';
  }

  /// Письмо с id отправки [clientId] уже лежит в «Отправленных»: сервер,
  /// который кладёт копию сам, принял его. false и null — ничего не доказано.
  Future<bool?> sentHas(AccountModel account, {required String clientId, required String from}) async {
    final id = stableMessageId(clientId, from);
    return id == null ? null : _sentCopyExists(account, id);
  }

  /// Копия уже отправленного письма, которую не удалось сохранить сразу.
  /// [date] — когда сервер его принял. Само письмо не отправляется.
  Future<void> saveCopyOf(
    AccountModel account, {
    required String clientId,
    required DateTime date,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    Future<Uint8List> Function(Uint8List mime)? mimeTransform,
    EmailAddress? from,
    bool requestReadReceipt = false,
  }) async {
    // Gmail и Outlook.com кладут копию сами всегда.
    if (account.type != AccountType.imap && !sentCopyNeedsCheck(account.type)) return;
    final message = buildOutgoingMessage(
      fromName: from == null ? account.displayName : (from.displayName ?? ''),
      fromEmail: from?.email ?? account.email,
      to: to,
      cc: cc,
      bcc: bcc,
      subject: subject,
      bodyHtml: bodyHtml,
      inReplyTo: inReplyTo,
      attachments: attachments,
      importance: importance,
      sensitivity: sensitivity,
      readReceipt: requestReadReceipt,
      messageId: stableMessageId(clientId, from?.email ?? account.email),
      date: date,
    );
    final text = mimeTransform == null ? null : await _protect(message, mimeTransform);
    // Всегда с проверкой: прошлая попытка могла сохранить копию и не узнать
    // об этом.
    await saveSentCopy(account, message, protectedText: text, verify: true);
  }

  /// Сохранить копию отправленного письма в «Отправленные» (APPEND).
  /// [verify] — сначала проверить, не положил ли её сервер сам (по
  /// Message-ID): есть — ничего не делаем.
  ///
  /// Результат — в журнал (диагностика 02.12.2026, Яндекс: «сохраняю её»,
  /// а затем ни успеха, ни ошибки — не узнать, легла ли копия): UID копии
  /// из ответа сервера, а без него — проверка, что письмо в папке.
  @visibleForTesting
  Future<void> saveSentCopy(AccountModel account, MimeMessage message,
      {String? protectedText, required bool verify}) async {
    final mid = (message.getHeaderValue('message-id') ?? '').trim();
    final who = AppLogger.mask(account.email);
    if (verify && mid.isNotEmpty) {
      // Сервер, который кладёт копию сам, делает это при приёме письма; на
      // случай задержки — вторая проверка через пару секунд. Замок ящика
      // между проверками не держим.
      var known = await _sentCopyExists(account, mid);
      if (known == true) return;
      await Future<void>.delayed(sentCopyWait);
      known = await _sentCopyExists(account, mid);
      if (known == true) return;
      AppLogger.info(known == null
          ? 'IMAP $who: не удалось проверить, есть ли копия в «Отправленных», — сохраняю её'
          : 'IMAP $who: сервер не положил копию в «Отправленные» — сохраняю её');
    }
    var appending = false;
    await _withClient(account, canRetry: () => !appending, (c) async {
      final boxes = await c.listMailboxes(recursive: true);
      final sent = boxes.where((b) => b.isSent).firstOrNull;
      if (sent == null) {
        AppLogger.warning('IMAP $who: папки «Отправленные» на сервере нет — копия не сохранена');
        return;
      }
      final path = sent.encodedPath;
      appending = true;
      final text = protectedText;
      final GenericImapResult r;
      if (text != null) {
        r = await c.appendMessageText(text, flags: [MessageFlags.seen], targetMailbox: c.wireMailbox(path));
      } else {
        r = await c.appendMessage(message, flags: [MessageFlags.seen], targetMailbox: c.wireMailbox(path));
      }
      final uids = r.responseCodeAppendUid?.targetSequence.toList() ?? const <int>[];
      if (uids.length == 1 && uids.first > 0) {
        AppLogger.info('IMAP $who: копия сохранена в «${sent.name}» (UID ${uids.first})');
        return;
      }
      // Сервер не сообщил UID (нет UIDPLUS) — смотрим, есть ли письмо в папке.
      bool? there;
      if (mid.isNotEmpty) {
        try {
          final box = await c.selectWirePath(path);
          there = await _recentHasMessageId(c, box.messagesExists, mid);
        } catch (e) {
          if (_isConnectionError(e)) rethrow;
          AppLogger.debug('IMAP: проверка копии после сохранения — $e');
        }
      }
      if (there == false) {
        AppLogger.warning('IMAP $who: сервер принял копию, но в «${sent.name}» её не видно');
      } else {
        AppLogger.info('IMAP $who: копия сохранена в «${sent.name}»${there == true ? ' (проверено)' : ''}');
      }
    });
  }

  /// Почта, у которой копию отправленного сервер кладёт в «Отправленные»
  /// не всегда: перед сохранением своей копии проверяем, нет ли её там.
  static bool sentCopyNeedsCheck(AccountType type) =>
      type == AccountType.yandex || type == AccountType.mailru || type == AccountType.yahoo;

  /// Пауза между двумя проверками копии в «Отправленных».
  @visibleForTesting
  static Duration sentCopyWait = const Duration(seconds: 2);

  /// Сколько последних писем «Отправленных» сверять по Message-ID, когда
  /// поиск недоступен.
  static const _sentRecent = 20;

  /// Есть ли в «Отправленных» письмо с таким Message-ID: true — есть,
  /// false — нет, null — не узнать (папки нет, сервер не ответил).
  ///
  /// Поиск по заголовку у Яндекса бывает недоступен («NO [UNAVAILABLE] UID
  /// SEARCH Backend error», диагностика 02.12.2026): раньше это считалось
  /// «копии нет», и при сохранённой сервером копии появлялась вторая. Теперь
  /// при отказе поиска — сверка Message-ID последних писем папки.
  Future<bool?> _sentCopyExists(AccountModel account, String messageId) =>
      _withClient(account, (c) async {
        final boxes = await c.listMailboxes(recursive: true);
        final sent = boxes.where((b) => b.isSent).firstOrNull;
        if (sent == null) return null;
        final Mailbox box;
        try {
          box = await c.selectWirePath(sent.encodedPath);
        } catch (e) {
          if (_isConnectionError(e)) rethrow;
          AppLogger.debug('IMAP: «Отправленные» не открылись — $e');
          return null;
        }
        try {
          final found = await c.uidSearchMessages(
              searchCriteria: 'HEADER Message-ID "${messageId.replaceAll('"', '')}"');
          final seq = found.matchingSequence;
          return seq != null && !seq.isNil && seq.isNotEmpty;
        } catch (e) {
          if (_isConnectionError(e)) rethrow;
          AppLogger.debug('IMAP: поиск копии в «Отправленных» — $e; сверяю последние письма папки');
        }
        try {
          return await _recentHasMessageId(c, box.messagesExists, messageId);
        } catch (e) {
          if (_isConnectionError(e)) rethrow;
          AppLogger.debug('IMAP: последние письма «Отправленных» не прочитаны — $e');
          return null;
        }
      });

  /// Есть ли письмо [messageId] среди последних [_sentRecent] писем
  /// выбранной папки ([exists] — сколько в ней писем). Новая копия — в конце
  /// папки (порядковые номера идут по порядку поступления).
  Future<bool> _recentHasMessageId(ImapClient c, int exists, String messageId) async {
    if (exists <= 0) return false;
    final from = exists > _sentRecent ? exists - _sentRecent + 1 : 1;
    final r = await c.fetchMessages(MessageSequence.fromRange(from, exists), '(UID ENVELOPE)');
    final want = sameMessageIdKey(messageId);
    return r.messages.any((m) => sameMessageIdKey(m.envelope?.messageId ?? '') == want);
  }

  /// Message-ID для сравнения: без угловых скобок и пробелов, строчными.
  @visibleForTesting
  static String sameMessageIdKey(String id) => id.trim().replaceAll(RegExp(r'^<|>$'), '').toLowerCase();

  // ════════════════════════ DRAFTS ════════════════════════

  /// Сохранить черновик в серверную папку «Черновики» (APPEND с флагом
  /// \Draft): его видно в веб-почте и других программах. [messageId] —
  /// заголовок Message-ID, по нему потом находится и удаляется прежняя копия.
  /// Возвращает путь папки черновиков и UID копии (null — сервер без
  /// UIDPLUS не сообщил) или null, если папки на сервере нет.
  /// [attachments] — файлы черновика (1.7.2+111): как у отправки,
  /// multipart/mixed с текстом и файлами. [thread] — заголовки ответа
  /// (2.6.8): черновик ответа встаёт в беседу и в веб-почте, и в программе
  /// на другом устройстве, а отправленный оттуда — в переписку получателя.
  Future<({String path, int? uid})?> saveDraft(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    required String messageId,
    ({String inReplyTo, String references})? thread,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
  }) async {
    final plain = bodyHtml
        .replaceAll(RegExp(r'<br\s*/?>|</p>|</div>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&amp;', '&')
        .trim();
    final files = attachments.where((a) => a.bytes.isNotEmpty).toList();
    final MessageBuilder builder;
    if (files.isEmpty) {
      builder = MessageBuilder.prepareMultipartAlternativeMessage(plainText: plain, htmlText: bodyHtml);
    } else {
      builder = MessageBuilder.prepareMultipartMixedMessage()
        ..addMultipartAlternative(plainText: plain, htmlText: bodyHtml);
      for (final a in files) {
        final type = (a.contentType != null && a.contentType!.isNotEmpty)
            ? MediaType.fromText(a.contentType!.split(';').first.trim())
            : MediaType.guessFromFileName(a.name);
        addFileAttachment(builder, a.bytes, type, a.name);
      }
    }
    builder.from = [MailAddress(account.displayName, account.email)];
    if (to.isNotEmpty) builder.to = to.map((a) => MailAddress(a.displayName, a.email)).toList();
    if (cc.isNotEmpty) builder.cc = cc.map((a) => MailAddress(a.displayName, a.email)).toList();
    if (bcc.isNotEmpty) builder.bcc = bcc.map((a) => MailAddress(a.displayName, a.email)).toList();
    builder.subject = subject;
    // Через свойство, не setHeader: при сборке enough_mail пишет свой
    // Message-Id поверх заголовка (проверка на настоящем сервере, 01.11.2026).
    builder.messageId = messageId;
    if (thread != null) {
      builder.setHeader('In-Reply-To', thread.inReplyTo);
      builder.setHeader('References', thread.references);
    }
    final message = builder.buildMimeMessage();
    applyAddressHeaders(message,
        fromName: account.displayName,
        fromEmail: account.email,
        to: [for (final a in to) (name: a.displayName, email: a.email)],
        cc: [for (final a in cc) (name: a.displayName, email: a.email)]);
    var appending = false;
    return _withClient(account, canRetry: () => !appending, (c) async {
      final boxes = await c.listMailboxes(recursive: true);
      final drafts = boxes.where((b) => b.isDrafts).firstOrNull;
      if (drafts == null) return null;
      appending = true;
      final r = await c.appendMessage(message,
          flags: [MessageFlags.draft, MessageFlags.seen], targetMailbox: c.wireMailbox(drafts.encodedPath));
      final uids = r.responseCodeAppendUid?.targetSequence.toList() ?? const <int>[];
      return (path: drafts.encodedPath, uid: uids.length == 1 && uids.first > 0 ? uids.first : null);
    });
  }

  /// Удалить из «Черновиков» письма с заданным Message-ID (прежние копии
  /// черновика, ещё не попавшие в локальную базу).
  Future<void> deleteDraftByMessageId(AccountModel account, String messageId) async {
    await _withClient(account, (c) async {
      final boxes = await c.listMailboxes(recursive: true);
      final drafts = boxes.where((b) => b.isDrafts).firstOrNull;
      if (drafts == null) return;
      await c.selectWirePath(drafts.encodedPath);
      final found = await c.uidSearchMessages(
          searchCriteria: 'HEADER Message-ID "${messageId.replaceAll('"', '')}"');
      final seq = found.matchingSequence;
      if (seq == null || seq.isEmpty) return;
      if (await _gmailPurge(account, c, seq, drafts.encodedPath)) return;
      await c.uidStore(seq, [MessageFlags.deleted], action: StoreAction.add, silent: true);
      // Без UIDPLUS EXPUNGE удалил бы и чужие помеченные письма папки —
      // тогда копия остаётся помеченной, сервер уберёт её сам.
      if (c.serverInfo.supportsUidPlus) await c.uidExpunge(seq);
    });
  }

  // ════════════════════════ ЗАМЕТКИ IMAP (1.6.2) ════════════════════════
  // Заметки в папке «Notes» в формате Apple Notes: так их хранят «Заметки»
  // iPhone и Mac для ящиков Gmail, Яндекса, iCloud и любого IMAP. Каждая
  // заметка — письмо с заголовками X-Uniform-Type-Identifier:
  // com.apple.mail-note и X-Universally-Unique-Identifier (постоянный id:
  // при правке Apple кладёт новое письмо и удаляет старое — UID меняется).

  static const noteUti = 'com.apple.mail-note';
  static const _noteUuidHeader = 'X-Universally-Unique-Identifier';

  Future<Mailbox?> _notesBox(ImapClient c, {bool create = false}) async {
    final boxes = await c.listMailboxes(recursive: true);
    final found = boxes.where((b) {
      final n = b.name.toLowerCase();
      return n == 'notes' || n == 'заметки';
    }).firstOrNull;
    if (found != null || !create) return found;
    return c.createMailbox('Notes');
  }

  /// Заметки ящика: null — папки «Notes» нет (заметок на сервере нет).
  /// [known] — отпечаток папки с прошлого чтения ([notesSignature]): папка
  /// не изменилась — [onSignature] получает тот же отпечаток, а заметки не
  /// читаются (возвращается [notesUnchanged]). 2.6.8, журнал владельца
  /// 21.11.2026: тела до 500 заметок читались при каждой проверке — 13 с.
  Future<List<({String uuid, String title, String body, DateTime modified})>?> getImapNotes(
      AccountModel account, {int max = 500, String? known, void Function(String signature)? onSignature}) {
    return _withClient(account, (c) async {
      final box = await _notesBox(c);
      if (box == null) return null;
      final sel = await c.selectWirePath(box.encodedPath);
      final sig = notesSignature(
          exists: sel.messagesExists, uidNext: sel.uidNext, uidValidity: sel.uidValidity, modSeq: sel.highestModSequence);
      onSignature?.call(sig);
      if (known != null && sig == known) return notesUnchanged;
      final total = sel.messagesExists;
      if (total <= 0) return const <({String uuid, String title, String body, DateTime modified})>[];
      final seq = MessageSequence.fromRange((total - max + 1).clamp(1, total), total);
      final r = await c.fetchMessages(seq, '(UID FLAGS BODY.PEEK[])');
      final out = <({String uuid, String title, String body, DateTime modified})>[];
      final seen = <String>{};
      // Новые — в конце папки: идём с конца, чтобы при дублях одной заметки
      // (правка с другого устройства ещё не удалила старую) взять свежую.
      for (final m in r.messages.reversed) {
        if (m.flags?.contains(MessageFlags.deleted) ?? false) continue;
        final uuid = (m.getHeaderValue(_noteUuidHeader) ??
                m.getHeaderValue('message-id') ??
                'uid:${m.uid}')
            .trim();
        if (!seen.add(uuid)) continue;
        String body = '';
        try {
          final html = m.decodeTextHtmlPart();
          body = (html != null && html.trim().isNotEmpty)
              ? noteHtmlToText(html)
              : (m.decodeTextPlainPart() ?? '').trim();
        } catch (_) {}
        out.add((
          uuid: uuid,
          title: (m.decodeSubject() ?? '').trim(),
          body: body,
          modified: m.decodeDate() ?? DateTime.now(),
        ));
      }
      return out;
    });
  }

  /// Заметки не изменились с прошлого чтения — тот же объект списка
  /// (сравнивать через identical).
  static const List<({String uuid, String title, String body, DateTime modified})> notesUnchanged = [];

  /// Отпечаток папки заметок: число писем, следующий UID, UIDVALIDITY и (если
  /// сервер умеет CONDSTORE) HIGHESTMODSEQ. Без HIGHESTMODSEQ правка флагов
  /// не видна, но заметка меняется новым письмом (UIDNEXT растёт) или
  /// удалением (меняется число писем).
  static String notesSignature({required int exists, int? uidNext, int? uidValidity, int? modSeq}) =>
      '$exists:${uidNext ?? '-'}:${uidValidity ?? '-'}:${modSeq ?? '-'}';

  /// Создать или изменить заметку: новое письмо в «Notes», прежняя копия
  /// (тот же UUID) удаляется. Возвращает UUID заметки.
  Future<String> saveImapNote(AccountModel account,
      {String? uuid, required String title, required String body}) async {
    final id = (uuid == null || uuid.isEmpty || uuid.startsWith('uid:')) ? _newNoteUuid() : uuid;
    final html = noteTextToHtml(body);
    final builder = MessageBuilder.prepareMultipartAlternativeMessage(plainText: body, htmlText: html);
    builder.from = [MailAddress(account.displayName, account.email)];
    builder.subject = title.trim().isEmpty ? body.split('\n').first.trim() : title.trim();
    builder.setHeader('X-Uniform-Type-Identifier', noteUti);
    builder.setHeader(_noteUuidHeader, id);
    final message = builder.buildMimeMessage();
    var appended = false;
    await _withClient(account, canRetry: () => !appended, (c) async {
      final box = await _notesBox(c, create: true);
      if (box == null) throw Exception('IMAP: нет папки Notes');
      final path = box.encodedPath;
      appended = true;
      await c.appendMessage(message, flags: [MessageFlags.seen], targetMailbox: c.wireMailbox(path));
      // Прежние копии (тот же UUID) — удалить, кроме только что добавленной.
      if (uuid != null && uuid.isNotEmpty) await _deleteNoteCopies(c, path, uuid, keepNewest: true);
    });
    return id;
  }

  /// Удалить заметку на сервере (все копии с этим UUID).
  Future<void> deleteImapNote(AccountModel account, String uuid) =>
      _withClient(account, (c) async {
        final box = await _notesBox(c);
        if (box == null) return;
        await _deleteNoteCopies(c, box.encodedPath, uuid, keepNewest: false);
      });

  Future<void> _deleteNoteCopies(ImapClient c, String path, String uuid, {required bool keepNewest}) async {
    await c.selectWirePath(path);
    final MessageSequence seq;
    if (uuid.startsWith('uid:')) {
      final u = int.tryParse(uuid.substring(4));
      if (u == null) return;
      seq = MessageSequence.fromId(u, isUid: true);
    } else {
      final found = await c.uidSearchMessages(
          searchCriteria: 'HEADER $_noteUuidHeader "${uuid.replaceAll('"', '')}"');
      final ids = [...?found.matchingSequence?.toList()]..sort();
      final drop = keepNewest && ids.isNotEmpty ? ids.sublist(0, ids.length - 1) : ids;
      if (drop.isEmpty) return;
      seq = MessageSequence.fromIds(drop, isUid: true);
    }
    await c.uidStore(seq, [MessageFlags.deleted], action: StoreAction.add, silent: true);
    await _expungeOnly(c, seq);
  }

  static String _newNoteUuid() {
    final r = Random.secure();
    String hex(int n) => List.generate(n, (_) => r.nextInt(16).toRadixString(16)).join().toUpperCase();
    return '${hex(8)}-${hex(4)}-4${hex(3)}-${(8 + r.nextInt(4)).toRadixString(16).toUpperCase()}${hex(3)}-${hex(12)}';
  }

  /// HTML заметки Apple → текст с переводами строк (div/br/p — строки).
  static String noteHtmlToText(String html) {
    var s = html
        .replaceAll(RegExp(r'<(head|style|script)[^>]*>[\s\S]*?</\1>', caseSensitive: false), '')
        .replaceAll(RegExp(r'<br\s*/?>\s*</div>', caseSensitive: false), '</div>')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(div|p|li|h[1-6]|tr)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<li[^>]*>', caseSensitive: false), '• ')
        .replaceAll(RegExp(r'<[^>]+>'), '');
    s = s
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll('&amp;', '&');
    return s.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }

  /// Текст → HTML, как пишут «Заметки» Apple: строка — <div>, пустая — <br>.
  static String noteTextToHtml(String text) {
    String esc(String v) => v.replaceAll('&', '&amp;').replaceAll('<', '&lt;').replaceAll('>', '&gt;');
    final lines = text.split('\n').map((l) => l.isEmpty ? '<div><br></div>' : '<div>${esc(l)}</div>').join();
    return '<html><head></head><body>$lines</body></html>';
  }

  // ════════════════════════ ATTACHMENTS ════════════════════════

  /// Сколько ждать хоть одного байта при скачивании вложения, прежде чем
  /// считать соединение мёртвым (меняется в тестах).
  @visibleForTesting
  static Duration attachmentStall = const Duration(seconds: 60);

  /// Как часто смотреть на приём (меняется в тестах).
  @visibleForTesting
  static Duration stallCheck = const Duration(seconds: 5);

  /// Скачать вложение
  Future<Uint8List> fetchAttachment(AccountModel account, {required String folderId, required int uid, required String partNumber}) async {
    // Своё соединение (2.7.2): синхронизация ящика не ждёт вложения. Большое
    // вложение по медленной сети качается дольше обычной операции, но если
    // минуту не пришло ни байта — соединение мертво: повтор на новом.
    return _withClient(account, limit: const Duration(minutes: 20), download: true, stall: attachmentStall,
        (client) async {
    try {
      await client.selectWirePath(folderId);

      final sequence = MessageSequence.fromId(uid, isUid: true);
      // PEEK — открытие вложения не должно помечать письмо прочитанным.
      // BODYSTRUCTURE — ради кодировки передачи части: скачанная отдельно
      // часть своих заголовков не содержит, и без неё base64 сохранялся в
      // файл как есть (PDF/картинка «битые»).
      // Структура не разобралась (_fetchSafe) — письмо целиком: часть и её
      // кодировка — из разобранного MIME.
      final messages = await _fetchSafe(client, sequence, '(BODYSTRUCTURE BODY.PEEK[$partNumber])',
          fallback: '(UID BODY.PEEK[])');

      if (messages.messages.isEmpty) throw Exception('Message not found');

      final msg = messages.messages.first;
      final part = msg.getPart(partNumber);

      if (part == null) throw Exception('Part not found: $partNumber');

      final encoding = msg.body?.getChildPart(partNumber)?.encoding?.toLowerCase();
      final raw = part.mimeData;
      Uint8List? data;
      if (encoding != null) {
        // Большие вложения — в отдельном изоляте (08.11.2026, аудит
        // микрофризов: 20 МБ base64 раскодировались в главном потоке —
        // замирание на сотни мс при открытии вложения).
        if (raw is TextMimeData) {
          data = await _decodeOffThread(text: raw.text, encoding: encoding);
        } else if (raw is BinaryMimeData) {
          data = (encoding == 'base64' || encoding == 'quoted-printable')
              ? await _decodeOffThread(bytes: raw.data, encoding: encoding)
              : raw.data;
        }
      }
      data ??= part.decodeContentBinary();
      if (data == null) throw Exception('Could not decode attachment');

      AppLogger.info('IMAP attachment: $partNumber (${data.length} bytes)');
      return data;
    } catch (e) {
      AppLogger.error('IMAP fetch attachment error', e);
      rethrow;
    }
  });
  }

  // ════════════════════════ ДЕЙСТВИЯ НАД ПИСЬМАМИ ════════════════════════

  /// Извлекает числовой UID из id вида "folderId:uid" или просто "uid".
  int _uidInt(String id) => int.tryParse(id.split(':').last) ?? 0;

  // Все действия — UID-командами (UID STORE / UID MOVE). Раньше вызывался
  // обычный STORE с UID в качестве ПОРЯДКОВОГО номера: «прочитано», флаг и
  // удаление (с EXPUNGE!) применялись к совсем другому письму. Ошибки
  // больше не глотаются — иначе офлайн-очередь считала операцию выполненной.

  /// Права на папки (общие папки Dovecot, SOGo): без проверки сервер без MOVE
  /// копировал письмо в корзину, отказывал в пометке, и каждый повтор добавлял
  /// ещё копию; «прочитано» без права сервер молча не сохранял.
  final _rights = <String, ({ImapRights? rights, DateTime at})>{};

  /// Ящики, сервер которых не ответил на MYRIGHTS, — больше не спрашиваем.
  final _noRights = <String>{};
  static const _rightsFor = Duration(minutes: 10);

  Future<void> _need(AccountModel account, ImapClient client, String folderId, String action,
      bool Function(ImapRights) ok) async {
    if (client is! TolerantImapClient || folderId.toUpperCase() == 'INBOX' || _noRights.contains(account.id)) return;
    final key = '${account.id}|$folderId';
    var known = _rights[key];
    if (known == null || DateTime.now().difference(known.at) > _rightsFor) {
      try {
        known = _rights[key] = (rights: await client.myRights(folderId), at: DateTime.now());
      } on TimeoutException {
        _noRights.add(account.id);
        rethrow;
      }
    }
    final r = known.rights;
    if (r != null && !ok(r)) throw ImapNoRight(action);
  }

  Future<void> markAsRead(AccountModel account, {required String folderId, required String uid, required bool isRead}) {
    return _withClient(account, (client) async {
      await _need(account, client, folderId, 'seen', (r) => r.canSeen);
      await client.selectWirePath(folderId);
      await client.uidStore(MessageSequence.fromId(_uidInt(uid), isUid: true), [MessageFlags.seen],
          action: isRead ? StoreAction.add : StoreAction.remove, silent: true);
    });
  }

  Future<void> flagEmail(AccountModel account, {required String folderId, required String uid, required bool isFlagged}) {
    return _withClient(account, (client) async {
      await _need(account, client, folderId, 'flag', (r) => r.canFlag);
      await client.selectWirePath(folderId);
      await client.uidStore(MessageSequence.fromId(_uidInt(uid), isUid: true), [MessageFlags.flagged],
          action: isFlagged ? StoreAction.add : StoreAction.remove, silent: true);
    });
  }

  // ═══════ «НА КОНТРОЛЕ» И «ПОЗЖЕ» НА СЕРВЕРЕ (13.11.2026) ═══════
  // Два постоянных ключевых слова IMAP на письме (решение владельца: без
  // дат, без служебных писем и папок; в Gmail — два ярлыка). Сроки —
  // на устройстве (mark_sync_service.dart).

  static const kwControl = r'$OgnControl';
  static const kwLater = r'$OgnLater';

  /// Отметки из флагов письма: 1 — «На контроле», 2 — «Позже».
  /// Дата письма в ленте (14.11.2026, замечание владельца: «перемешиваются
  /// данные по датам»). Раньше — заголовок Date: время, которое поставил
  /// отправитель (у рассылок — время подготовки, у части отправителей —
  /// неверные часы), а без него — время загрузки, и письмо уходило наверх
  /// как «сегодня». Gmail, Apple Mail, Outlook сортируют по времени прихода
  /// на сервер — INTERNALDATE. Пришло на 3+ дня позже своей даты — перенос
  /// или импорт ящика (INTERNALDATE — день переноса): тогда дата письма.
  static DateTime arrivalDate({DateTime? internal, DateTime? header}) {
    if (internal == null) return header ?? DateTime.now();
    if (header == null) return internal;
    if (internal.difference(header) > const Duration(days: 3)) return header;
    return internal;
  }

  static const _months = {
    'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
    'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  };
  static final _internalRe =
      RegExp(r'^\s*"?\s*(\d{1,2})-([A-Za-z]{3})-(\d{4}) (\d{1,2}):(\d{2}):(\d{2}) ([+-])(\d{2})(\d{2})"?\s*$');

  /// INTERNALDATE (RFC 3501): «14-Nov-2026 10:38:00 +0300» → момент (UTC).
  static DateTime? parseInternalDate(String? s) {
    final m = _internalRe.firstMatch(s ?? '');
    if (m == null) return null;
    final month = _months[m[2]!.toLowerCase()];
    if (month == null) return null;
    final local = DateTime.utc(int.parse(m[3]!), month, int.parse(m[1]!), int.parse(m[4]!), int.parse(m[5]!), int.parse(m[6]!));
    final offset = Duration(hours: int.parse(m[8]!), minutes: int.parse(m[9]!));
    return m[7] == '+' ? local.subtract(offset) : local.add(offset);
  }

  /// Время прихода писем [minUid]..[maxUid] папки (UID → момент) — разовое
  /// исправление дат писем, загруженных раньше (по заголовку, до 14.11.2026).
  Future<Map<int, DateTime>> arrivalDates(AccountModel account,
      {required String folderId, required int minUid, required int maxUid}) {
    return _withClient(account, (client) async {
      await client.selectWirePath(folderId);
      final r = await client.uidFetchMessages(
          MessageSequence.fromRange(minUid, maxUid, isUidSequence: true), '(UID INTERNALDATE)');
      return {
        for (final m in r.messages)
          if (m.uid != null)
            m.uid!: ?parseInternalDate(m.internalDate),
      };
    }, limit: const Duration(seconds: 60));
  }

  static int marksOf(List<String>? flags) {
    if (flags == null) return 0;
    var m = 0;
    for (final f in flags) {
      final l = f.toLowerCase();
      if (l == kwControl.toLowerCase()) m |= 1;
      if (l == kwLater.toLowerCase()) m |= 2;
    }
    return m;
  }

  /// Поставить или снять отметки на письме. false — сервер не хранит свои
  /// ключевые слова (в PERMANENTFLAGS нет «\*»): отметки остаются на
  /// устройстве.
  Future<bool> setMarks(AccountModel account,
      {required String folderId, required String uid, bool? control, bool? later}) {
    return _withClient(account, (client) async {
      final box = await client.selectWirePath(folderId);
      final perm = box.permanentMessageFlags;
      if (perm.isNotEmpty && !perm.contains(r'\*')) return false;
      final seq = MessageSequence.fromId(_uidInt(uid), isUid: true);
      final add = [if (control == true) kwControl, if (later == true) kwLater];
      final remove = [if (control == false) kwControl, if (later == false) kwLater];
      if (add.isNotEmpty) await client.uidStore(seq, add, action: StoreAction.add, silent: true);
      if (remove.isNotEmpty) await client.uidStore(seq, remove, action: StoreAction.remove, silent: true);
      return true;
    });
  }

  /// Колбэк после успешного переноса: (аккаунт, старый id, папка, новый id|null).
  Future<void> Function(String accountId, String oldId, String toFolderId, String? newId)? onMoved;

  Future<void> moveEmail(AccountModel account, {required String fromFolderId, required String toFolderId, required String uid}) async {
    // Новый id письма («папка:UID»), если сервер его сообщил (UIDPLUS,
    // COPYUID). Локальная переменная, а не поле: переносы в разных ящиках
    // идут параллельно и не должны путать id друг друга.
    String? newId;
    await _withClient(account, (client) async {
      await _need(account, client, fromFolderId, 'remove', (r) => r.canRemove);
      await _need(account, client, toFolderId, 'insert', (r) => r.canInsert);
      await client.selectWirePath(fromFolderId);
      final seq = MessageSequence.fromId(_uidInt(uid), isUid: true);
      final target = client.wireMailbox(toFolderId);
      GenericImapResult res;
      if (client.serverInfo.supportsMove) {
        res = await client.uidMove(seq, targetMailbox: target);
      } else {
        // Сервер без MOVE: копия + пометка на удаление + удаление только ЭТОГО
        // письма (UID EXPUNGE), а не всех помеченных в папке.
        res = await client.uidCopy(seq, targetMailbox: target);
        await client.uidStore(seq, [MessageFlags.deleted], action: StoreAction.add, silent: true);
        await _expungeOnly(client, seq);
      }
      try {
        final newUid = res.responseCodeCopyUid?.targetSequence.toList().firstOrNull;
        if (newUid != null) newId = '$toFolderId:$newUid';
      } catch (_) {}
    });
    await onMoved?.call(account.id, uid, toFolderId, newId);
  }

  /// Путь корзины аккаунта (из LIST, special-use \Trash).
  final Map<String, String> _trashPath = {};

  /// Удалить письмо. [hard] = false (по умолчанию) — в Корзину, как у EWS и
  /// ActiveSync; безвозвратно — только из самой Корзины или по [hard].
  /// Раньше IMAP всегда удалял безвозвратно (\Deleted + EXPUNGE).
  Future<void> deleteEmail(AccountModel account, {required String folderId, required String uid, bool hard = false}) async {
    var trash = _trashPath[account.id];
    if (!hard && trash == null) {
      trash = await _withClient(account, (client) async {
        final boxes = await client.listMailboxes(recursive: true);
        return boxes.where((b) => b.isTrash).firstOrNull?.encodedPath;
      });
      if (trash != null) _trashPath[account.id] = trash;
    }
    if (!hard && trash != null && trash != folderId) {
      await moveEmail(account, fromFolderId: folderId, toFolderId: trash, uid: uid);
      return;
    }
    await _withClient(account, (client) async {
      await _need(account, client, folderId, 'remove', (r) => r.canRemove);
      await client.selectWirePath(folderId);
      final seq = MessageSequence.fromId(_uidInt(uid), isUid: true);
      if (hard && await _gmailPurge(account, client, seq, folderId)) return;
      await client.uidStore(seq, [MessageFlags.deleted], action: StoreAction.add, silent: true);
      await _expungeOnly(client, seq);
    });
  }

  /// Gmail: \Deleted + EXPUNGE вне «Корзины» письмо не стирает — Gmail
  /// делает то, что задано в настройках IMAP ящика: по умолчанию оставляет
  /// во «Всей почте», а с «Переместить в корзину» — в «Корзине». Прежние
  /// копии черновика (новая версия выгружается каждые 30 секунд правки)
  /// так копились в «Корзине» (замечание владельца 19.12.2026). Безвозвратно
  /// Gmail стирает только в самой «Корзине»: переносим туда и стираем там.
  /// false — не Gmail (или нечем так удалить): удаление — обычным путём.
  /// Папка [from] уже открыта.
  Future<bool> _gmailPurge(AccountModel account, ImapClient client, MessageSequence seq, String from) async {
    final info = client.serverInfo;
    if (!info.supports('X-GM-EXT-1') || !info.supportsMove || !info.supportsUidPlus) return false;
    var trash = _trashPath[account.id];
    if (trash == null) {
      final boxes = await client.listMailboxes(recursive: true);
      trash = boxes.where((b) => b.isTrash).firstOrNull?.encodedPath;
      if (trash != null) _trashPath[account.id] = trash;
    }
    if (trash == null || trash == from) return false;
    final res = await client.uidMove(seq, targetMailbox: client.wireMailbox(trash));
    final moved = res.responseCodeCopyUid?.targetSequence;
    // Номера в «Корзине» сервер не назвал — письмо там, Gmail сотрёт его
    // сам через 30 дней.
    if (moved == null || moved.isEmpty) return true;
    await client.selectWirePath(trash);
    await client.uidStore(moved, [MessageFlags.deleted], action: StoreAction.add, silent: true);
    await client.uidExpunge(moved);
    return true;
  }

  /// Стереть помеченные письма [seq], не трогая остальные. Без UIDPLUS
  /// команда EXPUNGE стёрла бы ВСЕ письма папки с флагом \Deleted — в том
  /// числе помеченные другой почтовой программой (Thunderbird так «удаляет»
  /// без стирания, и человек может их ещё восстановить). Поэтому: снимаем
  /// \Deleted с чужих помеченных, EXPUNGE, возвращаем флаг.
  Future<void> _expungeOnly(ImapClient client, MessageSequence seq) async {
    if (client.serverInfo.supportsUidPlus) {
      await client.uidExpunge(seq);
      return;
    }
    final mine = seq.toList().toSet();
    MessageSequence? others;
    try {
      final found = await client.uidSearchMessages(searchCriteria: 'DELETED');
      final ids = (found.matchingSequence?.toList() ?? const <int>[])
          .where((u) => !mine.contains(u))
          .toList();
      if (ids.isNotEmpty) {
        others = MessageSequence.fromIds(ids, isUid: true);
        await client.uidStore(others, [MessageFlags.deleted],
            action: StoreAction.remove, silent: true);
      }
    } catch (e) {
      // Не удалось узнать чужие помеченные — не рискуем: письмо остаётся
      // помеченным (сервер или другая программа сотрёт его позже).
      AppLogger.warning('IMAP: EXPUNGE пропущен (нет UIDPLUS, поиск не удался): $e');
      return;
    }
    try {
      await client.expunge();
    } finally {
      if (others != null) {
        try {
          await client.uidStore(others, [MessageFlags.deleted],
              action: StoreAction.add, silent: true);
        } catch (_) {}
      }
    }
  }

  // ════════════════════════ CLEANUP ════════════════════════

  // ════════════════════════ QUOTA (RFC 2087) ════════════════════════

  /// Квота ящика на сервере. null — сервер не поддерживает QUOTA,
  /// лимит не объявлен, или запрос не удался (не критично — не мешаем работе).
  Future<MailQuota?> getServerQuota(AccountModel account) async {
    // Последовательно на аккаунт: SELECT+операция не должны перемешаться
    // с параллельным запросом к другой папке (см. _withAccountLock).
    return _withClient(account, (client) async {
    try {
      if (!client.serverInfo.supports('QUOTA')) {
        AppLogger.info('IMAP QUOTA: сервер не поддерживает (${account.email})');
        return null;
      }
      // GETQUOTAROOT отдаёт и имена root-ов, и сами квоты — одним запросом.
      final rootResult = await client.getQuotaRoot(mailboxName: 'INBOX');
      for (final entry in rootResult.quotaRoots.entries) {
        final q = _quotaFrom(entry.value, entry.key);
        if (q != null) return q;
      }
      // Некоторые серверы возвращают только имена root-ов — добираем GETQUOTA.
      for (final rootName in rootResult.rootNames) {
        final qr = await client.getQuota(
          quotaRoot: rootName.isEmpty ? '""' : rootName,
        );
        final q = _quotaFrom(qr, rootName);
        if (q != null) return q;
      }
      AppLogger.info('IMAP QUOTA: сервер не объявил лимит STORAGE');
      return null;
    } catch (e) {
      AppLogger.warning('IMAP QUOTA: не удалось получить — $e');
      return null;
    }
  });
  }

  /// Достать лимит STORAGE из ответа. Значения приходят в КИЛОБАЙТАХ.
  MailQuota? _quotaFrom(QuotaResult qr, String? rootName) {
    for (final limit in qr.resourceLimits) {
      if (limit.name.toUpperCase() != 'STORAGE') continue;
      final usedKb = limit.currentUsage;
      if (usedKb == null) continue;
      final limitKb = limit.usageLimit;
      return MailQuota(
        usedBytes: usedKb * 1024,
        limitBytes: (limitKb != null && limitKb > 0) ? limitKb * 1024 : null,
        rootName: qr.rootName ?? rootName,
      );
    }
    return null;
  }

  /// Сеть сменилась (Wi-Fi ↔ мобильная, VPN): соединения синхронизации
  /// привязаны к прежнему адресу и молча умирают — команда ждала ответа до
  /// тайм-аута (2.6.8, журнал владельца 21.11.2026: этап «папка Notes» —
  /// 185 с после двух смен сети). Закрываем их сразу: идущая команда
  /// заканчивается ошибкой, следующая открывает новое соединение.
  void dropConnections({String reason = ''}) {
    if (_imapClients.isEmpty && _smtpClients.isEmpty && _downloadClients.isEmpty) return;
    AppLogger.info('IMAP: соединения закрыты${reason.isEmpty ? '' : ' — $reason'} '
        '(IMAP ${_imapClients.length}, вложения ${_downloadClients.length}, SMTP ${_smtpClients.length})');
    // Идущие команды (синхронизация, скачивание вложения) сразу получают
    // обрыв и повторяются на новом соединении — уже в новой сети (2.7.2).
    for (final client in _imapClients.values) {
      _close(client, reason.isEmpty ? 'закрыто' : reason);
    }
    for (final id in [..._downloadClients.keys]) {
      _dropDownloadClient(id, reason.isEmpty ? 'закрыто' : reason);
    }
    for (final client in _smtpClients.values) {
      unawaited(client.disconnect().catchError((Object _) {}));
    }
    _imapClients.clear();
    _smtpClients.clear();
  }

  void dispose() {
    stopAllIdle(); // закрывает и отдельные idle-соединения
    for (final client in _imapClients.values) {
      _close(client, 'закрыто');
    }
    for (final id in [..._downloadClients.keys]) {
      _dropDownloadClient(id, 'закрыто');
    }
    for (final client in _smtpClients.values) {
      unawaited(client.disconnect().catchError((Object _) {}));
    }
    _imapClients.clear();
    _smtpClients.clear();
  }
}

/// Цепочка письма для базы: References и родитель из In-Reply-To в конце,
/// если его там нет (1.8.13). Так советует RFC 5322 для писем без References,
/// и часть программ пишет только In-Reply-To — без родителя письмо не
/// находило свою беседу (ThreadLinker), а ответ на него терял цепочку.
List<String>? imapReferenceIds(String? references, String? inReplyTo) {
  final ids = RegExp(r'<[^<>\s]+>').allMatches(references ?? '').map((m) => m.group(0)!).toList();
  final parent = RegExp(r'<[^<>\s]+>').firstMatch(inReplyTo ?? '')?.group(0);
  if (parent != null && !ids.contains(parent)) ids.add(parent);
  return ids.isEmpty ? null : ids;
}

/// Корень переписки для IMAP: ПЕРВЫЙ Message-ID из References (исходное
/// письмо цепочки), иначе In-Reply-To, иначе собственный Message-ID.
/// Раньше брался In-Reply-To — родитель, а не корень: в длинной переписке
/// каждый ответ попадал в свою «беседу» из двух писем.
String? imapConversationId(String? references, String? inReplyTo, String? messageId) {
  final ids = RegExp(r'<[^<>\s]+>').allMatches(references ?? '').map((m) => m.group(0)!).toList();
  if (ids.isNotEmpty) return ids.first;
  final r = inReplyTo?.trim();
  if (r != null && r.isNotEmpty) {
    final m = RegExp(r'<[^<>\s]+>').firstMatch(r);
    return m?.group(0) ?? r;
  }
  return messageId;
}

/// Что известно о папке IMAP между синхронизациями.
class ImapFolderState {
  final int uidValidity;
  final int minUid;
  final int maxUid;
  /// История загружена до начала папки или до среза периода синхронизации.
  final bool historyDone;
  /// Период синхронизации (дни), при котором история признана загруженной.
  final int syncDays;
  /// HIGHESTMODSEQ папки (CONDSTORE, RFC 7162) на момент SELECT прошлой
  /// синхронизации; null — сервер не поддерживает. Хранится вместе с
  /// UIDVALIDITY и окном UID одной записью: по отдельности они могли бы
  /// разойтись (1.9.x, просьба владельца 31.10.2026).
  final int? highestModSeq;
  /// Число писем (EXISTS) и UIDNEXT из того же SELECT: оба не изменились —
  /// писем не добавлялось и не удалялось, проверять удаления не нужно.
  final int? exists;
  final int? uidNext;
  /// Когда флаги и наличие писем последний раз сверялись по всему окну
  /// (секунды Unix). Быстрая синхронизация — не дольше суток подряд.
  final int? fullAt;
  const ImapFolderState({
    required this.uidValidity,
    required this.minUid,
    required this.maxUid,
    this.historyDone = false,
    this.syncDays = 0,
    this.highestModSeq,
    this.exists,
    this.uidNext,
    this.fullAt,
  });

  ImapFolderState copyWith({bool? historyDone, int? syncDays, int? minUid, int? fullAt}) => ImapFolderState(
        uidValidity: uidValidity,
        minUid: minUid ?? this.minUid,
        maxUid: maxUid,
        historyDone: historyDone ?? this.historyDone,
        syncDays: syncDays ?? this.syncDays,
        highestModSeq: highestModSeq,
        exists: exists,
        uidNext: uidNext,
        fullAt: fullAt ?? this.fullAt,
      );

  /// Изменения, которые на этот раз не применены (у писем есть локальные
  /// правки, ждущие отправки): следующая синхронизация начнёт с прежнего
  /// HIGHESTMODSEQ [previous] и заново проверит удаления.
  ImapFolderState heldBack(int? previous) => ImapFolderState(
        uidValidity: uidValidity,
        minUid: minUid,
        maxUid: maxUid,
        historyDone: historyDone,
        syncDays: syncDays,
        highestModSeq: previous,
        fullAt: fullAt,
      );

  Map<String, int> toJson() => {
        'v': uidValidity,
        'min': minUid,
        'max': maxUid,
        if (historyDone) 'd': 1,
        if (historyDone) 'days': syncDays,
        // Без CONDSTORE запись прежняя.
        'ms': ?highestModSeq,
        if (highestModSeq != null && exists != null) 'n': exists!,
        if (highestModSeq != null && uidNext != null) 'nx': uidNext!,
        if (highestModSeq != null && fullAt != null) 'f': fullAt!,
      };
  static ImapFolderState? fromJson(String? s) {
    if (s == null || s.isEmpty) return null;
    try {
      final m = jsonDecode(s) as Map<String, dynamic>;
      return ImapFolderState(
        uidValidity: m['v'] as int,
        minUid: m['min'] as int,
        maxUid: m['max'] as int,
        historyDone: m['d'] == 1,
        syncDays: (m['days'] as int?) ?? 0,
        highestModSeq: m['ms'] as int?,
        exists: m['n'] as int?,
        uidNext: m['nx'] as int?,
        fullAt: m['f'] as int?,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Событие push IMAP ([ImapService.startIdle]).
class ImapPushEvent {
  const ImapPushEvent(this.folderId, this.count);

  /// Папка (путь как в LIST), в которой что-то изменилось.
  final String folderId;

  /// Число писем в папке (EXISTS) или один из кодов ниже.
  final int count;

  /// Письмо удалено (EXPUNGE).
  static const expunged = -1;

  /// Соединение восстановлено — синхронизировать пропущенное.
  static const reconnected = -2;

  /// Изменение по NOTIFY: письма или флаги в папке (1.9.x).
  static const changed = -3;

  @override
  String toString() => 'ImapPushEvent($folderId, $count)';
}

/// Отметки новых писем, найденные при разборе (ключевые слова
/// $OgnControl, $OgnLater): синхронизация забирает их после сохранения.
class ImapMarkHints {
  static final _m = <String, Map<String, int>>{};

  static void add(String accountId, String emailId, int marks) {
    final a = _m.putIfAbsent(accountId, () => {});
    a[emailId] = marks;
    if (a.length > 2000) a.remove(a.keys.first);
  }

  static Map<String, int> take(String accountId) => _m.remove(accountId) ?? const {};
}

/// Изменения папки IMAP за один проход.
class ImapFolderDelta {
  /// Новые письма и догруженная история (с флагами).
  final List<EmailModel> added;
  /// Из них — догруженная история (письма старше загруженных ранее).
  final List<EmailModel> backfilled;
  /// UID → флаги писем, которые уже были в приложении.
  final Map<int, ({bool read, bool flagged, int marks})> flags;
  /// UID, которые есть на сервере в проверенном диапазоне.
  final Set<int> present;
  final ImapFolderState state;
  /// Диапазон UID, в котором отсутствие письма означает удаление на сервере.
  final int? checkedFrom;
  final int? checkedTo;
  /// Первая загрузка или смена UIDVALIDITY: прежние письма папки недействительны.
  final bool reset;
  final bool empty;
  /// Загружена вся папка — догружать историю больше нечего. Раньше пустые
  /// папки (Черновики, Спам, Notes) после каждого прохода снова считались
  /// «первой загрузкой», и продолжение крутилось до лимита в 40 шагов.
  final bool complete;
  /// UID, удалённые на сервере с прошлой синхронизации (QRESYNC: ответ
  /// VANISHED). null — сервер их не сообщает, удаления видны по [present].
  final Set<int>? vanished;
  /// Быстрая синхронизация (CONDSTORE/QRESYNC): в [flags] только письма,
  /// флаги которых изменились.
  final bool fast;

  const ImapFolderDelta({
    required this.added,
    this.backfilled = const [],
    required this.flags,
    required this.present,
    required this.state,
    this.checkedFrom,
    this.checkedTo,
    required this.reset,
    this.empty = false,
    this.complete = false,
    this.vanished,
    this.fast = false,
  });
}

/// Заголовки цепочки ответа. [chain] — Message-ID родителя или вся цепочка
/// «References родителя + его Message-ID» через пробел. In-Reply-To —
/// последний id, References — вся цепочка (первый и последние 19, как
/// советует RFC 5322). Раньше в References был только родитель, и почтовые
/// программы собирали длинную переписку в несколько бесед.
({String inReplyTo, String references})? replyThreadHeaders(String? chain) {
  final raw = chain?.trim() ?? '';
  if (raw.isEmpty) return null;
  var ids = RegExp(r'<[^<>\s]+>').allMatches(raw).map((m) => m.group(0)!).toList();
  if (ids.isEmpty) ids = [raw.startsWith('<') ? raw : '<$raw>'];
  final seen = <String>{};
  ids = [for (final i in ids) if (seen.add(i)) i];
  if (ids.length > 20) ids = [ids.first, ...ids.sublist(ids.length - 19)];
  return (inReplyTo: ids.last, references: ids.join(' '));
}

/// Адрес для заголовка письма с именем по RFC 2047: кириллица — словами
/// «=?UTF-8?B?…?=», каждое не длиннее 75 знаков и только из целых символов.
/// enough_mail кодировал длинное имя так, что при переносе строки слово
/// разрывалось посреди символа, и получатели видели «Рябинин Ол?=В 5г».
String rfc2047Address(String? name, String email) {
  final n = (name ?? '').trim();
  if (n.isEmpty || n == email) return email;
  if (RegExp(r'^[\x20-\x7E]*$').hasMatch(n)) {
    return '"${n.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}" <$email>';
  }
  final words = <String>[];
  final buf = StringBuffer();
  var bytes = 0;
  for (final r in n.runes) {
    final ch = String.fromCharCode(r);
    final len = utf8.encode(ch).length;
    if (bytes + len > 39 && buf.isNotEmpty) {
      words.add('=?UTF-8?B?${base64.encode(utf8.encode(buf.toString()))}?=');
      buf.clear();
      bytes = 0;
    }
    buf.write(ch);
    bytes += len;
  }
  if (buf.isNotEmpty) words.add('=?UTF-8?B?${base64.encode(utf8.encode(buf.toString()))}?=');
  return '${words.join(' ')} <$email>';
}

/// Заголовки From/To/Cc письма — нашим кодированием имён (см. [rfc2047Address]).
void applyAddressHeaders(MimeMessage message,
    {required String fromName, required String fromEmail,
    List<({String? name, String email})> to = const [],
    List<({String? name, String email})> cc = const []}) {
  message.setHeader('From', rfc2047Address(fromName, fromEmail));
  if (to.isNotEmpty) message.setHeader('To', to.map((a) => rfc2047Address(a.name, a.email)).join(', '));
  if (cc.isNotEmpty) message.setHeader('Cc', cc.map((a) => rfc2047Address(a.name, a.email)).join(', '));
}

/// Варианты критериев IMAP SEARCH для строки [q] (кавычки и переводы строки
/// уже убраны). ASCII — в кавычках. Не-ASCII — литералом `{N}` + CHARSET
/// UTF-8; запасной вариант — в кавычках с CHARSET (часть серверов принимает
/// 8-битный текст и так). Первый принятый сервером вариант используется для
/// остальных папок.
List<String> imapSearchVariants(String q, {required bool gmail}) {
  final ascii = q.codeUnits.every((c) => c < 128);
  if (ascii) {
    return [gmail ? 'X-GM-RAW "$q"' : 'OR OR SUBJECT "$q" FROM "$q" TO "$q"'];
  }
  final lit = '{${utf8.encode(q).length}}\n$q';
  final literal = gmail
      ? 'CHARSET UTF-8 X-GM-RAW $lit'
      : 'CHARSET UTF-8 OR OR SUBJECT $lit FROM $lit TO $lit';
  final quoted = gmail
      ? 'CHARSET UTF-8 X-GM-RAW "$q"'
      : 'CHARSET UTF-8 OR OR SUBJECT "$q" FROM "$q" TO "$q"';
  return [literal, quoted];
}

/// Поиск по отправителю и получателям (05.12.2026): FROM, (TO или CC) и,
/// если есть, TEXT; Gmail — X-GM-RAW с from:/to:/cc:. Не латиница —
/// литералами с CHARSET UTF-8 и запасной вариант в кавычках, как у
/// [imapSearchVariants].
List<String> imapScopedVariants(MailSearchQuery sq, {required bool gmail}) {
  String clean(String v) => v.replaceAll(RegExp(r'["\\\r\n]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  String build(String Function(String v) arg) {
    if (gmail) return 'X-GM-RAW ${arg(clean(sq.toGmailRaw()))}';
    return [
      for (final f in sq.from) 'FROM ${arg(clean(f))}',
      for (final t in sq.to) 'OR TO ${arg(clean(t))} CC ${arg(clean(t))}',
      if (sq.text.isNotEmpty) 'TEXT ${arg(clean(sq.text))}',
    ].join(' ');
  }

  final words = [...sq.from, ...sq.to, sq.text, if (gmail) sq.toGmailRaw()];
  final ascii = words.every((w) => w.codeUnits.every((c) => c < 128));
  String quoted(String v) => '"$v"';
  if (ascii) return [build(quoted)];
  String literal(String v) => '{${utf8.encode(v).length}}\n$v';
  return ['CHARSET UTF-8 ${build(literal)}', 'CHARSET UTF-8 ${build(quoted)}'];
}

/// Раскодировать часть письма (base64, quoted-printable); от 256 КБ — в
/// отдельном изоляте, чтобы не замирал интерфейс.
Future<Uint8List?> _decodeOffThread({String? text, Uint8List? bytes, required String encoding}) {
  Uint8List? work() =>
      MailCodec.decodeBinary(text ?? latin1.decode(bytes ?? Uint8List(0), allowInvalid: true), encoding);
  final size = text?.length ?? bytes?.length ?? 0;
  if (size < 256 * 1024) return Future.value(work());
  return Isolate.run(work);
}

/// Начатый поиск на сервере IMAP ([ImapService.searchMailboxPage]).
class _ImapSearchCursor {
  _ImapSearchCursor(this.key, this.boxes);
  final String key;
  final List<_ImapBoxCursor> boxes;
}

/// Папка начатого поиска: найденные UID (новые первыми), сколько из них
/// уже запрошено и загруженные, но ещё не отданные письма.
class _ImapBoxCursor {
  _ImapBoxCursor(this.box, this.uids);
  final Mailbox box;
  final List<int> uids;
  int next = 0;
  final List<EmailModel> buf = [];
}

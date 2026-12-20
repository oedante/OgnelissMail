// Ответ и пересылка силами сервера через «Исходящие» (журнал владельца
// 20.12.2026: пересылка письма с мегабайтным файлом скачала его — дважды —
// и отправила обратно; серверная пересылка с 26.11.2026 не вызывалась, а из
// окна письма её не было с 2.5.4). Теперь редактор решает, можно ли отдать
// письмо серверу, а очередь пробует сервер до скачивания вложений:
//  · сервер переслал — вложения не качаются, обычной отправки нет;
//  · сервер отказал — обычная отправка с файлами и цитатой;
//  · временный сбой — повтор тем же путём, без скачивания.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/server_send_rules.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/services/mail/transport/mail_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
}

class _Transport implements MailTransport {
  final sent = <({String subject, String bodyHtml, int files})>[];

  @override
  Future<bool> send(
    AccountModel account, {
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? inReplyTo,
    bool saveSentCopy = true,
    List<({String name, String? contentType, Uint8List bytes})> attachments = const [],
    String importance = 'Normal',
    String sensitivity = 'Normal',
    String? clientId,
    EmailAddress? from,
    bool requestDeliveryReport = false,
    bool requestReadReceipt = false,
  }) async {
    sent.add((subject: subject, bodyHtml: bodyHtml, files: attachments.length));
    return true;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Factory extends MailTransportFactory {
  _Factory(super.ref, this.transport);
  final MailTransport transport;
  @override
  MailTransport forAccount(AccountModel account) => transport;
}

/// Сервер Exchange без сети: отвечает, как скажет тест, и считает вызовы.
class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs) : super(SecureStorageService(), prefs);

  final forwards = <({String itemId, String folderId, String body, String? header, String? clientId, int bcc})>[];
  final replies = <({String itemId, bool all})>[];
  var downloads = 0;

  /// Ответ сервера: true — переслал, false — не может, исключение — сбой.
  FutureOr<bool> Function() answer = () => true;

  /// Задержать скачивание вложения, пока не завершат.
  Completer<void>? holdDownload;

  @override
  Future<bool> forwardOnServer(
    AccountModel account, {
    required String itemId,
    String? changeKey,
    required String folderId,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    List<EmailAddress> bcc = const [],
    required String subject,
    required String bodyHtml,
    String? clientId,
    String sensitivity = 'Normal',
    String importance = 'Normal',
    String? easQuoteHeader,
    bool rethrowErrors = false,
  }) async {
    expect(rethrowErrors, isTrue, reason: 'очереди нужен сбой исключением, чтобы отличить его от отказа');
    forwards.add((
      itemId: itemId,
      folderId: folderId,
      body: bodyHtml,
      header: easQuoteHeader,
      clientId: clientId,
      bcc: bcc.length,
    ));
    return answer();
  }

  @override
  Future<bool> replyOnServer(
    AccountModel account, {
    required String itemId,
    required String folderId,
    required List<EmailAddress> to,
    List<EmailAddress> cc = const [],
    required String subject,
    required String bodyHtml,
    String? clientId,
    String sensitivity = 'Normal',
    bool replyAll = false,
    String? easQuoteHeader,
    String importance = 'Normal',
    bool rethrowErrors = false,
  }) async {
    replies.add((itemId: itemId, all: replyAll));
    return answer();
  }

  @override
  Future<Uint8List> getAttachmentBytes(AccountModel account, String attachmentId,
      {String? emailId, bool waitForNetwork = false}) async {
    downloads++;
    await holdDownload?.future;
    return Uint8List.fromList(List.filled(1000, 7));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late ProviderContainer c;
  late _Transport transport;
  late _Engine engine;

  Future<void> start() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    final account = AccountModel(
      id: 'a1',
      type: AccountType.activesync,
      email: 'me@corp.example',
      displayName: 'Me',
      username: 'me@corp.example',
      createdAt: DateTime(2026),
    );
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: AccountType.activesync.index,
        email: 'me@corp.example',
        displayName: 'Me',
        username: 'me',
        createdAt: DateTime(2026)));
    transport = _Transport();
    engine = _Engine(prefs);
    late _Accounts accounts;
    c = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [account])),
      mailTransportFactoryProvider.overrideWith((ref) => _Factory(ref, transport)),
      mailEngineServiceProvider.overrideWithValue(engine),
    ]);
    c.read(accountsProvider);
    await accounts.loaded;
    accounts.put();
  }

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  const forward = ServerSend(
    reply: false,
    itemId: 'eas_5:12',
    folderId: 'eas_5',
    bodyHtml: '<div>Посмотрите, пожалуйста</div>',
    quoteHeader: '<hr><b>От:</b> Коллега',
    clientId: 'fdraft-1',
  );

  /// Пересылка с отменой: в письме — цитата и не скачанный файл оригинала.
  Future<String> queueForward({ServerSend? server = forward}) =>
      c.read(offlineSendProvider).scheduleUndoSend(
            accountId: 'a1',
            fromEmail: 'me@corp.example',
            to: const [EmailAddress(email: 'boss@corp.example')],
            bcc: const [EmailAddress(email: 'archive@corp.example')],
            subject: 'FW: Отчёт',
            bodyHtml: '<div>Посмотрите, пожалуйста</div><div><br></div><hr>Цитата',
            window: Duration.zero,
            remoteAttachments: const [
              (accountId: 'a1', emailId: 'eas_5:12', attachmentId: 'att1', name: 'Отчёт.xlsx', contentType: null),
            ],
            server: server,
          );

  Future<SyncQueueData?> queued() => db.select(db.syncQueue).getSingleOrNull();

  test('сервер переслал — файл не скачан, обычной отправки нет', () async {
    await start();
    final outboxId = await queueForward();
    expect(await c.read(offlineSendProvider).processQueue('a1'), 1);
    expect(engine.forwards, hasLength(1));
    final f = engine.forwards.single;
    expect(f.itemId, 'eas_5:12');
    expect(f.folderId, 'eas_5');
    expect(f.body, '<div>Посмотрите, пожалуйста</div>', reason: 'только новый текст: оригинал добавит сервер');
    expect(f.header, contains('От:'), reason: 'шапка цитаты для ActiveSync');
    expect(f.clientId, 'fdraft-1');
    expect(f.bcc, 1, reason: 'скрытая копия не теряется');
    expect(engine.downloads, 0, reason: 'вложение осталось на сервере');
    expect(transport.sent, isEmpty);
    expect(await queued(), isNull, reason: 'запись очереди убрана');
    expect(await db.getEmailById(outboxId, accountId: 'a1'), isNull, reason: 'строка «Исходящих» убрана');
  });

  test('сервер отказал (Status) — обычная отправка в том же проходе', () async {
    await start();
    await queueForward();
    engine.answer = () => throw Exception('EAS SmartForward Status=150');
    expect(await c.read(offlineSendProvider).processQueue('a1'), 1);
    expect(engine.forwards, hasLength(1));
    expect(engine.downloads, 1, reason: 'файл оригинала скачан для обычной отправки');
    expect(transport.sent.single.files, 1);
    expect(transport.sent.single.bodyHtml, contains('Цитата'), reason: 'цитата — в самом письме');
    expect(await queued(), isNull);
  });

  test('сервер не умеет (false) — обычная отправка', () async {
    await start();
    await queueForward();
    engine.answer = () => false;
    expect(await c.read(offlineSendProvider).processQueue('a1'), 1);
    expect(engine.forwards, hasLength(1));
    expect(transport.sent, hasLength(1));
    expect(engine.downloads, 1);
  });

  test('временный сбой — запись ждёт повтора тем же путём, без скачивания', () async {
    await start();
    await queueForward();
    engine.answer = () => throw Exception('EAS SmartForward: HTTP 0 (письмо не отправлено)');
    expect(await c.read(offlineSendProvider).processQueue('a1'), 0);
    expect(engine.downloads, 0, reason: 'файл не качаем: сервер ещё может переслать сам');
    expect(transport.sent, isEmpty);
    final r = (await queued())!;
    expect(r.operationType, 'send_email');
    expect(r.retryCount, 1);
    expect(jsonDecode(r.payloadJson)['server'], isNotNull, reason: 'следующая попытка — снова сервером');
  });

  test('таймаут ActiveSync — повтор тем же путём (ClientId защищает от дубля)', () async {
    await start();
    await queueForward();
    engine.answer = () => throw TimeoutException('SmartForward');
    expect(await c.read(offlineSendProvider).processQueue('a1'), 0);
    final r = (await queued())!;
    expect(r.operationType, 'send_email');
    expect(jsonDecode(r.payloadJson)['server'], isNotNull);
    expect(transport.sent, isEmpty);
  });

  test('без решения редактора — обычная отправка, сервер не спрашиваем', () async {
    await start();
    await queueForward(server: null);
    expect(await c.read(offlineSendProvider).processQueue('a1'), 1);
    expect(engine.forwards, isEmpty);
    expect(engine.downloads, 1);
    expect(transport.sent, hasLength(1));
  });

  test('два прохода разом — вложение скачивается один раз', () async {
    await start();
    await queueForward(server: null);
    final service = c.read(offlineSendProvider);
    engine.holdDownload = Completer<void>();
    final first = service.processQueue('a1');
    while (engine.downloads == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(await service.processQueue('a1'), 0, reason: 'запись уже разбирает первый проход');
    engine.holdDownload!.complete();
    expect(await first, 1);
    expect(engine.downloads, 1, reason: 'раньше файл качали оба прохода');
    expect(transport.sent, hasLength(1));
  });

  test('ответ сервером: «ответить всем» доходит до сервера', () async {
    await start();
    await c.read(offlineSendProvider).scheduleUndoSend(
          accountId: 'a1',
          fromEmail: 'me@corp.example',
          to: const [EmailAddress(email: 'boss@corp.example')],
          subject: 'RE: План',
          bodyHtml: '<div>Согласен</div><hr>Цитата',
          window: Duration.zero,
          server: const ServerSend(
              reply: true, itemId: 'eas_5:13', folderId: 'eas_5', bodyHtml: '<div>Согласен</div>', replyAll: true),
        );
    expect(await c.read(offlineSendProvider).processQueue('a1'), 1);
    expect(engine.replies.single.itemId, 'eas_5:13');
    expect(engine.replies.single.all, isTrue);
    expect(transport.sent, isEmpty);
  });

  test('ServerSend: запись очереди читается обратно', () {
    const s = ServerSend(
        reply: true,
        itemId: 'i',
        folderId: 'f',
        bodyHtml: '<p>x</p>',
        quoteHeader: 'h',
        replyAll: true,
        clientId: 'r1');
    final back = ServerSend.fromJson(jsonDecode(jsonEncode(s.toJson())))!;
    expect(back.reply, isTrue);
    expect(back.itemId, 'i');
    expect(back.folderId, 'f');
    expect(back.bodyHtml, '<p>x</p>');
    expect(back.quoteHeader, 'h');
    expect(back.replyAll, isTrue);
    expect(back.clientId, 'r1');
    expect(ServerSend.fromJson(null), isNull);
    expect(ServerSend.fromJson({'kind': 'forward'}), isNull, reason: 'неполная запись — обычная отправка');
  });

  group('когда редактор отдаёт письмо серверу', () {
    String? why({
      bool reply = false,
      bool ews = false,
      String body = '<div>Текст</div>',
      bool hasQuote = true,
      bool quoteChanged = false,
      bool smime = false,
      bool otherFrom = false,
      bool receipts = false,
      bool sameAccount = true,
      bool fromSearch = false,
      List<String> files = const ['a.pdf', 'b.xlsx'],
      List<String> originalFiles = const ['b.xlsx', 'a.pdf'],
      bool bcc = false,
      bool recipientsChanged = false,
    }) =>
        serverSendBlocker(
          reply: reply,
          ews: ews,
          body: body,
          hasQuote: hasQuote,
          quoteChanged: quoteChanged,
          smime: smime,
          otherFrom: otherFrom,
          receipts: receipts,
          sameAccount: sameAccount,
          fromSearch: fromSearch,
          files: files,
          originalFiles: originalFiles,
          bcc: bcc,
          recipientsChanged: recipientsChanged,
        );

    test('пересылка без изменений — сервером (и с не скачанными файлами)', () {
      expect(why(), isNull);
      expect(why(files: const [], originalFiles: const []), isNull, reason: 'и без вложений: оригинал добавит сервер');
    });

    test('пересылка: изменённый набор файлов, правленая цитата, картинки — нет', () {
      expect(why(files: const ['a.pdf']), isNotNull, reason: 'файл убрали');
      expect(why(files: const ['a.pdf', 'b.xlsx', 'c.png']), isNotNull, reason: 'файл добавили');
      expect(why(quoteChanged: true), isNotNull);
      expect(why(body: '<div><img src="data:image/png;base64,AAAA"></div>'), isNotNull);
      expect(why(body: "<img alt='x' src='cid:img1'>"), isNotNull);
      expect(why(smime: true), isNotNull);
      expect(why(otherFrom: true), isNotNull);
      expect(why(receipts: true), isNotNull);
      expect(why(sameAccount: false), isNotNull);
      expect(why(fromSearch: true), isNotNull);
      expect(why(hasQuote: false, originalFiles: const [], files: const []), isNotNull,
          reason: 'простой редактор без файлов: цитата ушла бы дважды');
      expect(why(hasQuote: false), isNull, reason: 'ради вложений повтор цитаты терпим');
    });

    test('ответ: без своих файлов и скрытой копии; EWS — с теми же получателями', () {
      expect(why(reply: true, files: const []), isNull);
      expect(why(reply: true, files: const ['a.pdf']), isNotNull, reason: '«Ответить с вложениями»');
      expect(why(reply: true, files: const [], bcc: true), isNotNull);
      expect(why(reply: true, files: const [], hasQuote: false), isNotNull);
      expect(why(reply: true, files: const [], recipientsChanged: true), isNull,
          reason: 'ActiveSync: получатели — из нашего письма');
      expect(why(reply: true, ews: true, files: const [], recipientsChanged: true), isNotNull,
          reason: 'EWS выбирает получателей сам');
    });

    test('картинки в тексте узнаются', () {
      expect(hasInlineImages('<p><IMG SRC="cid:x"></p>'), isTrue);
      expect(hasInlineImages('<img src="https://corp.example/logo.png">'), isFalse);
    });
  });
}

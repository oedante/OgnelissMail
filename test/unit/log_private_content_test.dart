// Журнал отправляют в поддержку, поэтому содержимого переписки в нём нет: ни
// темы, ни текста, ни названия встречи или задачи, ни имени человека или
// вложения, ни поискового запроса. Вместо них — длина, вид файла, номер
// записи очереди (AppLogger.chars, AppLogger.file).
//
// Две проверки: исходный код (что подставляется в вызовы журнала) и сам путь
// отправки — с контрольными строками, которых в журнале быть не должно.

import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/logging/app_logger.dart';
import 'package:ogneliss/core/network/connectivity_service.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/offline_send_service.dart';
import 'package:ogneliss/services/mail/transport/mail_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────── исходный код ───────────────────────────

/// Вызов журнала: приложения или движка (`log.info(_t, …)`).
final _call = RegExp(r'\b(?:AppLogger|log|_log)\.(?:debug|info|warning|warn|error)\s*\(');

/// Содержимое целиком — под любым именем переменной или поля.
final _content = RegExp(r'\b(?:subject|title|query|commonName|fileName|bodyHtml|bodyPlain|bodyPreview|preview|'
    r'snippet|replyText|inputText)\b(?!\s*\??\.\s*(?:length|isEmpty|isNotEmpty)\b)(?!\s*[=!]=)(?!\s*:)');

/// Имя вложения, контакта, встречи: `.name` бывает и у перечислений, поэтому
/// только у переменных, которыми в коде зовут файлы и людей.
final _named = RegExp(r'\b(?:att|attachment|chosen|picked|contact|person|event|task|note|f|file)\.'
    r'(?:name|displayName|path)\b(?!\s*\??\.\s*(?:length|isEmpty|isNotEmpty)\b)');

/// `name` в «кавычках» — это уже чьё-то название, а не код.
final _quotedName = RegExp(r'«\$(?:\{(?:\w+\.)*name\}|name\b)»');

/// Проверено глазами: это не содержимое переписки.
const _allowed = <String>{
  // Названия папок, этапов проверки ящика и языковых моделей.
  'lib/services/sync/sync_service.dart|f.displayName',
  'lib/services/archive/archive_runner.dart|f.displayName',
  'lib/services/mail/imap/imap_service.dart|«\${sent.name}»',
  'lib/services/mail/imap/imap_service.dart|«\$name»',
  'lib/services/sync/sync_service.dart|«\$name»',
  'lib/services/sync/sync_service.dart|«\${cur.name}»',
  'lib/services/mail/sieve/sieve_service.dart|«\$name»',
  // Имена удостоверяющих центров и файлов самого архива, имена параметров
  // окна; есть ли в ссылке тема — «есть» или «нет».
  'lib/core/security/trusted_ca_store.dart|commonName',
  'lib/services/archive/archive_vault.dart|f.path',
  'lib/main.dart|query',
  'lib/services/integration/mailto_service.dart|subject',
};

/// Аргументы вызовов журнала в [code].
Iterable<String> _args(String code) sync* {
  for (final m in _call.allMatches(code)) {
    var depth = 1, i = m.end;
    while (i < code.length && depth > 0) {
      final c = code[i++];
      if ('([{'.contains(c)) depth++;
      if (')]}'.contains(c)) depth--;
    }
    yield code.substring(m.end, i - 1);
  }
}

/// Что подставляется в строку: `$имя` и `${выражение}`.
Iterable<String> _interpolations(String s) sync* {
  for (final m in RegExp(r'\$(?:(\w+)|\{)').allMatches(s)) {
    if (m.group(1) != null) {
      yield m.group(1)!;
      continue;
    }
    var depth = 1, i = m.end;
    while (i < s.length && depth > 0) {
      final c = s[i++];
      if (c == '{') depth++;
      if (c == '}') depth--;
    }
    yield s.substring(m.end, i - 1);
  }
}

/// Нарушения в [code]: содержимое в подстановках вызовов журнала.
List<String> leaks(String file, String code) {
  final out = <String>[];
  void add(String what) {
    if (!_allowed.contains('$file|$what')) out.add('$file: $what');
  }

  for (final a in _args(code)) {
    for (final m in _quotedName.allMatches(a)) {
      add(m.group(0)!);
    }
    for (final raw in _interpolations(a)) {
      // Длина и вид файла — можно; обычные строки внутри выражения — не код.
      final e = raw
          .replaceAll(RegExp(r'AppLogger\.(?:chars|file)\([^()]*\)'), '')
          .replaceAll(RegExp(r"'[^'$]*'"), "''")
          .replaceAll(RegExp(r'"[^"$]*"'), "''");
      for (final p in [_content, _named]) {
        for (final m in p.allMatches(e)) {
          add(m.group(0)!);
        }
      }
    }
  }
  return out;
}

// ─────────────────────────── путь отправки ───────────────────────────

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;
  void put() => state = list;
}

class _Transport implements MailTransport {
  Object? fail;
  var sent = 0;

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
    final f = fail;
    if (f != null) throw f;
    sent++;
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('в вызовы журнала не подставляется содержимое переписки', () {
    final found = <String>[];
    for (final root in ['lib', 'packages/mail_engine/lib']) {
      for (final f in Directory(root).listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart') || f.path.endsWith('.g.dart')) continue;
        final code = [
          for (final l in f.readAsLinesSync())
            if (!l.trimLeft().startsWith('//')) l,
        ].join('\n');
        found.addAll(leaks(f.path.replaceAll(r'\', '/'), code));
      }
    }
    expect(found, isEmpty, reason: 'Вместо содержимого — AppLogger.chars(…), AppLogger.file(…) или номер записи');
  });

  test('проверка узнаёт содержимое и пропускает безопасное', () {
    List<String> l(String code) => leaks('x.dart', code);
    expect(l(r"AppLogger.info('Email sent: $subject');"), hasLength(1));
    expect(l(r"AppLogger.info('Задача: ${task.title}');"), hasLength(1));
    expect(l(r"AppLogger.warning('Файл «${att.name}» не скачан: $e');"), isNotEmpty);
    expect(l('log.info(_t, \'GAL: "\$query" → \${out.length}\');'), hasLength(1));
    expect(l(r"AppLogger.info(ok ? 'Готово ($subject)' : 'Сбой');"), hasLength(1));
    expect(l(r"AppLogger.info('${n > 0 ? ', тема: $subject' : ''}');"), isNotEmpty);
    expect(l(r"AppLogger.info('Тема: ${AppLogger.chars(subject)}, ${AppLogger.file(att.name)}');"), isEmpty);
    expect(l(r"AppLogger.info('Тема ${subject.isEmpty ? 'нет' : 'есть'}, ${query.length}');"), isEmpty);
    expect(l(r"AppLogger.info('Режим ${mode.name}: ${e['title']}');"), isEmpty);
  });

  test('длина и вид файла — вместо строки и имени', () {
    expect(AppLogger.chars('Тайна'), '5 зн.');
    expect(AppLogger.chars(null), '0 зн.');
    expect(AppLogger.file('/tmp/Приказ Иванов.PDF'), '.pdf, имя 17 зн.');
    expect(AppLogger.file('Приказ'), 'без типа, имя 6 зн.');
    expect(AppLogger.mask("PathNotFoundException: Cannot open file, path = '/data/cache/Приказ.pdf' (OS Error: 2)"),
        "PathNotFoundException: Cannot open file, path = '/data/cache/***.pdf' (OS Error: 2)");
    expect(AppLogger.mask('SqliteException(787): constraint failed\n  Causing statement: INSERT INTO emails VALUES (?, ?), '
            'parameters: Тайна, <p>первая\nвторая</p>'),
        'SqliteException(787): constraint failed\n  Causing statement: INSERT INTO emails VALUES (?, ?), parameters: ***');
  });

  group('путь отправки', () {
    const subject = 'КОНТРОЛЬ-ТЕМА', text = 'КОНТРОЛЬ-ТЕКСТ', file = 'КОНТРОЛЬ-ФАЙЛ', person = 'КОНТРОЛЬ-ИМЯ';
    late AppDatabase db;
    late ProviderContainer c;
    late _Transport transport;
    late bool offline;
    late List<String> lines;
    late DebugPrintCallback print0;

    setUp(() async {
      lines = [];
      print0 = debugPrint;
      debugPrint = (m, {wrapWidth}) => lines.add(m ?? '');
      FlutterSecureStorage.setMockInitialValues({});
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1',
          type: AccountType.imap.index,
          email: 'me@example.org',
          displayName: 'Me',
          username: 'me',
          createdAt: DateTime(2026)));
      transport = _Transport();
      offline = false;
      late _Accounts accounts;
      c = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        accountsProvider.overrideWith((ref) => accounts = _Accounts(db, [
              AccountModel(
                id: 'a1',
                type: AccountType.imap,
                email: 'me@example.org',
                displayName: 'Me',
                username: 'me@example.org',
                createdAt: DateTime(2026),
              ),
            ])),
        mailTransportFactoryProvider.overrideWith((ref) => _Factory(ref, transport)),
        connectivityServiceProvider.overrideWith((ref) => offline ? _Offline() : ConnectivityNotifier()),
      ]);
      c.read(accountsProvider);
      await accounts.loaded;
      accounts.put();
    });

    tearDown(() async {
      debugPrint = print0;
      c.dispose();
      await db.close();
    });

    final files = [(name: '$file.pdf', contentType: 'application/pdf', bytes: Uint8List.fromList([1, 2, 3]))];
    const to = [EmailAddress(email: 'boss@example.org', displayName: person)];

    void clean() {
      expect(lines, isNotEmpty, reason: 'журнал пишется');
      for (final secret in [subject, text, file, person]) {
        expect(lines.where((l) => l.contains(secret)), isEmpty, reason: secret);
      }
    }

    Future<bool> send() => c.read(offlineSendProvider).sendOrQueue(
        accountId: 'a1', to: to, subject: subject, bodyHtml: '<p>$text</p>', attachments: files);

    test('сразу, со сбоем и без связи', () async {
      await send();
      transport.fail = Exception('SMTP 451 try later');
      await send();
      offline = true;
      c.invalidate(connectivityServiceProvider);
      await send();
      expect(await db.select(db.syncQueue).get(), hasLength(2), reason: 'сбой и письмо без связи ждут в очереди');
      expect(lines.where((l) => l.contains('offline')), isNotEmpty);
      clean();
    });

    test('через «Исходящие» и отложенная', () async {
      final s = c.read(offlineSendProvider);
      await s.scheduleUndoSend(
          accountId: 'a1',
          fromEmail: 'me@example.org',
          to: to,
          subject: subject,
          bodyHtml: '<p>$text</p>',
          bodyPlain: text,
          attachments: files,
          window: Duration.zero);
      await s.processQueue('a1');
      expect(transport.sent, 1);
      await s.scheduleSend(
          accountId: 'a1',
          to: to,
          subject: subject,
          bodyHtml: '<p>$text</p>',
          attachments: files,
          scheduledAt: DateTime.now().subtract(const Duration(minutes: 1)));
      transport.fail = Exception('550 rejected');
      await s.processQueue('a1');
      expect((await db.select(db.syncQueue).getSingle()).retryCount, 1);
      clean();
    });
  });
}

class _Offline extends ConnectivityNotifier {
  _Offline() {
    state = const ConnectivityState(isConnected: false);
  }
}

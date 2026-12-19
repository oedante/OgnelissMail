// test/unit/oauth_login_imap_check_test.dart
// 2.7.23 (отзыв пользователя на форуме: вход в Яндекс — «Вход выполнен, но
// почтовый сервер (IMAP) не принял подключение: Вход отозван — нужен
// повторный вход: Яндекс не принял клиент приложения … (invalid_client:
// Wrong client secret)»). IMAP не принял только что выданный токен —
// приложение обновляло его принудительно, Яндекс без секрета клиента
// обновление не принимает, и вместо настоящего ответа IMAP показывался
// отказ обновления. Проверка сразу после входа токен не обновляет.
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/errors/app_exceptions.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';

import 'fake_imap_server.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeImapServer srv;
  late ImapService imap;
  late List<bool> refreshes;

  AccountModel account() => AccountModel(
        id: 'y1',
        type: AccountType.yandex,
        email: 'me@example.com',
        displayName: 'Me',
        username: 'me@example.com',
        imapServer: '127.0.0.1',
        imapPort: srv.port,
        imapEncryption: EncryptionType.none,
        createdAt: DateTime(2026),
      );

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({
      'at_y1': 'fresh-token',
      'exp_y1': DateTime.now().add(const Duration(days: 365)).toIso8601String(),
    });
    imap = ImapService(SecureStorageService());
    refreshes = [];
    imap.tokenRefresher = (account, force) async {
      refreshes.add(force);
      if (force) {
        throw const OAuthRefreshFailure(
            'Яндекс не принял клиент приложения, которым выполнен вход (invalid_client: Wrong client secret)',
            needsSignIn: true);
      }
    };
    srv = FakeImapServer(caps: 'IMAP4rev1 AUTH=XOAUTH2');
    srv.box('INBOX');
    // Ящик не пускает почтовые программы: XOAUTH2 отклонён.
    srv.failOn.add('AUTHENTICATE');
    await srv.start();
  });

  tearDown(() async {
    imap.dispose();
    await srv.close();
  });

  test('сразу после входа: отказ IMAP — его причина, токен не обновляется', () async {
    expect(await imap.testConnection(account(), freshToken: true), isFalse);
    expect(refreshes.contains(true), isFalse, reason: 'принудительного обновления нет');
    expect(imap.lastConnectError, contains('injected failure'), reason: 'ответ IMAP, а не отказ обновления');
    expect(imap.lastConnectError, isNot(contains('Wrong client secret')));
  });

  test('ящик, добавленный раньше: отказ — токен обновляется принудительно, как прежде', () async {
    expect(await imap.testConnection(account()), isFalse);
    expect(refreshes, contains(true));
  });
}

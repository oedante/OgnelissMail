// Серверы ящика (A3, 01.01.2027): шифрование переживает перезапуск, найденный
// после добавления сервер отправки не затирает то, что человек поправил сам.
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  late AppDatabase db;
  late AccountsNotifier n;
  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: AccountType.imap.index,
        email: 'me@corp.example',
        displayName: 'Я',
        username: 'me',
        createdAt: DateTime(2026),
        smtpServer: const Value('smtp.corp.example'),
        smtpPort: const Value(587),
        smtpEncryption: Value(EncryptionType.starttls.index)));
    n = AccountsNotifier(db, SecureStorageService());
    await n.loaded;
  });
  tearDown(() async {
    n.dispose();
    await db.close();
  });

  test('изменённое шифрование остаётся после перезапуска', () async {
    await n.updateAccount(
        n.state.single.copyWith(imapEncryption: EncryptionType.starttls, smtpEncryption: EncryptionType.ssl));
    await n.reload();
    expect((n.state.single.imapEncryption, n.state.single.smtpEncryption),
        (EncryptionType.starttls, EncryptionType.ssl));
  });

  test('найденный сервер отправки: записан, но не поверх ручной правки', () async {
    final was = n.state.single;
    final found = was.copyWith(smtpPort: 465, smtpEncryption: EncryptionType.ssl);
    await n.setAccountColor('a1', 0xFF112233);
    await n.setFoundSmtp(was, found);
    expect((n.state.single.smtpPort, n.state.single.smtpEncryption), (465, EncryptionType.ssl));
    expect(n.state.single.colorValue, 0xFF112233, reason: 'остальное — как сейчас');

    final before = n.state.single;
    await n.updateAccount(before.copyWith(smtpServer: 'own.corp.example'));
    await n.setFoundSmtp(before, before.copyWith(smtpPort: 25));
    expect((n.state.single.smtpServer, n.state.single.smtpPort), ('own.corp.example', 465));
  });
}

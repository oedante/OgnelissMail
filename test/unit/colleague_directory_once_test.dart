// Сверка коллег с адресной книгой Exchange (2.7.23, журнал владельца
// 17.12.2026): у человека бывает несколько записей с одним адресом (личный
// контакт, адресная книга, папки контактов), и каждая спрашивалась отдельно —
// один коллега искался по 3–5 раз за проход, до 15 раз за день. Теперь один
// адрес — один запрос; ответ записывается во все записи с этим адресом, и
// через сутки их снова не спрашивают.

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/contact_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Адресная книга без сети: отвечает должностью, считает запросы.
class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs) : super(SecureStorageService(), prefs);

  final asked = <String>[];

  @override
  Future<ContactModel?> directoryEntry(AccountModel account, String email) async {
    asked.add(email);
    return ContactModel(
      id: 'gal',
      accountId: account.id,
      email: email,
      displayName: 'Коллега',
      company: 'Корпорация',
      jobTitle: 'Инженер',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('несколько записей одного коллеги — один запрос к адресной книге', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final engine = _Engine(prefs);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: AccountType.activesync.index, email: 'oleg@corp.example', displayName: 'Олег',
        username: 'oleg', createdAt: DateTime(2026)));
    // Анна — трижды (разный регистр адреса), Борис — один раз, внешний
    // адрес — не коллега.
    for (final (id, email) in [
      ('c1', 'anna@corp.example'),
      ('c2', 'Anna@corp.example'),
      ('c3', 'anna@corp.example'),
      ('c4', 'boris@corp.example'),
      ('c5', 'client@partner.example'),
    ]) {
      await db.into(db.contacts).insert(
          ContactsCompanion.insert(id: id, accountId: const Value('a1'), email: email, displayName: email.split('@').first));
    }
    final c = ProviderContainer(overrides: [
      mailEngineServiceProvider.overrideWithValue(engine),
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
    ]);
    addTearDown(c.dispose);
    await c.read(accountsProvider.notifier).reload();
    final account = c.read(accountsProvider).single;
    final sync = c.read(syncServiceProvider);

    await sync.refreshColleaguesForTest(account);
    expect(engine.asked..sort(), ['anna@corp.example', 'boris@corp.example']);
    final rows = await (db.select(db.contacts)..orderBy([(t) => OrderingTerm(expression: t.id)])).get();
    for (final r in rows.take(4)) {
      expect(r.jobTitle, 'Инженер', reason: 'ответ — во все записи коллеги (${r.id})');
      expect(r.dirCheckedAt, isNot(null));
    }
    expect(rows.last.dirCheckedAt, null, reason: 'внешний адрес не сверяется');

    // Сутки не прошли — снова не спрашиваем.
    engine.asked.clear();
    await sync.refreshColleaguesForTest(account);
    expect(engine.asked, isEmpty);
  });
}

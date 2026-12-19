// Полные ФИО из адресной книги Exchange (2.7.23, журнал владельца
// 17.12.2026): при каждом запуске ФИО участников встреч спрашивались у
// адресной книги заново, вместе с фото — по 30–60 КБ на человека, один
// коллега — до 15 запросов за день. Теперь запись книги — без фото, а ответ
// помнится между запусками: найденное — неделю, «нет в книге» — сутки; сбой
// связи не запоминается.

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
import 'package:ogneliss/services/contacts/person_name_directory.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs) : super(SecureStorageService(), prefs);

  final asked = <String>[];
  bool offline = false;

  @override
  Future<ContactModel?> directoryEntry(AccountModel account, String email) async {
    asked.add(email);
    if (offline) throw StateError('GAL: сервер недоступен');
    if (!email.startsWith('anna')) return null;
    return ContactModel(
      id: 'gal',
      accountId: account.id,
      email: email,
      displayName: 'Смирнова Анна Викторовна',
      firstName: 'Анна',
      lastName: 'Смирнова',
    );
  }

  @override
  Future<ContactModel?> lookupPerson(AccountModel account, String email) async {
    fail('для ФИО карточка с фото не нужна');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ФИО из адресной книги помнится между запусками; сбой связи — нет', () async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final engine = _Engine(prefs);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: AccountType.activesync.index, email: 'oleg@corp.example', displayName: 'Олег',
        username: 'oleg', createdAt: DateTime(2026)));

    Future<(ProviderContainer, PersonNameDirectory, AccountModel)> launch() async {
      final c = ProviderContainer(overrides: [
        mailEngineServiceProvider.overrideWithValue(engine),
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
      ]);
      await c.read(accountsProvider.notifier).reload();
      return (c, c.read(personNameDirectoryProvider), c.read(accountsProvider).single);
    }

    var (c, dir, acc) = await launch();
    expect(await dir.fullName('anna@corp.example', account: acc), 'Смирнова Анна Викторовна');
    expect(await dir.fullName('nobody@corp.example', account: acc), null);
    engine.offline = true;
    expect(await dir.fullName('boris@corp.example', account: acc), null);
    expect(engine.asked, ['anna@corp.example', 'nobody@corp.example', 'boris@corp.example']);
    // Запись в настройки — одна на серию.
    await Future<void>.delayed(const Duration(milliseconds: 2200));
    c.dispose();

    // Новый запуск: найденное и «нет в книге» — без запросов, сбой связи —
    // спрашивается снова.
    engine
      ..asked.clear()
      ..offline = false;
    (c, dir, acc) = await launch();
    addTearDown(c.dispose);
    expect(await dir.fullName('anna@corp.example', account: acc), 'Смирнова Анна Викторовна');
    expect(await dir.fullName('nobody@corp.example', account: acc), null);
    expect(await dir.fullName('boris@corp.example', account: acc), null);
    expect(engine.asked, ['boris@corp.example']);

    // Сроки: найденное — неделю, «нет в книге» — сутки.
    final now = DateTime.now();
    expect(dir.savedDirectoryName('anna@corp.example', now: now.add(const Duration(days: 6))), 'Смирнова Анна Викторовна');
    expect(dir.savedDirectoryName('anna@corp.example', now: now.add(const Duration(days: 8))), null);
    expect(dir.savedDirectoryName('nobody@corp.example', now: now.add(const Duration(hours: 20))), '');
    expect(dir.savedDirectoryName('nobody@corp.example', now: now.add(const Duration(hours: 26))), null);
  });
}

// Контакты и календарь ящиков в телефоне — по умолчанию (2.7.0, замечание
// владельца 22.11.2026: «у каждого аккаунта нужно всегда включать по
// умолчанию или вообще убрать из настроек»; «он ожидает, что приложение
// будет настроено и сразу будет работать»). Google (и iCloud на iPhone)
// телефон синхронизирует сам — не дублируются; включённый раньше вручную
// ящик остаётся включённым; общий выключатель — для всех.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/services/device/phone_mirror_service.dart';
import 'package:ogneliss/services/mail/account_services.dart' show MailService;
import 'package:shared_preferences/shared_preferences.dart';

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db, this.list) : super(db, SecureStorageService());
  final List<AccountModel> list;

  /// После загрузки из (пустой) базы — свой список.
  void put() => state = list;
}

AccountModel _acc(String id, AccountType type, String email, {String? imap}) => AccountModel(
      id: id,
      type: type,
      email: email,
      displayName: id,
      username: email,
      imapServer: imap,
      createdAt: DateTime(2026),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final work = _acc('work', AccountType.activesync, 'me@corp.example');
  final yandex = _acc('ya', AccountType.yandex, 'me@yandex.ru');
  final gmail = _acc('gm', AccountType.google, 'me@gmail.com');
  final icloud = _acc('ic', AccountType.imap, 'me@icloud.com', imap: 'imap.mail.me.com');
  final archive = _acc('archive_work', AccountType.activesync, 'me@corp.example');

  Future<(ProviderContainer, PhoneMirrorService)> make([Map<String, Object> prefs = const {}]) async {
    SharedPreferences.setMockInitialValues(prefs);
    final p = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(p),
      databaseProvider.overrideWithValue(db),
      accountsProvider.overrideWith((ref) => _Accounts(db, [work, yandex, gmail, icloud, archive])),
    ]);
    addTearDown(() async {
      c.dispose();
      await db.close();
    });
    c.read(accountsProvider);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    (c.read(accountsProvider.notifier) as _Accounts).put();
    return (c, c.read(phoneMirrorProvider));
  }

  test('кому по умолчанию: не Google, не iCloud на iPhone, не онлайн-архив', () {
    expect(PhoneMirrorService.eligible(work, MailService.contacts, ios: false), isTrue);
    expect(PhoneMirrorService.eligible(yandex, MailService.contacts, ios: false), isTrue);
    expect(PhoneMirrorService.eligible(gmail, MailService.contacts, ios: false), isFalse);
    expect(PhoneMirrorService.eligible(gmail, MailService.contacts, ios: true), isFalse);
    expect(PhoneMirrorService.eligible(icloud, MailService.contacts, ios: false), isTrue, reason: 'Android iCloud сам не знает');
    expect(PhoneMirrorService.eligible(icloud, MailService.contacts, ios: true), isFalse);
    expect(PhoneMirrorService.eligible(archive, MailService.contacts, ios: false), isFalse);
  });

  test('по умолчанию включено для подходящих ящиков', () async {
    final (_, m) = await make();
    expect(m.contactsEnabled, isTrue);
    expect(m.calendarEnabled, isTrue);
    expect(m.contactsOn('work'), isTrue);
    expect(m.calendarOn('ya'), isTrue);
    expect(m.contactsOn('gm'), isFalse);
    expect(m.calendarOn('archive_work'), isFalse);
    expect(m.contactsOn('unknown'), isFalse);
  });

  test('включённый раньше вручную ящик Google остаётся; общий выключатель выключает всё', () async {
    final (_, m) = await make({'mirror_calendar_gm': true});
    expect(m.calendarOn('gm'), isTrue);
    expect(m.contactsOn('gm'), isFalse);
    await m.setCalendarEnabled(false);
    expect(m.calendarEnabled, isFalse);
    expect(m.calendarOn('gm'), isFalse);
    expect(m.calendarOn('work'), isFalse);
    expect(m.contactsOn('work'), isTrue, reason: 'контакты — свой выключатель');
  });

  group('кто уже есть в телефоне — второй раз не пишется (26.12.2026)', () {
    Map<String, Object?> c(String id, {String? mobile, String? work, List<String> mails = const []}) =>
        {'id': id, 'phoneMobile': mobile, 'phoneWork': work, 'emails': mails};
    List<Object?> ids(List<Map<String, Object?>> all,
            {Set<String> written = const {}, List<String> phones = const [], List<String> emails = const []}) =>
        [for (final m in PhoneMirrorService.toWrite(all, written: written, phones: phones, emails: emails)) m['id']];

    test('номер в любой записи: +7, 8, скобки и дефисы', () {
      final all = [c('a', mobile: '+7 912 000-11-22'), c('b', mobile: '+7 912 000-11-33')];
      expect(ids(all, phones: ['8 (912) 000-11-22']), ['b']);
    });

    test('есть новый рабочий номер — пишется: определитель должен его знать', () {
      final all = [c('a', mobile: '+79120001122', work: '+73490000000', mails: ['a@example.com'])];
      expect(ids(all, phones: ['+79120001122'], emails: ['a@example.com']), ['a']);
      expect(ids(all, phones: ['+79120001122', '83490000000']), isEmpty);
    });

    test('без номеров — по адресу, без учёта регистра', () {
      final all = [c('a', mails: ['Ivan@Example.com']), c('b', mails: ['new@example.com'])];
      expect(ids(all, emails: ['ivan@example.com']), ['b']);
    });

    test('записанный раньше остаётся, даже если его скопировало другое приложение', () {
      final all = [c('a', mobile: '+79120001122')];
      expect(ids(all, written: {'a'}, phones: ['+79120001122']), ['a']);
    });

    test('короткие номера сравниваются целиком', () {
      final all = [c('a', work: '1122')];
      expect(ids(all, phones: ['+79120001122']), ['a']);
      expect(ids(all, phones: ['11-22']), isEmpty);
    });
  });
}

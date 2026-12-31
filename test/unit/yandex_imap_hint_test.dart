// Вход в Яндекс по паролю (отзыв на форуме): сервер отклоняет и верный
// пароль приложения, пока в веб-почте не разрешены почтовые программы, —
// под ошибкой теперь точный путь, где это включить.

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/auth/providers/auth_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/imap/imap_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Сервер отвечает [why] на любую попытку входа.
class _Refusing extends ImapService {
  _Refusing(this.why) : super(SecureStorageService());
  final String why;

  @override
  Future<bool> testConnection(AccountModel account, {bool freshToken = false}) async {
    lastConnectError = why;
    return false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<String> login(String email, String server, String why) async {
    SharedPreferences.setMockInitialValues({'s_locale': 'ru'});
    FlutterSecureStorage.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      databaseProvider.overrideWithValue(db),
      imapServiceProvider.overrideWithValue(_Refusing(why)),
    ]);
    addTearDown(() async {
      c.dispose();
      await db.close();
    });
    final ok = await c.read(authProvider.notifier).loginImap(
        email: email, password: 'p', imapServer: server, imapPort: 993, smtpServer: server, smtpPort: 465);
    expect(ok, isFalse);
    return c.read(authProvider).errorMessage!;
  }

  const refused = '[AUTHENTICATIONFAILED] LOGIN invalid credentials or IMAP is disabled';

  test('Яндекс, в том числе свой домен: путь к настройке', () async {
    for (final email in ['me@yandex.ru', 'me@example.org']) {
      final text = await login(email, 'imap.yandex.ru', refused);
      for (final part in [
        '«Все настройки» → «Почтовые программы»',
        '«С сервера imap.yandex.ru по протоколу IMAP»',
        '«Пароли приложений и OAuth-токены»',
      ]) {
        expect(text, contains(part), reason: email);
      }
    }
  });

  test('Другие серверы и сбой сети — без этой подсказки', () async {
    expect(await login('me@example.org', 'imap.example.org', refused), isNot(contains('Яндекс')));
    expect(await login('me@yandex.ru', 'imap.yandex.ru', 'SocketException: Failed host lookup'),
        isNot(contains('Почтовые программы')));
  });

  test('Подсказка есть на всех языках', () {
    final langs = [
      for (final f in Directory('assets/l10n').listSync().whereType<File>())
        if (f.path.endsWith('.xml')) f.uri.pathSegments.last.split('.').first,
    ];
    expect(langs, hasLength(27));
    for (final lang in langs) {
      expect(AppLocalizations(Locale(lang)).tr('authImapEnableHintYandex'), contains('imap.yandex'), reason: lang);
    }
  });
}

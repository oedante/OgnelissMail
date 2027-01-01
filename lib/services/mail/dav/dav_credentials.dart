// lib/services/mail/dav/dav_credentials.dart
// Заголовок Authorization для CalDAV/CardDAV — одна точка для фоновой
// синхронизации и экранов.
//
// Порядок:
//   1. Пароль приложения для календаря, если пользователь его ввёл
//      (Настройки → Аккаунты → «Календарь и контакты»). Mail.ru и Yahoo
//      пускают в календарь только так; для Яндекса — запасной путь.
//   2. OAuth-токен: Google — «Bearer», Яндекс — «OAuth» (так в документации
//      Яндекс 360 для caldav.yandex.ru).
//   3. Аккаунт по паролю (IMAP): пароль ящика. У Mail.ru пароль внешнего
//      приложения общий для почты и календаря; у Яндекса пароли приложений
//      раздельные — тогда нужен п. 1.
// Google — только п. 2: пароли к его календарю и контактам не подходят.
//
// Свой сервер службы (01.01.2027, A5): только его логин и пароль. Пароль и
// токен почты туда не уходят, пароль того сервера — никуда больше.
//
// Контакты (CardDAV, 1.7.2+110): у Яндекса пароль приложения «Контакты»
// отдельный от «Календаря» — для контактов сначала берётся он
// ([contactsPassword]), иначе — как для календаря.

import 'dart:convert';

import '../../../core/security/secure_storage_service.dart';
import '../../../data/models/account_model.dart';
import '../account_services.dart';
import '../oauth/oauth_proxy_client.dart';
import 'dav_pim_service.dart';

class DavCredentials {
  static String _key(String accountId) => 'davpw_$accountId';
  static String _contactsKey(String accountId) => 'davpw_contacts_$accountId';

  /// Отдельный пароль приложения для контактов (Яндекс, 1.7.2+110).
  static Future<String?> contactsPassword(SecureStorageService s, String accountId) async {
    final v = await s.read(_contactsKey(accountId));
    return (v == null || v.isEmpty) ? null : v;
  }

  static Future<void> saveContactsPassword(SecureStorageService s, String accountId, String? pw) async {
    if (pw == null || pw.trim().isEmpty) {
      await s.delete(_contactsKey(accountId));
    } else {
      await s.write(_contactsKey(accountId), pw.trim());
    }
    DavPimService.clearPause(accountId);
  }

  static Future<String?> appPassword(SecureStorageService s, String accountId) async {
    final v = await s.read(_key(accountId));
    return (v == null || v.isEmpty) ? null : v;
  }

  static Future<void> saveAppPassword(SecureStorageService s, String accountId, String? pw) async {
    if (pw == null || pw.trim().isEmpty) {
      await s.delete(_key(accountId));
    } else {
      await s.write(_key(accountId), pw.trim());
    }
    DavPimService.clearPause(accountId);
  }

  // ── Свой сервер календаря или контактов ──

  /// Начала ключей в защищённом хранилище (резервная копия, удаление ящика).
  static String ownPrefix(MailService s) => 'davpw_own_${s.name}_';

  static Future<({String url, String login, String password})?> ownServer(
      SecureStorageService storage, String accountId, MailService s) async {
    final raw = await storage.read('${ownPrefix(s)}$accountId');
    if (raw == null || raw.isEmpty) return null;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return (url: m['url'] as String, login: m['login'] as String, password: m['password'] as String);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveOwnServer(SecureStorageService storage, String accountId, MailService s,
      {required String url, required String login, required String password}) async {
    await storage.write(
        '${ownPrefix(s)}$accountId', jsonEncode({'url': url, 'login': login, 'password': password}));
    await AccountServices.setOwn(accountId, s, url: url, login: login);
  }

  static Future<void> removeOwnServer(SecureStorageService storage, String accountId, MailService s) async {
    await storage.delete('${ownPrefix(s)}$accountId');
    await AccountServices.clear(accountId, s);
  }

  /// Ящик восстановлен из резервной копии: секреты есть, а базы ещё нет.
  static Future<void> restoreOwnServers(SecureStorageService storage, String accountId) async {
    await AccountServices.load();
    for (final s in MailService.values) {
      if (AccountServices.own(accountId, s) != null) continue;
      final o = await ownServer(storage, accountId, s);
      if (o != null) await AccountServices.setOwn(accountId, s, url: o.url, login: o.login);
    }
  }

  static String basic(String user, String pw) =>
      'Basic ${base64.encode(utf8.encode('$user:$pw'))}';

  /// Basic с логином и паролем ящика IMAP — для поиска календаря и
  /// контактов рабочей почты (DavDiscovery). null — пароля нет.
  static Future<String?> passwordBasic(AccountModel account, SecureStorageService storage) async {
    final pw = await storage.getAccountPassword(account.id);
    if (pw == null || pw.isEmpty) return null;
    return basic(account.username.isNotEmpty ? account.username : account.email, pw);
  }

  /// null — войти нечем (нет токена и пароля). [contacts] — для CardDAV:
  /// сначала отдельный пароль контактов, если он задан.
  static Future<String?> authorization(
    AccountModel account,
    SecureStorageService storage, {
    OAuthProxyClient? proxy,
    bool contacts = false,
  }) async {
    final service = contacts ? MailService.contacts : MailService.calendar;
    final own = AccountServices.own(account.id, service);
    if (own != null) {
      final o = await ownServer(storage, account.id, service);
      // Пароль — только тому серверу, с которым его вводили.
      return o == null || o.url != own.url ? null : basic(o.login, o.password);
    }
    return ofMailbox(account, storage, proxy: proxy, contacts: contacts);
  }

  /// Вход почты ящика, даже если календарь у него свой (фото из Google).
  static Future<String?> ofMailbox(
    AccountModel account,
    SecureStorageService storage, {
    OAuthProxyClient? proxy,
    bool contacts = false,
  }) async {
    final provider = DavPimService.knownProviderOf(account) ?? DavPimService.providerOf(account);
    if (provider == null) return null;
    // Google пускает в календарь и контакты только по входу через Google
    // (OAuth). Пароль — ни ящика, ни приложения — не подходит: Gmail,
    // добавленный по IMAP с паролем приложения, на каждой проверке получал
    // 401 «loginRequired» (журнал пользователя 27.11.2026: 161 отказ за
    // сутки на мобильном интернете). Без входа через Google — не ходим.
    if (provider == 'google' && !account.isOAuth) return null;
    final login = account.email;

    if (contacts) {
      final cpw = await contactsPassword(storage, account.id);
      if (cpw != null) return basic(login, cpw);
    }

    final appPw = await appPassword(storage, account.id);
    if (appPw != null) return basic(login, appPw);

    if (account.isOAuth) {
      if (provider != 'google' && provider != 'yandex') return null;
      String? token;
      if (proxy != null && proxy.isEnabled) {
        token = (await proxy.getAccessToken(account.id))?.accessToken;
      }
      token ??= await storage.getAccessToken(account.id);
      if (token == null || token.isEmpty) return null;
      return provider == 'yandex' ? 'OAuth $token' : 'Bearer $token';
    }

    final pw = await storage.getAccountPassword(account.id);
    if (pw == null || pw.isEmpty) return null;
    return basic(account.username.isNotEmpty ? account.username : login, pw);
  }
}

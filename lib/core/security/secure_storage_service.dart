// lib/core/security/secure_storage_service.dart
// Безопасное хранилище через flutter_secure_storage.

import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logging/app_logger.dart';

final secureStorageProvider = Provider<SecureStorageService>((ref) => SecureStorageService());

class SecureStorageService {
  final FlutterSecureStorage _storage = const FlutterSecureStorage(
    // encryptedSharedPreferences устарел (Jetpack Security снят с поддержки):
    // flutter_secure_storage 10 перенёс данные на свои шифры, в 11 старого
    // хранилища уже нет (см. [checkUpgrade]).
    aOptions: AndroidOptions(),
    iOptions: IOSOptions(accessibility: KeychainAccessibility.first_unlock_this_device),
  );

  /// Отметка: после обновления пакета хранилища (11, 20.12.2026) часть
  /// сохранённого на Android не читается или уже стёрта — показать человеку
  /// при следующем запуске с окном ([takeLostNotice]).
  static const lostPrefsKey = 'secure_storage_lost_v11';

  /// Проверка при запуске — ДО первого чтения хранилища (flutter_secure_storage
  /// 11 удалил шифры версий до 10: что не перенеслось версией 10, не
  /// читается, а первое чтение это стирает). Только Android, только чтение;
  /// вызывать из основного процесса: состояние «уже стёрто» пакет сообщает
  /// один раз. Ключ базы лежит здесь же: если он потерян, база откладывается
  /// в сторону и приложение начинает с пустой (DbEncryption.prepare), ящики
  /// нужно добавить заново — это критично, человеку сообщаем.
  static Future<void> checkUpgrade(SharedPreferences prefs) async {
    if (kIsWeb || !Platform.isAndroid) return;
    try {
      final s = await SecureStorageService()._storage.checkUpgradeStatus();
      await recordUpgradeStatus(prefs, s);
    } catch (e) {
      AppLogger.warning('Хранилище паролей: проверка после обновления не удалась: $e');
    }
  }

  /// Записать итог проверки: в журнал — всегда, кроме «всё в порядке»;
  /// при потере данных — отметку для показа.
  @visibleForTesting
  static Future<void> recordUpgradeStatus(SharedPreferences prefs, SecureStorageUpgradeStatus s) async {
    if (s.state == SecureStorageUpgradeState.ok) return;
    AppLogger.warning('Хранилище паролей после обновления: ${s.state.name}, ${s.reason.name}, '
        'записей ${s.entryCount}${s.willDiscardOnNextAccess ? ', будут стёрты' : ''}'
        '${s.details == null ? '' : ' (${s.details})'}');
    if (s.hasDataLoss) await prefs.setBool(lostPrefsKey, true);
  }

  /// Нужно ли показать сообщение о потере (и снять отметку).
  static Future<bool> takeLostNotice(SharedPreferences prefs) async {
    if (prefs.getBool(lostPrefsKey) != true) return false;
    await prefs.remove(lostPrefsKey);
    return true;
  }

  Future<String?> read(String key) => _storage.read(key: key);
  Future<void> write(String key, String value) => _storage.write(key: key, value: value);
  Future<void> delete(String key) => _storage.delete(key: key);
  Future<void> deleteAll() => _storage.deleteAll();

  // ═══════════════ АККАУНТЫ ═══════════════

  Future<void> saveAccountPassword(String accountId, String password) =>
      write('pwd_$accountId', password);

  Future<String?> getAccountPassword(String accountId) =>
      read('pwd_$accountId');

  Future<void> deleteAccountPassword(String accountId) =>
      delete('pwd_$accountId');

  Future<void> deleteAccountTokens(String accountId) async {
    await delete('pwd_$accountId');
    await delete('davpw_$accountId'); // пароль приложения для календаря
    await delete('davpw_contacts_$accountId'); // и для контактов
    await delete('davpw_own_calendar_$accountId'); // свой сервер календаря (A5)
    await delete('davpw_own_contacts_$accountId'); // и контактов
    await delete('at_$accountId');
    await delete('rt_$accountId');
    await delete('exp_$accountId');
    await delete('proxy_session_$accountId');
    await delete('proxy_$accountId');
    await delete('gat_$accountId'); // токен Microsoft Graph (1.8.10)
    await delete('gexp_$accountId');
    await delete('oc_$accountId');
  }

  // ═══════════════ OAUTH-ПРОКСИ ═══════════════

  /// Данные прокси-сессии аккаунта (JSON: provider, rt(зашифрованный refresh),
  /// at(access), exp). refresh-токен зашифрован ключом функции — клиент его не
  /// читает, только пересылает на /token для обновления.
  Future<void> saveProxyData(String accountId, String json) =>
      write('proxy_$accountId', json);

  Future<String?> getProxyData(String accountId) => read('proxy_$accountId');

  Future<void> deleteProxyData(String accountId) => delete('proxy_$accountId');

  // Совместимость со stateful-вариантом (session):
  Future<void> saveProxySession(String accountId, String session) =>
      write('proxy_session_$accountId', session);

  Future<String?> getProxySession(String accountId) =>
      read('proxy_session_$accountId');

  Future<void> deleteProxySession(String accountId) =>
      delete('proxy_session_$accountId');

  // ═══════════════ OAUTH ═══════════════

  Future<void> saveOAuthTokens({
    required String accountId,
    required String accessToken,
    String? refreshToken,
    DateTime? expiry,
  }) async {
    await write('at_$accountId', accessToken);
    if (refreshToken != null) await write('rt_$accountId', refreshToken);
    if (expiry != null) await write('exp_$accountId', expiry.toIso8601String());
  }

  /// Вход без сервера входа (1.6.2): каким публичным клиентом получен
  /// токен ящика («провайдер|client_id»). null — через сервер входа.
  Future<void> saveOAuthClient(String accountId, String? marker) =>
      marker == null ? delete('oc_$accountId') : write('oc_$accountId', marker);

  Future<String?> getOAuthClient(String accountId) => read('oc_$accountId');

  Future<String?> getAccessToken(String accountId) => read('at_$accountId');
  Future<String?> getRefreshToken(String accountId) => read('rt_$accountId');

  Future<DateTime?> getTokenExpiry(String accountId) async {
    final exp = await read('exp_$accountId');
    return exp != null ? DateTime.tryParse(exp) : null;
  }
}

// lib/services/mail/graph/graph_boxes.dart
// Какие общие ящики Exchange Online работают через Microsoft Graph (B5,
// 01.01.2027). Признак ящика — в настройках, без новых полей в базе: новый
// общий ящик получает его при добавлении, добавленный раньше — когда у
// основного ящика появилось разрешение на общую почту и Graph ответил.

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';
import '../../../data/models/account_model.dart';
import '../oauth/graph_tokens.dart';
import 'graph_mailbox.dart';

abstract final class GraphBoxes {
  static String _key(String accountId) => 'graph_box_$accountId';

  /// Общий ящик облачного Exchange: Microsoft отключает для него EWS.
  static bool eligible(AccountModel a) => a.isExchangeOnlineOAuth && a.isSharedMailbox && !a.isOnlineArchive;

  /// Ящик уже работает через Graph.
  static bool isOn(SharedPreferences prefs, AccountModel a) => eligible(a) && (prefs.getBool(_key(a.id)) ?? false);

  /// Включить. Состояние синхронизации папок от EWS для Graph не годится:
  /// папки прочитаются заново — письма в базе остаются, id те же.
  static Future<void> turnOn(SharedPreferences prefs, String accountId) async {
    for (final k in prefs.getKeys().toList()) {
      if (k.startsWith('ews_prime_${accountId}_') || k.startsWith('ews_delta_${accountId}_')) await prefs.remove(k);
    }
    await prefs.setBool(_key(accountId), true);
  }

  /// Общий ящик, добавленный раньше, — на Graph, как только у основного
  /// ящика есть разрешение на общую почту и Graph отвечает. Иначе ящик
  /// работает по EWS, пока Microsoft его не отключит; сбой ничего не меняет.
  static Future<void> adopt(SharedPreferences prefs, GraphTokens Function() tokens, AccountModel a) async {
    if (!eligible(a) || isOn(prefs, a)) return;
    try {
      final t = tokens();
      if (!t.sharedAllowed(a.parentAccountId ?? '')) return;
      final engine = t.sharedEngine(a);
      if (engine == null) return;
      final box = GraphMailbox(a, engine);
      if (!await box.canOpen(mail: true) && !await box.canOpen(mail: false)) return;
      await turnOn(prefs, a.id);
      AppLogger.info('Общий ящик ${AppLogger.mask(a.email)}: работает через Microsoft Graph');
    } catch (e) {
      AppLogger.info('Общий ящик ${AppLogger.mask(a.email)}: переход на Graph отложен — $e');
    }
  }
}

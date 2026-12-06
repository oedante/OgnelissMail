// lib/core/network/network_watch.dart
// Свои события сети на Android (2.7.16, этап B1 разбора работы в фоне,
// docs/plan/BACKGROUND_REVIEW_2026-12.md): NetworkWatch.kt сообщает
// идентификатор сети по умолчанию, «интернет проверен», страницу входа, «сеть
// закрыта приложению» и счётчик смены адресов. connectivity_plus видит только
// тип сети — смену одной Wi-Fi на другую, новый адрес у оператора и
// «подключено, но интернета нет» (белый список, Wi-Fi без выхода) — нет.
//
// [NetworkSettle] — один вход для реакций на сеть: connectivity_plus (все
// системы) и эти события. Пауза на «мигание», затем одно действие — самое
// сильное из накопленных (раньше смена сети и возврат связи запускали каждый
// своё, и при переключении Wi-Fi → мобильная push перезапускался дважды).

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../logging/app_logger.dart';

/// Сеть по умолчанию — то, что важно почте.
@immutable
class NetworkSnapshot {
  /// Идентификатор сети Android; 0 — сети нет.
  final int id;

  /// Система проверила выход в интернет.
  final bool validated;

  /// Сеть просит войти на странице (кафе, гостиница, транспорт).
  final bool captive;

  /// Сеть закрыта приложению (экономия трафика, Doze, оболочка).
  final bool blocked;

  /// wifi, mobile, ethernet, vpn, other; пусто — неизвестно.
  final String transport;

  /// Растёт, когда у сети пропал адрес: соединения на нём мертвы.
  final int addrEpoch;

  const NetworkSnapshot({
    required this.id,
    this.validated = false,
    this.captive = false,
    this.blocked = false,
    this.transport = '',
    this.addrEpoch = 0,
  });

  factory NetworkSnapshot.fromMap(Map<Object?, Object?> m) => NetworkSnapshot(
        id: (m['id'] as num?)?.toInt() ?? 0,
        validated: m['validated'] == true,
        captive: m['captive'] == true,
        blocked: m['blocked'] == true,
        transport: (m['transport'] as String?) ?? '',
        addrEpoch: (m['addrEpoch'] as num?)?.toInt() ?? 0,
      );

  bool get connected => id != 0;

  /// Подключено, но интернет не проверен: белый список оператора, страница
  /// входа, Wi-Fi без выхода. Серверы из списка отвечают, остальные — нет.
  bool get restricted => connected && !validated;

  /// Для журнала и диагностики.
  String describe() {
    if (!connected) return 'нет сети';
    final kind = switch (transport) {
      'wifi' => 'Wi-Fi',
      'mobile' => 'мобильная',
      'ethernet' => 'кабель',
      'vpn' => 'VPN',
      _ => 'сеть',
    };
    return [
      kind,
      if (validated) 'интернет проверен' else 'интернет НЕ проверен',
      if (captive) 'страница входа',
      if (blocked) 'ЗАКРЫТА приложению',
    ].join(', ');
  }
}

/// Что изменилось между двумя состояниями сети.
enum NetworkChange { lost, newNetwork, addressChanged, validated, unvalidated, blocked, unblocked }

class NetworkWatch {
  NetworkWatch._();

  static const _channel = MethodChannel('ogneliss/network');

  /// Последнее известное состояние; null — событий нет (не Android, старый
  /// движок без канала).
  static NetworkSnapshot? current;

  /// Изменения сети — после паузы в нативной части (0,7 с).
  static void Function(List<NetworkChange> changes, NetworkSnapshot prev, NetworkSnapshot now)? onChange;

  static bool _started = false;

  /// Начать слушать сеть (главный движок, Android).
  static Future<void> start() async {
    if (_started || kIsWeb || !Platform.isAndroid) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'network' && call.arguments is Map) {
        _apply(NetworkSnapshot.fromMap(call.arguments as Map));
      }
      return null;
    });
    try {
      final m = await _channel.invokeMethod<Map<Object?, Object?>>('start');
      if (m != null) _apply(NetworkSnapshot.fromMap(m));
    } on MissingPluginException {
      // Канала нет (тесты, движок без него) — остаётся connectivity_plus.
    } catch (e) {
      AppLogger.warning('События сети: $e');
    }
  }

  static void _apply(NetworkSnapshot next) {
    final prev = current;
    current = next;
    if (prev == null) {
      AppLogger.info('Сеть: ${next.describe()}');
      return;
    }
    final changes = diff(prev, next);
    if (changes.isEmpty) return;
    try {
      onChange?.call(changes, prev, next);
    } catch (e) {
      AppLogger.warning('События сети: $e');
    }
  }

  /// Изменения от [prev] к [next]. Новая сеть — только [NetworkChange.newNetwork]:
  /// её признаки сравнивать не с чем.
  @visibleForTesting
  static List<NetworkChange> diff(NetworkSnapshot? prev, NetworkSnapshot next) {
    if (prev == null) return const [];
    if (!next.connected) return prev.connected ? const [NetworkChange.lost] : const [];
    if (prev.id != next.id) return const [NetworkChange.newNetwork];
    return [
      if (prev.addrEpoch != next.addrEpoch) NetworkChange.addressChanged,
      if (!prev.validated && next.validated) NetworkChange.validated,
      if (prev.validated && !next.validated) NetworkChange.unvalidated,
      if (!prev.blocked && next.blocked) NetworkChange.blocked,
      if (prev.blocked && !next.blocked) NetworkChange.unblocked,
    ];
  }
}

/// Реакция на сеть: [back] — связь вернулась или стала лучше (очередь
/// отправки, «Входящие», push проверить); [restart] — соединения привязаны к
/// прежней сети или адресу и мертвы (перезапустить push и соединения).
enum NetworkReaction { back, restart }

/// Пауза на «мигание» сети и одно действие на пачку событий.
class NetworkSettle {
  NetworkSettle(this._run, {this.delay = const Duration(seconds: 5)});

  final void Function(Set<NetworkReaction> what, String why) _run;
  final Duration delay;

  Timer? _timer;
  final _what = <NetworkReaction>{};
  final _why = <String>[];

  void report(NetworkReaction reaction, String why) {
    _what.add(reaction);
    if (!_why.contains(why)) _why.add(why);
    _timer?.cancel();
    _timer = Timer(delay, _fire);
  }

  void _fire() {
    final what = {..._what};
    final why = _why.join(', ');
    _what.clear();
    _why.clear();
    _run(what, why);
  }

  void dispose() => _timer?.cancel();
}

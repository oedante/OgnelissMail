// lib/services/mail/imap/idle_tuner.dart
// Подбор интервала IDLE по ящику и типу сети (2.7.16, этап B3 разбора работы
// в фоне, docs/plan/BACKGROUND_REVIEW_2026-12.md). Раньше цикл был один для
// всех — 9 минут. Но время жизни молчащего соединения разное: мобильный
// оператор может забыть его через 5 минут (и тогда письма молча не приходят
// до проверки соединения), домашний роутер держит часами.
//
// Правила (без новой настройки — решение владельца «без лишних настроек»):
// - соединение дважды подряд умерло раньше конца цикла — цикл 80% от
//   прожитого, не меньше 3 минут; прожитое — «потолок» этой сети;
// - шесть полных циклов подряд — цикл на 2 минуты длиннее, но не выше 80%
//   потолка и не выше 25 минут (меньше пробуждений — меньше расход заряда);
// - не в счёт: обрыв в первые секунды (это сервер, у него своя пауза),
//   опоздавший таймер (сон устройства), смена сети за время ожидания.
// Выученное хранится в настройках устройства: процесс Android завершается
// часто, учиться заново каждый раз — терять неделю наблюдений.

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';

class IdleTuner {
  IdleTuner._();

  static const minCycle = Duration(minutes: 3);
  static const defaultCycle = Duration(minutes: 9);
  static const maxCycle = Duration(minutes: 25);
  static const _grow = Duration(minutes: 2);
  static const _okToGrow = 6;
  static const _diesToShrink = 2;
  static const _prefsKey = 'imap_idle_tuner_v1';

  /// Сеть сейчас: тип (ключ обучения) и идентификатор (заметить смену).
  /// Задаёт приложение (main.dart); по умолчанию — неизвестно.
  static ({String kind, int id}) Function() network = () => (kind: '', id: 0);

  static final Map<String, _IdleStat> _stats = {};
  static bool _loaded = false;

  static String _key(String accountId, String kind) => '$accountId|$kind';

  /// Цикл IDLE ящика в текущей сети.
  static Duration cycleFor(String accountId) =>
      _stats[_key(accountId, network().kind)]?.cycle ?? defaultCycle;

  /// Соединение прожило цикл целиком (DONE и NOOP прошли). [silent] — сколько
  /// оно молчало до пробуждения.
  static void survived(String accountId, Duration silent, {required String kind, String? who}) {
    final s = _stat(accountId, kind);
    // «Толчок» раньше конца цикла — о жизни соединения ничего не говорит.
    if (silent < s.cycle * 0.9) return;
    s.dies = 0;
    s.worst = null;
    s.ok++;
    if (s.ok < _okToGrow) return;
    s.ok = 0;
    final ceiling = s.ceiling;
    final limit = ceiling == null ? maxCycle : _min(maxCycle, ceiling * 0.8);
    final next = _min(s.cycle + _grow, limit);
    if (next > s.cycle) {
      s.cycle = next;
      _changed(who ?? accountId, kind, 'соединение держится — цикл ${_mins(next)}');
    }
  }

  /// Соединение умерло через [silent] тишины: сервер или сеть закрыли его,
  /// или DONE/NOOP не дождались ответа, а новое соединение сразу поднялось.
  static void died(String accountId, Duration silent, {required String kind, String? who}) {
    final s = _stat(accountId, kind);
    if (silent < const Duration(minutes: 1)) return; // сервер, не сеть
    if (silent > s.cycle * 1.2) return; // таймер опоздал (сон устройства)
    s.ok = 0;
    s.dies++;
    s.worst = s.worst == null ? silent : _max(s.worst!, silent);
    if (s.dies < _diesToShrink) return;
    final lived = s.worst!;
    s.dies = 0;
    s.worst = null;
    s.ceiling = s.ceiling == null ? lived : _min(s.ceiling!, lived);
    final next = _max(minCycle, _min(s.cycle, lived * 0.8));
    if (next < s.cycle) {
      s.cycle = next;
      _changed(who ?? accountId, kind,
          'соединение в этой сети живёт меньше ${_mins(lived)} — цикл ${_mins(next)}');
    } else {
      _save();
    }
  }

  /// Для отчёта диагностики: «wifi 9 мин, mobile 5 мин».
  static String describe(String accountId) {
    final parts = <String>[
      for (final e in _stats.entries)
        if (e.key.startsWith('$accountId|'))
          '${e.key.substring(accountId.length + 1).isEmpty ? 'сеть' : e.key.substring(accountId.length + 1)} '
              '${_mins(e.value.cycle)}',
    ];
    return parts.isEmpty ? _mins(defaultCycle) : parts.join(', ');
  }

  /// Выученное — из настроек устройства (один раз за процесс).
  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = (await SharedPreferences.getInstance()).getString(_prefsKey);
      if (raw == null) return;
      final m = jsonDecode(raw) as Map<String, dynamic>;
      for (final e in m.entries) {
        final v = e.value as Map<String, dynamic>;
        _stats.putIfAbsent(e.key, () => _IdleStat())
          ..cycle = _clamp(Duration(seconds: (v['c'] as num).toInt()))
          ..ceiling = v['x'] == null ? null : Duration(seconds: (v['x'] as num).toInt());
      }
    } catch (e) {
      AppLogger.debug('IMAP IDLE: выученные циклы не прочитаны — $e');
    }
  }

  @visibleForTesting
  static Future<void> loadForTest() {
    _loaded = false;
    return load();
  }

  @visibleForTesting
  static void reset() {
    _stats.clear();
    _loaded = true;
    network = () => (kind: '', id: 0);
  }

  static _IdleStat _stat(String accountId, String kind) =>
      _stats.putIfAbsent(_key(accountId, kind), () => _IdleStat());

  static void _changed(String who, String kind, String what) {
    AppLogger.info('IMAP IDLE ($who${kind.isEmpty ? '' : ', $kind'}): $what');
    _save();
  }

  static void _save() {
    final m = {
      for (final e in _stats.entries)
        if (e.value.cycle != defaultCycle || e.value.ceiling != null)
          e.key: {'c': e.value.cycle.inSeconds, if (e.value.ceiling != null) 'x': e.value.ceiling!.inSeconds},
    };
    SharedPreferences.getInstance()
        .then((p) => p.setString(_prefsKey, jsonEncode(m)))
        .catchError((Object _) => false);
  }

  static Duration _clamp(Duration d) => _max(minCycle, _min(maxCycle, d));
  static Duration _min(Duration a, Duration b) => a < b ? a : b;
  static Duration _max(Duration a, Duration b) => a > b ? a : b;

  static String _mins(Duration d) {
    final m = d.inSeconds / 60;
    return '${m == m.roundToDouble() ? m.round() : (m * 10).round() / 10} мин';
  }

  @visibleForTesting
  static int get knownNetworks => _stats.length;
}

class _IdleStat {
  Duration cycle = IdleTuner.defaultCycle;
  Duration? ceiling;
  int ok = 0;
  int dies = 0;
  Duration? worst;
}

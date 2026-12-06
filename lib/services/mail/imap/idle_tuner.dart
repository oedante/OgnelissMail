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
//
// Соединение не живёт и 3 минут (два обрыва подряд на самом коротком цикле)
// — IDLE в этой сети бесполезен: ящик сам переходит на проверку по
// расписанию (раз в 15 минут, как резервная проверка push), как
// «автооптимизация» FairEmail. Без сообщений пользователю — только журнал
// (правило 08.11.2026). Настройка ящика не меняется: через 1, 3, затем 6
// часов или в другой сети IDLE пробуется снова; полный цикл снимает счёт.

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

  /// Паузы IDLE, когда соединение не живёт и [minCycle]: первая, вторая,
  /// третья и следующие подряд.
  static const pauses = [Duration(hours: 1), Duration(hours: 3), Duration(hours: 6)];

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  /// Сеть сейчас: тип (ключ обучения) и идентификатор (заметить смену).
  /// Задаёт приложение (main.dart); по умолчанию — неизвестно.
  static ({String kind, int id}) Function() network = () => (kind: '', id: 0);

  static final Map<String, _IdleStat> _stats = {};
  static bool _loaded = false;

  static String _key(String accountId, String kind) => '$accountId|$kind';

  /// Цикл IDLE ящика в текущей сети.
  static Duration cycleFor(String accountId) =>
      _stats[_key(accountId, network().kind)]?.cycle ?? defaultCycle;

  /// До какого времени IDLE ящика в текущей сети не поднимать (соединение
  /// здесь не живёт и [minCycle]); null — можно. Другая сеть Android (новый
  /// идентификатор) — пробуем снова.
  static DateTime? pausedUntil(String accountId) {
    final net = network();
    final s = _stats[_key(accountId, net.kind)];
    final till = s?.pausedTill;
    if (till == null || !now().isBefore(till) || s!.pausedNet != net.id) return null;
    return till;
  }

  /// Соединение прожило цикл целиком (DONE и NOOP прошли). [silent] — сколько
  /// оно молчало до пробуждения.
  static void survived(String accountId, Duration silent, {required String kind, String? who}) {
    final s = _stat(accountId, kind);
    // «Толчок» раньше конца цикла — о жизни соединения ничего не говорит.
    if (silent < s.cycle * 0.9) return;
    s.dies = 0;
    s.worst = null;
    if (s.strikes > 0 || s.pausedTill != null) {
      s.strikes = 0;
      s.pausedTill = null;
      _save();
    }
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
    final wanted = lived * 0.8;
    if (wanted < minCycle && s.cycle <= minCycle) {
      // И самый короткий цикл не помог — проверка по расписанию.
      final pause = pauses[s.strikes < pauses.length ? s.strikes : pauses.length - 1];
      s.strikes++;
      final till = now().add(pause);
      s.pausedTill = till;
      s.pausedNet = network().id;
      _changed(who ?? accountId, kind,
          'соединение в этой сети не живёт и ${_mins(minCycle)} (${_mins(lived)}) — '
          'до ${_hhmm(till)} проверка по расписанию, затем снова IDLE');
      return;
    }
    final next = _max(minCycle, _min(s.cycle, wanted));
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
    final t = now();
    final parts = <String>[
      for (final e in _stats.entries)
        if (e.key.startsWith('$accountId|'))
          '${e.key.substring(accountId.length + 1).isEmpty ? 'сеть' : e.key.substring(accountId.length + 1)} '
              '${_mins(e.value.cycle)}${_pauseNote(e.value.pausedTill, t)}',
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
          ..ceiling = v['x'] == null ? null : Duration(seconds: (v['x'] as num).toInt())
          ..pausedTill = v['p'] == null ? null : DateTime.fromMillisecondsSinceEpoch((v['p'] as num).toInt())
          ..pausedNet = (v['n'] as num?)?.toInt() ?? 0
          ..strikes = (v['s'] as num?)?.toInt() ?? 0;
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
    now = DateTime.now;
  }

  static _IdleStat _stat(String accountId, String kind) =>
      _stats.putIfAbsent(_key(accountId, kind), () => _IdleStat());

  static void _changed(String who, String kind, String what) {
    AppLogger.info('IMAP IDLE ($who${kind.isEmpty ? '' : ', $kind'}): $what');
    _save();
  }

  // Снимок — в момент записи, а не вызова: две записи подряд могут
  // выполниться в обратном порядке (getInstance), и старая затёрла бы новую.
  static void _save() {
    SharedPreferences.getInstance()
        .then((p) => p.setString(_prefsKey, jsonEncode(_snapshot())))
        .catchError((Object _) => false);
  }

  static Map<String, Object> _snapshot() => {
      for (final e in _stats.entries)
        if (e.value.cycle != defaultCycle || e.value.ceiling != null || e.value.strikes > 0)
          e.key: {
            'c': e.value.cycle.inSeconds,
            if (e.value.ceiling != null) 'x': e.value.ceiling!.inSeconds,
            if (e.value.pausedTill != null) 'p': e.value.pausedTill!.millisecondsSinceEpoch,
            if (e.value.pausedTill != null) 'n': e.value.pausedNet,
            if (e.value.strikes > 0) 's': e.value.strikes,
          },
      };

  static Duration _clamp(Duration d) => _max(minCycle, _min(maxCycle, d));
  static Duration _min(Duration a, Duration b) => a < b ? a : b;
  static Duration _max(Duration a, Duration b) => a > b ? a : b;

  static String _pauseNote(DateTime? till, DateTime at) =>
      till != null && at.isBefore(till) ? ' (не держится — по расписанию до ${_hhmm(till)})' : '';

  static String _hhmm(DateTime t) => '${t.hour}:${t.minute.toString().padLeft(2, '0')}';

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

  /// IDLE не держится: до какого времени и в какой сети (идентификатор
  /// Android; 0 — система сети не различает) — проверка по расписанию.
  DateTime? pausedTill;
  int pausedNet = 0;

  /// Сколько раз подряд IDLE не удержался (паузы длиннее).
  int strikes = 0;
}

/// IDLE ящика в этой сети не держится и минимального цикла — push ящика
/// стоит до [until], проверка по расписанию ([IdleTuner.pausedUntil]).
class IdleUnsuitable implements Exception {
  const IdleUnsuitable(this.until);
  final DateTime until;

  @override
  String toString() => 'IDLE не держится в этой сети — по расписанию до $until';
}

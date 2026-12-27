// lib/core/utils/clock_format.dart
// Время — в формате, который выбран в настройках телефона: 24 часа («14:30»)
// или 12 («2:30 PM»). Одно место на всё приложение: экраны, уведомления,
// виджеты и письма (решение владельца 27.12.2026: в английском интерфейсе
// список писем показывал «2:30 PM», а календарь и карточки — «14:30»).
//
// Откуда известен формат:
//  • Android — спрашиваем систему сами (канал пояса, TimeZoneBridge): Flutter
//    узнаёт о смене этой настройки только при новом запуске окна;
//  • iPhone, Windows, Linux — из настроек, которые Flutter получает от
//    системы. Пока окна нет, там всегда «12 часов» — такому ответу не верим;
//  • Mac — верим только «24 часа» (12 часов от «не знаю» не отличить);
//  • фон (уведомления, виджеты) — значение, сохранённое приложением.
// Не известен — как принято в языке интерфейса.
//
// Следит test/unit/ui_consistency_test.dart: шаблон с часами мимо этого файла
// останавливает проверки.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class ClockFormat {
  ClockFormat._();

  /// Настройка этого телефона: в копию настроек не входит (BackupService).
  static const prefKey = 'device_clock24';
  static const _channel = MethodChannel('ogneliss/time_zone');

  static bool? _phone;

  /// Система уже ответила в этом запуске ([phone] — не только сохранённое).
  static bool confirmed = false;

  /// Выбор в телефоне: true — 24 часа, false — 12, null — не известен.
  static bool? get phone => _phone;
  static set phone(bool? v) {
    if (_phone == v) return;
    _phone = v;
    _cache.clear();
  }

  // ───────────────────────── Настройка телефона ─────────────────────────

  /// Сохранённое значение — до первого кадра и для работы в фоне.
  static void restore(SharedPreferences prefs) => phone ??= prefs.getBool(prefKey);

  /// Спросить систему и запомнить. changed — формат сменился: экраны,
  /// виджеты и напоминания пора обновить (before — каким он был).
  static Future<({bool changed, bool? before})> refresh() async {
    final before = _phone;
    final now = await _ask();
    if (now != null) confirmed = true;
    if (now == null || now == before) return (changed: false, before: before);
    phone = now;
    try {
      await (await SharedPreferences.getInstance()).setBool(prefKey, now);
    } catch (_) {}
    return (changed: true, before: before);
  }

  static Future<bool?> _ask() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        final v = await _channel.invokeMethod<bool>('clock24').timeout(const Duration(milliseconds: 500));
        if (v != null) return v;
      } catch (_) {
        // Канала нет (тесты) — как на остальных платформах.
      }
    }
    return fromFlutter(WidgetsBinding.instance.platformDispatcher);
  }

  /// Значение от Flutter; null — ещё не известно.
  @visibleForTesting
  static bool? fromFlutter(PlatformDispatcher d) {
    if (d.alwaysUse24HourFormat) return true;
    if (defaultTargetPlatform == TargetPlatform.macOS) return null;
    // Без окна настройки ещё не пришли: «нет» значит «не знаю».
    final window = d.views.isNotEmpty && !d.views.first.physicalSize.isEmpty;
    return window ? false : null;
  }

  // ───────────────────────────── Шаблоны ─────────────────────────────

  static String _lang(String locale) => locale.split(RegExp('[_-]')).first.toLowerCase();

  /// Языки, где принято 12-часовое время.
  static const _twelve = {'en', 'ar', 'hi', 'ko'};

  /// Показывать 24 часа: выбор в телефоне, иначе — как принято в языке.
  static bool use24(String locale) => _phone ?? !_twelve.contains(_lang(locale));

  // Отличия языков от «HH:mm» и «h:mm a» (данные CLDR, как у intl; у тайского
  // — без слова «น.» после времени: в промежутках и колонках оно лишнее).
  static const _p24 = {
    'da': 'HH.mm', 'id': 'HH.mm', 'fi': 'H.mm', //
    'cs': 'H:mm', 'es': 'H:mm', 'he': 'H:mm', 'hu': 'H:mm', 'ja': 'H:mm', 'sk': 'H:mm', 'vi': 'H:mm',
  };
  static const _p12 = {
    'da': 'h.mm\u202fa', 'id': 'h.mm\u202fa', 'fi': 'h.mm\u202fa', //
    'ko': 'a h:mm', 'tr': 'a h:mm', 'ja': 'ah:mm', 'zh': 'ah:mm',
  };
  static const _hour12 = {'ko': 'a h시', 'tr': 'a h', 'ja': 'ah時', 'zh': 'ah时'};

  /// Шаблон времени intl. [clock24] — для рабочих изолятов: туда выбор
  /// телефона передаётся явно ([phone] там не известен).
  static String pattern(String locale, {bool seconds = false, bool? clock24}) {
    final lang = _lang(locale);
    final p = (clock24 ?? use24(locale)) ? (_p24[lang] ?? 'HH:mm') : (_p12[lang] ?? 'h:mm\u202fa');
    return seconds ? p.replaceFirstMapped(RegExp(r'([:.])mm'), (m) => '${m[0]}${m[1]}ss') : p;
  }

  // ───────────────────────────── Формат ─────────────────────────────

  static final Map<String, DateFormat> _cache = {};

  static DateFormat _make(String pattern, String locale) {
    final cached = _cache['$locale|$pattern'];
    if (cached != null) return cached;
    try {
      return _cache['$locale|$pattern'] = DateFormat(pattern, locale);
    } catch (_) {
      // Данных языка нет (ещё не загружены) — часы и минуты те же.
      return DateFormat(pattern);
    }
  }

  /// Время: «14:30» или «2:30 PM».
  static DateFormat time(String locale) => _make(pattern(locale), locale);

  /// Дата по шаблону [date] и время: «17 июл., 14:30» или «17 Jul, 2:30 PM».
  static DateFormat at(String date, String locale, {bool seconds = false, String separator = ', '}) =>
      _make('$date$separator${pattern(locale, seconds: seconds)}', locale);

  /// Подпись часа на шкале: «08:00» или «8 AM».
  static String hour(int h, String locale) {
    final p = use24(locale) ? pattern(locale) : (_hour12[_lang(locale)] ?? 'h\u202fa');
    return _make(p, locale).format(DateTime(2000, 1, 1, h));
  }

  /// Половина суток словом языка: «AM» / «PM», «午前» / «午後».
  static String half(DateTime d, String locale) => _make('a', locale).format(d);

  /// Минуты от начала суток: 450 — «07:30» или «7:30 AM».
  static String minutes(int m, String locale) {
    final s = time(locale).format(DateTime(2000, 1, 1, m ~/ 60, m % 60));
    // Конец суток — «24:00», а не «00:00».
    return m == 24 * 60 && use24(locale) ? s.replaceFirst(RegExp('^0?0'), '24') : s;
  }

  /// Время, сохранённое в настройках строкой «14:00», — в формате телефона.
  static String stored(String hhmm, String locale) {
    final p = hhmm.split(':');
    final h = int.tryParse(p.first), m = p.length > 1 ? int.tryParse(p[1]) : null;
    return h == null || m == null ? hhmm : minutes(h * 60 + m, locale);
  }
}

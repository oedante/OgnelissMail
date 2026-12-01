// lib/core/utils/category_colors.dart
// Цвет категории Outlook для календаря (замечание 10.10.2026: «цветовые
// категории сервера тоже учитывать»).
//
// Сам цвет категории хранится в «главном списке категорий» ящика, а
// ActiveSync отдаёт только название. Стандартные категории Outlook
// называются по цвету («Красная категория», «Red category», «Kategorie
// Rot»…) — цвет берём из названия. Своим категориям («Проект Н-102»)
// назначается постоянный цвет из спокойной палитры по хешу названия:
// одна категория всегда одного цвета.

import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CategoryColors {
  CategoryColors._();

  // Стандартные категории по слову-цвету в названии (на разных языках) —
  // номер цвета Outlook. 2.7.6: цвета — те же, что у категорий писем (раньше
  // у календаря были свои оттенки, и «Красная категория» в почте и в
  // календаре различалась).
  static final _byWord = <(RegExp, int)>[
    (RegExp(r'красн|\bred\b|\brot\b|\brouge\b', caseSensitive: false), 0),
    (RegExp(r'оранж|\borange\b', caseSensitive: false), 1),
    (RegExp(r'ж[её]лт|\byellow\b|\bgelb\b|\bjaune\b', caseSensitive: false), 3),
    (RegExp(r'зел[её]н|\bgreen\b|\bgr[üu]n\b|\bvert\b', caseSensitive: false), 4),
    (RegExp(r'син[яиеюй]|голуб|\bblue\b|\bblau\b|\bbleu\b', caseSensitive: false), 7),
    (RegExp(r'фиолет|лилов|\bpurple\b|\bviolet\b|\blila\b', caseSensitive: false), 8),
    // «Пурпурный» в русском Outlook — 9-й цвет (Cranberry, розово-малиновый),
    // а не лиловый (01.12.2026).
    (RegExp(r'пурпур|клюкв|малин|\bmagenta\b|\bcranberry\b|\bmaroon\b', caseSensitive: false), 9),
  ];

  /// Цвета Outlook для своих категорий (по хешу названия) и в окне выбора
  /// цвета: красная, оранжевая, персиковая, жёлтая, зелёная, бирюзовая,
  /// оливковая, синяя, фиолетовая, клюквенная, стальная, серая.
  static const paletteIndices = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12];

  /// Цвет категории по названию: из главного списка ящика (как в Outlook),
  /// стандартной — по цвету в названии, своей — постоянный цвет палитры.
  /// Один и тот же у писем и встреч.
  static Color nameColor(String name) {
    final key = name.trim().toLowerCase();
    final server = _server[key];
    if (server != null) return server;
    for (final (re, i) in _byWord) {
      if (re.hasMatch(key)) return _outlook[i];
    }
    var h = 0;
    for (final u in key.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return _outlook[paletteIndices[h % paletteIndices.length]];
  }

  // ── Главный список категорий ящика (1.6.5) ──
  // Exchange хранит его в скрытой настройке календаря CategoryList (EWS
  // GetUserConfiguration): имя и номер цвета Outlook. Берётся при
  // синхронизации календаря ящиков с EWS — тогда цвет встречи совпадает с
  // Outlook, а в окне встречи — те же категории, что в Outlook
  // («Лиловая категория», свои — «Праздники»).

  static const _prefKey = 'cat_master_v1';
  static List<({String name, Color color})> serverList = const [];
  static Map<String, Color> _server = const {};

  /// Цвета Outlook по номеру (OlCategoryColor 0–24), чуть спокойнее оригинала.
  /// 9 — «Пурпурный» (Cranberry): ярко-розовый, как в Outlook; до 01.12.2026
  /// был приглушённый B85A9E — свои категории Outlook этого цвета («Работа»,
  /// «Важное») выглядели лавандовыми, почти как «Лиловая» (замечание
  /// владельца 01.12.2026).
  static const _outlook = <Color>[
    Color(0xFFD9535F), Color(0xFFE07B39), Color(0xFFC9963A), Color(0xFFD9B23A), Color(0xFF3C9A5F),
    Color(0xFF2FA5A5), Color(0xFF8A9A4E), Color(0xFF3D7CC9), Color(0xFF8467C2), Color(0xFFD63F9F),
    Color(0xFF7A8A90), Color(0xFF55626C), Color(0xFFA0A0A0), Color(0xFF6B6B6B), Color(0xFF3B3B3B),
    Color(0xFFA4262C), Color(0xFFCA5010), Color(0xFF8E562E), Color(0xFFC19C00), Color(0xFF0B6A0B),
    Color(0xFF005B70), Color(0xFF5B6B2F), Color(0xFF004E8C), Color(0xFF5C2E91), Color(0xFF881798),
  ];

  /// Цвет Outlook по номеру; вне диапазона (−1 — «без цвета») — null.
  static Color? outlookColor(int index) =>
      index >= 0 && index < _outlook.length ? _outlook[index] : null;

  /// Номер цвета Outlook для [c]: точное совпадение, иначе ближайший.
  static int outlookIndexOf(Color c) {
    final exact = _outlook.indexWhere((o) => o.toARGB32() == c.toARGB32());
    if (exact >= 0) return exact;
    var best = 0;
    var bestD = 1 << 30;
    for (var i = 0; i < _outlook.length; i++) {
      final o = _outlook[i];
      final dr = (o.r - c.r) * 255, dg = (o.g - c.g) * 255, db = (o.b - c.b) * 255;
      final d = (dr * dr + dg * dg + db * db).round();
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }

  static void _apply(List<({String name, Color color})> list) {
    serverList = List.unmodifiable(list);
    _server = {for (final c in list) c.name.trim().toLowerCase(): c.color};
  }

  /// Прочитать сохранённый список (при запуске, в каждом изоляте).
  static void load(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(_prefKey);
      if (raw == null) return;
      final list = <({String name, Color color})>[];
      for (final m in (jsonDecode(raw) as List).whereType<Map>()) {
        final name = (m['n'] as String? ?? '').trim();
        final c = outlookColor((m['c'] as num?)?.toInt() ?? -1);
        if (name.isNotEmpty && c != null) list.add((name: name, color: c));
      }
      _apply(list);
    } catch (_) {}
  }

  /// Сохранить список с сервера: пары «имя — номер цвета Outlook».
  static Future<void> save(SharedPreferences prefs, List<({String name, int color})> raw) async {
    final kept = [for (final r in raw) if (r.name.trim().isNotEmpty && outlookColor(r.color) != null) r];
    _apply([for (final r in kept) (name: r.name.trim(), color: outlookColor(r.color)!)]);
    await prefs.setString(_prefKey, jsonEncode([for (final r in kept) {'n': r.name.trim(), 'c': r.color}]));
  }

  /// Цвет категории из главного списка ящика (как в Outlook); null — такой
  /// категории в списке нет.
  static Color? serverColor(String name) => _server[name.trim().toLowerCase()];

  /// Цвет первой категории из списка; null — категорий нет.
  static Color? of(Iterable<String> categories) {
    for (final c in categories) {
      final name = c.trim();
      if (name.isEmpty) continue;
      _noteName(name);
      return nameColor(name);
    }
    return null;
  }

  /// То же — значением ARGB для базы (CalendarEvents.colorValue).
  static int? valueOf(Iterable<String> categories) => of(categories)?.toARGB32();

  /// Стандартные цветные категории Outlook (1.6.4): цвет встречи, выбранный
  /// в приложении, уходит на сервер категорией — у Exchange нет «цвета
  /// встречи», Outlook и другие клиенты красят встречу цветом её категории.
  /// Цвета — те же, что [of] даёт этим названиям при синхронизации, поэтому
  /// выбранный кружок остаётся выбранным и после неё.
  static final presets = <({Color color, String ru, String en})>[
    (color: _outlook[0], ru: 'Красная категория', en: 'Red category'),
    (color: _outlook[1], ru: 'Оранжевая категория', en: 'Orange category'),
    (color: _outlook[3], ru: 'Желтая категория', en: 'Yellow category'),
    (color: _outlook[4], ru: 'Зеленая категория', en: 'Green category'),
    (color: _outlook[7], ru: 'Синяя категория', en: 'Blue category'),
    (color: _outlook[8], ru: 'Лиловая категория', en: 'Purple category'),
  ];

  /// Цвета стандартных категорий до 2.7.6 (у встреч, сохранённых раньше) —
  /// нынешний цвет той же категории.
  static const _legacy = <int, int>{
    0xFFC0504D: 0, 0xFFB8743A: 1, 0xFF9E8530: 3, 0xFF5B8C5A: 4, 0xFF4A78B0: 7, 0xFF7E5E9E: 8,
    // Пурпурный до 01.12.2026.
    0xFFB85A9E: 9,
  };

  /// Цвет [argb] в нынешней палитре: прежний цвет стандартной категории —
  /// её нынешний цвет, остальные — как есть.
  static int? canonical(int? argb) {
    if (argb == null) return null;
    final i = _legacy[argb];
    return i == null ? argb : _outlook[i].toARGB32();
  }

  static String _plain(String s) => s.trim().toLowerCase().replaceAll('ё', 'е');

  /// Язык названия стандартной категории: true — русское, false —
  /// английское, null — не стандартная.
  static bool? _presetRussian(String name) {
    final k = _plain(name);
    // В части версий Outlook лиловая называется «Фиолетовая категория».
    if (k == 'фиолетовая категория') return true;
    for (final p in presets) {
      if (_plain(p.ru) == k) return true;
      if (_plain(p.en) == k) return false;
    }
    return null;
  }

  /// Стандартная цветная категория Outlook по-русски или по-английски.
  static bool isStandardName(String name) => _presetRussian(name) != null;

  static bool? _seenRussian;

  static void _noteName(String name) => _seenRussian = _presetRussian(name) ?? _seenRussian;

  /// Язык стандартных категорий ящика (29.11.2026): Exchange называет их на
  /// языке ящика, а не приложения («Красная категория» или «Red category»).
  /// Берётся из [seen] (категории писем ящика), главного списка категорий и
  /// встреч, что пришли с сервера; null — не понять (тогда — по языку
  /// приложения).
  static bool? russianNames([Iterable<String> seen = const []]) {
    for (final n in seen) {
      final r = _presetRussian(n);
      if (r != null) return r;
    }
    for (final c in serverList) {
      final r = _presetRussian(c.name);
      if (r != null) return r;
    }
    return _seenRussian;
  }

  /// Стандартные категории названиями на языке ящика ([russian]).
  static List<({String name, Color color})> presetsIn({required bool russian}) =>
      [for (final p in presets) (name: russian ? p.ru : p.en, color: p.color)];

  /// Название категории для цвета [argb] (точное совпадение с [presets]);
  /// null — цвет по умолчанию, без категории. [russian] — язык ящика:
  /// названия стандартных категорий в Exchange локализованы.
  static String? categoryFor(int? argb, {required bool russian}) {
    final v = canonical(argb);
    if (v == null) return null;
    // Категории ящика — первыми: у них настоящие имена и цвета Outlook.
    for (final c in serverList) {
      if (c.color.toARGB32() == v) return c.name;
    }
    for (final p in presets) {
      if (p.color.toARGB32() == v) return russian ? p.ru : p.en;
    }
    return null;
  }

  @visibleForTesting
  static void debugReset() {
    _apply(const []);
    _seenRussian = null;
  }
}

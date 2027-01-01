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

  /// Цвета Outlook для своих категорий (по хешу названия): красный,
  /// оранжевый, персиковый, жёлтый, светло-зелёный, светло-бирюзовый,
  /// салатовый, синий, лавандовый, пурпурный, светло-серый, тёплый серый.
  /// В окне выбора цвета — все 25 ([pickerIndices]).
  static const paletteIndices = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12];

  /// Окно выбора цвета — все 25 цветов Outlook, по пять в ряд, как в Outlook.
  static const pickerIndices = <int>[
    0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 23, 24,
  ];

  /// Цвет категории по названию: из главного списка ящика (как в Outlook),
  /// стандартной — по цвету в названии, своей — постоянный цвет палитры.
  /// Один и тот же у писем и встреч.
  static Color nameColor(String name) {
    final key = name.trim().toLowerCase();
    final server = _server[key];
    if (server != null) return server;
    final starter = _starter[key];
    if (starter != null) return _outlook[starter];
    for (final (re, i) in _byWord) {
      if (re.hasMatch(key)) return _outlook[i];
    }
    var h = 0;
    for (final u in key.codeUnits) {
      h = (h * 31 + u) & 0x7fffffff;
    }
    return _outlook[paletteIndices[h % paletteIndices.length]];
  }

  /// Цвета набора «из коробки», по порядку `defaultCategories`: у всех
  /// десяти разные. По хешу «Работа» и «Проекты» обе выходили жёлтыми
  /// (владелец 01.01.2027: «категории можно развести»).
  static const starterIndices = <int>[3, 4, 7, 2, 8, 1, 10, 6, 12, 0];

  /// Набор на другом языке — из настроек (StarterSet).
  static const _starterKey = 'cat_starter_v1';
  static Map<String, int> _starter = const {'проекты': 7};

  static Future<void> saveStarter(SharedPreferences prefs, List<String> names) async {
    await prefs.setStringList(_starterKey, names);
    _loadStarter(prefs);
  }

  static void _loadStarter(SharedPreferences prefs) {
    final names = prefs.getStringList(_starterKey) ?? const [];
    _starter = {
      'проекты': 7,
      for (final (i, n) in names.indexed)
        if (i < starterIndices.length) n.trim().toLowerCase(): starterIndices[i],
    };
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

  /// Цвета категорий Outlook 2019+/365/2024 по номеру (0–24, порядок —
  /// как в окне выбора цвета Outlook, по пять в ряд). 01.12.2026, решение
  /// владельца: «стоит использовать цвета, соответствующие нашим цветам
  /// категорий» — раньше палитра была своя, «чуть спокойнее», и «Пурпурный»
  /// выглядел лавандовым. Microsoft значения не публикует: 0–10, 15, 16 —
  /// замеры Slipstick для Outlook 2019/365, остальные — по снимку палитры
  /// Outlook 2024 владельца, с поправкой цвета камеры по тем же замерам.
  /// Названия (русский Outlook): красный, оранжевый, персиковый, жёлтый,
  /// светло-зелёный · светло-бирюзовый, салатовый, синий, лавандовый,
  /// пурпурный · светло-серый, стальной, тёплый серый, серый, тёмно-серый ·
  /// тёмно-красный, тёмно-оранжевый, коричневый, золотистый, тёмно-зелёный ·
  /// бирюзовый, зелёный, тёмно-синий, тёмно-фиолетовый, тёмно-розовый.
  /// Текст метки светлого цвета — темнее ([ink]).
  static const _outlook = <Color>[
    Color(0xFFF07D88), Color(0xFFFF8C00), Color(0xFFFECB6F), Color(0xFFFFF100), Color(0xFF5FBE7D),
    Color(0xFF33BAB1), Color(0xFFA3B367), Color(0xFF55ABE5), Color(0xFFA895E2), Color(0xFFE48BB5),
    Color(0xFFB9C0CB), Color(0xFF557FA7), Color(0xFFC0BBAD), Color(0xFF8D97AE), Color(0xFF707078),
    Color(0xFFAC4E5E), Color(0xFFDF8E64), Color(0xFFC6896D), Color(0xFFDEBA3A), Color(0xFF5A8A4E),
    Color(0xFF4C9BAE), Color(0xFF7D9E4B), Color(0xFF5267AE), Color(0xFFB185C8), Color(0xFFD8659E),
  ];

  /// Цвет текста категории (название на метке, в плашке встречи): светлые
  /// цвета Outlook — жёлтый, светло-серый, персиковый — на светлом фоне не
  /// читаются, поэтому тот же оттенок темнее (контраст с белым не меньше
  /// 4,5); на тёмном фоне ([dark]) — светлее. Кружки, полоски и значки —
  /// сам цвет, как в Outlook.
  static Color ink(Color c, {bool dark = false}) {
    var h = HSLColor.fromColor(c);
    for (var i = 0; i < 25; i++) {
      final l = h.toColor().computeLuminance();
      if (dark ? l >= 0.25 : l <= 0.18) break;
      h = h.withLightness((h.lightness + (dark ? 0.04 : -0.04)).clamp(0.0, 1.0));
    }
    return h.toColor();
  }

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
    _loadStarter(prefs);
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
    // Своя палитра 2.7.6–2.7.7 (до 01.12.2026) — по номерам 0–24.
    0xFFD9535F: 0, 0xFFE07B39: 1, 0xFFC9963A: 2, 0xFFD9B23A: 3, 0xFF3C9A5F: 4,
    0xFF2FA5A5: 5, 0xFF8A9A4E: 6, 0xFF3D7CC9: 7, 0xFF8467C2: 8, 0xFFB85A9E: 9,
    0xFF7A8A90: 10, 0xFF55626C: 11, 0xFFA0A0A0: 12, 0xFF6B6B6B: 13, 0xFF3B3B3B: 14,
    0xFFA4262C: 15, 0xFFCA5010: 16, 0xFF8E562E: 17, 0xFFC19C00: 18, 0xFF0B6A0B: 19,
    0xFF005B70: 20, 0xFF5B6B2F: 21, 0xFF004E8C: 22, 0xFF5C2E91: 23, 0xFF881798: 24,
    0xFFD63F9F: 9,
  };

  /// Цвет [argb] в нынешней палитре: прежний цвет стандартной категории —
  /// её нынешний цвет, остальные — как есть.
  static int? canonical(int? argb) {
    if (argb == null) return null;
    final i = _legacy[argb];
    return i == null ? argb : _outlook[i].toARGB32();
  }

  /// Ключ настройки с цветами, выбранными пользователем (название → ARGB;
  /// пишет CategoryColorsNotifier, 2.7.5).
  static const chosenKey = 'category_colors_v1';

  /// Цвета, выбранные пользователем: название → ARGB.
  static Map<String, int> chosen(SharedPreferences p) {
    try {
      final raw = p.getString(chosenKey);
      if (raw == null) return const {};
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': (e.value as num).toInt()};
    } catch (_) {
      return const {};
    }
  }

  /// Цвет категории в приложении: выбранный пользователем (цвет прежней
  /// палитры — нынешний того же номера), иначе — по названию ([nameColor]).
  static Color colorFor(String name, Map<String, int> chosen) {
    final c = chosen[name];
    return c != null ? Color(canonical(c)!) : nameColor(name);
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

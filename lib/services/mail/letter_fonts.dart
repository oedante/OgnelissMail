// lib/services/mail/letter_fonts.dart
// Шрифты письма (27.12.2026, просьба пользователя: «можно ли выбирать шрифт
// при написании письма?»): стандартные (ComposeStyle.fonts) и свои — файлы
// TTF и OTF, те же, что для интерфейса (core/theme/ui_font_loader.dart).
//
// В письмо уходит только название шрифта: файлы шрифтов из писем почтовые
// программы вырезают, а лицензии многих шрифтов рассылать их не разрешают.
// Нет шрифта у получателя — письмо показывается запасным, похожим.

import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform;

import '../../core/theme/ui_font_loader.dart';
import 'compose_style_service.dart';
import '../../core/theme/ui_fonts.dart';

abstract final class LetterFonts {
  /// Свои шрифты без повторов: у файлов одного семейства (обычный и жирный)
  /// имя в письме — одно.
  static List<OwnFont> get own {
    final seen = {for (final f in ComposeStyle.fonts.keys) f.toLowerCase()};
    return [
      for (final f in UiFontLoader.own)
        if (seen.add(f.css.toLowerCase())) f,
    ];
  }

  /// Список шрифтов панели редактора (font_family_formats): «Название=стиль»;
  /// свои — первыми.
  static String get formats => [
        for (final f in own) '${f.css}=${ComposeStyle.ownFamily(f.css)}',
        for (final e in ComposeStyle.fonts.entries) '${e.key}=${e.value}',
      ].join(';');

  static String _norm(String css) =>
      css.replaceAll('&quot;', '"').replaceAll(RegExp('["\']'), '').replaceAll(RegExp(r'\s*,\s*'), ',').trim().toLowerCase();

  static final _standard = {for (final e in ComposeStyle.fonts.entries) _norm(e.value): e.key};
  static final _ownStack = RegExp(r'^([^,]+),arial,sans-serif$');

  /// Шрифт, выбранный в редакторе приложения: название по значению
  /// `font-family`. null — оформление другой программы. Свой шрифт — и
  /// удалённый или с другого устройства; его название — строчными.
  static String? nameOf(String css) {
    final v = _norm(css);
    return _standard[v] ?? _ownStack.firstMatch(v)?.group(1);
  }

  /// Выбран ли шрифт в редакторе приложения: стандартный из списка или один
  /// из своих. Такой шрифт подписи сохраняется, чужой — убирается.
  static bool isChosen(String css) {
    final name = nameOf(css);
    return name != null &&
        (ComposeStyle.fonts.containsKey(name) || UiFontLoader.own.any((f) => f.css.toLowerCase() == name));
  }

  /// Семейство Flutter для показа письма ([nameOf]); null — шрифт интерфейса:
  /// стандартные шрифты без засечек от него почти не отличаются. Свой шрифт
  /// ещё не загружен — загружается, письмо перерисуется.
  static String? viewFamily(String name, TargetPlatform p) {
    final apple = p == TargetPlatform.iOS || p == TargetPlatform.macOS;
    final named = apple || p == TargetPlatform.windows;
    final f = UiFontLoader.own.where((f) => f.css.toLowerCase() == name.toLowerCase()).firstOrNull;
    if (f != null) {
      if (f.isLoaded) return f.family;
      if (_asked.add(f.file)) UiFontLoader.loadOwn(only: [f]).ignore();
    }
    return switch (name) {
      'Times New Roman' || 'Georgia' => named ? name : (p == TargetPlatform.linux ? 'Noto Serif' : 'serif'),
      'Courier New' => named ? name : 'monospace',
      'Comic Sans MS' => named ? name : (p == TargetPlatform.linux ? null : 'casual'),
      _ => null,
    };
  }

  /// Семейство для поля быстрого ответа: шрифт писем ящика [name], чтобы
  /// набранное выглядело как письмо. null — шрифт интерфейса; [ownUi] — им
  /// выбран свой файл: письмо им не уйдёт, поэтому Roboto, как в редакторе.
  static String? fieldFamily(String name, TargetPlatform p, {required bool ownUi}) =>
      viewFamily(name, p) ?? (ownUi ? UiFonts.robotoFamily : null);

  /// Файлы, загрузка которых для письма уже начата.
  static final Set<String> _asked = {};

  /// Больше в окно редактора не передаётся (шрифты с иероглифами): набор —
  /// запасным шрифтом, в письмо уходит то же название.
  static const maxEditorBytes = 8 * 1024 * 1024;

  /// Файл своего шрифта для окна редактора — `data:`; null — нет или велик.
  static Future<String?> dataUri(OwnFont f) async {
    final bytes = await UiFontLoader.bytesOf(f);
    if (bytes == null || bytes.length > maxEditorBytes) return null;
    return 'data:font/ttf;base64,${base64.encode(bytes)}';
  }
}

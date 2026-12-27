// lib/services/mail/compose_style_service.dart
// Стиль текста писем (шрифт и размер) — у каждого аккаунта свой, без
// выбора — стиль по умолчанию. На телефоне шрифты по ходу письма почти не
// выбирают: стиль задаётся один раз в настройках аккаунта, редактор и
// отправленное письмо используют его.

import 'dart:convert';

import 'package:flutter_riverpod/legacy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme/ui_font_loader.dart' show OwnFont;
import '../../data/providers/shared_prefs_provider.dart';

class ComposeStyle {
  /// Ключ шрифта из [fonts] или свой шрифт ([OwnFont.css]).
  final String font;

  /// Размер в пунктах (как в Outlook).
  final int sizePt;

  const ComposeStyle({this.font = 'Calibri', this.sizePt = 11});

  /// Стиль по умолчанию — как у Outlook: Calibri 11.
  static const fallback = ComposeStyle();

  /// Шрифты: ключ → CSS-семейство с запасными вариантами (у получателя
  /// может не оказаться выбранного шрифта). По точному набору приложение
  /// узнаёт свой выбор (LetterFonts.nameOf) — отсюда Roboto и Noto Serif:
  /// «Arial, Helvetica, sans-serif» пишут и другие программы.
  static const fonts = <String, String>{
    'Calibri': 'Calibri, Carlito, Arial, sans-serif',
    'Arial': 'Arial, Helvetica, Roboto, sans-serif',
    'Segoe UI': '"Segoe UI", Roboto, Arial, sans-serif',
    'Verdana': 'Verdana, Geneva, Roboto, sans-serif',
    'Tahoma': 'Tahoma, Verdana, Roboto, sans-serif',
    'Trebuchet MS': '"Trebuchet MS", Tahoma, Roboto, sans-serif',
    'Times New Roman': '"Times New Roman", Times, "Noto Serif", serif',
    'Georgia': 'Georgia, "Noto Serif", serif',
    'Courier New': '"Courier New", Courier, "Droid Sans Mono", monospace',
    'Comic Sans MS': '"Comic Sans MS", casual, cursive',
  };

  /// Свой шрифт (файл пользователя, 27.12.2026): у получателя без этого
  /// шрифта — Arial. [name] — [OwnFont.css].
  static String ownFamily(String name) => '"$name", Arial, sans-serif';

  static const sizes = [10, 11, 12, 14];

  String get family => fonts[font] ?? ownFamily(font);

  /// CSS для тела письма.
  String get css => 'font-family:$family;font-size:${sizePt}pt';

  /// Текст письма в этом стиле — так он уходит получателю.
  String wrap(String html) => '<div style="${css.replaceAll('"', "'")}">$html</div>';

  String get label => '$font, $sizePt';

  Map<String, Object> toJson() => {'font': font, 'size': sizePt};

  factory ComposeStyle.fromJson(Map<String, dynamic> m) {
    // Не из списка — свой шрифт; имя попадает в стиль письма.
    final font = OwnFont.cssOf('${m['font'] ?? ''}');
    return ComposeStyle(font: font.isEmpty ? 'Calibri' : font, sizePt: (m['size'] as num?)?.toInt() ?? 11);
  }

  @override
  bool operator ==(Object other) =>
      other is ComposeStyle && other.font == font && other.sizePt == sizePt;

  @override
  int get hashCode => Object.hash(font, sizePt);
}

/// Стили по аккаунтам: id аккаунта → стиль. Нет записи — [ComposeStyle.fallback].
final composeStylesProvider =
    StateNotifierProvider<ComposeStylesNotifier, Map<String, ComposeStyle>>((ref) {
  return ComposeStylesNotifier(ref.watch(sharedPrefsProvider));
});

class ComposeStylesNotifier extends StateNotifier<Map<String, ComposeStyle>> {
  final SharedPreferences _prefs;
  static const _key = 'compose_styles';

  ComposeStylesNotifier(this._prefs) : super(const {}) {
    try {
      final raw = _prefs.getString(_key);
      if (raw != null) {
        final m = jsonDecode(raw) as Map<String, dynamic>;
        state = {
          for (final e in m.entries)
            e.key: ComposeStyle.fromJson(Map<String, dynamic>.from(e.value as Map)),
        };
      }
    } catch (_) {}
  }

  static ComposeStyle styleFor(Map<String, ComposeStyle> all, String? accountId) =>
      (accountId == null ? null : all[accountId]) ?? ComposeStyle.fallback;

  /// Свой шрифт [css] удалён: ящики с ним — снова шрифт по умолчанию.
  Future<void> forgetFont(String css) async {
    for (final e in Map.of(state).entries) {
      if (e.value.font == css) await set(e.key, ComposeStyle(sizePt: e.value.sizePt));
    }
  }

  /// [style] null — вернуть стиль по умолчанию.
  Future<void> set(String accountId, ComposeStyle? style) async {
    final next = Map<String, ComposeStyle>.of(state);
    if (style == null || style == ComposeStyle.fallback) {
      next.remove(accountId);
    } else {
      next[accountId] = style;
    }
    state = next;
    await _prefs.setString(
        _key, jsonEncode({for (final e in next.entries) e.key: e.value.toJson()}));
  }
}

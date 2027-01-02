// lib/core/theme/theme_palette.dart
// Палитра светлой и тёмной темы по «Оформлению» (1.9.x, просьба владельца
// 31.10.2026). У «Классики» без своего акцента — прежние цвета, цвет в цвет
// (их раньше задавал прямо AppTheme).
//
// Фон, карточки, линии и текст у всех тем одни и те же — нейтральные
// (02.01.2027, владелец: «все сливается в одно… фон не нужен вообще в
// зависимости от темы»): светлая тема — белая, карточки серые; тёмная —
// тёмно-серая, карточки светлее. Тема красит только акцент и его производные
// (кнопки, выбранное, подписи, своё письмо) — с подобранной яркостью
// ([AccentFit]). Контраст текста, карточек и линий проверяет
// test/unit/theme_presets_test.dart.

import 'package:material_ui/material_ui.dart';

import 'appearance.dart';

/// Цвета, которые тема берёт не из ColorScheme: фон экрана, карточка,
/// поле ввода, разделитель, нижняя панель, вкладки.
class ThemePalette {
  final ColorScheme scheme;
  final Color scaffold;
  final Color card;
  final Color inputFill;
  final Color divider;
  final Color navBar;

  /// Подпись и черта выбранной вкладки (светлая тема); null — по схеме.
  final Color? tab;

  const ThemePalette({
    required this.scheme,
    required this.scaffold,
    required this.card,
    required this.inputFill,
    required this.divider,
    required this.navBar,
    this.tab,
  });

  // ── Нейтральные поверхности всех тем ──
  static ColorScheme _neutral(ColorScheme s) => s.brightness == Brightness.dark
      ? s.copyWith(
          surface: const Color(0xFF121417),
          onSurface: const Color(0xFFE6E9ED),
          onSurfaceVariant: const Color(0xFFB4BBC5),
          surfaceContainerLowest: const Color(0xFF0D0F11),
          surfaceContainerLow: const Color(0xFF1B1E22),
          surfaceContainer: const Color(0xFF212529),
          surfaceContainerHigh: const Color(0xFF2A2E34),
          surfaceContainerHighest: const Color(0xFF343940),
          surfaceTint: Colors.transparent,
          outline: const Color(0xFF8A929D),
          outlineVariant: const Color(0xFF3B4149),
        )
      : s.copyWith(
          surface: Colors.white,
          onSurface: const Color(0xFF1A1F26),
          onSurfaceVariant: const Color(0xFF4A5462),
          surfaceContainerLowest: Colors.white,
          surfaceContainerLow: const Color(0xFFF1F3F5),
          surfaceContainer: const Color(0xFFEDEFF2),
          surfaceContainerHigh: const Color(0xFFE6E9ED),
          surfaceContainerHighest: const Color(0xFFDEE2E7),
          surfaceTint: Colors.transparent,
          outline: const Color(0xFF767F8C),
          outlineVariant: const Color(0xFFD2D7DD),
        );

  /// Акценты [s] на нейтральных поверхностях — общая сборка всех тем, и с
  /// цветами от обоев тоже.
  static ThemePalette on(ColorScheme s, {Color? tab}) {
    final dark = s.brightness == Brightness.dark;
    final n = _neutral(s);
    return ThemePalette(
      scheme: n,
      scaffold: n.surface,
      // Карточку отделяет тон, без рамки.
      card: dark ? n.surfaceContainer : n.surfaceContainerLow,
      // Поле видно и на фоне экрана, и на карточке.
      inputFill: dark ? n.surfaceContainerHigh : const Color(0xFFE8EBEF),
      divider: dark ? const Color(0xFF2D3238) : const Color(0xFFDFE3E8),
      navBar: n.surface,
      tab: tab,
    );
  }

  // ── «Классика» ──
  static const _brandBlue = Color(0xFF1D4F91);

  // Палитры «Классики» постоянны — строятся один раз (ColorScheme.fromSeed
  // не бесплатен, а тема собирается заново при каждой смене настроек).
  static final ThemePalette _classicLightMemo = _classicLight();
  static final ThemePalette _classicDarkMemo = _classicDark();

  static ThemePalette _classicLight() => on(
    ColorScheme.fromSeed(seedColor: _brandBlue).copyWith(
      primary: _brandBlue,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFD9E5F6),
      onPrimaryContainer: const Color(0xFF0B2545),
      secondary: const Color(0xFF4A5A70),
      onSecondary: Colors.white,
      // Выбранные/активные элементы (навигация, чипы) — мягкая
      // голубая заливка с тёмно-синим текстом, без яркого акцента.
      secondaryContainer: const Color(0xFFDCE6F3),
      onSecondaryContainer: const Color(0xFF13263F),
      tertiary: const Color(0xFFA35A0B),
      onTertiary: Colors.white,
    ),
    tab: _brandBlue,
  );

  static ThemePalette _classicDark() => on(
    ColorScheme.fromSeed(seedColor: _brandBlue, brightness: Brightness.dark).copyWith(
      primary: const Color(0xFF9DBDEB),
      onPrimary: const Color(0xFF0B2545),
      primaryContainer: const Color(0xFF233E63),
      onPrimaryContainer: const Color(0xFFD9E5F6),
      secondary: const Color(0xFFB4C1D3),
      onSecondary: const Color(0xFF1B2533),
      secondaryContainer: const Color(0xFF2A3A50),
      onSecondaryContainer: const Color(0xFFDCE6F3),
      tertiary: const Color(0xFFF0B866),
      onTertiary: const Color(0xFF3A2200),
    ),
  );

  // ── «Малахит»: значения концепции владельца (02.01.2027,
  // docs/design/MALACHITE.md, раздел «Цвета»). Контраст пар «текст — фон» —
  // theme_presets_test.
  static const malachite = Color(0xFF075E57);
  static const malachiteMint = Color(0xFFA2E8C7);
  static final ThemePalette _malachiteLightMemo = _malachiteLight();
  static final ThemePalette _malachiteDarkMemo = _malachiteDark();

  static ThemePalette _malachiteLight() => on(
    ColorScheme.fromSeed(seedColor: malachite).copyWith(
      primary: malachite,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xFFC9EBDF),
      onPrimaryContainer: malachite,
      secondary: const Color(0xFF415958),
      onSecondary: Colors.white,
      // Выбранная строка, вкладка, плашка — светлая мята.
      secondaryContainer: const Color(0xFFD7F0E7),
      onSecondaryContainer: malachite,
      // Внешний адресат и предупреждения.
      tertiary: const Color(0xFF81400A),
      onTertiary: Colors.white,
      tertiaryContainer: const Color(0xFFFFF1DC),
      onTertiaryContainer: const Color(0xFF81400A),
    ),
    tab: malachite,
  );

  static ThemePalette _malachiteDark() => on(
    ColorScheme.fromSeed(seedColor: malachite, brightness: Brightness.dark).copyWith(
      primary: malachiteMint,
      onPrimary: const Color(0xFF0D352E),
      primaryContainer: const Color(0xFF285C57),
      onPrimaryContainer: const Color(0xFFF6FAF9),
      secondary: const Color(0xFFC6D9D9),
      onSecondary: const Color(0xFF152937),
      secondaryContainer: const Color(0xFF214849),
      onSecondaryContainer: const Color(0xFFF6FAF9),
      tertiary: const Color(0xFFF0B866),
      onTertiary: const Color(0xFF3A2200),
      tertiaryContainer: const Color(0xFF4A3310),
      onTertiaryContainer: const Color(0xFFFFDDB0),
    ),
  );

  /// Светлая палитра для [a].
  static ThemePalette light(Appearance a) => _build(a, Brightness.light);

  /// Тёмная палитра для [a] (AMOLED поверх неё делает AppTheme.amoledTheme).
  static ThemePalette dark(Appearance a) => _build(a, Brightness.dark);

  static ThemePalette _build(Appearance a, Brightness b) {
    final dark = b == Brightness.dark;
    // Основа — готовая палитра: «Малахит» или «Классика» (от неё же строятся
    // остальные темы).
    final classic = a.preset == ThemePreset.malachite
        ? (dark ? _malachiteDarkMemo : _malachiteLightMemo)
        : (dark ? _classicDarkMemo : _classicLightMemo);
    if (a.classicColors || a.malachiteColors) {
      final s = classic.scheme;
      Color fit(Color c, Color bg) => AccentFit.keep(c, bg, dark: dark, colorBlind: a.colorBlind);
      final p = fit(s.primary, s.surfaceContainerHighest);
      // Подпись на мятной плашке — тоже с учётом коррекции цвета.
      final onP = fit(s.onPrimaryContainer, s.primaryContainer);
      final onS = fit(s.onSecondaryContainer, s.secondaryContainer);
      if (p == s.primary && onP == s.onPrimaryContainer && onS == s.onSecondaryContainer) return classic;
      return ThemePalette(
        scheme: s.copyWith(primary: p, onPrimaryContainer: onP, onSecondaryContainer: onS),
        scaffold: classic.scaffold,
        card: classic.card,
        inputFill: classic.inputFill,
        divider: classic.divider,
        navBar: classic.navBar,
        tab: dark ? null : p,
      );
    }
    final spec = PresetSpec.of(a.preset);
    final s = classic.scheme;
    // Акцент как текст должен читаться на самой тёмной (в светлой теме) или
    // самой светлой (в тёмной) поверхности, где бывает текст.
    final base = a.accent != null ? Color(a.accent!) : spec.accent;
    final fitOn = s.surfaceContainerHighest;
    final p = dark
        ? AccentFit.dark(base, fitOn, colorBlind: a.colorBlind)
        : AccentFit.light(base, fitOn, colorBlind: a.colorBlind);
    final hp = HSLColor.fromColor(base);
    final hue = hp.hue;
    double sat(double max) => hp.saturation < max ? hp.saturation : max;
    Color c(double maxSat, double l) => AccentFit.hsl(hue, sat(maxSat), l);

    return on(
      ColorScheme.fromSeed(seedColor: p, brightness: b).copyWith(
      primary: p,
      onPrimary: dark ? c(0.72, 0.14) : Colors.white,
      primaryContainer: dark ? c(0.48, 0.26) : c(0.65, 0.91),
      onPrimaryContainer: dark ? c(0.65, 0.91) : c(0.72, 0.16),
      secondary: dark ? c(0.24, 0.77) : c(0.20, 0.365),
      onSecondary: dark ? c(0.31, 0.15) : Colors.white,
      secondaryContainer: dark ? c(0.31, 0.24) : c(0.48, 0.91),
      onSecondaryContainer: dark ? c(0.48, 0.91) : c(0.54, 0.16),
      tertiary: s.tertiary,
      onTertiary: s.onTertiary,
    ),
      tab: dark ? null : p,
    );
  }

  /// Акцент темы [p] для показа на плитке и в образцах (светлый или тёмный).
  static Color accentOf(Appearance a, Brightness b) => (b == Brightness.dark ? dark(a) : light(a)).scheme.primary;
}

// Цветовые темы и акценты «Оформления» (1.9.x, просьба владельца
// 31.10.2026): текст во всех темах — светлых, тёмных и AMOLED, со своим
// акцентом и с оттенком ленты — не ниже нормы WCAG AA (4,5:1).

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/features/mail/providers/account_look.dart';
import 'package:ogneliss/core/theme/appearance.dart';
import 'package:ogneliss/core/theme/ogneliss_look.dart';
import 'package:ogneliss/core/theme/theme_palette.dart';
import 'package:ogneliss/core/theme/color_blind.dart';

const _aa = 4.5;

/// Пары «текст — фон», которые встречаются в приложении.
Map<String, (Color, Color)> _pairs(ThemeData t) {
  final s = t.colorScheme;
  final look = t.extension<AppearanceLook>()!;
  final list = look.listFill ?? s.surface;
  final card = t.cardTheme.color ?? s.surface;
  return {
    'onSurface/surface': (s.onSurface, s.surface),
    'onSurfaceVariant/surface': (s.onSurfaceVariant, s.surface),
    'onSurface/scaffold': (s.onSurface, t.scaffoldBackgroundColor),
    'onSurfaceVariant/scaffold': (s.onSurfaceVariant, t.scaffoldBackgroundColor),
    'onSurface/card': (s.onSurface, card),
    'onSurfaceVariant/card': (s.onSurfaceVariant, card),
    'onSurface/high': (s.onSurface, s.surfaceContainerHigh),
    'onSurfaceVariant/highest': (s.onSurfaceVariant, s.surfaceContainerHighest),
    'onSurface/list': (s.onSurface, list),
    'onSurfaceVariant/list': (s.onSurfaceVariant, list),
    // Непрочитанная строка — ещё чуть акцента поверх фона ленты.
    'onSurface/unread': (s.onSurface, Color.alphaBlend(s.primary.withValues(alpha: 0.035), list)),
    'primary/surface': (s.primary, s.surface),
    'primary/scaffold': (s.primary, t.scaffoldBackgroundColor),
    'primary/card': (s.primary, card),
    'primary/list': (s.primary, list),
    'primary/highest': (s.primary, s.surfaceContainerHighest),
    'onPrimary/primary': (s.onPrimary, s.primary),
    'onPrimaryContainer/primaryContainer': (s.onPrimaryContainer, s.primaryContainer),
    'onSecondaryContainer/secondaryContainer': (s.onSecondaryContainer, s.secondaryContainer),
    'onSecondary/secondary': (s.onSecondary, s.secondary),
    'onSurface/navBar': (s.onSurface, t.navigationBarTheme.backgroundColor ?? s.surface),
    'onSurface/input': (s.onSurface, t.inputDecorationTheme.fillColor ?? s.surface),
    // Приглушённый текст (подписи, вторичное) — полупрозрачный поверх фона
    // (внешний аудит 05.12.2026: на светлых темах было ниже AA).
    for (final (n, bg) in [
      ('surface', s.surface),
      ('scaffold', t.scaffoldBackgroundColor),
      ('card', card),
      ('high', s.surfaceContainerHigh),
      ('highest', s.surfaceContainerHighest),
      ('list', list),
      ('input', t.inputDecorationTheme.fillColor ?? s.surface),
    ])
      'muted/$n': (Color.alphaBlend(AppColors.mutedOn(t), bg), bg),
    // Время обновления и ящик — мелко в шапке ленты (ревью 01.01.2027):
    // шапка темы и шапка цвета ящика.
    for (final (n, bg) in [
      ('bar', t.appBarTheme.backgroundColor ?? s.surface),
      ('navBar', t.navigationBarTheme.backgroundColor ?? s.surface),
      for (final c in const [0xFF1565C0, 0xFF2E7D32, 0xFFC62828, 0xFF6A1B9A, 0xFFEF6C00, 0xFF00838F])
        ('box${c.toRadixString(16)}', headerLook(AccountHeaderStyle.tint, Color(c), t).background!),
    ])
      'mutedBar/$n': (Color.alphaBlend(AppColors.mutedOnBar(t), bg), bg),
    // Беседа: фон, дата, чужое и своё письмо (27.12.2026).
    for (final (n, bg) in [
      ('thread', AppColors.threadFill(t)),
      ('threadChip', AppColors.threadChip(t)),
      ('threadOther', AppColors.threadCard(t)),
      ('threadMine', AppColors.threadCard(t, mine: true)),
    ]) ...{
      'onSurface/$n': (s.onSurface, bg),
      'muted/$n': (Color.alphaBlend(AppColors.threadMuted(t), bg), bg),
    },
  };
}

void _expectAA(String what, ThemeData t, {int colorBlind = 0}) {
  for (final e in _pairs(t).entries) {
    final c = AccentFit.seen(e.value.$1, e.value.$2, colorBlind);
    expect(c, greaterThanOrEqualTo(_aa), reason: '$what: ${e.key} = ${c.toStringAsFixed(2)}');
  }
}

List<(String, ThemeData)> _themes(Appearance a) => [
  ('light', AppTheme.lightTheme(1.0, appearance: a)),
  ('dark', AppTheme.darkTheme(1.0, appearance: a)),
  ('amoled', AppTheme.amoledTheme(1.0, appearance: a)),
  ('reading', AppTheme.readingTheme(1.0, appearance: a)),
];

void main() {
  /// Светлота на глаз (CIE L*), 0–100.
  double light(Color c) {
    final y = c.computeLuminance();
    return y > 0.008856 ? 116 * math.pow(y, 1 / 3) - 16 : 903.3 * y;
  }

  // 02.01.2027, владелец: «все сливается в одно… фон не нужен вообще в
  // зависимости от темы».
  test('фон, карточки, линии и текст — одни у всех тем, без оттенка, и видны', () {
    for (final dark in [false, true]) {
      ThemeData of(Appearance a, {ColorScheme? wall}) => dark
          ? AppTheme.darkTheme(1.0, appearance: a, dynamicScheme: wall)
          : AppTheme.lightTheme(1.0, appearance: a, dynamicScheme: wall);
      List<Color> flat(ThemeData t) => [
            t.scaffoldBackgroundColor,
            t.appBarTheme.backgroundColor!,
            t.drawerTheme.backgroundColor!,
            t.cardTheme.color!,
            t.inputDecorationTheme.fillColor!,
            t.dividerTheme.color!,
            t.bottomSheetTheme.backgroundColor!,
            t.dialogTheme.backgroundColor!,
            t.colorScheme.surface,
            t.colorScheme.onSurface,
            t.colorScheme.onSurfaceVariant,
            t.colorScheme.outlineVariant,
          ];
      final base = of(const Appearance());
      final wall = ColorScheme.fromSeed(
          seedColor: const Color(0xFFD81B60), brightness: dark ? Brightness.dark : Brightness.light);
      for (final t in [
        for (final p in ThemePreset.values) ...[
          of(Appearance(preset: p)),
          of(Appearance(preset: p, accent: 0xFFC62828)),
        ],
        of(const Appearance(), wall: wall),
      ]) {
        expect(flat(t), flat(base));
        expect(t.extension<AppearanceLook>()!.listFill, isNull, reason: 'лента — фоном экрана');
      }
      final s = base.colorScheme;
      final bg = base.scaffoldBackgroundColor;
      if (!dark) expect(bg, Colors.white);
      expect(base.appBarTheme.backgroundColor, bg);
      expect(base.drawerTheme.backgroundColor, bg);
      // Почти без цвета: каналы расходятся не больше чем на 12 из 255.
      for (final c in [bg, base.cardTheme.color!, s.surfaceContainerLow, s.surfaceContainerHigh]) {
        final ch = [c.r, c.g, c.b];
        expect((ch.reduce(math.max) - ch.reduce(math.min)) * 255, lessThan(12), reason: '$c');
      }
      // Карточка — не меньше 4 единиц светлоты от фона (было 2,5), линия
      // между строками — от 1,25:1, рамка области и поля — от 1,4:1 и 3:1.
      expect((light(bg) - light(base.cardTheme.color!)).abs(), greaterThan(4));
      expect(AccentFit.contrast(base.dividerTheme.color!, bg), greaterThan(1.25));
      expect(AccentFit.contrast(s.outlineVariant, bg), greaterThan(1.4));
      expect(AccentFit.contrast(s.outline, bg), greaterThan(3));
      // Текст — с запасом: основной 12:1, вторичный 7:1.
      expect(AccentFit.contrast(s.onSurface, bg), greaterThan(12));
      expect(AccentFit.contrast(s.onSurfaceVariant, bg), greaterThan(7));
    }
  });

  test('выбранное и «своё» — цветом темы, отличимы от фона и карточки', () {
    for (final p in ThemePreset.values) {
      for (final (name, t) in _themes(Appearance(preset: p))) {
        final s = t.colorScheme;
        final what = '${p.name}/$name';
        expect((light(s.secondaryContainer) - light(t.scaffoldBackgroundColor)).abs(), greaterThan(5), reason: what);
        expect(AccentFit.contrast(s.primary, t.scaffoldBackgroundColor), greaterThan(4.5), reason: what);
      }
    }
  });

  test('«Классика» без своего акцента — фирменный синий', () {
    final t = AppTheme.lightTheme(1.0);
    expect(t.colorScheme.primary, AppColors.brandBlue);
    expect(AppTheme.darkTheme(1.0).colorScheme.primary, const Color(0xFF9DBDEB));
    expect(t.extension<AppearanceLook>()!.listFill, isNull);
  });

  for (final p in ThemePreset.values) {
    for (final tint in ListTint.values) {
      test('тема ${p.name}, оттенок ${tint.name} — AA', () {
        for (final (name, t) in _themes(Appearance(preset: p, tint: tint))) {
          _expectAA('${p.name}/$name/${tint.name}', t);
        }
      });
    }
  }

  // 27.12.2026, замечание владельца: «в беседе фон ленты сливается с
  // сообщениями» — с оттенком «Оформления» разница была меньше 1 %.
  test('беседа: письма отличимы от фона и друг от друга в любой теме', () {
    for (final p in ThemePreset.values) {
      for (final tint in ListTint.values) {
        for (final (name, t) in _themes(Appearance(preset: p, tint: tint))) {
          final bg = light(AppColors.threadFill(t));
          final other = light(AppColors.threadCard(t));
          final mine = light(AppColors.threadCard(t, mine: true));
          final what = '${p.name}/$name/${tint.name}: фон ${bg.toStringAsFixed(1)}, '
              'чужое ${other.toStringAsFixed(1)}, своё ${mine.toStringAsFixed(1)}';
          // «Чтение» и AMOLED — ещё и с рамкой карточки.
          // Порог 2,8 — как у белых карточек настроек на фоне экрана.
          final min = t.extension<OgnelissLook>()?.cardBorder ?? false ? 2.0 : 2.8;
          expect((bg - other).abs(), greaterThan(min), reason: what);
          expect((bg - mine).abs(), greaterThan(3.5), reason: what);
          expect((other - mine).abs(), greaterThan(3.5), reason: what);
          // Фон беседы — светло-серый, не темнее (замечание владельца
          // 02.01.2027: «в теме слишком тёмный фон»; было 90–93).
          if (name.startsWith('light')) expect(bg, greaterThan(94.5), reason: what);
        }
      }
    }
  });

  // 27.12.2026: коррекция цвета осветляла синие и зелёные акценты — надписи на
  // кнопках бирюзовой темы опускались до 3,2 : 1.
  test('режимы для дальтоников: темы и готовые акценты — AA и после коррекции цвета', () {
    for (var mode = 1; mode <= 3; mode++) {
      for (final p in ThemePreset.values) {
        for (final accent in [null, for (final c in accentSwatches) c.toARGB32()]) {
          for (final (name, t) in _themes(Appearance(preset: p, accent: accent, colorBlind: mode))) {
            _expectAA('режим $mode ${p.name}/$name/${accent?.toRadixString(16)}', t, colorBlind: mode);
          }
        }
      }
    }
  });

  test('коррекция цвета не трогает серые', () {
    for (var mode = 1; mode <= 3; mode++) {
      final c = colorBlindSeen(const Color(0xFF808080), mode);
      expect(c.r, closeTo(0x80 / 255, 0.002));
      expect(c.g, closeTo(0x80 / 255, 0.002));
      expect(c.b, closeTo(0x80 / 255, 0.002));
    }
  });

  test('готовые акценты в каждой теме — AA', () {
    for (final p in ThemePreset.values) {
      for (final c in accentSwatches) {
        for (final (name, t) in _themes(Appearance(preset: p, accent: c.toARGB32(), tint: ListTint.soft))) {
          _expectAA('${p.name}/$name/${c.toARGB32().toRadixString(16)}', t);
        }
      }
    }
  });

  test('свой цвет: любой тон и насыщенность — AA', () {
    for (var hue = 0.0; hue < 360; hue += 15) {
      for (final sat in const [0.0, 0.3, 0.6, 1.0]) {
        for (final light in const [0.15, 0.5, 0.85]) {
          final c = AccentFit.hsl(hue, sat, light);
          for (final p in const [ThemePreset.classic, ThemePreset.sunset, ThemePreset.midnight]) {
            for (final (name, t) in _themes(Appearance(preset: p, accent: c.toARGB32()))) {
              _expectAA('${p.name}/$name/h$hue s$sat l$light', t);
            }
          }
        }
      }
    }
  });

  test('цветовые темы различимы между собой', () {
    final fills = {
      for (final p in ThemePreset.values) ThemePalette.light(Appearance(preset: p)).scheme.primary.toARGB32(),
    };
    expect(fills.length, ThemePreset.values.length);
  });

  test('скругление: среднее — как было, малое и большое меняют формы', () {
    RoundedRectangleBorder card(CornerSize c) =>
        AppTheme.lightTheme(1.0, appearance: Appearance(corners: c)).cardTheme.shape! as RoundedRectangleBorder;
    expect(card(CornerSize.medium).borderRadius, BorderRadius.circular(16));
    expect(card(CornerSize.small).borderRadius, BorderRadius.circular(8));
    expect(card(CornerSize.large).borderRadius, BorderRadius.circular(16 * 1.4));
    final sheet =
        AppTheme.lightTheme(1.0, appearance: const Appearance(corners: CornerSize.large)).bottomSheetTheme.shape!
            as RoundedRectangleBorder;
    expect(sheet.borderRadius, const BorderRadius.vertical(top: Radius.circular(32)));
  });

  test('высокий контраст: оттенка ленты нет', () {
    final t = AppTheme.lightTheme(1.0, highContrast: true, appearance: const Appearance(tint: ListTint.soft));
    expect(t.extension<AppearanceLook>()!.listFill, isNull);
  });

  // 26.12.2026: плашки адресатов в высоком контрасте были красными — у
  // подложки не было своего цвета, и она бралась у secondary.
  test('Высокий контраст: плашки — свой цвет, надпись не ниже 7:1', () {
    for (final (name, t) in [
      ('light', AppTheme.lightTheme(1.0, highContrast: true)),
      ('dark', AppTheme.darkTheme(1.0, highContrast: true)),
      ('amoled', AppTheme.amoledTheme(1.0, highContrast: true)),
    ]) {
      final s = t.colorScheme;
      expect(s.secondaryContainer, isNot(s.secondary), reason: name);
      expect(AccentFit.contrast(s.onSecondaryContainer, s.secondaryContainer), greaterThanOrEqualTo(7), reason: name);
    }
  });
}

// «Скругление» из «Оформления» — на всё приложение (владелец 02.01.2027: «про
// радиусы — это ко всему приложению»): формы темы, лестница Radii и кнопка
// внутри скруглённой области.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/appearance.dart';
import 'package:ogneliss/core/theme/tokens.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart' show BarIsland;

double _radius(ShapeBorder? shape) =>
    (shape! as RoundedRectangleBorder).borderRadius.resolve(TextDirection.ltr).topRight.x;

void main() {
  tearDown(() => Radii.scale = 1);

  for (final corners in CornerSize.values) {
    test('темы: кнопки, сегменты, подсказки и боковая панель — ×${corners.name}', () {
      final a = Appearance(corners: corners);
      final k = a.radiusScale;
      Radii.scale = k;
      for (final t in [
        AppTheme.lightTheme(1.0, appearance: a),
        AppTheme.darkTheme(1.0, appearance: a),
        AppTheme.amoledTheme(1.0, appearance: a),
        AppTheme.lightTheme(1.0, highContrast: true, appearance: a),
      ]) {
        for (final st in [
          t.filledButtonTheme.style,
          t.textButtonTheme.style,
          t.outlinedButtonTheme.style,
          t.segmentedButtonTheme.style,
        ]) {
          expect(_radius(st!.shape!.resolve(const {})), closeTo(Radii.of(Radii.chip), 0.01));
        }
        expect(_radius(t.drawerTheme.shape), closeTo(Radii.of(Radii.field), 0.01));
        expect(_radius(t.dialogTheme.shape), closeTo(Radii.of(Radii.panel), 0.01));
        final tip = (t.tooltipTheme.decoration! as BoxDecoration).borderRadius!.resolve(TextDirection.ltr);
        expect(tip.topLeft.x, closeTo(Radii.of(Radii.small), 0.01));
      }
    });

    test('кнопка в острове: дуги с общим центром — ${corners.name}', () {
      Radii.scale = Appearance(corners: corners).radiusScale;
      for (final gap in [Space.xs, Space.s, Space.m]) {
        expect(BarIsland.innerRadius(gap) + gap, closeTo(Radii.of(Radii.panel), 0.01));
      }
      expect(BarIsland.innerRadius(100), 0, reason: 'не уходит в минус');
    });
  }

  test('капсула: полукруг, а при малом скруглении — угол, как у остальных', () {
    expect(Radii.capsule(40), 20);
    expect(Radii.capsuleShape, isA<StadiumBorder>());
    Radii.scale = const Appearance(corners: CornerSize.small).radiusScale;
    expect(Radii.capsule(40), Radii.of(Radii.field));
    expect(Radii.capsule(8), 4, reason: 'низкая метка не круглее полукруга');
    expect(Radii.capsuleShape, isA<RoundedRectangleBorder>());
  });
}

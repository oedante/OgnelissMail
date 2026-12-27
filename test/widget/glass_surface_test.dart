// Стекло приложения (27.12.2026): остров и плавающие кнопки из одного
// материала; оттенок кнопки сохраняется, подпись читается, при высоком
// контрасте и «Понижении прозрачности» — плотная подложка.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/platform/reduce_transparency.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/widgets/common/glass_surface.dart';

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  Future<void> show(WidgetTester tester, ThemeData theme, Widget fab) => tester.pumpWidget(MaterialApp(
        theme: theme,
        home: Scaffold(body: const SizedBox.expand(), floatingActionButton: fab),
      ));

  Material surface(WidgetTester tester) =>
      tester.widget<Material>(find.descendant(of: find.byType(GlassSurface), matching: find.byType(Material)).first);

  testWidgets('кнопка — стекло своего оттенка, нажимается', (tester) async {
    for (final theme in [AppTheme.lightTheme(1.0), AppTheme.darkTheme(1.0)]) {
      var taps = 0;
      await show(tester, theme, AppFab(icon: const Icon(Icons.add), tooltip: 'Создать', onPressed: () => taps++));
      await tester.pumpAndSettle();
      final c = surface(tester).color!;
      expect(c.withValues(alpha: 1), theme.colorScheme.primaryContainer.withValues(alpha: 1));
      expect(c.a, inInclusiveRange(GlassSurface.alpha - 0.01, GlassSurface.alphaOverWeb + 0.01));
      expect(find.byType(BackdropFilter), findsOneWidget);
      expect(tester.getSize(find.byType(AppFab)), const Size(56, 56));
      await tester.tap(find.byType(AppFab));
      expect(taps, 1);
    }
  });

  testWidgets('маленькая кнопка — 40 на вид, 48 под палец', (tester) async {
    var taps = 0;
    await show(tester, AppTheme.lightTheme(1.0),
        AppFab.small(icon: const Icon(Icons.add), tooltip: 'Вниз', onPressed: () => taps++));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(AppFab)), const Size(48, 48));
    expect(tester.getSize(find.byType(GlassSurface)), const Size(40, 40));
    await tester.tapAt(tester.getTopLeft(find.byType(AppFab)) + const Offset(1, 24));
    expect(taps, 1, reason: 'край области нажатия');
  });

  testWidgets('высокий контраст и «Понижение прозрачности» — плотная, без размытия', (tester) async {
    final fab = AppFab.extended(icon: const Icon(Icons.add), label: 'Добавить', onPressed: () {});
    await show(tester, AppTheme.lightTheme(1.0, highContrast: true), fab);
    await tester.pumpAndSettle();
    expect(surface(tester).color!.a, 1);
    expect(find.byType(BackdropFilter), findsNothing);
    addTearDown(() => ReduceTransparency.on.value = false);
    ReduceTransparency.on.value = true;
    await show(tester, AppTheme.lightTheme(1.0), fab);
    await tester.pumpAndSettle();
    expect(surface(tester).color!.a, 1);
    expect(find.byType(BackdropFilter), findsNothing);
  });

  testWidgets('кнопка на острове: своего размытия нет', (tester) async {
    await show(
      tester,
      AppTheme.lightTheme(1.0),
      GlassSurface(
        color: Colors.blue,
        foreground: Colors.white,
        radius: BorderRadius.circular(20),
        onGlass: true,
        child: const SizedBox.square(dimension: 48),
      ),
    );
    expect(find.byType(BackdropFilter), findsNothing);
  });

  test('подпись читается над пустым фоном и над плотным текстом', () {
    for (final theme in [AppTheme.lightTheme(1.0), AppTheme.darkTheme(1.0)]) {
      final s = theme.colorScheme;
      for (final (tint, fg) in [(s.primaryContainer, s.onPrimaryContainer), (s.primary, s.onPrimary)]) {
        final a = GlassSurface.tintAlpha(tint, fg, surface: s.surface, onSurface: s.onSurface);
        for (final behind in [s.surface, Color.lerp(s.surface, s.onSurface, 0.5)!]) {
          final got = _contrast(fg, Color.alphaBlend(tint.withValues(alpha: a), behind));
          expect(got, greaterThanOrEqualTo(4.4), reason: '${theme.brightness.name}, $tint, непрозрачность $a');
        }
      }
    }
  });
}

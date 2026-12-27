// Мелочи доступности (27.12.2026): время на отмену, «Уменьшить движение»,
// описание картинки в письме, «Деловой стиль» в полоске диктовки.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/utils/action_time.dart';
import 'package:ogneliss/core/utils/motion.dart';
import 'package:ogneliss/features/compose/widgets/mail_editor.dart' show imageAltFromName;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('«Время на отмену действия»: своё — больше обычного и помнится', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ActionTime.restore(prefs);
    addTearDown(() => ActionTime.set(prefs, 0));
    const usual = Duration(seconds: 7);
    expect(ActionTime.of(usual), usual);
    await ActionTime.set(prefs, 30);
    expect(ActionTime.of(usual), const Duration(seconds: 30));
    ActionTime.restore(prefs);
    expect(ActionTime.seconds, 30);
    // Уже долгую плашку настройка не укорачивает.
    expect(ActionTime.of(const Duration(seconds: 45)), const Duration(seconds: 45));
  });

  test('описание картинки — из имени файла, имя камеры не читается', () {
    expect(imageAltFromName('Смета_корпус-2.png'), 'Смета корпус-2');
    expect(imageAltFromName('План этажа.jpeg'), 'План этажа');
    for (final n in ['IMG_2041.jpg', '1000012345.jpg', 'Screenshot_20261227.png', 'image.png', 'PXL_2026.jpg']) {
      expect(imageAltFromName(n), isNull, reason: n);
    }
  });

  testWidgets('«Уменьшить движение»: к началу списка — сразу', (tester) async {
    for (final off in [true, false]) {
      final c = ScrollController(initialScrollOffset: 900);
      late BuildContext ctx;
      await tester.pumpWidget(MaterialApp(
        key: ValueKey(off),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: off),
          child: Builder(builder: (context) {
            ctx = context;
            return ListView(controller: c, children: [for (var i = 0; i < 60; i++) SizedBox(height: 60, child: Text('$i'))]);
          }),
        ),
      ));
      Motion.scrollTo(ctx, c, 0);
      await tester.pump(const Duration(milliseconds: 16));
      expect(c.offset, off ? 0 : greaterThan(0));
      await tester.pumpAndSettle();
      expect(c.offset, 0);
      c.dispose();
    }
  });
}

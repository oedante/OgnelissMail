// Фото не открылось — буквы или другое фото того же адреса, а не пустой
// цветной круг (замечание владельца 19.12.2026: контакт со звёздочкой в
// разделе VIP — пустой круг, без звёздочки — с фото).
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/widgets/common/hero_email_transition.dart';
import 'package:ogneliss/widgets/common/person_photo.dart';

const _png1x1 =
    'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
// Не картинка: раскодировать нельзя (как ссылка, которая не открылась).
const _broken = 'data:image/png;base64,AAECAwQFBgcICQoLDA0ODw==';

Future<void> _show(WidgetTester t, {required String photo, Map<String, String> map = const {}}) async {
  await t.pumpWidget(ProviderScope(
    overrides: [personPhotosProvider.overrideWith((ref) => Stream.value(map))],
    child: MaterialApp(
      home: Scaffold(
        body: Center(
          child: HeroEmailAvatar(
            emailId: 'c1',
            initial: 'Б',
            color: Colors.green,
            email: 'b@example.com',
            photo: photo,
            hero: false,
            radius: 22,
          ),
        ),
      ),
    ),
  ));
  // Раскодирование картинки — настоящее, вне поддельного времени теста.
  for (var i = 0; i < 5; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
    await t.pump();
  }
}

void main() {
  testWidgets('фото не открылось — буквы', (t) async {
    await _show(t, photo: _broken);
    expect(find.text('Б'), findsOneWidget);
    expect(find.byType(RawImage), findsNothing);
  });

  testWidgets('фото не открылось — второе фото того же адреса', (t) async {
    await _show(t, photo: _broken, map: {'b@example.com': _png1x1});
    expect(find.text('Б'), findsNothing);
    expect(find.byType(RawImage), findsOneWidget);
  });

  testWidgets('рабочее фото — фото, размер прежний', (t) async {
    await _show(t, photo: _png1x1);
    expect(find.byType(RawImage), findsOneWidget);
    expect(find.text('Б'), findsNothing);
    expect(t.getSize(find.byType(HeroEmailAvatar)), const Size(44, 44));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/category_colors.dart';
import 'package:ogneliss/features/settings/providers/categories_provider.dart' show categoryColor;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(CategoryColors.debugReset);
  test('стандартные категории Outlook — цвет по названию', () {
    final red = CategoryColors.of(['Красная категория']);
    expect(red, isNotNull);
    expect(CategoryColors.of(['Red category']), red);
    expect(CategoryColors.of(['Kategorie Rot']), red);
    expect(CategoryColors.of(['Синяя категория']), CategoryColors.of(['Blue category']));
  });

  test('своя категория — постоянный цвет; без категорий — null', () {
    expect(CategoryColors.of(['Проект Н-102']), CategoryColors.of(['проект н-102']));
    expect(CategoryColors.of(const []), isNull);
    expect(CategoryColors.of(['  ']), isNull);
    // «Ordered» не «red», «Advertising» не «vert».
    expect(CategoryColors.of(['Ordered']), isNot(CategoryColors.of(['Red category'])));
  });

  test('2.7.6: цвет категории — один у письма и у встречи', () {
    for (final n in ['Красная категория', 'Blue category', 'Лиловая категория', 'Проект Н-102', 'Отпуск']) {
      expect(CategoryColors.of([n]), categoryColor(n, const {}), reason: n);
    }
    expect(CategoryColors.of(['Красная категория']), CategoryColors.outlookColor(0));
    // Цвет кружка в окне встречи — тот же, что встреча получит при синхронизации.
    for (final p in CategoryColors.presets) {
      expect(CategoryColors.of([p.ru]), p.color, reason: p.ru);
      expect(CategoryColors.of([p.en]), p.color, reason: p.en);
    }
  });

  test('прежний цвет стандартной категории (до 2.7.6) — её нынешний цвет', () {
    expect(CategoryColors.canonical(0xFFC0504D), CategoryColors.outlookColor(0)!.toARGB32());
    expect(CategoryColors.categoryFor(0xFF4A78B0, russian: true), 'Синяя категория');
    expect(CategoryColors.canonical(0xFF123456), 0xFF123456);
    expect(CategoryColors.canonical(null), isNull);
  });

  test('язык стандартных категорий — по ящику, а не по приложению', () async {
    expect(CategoryColors.russianNames(), isNull, reason: 'не понять — решит язык приложения');
    expect(CategoryColors.russianNames(['Отпуск', 'Red category']), isFalse);
    expect(CategoryColors.russianNames(['Желтая категория']), isTrue);
    expect(CategoryColors.russianNames(['Фиолетовая категория']), isTrue);
    expect(CategoryColors.categoryFor(CategoryColors.outlookColor(0)!.toARGB32(), russian: false), 'Red category');
    // Главный список категорий ящика.
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await CategoryColors.save(prefs, [(name: 'Праздники', color: 3), (name: 'Green category', color: 4)]);
    expect(CategoryColors.russianNames(), isFalse);
    await CategoryColors.save(prefs, const []);
    // Встречи, пришедшие с сервера.
    CategoryColors.of(['Зелёная категория']);
    expect(CategoryColors.russianNames(), isTrue);
    expect(CategoryColors.isStandardName('Оранжевая категория'), isTrue);
    expect(CategoryColors.isStandardName('Отпуск'), isFalse);
  });
}

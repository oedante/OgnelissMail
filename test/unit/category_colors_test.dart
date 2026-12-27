import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/category_colors.dart';
import 'package:ogneliss/features/settings/providers/categories_provider.dart' show categoryColor;
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart' show MailEngineService;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/appearance.dart';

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

  // 01.12.2026, замечание владельца: «все именные категории имеют лавандовый
  // цвет» — свои категории Outlook цвета «Пурпурный» (9) были почти как
  // «Лиловая» (8).
  test('«Пурпурный» Outlook — розовый, не лиловый; прежний оттенок узнаётся', () async {
    final purple = CategoryColors.outlookColor(8)!;
    final magenta = CategoryColors.outlookColor(9)!;
    // Красный канал заметно больше синего — розово-малиновый.
    expect(magenta.r - magenta.b, greaterThan(0.1));
    expect(purple.b, greaterThan(purple.r));
    expect(CategoryColors.of(['Пурпурная категория']), magenta);
    expect(CategoryColors.of(['Лиловая категория']), purple);
    expect(CategoryColors.canonical(0xFFB85A9E), magenta.toARGB32());
    expect(categoryColor('Работа', const {'Работа': 0xFFB85A9E}), magenta, reason: 'выбран в прежней палитре');

    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await CategoryColors.save(prefs, [(name: 'Работа', color: 9), (name: 'Важное', color: 9), (name: 'Лиловая категория', color: 8)]);
    expect(categoryColor('Работа', const {}), magenta);
    expect(categoryColor('Важное', const {}), magenta);
    expect(categoryColor('Лиловая категория', const {}), purple);
  });

  // 01.12.2026, решение владельца: «стоит использовать цвета,
  // соответствующие нашим цветам категорий» — 25 цветов Outlook 2019+/2024.
  test('палитра — 25 цветов Outlook; прежние оттенки — те же номера', () {
    final all = [for (var i = 0; i < 25; i++) CategoryColors.outlookColor(i)!];
    expect(all.toSet(), hasLength(25));
    expect(CategoryColors.outlookColor(25), isNull);
    expect(CategoryColors.outlookColor(-1), isNull);
    // Замеры Outlook 2019/365: красный, жёлтый, синий, лавандовый, пурпурный.
    expect(all[0].toARGB32(), 0xFFF07D88);
    expect(all[3].toARGB32(), 0xFFFFF100);
    expect(all[7].toARGB32(), 0xFF55ABE5);
    expect(all[8].toARGB32(), 0xFFA895E2);
    expect(all[9].toARGB32(), 0xFFE48BB5);
    expect(CategoryColors.pickerIndices, List.generate(25, (i) => i));
    // Своя палитра 2.7.6–2.7.7 — нынешние цвета тех же номеров.
    const old = [
      0xFFD9535F, 0xFFE07B39, 0xFFC9963A, 0xFFD9B23A, 0xFF3C9A5F, 0xFF2FA5A5, 0xFF8A9A4E, 0xFF3D7CC9, 0xFF8467C2,
      0xFFB85A9E, 0xFF7A8A90, 0xFF55626C, 0xFFA0A0A0, 0xFF6B6B6B, 0xFF3B3B3B, 0xFFA4262C, 0xFFCA5010, 0xFF8E562E,
      0xFFC19C00, 0xFF0B6A0B, 0xFF005B70, 0xFF5B6B2F, 0xFF004E8C, 0xFF5C2E91, 0xFF881798,
    ];
    for (var i = 0; i < 25; i++) {
      expect(CategoryColors.canonical(old[i]), all[i].toARGB32(), reason: 'номер $i');
      expect(CategoryColors.outlookIndexOf(all[i]), i);
    }
  });

  test('текст светлого цвета — темнее (читается), тёмного — как есть', () {
    for (var i = 0; i < 25; i++) {
      final c = CategoryColors.outlookColor(i)!;
      final light = CategoryColors.ink(c);
      final dark = CategoryColors.ink(c, dark: true);
      // Контраст с белым не меньше 4,5, с тёмным фоном — тоже.
      expect(1.05 / (light.computeLuminance() + 0.05), greaterThanOrEqualTo(4.5), reason: 'номер $i');
      expect((dark.computeLuminance() + 0.05) / 0.063, greaterThanOrEqualTo(4.5), reason: 'номер $i, тёмная тема');
      // Оттенок тот же.
      final h0 = HSLColor.fromColor(c).hue, h1 = HSLColor.fromColor(light).hue;
      if (HSLColor.fromColor(c).saturation > 0.1) expect((h0 - h1).abs(), lessThan(3), reason: 'номер $i');
    }
    const deep = Color(0xFF1F3A5F);
    expect(CategoryColors.ink(deep), deep);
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

  // 2.7.19 (владелец 13.12.2026: «Категории в оутлук переносятся без цвета»):
  // категория, которой нет в главном списке Outlook, уходит туда с цветом
  // приложения — Outlook красит категорию только из своего списка.
  test('новые категории — каких нет в списке Outlook (без учёта регистра)', () {
    expect(
        MailEngineService.missingCategories(
            ['Финансы', 'Красная категория', ' ', 'ПРОЕКТЫ', ' Отпуск '], {'красная категория', 'проекты'}),
        ['Финансы', 'Отпуск']);
    expect(MailEngineService.missingCategories(['Финансы'], {'финансы'}), isEmpty);
  });

  test('цвет для Outlook — тот же, что в приложении: выбранный, иначе по названию', () async {
    SharedPreferences.setMockInitialValues({
      CategoryColors.chosenKey: '{"Финансы": ${CategoryColors.outlookColor(19)!.toARGB32()}}',
    });
    final prefs = await SharedPreferences.getInstance();
    final chosen = CategoryColors.chosen(prefs);
    expect(CategoryColors.outlookIndexOf(CategoryColors.colorFor('Финансы', chosen)), 19);
    expect(CategoryColors.colorFor('Отпуск', chosen), CategoryColors.nameColor('Отпуск'));
    expect(CategoryColors.colorFor('Финансы', chosen), categoryColor('Финансы', chosen));
    // Цвет по названию — всегда один из цветов Outlook.
    final i = CategoryColors.outlookIndexOf(CategoryColors.nameColor('Отпуск'));
    expect(CategoryColors.outlookColor(i), CategoryColors.nameColor('Отпуск'));
    // Испорченная настройка — без выбранных цветов.
    SharedPreferences.setMockInitialValues({CategoryColors.chosenKey: 'не json'});
    expect(CategoryColors.chosen(await SharedPreferences.getInstance()), isEmpty);
  });

  // Проверка доступности 27.12.2026: метка в строке письма — на своей подложке.
  test('текст метки читается на своей подложке в светлой и тёмной теме', () {
    for (final theme in [AppTheme.lightTheme(1.0), AppTheme.darkTheme(1.0)]) {
      final scheme = theme.colorScheme;
      for (var i = 0; i < 25; i++) {
        final c = CategoryColors.outlookColor(i)!;
        final hard = Color.alphaBlend(c.withValues(alpha: 0.18), scheme.secondaryContainer);
        final ink = AccentFit.textOn(c, hard);
        for (final row in [scheme.secondaryContainer, scheme.surface]) {
          final bg = Color.alphaBlend(c.withValues(alpha: 0.18), row);
          expect(AccentFit.contrast(ink, bg), greaterThanOrEqualTo(4.5), reason: '$i на $row');
        }
      }
    }
  });
}

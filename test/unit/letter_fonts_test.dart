// Шрифты письма (27.12.2026, просьба пользователя: выбирать шрифт при
// написании письма, в том числе свой): список панели, узнавание своего
// выбора, показ письма и подписи.

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/ui_font_loader.dart';
import 'package:ogneliss/features/mail/widgets/mail_native_body.dart';
import 'package:ogneliss/services/mail/compose_style_service.dart';
import 'package:ogneliss/services/mail/letter_fonts.dart';
import 'package:ogneliss/services/mail/signature_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const mine = OwnFont(file: 'f1', name: 'Тест Рукопись Regular', css: 'Тест Рукопись');

  setUp(() => UiFontLoader.own = const [mine, OwnFont(file: 'f2', name: 'Тест Рукопись Bold', css: 'Тест Рукопись')]);
  tearDown(UiFontLoader.reset);

  test('список панели: свои — первыми и без повторов', () {
    final items = LetterFonts.formats.split(';');
    expect(items.first, 'Тест Рукопись="Тест Рукопись", Arial, sans-serif');
    expect(items, hasLength(ComposeStyle.fonts.length + 1));
    expect(items.every((i) => i.split('=').length == 2), isTrue);
  });

  test('свой выбор узнаётся, как бы его ни записал редактор', () {
    expect(LetterFonts.nameOf("Georgia, 'Noto Serif', serif"), 'Georgia');
    expect(LetterFonts.nameOf('&quot;Times New Roman&quot;, Times, &quot;Noto Serif&quot;, serif'), 'Times New Roman');
    expect(LetterFonts.nameOf("'Тест Рукопись', Arial, sans-serif"), 'тест рукопись');
    // Outlook, Gmail и конструкторы подписей.
    for (final css in ['"Calibri",sans-serif', 'georgia,serif', 'Arial, Helvetica, sans-serif', 'arial,sans-serif']) {
      expect(LetterFonts.isChosen(css), isFalse, reason: css);
    }
    expect(LetterFonts.isChosen('"Segoe UI", Arial, sans-serif'), isFalse, reason: 'похоже на свой, но такого файла нет');
  });

  test('подпись: шрифт, выбранный в редакторе, остаётся, чужой — убирается', () {
    const own = '<span style="font-family: \'Тест Рукопись\', Arial, sans-serif; font-size: 14pt; color: #c62828;">Иван</span>';
    expect(SignatureService.normalizeFont(own), allOf(contains('Тест Рукопись'), contains('14pt'), contains('#c62828')));
    const foreign = '<span style="font-family:georgia,serif;font-size:14pt;color:#c62828">Иван</span>';
    expect(SignatureService.normalizeFont(foreign), isNot(contains('style=')));
  });

  test('показ письма: засечки и свой шрифт — ими, остальное — шрифтом интерфейса', () {
    String? font(String text, String html) =>
        buildNativeMail(html)!.blocks.expand((b) => b.spans).firstWhere((s) => s.text.contains(text)).font;
    const html = '<div style="font-family:Calibri, Carlito, Arial, sans-serif;font-size:11pt">'
        '<div>Обычный</div>'
        "<div><span style=\"font-family: Georgia, 'Noto Serif', serif;\">Засечки "
        '<span style="font-family: Arial, Helvetica, Roboto, sans-serif;">внутри</span></span></div>'
        "<div><span style=\"font-family: 'Тест Рукопись', Arial, sans-serif;\">Рукопись</span></div>"
        '<div style="font-family:cambria,serif">Чужой</div></div>';
    expect(font('Засечки', html), 'Georgia');
    expect(font('внутри', html), 'Arial');
    expect(font('Рукопись', html), 'тест рукопись');
    expect(font('Чужой', html), '');
    const a = TargetPlatform.android;
    expect(LetterFonts.viewFamily('Georgia', a), 'serif');
    expect(LetterFonts.viewFamily('Georgia', TargetPlatform.iOS), 'Georgia');
    expect(LetterFonts.viewFamily('Calibri', a), isNull);
    expect(LetterFonts.viewFamily('нет такого', a), isNull);
  });

  test('стиль ящика: свой шрифт сохраняется, при удалении — снова обычный', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final n = ComposeStylesNotifier(prefs);
    await n.set('a1', ComposeStyle(font: mine.css, sizePt: 14));
    final restored = ComposeStylesNotifier(prefs);
    expect(restored.state['a1']!.css, 'font-family:"Тест Рукопись", Arial, sans-serif;font-size:14pt');
    await restored.forgetFont(mine.css);
    expect(ComposeStylesNotifier(prefs).state['a1'], const ComposeStyle(sizePt: 14));
    // Имя из копии настроек не выходит за пределы стиля.
    expect(ComposeStyle.fromJson(const {'font': 'x";} body{display:none', 'size': 11}).css, isNot(contains('{')));
    expect(ComposeStyle.fromJson(const {}).font, 'Calibri');
  });
}

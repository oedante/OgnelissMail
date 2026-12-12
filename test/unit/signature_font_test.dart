// Оформление подписи при вставке в письмо (SignatureService.normalizeFont):
// размер из редактора подписи сохраняется, чужое оформление — нет.
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/mail/signature_service.dart';

void main() {
  String n(String html) => SignatureService.normalizeFont(html);

  test('размер, поставленный в редакторе подписи, сохраняется', () {
    // Так пишет редактор (HugeRTE), когда выбирают размер 10.
    expect(n('<div><span style="font-size: 10pt;">С уважением,<br>Иван</span></div>'),
        '<div><span style="font-size: 10pt">С уважением,<br>Иван</span></div>');
    expect(n('<p><span style="font-size:9pt">Тел.</span></p>'),
        '<p><span style="font-size:9pt">Тел.</span></p>');
  });

  test('размер в оформлении Outlook и Gmail убирается, как раньше', () {
    // Outlook: шрифт и размер в одном стиле, служебные mso-.
    expect(
        n('<p class="MsoNormal"><span style="font-size:10.0pt;font-family:&quot;Calibri&quot;,sans-serif;'
            'mso-fareast-language:RU">Иван</span></p>'),
        '<p class="MsoNormal"><span >Иван</span></p>');
    // Outlook в браузере: целые пункты, но рядом шрифт.
    expect(n('<div style="font-family: Calibri, Arial, sans-serif; font-size: 12pt; color: rgb(0, 0, 0);">Иван</div>'),
        '<div >Иван</div>');
    // Gmail: пиксели и <font size>.
    expect(n('<span style="font-size:12.8px">Иван</span>'), '<span >Иван</span>');
    expect(n('<font size="2" color="#888888" face="arial">Иван</font>'), '<span>Иван</span>');
    // Старые шаблоны приложения: серый 12px.
    expect(n('<div style="color:#666;font-size:12px;">Иван</div>'), '<div >Иван</div>');
  });

  test('шрифт — как у текста письма; цвет, жирный, фон и отступы остаются', () {
    expect(
        n('<div style="margin-top:20px;border-top:1px solid #ddd">'
            '<span style="color: #e03e2d; font-size: 10pt;">Иван</span>'
            '<b style="background-color: #fbeeb8;">Отдел</b></div>'),
        '<div style="margin-top:20px;border-top:1px solid #ddd">'
            '<span style="color: #e03e2d;font-size: 10pt">Иван</span>'
            '<b style="background-color: #fbeeb8">Отдел</b></div>');
    expect(n('<span style="line-height:1.5;font-family:Arial">Иван</span>'), '<span >Иван</span>');
  });

  test('цвет из редактора подписи сохраняется (12.12.2026: красная подпись приходила чёрной)', () {
    // Так пишет редактор, когда выбирают «Цвет текста» → красный.
    expect(n('<div><em><strong><span style="color: #e03e2d;">С уважением.</span></strong></em></div>'),
        '<div><em><strong><span style="color: #e03e2d">С уважением.</span></strong></em></div>');
    expect(n('<span style="color: rgb(35, 111, 161)">Иван</span>'), '<span style="color: rgb(35, 111, 161)">Иван</span>');
    expect(n('<span style="color:#34495e">Иван</span>'), '<span style="color:#34495e">Иван</span>');
    expect(n('<span style="color: red">Иван</span>'), '<span style="color: red">Иван</span>');
  });

  test('серый, чёрный и белый цвет подписи — как у текста письма', () {
    for (final c in ['#666', '#888888', 'rgb(136,136,136)', '#95a5a6', '#000000', '#fff', 'black', 'gray',
        'darkgrey', 'inherit', 'var(--x)', 'hsl(0, 0%, 50%)']) {
      expect(n('<span style="color: $c">Иван</span>'), '<span >Иван</span>', reason: c);
    }
    // Цвет в чужом оформлении (рядом шрифт) — убирается, даже яркий.
    expect(n('<span style="font-family:Calibri;color:#1f497d">Иван</span>'), '<span >Иван</span>');
  });

  test('без оформления подпись не меняется', () {
    const plain = '<div>С уважением,<br><b>{name}</b></div>';
    expect(n(plain), plain);
    expect(n(''), '');
  });
}

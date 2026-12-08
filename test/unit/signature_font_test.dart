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

  test('шрифт и цвет — как у текста письма; жирный, фон и отступы остаются', () {
    expect(
        n('<div style="margin-top:20px;border-top:1px solid #ddd">'
            '<span style="color: #e03e2d; font-size: 10pt;">Иван</span>'
            '<b style="background-color: #fbeeb8;">Отдел</b></div>'),
        '<div style="margin-top:20px;border-top:1px solid #ddd">'
            '<span style="font-size: 10pt">Иван</span>'
            '<b style="background-color: #fbeeb8">Отдел</b></div>');
    expect(n('<span style="line-height:1.5;font-family:Arial">Иван</span>'), '<span >Иван</span>');
  });

  test('без оформления подпись не меняется', () {
    const plain = '<div>С уважением,<br><b>{name}</b></div>';
    expect(n(plain), plain);
    expect(n(''), '');
  });
}

// Письма разных программ — страницами, как их показывает приложение
// (02.01.2027): размер текста и ширину проверяет check.js в браузере.
//
//   flutter test tool/mail_fit/page_test.dart && node tool/mail_fit/check.js
//
// Письма вымышленные. Папка — build/mail_fit.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/features/mail/widgets/mail_html_view.dart';

const _t = 'Коллеги, направляю исправленную редакцию договора поставки. Прошу согласовать её до конца недели.';
const _pic = 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7';

String _mso(String size, String text) =>
    '<p class="MsoNormal"><span style="font-size:$size;font-family:&quot;Calibri&quot;,sans-serif" class="t">$text</span></p>';

/// class="t" — обычный текст письма, "note" — примечание, "h" — заголовок.
final letters = <String, String>{
  'disclaimer': _short,
  'outlook9': _mso('9.0pt', _t),
  'outlook11': '<style>p.MsoNormal{margin:0;font-size:11.0pt;font-family:Calibri}</style><p class="MsoNormal t">$_t</p>',
  'outlook12': _mso('12.0pt', _t),
  'gmail': '<div class="t" style="font-size:small">$_t</div>',
  'plain': '<div class="t">$_t</div>',
  'font2': '<font size="2" face="Arial"><span class="t">$_t</span></font>',
  'news600': '<style>.h{font-size:28px;line-height:32px}.f{font-size:11px;line-height:14px}</style>'
      '<table width="100%"><tr><td align="center"><table width="600" cellpadding="0" cellspacing="0" style="width:600px">'
      '<tr><td><img width="600" height="160" src="$_pic"></td></tr>'
      '<tr><td class="h" style="padding:0 30px">Новости компании за декабрь</td></tr>'
      '<tr><td class="t" style="padding:0 30px;font:400 13px/18px Arial">$_t</td></tr>'
      '<tr><td><table width="600"><tr><td width="300" class="t" style="font-size:14px">$_t</td>'
      '<td width="300" class="t" style="font-size:14px">$_t</td></tr></table></td></tr>'
      '<tr><td class="note f" style="padding:0 30px">Вы получили это письмо, потому что подписаны на новости.</td></tr>'
      '</table></td></tr></table>',
  'newsdiv': '<style>.wrap{width:640px;margin:0 auto}</style><div class="wrap"><div class="t" style="font-size:15px">$_t</div></div>',
  'nowrap': '<table width="620"><tr><td nowrap class="t" style="min-width:600px;font-size:10pt">$_t</td></tr></table>',
  'signature': '<div class="t" style="font-size:11pt">$_t</div><table style="border-collapse:collapse"><tr>'
      '<td width="300" style="width:225.0pt" class="t">Отдел закупок, улица Примерная, дом 1</td>'
      '<td width="300" style="width:225.0pt" class="t">+7 000 000-00-00, example.com</td></tr></table>',
  'fixed': '<table width="700" style="table-layout:fixed;width:700px"><tr><td width="200" class="t">Раздел</td>'
      '<td width="500" class="t">$_t</td></tr></table>',
  'report1c': '<div class="t" style="font-size:8pt">$_t</div><table border="1" style="width:1100px;font-size:8pt"><tr>'
      '${List.generate(8, (i) => '<td width="130" class="t">Наименование $i</td>').join()}</tr>'
      '${List.generate(4, (r) => '<tr>${List.generate(8, (i) => '<td class="t">Строка $r/$i 12 345,00</td>').join()}</tr>').join()}'
      '</table><div class="t" style="font-size:8pt">$_t</div>',
};

/// Короткий ответ с длинной мелкой оговоркой — оговорка остаётся мелкой.
const _short = '<div class="t" style="font-size:11pt">Согласовано.</div><div class="note small" style="font-size:8pt">'
    'Это сообщение может содержать сведения ограниченного доступа. $_t $_t</div>';

void main() {
  test('страницы', () {
    final dir = Directory('build/mail_fit')..createSync(recursive: true);
    for (final e in letters.entries) {
      final doc = MailHtmlDocument.build(e.value, allowRemoteImages: true);
      for (final w in const [328, 380, 860]) {
        final html = MailHtmlView.composeHtml(doc,
            viewWidth: w.toDouble(), fitWidth: null, dark: false, pageColor: Colors.white, textScale: 1);
        File('${dir.path}/${e.key}-$w.html').writeAsStringSync(html);
      }
      File('${dir.path}/${e.key}.txt').writeAsStringSync('${doc.declaredWidth}');
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/mail/widgets/mail_html_view.dart';

String _body(String html) {
  final out = MailHtmlDocument.build(html, allowRemoteImages: false).html;
  return out.substring(out.indexOf('<body>') + 6, out.lastIndexOf('</body>'));
}

void main() {
  test('пустые абзацы Outlook по краям убираются', () {
    final b = _body('<style>p{}</style><div class="WordSection1">'
        '<p class="MsoNormal">&nbsp;</p><p class="MsoNormal"><br></p>'
        '<p class="MsoNormal">Коллеги, добрый день.</p>'
        '<p class="MsoNormal">&nbsp;</p><p>&nbsp;</p></div><br><br>');
    // <style> из начала разметки парсер HTML переносит в <head> — тело его
    // не содержит; проверяем только края текста.
    expect(b, contains('Коллеги'));
    expect(RegExp('&nbsp;|<br>').hasMatch(b), isFalse);
  });

  test('картинка в конце не считается пустой', () {
    final b = _body('<p>Текст</p><p><img src="data:image/png;base64,AA=="></p>');
    expect(b, contains('<img'));
  });

  test('пустые абзацы внутри текста остаются', () {
    final b = _body('<p>Раз</p><p>&nbsp;</p><p>Два</p>');
    expect(b, contains('&nbsp;'));
  });

  // Письмо владельца «You were mentioned in a post» 10.11.2026: рассылка —
  // таблица из пустой колонки слева и колонки текста width:560px. Пустые
  // края письма убирались вместе с первой пустой ячейкой <td></td>: колонка
  // 560 px съезжала влево, текст шёл узкой полосой справа.
  test('пустые ячейки по краям таблицы остаются — колонки не сдвигаются', () {
    final b = _body('<table width="100%"><tbody><tr height="40"></tr>'
        '<tr><td></td><td style="width: 560px"><center><img width="123" src="https://x.test/l.png"></center></td></tr>'
        '<tr><td></td><td style="background:#fff">Dear oleg,</td></tr>'
        '<tr><td></td><td>Unsubscribe</td><td></td></tr></tbody></table>');
    // Пустая строка-распорка сверху убирается целиком — как раньше.
    expect(b, isNot(contains('height="40"')));
    final rows = RegExp(r'<tr>(.*?)</tr>', dotAll: true).allMatches(b).map((m) => m.group(1)!).toList();
    expect(rows, hasLength(3));
    expect(rows[0], startsWith('<td></td><td style="width: 560px">'));
    expect(rows[2], endsWith('<td></td>'));
  });

  test('описание колонок и строка с rowspan по краю таблицы остаются', () {
    final b = _body('<table><colgroup><col width="200"><col width="400"></colgroup>'
        '<tbody><tr><td rowspan="2"></td><td></td></tr><tr><td>Текст</td></tr></tbody></table>');
    expect(b, contains('<colgroup><col width="200"><col width="400"></colgroup>'));
    expect(b, contains('<td rowspan="2"></td>'));
  });

  // 02.01.2027 (просьба владельца: один размер текста во всех письмах):
  // вёрстка 600–800 px сужается до экрана и «шире экрана» не считается.
  test('вёрстка рассылки сужается до экрана, а не уменьшается целиком', () {
    final d = MailHtmlDocument.build(
        '<style>.wrap{width:640px} .x{max-width:900px}</style>'
        '<table width="600"><tr><td style="width:580px">Текст</td></tr></table>',
        allowRemoteImages: false);
    expect(d.declaredWidth, isNull);
    expect(d.html, contains('data-og-w="600"'));
    expect(d.html, contains('@media (max-width:599px)'));
    expect(d.html, contains('@media (max-width:639px){.wrap{width:min(640px,100%) !important;'));
    expect(d.html, isNot(contains('900px){')), reason: 'max-width — не ширина');
    expect(d.fitted(640, 0.6), contains('width=640'));
    // Окно без масштаба интерфейса (Android, 1.8.14): страница уменьшается
    // сама, пределы щипка — тоже.
    expect(d.fitted(640, 0.6, zoom: 0.9), contains('initial-scale=0.540, minimum-scale=0.540, maximum-scale=2.160'));
    expect(d.atWidth(400, zoom: 0.9), contains('width=400, initial-scale=0.900, minimum-scale=0.900, maximum-scale=3.600'));
    expect(d.atWidth(400), contains('width=400, initial-scale=1, minimum-scale=1, maximum-scale=4'));
  });

  // 1.10.3, письмо Google Cloud: резиновая вёрстка (max-width:640px, картинка
  // width="640" со стилем width:100%) открывалась уменьшенной «по ширине
  // экрана» — из-за атрибута картинки и «min-width:950px» в @media.
  test('резиновая вёрстка: картинка width=640 со стилем 100 %, @media — не шире экрана', () {
    final d = MailHtmlDocument.build(
        '<style>@media only screen and (min-width:950px) { .mj-column-per-100 { width:100% !important; } '
        '.wide { width:900px !important } } table { border-spacing:0 }</style>'
        '<div style="margin:0 auto;max-width:640px"><table width="100%"><tr><td>'
        '<img width="640" src="https://example.com/a.png" style="height:auto;width:100%;display:block">'
        '<a href="https://example.com" width="220" style="display:inline-block;width:auto">Кнопка</a>'
        '</td></tr></table></div>',
        allowRemoteImages: false);
    expect(d.declaredWidth, isNull);
  });

  test('широкой считается только таблица с данными', () {
    int? wide(String html) => MailHtmlDocument.build(html, allowRemoteImages: false).declaredWidth;
    const row = '<tr><td>1</td><td>Счёт</td><td>12 000,00</td><td>15.01.2027</td></tr>';
    expect(wide('<table width="700">$row$row</table>'), 700);
    // Стиль важнее атрибута; колонки — суммой.
    expect(wide('<table width="700" style="width:900px">$row$row</table>'), 900);
    const cols = '<tr><td width="200">1</td><td width="200">2</td><td width="200">3</td><td width="200">4</td></tr>';
    expect(wide('<table>$cols$cols</table>'), 800);
    // Небольшая таблица без размеров помещается.
    expect(wide('<table>$row$row</table>'), isNull);
    // Вёрстка: одна строка, две колонки, таблицы внутри.
    expect(wide('<table width="700"><tr><td>Текст</td></tr></table>'), isNull);
    expect(wide('<table width="700"><tr><td><table>$row$row</table></td></tr></table>'), isNull);
    expect(wide('<img width="200" style="width:700px" src="x">'), isNull);
  });

  test('обычное письмо без размеров — не вписывается', () {
    final d = MailHtmlDocument.build('<p>Привет</p>', allowRemoteImages: false);
    expect(d.declaredWidth, isNull);
  });

  group('встроенные картинки (cid:)', () {
    const html = '<p>Текст</p><p><img src="cid:image001.png@01DC0000" width="80">'
        '<img src="cid:image002.png@01DC0000"></p><p>Подпись</p>';
    const data = 'data:image/png;base64,AA==';

    test('без keepCid неизвестные картинки убираются сразу', () {
      final b = _body(html);
      expect(b, isNot(contains('<img')));
      expect(b, contains('Подпись'));
    });

    test('известная картинка подставляется при сборке', () {
      final out = MailHtmlDocument.build(html,
          allowRemoteImages: false, inlineImages: const {'image001.png@01dc0000': data}).html;
      expect(out, contains('src="$data"'));
      expect(out, isNot(contains('src="cid:')));
    });

    test('keepCid: документ собирается без картинок, они подставляются потом', () {
      final d = MailHtmlDocument.build(html, allowRemoteImages: false, keepCid: true);
      expect(d.html, contains('src="cid:image001.png@01DC0000"'));
      // До подстановки ссылки cid: скрыты стилем документа.
      expect(d.html, contains('img[src^="cid:" i]{display:none'));

      final full = d.withInlineImages(const {'image001.png@01dc0000': data});
      expect(full.html, contains('<img src="$data" width="80">'));
      // Картинку, которой нет, убираем — пустого места под подписью нет.
      expect(full.html, isNot(contains('image002')));
      expect(full.html, isNot(contains('src="cid:')));
    });

    test('без ссылок cid: документ не пересобирается', () {
      final d = MailHtmlDocument.build('<p>Привет</p>', allowRemoteImages: false, keepCid: true);
      expect(identical(d.withInlineImages(const {'x@y': data}), d), isTrue);
    });

    test('cid с «%» и русскими буквами не ломает сборку', () {
      final b = _body('<p>Раз</p><img src="cid:50%off"><img src="cid:картинка.png"><p>Два</p>');
      expect(b, contains('Два'));
      expect(b, isNot(contains('<img')));
    });
  });
}

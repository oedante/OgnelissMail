// Описание собрания с простым оформлением без WebView (01.12.2026, просьба
// владельца: «ссылки, цвета, картинки и прочее»), файлы встречи.

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/calendar_event_model.dart';
import 'package:ogneliss/widgets/common/simple_html_text.dart';

void main() {
  const base = TextStyle(fontSize: 14, color: Color(0xFF1B1C1F));
  final links = <String>[];
  List<InlineSpan> spans(String html, {bool images = false, Color bg = Colors.white}) => SimpleHtml.spans(html,
      base: base,
      background: bg,
      linkColor: Colors.blue,
      loadImages: images,
      onLink: (url, _) {
        links.add(url);
        return TapGestureRecognizer();
      });
  String plain(List<InlineSpan> s) => s.map((x) => x is TextSpan ? x.text ?? '' : '[img]').join();

  setUp(links.clear);

  test('абзацы, переносы, пробелы, стили и скрипты не видны', () {
    final s = spans('<html><head><style>p{color:red}</style></head><body>'
        '<p>Уважаемые   коллеги,\n добрый день.</p><p>Прошу<br>принять участие</p>'
        '<script>alert(1)</script><div style="display:none">скрыто</div></body></html>');
    expect(plain(s), 'Уважаемые коллеги, добрый день.\n\nПрошу\nпринять участие');
  });

  test('жирный, цвет, ссылки, списки', () {
    final s = spans('<p><b>Докладчик:</b> Рябинин Олег</p>'
        '<p><span style="color:#C00000">Важно</span> <font color="white">невидимо на белом</font></p>'
        '<a href="https://meet.example/join">Присоединиться к собранию</a> '
        '<a href="javascript:alert(1)">плохая</a>'
        '<ul><li>Первый</li><li>Второй</li></ul>');
    final bold = s.whereType<TextSpan>().firstWhere((x) => x.text == 'Докладчик:');
    expect(bold.style?.fontWeight, FontWeight.w700);
    final red = s.whereType<TextSpan>().firstWhere((x) => x.text == 'Важно');
    expect(red.style?.color, const Color(0xFFC00000));
    final white = s.whereType<TextSpan>().firstWhere((x) => (x.text ?? '').contains('невидимо'));
    expect(white.style?.color, isNot(Colors.white), reason: 'белый на белом — цветом темы');
    expect(links, ['https://meet.example/join'], reason: 'javascript: — не ссылка');
    final link = s.whereType<TextSpan>().firstWhere((x) => x.text == 'Присоединиться к собранию');
    expect(link.recognizer, isNotNull);
    expect(plain(s), contains('•  Первый\n•  Второй'));
  });

  test('картинки — только если разрешены, и только из интернета', () {
    const html = '<p>Логотип</p><img src="https://meet.example/logo.png" width="200"><img src="cid:image001.png">';
    expect(spans(html).whereType<WidgetSpan>(), isEmpty);
    expect(spans(html, images: true).whereType<WidgetSpan>(), hasLength(1));
  });

  test('файлы встречи: в базу и обратно', () {
    const files = [EventFile(id: 'ref-1', name: 'ОС с МВЗ.xlsx', size: 52000, contentType: 'application/vnd.ms-excel')];
    final raw = EventFile.encode(files);
    final back = EventFile.decode(raw);
    expect(back.single.id, 'ref-1');
    expect(back.single.name, 'ОС с МВЗ.xlsx');
    expect(back.single.size, 52000);
    expect(EventFile.encode(const []), isNull);
    expect(EventFile.decode('мусор'), isEmpty);
  });
}

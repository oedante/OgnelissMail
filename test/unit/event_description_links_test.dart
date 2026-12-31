// Описание встречи: ссылки, адреса почты и телефоны нажимаются и в простом
// тексте (EWS, CalDAV), и без разметки внутри HTML (отзыв на форуме).

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/link_opener.dart';
import 'package:ogneliss/core/utils/linkify.dart';
import 'package:ogneliss/features/calendar/screens/event_details_screen.dart';
import 'package:ogneliss/widgets/common/simple_html_text.dart';

void main() {
  List<String> phones(String s) => [
        for (final m in Linkify.findWithPhones(s))
          if (m.href.startsWith('tel:')) s.substring(m.start, m.end),
      ];

  group('Простой текст', () {
    test('ссылка, почта и телефон — по порядку, без знаков в конце', () {
      const s = 'Звоните +7 (495) 123-45-67, пишите ivan@example.org; вход: https://meet.example.org/a?b=1.';
      final m = Linkify.findWithPhones(s);
      expect([for (final x in m) s.substring(x.start, x.end)],
          ['+7 (495) 123-45-67', 'ivan@example.org', 'https://meet.example.org/a?b=1']);
      expect(m[0].href, 'tel:${Uri.encodeComponent('+7 (495) 123-45-67')}');
      expect(m[1].href, 'mailto:ivan@example.org');
    });

    test('записи телефонов', () {
      expect(phones('8 800 555-35-35 и 8(812)345-67-89'), ['8 800 555-35-35', '8(812)345-67-89']);
      expect(phones('+74951234567'), ['+74951234567']);
      expect(phones('+1 323-555-0123,,123456789#'), ['+1 323-555-0123']);
      expect(phones('+44 20 7946 0958'), ['+44 20 7946 0958']);
      expect(phones('тел. +7 495 123-45-67 доб. 123.'), ['+7 495 123-45-67 доб. 123']);
      // Номера подряд не склеиваются.
      expect(phones('+7 495 123-45-67 8 916 123-45-67'), ['+7 495 123-45-67', '8 916 123-45-67']);
      expect(phones('+7 495 123-45-67\n8 916 123-45-67'), hasLength(2));
    });

    test('номера конференций, даты, счета и цифры в ссылках — не телефоны', () {
      expect(phones('Идентификатор конференции: 812 3456 7890, код 123456'), isEmpty);
      expect(phones('ID 81234567890, счёт 40702810900000012345'), isEmpty);
      expect(phones('31.12.2026 10:00–11:00 (UTC+03:00)'), isEmpty);
      expect(phones('https://meet.example.org/+74951234567'), isEmpty);
    });

    test('ссылка в угловых скобках не пропадает вместе с тегами', () {
      final s = EventDetailsScreen.plainDescription(
          'Вход<https://meet.example.org/a>\n<b>Важно</b><br>почта <mailto:ivan@example.org>');
      expect(s, 'Вход<https://meet.example.org/a>\nВажно\nпочта <mailto:ivan@example.org>');
      expect([for (final m in Linkify.findWithPhones(s)) m.href],
          ['https://meet.example.org/a', 'mailto:ivan@example.org']);
    });
  });

  group('HTML', () {
    late List<(String, String)> links;
    List<TextSpan> spans(String html) {
      links = [];
      return SimpleHtml.spans(html,
          base: const TextStyle(fontSize: 14, color: Color(0xFF000000)),
          background: const Color(0xFFFFFFFF),
          linkColor: const Color(0xFF0000FF), onLink: (url, text) {
        links.add((url, text));
        return TapGestureRecognizer();
      }).whereType<TextSpan>().toList();
    }

    test('голые адреса нажимаются, текст вокруг — нет', () {
      final s = spans('<p>Вход: https://meet.example.org/a. Почта ivan@example.org, тел. +7 495 123-45-67</p>');
      expect(s.map((x) => x.text).join(),
          'Вход: https://meet.example.org/a. Почта ivan@example.org, тел. +7 495 123-45-67');
      expect([for (final x in s) if (x.recognizer != null) x.text],
          ['https://meet.example.org/a', 'ivan@example.org', '+7 495 123-45-67']);
      expect(links.first, ('https://meet.example.org/a', 'https://meet.example.org/a'));
    });

    test('готовая ссылка остаётся одной, её текст виден проверке адреса', () {
      spans('<a href="https://other.example.com/x">https://<b>bank.example.org</b></a>');
      expect(links, [('https://other.example.com/x', 'https://bank.example.org')]);
      final c = LinkOpener.check(links.single.$1, linkText: links.single.$2)!;
      expect(c.textMismatch, isTrue);
    });
  });
}

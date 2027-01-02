// Текст письма (1.8.12, замечания владельца 30.10.2026): «у нас очень мелкий
// шрифт» и «письмо можно бесконечно проматывать». 02.01.2027: «масштаб должен
// от настроек интерфейса зависеть и не меняться в разных письмах».

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/utils/mail_text_size.dart';
import 'package:ogneliss/features/mail/widgets/mail_html_view.dart';
import 'package:ogneliss/features/mail/widgets/mail_native_body.dart';
import 'package:ogneliss/widgets/common/ui_zoom.dart';

void main() {
  tearDown(() => UiZoom.current = 1.0);

  testWidgets('текст письма зависит от шрифта и масштаба интерфейса, но не мельче читаемого', (t) async {
    /// Размер обычного текста письма на экране, dp.
    Future<double> at(double system, double zoom) async {
      UiZoom.current = zoom;
      late double out;
      await t.pumpWidget(
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(system)),
          child: Builder(
            builder: (c) {
              out = MailHtmlView.textScaleOf(c);
              return const SizedBox();
            },
          ),
        ),
      );
      return MailTextSize.base * out * zoom;
    }

    expect(await at(1, 1), 16);
    // Шрифт крупнее — письмо крупнее; масштаб крупнее — тоже.
    expect(await at(1.3, 1), closeTo(20.8, 0.01));
    expect(await at(1, 1.1), closeTo(17.6, 0.01));
    expect(await at(1.3, .9), lessThan(await at(1.3, 1)));
    // Телефон владельца (360 dp, шрифт ×1,15, масштаб 85 %) и мельче:
    // замечание 30.10.2026 — было 12 dp.
    expect(await at(1.15, 0.85), greaterThan(15));
    expect(await at(1, 0.85), greaterThan(14.9));
    expect(await at(.8, 0.85), greaterThan(14.9));
    // Шаг 0,05: у запасного окна и у экрана письма — одно и то же число.
    expect(await at(1.12, 1), closeTo(16 * 1.1, 0.01));
  });

  group('один размер у писем разных программ', () {
    test('обычный текст — одинаковый, порядок размеров сохраняется', () {
      for (final px in <double>[12, 13, 13.33, 14, 14.67, 15, 16]) {
        expect(MailTextSize.shown(px), 16, reason: '$px');
      }
      var last = 0.0;
      for (var px = 1.0; px < 80; px += .5) {
        final v = MailTextSize.shown(px);
        expect(v, greaterThanOrEqualTo(last), reason: '$px');
        last = v;
      }
      expect(MailTextSize.shown(9), 13.5);
      expect(MailTextSize.shown(1), 1, reason: 'распорка');
      expect(MailTextSize.shown(72), 30);
    });

    test('записи размера в стиле', () {
      String d(String css) => MailTextSize.declarations(css);
      expect(d('font-size:9.0pt;color:red'), 'font-size:16px;color:red');
      expect(d('FONT-SIZE: 11px'), 'font-size:13.5px');
      expect(d('font-size:small'), 'font-size:16px');
      expect(d('font-size:small-caps'), 'font-size:small-caps');
      expect(d('font:bold 12px/18px Arial'), 'font:bold 16px/24px Arial');
      expect(d('font-size:12px;line-height:15px'), 'font-size:16px;line-height:20px');
      expect(d('line-height:16px'), 'line-height:1.35');
      expect(d('line-height:10px'), 'line-height:10px', reason: 'распорка');
      // Не размеры: доли, соседние свойства, значения Word.
      for (final css in ['font-size:90%', 'font-size:1.2em', 'mso-ansi-font-size:9.0pt', 'font-family:Arial', 'width:9pt']) {
        expect(d(css), css);
      }
      expect(MailTextSize.sheet('@media (min-width:600px){.a{font-size:13px}} .b{font-size:24px}'),
          '@media (min-width:600px){.a{font-size:16px}} .b{font-size:21.6px}');
    });

    String text(String html) => MailHtmlDocument.build(html, allowRemoteImages: false).html;
    test('письмо целиком мелким шрифтом (1С) — обычного размера, оговорка — мелкой', () {
      expect(text('<div style="font-size:8pt">Сверка взаиморасчётов за декабрь</div>'), contains('font-size:16px"'));
      final d = text('<div style="font-size:11pt">Согласовано.</div>'
          '<div style="font-size:8pt">Сообщение может содержать сведения ограниченного доступа, не пересылайте.</div>');
      expect(d, contains('font-size:16px">Согласовано'));
      expect(d, contains('font-size:13.5px">Сообщение'));
      expect(text('<font size="2">Добрый день</font>'), contains('<font style="font-size:16px;">'));
    });

    test('простой показ — те же размеры, что и окно браузера', () {
      double size(String html) => buildNativeMail(html)!.blocks.first.spans.first.size;
      for (final html in [
        '<p>Добрый день</p>',
        '<p style="font-size:9pt">Добрый день</p>',
        '<p style="font-size:12pt">Добрый день</p>',
        '<p style="font-size:small">Добрый день</p>',
        '<p><font size="2">Добрый день</font></p>',
        '<p style="font-size:8pt">Добрый день</p>',
      ]) {
        expect(size(html), 1, reason: html);
      }
      expect(size('<p style="font-size:24px">Заголовок</p>'), greaterThan(1.2));
    });
  });

  testWidgets('Android 14+: нелинейный системный шрифт тоже увеличивает текст письма', (t) async {
    late double out;
    await t.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: _NonLinear(1.3)),
        child: Builder(
          builder: (c) {
            out = MailHtmlView.textScaleOf(c);
            return const SizedBox();
          },
        ),
      ),
    );
    // Мелкий текст растёт на ×1,3, крупный (100 px) — не растёт: множитель
    // берётся на базовом размере письма, не на 100 px.
    expect(out, 1.3);
  });

  test('высоты в долях окна — по содержимому', () {
    expect(MailHtmlDocument.noViewportHeights('min-height:100vh;color:red'), 'min-height:auto;color:red');
    expect(MailHtmlDocument.noViewportHeights('div{height: 100vh !important}'), 'div{height:auto}');
    expect(MailHtmlDocument.noViewportHeights('max-height:80vh;width:50vw'), 'max-height:80vh;width:50vw');
    expect(MailHtmlDocument.noViewportHeights('line-height:1.4'), 'line-height:1.4');
    final doc = MailHtmlDocument.build(
      '<style>.wrap{min-height:100vh}</style><div class="wrap" style="height:100dvh">Текст</div>',
      allowRemoteImages: false,
    );
    expect(doc.html, isNot(contains('vh')));
  });

  test('«прилипающие» блоки — на своё место в тексте', () {
    expect(MailHtmlDocument.noFixedPosition('position:fixed;bottom:0'), 'position:static;bottom:0');
    expect(
      MailHtmlDocument.noFixedPosition('.b{position: -webkit-sticky !important; top:0}'),
      '.b{position:static; top:0}',
    );
    expect(MailHtmlDocument.noFixedPosition('position:relative'), 'position:relative');
    expect(MailHtmlDocument.noFixedPosition('table-layout:fixed'), 'table-layout:fixed');
    const plain = 'color:red;table-layout:fixed';
    expect(identical(MailHtmlDocument.layoutSafe(plain), plain), isTrue);
    final doc = MailHtmlDocument.build(
      '<style>.bar{position:sticky;top:0}</style><div class="bar">Меню</div>'
      '<div style="position:fixed;bottom:0;left:0">Подвал</div><p>Текст</p>',
      allowRemoteImages: false,
    );
    expect(doc.html, isNot(contains('sticky')));
    expect(doc.html, isNot(contains('position:fixed')));
    expect(doc.html, contains('style="position:static;bottom:0;left:0"'));
  });
}

/// Как системный шрифт Android 14+: мелкий текст увеличивается на [factor],
/// к 100 px увеличение сходит на нет.
class _NonLinear extends TextScaler {
  const _NonLinear(this.factor);
  final double factor;

  /// До 20 px — ×[factor], от 20 до 100 px множитель плавно сходит к 1.
  @override
  double scale(double fontSize) {
    final k = ((fontSize - 20) / 80).clamp(0.0, 1.0);
    return fontSize * (factor + (1 - factor) * k);
  }

  @override
  double get textScaleFactor => factor;
}

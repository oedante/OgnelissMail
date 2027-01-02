import 'dart:math' as math;

import 'package:html/dom.dart' as dom;

/// Единый размер текста писем (02.01.2027, просьба владельца: «масштаб не
/// должен меняться в разных письмах от наполнения»).
///
/// Каждая программа пишет размер по-своему: Outlook — 11 или 12 pt, 1С — 8–9,
/// рассылки — 11–14 px, Gmail — «small». Письма открывались разным шрифтом, и
/// мелкий приходилось увеличивать щипком. Здесь обычный текст любого письма —
/// одного размера ([base]), мелкие примечания — не мельче читаемого, заголовки
/// крупнее текста, но не во весь экран. Сам [base] умножается на размер шрифта
/// и масштаб интерфейса приложения (MailHtmlView.textScaleOf).
///
/// Правка — только для показа: ответ, пересылка, печать и «Открыть в
/// браузере» берут письмо как есть.
abstract final class MailTextSize {
  /// Обычный текст письма, px при шрифте ×1 и масштабе 100 %.
  static const double base = 16;

  /// Примечания и подвалы рассылок.
  static const double small = 13.5;

  /// Самый крупный заголовок.
  static const double largest = 30;

  /// Мельче — примечание, если только не всё письмо написано так мелко
  /// ([bodyFrom]).
  static const double _normalFrom = 12;

  /// Размер [px] из письма — размером на экране. Порядок сохраняется:
  /// крупное остаётся крупнее мелкого. До 4 px — распорки и скрытый текст.
  /// [from] — с какого размера текст обычный ([bodyFrom]).
  static double shown(double px, {double from = _normalFrom}) {
    if (px <= 4) return px;
    if (px < from) return small;
    if (px <= 17) return base;
    return math.min(base + (px - 17) * .8, largest);
  }

  /// Размеры словами и `<font size="1…7">`: px при обычных 16.
  static const _words = <String, double>{
    'xx-small': 9,
    'x-small': 10,
    'small': 13,
    'medium': 16,
    'large': 18,
    'x-large': 24,
    'xx-large': 32,
    'xxx-large': 48,
  };
  static const _fontTag = <double>[10, 13, 16, 18, 24, 32, 48];

  /// px для `<font size="…">`; «+1» и «-1» — от третьего. null — не размер.
  static double? ofFontTag(String? size) {
    final s = size?.trim() ?? '';
    final n = int.tryParse(s);
    if (n == null) return null;
    final i = s.startsWith('+') || s.startsWith('-') ? 3 + n : n;
    return _fontTag[i.clamp(1, 7) - 1];
  }

  /// px для слова (`small`, `x-large`); null — не размер.
  static double? ofWord(String word) => _words[word.toLowerCase()];

  static double _px(String v, String unit) => (double.tryParse(v) ?? 0) * (unit.toLowerCase() == 'pt' ? 4 / 3 : 1);

  static String _num(double v) {
    final s = v.toStringAsFixed(2);
    return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
  }

  static final _size = RegExp(
      r'(?<![-\w])font-size\s*:\s*(?:(\d*\.?\d+)\s*(px|pt)|(xxx-large|xx-large|x-large|large|medium|xx-small|x-small|small)(?![-\w]))',
      caseSensitive: false);
  static final _short = RegExp(
      r'(?<![-\w])(font\s*:[^;{}]*?)(?<![\w.#-])(\d*\.?\d+)(px|pt)(?:(\s*/\s*)(\d*\.?\d+)(px|pt))?',
      caseSensitive: false);
  static final _line = RegExp(r'(?<![-\w])line-height\s*:\s*(\d*\.?\d+)\s*(px|pt)', caseSensitive: false);
  static final _block = RegExp(r'\{([^{}]*)\}');
  static final _any = RegExp(r'font|line-height', caseSensitive: false);

  /// Объявления стиля (`style="…"` или тело одного правила).
  static String declarations(String css, {double from = _normalFrom}) {
    if (!_any.hasMatch(css)) return css;
    // Во сколько раз изменился размер в этих же объявлениях: межстрочный
    // интервал в px растёт вместе с ним, иначе строки слипались бы.
    double? ratio;
    var out = css.replaceAllMapped(_size, (m) {
      final was = m[1] != null ? _px(m[1]!, m[2]!) : ofWord(m[3]!)!;
      if (was <= 0) return m[0]!;
      final now = shown(was, from: from);
      ratio = now / was;
      return 'font-size:${_num(now)}px';
    });
    out = out.replaceAllMapped(_short, (m) {
      final was = _px(m[2]!, m[3]!);
      if (was <= 0) return m[0]!;
      final now = shown(was, from: from);
      ratio ??= now / was;
      final line = m[5] == null ? '' : '${m[4]}${_num(_px(m[5]!, m[6]!) * now / was)}px';
      return '${m[1]}${_num(now)}px$line';
    });
    return out.replaceAllMapped(_line, (m) {
      final was = _px(m[1]!, m[2]!);
      final k = ratio;
      if (k != null) return 'line-height:${_num(was * k)}px';
      // Размер шрифта задан где-то ещё: интервал, в который обычный текст не
      // помещается, — долей от шрифта. До 10 px — распорка.
      return was > 10 && was < 20 ? 'line-height:1.35' : m[0]!;
    });
  }

  /// Таблица стилей (`<style>`): каждое правило отдельно.
  static String sheet(String css, {double from = _normalFrom}) =>
      _any.hasMatch(css) ? css.replaceAllMapped(_block, (m) => '{${declarations(m[1]!, from: from)}}') : css;

  /// Размер из объявлений, px; null — не задан (или в долях).
  static double? _sizeIn(String css) {
    final m = _size.firstMatch(css);
    if (m != null) return m[1] != null ? _px(m[1]!, m[2]!) : ofWord(m[3]!);
    final f = _short.firstMatch(css);
    return f == null ? null : _px(f[2]!, f[3]!);
  }

  static final _rule = RegExp(r'([^{}]+)\{([^{}]*)\}');

  /// С какого размера текст письма — обычный. 1С и часть программ пишут всё
  /// письмо 8–9 pt: это основной текст, а не примечание. Так считается, если
  /// письмо начинается мелким текстом и обычного в нём почти нет: короткий
  /// ответ с длинной мелкой оговоркой внизу остаётся ответом с оговоркой.
  static double bodyFrom(dom.Element body) {
    final own = <dom.Element, double>{};
    var tiny = false;
    void note(dom.Element e, double? px) {
      if (px == null || px <= 4) return;
      own[e] = px;
      tiny = tiny || px < _normalFrom;
    }

    var left = 60;
    for (final st in body.querySelectorAll('style')) {
      for (final m in _rule.allMatches(st.text)) {
        final px = _sizeIn(m[2]!);
        final sel = m[1]!.replaceAll(RegExp(r'<!--|-->|/\*[\s\S]*?\*/'), '').trim();
        if (px == null || sel.isEmpty || sel.contains('@') || sel.contains(':') || left-- <= 0) continue;
        if (RegExp(r'(^|,)\s*(html|body)\s*(,|$)').hasMatch(sel)) note(body, px);
        try {
          for (final e in body.querySelectorAll(sel)) {
            note(e, px);
          }
        } catch (_) {/* селектор не понят — пропускаем */}
      }
    }
    for (final f in body.querySelectorAll('font[size]')) {
      note(f, ofFontTag(f.attributes['size']));
    }
    for (final e in body.querySelectorAll('[style]')) {
      note(e, _sizeIn(e.attributes['style']!));
    }
    if (!tiny) return _normalFrom;

    final chars = <double, int>{};
    double? first;
    void walk(dom.Node n, double px) {
      if (n is dom.Text) {
        final len = n.data.trim().length;
        if (len == 0) return;
        first ??= px;
        chars[px] = (chars[px] ?? 0) + len;
        return;
      }
      if (n is! dom.Element || n.localName == 'style') return;
      final own0 = own[n] ?? px;
      for (final c in n.nodes) {
        walk(c, own0);
      }
    }

    walk(body, own[body] ?? base);
    if (first == null || first! >= _normalFrom) return _normalFrom;
    final all = chars.values.fold(0, (a, b) => a + b);
    final normal = chars.entries.where((e) => e.key >= _normalFrom).fold(0, (a, e) => a + e.value);
    if (normal * 5 > all) return _normalFrom;
    // Основной — тот, которым набрано больше всего; ещё мельче — примечания.
    return chars.entries.where((e) => e.key < _normalFrom).reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Всё письмо: `style`, `<style>` и `<font size>`.
  static void apply(dom.Element body) {
    final from = bodyFrom(body);
    // У письма Outlook один и тот же стиль повторяется сотни раз.
    final seen = <String, String>{};
    for (final e in body.querySelectorAll('[style]')) {
      final st = e.attributes['style']!;
      final out = seen[st] ??= declarations(st, from: from);
      if (out != st) e.attributes['style'] = out;
    }
    for (final st in body.querySelectorAll('style')) {
      final css = st.text;
      final out = sheet(css, from: from);
      if (out != css) st.text = out;
    }
    for (final f in body.querySelectorAll('font[size]')) {
      final px = ofFontTag(f.attributes['size']);
      if (px == null) continue;
      f.attributes.remove('size');
      final st = f.attributes['style'] ?? '';
      if (!_size.hasMatch(st)) f.attributes['style'] = 'font-size:${_num(shown(px, from: from))}px;$st';
    }
  }
}

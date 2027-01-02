import 'package:html/dom.dart' as dom;

/// Письмо — по ширине экрана без уменьшения (02.01.2027, просьба владельца:
/// одинаковый размер текста во всех письмах).
///
/// Рассылки и подписи Outlook свёрстаны на 600–800 px. На телефоне такое
/// письмо либо листалось вбок в каждой строке, либо уменьшалось целиком — и
/// текст у каждого письма был своего размера. Теперь вёрстка, которая не
/// помещается, сужается до экрана, а текст переносится. Таблица с данными
/// (четыре колонки и больше) не сжимается: она листается вбок одна, текст
/// вокруг неё стоит на месте.
///
/// Окно шире вёрстки (планшет, компьютер) показывает письмо как задумано:
/// правила действуют только ниже ширины самого элемента (@media).
abstract final class MailFluidWidth {
  /// Уже — на экране телефона помещается и так.
  static const int narrow = 320;

  /// Отметка элемента, который сужается: его ширина в px.
  static const mark = 'data-og-w';

  /// Рамка таблицы с данными.
  static const scrollClass = 'og-hs';

  /// Меньше колонок — таблица помещается на телефон, перенося строки.
  static const int dataColumns = 4;

  /// Стили рамки: ширина 0 с min-width 100 % — таблица не раздвигает письмо.
  static const css = '''
.og-hs{width:0;min-width:100%;overflow-x:auto;overflow-y:hidden;}
''';

  static final _cssWidth =
      RegExp(r'(?<![-\w])(min-)?width\s*:\s*(\d{2,4}(?:\.\d+)?)\s*(px|pt)', caseSensitive: false);
  static final _rule = RegExp(r'([^{}]+)\{([^{}]*)\}');
  static final _fluid =
      RegExp(r'(?<![-\w])(?:max-)?width\s*:\s*(?:\d+(?:\.\d+)?%|auto)', caseSensitive: false);

  static int _px(String v, String unit) => ((double.tryParse(v) ?? 0) * (unit.toLowerCase() == 'pt' ? 4 / 3 : 1)).round();

  /// Самая большая ширина (width, min-width) в объявлениях; 0 — нет.
  static int _widthIn(String css) {
    var best = 0;
    for (final m in _cssWidth.allMatches(css)) {
      final v = _px(m[2]!, m[3]!);
      if (v > best) best = v;
    }
    return best;
  }

  /// Ширина элемента: стиль важнее атрибута; 0 — не задана или в долях.
  static int widthOf(dom.Element e) {
    final st = e.attributes['style'];
    if (st != null) {
      final v = _widthIn(st);
      if (v > 0) return v;
      if (_fluid.hasMatch(st)) return 0;
    }
    final m = RegExp(r'^(\d+)(?:px)?$').firstMatch(e.attributes['width']?.trim() ?? '');
    return m == null ? 0 : int.parse(m[1]!);
  }

  static Iterable<dom.Element> _rows(dom.Element table) sync* {
    for (final c in table.children) {
      if (c.localName == 'tr') yield c;
      if (const {'tbody', 'thead', 'tfoot'}.contains(c.localName)) yield* c.children.where((r) => r.localName == 'tr');
    }
  }

  static Iterable<dom.Element> _cells(dom.Element row) =>
      row.children.where((c) => c.localName == 'td' || c.localName == 'th');

  static bool _hasText(dom.Element e) => e.text.trim().isNotEmpty;

  /// Таблица с данными: хотя бы две строки по [dataColumns] ячеек с текстом,
  /// без таблиц внутри (те — вёрстка).
  static bool isData(dom.Element table) {
    if (table.querySelector('table') != null) return false;
    var full = 0;
    for (final r in _rows(table)) {
      if (_cells(r).where(_hasText).length >= dataColumns && ++full >= 2) return true;
    }
    return false;
  }

  static final _space = RegExp(r'\s+');

  /// Примерная ширина таблицы, у которой она не задана: самое длинное слово
  /// каждой колонки. Точную знает только движок окна.
  static int _guess(dom.Element table) {
    final cols = <int>[];
    for (final r in _rows(table).take(60)) {
      var i = 0;
      for (final c in _cells(r)) {
        final span = int.tryParse(c.attributes['colspan']?.trim() ?? '') ?? 1;
        if (span == 1) {
          var longest = 0;
          for (final w in c.text.trim().split(_space)) {
            if (w.length > longest) longest = w.length;
          }
          while (cols.length <= i) {
            cols.add(0);
          }
          if (longest > cols[i]) cols[i] = longest;
        }
        i += span.clamp(1, 50);
      }
    }
    return cols.fold(0, (a, w) => a + w.clamp(0, 24) * 9 + 8);
  }

  /// Сузить вёрстку письма. Ответ — ширина самой широкой таблицы с данными
  /// (она листается вбок) или null, если всё помещается.
  static int? apply(dom.Element body) {
    final widths = <int>{};
    int? wide;

    for (final table in body.querySelectorAll('table')) {
      var w = widthOf(table);
      for (final r in _rows(table)) {
        final sum = _cells(r).fold(0, (a, c) => a + widthOf(c));
        if (sum > w) w = sum;
      }
      if (isData(table)) {
        final all = w > 0 ? w : _guess(table);
        if (all >= narrow && all <= 3000 && all > (wide ?? 0)) wide = all;
        final parent = table.parent;
        if (parent == null) continue;
        final box = dom.Element.tag('div')..classes.add(scrollClass);
        table.replaceWith(box);
        box.append(table);
        continue;
      }
      if (w < narrow) continue;
      table.attributes[mark] = '$w';
      widths.add(w);
    }

    for (final e in body.querySelectorAll('[width],[style]')) {
      switch (e.localName) {
        // Таблицы отмечены выше, картинки не шире экрана и так (базовый
        // стиль), ширина ячеек в обычной таблице — пожелание.
        case 'table' || 'img' || 'tr' || 'col' || 'colgroup' || 'tbody' || 'style':
          continue;
        case 'td' || 'th':
          if (!(e.attributes['style']?.toLowerCase().contains('min-width') ?? false)) continue;
      }
      final w = widthOf(e);
      if (w < narrow) continue;
      e.attributes[mark] = '$w';
      widths.add(w);
    }

    final css = StringBuffer();
    for (final w in widths.toList()..sort()) {
      final at = '[$mark="$w"]';
      css.write('@media (max-width:${w - 1}px){'
          '$at:not(td):not(th){width:min(${w}px,100%) !important;}'
          '$at{min-width:0 !important;max-width:100% !important;}'
          'table$at{table-layout:auto !important;}'
          '$at>*>tr>td,$at>*>tr>th{white-space:normal !important;min-width:0 !important;}}\n');
    }

    // Ширина из правил <style> (класс, id). Внутри @media — уже для другого
    // экрана, её не трогаем.
    for (final st in body.querySelectorAll('style')) {
      for (final m in _rule.allMatches(withoutMedia(st.text))) {
        final w = _widthIn(m[2]!);
        final sel = m[1]!.replaceAll(RegExp(r'<!--|-->|/\*[\s\S]*?\*/'), '').trim();
        if (w < narrow || w > 3000 || sel.isEmpty || sel.startsWith('@')) continue;
        css.write('@media (max-width:${w - 1}px){$sel{width:min(${w}px,100%) !important;min-width:0 !important;}}\n');
      }
    }
    if (css.isNotEmpty) body.append(dom.Element.tag('style')..text = css.toString());
    return wide;
  }

  /// CSS без блоков `@media … { … }` (со вложенными скобками).
  static String withoutMedia(String css) {
    final low = css.toLowerCase();
    if (!low.contains('@media')) return css;
    final out = StringBuffer();
    var i = 0;
    while (i < css.length) {
      final at = low.indexOf('@media', i);
      if (at < 0) {
        out.write(css.substring(i));
        break;
      }
      out.write(css.substring(i, at));
      final open = css.indexOf('{', at);
      if (open < 0) break;
      var depth = 0;
      var j = open;
      for (; j < css.length; j++) {
        if (css[j] == '{') depth++;
        if (css[j] == '}' && --depth == 0) break;
      }
      i = j + 1;
    }
    return out.toString();
  }
}

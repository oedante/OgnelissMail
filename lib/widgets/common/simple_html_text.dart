// lib/widgets/common/simple_html_text.dart
// Текст с простым оформлением из HTML — без WebView (01.12.2026, просьба
// владельца: описание собрания «только текстом без HTML компонентов или
// упрощённых (ссылки, цвета, картинки и прочее)»).
//
// Что показывается: абзацы и переносы строк, ссылки (нажимаются; адреса
// сайтов, почты и телефоны без разметки — тоже, Linkify), жирный,
// курсив, подчёркнутый, зачёркнутый, цвет текста, заголовки, списки (•),
// строки таблиц, картинки из интернета — только если [loadImages]
// (настройка «Картинки в письмах»), иначе их нет. Стили, скрипты, формы и
// невидимое — не показываются. Цвет, который плохо читается на фоне
// (чёрный в тёмной теме, белый в светлой), — цветом темы.

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;

import '../../core/utils/linkify.dart';
import 'org_selection.dart';

class SimpleHtmlText extends StatefulWidget {
  final String html;
  final TextStyle? style;

  /// Картинки из интернета (http/https).
  final bool loadImages;

  /// Нажатие на ссылку: адрес как есть (http, https, mailto, tel) и её
  /// видимый текст.
  final void Function(String url, String text) onLink;

  const SimpleHtmlText({
    super.key,
    required this.html,
    required this.onLink,
    this.style,
    this.loadImages = false,
  });

  @override
  State<SimpleHtmlText> createState() => _SimpleHtmlTextState();
}

class _SimpleHtmlTextState extends State<SimpleHtmlText> {
  final _recognizers = <TapGestureRecognizer>[];

  void _dropRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  @override
  void dispose() {
    _dropRecognizers();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _dropRecognizers();
    final theme = Theme.of(context);
    final base = widget.style ?? theme.textTheme.bodyMedium ?? const TextStyle();
    final spans = SimpleHtml.spans(
      widget.html,
      base: base,
      background: theme.colorScheme.surface,
      linkColor: theme.colorScheme.primary,
      loadImages: widget.loadImages,
      onLink: (url, text) {
        final r = TapGestureRecognizer()..onTap = () => widget.onLink(url, text);
        _recognizers.add(r);
        return r;
      },
    );
    return LetterSelectionArea(child: Text.rich(TextSpan(style: base, children: spans)));
  }
}

/// Разбор HTML в строки с оформлением (отдельно от виджета — для тестов).
class SimpleHtml {
  SimpleHtml._();

  static const _skip = {'style', 'script', 'head', 'title', 'meta', 'link', 'noscript', 'template', 'svg', 'object',
      'iframe', 'form', 'input', 'button', 'select', 'textarea'};
  static const _block = {'p', 'div', 'section', 'article', 'header', 'footer', 'blockquote', 'pre', 'table', 'tr',
      'ul', 'ol', 'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'hr', 'center', 'address', 'dl', 'dt', 'dd'};

  static List<InlineSpan> spans(
    String html, {
    required TextStyle base,
    required Color background,
    required Color linkColor,
    required GestureRecognizer Function(String url, String text) onLink,
    bool loadImages = false,
  }) {
    final out = <InlineSpan>[];
    // Последний выведенный знак: пробелы схлопываются, пустых строк
    // подряд — не больше одной.
    var last = '\n';
    var newlines = 2;

    TextStyle linkStyle(TextStyle s) =>
        s.copyWith(color: linkColor, decoration: TextDecoration.underline, decorationColor: linkColor);

    void text(String s, TextStyle style, GestureRecognizer? link) {
      final buf = StringBuffer();
      for (final ch in s.replaceAll(' ', ' ').runes.map(String.fromCharCode)) {
        final space = ch == ' ' || ch == '\t' || ch == '\r' || ch == '\n';
        if (space) {
          if (last == ' ' || last == '\n') continue;
          buf.write(' ');
          last = ' ';
        } else {
          buf.write(ch);
          last = ch;
          newlines = 0;
        }
      }
      if (buf.isEmpty) return;
      final t = buf.toString();
      var at = 0;
      // Адреса без разметки — ссылками; внутри готовой ссылки не ищутся.
      for (final m in link == null ? Linkify.findWithPhones(t) : const <LinkMatch>[]) {
        if (m.start > at) out.add(TextSpan(text: t.substring(at, m.start), style: style));
        final shown = t.substring(m.start, m.end);
        out.add(TextSpan(text: shown, style: linkStyle(style), recognizer: onLink(m.href, shown)));
        at = m.end;
      }
      if (at < t.length) out.add(TextSpan(text: t.substring(at), style: style, recognizer: link));
    }

    void breakLine({bool paragraph = false}) {
      final want = paragraph ? 2 : 1;
      if (out.isEmpty) return;
      // Пробел в конце строки не нужен.
      if (last == ' ' && out.last is TextSpan) {
        final t = out.last as TextSpan;
        final s = t.text ?? '';
        if (s.endsWith(' ')) {
          out[out.length - 1] =
              TextSpan(text: s.substring(0, s.length - 1), style: t.style, recognizer: t.recognizer);
        }
      }
      while (newlines < want) {
        out.add(const TextSpan(text: '\n'));
        newlines++;
      }
      last = '\n';
    }

    Color? readable(Color? c) {
      if (c == null) return null;
      final l1 = c.computeLuminance(), l2 = background.computeLuminance();
      final ratio = (l1 > l2 ? l1 + 0.05 : l2 + 0.05) / (l1 > l2 ? l2 + 0.05 : l1 + 0.05);
      return ratio >= 3 ? c : null;
    }

    void walk(dom.Node node, TextStyle style, GestureRecognizer? link) {
      if (node is dom.Text) {
        text(node.data, style, link);
        return;
      }
      if (node is! dom.Element) return;
      final tag = node.localName ?? '';
      if (_skip.contains(tag)) return;
      final css = _css(node.attributes['style']);
      if (css['display'] == 'none' || css['visibility'] == 'hidden' || node.attributes.containsKey('hidden')) return;
      var s = style;
      switch (tag) {
        case 'b' || 'strong' || 'th':
          s = s.copyWith(fontWeight: FontWeight.w700);
        case 'i' || 'em' || 'cite':
          s = s.copyWith(fontStyle: FontStyle.italic);
        case 'u' || 'ins':
          s = s.copyWith(decoration: TextDecoration.underline);
        case 's' || 'strike' || 'del':
          s = s.copyWith(decoration: TextDecoration.lineThrough);
        case 'h1' || 'h2' || 'h3':
          s = s.copyWith(fontWeight: FontWeight.w700, fontSize: (base.fontSize ?? 14) * 1.15);
        case 'h4' || 'h5' || 'h6':
          s = s.copyWith(fontWeight: FontWeight.w700);
        case 'code' || 'pre' || 'tt':
          s = s.copyWith(fontFamily: 'monospace');
      }
      final fw = css['font-weight'];
      if (fw == 'bold' || fw == 'bolder' || (int.tryParse(fw ?? '') ?? 0) >= 600) {
        s = s.copyWith(fontWeight: FontWeight.w700);
      }
      if (css['font-style'] == 'italic') s = s.copyWith(fontStyle: FontStyle.italic);
      if ((css['text-decoration'] ?? '').contains('underline')) s = s.copyWith(decoration: TextDecoration.underline);
      final color = readable(_color(css['color'] ?? (tag == 'font' ? node.attributes['color'] : null)));
      if (color != null && link == null) s = s.copyWith(color: color);

      var l = link;
      if (tag == 'a') {
        final href = (node.attributes['href'] ?? '').trim();
        final scheme = Uri.tryParse(href)?.scheme.toLowerCase() ?? '';
        if (const {'http', 'https', 'mailto', 'tel'}.contains(scheme)) {
          l = onLink(href, node.text);
          s = linkStyle(s);
        }
      }

      if (tag == 'br') {
        breakLine();
        return;
      }
      if (tag == 'hr') {
        breakLine();
        text('—————', s.copyWith(color: base.color?.withValues(alpha: 0.4)), null);
        breakLine();
        return;
      }
      if (tag == 'img') {
        final src = (node.attributes['src'] ?? '').trim();
        if (loadImages && (src.startsWith('https://') || src.startsWith('http://'))) {
          final w = double.tryParse(node.attributes['width'] ?? '');
          final h = double.tryParse(node.attributes['height'] ?? '');
          out.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: (h != null && h > 0 && h < 240) ? h : 240, maxWidth: w ?? 600),
              child: Image.network(
                src,
                fit: BoxFit.contain,
                semanticLabel: node.attributes['alt'],
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ));
          last = 'x';
          newlines = 0;
        }
        return;
      }
      final block = _block.contains(tag);
      final paragraph = tag == 'p' || tag.startsWith('h') && tag.length == 2;
      if (block) breakLine(paragraph: paragraph);
      if (tag == 'li') {
        breakLine();
        out.add(TextSpan(text: '•  ', style: s.copyWith(decoration: TextDecoration.none)));
        last = ' ';
        newlines = 0;
      }
      if (tag == 'td' && last != '\n') text('  ', s, null);
      for (final c in node.nodes) {
        walk(c, s, l);
      }
      if (block || tag == 'li') breakLine(paragraph: paragraph);
    }

    final doc = html_parser.parse(html);
    final body = doc.body;
    if (body == null) return out;
    for (final n in body.nodes) {
      walk(n, base, null);
    }
    // Пустые строки в конце не нужны.
    while (out.isNotEmpty && out.last is TextSpan && ((out.last as TextSpan).text ?? '').trim().isEmpty &&
        (out.last as TextSpan).children == null) {
      out.removeLast();
    }
    return out;
  }

  static Map<String, String> _css(String? style) {
    if (style == null || style.isEmpty) return const {};
    final out = <String, String>{};
    for (final part in style.split(';')) {
      final i = part.indexOf(':');
      if (i <= 0) continue;
      out[part.substring(0, i).trim().toLowerCase()] = part.substring(i + 1).trim().toLowerCase();
    }
    return out;
  }

  static const _named = {
    'black': 0xFF000000, 'white': 0xFFFFFFFF, 'red': 0xFFFF0000, 'green': 0xFF008000, 'blue': 0xFF0000FF,
    'navy': 0xFF000080, 'maroon': 0xFF800000, 'purple': 0xFF800080, 'teal': 0xFF008080, 'olive': 0xFF808000,
    'gray': 0xFF808080, 'grey': 0xFF808080, 'orange': 0xFFFFA500, 'darkred': 0xFF8B0000, 'darkblue': 0xFF00008B,
    'darkgreen': 0xFF006400,
  };

  static Color? _color(String? v) {
    if (v == null) return null;
    final s = v.trim().toLowerCase().replaceAll('!important', '').trim();
    if (s.startsWith('#')) {
      var hex = s.substring(1);
      if (hex.length == 3) hex = hex.split('').map((c) => '$c$c').join();
      if (hex.length != 6) return null;
      final n = int.tryParse(hex, radix: 16);
      return n == null ? null : Color(0xFF000000 | n);
    }
    final m = RegExp(r'^rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)').firstMatch(s);
    if (m != null) {
      int c(int i) => int.parse(m.group(i)!).clamp(0, 255);
      return Color.fromARGB(255, c(1), c(2), c(3));
    }
    final n = _named[s];
    return n == null ? null : Color(n);
  }
}

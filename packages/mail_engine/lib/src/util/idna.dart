/// Домен адреса для сервера (A4, 01.01.2027): «ivan@почта.рф» →
/// «ivan@xn--80a1acny.xn--p1ai» (Punycode, RFC 3492). Сервер без SMTPUTF8
/// адрес с кириллицей в домене отклоняет, а в таком виде принимает любой.
/// Имя до «@» не трогаем: для него перевода в ASCII нет.
String asciiDomainOf(String email) {
  final at = email.lastIndexOf('@');
  if (at < 0) return email;
  final domain = email.substring(at + 1);
  if (_ascii(domain)) return email;
  final labels = domain.toLowerCase().split(RegExp('[.\u3002\uFF0E\uFF61]'));
  return '${email.substring(0, at + 1)}${[for (final l in labels) _ascii(l) ? l : 'xn--${_punycode(l)}'].join('.')}';
}

bool _ascii(String s) => s.codeUnits.every((c) => c < 128);

String _punycode(String label) {
  const base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700;
  String digit(int d) => String.fromCharCode(d < 26 ? 97 + d : 22 + d);
  final input = label.runes.toList();
  final out = StringBuffer(String.fromCharCodes(input.where((c) => c < 128)));
  final basic = out.length;
  if (basic > 0) out.write('-');
  var n = 128, delta = 0, bias = 72, done = basic;
  while (done < input.length) {
    final m = input.where((c) => c >= n).reduce((a, b) => a < b ? a : b);
    delta += (m - n) * (done + 1);
    n = m;
    for (final c in input) {
      if (c < n) delta++;
      if (c != n) continue;
      var q = delta;
      for (var k = base;; k += base) {
        final t = (k - bias).clamp(tMin, tMax);
        if (q < t) break;
        out.write(digit(t + (q - t) % (base - t)));
        q = (q - t) ~/ (base - t);
      }
      out.write(digit(q));
      // Поправка смещения (RFC 3492, 6.1).
      var d = done == basic ? delta ~/ damp : delta ~/ 2;
      d += d ~/ (done + 1);
      var k = 0;
      while (d > (base - tMin) * tMax ~/ 2) {
        d ~/= base - tMin;
        k += base;
      }
      bias = k + (base - tMin + 1) * d ~/ (d + skew);
      delta = 0;
      done++;
    }
    delta++;
    n++;
  }
  return out.toString();
}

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

/// Домен для человека: «xn--80a1acny.xn--p1ai» → «почта.рф». Только когда
/// зона — кириллическая, а каждая часть — целиком кириллица или целиком
/// латиница: в остальных доменах кириллица может изображать латиницу
/// («аррӏе.com»), и они остаются как пришли.
String readableDomain(String domain) {
  final d = domain.toLowerCase();
  if (!d.contains('xn--')) return domain;
  final labels = <String>[];
  for (final l in d.split('.')) {
    if (!l.startsWith('xn--')) {
      if (!_ascii(l)) return domain;
      labels.add(l);
      continue;
    }
    final u = _fromPunycode(l.substring(4));
    // Обратно — то же самое: иначе показанное и настоящее имя разные.
    if (u == null || !_cyrillicLabel.hasMatch(u) || 'xn--${_punycode(u)}' != l) return domain;
    labels.add(u);
  }
  return _ascii(labels.last) ? domain : labels.join('.');
}

/// Адрес для человека ([readableDomain]). Для отправки, сравнения и
/// копирования — исходный.
String readableAddress(String email) {
  final at = email.lastIndexOf('@');
  if (at < 0) return email;
  final domain = email.substring(at + 1);
  final shown = readableDomain(domain);
  return identical(shown, domain) ? email : '${email.substring(0, at + 1)}$shown';
}

/// Домен в кириллической зоне, без смешения алфавитов («почта.рф», в любом
/// виде): латиницу он не изображает.
bool isCyrillicDomain(String domain) {
  final ascii = asciiDomainOf('x@${domain.trim().toLowerCase()}').substring(2);
  return readableDomain(ascii) != ascii;
}

/// Буквы русского, украинского, белорусского, сербского и македонского.
final _cyrillicLabel = RegExp(r'^(?=.*[а-яёіїєґўјљњћђџѓќѕ])[а-яёіїєґўјљњћђџѓќѕ0-9-]+$');

/// null — записано с ошибкой.
String? _fromPunycode(String s) {
  const base = 36, tMin = 1, tMax = 26, skew = 38, damp = 700;
  if (s.isEmpty || s.length > 59) return null;
  final cut = s.lastIndexOf('-');
  final out = cut > 0 ? s.substring(0, cut).codeUnits.toList() : <int>[];
  var n = 128, i = 0, bias = 72;
  for (var at = cut > 0 ? cut + 1 : 0; at < s.length;) {
    final was = i;
    var w = 1;
    for (var k = base;; k += base) {
      if (at >= s.length) return null;
      final c = s.codeUnitAt(at++);
      final digit = c >= 97 && c <= 122 ? c - 97 : (c >= 48 && c <= 57 ? c - 22 : -1);
      if (digit < 0) return null;
      i += digit * w;
      if (i > 0x7FFFFFFF) return null;
      final t = (k - bias).clamp(tMin, tMax);
      if (digit < t) break;
      w *= base - t;
      if (w > 0x7FFFFFFF) return null;
    }
    final size = out.length + 1;
    var d = was == 0 ? i ~/ damp : (i - was) ~/ 2;
    d += d ~/ size;
    var k = 0;
    while (d > (base - tMin) * tMax ~/ 2) {
      d ~/= base - tMin;
      k += base;
    }
    bias = k + (base - tMin + 1) * d ~/ (d + skew);
    n += i ~/ size;
    i %= size;
    if (n > 0x10FFFF) return null;
    out.insert(i++, n);
  }
  return String.fromCharCodes(out);
}

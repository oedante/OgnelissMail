// lib/services/mail/one_time_code.dart
// Одноразовый код из письма («Ваш код: 482913», «G-123456 is your Google
// verification code») — для кнопки «Копировать код» в уведомлении и в
// открытом письме (предложение 19.12.2026, владелец: «Предложения
// принимаются»).
//
// Код — 4–8 цифр (или «123 456», «123-456») рядом со словом «код», «пароль»,
// «code», «PIN» и т. п. на одном из языков приложения. Не код: номер
// заказа, телефона, договора, суммы, даты и время, год рядом с «©», числа в
// ссылках и адресах, «промокод», «код города», «код ошибки».
//
// Копия правил на Swift — OneTimeCode в ios/OgnelissNotifications/
// MailCheck.swift (уведомления расширения iPhone, только по теме письма):
// правите здесь — поправьте и там.

class OneTimeCode {
  OneTimeCode._();

  /// Сколько текста письма смотреть: код всегда в начале.
  static const maxText = 1500;

  /// Ключевое слово не дальше стольких знаков до кода…
  static const maxAfterKeyword = 60;

  /// …или после кода («482913 — ваш код», «482913 is your code»).
  static const maxBeforeKeyword = 40;

  // Слова «код» на языках приложения. Склонения — окончаниями, составные
  // немецкие и северные слова — списком: «Barcode», «Postcode», «промокод»
  // кодом подтверждения не считаются.
  static final _word = RegExp(
    r'(?<![\p{L}\p{N}])('
    r'код(?:а|у|ом|е|ы|ов)?|пароль|пароля|паролем|одноразов\p{L}*|подтвержд\p{L}*|підтвердж\p{L}*|верификац\p{L}*|'
    r'codes?|passcode|otp|pin|verification|verify|one[- ]time|2fa|'
    r'código|codigo|codice|verificaci\p{L}*|verificação|verifica|vérification|'
    r'bestätigungscode|sicherheitscode|einmalcode|anmeldecode|verifizierungscode|zugangscode|'
    r'verificatiecode|beveiligingscode|verifieringskod|bekræftelseskode|bekreftelseskode|vahvistuskoodi|'
    r'kod|kodu|kodunuz|kód|kódu|koodi|kode|weryfikac\p{L}*|doğrulama|ověřovací|overovací|'
    r'κωδικ\p{L}*|رمز|קוד'
    r')(?![\p{L}])',
    caseSensitive: false,
    unicode: true,
  );

  // Китайский, японский, корейский — без границ слова.
  static final _wordCjk = RegExp(r'(验证码|驗證碼|校验码|动态码|認証コード|確認コード|認証番号|ワンタイム|인증\s?번호|인증\s?코드)', unicode: true);

  // «Промо код», «zip code», «код города», «код ошибки» — не код входа:
  // слово перед «код» и начало текста после него.
  static const _badBefore = [
    'promo', 'промо', 'discount', 'скидоч', 'coupon', 'купон', 'voucher', 'gift', 'подароч',
    'zip', 'post', 'area', 'country', 'region', 'qr', 'bar', 'source', 'error', 'ошибк', 'status',
    'referral', 'invite', 'invitation', 'реферал', 'пригласит', 'card',
  ];
  static const _badAfter = [
    'товар', 'город', 'регион', 'стран', 'подразделен', 'продукт', 'ошибк', 'скидк', 'акци', 'купон',
    'error', 'product', 'postal', 'qr', 'промо', 'promo', 'discount', 'coupon',
  ];

  // Число не код, если прямо перед ним — «заказ», «№», «тел.» и т. п.
  // (начало слова: «пользователя» — не «тел»).
  static const _badLeft = [
    'заказ', 'order', 'номер', 'тел', 'phone', 'счет', 'счёт', 'invoice', 'инн', 'огрн', 'бик',
    'кпп', 'договор', 'contract', 'ticket', 'билет', 'рейс', 'flight', 'трек', 'track', 'copyright',
  ];
  static const _badSigns = ['№', '#', '©', '(c)'];

  static final _currency = RegExp(r'^[ \u00A0]?(₽|\$|€|£|¥|₸|₴|руб|р\.|rub|usd|eur|грн|тенге|сум)', caseSensitive: false);

  // Кандидат: 4–8 цифр или «123 456» / «123-456»; «G-123456» (Google) —
  // цифры. Не часть даты, времени, суммы, телефона, ссылки, адреса.
  static final _number = RegExp(
    r'(?<![\p{L}\p{N}#№+\-/.,:@_$€£₽=&?%])(?<!\p{N}[ \u00A0])(?:G-)?([0-9]{3}[ \-][0-9]{3}|[0-9]{4,8})'
    r'(?![\p{N}\p{L}]|[.,:/\-]\p{N}|[ \u00A0]\p{N}|@)',
    unicode: true,
  );

  /// Код из темы и начала текста; null — кода нет.
  static String? find(String? subject, String? text) {
    final s = (subject ?? '').trim();
    var t = (text ?? '').trim();
    if (t.length > maxText) t = t.substring(0, maxText);
    final fromSubject = s.isEmpty ? null : _best(s);
    if (fromSubject != null) return fromSubject;
    final fromText = t.isEmpty ? null : _best(t);
    if (fromText != null) return fromText;
    // «Код подтверждения» в теме, а в тексте только число («Введите его на
    // сайте: 482913») — единственное число в начале текста.
    if (s.isEmpty || t.isEmpty || _keywords(s).isEmpty) return null;
    final head = t.length > 300 ? t.substring(0, 300) : t;
    final lone = _candidates(head).where((c) => !_isYear(c.digits)).toList();
    return lone.length == 1 ? lone.single.digits : null;
  }

  // Кусок текста в нижнем регистре; границы — по исходному тексту.
  static String _slice(String text, int from, int to) =>
      text.substring(from < 0 ? 0 : from, to > text.length ? text.length : to).toLowerCase();

  static final _wordOrNumber = RegExp(r'[\p{L}\p{N}]+', unicode: true);
  static final _letters = RegExp(r'\p{L}+', unicode: true);

  static List<(int, int)> _keywords(String text) {
    final words = <(int, int)>[];
    for (final m in _word.allMatches(text)) {
      final prev = _wordOrNumber.allMatches(_slice(text, m.start - 24, m.start)).map((w) => w.group(0)!).lastOrNull;
      if (prev != null && _badBefore.any(prev.startsWith)) continue;
      final after = _slice(text, m.end, m.end + 16).trimLeft();
      if (_badAfter.any(after.startsWith)) continue;
      words.add((m.start, m.end));
    }
    for (final m in _wordCjk.allMatches(text)) {
      words.add((m.start, m.end));
    }
    return words;
  }

  static List<({int start, int end, String digits})> _candidates(String text) {
    final out = <({int start, int end, String digits})>[];
    for (final m in _number.allMatches(text)) {
      final left = _slice(text, m.start - 12, m.start);
      if (_badSigns.any(left.contains)) continue;
      final leftWords = _letters.allMatches(left).map((w) => w.group(0)!);
      if (leftWords.any((w) => _badLeft.any(w.startsWith))) continue;
      if (_currency.hasMatch(text.substring(m.end))) continue;
      out.add((start: m.start, end: m.end, digits: m.group(1)!.replaceAll(RegExp(r'[ \-]'), '')));
    }
    return out;
  }

  static bool _isYear(String digits) {
    if (digits.length != 4) return false;
    final n = int.parse(digits);
    return n >= 1900 && n <= 2099;
  }

  static String? _best(String text) {
    final words = _keywords(text);
    if (words.isEmpty) return null;
    String? best;
    var bestDistance = maxAfterKeyword + 1;
    for (final c in _candidates(text)) {
      var distance = maxAfterKeyword + 1;
      for (final (ws, we) in words) {
        if (we <= c.start && c.start - we < distance) distance = c.start - we;
        if (ws >= c.end && ws - c.end <= maxBeforeKeyword && ws - c.end < distance) distance = ws - c.end;
      }
      if (distance > maxAfterKeyword) continue;
      // Год («© 2026», «в 2025 году») — только сразу после слова «код».
      if (_isYear(c.digits) && distance > 15) continue;
      if (distance < bestDistance) {
        bestDistance = distance;
        best = c.digits;
      }
    }
    return best;
  }
}

// lib/src/net/auth_origins.dart
// Кому можно отдать пароль или токен службы (ТЗ 30.12.2026, этап A1).
//
// Адреса календарей и адресных книг приходят от сервера: principal, home-set,
// href, Location, а потом хранятся на устройстве. Раньше проверялось только,
// что адрес — HTTPS. Теперь перед КАЖДЫМ запросом с авторизацией адрес
// сверяется со списком узлов этой службы:
//   · узел, с которого начали (схема, имя и порт);
//   · домен организации и его поддомены — только стандартный порт HTTPS;
//   · узлы, названные явно (сервер IMAP ящика);
//   · известные службы из нескольких узлов (iCloud: pNN-caldav.icloud.com) —
//     по точному виду имени, а не по окончанию домена.
// Чистый Dart: список общий для клиента DAV приложения и движка.

/// Узлы, которым разрешено отдать авторизацию службы.
class AuthOrigins {
  /// Точные адреса: «имя:порт».
  final Set<String> _exact;

  /// Домен организации ('' — нет): сам домен и поддомены, порт 443.
  final String _orgDomain;

  /// Вид имён узлов распределённой службы, порт 443.
  final RegExp? _cluster;

  const AuthOrigins._(this._exact, this._orgDomain, this._cluster);

  /// Служба, которая начинается с адреса [start]. [orgDomain] — домен почты
  /// организации (для общедоступной почты не передавать: чужие поддомены
  /// gmail.com — не организация). [hosts] — ещё узлы, которым учётные данные
  /// этого ящика доверены и так.
  factory AuthOrigins.of(String start, {String? orgDomain, Iterable<String> hosts = const []}) {
    final u = Uri.tryParse(start.trim());
    final host = u == null || !isSafe(u) ? '' : u.host.toLowerCase();
    return AuthOrigins._(
      {
        if (host.isNotEmpty) '$host:${u!.port}',
        for (final h in hosts)
          if (h.trim().isNotEmpty) '${h.trim().toLowerCase()}:443',
      },
      (orgDomain ?? '').trim().toLowerCase(),
      _clusters[host],
    );
  }

  /// iCloud: вход — на общем узле, календари и контакты — на узле раздела
  /// («p52-caldav.icloud.com»; в материковом Китае — icloud.com.cn).
  static final Map<String, RegExp> _clusters = {
    for (final cn in ['', '.cn']) ...{
      'caldav.icloud.com$cn': RegExp(r'^(p\d{1,4}-)?caldav\.icloud\.com(\.cn)?$'),
      'contacts.icloud.com$cn': RegExp(r'^(p\d{1,4}-)?contacts\.icloud\.com(\.cn)?$'),
    },
  };

  /// Адрес годится для запроса с авторизацией сам по себе: HTTPS, есть узел,
  /// нет «логин@» (сетевой слой сделал бы из него свой заголовок).
  static bool isSafe(Uri u) => u.isScheme('https') && u.host.isNotEmpty && u.userInfo.isEmpty;

  bool allows(Uri u) {
    if (!isSafe(u)) return false;
    final host = u.host.toLowerCase();
    if (_exact.contains('$host:${u.port}')) return true;
    if (u.port != 443) return false;
    if (_orgDomain.isNotEmpty && (host == _orgDomain || host.endsWith('.$_orgDomain'))) return true;
    return _cluster?.hasMatch(host) ?? false;
  }

  bool allowsUrl(String url) {
    final u = Uri.tryParse(url);
    return u != null && allows(u);
  }
}

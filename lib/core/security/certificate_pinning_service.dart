// lib/core/security/certificate_pinning_service.dart
// Гибкий certificate pinning. НЕ привязан к конкретному домену:
// правила пиннинга настраиваются (домен -> список SHA-256 отпечатков),
// хранятся в SharedPreferences и могут редактироваться в настройках.
//
// Режимы:
//  - off:        принимать все сертификаты (dev / самоподписанные корп. CA)
//  - trustStore: стандартная системная проверка (по умолчанию для незнакомых хостов)
//  - pinned:     для доменов с заданными отпечатками — строгая сверка SHA-256
//
// Это даёт вариативность: одно приложение работает в любой организации,
// домен и отпечатки задаются администратором/пользователем, не зашиты в код.

import '../../services/security/managed_config.dart' show ManagedPolicy, ManagedRule;
import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../logging/app_logger.dart';
import 'trusted_ca_store.dart';

enum PinningMode { off, trustStore, pinned }

/// Правило пиннинга для домена (включая поддомены).
class PinRule {
  final String domain; // напр. example.com (включает *.example.com)
  final List<String> sha256Fingerprints; // base64 SHA-256 от DER-сертификата
  final bool includeSubdomains;

  const PinRule({
    required this.domain,
    required this.sha256Fingerprints,
    this.includeSubdomains = true,
  });

  Map<String, dynamic> toJson() => {
        'domain': domain,
        'fingerprints': sha256Fingerprints,
        'includeSubdomains': includeSubdomains,
      };

  /// Закрепление администратора («Безопасность → Закрепление сертификатов»,
  /// домен без «=») — проверяется всегда, и когда системная проверка
  /// сертификата прошла (решение владельца 08.11.2026). Сертификат, принятый
  /// пользователем в диалоге «Доверять?» (`=хост`), — только когда системная
  /// проверка не прошла: иначе после смены самоподписанного сертификата
  /// сервера на обычный вход закрылся бы до удаления правила.
  bool get strict => !domain.startsWith('=');

  factory PinRule.fromJson(Map<String, dynamic> j) => PinRule(
        domain: j['domain'] as String,
        sha256Fingerprints:
            (j['fingerprints'] as List).map((e) => e.toString()).toList(),
        includeSubdomains: j['includeSubdomains'] as bool? ?? true,
      );
}

/// Сертификат, который не прошёл проверку (для диалога «доверять ли»).
class RejectedCertificate {
  final String host;
  final int port;
  final String subject;
  final String issuer;
  final DateTime validFrom;
  final DateTime validTo;
  /// base64 SHA-256 от DER — формат правил пиннинга.
  final String fingerprint;
  /// Тот же отпечаток в виде AB:CD:… — для сверки с ИТ-отделом.
  final String fingerprintHex;
  final DateTime seenAt;
  /// Отклонён из-за несовпадения с закреплённым отпечатком (возможен
  /// перехват) — такой сертификат доверять не предлагаем.
  final bool pinMismatch;

  const RejectedCertificate({
    required this.host,
    required this.port,
    required this.subject,
    required this.issuer,
    required this.validFrom,
    required this.validTo,
    required this.fingerprint,
    required this.fingerprintHex,
    required this.seenAt,
    this.pinMismatch = false,
  });

  bool get expired => DateTime.now().isAfter(validTo);
}

/// Отпечаток SHA-256 в виде правил (base64): из base64 или из записи hex —
/// `AB:CD:…`, с пробелами или слитно. null — это не SHA-256. Пустое и
/// `AB:CD` раньше сохранялись как есть, не совпадали никогда — и сервер
/// становился недоступен (26.12.2026).
String? normalizeFingerprint(String raw) {
  final s = raw.trim().replaceFirst(RegExp(r'^sha-?256\s*[/:=]\s*', caseSensitive: false), '');
  final hex = s.replaceAll(RegExp(r'[:\s-]'), '');
  if (RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(hex)) {
    return base64Encode([for (var i = 0; i < 64; i += 2) int.parse(hex.substring(i, i + 2), radix: 16)]);
  }
  try {
    final bytes = base64Decode(base64.normalize(s));
    return bytes.length == 32 ? base64Encode(bytes) : null;
  } catch (_) {
    return null;
  }
}

class CertificatePinningService {
  static const _kMode = 'cert_pinning_mode';
  static const _kRules = 'cert_pinning_rules';
  static const _kTrustedCaDomains = 'cert_trusted_ca_domains';
  static const _kDomainPins = 'cert_trusted_domain_pins';

  final SharedPreferences _prefs;
  PinningMode _mode = PinningMode.trustStore;
  List<PinRule> _rules = [];
  // Домены, где принимаем пользовательские/самоподписанные CA (корп. сети)
  List<String> _trustedCaDomains = [];
  // Первый сертификат каждого сервера доверенного домена: сервер → отпечаток.
  Map<String, String> _domainPins = {};

  CertificatePinningService(this._prefs) {
    _load();
  }

  PinningMode get mode => _mode;
  List<PinRule> get rules => List.unmodifiable(_rules);
  List<String> get trustedCaDomains => List.unmodifiable(_trustedCaDomains);

  void _load() {
    final m = _prefs.getInt(_kMode);
    if (m != null) _mode = PinningMode.values[m.clamp(0, 2)];
    // «Принимать все сертификаты» в выпускаемой сборке недоступен: с ним
    // пароль домена и токены перехватываются в любой недоверенной сети
    // (гостевой Wi-Fi). Значение могло остаться от тестовой сборки или быть
    // записано в настройки извне.
    if (kReleaseMode && _mode == PinningMode.off) _mode = PinningMode.trustStore;
    final r = _prefs.getString(_kRules);
    if (r != null) {
      try {
        _rules = (jsonDecode(r) as List)
            .map((e) => PinRule.fromJson(e as Map<String, dynamic>))
            .toList();
      } catch (_) {}
    }
    final ca = _prefs.getStringList(_kTrustedCaDomains);
    if (ca != null) _trustedCaDomains = ca;
    final pins = _prefs.getString(_kDomainPins);
    if (pins != null) {
      try {
        _domainPins = Map<String, String>.from(jsonDecode(pins) as Map);
      } catch (_) {}
    }
  }

  Future<void> setMode(PinningMode mode) async {
    if (kReleaseMode && mode == PinningMode.off) mode = PinningMode.trustStore;
    _mode = mode;
    await _prefs.setInt(_kMode, mode.index);
  }

  Future<void> setRules(List<PinRule> rules) async {
    _rules = rules;
    await _prefs.setString(
        _kRules, jsonEncode(rules.map((e) => e.toJson()).toList()));
  }

  Future<void> addRule(PinRule rule) async {
    final updated = [..._rules.where((r) => r.domain != rule.domain), rule];
    await setRules(updated);
  }

  Future<void> removeRule(String domain) async {
    await setRules(_rules.where((r) => r.domain != domain).toList());
  }

  Future<void> setTrustedCaDomains(List<String> domains) async {
    _trustedCaDomains = domains;
    await _prefs.setStringList(_kTrustedCaDomains, domains);
    await _dropStalePins();
  }

  /// Домен убрали — его серверы забываются: добавленный снова начинает с
  /// чистого листа.
  Future<void> _dropStalePins() async {
    final before = _domainPins.length;
    _domainPins.removeWhere((h, _) => !_trustedCaDomains.any((d) => _domainMatches(h, d, true)));
    if (_domainPins.length != before) await _prefs.setString(_kDomainPins, jsonEncode(_domainPins));
  }

  /// Сервер доверенного домена (ревизия 02.01.2027). Система его сертификат
  /// не знает, поэтому запоминается первый, а дальше принимается только он.
  /// Раньше подходил любой. Сертификат сменился — отказ без пометки
  /// «несовпадение»: приложение спросит, доверять ли новому
  /// ([trustCertificate]).
  bool _domainTrusts(String rawHost, String Function() fingerprint) {
    final host = rawHost.toLowerCase();
    if (!_activeCaDomains.any((d) => _domainMatches(host, d, true))) return false;
    final fp = fingerprint();
    final known = _domainPins[host];
    if (known == null) {
      _domainPins[host] = fp;
      unawaited(_prefs.setString(_kDomainPins, jsonEncode(_domainPins)));
      AppLogger.info('Сертификат $host запомнен: домен в списке доверенных');
      return true;
    }
    if (known == fp) return true;
    AppLogger.warning('Сертификат $host сменился: в доверенном домене запомнен другой');
    return false;
  }

  /// Добавить хост/домен в доверенные self-signed CA, если его ещё нет.
  /// [exactHost] — только этот хост, без поддоменов (запись «=host»).
  Future<void> ensureTrustedCaDomain(String domain, {bool exactHost = false}) async {
    final d = '${exactHost ? '=' : ''}${domain.trim().toLowerCase()}';
    if (d.isEmpty || _trustedCaDomains.contains(d)) return;
    _trustedCaDomains = [..._trustedCaDomains, d];
    await _prefs.setStringList(_kTrustedCaDomains, _trustedCaDomains);
  }

  /// Убрать хост/домен из доверенных self-signed CA.
  Future<void> removeTrustedCaDomain(String domain) async {
    final d = domain.trim().toLowerCase();
    if (!_trustedCaDomains.contains(d)) return;
    _trustedCaDomains = _trustedCaDomains.where((e) => e != d).toList();
    await _prefs.setStringList(_kTrustedCaDomains, _trustedCaDomains);
    await _dropStalePins();
  }

  bool _domainMatches(String host, String domain, bool includeSub) {
    if (domain.startsWith('=')) return host == domain.substring(1);
    if (host == domain) return true;
    if (includeSub && host.endsWith('.$domain')) return true;
    return false;
  }

  /// Пользователь может сам доверять сертификатам (MDM
  /// allow_user_cert_trust, 2.2.0). Нет — его решения не действуют: ни
  /// принятые в «Доверять?» сертификаты (правила `=хост`), ни «доверенные
  /// домены»; закрепление администратора проверяется как обычно.
  static bool get _userTrust => ManagedPolicy.current.allowUserCertTrust;

  Iterable<PinRule> get _activeRules => _userTrust ? _rules : _rules.where((r) => r.strict);
  List<String> get _activeCaDomains => _userTrust ? _trustedCaDomains : const [];

  /// Вычислить base64 SHA-256 отпечаток DER-сертификата.
  static String fingerprintOf(X509Certificate cert) {
    return base64.encode(sha256.convert(cert.der).bytes);
  }

  /// SHA-256 в виде «AB:CD:…» — так его показывают браузеры и certutil.
  static String fingerprintHexOf(List<int> der) => sha256
      .convert(der)
      .bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(':');

  // Последние отклонённые сертификаты по хостам (в памяти, для диалога входа).
  final Map<String, RejectedCertificate> _rejected = {};

  void clearRejected() => _rejected.clear();

  /// Самый свежий отклонённый сертификат после [since] (вход начался тогда),
  /// только среди [hosts], если они заданы (фоновая синхронизация других
  /// ящиков и autodiscover не должны подменять причину отказа входа).
  RejectedCertificate? lastRejected({DateTime? since, Iterable<String>? hosts}) {
    final only = hosts?.map((h) => h.toLowerCase()).toSet();
    RejectedCertificate? best;
    for (final r in _rejected.values) {
      if (since != null && r.seenAt.isBefore(since)) continue;
      if (only != null && only.isNotEmpty && !only.contains(r.host)) continue;
      if (best == null || r.seenAt.isAfter(best.seenAt)) best = r;
    }
    return best;
  }

  void _remember(_CertInfo cert, String host, int port, {bool pinMismatch = false}) {
    _rejected[host.toLowerCase()] = RejectedCertificate(
      host: host.toLowerCase(),
      port: port,
      subject: cert.subject,
      issuer: cert.issuer,
      validFrom: cert.validFrom,
      validTo: cert.validTo,
      fingerprint: cert.fingerprint,
      fingerprintHex: fingerprintHexOf(cert.der),
      seenAt: DateTime.now(),
      pinMismatch: pinMismatch,
    );
  }

  /// Доверять ИМЕННО этому сертификату на ИМЕННО этом хосте (без поддоменов).
  /// Подмена сертификата при перехвате трафика сюда не пройдёт: отпечаток не
  /// совпадёт.
  /// Сервер сменит сертификат — пользователь увидит тот же диалог снова.
  Future<void> trustCertificate(RejectedCertificate c) async {
    // Организация запретила доверять сертификатам самому (MDM
    // allow_user_cert_trust, 2.2.0) — с объяснением строкой.
    if (ManagedPolicy.deny(ManagedRule.certTrust)) return;
    final domain = '=${c.host}';
    final existing = _rules.where((r) => r.domain == domain).expand((r) => r.sha256Fingerprints);
    await addRule(PinRule(
      domain: domain,
      sha256Fingerprints: {...existing, c.fingerprint}.toList(),
      includeSubdomains: false,
    ));
    _rejected.remove(c.host);
    AppLogger.warning('Сертификат ${c.host} принят пользователем по отпечатку ${c.fingerprintHex}');
  }

  /// Основной callback для HttpClient.badCertificateCallback (вызывается,
  /// только если сертификат НЕ прошёл системную проверку).
  /// Возвращает true, если сертификат следует принять.
  bool evaluate(X509Certificate cert, String host, int port) {
    // ЦС Минцифры, включённый для ящика этого хоста: сертификат выпущен им
    // (подпись, сроки, имя хоста). Правило с отпечатками для хоста главнее —
    // его проверяет _evaluateInfo.
    if (_mode != PinningMode.off &&
        !_hasRuleFor(host) &&
        (TrustedCaStore.instance?.acceptsByMincifry(cert.der, host) ?? false)) {
      return true;
    }
    return _evaluateInfo(_CertInfo(cert.der, cert.subject, cert.issuer,
        cert.startValidity, cert.endValidity), host, port);
  }

  bool _hasRuleFor(String rawHost) {
    final host = rawHost.toLowerCase();
    return _activeRules.any((r) => _domainMatches(host, r.domain, r.includeSubdomains));
  }

  /// То же для сертификата, отклонённого сетевым стеком Android (режим
  /// совместимости со шлюзом): решение уже принято на стороне Kotlin по
  /// [nativeTrustFor], здесь — запись отказа для диалога «Доверять?».
  bool evaluateDer({
    required List<int> der,
    required String subject,
    required String issuer,
    required DateTime validFrom,
    required DateTime validTo,
    required String host,
    required int port,
  }) =>
      _evaluateInfo(_CertInfo(der, subject, issuer, validFrom, validTo), host, port);

  /// Что сетевой стек Android может принять сверх системной проверки для
  /// [host]: отпечатки (base64 SHA-256) из правил хоста или запомненный
  /// сертификат доверенного домена; признак «любой сертификат» — только
  /// режим «принимать все» отладочной сборки. Логика та же, что в
  /// [evaluate]. Сервер доверенного домена, которого ещё не видели, сетевой
  /// стек отклоняет, [evaluateDer] запоминает — и запрос повторяется.
  ///
  /// [strict] — отпечатки закрепления администратора (см. [strictPinsFor]):
  /// сетевой стек проверяет их и после успешной системной проверки; null —
  /// строгих правил нет.
  ({List<String> fingerprints, bool acceptAny, List<String>? strict}) nativeTrustFor(String rawHost) {
    final host = rawHost.toLowerCase();
    if (_mode == PinningMode.off && !kReleaseMode) {
      return (fingerprints: const <String>[], acceptAny: true, strict: null);
    }
    final fps = <String>{};
    var anyRule = false;
    for (final rule in _activeRules) {
      if (!_domainMatches(host, rule.domain, rule.includeSubdomains)) continue;
      anyRule = true;
      fps.addAll(rule.sha256Fingerprints);
    }
    final strict = strictPinsFor(host)?.toList();
    if (anyRule) return (fingerprints: fps.toList(), acceptAny: false, strict: strict);
    final pin = _activeCaDomains.any((d) => _domainMatches(host, d, true)) ? _domainPins[host] : null;
    return (fingerprints: [?pin], acceptAny: false, strict: strict);
  }

  /// Отпечатки, допустимые для [rawHost] по строгим правилам (закрепление
  /// администратора): сертификат должен быть в КАЖДОМ подходящем правиле —
  /// пересечение. null — строгих правил для хоста нет.
  Set<String>? strictPinsFor(String rawHost) {
    if (_mode == PinningMode.off && !kReleaseMode) return null;
    final host = rawHost.toLowerCase();
    Set<String>? out;
    for (final rule in _rules) {
      if (!rule.strict || !_domainMatches(host, rule.domain, rule.includeSubdomains)) continue;
      final fps = rule.sha256Fingerprints.toSet();
      out = out == null ? fps : out.intersection(fps);
    }
    return out;
  }

  /// Проверка закрепления после установленного соединения — и когда
  /// системная проверка сертификата прошла (обычный ЦС или установленный
  /// пользователем). false — отпечаток не совпал: соединение закрывается,
  /// отказ запоминается для экрана входа (несовпадение — «возможен
  /// перехват», доверять не предлагается).
  bool checkStrict(X509Certificate cert, String host, int port) =>
      checkStrictDer(cert.der, host, port,
          subject: cert.subject, issuer: cert.issuer, validFrom: cert.startValidity, validTo: cert.endValidity);

  bool checkStrictDer(List<int> der, String host, int port,
      {String subject = '', String issuer = '', DateTime? validFrom, DateTime? validTo}) {
    final pins = strictPinsFor(host);
    if (pins == null) return true;
    final info = _CertInfo(der, subject, issuer, validFrom ?? DateTime(2000), validTo ?? DateTime(2000));
    if (pins.contains(info.fingerprint)) return true;
    AppLogger.warning('Cert pinning MISMATCH для $host (строгое правило): получен ${info.fingerprint}');
    _remember(info, host, port, pinMismatch: true);
    return false;
  }

  bool _evaluateInfo(_CertInfo cert, String host, int port) {
    final byRule = _mode == PinningMode.off ? null : _matchRule(cert, host);
    final ok = _evaluate(host, byRule, () => cert.fingerprint);
    if (!ok) _remember(cert, host, port, pinMismatch: byRule == false);
    return ok;
  }

  /// Правила с отпечатками для хоста: null — правил нет; true — сертификат
  /// есть в КАЖДОМ подходящем правиле. Правило администратора для домена
  /// не перекрывается правилом пользователя для отдельного хоста.
  bool? _matchRule(_CertInfo cert, String rawHost) {
    final host = rawHost.toLowerCase();
    String? fp;
    bool? result;
    for (final rule in _activeRules) {
      if (!_domainMatches(host, rule.domain, rule.includeSubdomains)) continue;
      fp ??= cert.fingerprint;
      if (!rule.sha256Fingerprints.contains(fp)) {
        AppLogger.warning(
            'Cert pinning MISMATCH для $host: получен $fp, ожидался один из ${rule.sha256Fingerprints}');
        return false;
      }
      result = true;
    }
    return result;
  }

  bool _evaluate(String host, bool? byRule, String Function() fingerprint) {
    switch (_mode) {
      case PinningMode.off:
        if (kReleaseMode) return false; // в выпускаемой сборке не бывает
        return true; // принимаем всё (отладка)
      case PinningMode.trustStore:
        // Сертификат, принятый пользователем по отпечатку для этого хоста.
        if (byRule != null) return byRule;
        // Доверенный домен — по запомненному сертификату; для остальных
        // badCertificateCallback вызывается только при ошибке проверки,
        // поэтому здесь — отказ (стандартная строгая проверка).
        return _domainTrusts(host, fingerprint);
      case PinningMode.pinned:
        // Правило для хоста
        if (byRule != null) return byRule;
        // Нет правила для хоста — доверяем системному стору / trustedCa
        return _domainTrusts(host, fingerprint);
    }
  }
}

/// Данные сертификата, общие для dart:io и сетевого стека Android.
class _CertInfo {
  final List<int> der;
  final String subject;
  final String issuer;
  final DateTime validFrom;
  final DateTime validTo;
  _CertInfo(this.der, this.subject, this.issuer, this.validFrom, this.validTo);
  late final String fingerprint = base64.encode(sha256.convert(der).bytes);
}

final certPinningProvider = Provider<CertificatePinningService>((ref) {
  throw UnimplementedError('Override in main.dart with SharedPreferences');
});

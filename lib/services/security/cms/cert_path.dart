// lib/services/security/cms/cert_path.dart
// Цепочка сертификата до удостоверяющего центра организации и список
// отозванных (CRL) — RFC 5280 в объёме, нужном S/MIME.
//
// Чего разбор не понимает, тому не доверяет: неизвестное критическое
// расширение, ограничения имён у промежуточного центра, подпись не RSA или
// с SHA-1, ключ короче 2048 бит.

import 'dart:typed_data';

import 'der.dart';
import 'rsa.dart';
import 'x509.dart';

/// Для чего нужен сертификат человека.
enum CertUse { sign, encrypt }

class CertPath {
  CertPath._();

  /// Центров между сертификатом и доверенным — не больше.
  static const _maxDepth = 5;

  /// Сертификаты в письме прислал отправитель: больше не перебираем.
  static const _maxExtra = 16;

  /// Цепочка от [leaf] до одного из [anchors] на момент [at]: сам сертификат,
  /// промежуточные из [extra], доверенный — последним. null — не построилась.
  static List<SmimeCert>? find(
    SmimeCert leaf, {
    required List<SmimeCert> anchors,
    Iterable<SmimeCert> extra = const [],
    required DateTime at,
    CertUse? use,
  }) {
    final l = _Info.read(leaf);
    if (l == null || !leaf.isValidAt(at) || !l.leafOk(use)) return null;
    final roots = [for (final a in anchors) ?_Info.read(a)].where((a) => a.anchorOk).toList();
    final middle = [for (final e in extra.take(_maxExtra)) ?_Info.read(e)].where((e) => e.issuerOk).toList();
    return _up(l, 0, roots, middle, at, {leaf.thumbprint});
  }

  /// [below] — сколько промежуточных центров уже под искомым.
  static List<SmimeCert>? _up(
      _Info c, int below, List<_Info> roots, List<_Info> middle, DateTime at, Set<String> seen) {
    bool issued(_Info ca) =>
        ca.cert.isValidAt(at) &&
        bytesEqual(c.cert.issuerDer, ca.subjectDer) &&
        (ca.pathLen == null || below <= ca.pathLen!) &&
        verifySignature(ca.cert, c.sigAlg, c.signed, c.signature);
    for (final r in roots) {
      if (issued(r)) return [c.cert, r.cert];
    }
    if (below >= _maxDepth) return null;
    for (final m in middle) {
      if (seen.contains(m.cert.thumbprint) || !issued(m)) continue;
      final rest = _up(m, below + 1, roots, middle, at, {...seen, m.cert.thumbprint});
      if (rest != null) return [c.cert, ...rest];
    }
    return null;
  }

  /// Подпись центра [ca] под [signed].
  static bool verifySignature(SmimeCert ca, String sigAlg, Uint8List signed, Uint8List signature) {
    final key = ca.rsa;
    final h = switch (sigAlg) {
      Oids.sha256WithRsa => 'sha256',
      Oids.sha384WithRsa => 'sha384',
      Oids.sha512WithRsa => 'sha512',
      _ => null,
    };
    if (key == null || h == null || key.n.bitLength < 2048) return false;
    try {
      return rsaVerify(key, h, digestOf(h, signed), signature);
    } catch (_) {
      return false;
    }
  }

  /// Адреса списков отозванных (http и https) из сертификата.
  static List<Uri> crlUrls(SmimeCert cert) {
    final ext = _Info.read(cert)?.ext[_Ext.crlPoints];
    if (ext == null) return const [];
    final out = <Uri>[];
    try {
      for (final point in Der.parse(ext.value).children) {
        out.addAll(_pointUrls(point.children.where((c) => c.tag == 0xA0).firstOrNull));
      }
    } catch (_) {}
    return out;
  }

  /// Сертификат [cert], названный организацией, может быть доверенным центром.
  static bool isAnchor(SmimeCert cert, DateTime at) =>
      cert.isValidAt(at) && (cert.rsa?.n.bitLength ?? 0) >= 2048 && (_Info.read(cert)?.anchorOk ?? false);

  /// Сертификат центра: в цепочке может быть промежуточным.
  static bool isAuthority(SmimeCert cert) => _Info.read(cert)?.issuerOk ?? false;
}

/// DistributionPointName [0] { fullName [0] GeneralNames } → адреса.
List<Uri> _pointUrls(Der? name) => [
      if (name != null)
        for (final full in name.children)
          if (full.tag == 0xA0)
            for (final gn in full.children)
              if (gn.tag == 0x86)
                if (Uri.tryParse(String.fromCharCodes(gn.content)) case final u?
                    when (u.isScheme('http') || u.isScheme('https')) && u.host.isNotEmpty)
                  u,
    ];

class _Ext {
  static const keyUsage = '2.5.29.15';
  static const basic = '2.5.29.19';
  static const nameConstraints = '2.5.29.30';
  static const crlPoints = '2.5.29.31';
  static const policies = '2.5.29.32';
  static const extKeyUsage = '2.5.29.37';
  static const issuingPoint = '2.5.29.28';
  static const known = {keyUsage, basic, crlPoints, policies, extKeyUsage, Oids.subjectAltName};
}

typedef _Extension = ({bool critical, Uint8List value});

/// Расширения; повтор — ошибка разбора (RFC 5280, 4.2).
Map<String, _Extension> _extensions(Der list) {
  final out = <String, _Extension>{};
  for (final e in list.children) {
    final p = e.children;
    final id = p[0].oid;
    if (out.containsKey(id)) throw const FormatException('X.509: duplicate extension');
    out[id] = (
      critical: p.length > 2 && p[1].tag == DerTag.boolean && p[1].content.first != 0,
      value: Uint8List.fromList(p.last.content),
    );
  }
  return out;
}

/// Содержимое BIT STRING без байта «лишних битов».
Uint8List _bits(Der d) => Uint8List.sublistView(d.content, 1);

/// То, чего нет в [SmimeCert]: подпись центра и расширения.
class _Info {
  final SmimeCert cert;
  final Uint8List signed;
  final Uint8List signature;
  final String sigAlg;
  final Uint8List subjectDer;
  final Map<String, _Extension> ext;

  _Info._(this.cert, this.signed, this.signature, this.sigAlg, this.subjectDer, this.ext);

  static _Info? read(SmimeCert cert) {
    try {
      final c = Der.parse(cert.der).children;
      final tbs = c[0].children;
      final o = tbs[0].tag == 0xA0 ? 1 : 0;
      // Алгоритм внутри подписанной части и снаружи — один и тот же.
      if (!bytesEqual(tbs[o + 1].encoded, c[1].encoded)) return null;
      final list = tbs.skip(o + 6).where((f) => f.tag == 0xA3).firstOrNull;
      return _Info._(cert, Uint8List.fromList(c[0].encoded), Uint8List.fromList(_bits(c[2])), c[1][0].oid,
          Uint8List.fromList(tbs[o + 4].encoded), list == null ? const {} : _extensions(list[0]));
    } catch (_) {
      return null;
    }
  }

  /// Расширения понятны, ограничений имён нет.
  bool get _readable =>
      !ext.containsKey(_Ext.nameConstraints) &&
      !ext.entries.any((e) => e.value.critical && !_Ext.known.contains(e.key));

  /// Разрешено ли назначение [bit] (KeyUsage); расширения нет — любое.
  bool allows(int bit) {
    final e = ext[_Ext.keyUsage];
    if (e == null) return true;
    try {
      final b = _bits(Der.parse(e.value));
      return b.length > bit >> 3 && b[bit >> 3] & (0x80 >> (bit & 7)) != 0;
    } catch (_) {
      return false;
    }
  }

  /// Для почты: расширенного назначения нет, оно «любое» или «почта».
  bool get _forMail {
    final e = ext[_Ext.extKeyUsage];
    if (e == null) return true;
    try {
      return Der.parse(e.value).children.any((k) => k.oid == '1.3.6.1.5.5.7.3.4' || k.oid == '2.5.29.37.0');
    } catch (_) {
      return false;
    }
  }

  ({bool ca, int? pathLen}) get _basic {
    final e = ext[_Ext.basic];
    if (e == null) return (ca: false, pathLen: null);
    try {
      final c = Der.parse(e.value).children;
      final ca = c.isNotEmpty && c[0].tag == DerTag.boolean && c[0].content.first != 0;
      return (ca: ca, pathLen: ca && c.length > 1 ? c[1].intValue : null);
    } catch (_) {
      return (ca: false, pathLen: null);
    }
  }

  late final int? pathLen = _basic.pathLen;

  /// Может выпускать сертификаты почты.
  bool get issuerOk => _readable && _basic.ca && allows(5) && _forMail;

  /// Доверенный центр назвала организация — расширений у него не сверяем, но
  /// сертификат человека вместо центра не годится.
  bool get anchorOk => _basic.ca && allows(5);

  bool leafOk(CertUse? use) =>
      _readable &&
      _forMail &&
      switch (use) {
        CertUse.sign => allows(0) || allows(1),
        CertUse.encrypt => cert.rsa != null && allows(2),
        null => true,
      };
}

/// Что сказал список отозванных.
enum CrlState { good, revoked, unusable }

class Crl {
  Crl._();

  /// Отозван ли [cert] по списку [der], полученному с [url] и подписанному
  /// [issuer]. Просроченный, чужой, неполный или непонятный список —
  /// [CrlState.unusable]. [until] — до какого времени ответ действует.
  static ({CrlState state, DateTime? until}) check(
      Uint8List der, SmimeCert cert, SmimeCert issuer, Uri url, DateTime now) {
    const unusable = (state: CrlState.unusable, until: null);
    try {
      final ca = _Info.read(issuer);
      if (ca == null || !ca.allows(6)) return unusable;
      final c = Der.parse(der).children;
      final f = c[0].children;
      var i = f[0].tag == DerTag.integer ? 1 : 0;
      if (!bytesEqual(f[i++].encoded, c[1].encoded)) return unusable;
      if (!bytesEqual(f[i++].encoded, cert.issuerDer)) return unusable;
      final from = f[i++].time, to = i < f.length ? f[i].time : null;
      if (to != null) i++;
      if (from == null || from.isAfter(now.add(const Duration(hours: 1)))) return unusable;
      // Без срока следующего выпуска список действует сутки.
      final until = to ?? from.add(const Duration(days: 1));
      if (!until.isAfter(now)) return unusable;
      if (!CertPath.verifySignature(issuer, c[1][0].oid, c[0].encoded, _bits(c[2]))) return unusable;
      final revoked = i < f.length && f[i].tag == DerTag.sequence ? f[i++] : null;
      if (i < f.length && f[i].tag == 0xA0 && !_covers(_extensions(f[i][0]), cert, url)) return unusable;
      for (final r in revoked?.children ?? const <Der>[]) {
        final e = r.children;
        // Непонятное критическое расширение записи — список читать нельзя.
        if (e.length > 2 && _extensions(e[2]).values.any((x) => x.critical)) return unusable;
        if (bytesEqual(e[0].encoded, cert.serialDer)) return (state: CrlState.revoked, until: until);
      }
      return (state: CrlState.good, until: until);
    } catch (_) {
      return unusable;
    }
  }

  /// Список — про такие сертификаты, как [cert]: свой раздел, все причины.
  static bool _covers(Map<String, _Extension> ext, SmimeCert cert, Uri url) {
    if (ext.entries.any((e) => e.value.critical && e.key != _Ext.issuingPoint)) return false;
    final point = ext[_Ext.issuingPoint];
    if (point == null) return true;
    final ca = CertPath.isAuthority(cert);
    for (final p in Der.parse(point.value).children) {
      final on = !p.constructed && p.content.isNotEmpty && p.content.first != 0;
      switch (p.tagNumber) {
        case 0:
          if (!_pointUrls(p).contains(url)) return false;
        case 1:
          if (on && ca) return false;
        case 2:
          if (on && !ca) return false;
        default:
          // Не все причины, чужие центры, сертификаты атрибутов.
          if (p.constructed || on || p.tagNumber == 3) return false;
      }
    }
    return true;
  }
}

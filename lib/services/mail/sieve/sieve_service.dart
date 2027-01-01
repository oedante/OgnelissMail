// lib/services/mail/sieve/sieve_service.dart
// Фильтры на сервере IMAP (Sieve): прочитать правила ящика и записать.
//
// Только ящики IMAP с паролем: у Gmail, Яндекса, Mail.ru, Outlook.com
// ManageSieve нет. Сервер — тот же, что IMAP, порт 4190; другой адрес или
// порт задаётся на экране фильтров и хранится в настройках телефона.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/network/certificate_pinning_bridge.dart';
import '../../../core/security/secure_storage_service.dart';
import '../../../data/models/account_model.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../net/system_dns.dart';
import 'managesieve_client.dart';
import 'sieve_rules.dart';

/// Состояние фильтров ящика.
class SieveState {
  /// Имя скрипта, где лежат правила (активный или «ogneliss»).
  final String scriptName;

  /// Активный скрипт на сервере уже есть.
  final bool hasActive;

  final List<SieveRule> rules;
  final SieveScriptParts parts;

  /// Текст скрипта целиком (как на сервере).
  final String script;

  /// Расширения Sieve сервера.
  final Set<String> extensions;

  /// Сервер и порт, к которым подключались.
  final String host;
  final int port;

  const SieveState({
    required this.scriptName,
    required this.hasActive,
    required this.rules,
    required this.parts,
    required this.script,
    required this.extensions,
    required this.host,
    required this.port,
  });
}

final sieveServiceProvider = Provider<SieveService>(
    (ref) => SieveService(ref.watch(secureStorageProvider), ref.watch(sharedPrefsProvider)));

class SieveService {
  final SecureStorageService _storage;
  final SharedPreferences _prefs;
  SieveService(this._storage, this._prefs);

  /// Ящики, где Sieve возможен.
  static bool supports(AccountModel a) => a.isActive && a.isImap && !a.isOAuth;

  String hostOf(AccountModel a) {
    final saved = _prefs.getString('sieve_host_${a.id}')?.trim() ?? '';
    if (saved.isNotEmpty) return saved;
    final imap = a.imapServer?.trim() ?? '';
    if (imap.isNotEmpty) return imap;
    return (AppConstants.serverConfigForEmail(a.email)?['imap'] as String?) ?? 'imap.${a.email.split('@').last}';
  }

  int portOf(AccountModel a) => _prefs.getInt('sieve_port_${a.id}') ?? 4190;

  Future<void> setServer(AccountModel a, String host, int port) async {
    await _prefs.setString('sieve_host_${a.id}', host.trim());
    await _prefs.setInt('sieve_port_${a.id}', port);
  }

  Future<T> _session<T>(AccountModel a, Future<T> Function(ManageSieveClient c) body) async {
    final host = hostOf(a);
    final port = portOf(a);
    final password = await _storage.getAccountPassword(a.id);
    if (password == null) throw const SieveException('no password', code: 'NO-PASSWORD');
    final c = ManageSieveClient(
      host: host,
      port: port,
      onBadCertificate: (cert) => CertificatePinningBridge.instance?.evaluate(cert, host, port) ?? false,
    );
    try {
      await c.connect(a.username.isNotEmpty ? a.username : a.email, password);
      return await body(c);
    } finally {
      unawaited(c.logout());
    }
  }

  /// Сервер фильтров отвечает и принимает вход; не вышло — исключение.
  Future<void> check(AccountModel a) => _session(a, (c) => c.listScripts());

  /// Прочитать правила.
  Future<SieveState> load(AccountModel a) => _session(a, (c) async {
        final scripts = await c.listScripts();
        final active = scripts.where((s) => s.active).firstOrNull;
        final name = active?.name ?? SieveRules.defaultScriptName;
        final exists = scripts.any((s) => s.name == name);
        final text = exists ? await c.getScript(name) : '';
        final parts = SieveRules.parse(text);
        AppLogger.info('Sieve ${a.email}: скриптов ${scripts.length}, активный «${active?.name ?? '—'}», '
            'наших правил ${parts.rules.length}');
        return SieveState(
          scriptName: name,
          hasActive: active != null,
          rules: parts.rules,
          parts: parts,
          script: text,
          extensions: c.extensions,
          host: c.host,
          port: c.port,
        );
      });

  /// Записать правила в скрипт (остальное содержимое скрипта сохраняется).
  /// Возвращает новый текст скрипта.
  ///
  /// Скрипт перечитывается: его могли изменить в веб-почте или с другого
  /// устройства, пока открыт экран. Чужие правки остаются; одно и то же
  /// правило изменили и там — исключение с кодом [changed].
  Future<String> saveRules(AccountModel a, SieveState st, List<SieveRule> rules) => _session(a, (c) async {
        final now = await _current(c, st.scriptName);
        final parts = SieveRules.parse(now.text);
        final merged = SieveRules.merge(st.rules, rules, parts.rules);
        if (merged == null) throw const SieveException('script changed on server', code: changed);
        final text = SieveRules.build(merged, parts.foreign, c.extensions);
        await _write(a, c, now.name, before: now.text, text: text, activate: !now.active);
        AppLogger.info('Sieve ${a.email}: записано правил ${merged.length} в «${now.name}»');
        return text;
      });

  /// Записать скрипт целиком (правка вручную) — в тот, что открывали. На
  /// сервере уже другой текст или другой активный скрипт — исключение с кодом
  /// [changed]; [force] — человек решил записать свой.
  Future<void> saveRaw(AccountModel a, SieveState st, String text, {bool force = false}) => _session(a, (c) async {
        final now = await _current(c, st.scriptName);
        final same = now.name == st.scriptName && _plain(now.text) == _plain(st.script);
        if (!same && !force) throw const SieveException('script changed on server', code: changed);
        // Активным стал другой скрипт: он остаётся на сервере как есть.
        final before = now.name == st.scriptName ? now.text : st.script;
        await _write(a, c, st.scriptName,
            before: before, text: text, activate: !now.active || now.name != st.scriptName);
      });

  /// Код исключения: пока правили, скрипт на сервере изменился.
  static const changed = 'CHANGED';

  /// Переводы строк сервер может хранить по-своему — это не правка.
  static String _plain(String s) => s.replaceAll('\r\n', '\n').trimRight();

  /// Активный скрипт, а если его нет — [fallback].
  static Future<({String name, String text, bool active})> _current(ManageSieveClient c, String fallback) async {
    final scripts = await c.listScripts();
    final active = scripts.where((s) => s.active).firstOrNull;
    final name = active?.name ?? fallback;
    final text = scripts.any((s) => s.name == name) ? await c.getScript(name) : '';
    return (name: name, text: text, active: active != null);
  }

  Future<void> _write(AccountModel a, ManageSieveClient c, String name,
      {required String before, required String text, required bool activate}) async {
    if (c.canCheck) await c.checkScript(text);
    // До записи: связь может оборваться, когда сервер уже всё принял.
    if (_plain(before) != _plain(text)) await _keep(a.id, name, before);
    await c.putScript(name, text);
    if (activate) await c.setActive(name);
  }

  // ─── Прежние версии скрипта ───

  static const _keepMax = 5;
  static const _keepBytes = 64 * 1024;

  /// В ключе — id ящика: удаляется вместе с ним. В резервную копию не идёт.
  static String _prevKey(String accountId) => '$prevPrefix$accountId';
  static const prevPrefix = 'sieve_prev_';

  /// Скрипты до последних записей с этого устройства, новые — первыми.
  List<SieveVersion> previous(String accountId) => [
        for (final s in _prefs.getStringList(_prevKey(accountId)) ?? const <String>[])
          ?SieveVersion.decode(s),
      ];

  Future<void> _keep(String accountId, String name, String text) async {
    if (text.trim().isEmpty || text.length > _keepBytes) return;
    final list = [
      SieveVersion(name, text, DateTime.now()),
      for (final v in previous(accountId))
        if (v.name != name || v.text != text) v,
    ];
    await _prefs.setStringList(_prevKey(accountId), [for (final v in list.take(_keepMax)) v.encode()]);
  }

  // ─── Где сервер фильтров ───

  /// Подмена DNS в тестах.
  @visibleForTesting
  static DnsLookup lookup = SystemDns.lookup;

  /// Сервер фильтров из записей DNS домена почты (RFC 5804, 1.8) — только
  /// предложить в окне «Сервер фильтров»: записи DNS не подписаны, и пароль
  /// по ним сам никуда не уходит.
  Future<({String host, int port})?> suggest(AccountModel a) async {
    final d = a.email.split('@').last.trim().toLowerCase();
    if (d.isEmpty) return null;
    try {
      final r = await lookup([DnsQuestion('_sieve._tcp.$d', DnsType.srv)]).timeout(const Duration(seconds: 4));
      final best = SystemDns.bestSrv(r.firstOrNull);
      if (best == null || best.target.isEmpty || best.port <= 0) return null;
      return (host: best.target, port: best.port);
    } catch (_) {
      return null;
    }
  }

  /// Адрес задан человеком.
  bool hasOwnServer(AccountModel a) => (_prefs.getString('sieve_host_${a.id}')?.trim() ?? '').isNotEmpty;
}

/// Скрипт, каким он был до записи.
class SieveVersion {
  final String name;
  final String text;
  final DateTime at;
  const SieveVersion(this.name, this.text, this.at);

  String encode() => jsonEncode({'n': name, 't': text, 'at': at.millisecondsSinceEpoch});

  static SieveVersion? decode(String s) {
    try {
      final j = jsonDecode(s) as Map<String, dynamic>;
      return SieveVersion(j['n'] as String, j['t'] as String, DateTime.fromMillisecondsSinceEpoch(j['at'] as int));
    } catch (_) {
      return null;
    }
  }
}

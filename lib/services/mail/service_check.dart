// lib/services/mail/service_check.dart
//
// Службы ящика и их проверка по одной (A7, 01.01.2027; ТЗ 7.1, экран «Службы
// ящика»): почта, отправка, календарь, контакты, фильтры на сервере. Отказ
// одной не мешает остальным, «не ответил» отличается от «не принял пароль».
//
// Проверка ничего не меняет и не отправляет: вход и список папок или
// разделов. Идёт только по нажатию — каждая попытка входа с неверным паролем
// приближает блокировку учётной записи.

import 'dart:async';
import 'dart:io';

import 'package:enough_mail/enough_mail.dart' show ImapException, SmtpException;
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mail_engine/mail_engine.dart' show ServiceState;

import '../../core/errors/app_exceptions.dart';
import '../../core/logging/app_logger.dart';
import '../../core/security/secure_storage_service.dart';
import '../../data/models/account_model.dart';
import '../../features/mail/providers/mail_providers.dart' show lastSyncAtProvider;
import '../sync/sync_service.dart' show syncServiceProvider;
import 'account_services.dart';
import 'dav/dav_credentials.dart';
import 'dav/dav_discovery.dart';
import 'dav/dav_pim_service.dart';
import 'dav/dav_providers.dart';
import 'engine/mail_engine_service.dart';
import 'ews/ews_service.dart';
import 'imap/imap_service.dart';
import 'oauth/oauth_proxy_client.dart';
import 'server_filters.dart';
import 'sieve/managesieve_client.dart' show SieveException;
import 'sieve/sieve_service.dart';

enum BoxService { mail, sending, calendar, contacts, filters }

/// Итог проверки. [error] — что ответил сервер, если причина не в словах
/// [state].
typedef ServiceReport = ({ServiceState state, DateTime? at, Object? error});

final serviceCheckProvider = Provider<ServiceCheck>(ServiceCheck.new);

class ServiceCheck {
  ServiceCheck(this._ref);
  final Ref _ref;

  final Map<(String, BoxService), ServiceReport> _last = {};
  final Map<(String, BoxService), Future<ServiceReport>> _running = {};

  /// Службы ящика. У Exchange почта, отправка, календарь и контакты — одно
  /// подключение: одна строка.
  static List<BoxService> servicesOf(AccountModel a) => [
        BoxService.mail,
        if (!_oneConnection(a)) ...[
          BoxService.sending,
          if (DavPimService.davAccount(a)) ...[
            BoxService.calendar,
            // У Mail.ru контактов по CardDAV нет.
            if (DavPimService.providerFor(a, MailService.contacts) != 'mailru') BoxService.contacts,
          ],
          if (_sieve(a)) BoxService.filters,
        ],
      ];

  static bool _oneConnection(AccountModel a) => a.isMsExchange || a.usesEas || a.usesEws;
  static bool coversPim(AccountModel a) => _oneConnection(a) && !a.isOnlineArchive;

  static bool _sieve(AccountModel a) =>
      SieveService.supports(a) && ServerFilters.applies(a) && ServerFilters.kindOf(a) == ServerFilterKind.sieve;

  static MailService? _dav(BoxService s) => switch (s) {
        BoxService.calendar => MailService.calendar,
        BoxService.contacts => MailService.contacts,
        _ => null,
      };

  /// Узел службы — чтобы было видно, что чинить; пусто — не известен.
  String hostOf(AccountModel a, BoxService s) {
    final dav = _dav(s);
    if (dav != null) return Uri.tryParse(DavPimService.startOf(a, dav) ?? '')?.host ?? '';
    return switch (s) {
          BoxService.sending => a.smtpServer,
          BoxService.filters => _ref.read(sieveServiceProvider).hostOf(a),
          _ when _oneConnection(a) => _hostIn(a.exchangeServer ?? a.ewsUrl),
          _ => a.imapServer,
        } ??
        '';
  }

  static String? _hostIn(String? server) =>
      server == null || !server.contains('://') ? server : Uri.tryParse(server)?.host;

  /// Что известно без новой проверки.
  ServiceReport known(AccountModel a, BoxService s) {
    final mine = _last[(a.id, s)];
    final dav = _dav(s);
    if (s == BoxService.mail) {
      final err = _ref.read(syncServiceProvider).accountError(a.id);
      if (err != null && mine == null) return (state: stateOf(err), at: null, error: stateOf(err) == ServiceState.unknown ? err : null);
      final at = _ref.read(lastSyncAtProvider(a.id)).value;
      if (at != null && (mine?.at == null || at.isAfter(mine!.at!))) {
        return (state: ServiceState.available, at: at, error: null);
      }
    }
    if (dav == null) return mine ?? (state: ServiceState.unknown, at: null, error: null);
    // Почту, календарь и контакты проверяет и синхронизация — кто позже, тот и
    // прав.
    final b = AccountServices.of(a, dav);
    if (b?.checkedAt == null || mine?.at != null && !b!.checkedAt!.isAfter(mine!.at!)) {
      return mine ?? (state: ServiceState.unknown, at: null, error: null);
    }
    return (state: ServiceState.of(b!.state), at: b.checkedAt, error: null);
  }

  bool running(AccountModel a, BoxService s) => _running.containsKey((a.id, s));

  /// Проверить одну службу. Второе нажатие присоединяется к идущей проверке.
  Future<ServiceReport> check(AccountModel a, BoxService s) =>
      // Фигурные скобки нужны: вернуть удалённый Future — ждать самого себя.
      _running[(a.id, s)] ??= _check(a, s).whenComplete(() {
        _running.remove((a.id, s));
      });

  /// Проверить всё. Почта не приняла вход — тот же пароль другим службам не
  /// предлагаем: лишние неудачные попытки блокируют учётную запись. Службы на
  /// своём сервере человека проверяются всё равно.
  Future<void> checkAll(AccountModel a, {void Function()? onStep}) async {
    final all = servicesOf(a);
    final mail = check(a, BoxService.mail);
    onStep?.call();
    final refused = (await mail).state == ServiceState.needsAuth;
    onStep?.call();
    await Future.wait([
      for (final s in all.skip(1))
        if (!refused || _ownServer(a, s)) check(a, s).whenComplete(() => onStep?.call()),
    ]);
  }

  static bool _ownServer(AccountModel a, BoxService s) {
    final dav = _dav(s);
    return dav != null && AccountServices.own(a.id, dav) != null;
  }

  Future<ServiceReport> _check(AccountModel a, BoxService s) async {
    ServiceState state;
    Object? error;
    try {
      state = await probe(a, s).timeout(const Duration(seconds: 90));
    } catch (e) {
      state = stateOf(e);
      error = state == ServiceState.unknown ? e : null;
      AppLogger.info('Проверка службы ${s.name}: ${state.name} — $e');
    }
    return _last[(a.id, s)] = (state: state, at: DateTime.now(), error: error);
  }

  /// Один запрос к службе; ошибка — исключением.
  @visibleForTesting
  Future<ServiceState> probe(AccountModel a, BoxService s) async {
    final dav = _dav(s);
    if (dav != null) return _probeDav(a, dav);
    switch (s) {
      case BoxService.sending:
        await _ref.read(imapServiceProvider).checkSmtp(a);
      case BoxService.filters:
        await _ref.read(sieveServiceProvider).check(a);
      case _ when a.usesEws:
        await _ref.read(ewsServiceProvider).getFolders(a);
      case _ when _oneConnection(a):
        final engine = _ref.read(mailEngineServiceProvider);
        // Не подключился — папок нет, а причина отдельно.
        if ((await engine.getFolders(a)).isEmpty) {
          throw Exception(engine.lastConnectError(a.id) ?? 'no folders');
        }
      case _:
        await _ref.read(imapServiceProvider).getFolders(a);
    }
    return ServiceState.available;
  }

  Future<ServiceState> _probeDav(AccountModel a, MailService s) async {
    final storage = _ref.read(secureStorageProvider);
    await DavCredentials.restoreOwnServers(storage, a.id);
    if (DavPimService.providerFor(a, s) == null) {
      // Ещё не нашлась: поискать сейчас, не дожидаясь срока.
      await AccountServices.retryNow(accountId: a.id);
      await DavDiscovery.ensure(
          a, DavPimService.knownProviderOf(a), () => DavCredentials.passwordBasic(a, storage));
      if (DavPimService.providerFor(a, s) == null) return AccountServices.state(a.id, s);
    }
    final auth = await DavCredentials.authorization(a, storage,
        proxy: OAuthProxyClient(storage), contacts: s == MailService.contacts);
    if (auth == null) return ServiceState.needsAuth;
    return _ref.read(davPimServiceProvider).check(a, s, auth);
  }

  static final _smtpAuth = RegExp(r'^\s*(?:530|534|535|538)\b');

  /// Что означает ошибка службы.
  static ServiceState stateOf(Object e) {
    if (e is TlsRequiredException) return ServiceState.blockedByPolicy;
    if (e is AuthException) return ServiceState.needsAuth;
    if (e is OAuthRefreshFailure) return e.needsSignIn ? ServiceState.needsAuth : ServiceState.unreachable;
    if (e is SieveException) {
      return switch (e.code) {
        'NO-PASSWORD' || 'AUTH' => ServiceState.needsAuth,
        _ => ServiceState.unknown,
      };
    }
    // Сертификат не подошёл — это не «сервер молчит».
    if (e is TlsException) return ServiceState.unknown;
    if (e is TimeoutException || e is SocketException || looksTransientError(e)) return ServiceState.unreachable;
    if (e is SmtpException) {
      return _smtpAuth.hasMatch('${e.response.code}') ? ServiceState.needsAuth : ServiceState.unknown;
    }
    if (e is ImapException) {
      return ImapService.isAuthRejection(e) ? ServiceState.needsAuth : ServiceState.unreachable;
    }
    final t = '$e';
    // Входить нечем: пароля или токена на устройстве нет.
    if (RegExp(r'\b401\b|No (?:OAuth token|password)|нет OAuth-токена|пароль не найден').hasMatch(t)) return ServiceState.needsAuth;
    if (RegExp(r'\b403\b').hasMatch(t)) return ServiceState.forbidden;
    return ServiceState.unknown;
  }
}

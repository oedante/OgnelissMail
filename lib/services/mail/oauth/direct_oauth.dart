// lib/services/mail/oauth/direct_oauth.dart
// Вход без сервера входа (1.6.2, решение владельца 13.10.2026): приложение
// само — публичный клиент провайдера (OAuth 2.0 для установленных
// приложений, RFC 8252) с PKCE (RFC 7636). Секретов в приложении нет;
// код обменивается на токены прямо у провайдера, обновление токена — тоже.
//
// Провайдеры:
//   • google    — календарь и контакты Google (почта Gmail с 2.6.7 — по
//     паролю приложения);
//   • microsoft — Outlook.com / Hotmail (IMAP/SMTP);
//   • exchange  — Exchange Online (Microsoft 365) по ActiveSync и EWS;
//   • yandex    — Яндекс Почта (IMAP/SMTP), календарь и контакты (2.2.0,
//     решение владельца 10.11.2026: вход без сервера). Только телефон и Mac.
//
// Идентификаторы клиентов — при сборке (config/dart_defines.json, не
// секреты, но свои у каждой сборки):
//   GOOGLE_ANDROID_CLIENT_ID — клиент «Android» в Google Cloud Console
//     (пакет com.ogneliss.mail + SHA-1 ключа подписи Google Play), в его
//     «Дополнительных настройках» включить «Custom URI scheme»;
//   GOOGLE_IOS_CLIENT_ID — клиент «iOS» (Bundle ID com.ogneliss.mail);
//   GOOGLE_DESKTOP_CLIENT_ID / GOOGLE_DESKTOP_CLIENT_SECRET — клиент
//     «Desktop app» (секрет такого клиента Google секретом не считает);
//   MS_CLIENT_ID — регистрация приложения в Microsoft Entra: «Accounts in any
//     organizational directory and personal Microsoft accounts», платформа
//     «Mobile and desktop applications», адреса возврата
//     com.ogneliss.mail://oauth/microsoft и http://localhost; «Allow public
//     client flows» = Yes. Адреса возврата — именно в платформе «Mobile and
//     desktop applications» (не «Web»): иначе login.live.com отвечает
//     «redirect_uri is not valid». Exchange Online входит через
//     /organizations (только рабочие учётные записи), Outlook.com — /common. API permissions (Delegated): Office 365 Exchange
//     Online → EAS.AccessAsUser.All, EWS.AccessAsUser.All; IMAP.AccessAsUser.All,
//     SMTP.Send; offline_access, openid, email, profile.
//     Microsoft Graph для Exchange Online (1.8.10, [graphConsentScopes]):
//     User.Read, User.ReadBasic.All, People.Read, Mail.ReadWrite,
//     MailboxSettings.ReadWrite; общие ящики (01.01.2027, просятся только при
//     добавлении общего ящика) — Mail.ReadWrite.Shared, Mail.Send.Shared,
//     Calendars.ReadWrite.Shared, Contacts.ReadWrite.Shared; по желанию (согласие администратора) —
//     Place.Read.All (переговорные) и GroupMember.Read.All (состав рассылок).
//   Яндекс — клиент AppConstants.yandexClientId (oauth.yandex.ru): платформы
//     «iOS-приложение» (App ID с префиксом команды) и «Android-приложение»
//     (пакет com.ogneliss.mail и SHA-256 ключей подписи), права mail:imap_full,
//     mail:smtp, login:info, login:email, calendar:all, addressbook:all.
//     Возврат — схема yx<ClientID>:///auth/finish?platform=ios|android, как у
//     LoginSDK Яндекса (его код открыт, Apache-2.0; сам SDK не подключаем:
//     на Android он отдаёт токен без refresh-токена). Обмен кода — с
//     code_verifier, без секрета. Windows и Linux — через сервер входа.
// Клиент не задан — вход идёт как раньше (через сервер входа, если он есть).
//
// Microsoft Graph (1.8.10, замечание владельца 29.10.2026: Microsoft
// переводит Exchange Online с EWS на Graph — EWS отключается с октября 2026,
// окончательно в апреле 2027). При входе в Exchange Online приложение просит
// согласие и на права Graph; токен Graph — отдельный, его выдаёт тот же
// refresh-токен (graph_tokens.dart; запросы — движок, me.GraphEngine). Организация не
// разрешает такие права без администратора — вход повторяется без них
// (ActiveSync работает и так).
//
// Адреса возврата: телефон — своя схема приложения (com.ogneliss.mail),
// её перехватывает flutter_web_auth_2 (Custom Tabs / ASWebAuthenticationSession);
// компьютер — loopback 127.0.0.1/localhost на свободном порту.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;
import 'package:mail_engine/mail_engine.dart' as me;
import 'package:url_launcher/url_launcher.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../core/logging/app_logger.dart';
import 'oauth_service.dart' show OAuthResult;
import 'proxy_pkce.dart' show OAuthProviderError;

/// Публичный клиент провайдера для этой платформы.
class DirectOAuthClient {
  /// 'google' | 'microsoft' | 'exchange'.
  final String provider;
  final String clientId;
  /// Только у клиента Google «Desktop app» (Google требует его при обмене
  /// кода и не считает секретом).
  final String? clientSecret;
  final Uri authorizeEndpoint;
  final Uri tokenEndpoint;
  final List<String> scopes;

  /// Права, на которые просится согласие при входе, если их больше, чем у
  /// токена ([scopes]): Exchange Online — ещё и Microsoft Graph. Токен
  /// выдаётся только на [scopes] (один ресурс на токен), токен Graph — по
  /// тому же refresh-токену отдельно. null — как [scopes].
  final List<String>? consentScopes;
  final Map<String, String> extraParams;

  const DirectOAuthClient({
    required this.provider,
    required this.clientId,
    this.clientSecret,
    required this.authorizeEndpoint,
    required this.tokenEndpoint,
    required this.scopes,
    this.consentScopes,
    this.extraParams = const {},
  });

  /// Тот же клиент без дополнительных прав при входе.
  DirectOAuthClient withoutExtraConsent() => DirectOAuthClient(
        provider: provider,
        clientId: clientId,
        clientSecret: clientSecret,
        authorizeEndpoint: authorizeEndpoint,
        tokenEndpoint: tokenEndpoint,
        scopes: scopes,
        extraParams: extraParams,
      );

  /// Вход Exchange Online с правами ещё и на общую почту. Учётную запись
  /// выбирать не нужно — человек уже вошёл, нужно только его согласие.
  DirectOAuthClient withSharedMailboxes() => DirectOAuthClient(
        provider: provider,
        clientId: clientId,
        clientSecret: clientSecret,
        authorizeEndpoint: authorizeEndpoint,
        tokenEndpoint: tokenEndpoint,
        scopes: scopes,
        consentScopes: [...(consentScopes ?? scopes), ...me.GraphEngine.sharedScopes],
      );

  /// Отметка для хранилища: по ней обновляется токен ящика.
  String get marker => '$provider|$clientId';
}

class DirectOAuth {
  DirectOAuth._();

  static const _googleAndroid = String.fromEnvironment('GOOGLE_ANDROID_CLIENT_ID');
  static const _googleIos = String.fromEnvironment('GOOGLE_IOS_CLIENT_ID');
  static const _googleDesktop = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
  static const _googleDesktopSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');
  static const _ms = String.fromEnvironment('MS_CLIENT_ID');

  /// Своя схема приложения (AndroidManifest, Info.plist).
  static const appScheme = 'com.ogneliss.mail';

  static bool get _mobile => Platform.isAndroid || Platform.isIOS || Platform.isMacOS;
  static bool get _desktop => Platform.isWindows || Platform.isLinux;

  static final _googleAuth = Uri.parse('https://accounts.google.com/o/oauth2/v2/auth');
  static final _googleToken = Uri.parse('https://oauth2.googleapis.com/token');
  static final _msAuth = Uri.parse('https://login.microsoftonline.com/common/oauth2/v2.0/authorize');
  static final _msToken = Uri.parse('https://login.microsoftonline.com/common/oauth2/v2.0/token');
  // Exchange Online (1.6.9): только рабочие и учебные учётные записи. Через
  // «common» личная учётная запись (Outlook.com, адрес Gmail как логин
  // Microsoft) уходила на login.live.com, и тот отвечал «redirect_uri is not
  // valid» — а ActiveSync и EWS по OAuth личным ящикам и не положены.
  static final _orgAuth = Uri.parse('https://login.microsoftonline.com/organizations/oauth2/v2.0/authorize');
  static final _orgToken = Uri.parse('https://login.microsoftonline.com/organizations/oauth2/v2.0/token');
  static final _yandexAuth = Uri.parse('https://oauth.yandex.ru/authorize');
  static final _yandexToken = Uri.parse('https://oauth.yandex.ru/token');
  static final _yandexInfo = Uri.parse('https://login.yandex.ru/info?format=json');

  /// Права Яндекса задаются в регистрации приложения; в запросе их не
  /// перечисляем — Яндекс выдаёт отмеченные там (лишнее в запросе — отказ
  /// invalid_scope).
  static const _yandexScopes = <String>[];

  static const _googleScopes = [
    'openid', 'email', 'profile',
    // Почта Gmail — по паролю приложения (2.6.7): https://mail.google.com/
    // не запрашивается (письмо Google 19.11.2026 — доступ к почте требует
    // платной проверки CASA). Остались календарь и контакты.
    'https://www.googleapis.com/auth/calendar',
    'https://www.googleapis.com/auth/carddav',
    // Фото собеседников из профилей Google (2.6.2): сохранённые и «Другие
    // контакты» — только адрес и фото (GooglePeoplePhotos). Пока Google не
    // одобрил эти разрешения, сборку можно выпустить без них:
    // --dart-define=GOOGLE_PEOPLE_SCOPES=false.
    if (googlePeopleScopes) ...[
      'https://www.googleapis.com/auth/contacts.readonly',
      'https://www.googleapis.com/auth/contacts.other.readonly',
    ],
  ];

  /// Разрешения People API (фото собеседников) в запросе входа Google.
  static const googlePeopleScopes = bool.fromEnvironment('GOOGLE_PEOPLE_SCOPES', defaultValue: true);
  static const _outlookScopes = [
    'openid', 'email', 'profile', 'offline_access',
    'https://outlook.office.com/IMAP.AccessAsUser.All',
    'https://outlook.office.com/SMTP.Send',
  ];
  /// ActiveSync и EWS — один ресурс (outlook.office365.com), один токен.
  static const _exchangeScopes = [
    'openid', 'email', 'profile', 'offline_access',
    'https://outlook.office365.com/EAS.AccessAsUser.All',
    'https://outlook.office365.com/EWS.AccessAsUser.All',
  ];

  /// Microsoft Graph для Exchange Online (1.8.10): права, на которые
  /// просится согласие при входе (список — в движке,
  /// me.GraphEngine.consentScopes). Все — без согласия администратора:
  /// User.Read — своя карточка и фото; User.ReadBasic.All — фото коллег;
  /// People.Read — должность, отдел и телефоны коллег; Mail.ReadWrite —
  /// подсказки MailTips и «Восстановить удалённые»;
  /// MailboxSettings.ReadWrite — правила сервера. Права с согласием
  /// администратора (Place.Read.All, GroupMember.Read.All) при входе не
  /// просятся: обычный сотрудник не смог бы войти; если администратор их
  /// выдал организации, токен ([graphScopes]) получит их сам.
  static const graphConsentScopes = me.GraphEngine.consentScopes;

  /// Токен Graph — со всеми правами, на которые есть согласие (свои при
  /// входе и выданные администратором организации).
  static const graphScopes = me.GraphEngine.tokenScopes;

  /// Клиент для токена Graph ящика Exchange Online по отметке клиента входа
  /// ([DirectOAuthClient.marker]); null — ящик вошёл не как Exchange Online.
  static DirectOAuthClient? graphClient(String marker) {
    final i = marker.indexOf('|');
    if (i <= 0 || marker.substring(0, i) != 'exchange') return null;
    return DirectOAuthClient(
      provider: 'exchange',
      clientId: marker.substring(i + 1),
      authorizeEndpoint: _orgAuth,
      tokenEndpoint: _orgToken,
      scopes: graphScopes,
    );
  }

  /// Отказ, после которого вход стоит повторить без дополнительных прав
  /// (1.8.10): организация требует согласия администратора (AADSTS90094,
  /// 90095, 65001), человек отказался от новых прав (65004), права неизвестны
  /// регистрации (650057, invalid_scope).
  static bool isConsentError(String code, String? detail) {
    final d = (detail ?? '').toUpperCase();
    const codes = {'consent_required', 'invalid_scope', 'interaction_required'};
    const aadsts = ['AADSTS65001', 'AADSTS65004', 'AADSTS90094', 'AADSTS90095', 'AADSTS650057', 'AADSTS90008'];
    return codes.contains(code) || aadsts.any(d.contains);
  }

  /// Клиент для [provider] на этой платформе; null — в сборке не задан.
  static DirectOAuthClient? clientFor(String provider) {
    switch (provider) {
      case 'google':
        final id = Platform.isAndroid
            ? _googleAndroid
            : (Platform.isIOS || Platform.isMacOS)
                ? _googleIos
                : _desktop
                    ? _googleDesktop
                    : '';
        if (id.isEmpty) return null;
        return DirectOAuthClient(
          provider: 'google',
          clientId: id,
          clientSecret: _desktop && _googleDesktopSecret.isNotEmpty ? _googleDesktopSecret : null,
          authorizeEndpoint: _googleAuth,
          tokenEndpoint: _googleToken,
          scopes: _googleScopes,
          // refresh_token выдаётся только с access_type=offline; consent —
          // чтобы он пришёл и при повторном входе.
          extraParams: const {'access_type': 'offline', 'prompt': 'consent'},
        );
      case 'microsoft':
      case 'exchange':
        if (_ms.isEmpty || !(_mobile || _desktop)) return null;
        return DirectOAuthClient(
          provider: provider,
          clientId: _ms,
          authorizeEndpoint: provider == 'exchange' ? _orgAuth : _msAuth,
          tokenEndpoint: provider == 'exchange' ? _orgToken : _msToken,
          scopes: provider == 'exchange' ? _exchangeScopes : _outlookScopes,
          consentScopes: provider == 'exchange' ? [..._exchangeScopes, ...graphConsentScopes] : null,
          extraParams: const {'prompt': 'select_account'},
        );
      case 'yandex':
        // Возврат по схеме yx<ClientID> — телефон и Mac; Windows и Linux —
        // через сервер входа.
        if (!_mobile || AppConstants.yandexClientId.isEmpty) return null;
        return DirectOAuthClient(
          provider: 'yandex',
          clientId: AppConstants.yandexClientId,
          authorizeEndpoint: _yandexAuth,
          tokenEndpoint: _yandexToken,
          scopes: _yandexScopes,
          // Выбор учётной записи, даже если в браузере уже вошли (как
          // prompt=select_account у Microsoft).
          extraParams: const {'force_confirm': 'yes'},
        );
    }
    return null;
  }

  /// Клиент по отметке, сохранённой при входе (для обновления токена).
  /// Секрет клиента Google «Desktop app» берётся из сборки.
  static DirectOAuthClient? fromMarker(String marker) {
    final i = marker.indexOf('|');
    if (i <= 0) return null;
    final provider = marker.substring(0, i);
    final id = marker.substring(i + 1);
    final isGoogle = provider == 'google';
    if (provider == 'yandex') {
      return DirectOAuthClient(
          provider: 'yandex', clientId: id, authorizeEndpoint: _yandexAuth, tokenEndpoint: _yandexToken, scopes: _yandexScopes);
    }
    final List<String> scopes = switch (provider) {
      'google' => _googleScopes,
      'exchange' => _exchangeScopes,
      _ => _outlookScopes,
    };
    return DirectOAuthClient(
      provider: provider,
      clientId: id,
      // Секрет «Desktop app» — только на Windows и Linux (2.3.0, журнал
      // владельца 10.11.2026 16:04: телефон при обновлении слал Google секрет
      // компьютерного клиента — «invalid_client: The provided client secret is
      // invalid» и «Войти снова» через час после входа; в сборке ID клиента
      // телефона совпал с GOOGLE_DESKTOP_CLIENT_ID). Вход на телефоне —
      // без секрета, и обновление тоже.
      clientSecret: isGoogle && _desktop && id == _googleDesktop && _googleDesktopSecret.isNotEmpty
          ? _googleDesktopSecret
          : null,
      authorizeEndpoint: isGoogle ? _googleAuth : (provider == 'exchange' ? _orgAuth : _msAuth),
      tokenEndpoint: isGoogle ? _googleToken : (provider == 'exchange' ? _orgToken : _msToken),
      scopes: scopes,
    );
  }

  /// Адрес возврата на телефоне. Google принимает для клиентов Android и iOS
  /// схему пакета с одним «/», Microsoft — любой адрес из регистрации,
  /// Яндекс — схему yx<ClientID> платформ «iOS» и «Android» (Mac — как iOS).
  static String mobileRedirect(String provider, {String? clientId, bool android = false}) => switch (provider) {
        'google' => '$appScheme:/oauth2redirect',
        'yandex' => '${yandexScheme(clientId ?? AppConstants.yandexClientId)}:///auth/finish'
            '?platform=${android ? 'android' : 'ios'}',
        _ => '$appScheme://oauth/microsoft',
      };

  /// Схема возврата Яндекса (её же ловит CallbackActivity в AndroidManifest).
  static String yandexScheme(String clientId) => 'yx$clientId';

  /// Браузеры для входа через Яндекс на Android (диагностика 03.12.2026,
  /// решение владельца 05.12.2026): вкладка Яндекс Браузера после «Войти
  /// как …» не возвращается в приложение сама — белая страница с кнопкой
  /// «Открыть приложение». Сначала браузеры, которые возвращают сами; Яндекс
  /// Браузер — последним. Минус: в Chrome пользователь может быть не вошёл
  /// в Яндекс — тогда вводит пароль. Ни одного из списка — браузер по
  /// умолчанию. Остальные провайдеры — браузер по умолчанию, как было.
  static const yandexBrowserOrder = [
    'com.android.chrome',
    'org.mozilla.firefox',
    'com.sec.android.app.sbrowser',
    'com.microsoft.emmx',
    'com.yandex.browser',
  ];

  /// Настройки окна входа: системный браузер (Google и Microsoft не пускают
  /// во встроенный), пять минут на вход, порядок браузеров — для Яндекса.
  @visibleForTesting
  static FlutterWebAuth2Options authOptions(String provider) => FlutterWebAuth2Options(
        useWebview: false,
        timeout: 300,
        customTabsPackageOrder: provider == 'yandex' ? yandexBrowserOrder : null,
      );

  /// Вход: браузер → провайдер → код → токены. [loginHint] — адрес ящика
  /// («Войти снова»), чтобы провайдер сразу предложил нужную учётную запись.
  static Future<OAuthResult> authenticate(DirectOAuthClient c, {String? loginHint}) async {
    try {
      return await _authenticate(c, loginHint: loginHint);
    } on OAuthProviderError catch (e) {
      // Права Graph организация без администратора не даёт (или человек от
      // них отказался) — вход заново без них: ActiveSync работает и так.
      if (c.consentScopes == null || !isConsentError(e.code, e.detail)) rethrow;
      AppLogger.warning('OAuth (${c.provider}): согласие на Microsoft Graph не получено (${e.code}) — вход без Graph');
      return _authenticate(c.withoutExtraConsent(), loginHint: loginHint);
    }
  }

  /// Вход с правами на общую почту. Без отката на вход без них: в них и
  /// смысл, а прежний вход остаётся как был.
  static Future<OAuthResult> authenticateShared(DirectOAuthClient c, {String? loginHint}) =>
      _authenticate(c.withSharedMailboxes(), loginHint: loginHint);

  static Future<OAuthResult> _authenticate(DirectOAuthClient c, {String? loginHint}) async {
    final verifier = _random(64);
    final challenge = base64Url.encode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');
    final state = _random(24);

    HttpServer? loopback;
    final String redirect;
    if (_desktop) {
      loopback = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      // Google — IP петли, Microsoft регистрирует http://localhost (любой порт).
      redirect = c.provider == 'google'
          ? 'http://127.0.0.1:${loopback.port}/'
          : 'http://localhost:${loopback.port}/';
    } else {
      redirect = mobileRedirect(c.provider, clientId: c.clientId, android: Platform.isAndroid);
    }
    final url = c.authorizeEndpoint.replace(queryParameters: {
      'response_type': 'code',
      'client_id': c.clientId,
      'redirect_uri': redirect,
      if ((c.consentScopes ?? c.scopes).isNotEmpty) 'scope': (c.consentScopes ?? c.scopes).join(' '),
      'state': state,
      'code_challenge': challenge,
      'code_challenge_method': 'S256',
      if (loginHint != null && loginHint.isNotEmpty) 'login_hint': loginHint,
      ...c.extraParams,
    });
    AppLogger.info('OAuth (${c.provider}): вход без сервера входа, возврат на '
        '${_desktop ? 'loopback' : redirect}');

    Map<String, String> q;
    try {
      if (loopback != null) {
        if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
          throw const AuthException(
              userMessage: 'Не удалось открыть браузер для OAuth', messageKey: 'oauthBrowserFailed');
        }
        final req = await loopback.first.timeout(const Duration(minutes: 5));
        q = req.uri.queryParameters;
        req.response
          ..statusCode = 200
          ..headers.contentType = ContentType.html
          ..write('<html><head><meta charset="utf-8"></head><body style="font-family:sans-serif;'
              'text-align:center;padding-top:48px"><h3>Ogneliss Mail</h3><p>✓</p></body></html>');
        await req.response.close();
      } else {
        final String result;
        try {
          result = await FlutterWebAuth2.authenticate(
          url: url.toString(),
          callbackUrlScheme: c.provider == 'yandex' ? yandexScheme(c.clientId) : appScheme,
          options: authOptions(c.provider),
          );
        } catch (e) {
          // Окно входа закрыто — отмена, не ошибка.
          if (!OAuthProviderError.isUserCancel(e)) rethrow;
          AppLogger.info('OAuth (${c.provider}): вход отменён пользователем');
          throw const OAuthProviderError('access_denied');
        }
        q = Uri.parse(result).queryParameters;
      }
    } finally {
      await loopback?.close(force: true);
    }

    final err = q['error'];
    if (err != null && err.isNotEmpty) {
      AppLogger.warning('OAuth (${c.provider}): провайдер вернул $err');
      throw OAuthProviderError.of(err, q['error_description'], provider: c.provider);
    }
    // Ответ без нашего state — не наш вход (CSRF).
    if (q['state'] != state) {
      throw const AuthException(
          userMessage: 'OAuth: несовпадение state (защита от CSRF)', messageKey: 'oauthStateMismatch');
    }
    final code = q['code'];
    if (code == null || code.isEmpty) {
      throw const AuthException(userMessage: 'OAuth: код авторизации не получен', messageKey: 'oauthNoCode');
    }

    final resp = await http.post(c.tokenEndpoint, headers: const {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json',
    }, body: {
      'grant_type': 'authorization_code',
      'code': code,
      'client_id': c.clientId,
      if (c.clientSecret != null) 'client_secret': c.clientSecret!,
      // Яндекс — как LoginSDK: код, code_verifier и клиент.
      if (c.provider != 'yandex') 'redirect_uri': redirect,
      'code_verifier': verifier,
      // Microsoft: права токена — одного ресурса (без Graph, если согласие
      // на него просилось вместе со входом).
      if (_microsoft(c)) 'scope': c.scopes.join(' '),
    }).timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      final why = describeRefreshFailure(c, resp.statusCode, resp.body);
      AppLogger.error('OAuth (${c.provider}): обмен кода — HTTP ${resp.statusCode} ${why.text}');
      throw OAuthProviderError('token_exchange', why.text);
    }
    final m = jsonDecode(resp.body) as Map<String, dynamic>;
    final at = m['access_token'] as String?;
    if (at == null || at.isEmpty) {
      throw const AuthException(userMessage: 'OAuth: токен не получен', messageKey: 'oauthNoToken');
    }
    final claims = c.provider == 'yandex' ? await _yandexUser(at) : idTokenClaims(m['id_token'] as String?);
    final email = (claims['email'] ?? claims['preferred_username'] ?? claims['upn']) as String?;
    AppLogger.info('OAuth (${c.provider}): токен получен${c.provider == 'google' ? grantedNote(c.scopes, m['scope']) : ''}');
    return OAuthResult(
      accessToken: at,
      refreshToken: m['refresh_token'] as String?,
      expiry: DateTime.now().add(Duration(seconds: (m['expires_in'] as num?)?.toInt() ?? 3600)),
      email: (email != null && email.contains('@')) ? email : null,
      displayName: claims['name'] as String?,
      directClient: c.marker,
      graphConsent: c.consentScopes != null,
    );
  }

  /// Какие из запрошенных [requested] разрешений провайдер не выдал (поле
  /// scope ответа): « — выданы все разрешения» или « — не выданы: …». Google
  /// при входе даёт снять галочки, а разрешения, ещё не одобренные проверкой,
  /// может не выдать вовсе (17.11.2026: фото собеседников) — без этой строки
  /// по журналу не понять почему.
  @visibleForTesting
  static String grantedNote(List<String> requested, Object? granted) {
    if (granted is! String || granted.trim().isEmpty) return '';
    final got = granted.split(RegExp(r'[\s,]+')).toSet();
    String short(String s) => s.replaceFirst('https://www.googleapis.com/auth/', '');
    bool has(String s) =>
        got.contains(s) ||
        (s == 'email' && got.contains('https://www.googleapis.com/auth/userinfo.email')) ||
        (s == 'profile' && got.contains('https://www.googleapis.com/auth/userinfo.profile'));
    final missing = [for (final s in requested) if (!has(s) && s != 'offline_access') short(s)];
    return missing.isEmpty ? ' — выданы все разрешения' : ' — не выданы: ${missing.join(', ')}';
  }

  /// Обновить токен прямо у провайдера. Microsoft может прислать новый
  /// refresh-токен — его нужно сохранить вместо прежнего.
  static Future<({String accessToken, String? refreshToken, DateTime expiry, String? scope})> refresh(
      DirectOAuthClient c, String refreshToken) async {
    final resp = await http.post(c.tokenEndpoint, headers: const {
      'Content-Type': 'application/x-www-form-urlencoded',
      'Accept': 'application/json',
    }, body: {
      'grant_type': 'refresh_token',
      'refresh_token': refreshToken,
      'client_id': c.clientId,
      if (c.clientSecret != null) 'client_secret': c.clientSecret!,
      if (_microsoft(c)) 'scope': c.scopes.join(' '),
    }).timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) {
      final f = describeRefreshFailure(c, resp.statusCode, resp.body,
          currentClientId: clientFor(c.provider)?.clientId);
      throw OAuthRefreshFailure(f.text, needsSignIn: f.needsSignIn, temporary: resp.statusCode >= 500);
    }
    final m = jsonDecode(resp.body) as Map<String, dynamic>;
    final at = m['access_token'] as String?;
    if (at == null || at.isEmpty) throw OAuthRefreshFailure('${c.provider}: нет access_token', temporary: true);
    return (
      accessToken: at,
      refreshToken: m['refresh_token'] as String?,
      expiry: DateTime.now().add(Duration(seconds: (m['expires_in'] as num?)?.toInt() ?? 3600)),
      scope: m['scope'] as String?,
    );
  }

  /// Причина отказа обновления токена у самого провайдера (1.6.9). Раньше
  /// текст был общим с сервером входа — «провайдер не принял клиент прокси,
  /// проверьте CLIENT_ID/CLIENT_SECRET на сервере», хотя сервера входа здесь
  /// нет. Поля error и error_description токенов не содержат.
  ///
  /// invalid_client / unauthorized_client: провайдер не знает клиента, которым
  /// выполнен вход (клиент удалён или пересоздан, у сборки другой клиент) —
  /// этим входом обновить токен уже нельзя, нужен повторный вход.
  static ({String text, bool needsSignIn}) describeRefreshFailure(
      DirectOAuthClient c, int status, String body, {String? currentClientId}) {
    var err = '';
    var desc = '';
    try {
      final m = jsonDecode(body);
      if (m is Map) {
        if (m['error'] is String) err = m['error'] as String;
        if (m['error_description'] is String) desc = (m['error_description'] as String).split('\n').first.trim();
      }
    } catch (_) {}
    if (desc.length > 160) desc = '${desc.substring(0, 160)}…';
    final who = switch (c.provider) { 'google' => 'Google', 'yandex' => 'Яндекс', _ => 'Microsoft' };
    final detail = [if (err.isNotEmpty) err, if (desc.isNotEmpty) desc].join(': ');
    final e = err.toLowerCase();
    if (e == 'invalid_client' || e == 'unauthorized_client') {
      final changed = currentClientId != null && currentClientId != c.clientId;
      return (
        text: '$who не принял клиент приложения, которым выполнен вход ($detail)'
            '${changed ? ' — в этой сборке другой клиент' : ''}; нужен повторный вход',
        needsSignIn: true,
      );
    }
    if (e == 'invalid_grant' || e == 'interaction_required') {
      return (text: '$who: вход отозван или истёк ($detail) — нужен повторный вход', needsSignIn: true);
    }
    return (
      text: '$who: HTTP $status${detail.isEmpty ? '' : ' ($detail)'}',
      needsSignIn: false,
    );
  }

  /// Поля id_token (JWT) без проверки подписи: токен пришёл напрямую от
  /// провайдера по TLS в ответ на наш запрос (OpenID Connect 3.1.3.7, п. 6),
  /// и из него берутся только адрес и имя для показа.
  static Map<String, dynamic> idTokenClaims(String? idToken) {
    if (idToken == null) return const {};
    final parts = idToken.split('.');
    if (parts.length < 2) return const {};
    try {
      final json = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final v = jsonDecode(json);
      return v is Map<String, dynamic> ? v : const {};
    } catch (_) {
      return const {};
    }
  }

  static bool _microsoft(DirectOAuthClient c) => c.provider == 'microsoft' || c.provider == 'exchange';

  /// Адрес и имя Яндекса (id_token Яндекс не выдаёт): login.yandex.ru/info
  /// с правами login:email и login:info. Не ответил — без них (адрес возьмётся
  /// из формы входа).
  static Future<Map<String, dynamic>> _yandexUser(String accessToken) async {
    try {
      final r = await http
          .get(_yandexInfo, headers: {'Authorization': 'OAuth $accessToken'}).timeout(const Duration(seconds: 15));
      if (r.statusCode != 200) return const {};
      return yandexClaims(jsonDecode(r.body));
    } catch (e) {
      AppLogger.warning('OAuth (yandex): login.yandex.ru/info — $e');
      return const {};
    }
  }

  /// Ответ login.yandex.ru/info → поля как у id_token (email, name).
  static Map<String, dynamic> yandexClaims(Object? info) {
    if (info is! Map) return const {};
    final login = info['login'];
    final email = info['default_email'] ??
        ((info['emails'] is List && (info['emails'] as List).isNotEmpty) ? (info['emails'] as List).first : null) ??
        (login is String && login.isNotEmpty ? '$login@yandex.ru' : null);
    final name = [info['real_name'], info['display_name']].whereType<String>().where((s) => s.trim().isNotEmpty).firstOrNull;
    return {'email': ?email, 'name': ?name};
  }

  static String _random(int n) {
    final r = Random.secure();
    return base64Url.encode(List<int>.generate(n, (_) => r.nextInt(256))).replaceAll('=', '');
  }
}

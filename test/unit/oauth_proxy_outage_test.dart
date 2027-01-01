// Сервер входа недоступен — это не отказ во входе (01.01.2027).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/core/errors/app_exceptions.dart';
import 'package:ogneliss/services/mail/oauth/oauth_proxy_client.dart';
import 'package:ogneliss/services/mail/oauth/proxy_pkce.dart';

Future<String?> _exchange(Future<http.Response> Function() answer) => http.runWithClient(() async {
      try {
        await ProxyPkce.generate().resolve('https://login.example', {'oc': 'x'});
        return null;
      } on AuthException catch (e) {
        return e.messageKey;
      }
    }, () => MockClient((_) => answer()));

void main() {
  test('обмен кода: сервер перезапускается или нет связи — «сейчас недоступен»', () async {
    expect(await _exchange(() async => http.Response('<html>502</html>', 502)), 'oauthServerDown');
    expect(await _exchange(() async => http.Response('', 503)), 'oauthServerDown');
    expect(await _exchange(() async => throw const SocketException('x')), 'oauthServerDown');
  });

  test('обмен кода: код не принят — отказ, а не сбой', () async {
    expect(await _exchange(() async => http.Response('{"error":"invalid or expired code"}', 400)),
        'oauthProxyExchangeFailed');
  });

  test('обновление токена: 503 сервера входа — временный сбой, вход остаётся', () {
    final f = OAuthProxyClient.describeFailure(503, '{"error":"provider_unavailable: timeout"}');
    expect(f.kind, ProxyFailureKind.temporary);
    expect(f.needsSignIn, isFalse);
    expect(OAuthProxyClient.describeFailure(400, '{"error":"token_endpoint_400: invalid_grant"}').needsSignIn, isTrue);
  });
}

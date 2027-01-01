// U04 (ТЗ): просроченный токен и несколько запросов сразу — одно обновление,
// один отказ и один общий ответ; ответ на прежний вход никому не записывается.
// Плюс то же у токена Graph.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ogneliss/core/errors/app_exceptions.dart' show OAuthRefreshFailure;
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/mail/oauth/graph_tokens.dart';
import 'package:ogneliss/services/mail/oauth/oauth_proxy_client.dart';
import 'package:ogneliss/services/mail/oauth/oauth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _google(String id) => AccountModel(
    id: id, type: AccountType.google, email: '$id@gmail.com', displayName: '', username: id, createdAt: DateTime(2027));

AccountModel _exo(String id) => AccountModel(
    id: id,
    type: AccountType.activesync,
    email: '$id@contoso.example',
    displayName: '',
    username: id,
    exchangeServer: 'outlook.office365.com',
    exchangeAuthMethod: ExchangeAuthMethod.bearer,
    createdAt: DateTime(2027));

/// Служба входа: отвечает, когда велят.
class _Issuer {
  _Issuer({this.status = 200});
  int status;
  final asked = <String>[];
  final gate = Completer<void>();

  late final client = MockClient((r) async {
    asked.add(Uri.splitQueryString(r.body)['refresh_token'] ?? '');
    await gate.future;
    if (status != 200) return http.Response('{"error":"invalid_grant"}', status);
    return http.Response(
        jsonEncode({'access_token': 'new-${asked.length}', 'refresh_token': 'next', 'expires_in': 3600}), 200);
  });

  Future<T> run<T>(Future<T> Function() body) => http.runWithClient(body, () => client);
}

class _SlowProxy extends OAuthProxyClient {
  _SlowProxy(super.storage);
  final gate = Completer<void>();
  int calls = 0;

  @override
  bool get isEnabled => true;

  @override
  Future<({String accessToken, DateTime expiresAt, String rt})> refreshWithBlob(String rt, String provider,
      {String? resource}) async {
    calls++;
    await gate.future;
    return (accessToken: 'graph', expiresAt: DateTime.now().add(const Duration(hours: 1)), rt: 'blob2');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SecureStorageService storage;

  Future<OAuthService> init(String id, {bool expired = true}) async {
    FlutterSecureStorage.setMockInitialValues({'oc_$id': 'google|111.apps.googleusercontent.com'});
    storage = SecureStorageService();
    await storage.saveOAuthTokens(
        accountId: id,
        accessToken: 'old',
        refreshToken: 'first',
        expiry: DateTime.now().add(expired ? const Duration(hours: -1) : const Duration(hours: 1)));
    return OAuthService(storage);
  }

  /// Дать запросам дойти до службы входа.
  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 30));

  test('четыре запроса сразу — одно обновление, у всех новый токен', () async {
    final s = await init('g1');
    final issuer = _Issuer();
    final got = await issuer.run(() async {
      final all = [for (var i = 0; i < 4; i++) s.validAccessToken(_google('g1'))];
      await settle();
      issuer.gate.complete();
      return Future.wait(all);
    });
    expect(got, everyElement('new-1'));
    expect(issuer.asked, ['first']);
    expect(await storage.getRefreshToken('g1'), 'next');
  });

  test('invalid_grant — один запрос, всем отказ «войдите снова», дальше пауза', () async {
    final s = await init('g2');
    final issuer = _Issuer(status: 400)..gate.complete();
    await issuer.run(() async {
      final all = [
        for (var i = 0; i < 4; i++)
          expectLater(s.validAccessToken(_google('g2')),
              throwsA(isA<OAuthRefreshFailure>().having((e) => e.needsSignIn, 'needsSignIn', isTrue)))
      ];
      await Future.wait(all);
      await expectLater(s.validAccessToken(_google('g2')), throwsA(isA<OAuthRefreshFailure>()));
    });
    expect(issuer.asked, ['first']);
  });

  test('отказ одному ящику не мешает другому', () async {
    await init('g3');
    await storage.saveOAuthTokens(
        accountId: 'g4', accessToken: 'mine', refreshToken: 'r4', expiry: DateTime.now().add(const Duration(hours: 1)));
    final s = OAuthService(storage);
    final issuer = _Issuer(status: 400)..gate.complete();
    await issuer.run(() async {
      await expectLater(s.validAccessToken(_google('g3')), throwsA(isA<OAuthRefreshFailure>()));
      expect(await s.validAccessToken(_google('g4')), 'mine');
    });
  });

  test('сервер отверг токен, пока соседний запрос проверял срок, — обновление всё равно идёт', () async {
    final s = await init('g5', expired: false);
    final issuer = _Issuer()..gate.complete();
    await issuer.run(() async {
      final plain = s.validAccessToken(_google('g5'));
      final forced = s.validAccessToken(_google('g5'), force: true);
      await plain;
      expect(await forced, 'new-1');
    });
    expect(issuer.asked, ['first']);
  });

  for (final status in [200, 400]) {
    test('за время обновления вошли заново (ответ $status) — новый вход цел', () async {
      final s = await init('r$status');
      final issuer = _Issuer(status: status);
      await issuer.run(() async {
        final f = s.validAccessToken(_google('r$status'));
        await settle();
        await storage.saveOAuthTokens(
            accountId: 'r$status',
            accessToken: 'signed-in',
            refreshToken: 'second',
            expiry: DateTime.now().add(const Duration(hours: 1)));
        issuer.gate.complete();
        expect(await f, 'signed-in');
        // И паузы нет.
        expect(await s.validAccessToken(_google('r$status')), 'signed-in');
      });
      expect(await storage.getRefreshToken('r$status'), 'second');
    });
  }

  test('ящик удалён во время обновления — его токены не возвращаются', () async {
    final s = await init('g6');
    final issuer = _Issuer();
    await issuer.run(() async {
      final f = s.validAccessToken(_google('g6'));
      await settle();
      FlutterSecureStorage.setMockInitialValues({});
      issuer.gate.complete();
      expect(await f, isNull);
    });
    expect(await storage.getAccessToken('g6'), isNull);
    expect(await storage.getRefreshToken('g6'), isNull);
  });

  test('Graph: один запрос на всех; ящик удалён — токен не записан', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    FlutterSecureStorage.setMockInitialValues({'rt_e1': 'blob1'});
    storage = SecureStorageService();
    final proxy = _SlowProxy(storage);
    final tokens = GraphTokens(storage, prefs, proxy: proxy);
    final all = [for (var i = 0; i < 4; i++) tokens.token(_exo('e1'))];
    await settle();
    proxy.gate.complete();
    expect(await Future.wait(all), everyElement('graph'));
    expect(proxy.calls, 1);

    FlutterSecureStorage.setMockInitialValues({'rt_e2': 'blob1'});
    final slow = _SlowProxy(storage);
    final f = GraphTokens(storage, prefs, proxy: slow).token(_exo('e2'));
    await settle();
    FlutterSecureStorage.setMockInitialValues({});
    slow.gate.complete();
    expect(await f, isNull);
    expect(await storage.read('gat_e2'), isNull);
  });
}

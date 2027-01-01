// U21 (A3, 01.01.2027): EWS принимает только NTLM или только Bearer. Пароль по
// Basic такому серверу не отправляется, способ входа отличается от «EWS нет»,
// и ActiveSync не выбирается из-за него сам.
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mail_engine/mail_engine.dart';

void main() {
  AccountConfig cfg(String host) => AccountConfig(email: 'user@example.com', password: 'secret', exchangeServer: host);

  (http.Client, List<(String, String?)>) server(http.Response Function(http.Request r) answer) {
    final seen = <(String, String?)>[];
    return (
      MockClient((r) async {
        seen.add((r.url.path, r.headers['Authorization']));
        return answer(r);
      }),
      seen
    );
  }

  for (final (name, header, offered) in [
    ('NTLM', 'Negotiate, NTLM', ['negotiate', 'ntlm']),
    ('Bearer', 'Bearer client_id="0", trusted_issuers="x@y", token_types="app_asserted_user_v1"', ['bearer']),
  ]) {
    test('только $name: пароль не отправлен, ActiveSync не спрашивается', () async {
      final (client, seen) =
          server((_) => http.Response('', 401, headers: {'www-authenticate': header}));
      final (engine, res) = await EngineFactory.connect(cfg('only-${name.toLowerCase()}.example.com'),
          logger: DebugLog(), httpClient: client, stopOnAuthMethod: true);
      expect(engine, isNull);
      expect(res.success, isFalse);
      expect(res.authOffered, offered);
      expect(seen, [('/EWS/Exchange.asmx', null)]);
    });
  }

  test('Basic предложен — вход с паролем; второй раз сервер не спрашивается', () async {
    final (client, seen) = server((r) => r.headers['Authorization'] == null
        ? http.Response('', 401, headers: {'www-authenticate': 'NTLM, Basic realm="mail.example.com"'})
        : http.Response('<r>NoError</r>', 200));
    for (var i = 0; i < 2; i++) {
      final res = await EwsEngine(httpClient: client).connect(cfg('basic.example.com'));
      expect(res.success, isTrue);
    }
    expect([for (final (_, a) in seen) a != null], [false, true, true]);
  });

  test('EWS нет (404) и отказ шлюза (403) — способ входа ни при чём, повтора с паролем нет', () async {
    for (final code in [404, 403]) {
      final (client, seen) = server((_) => http.Response('', code));
      final res = await EwsEngine(httpClient: client).connect(cfg('none$code.example.com'));
      expect(res.success, isFalse);
      expect(res.authOffered, isEmpty);
      expect(seen, [('/EWS/Exchange.asmx', null)]);
    }
  });
}

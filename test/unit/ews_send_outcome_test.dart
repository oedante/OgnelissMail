// A4 (01.01.2027): запрос EWS, который отправляет письмо, ушёл, а ответа нет.
// Раньше это была обычная ошибка сети, и очередь отправляла письмо ещё раз.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart';
import 'package:ogneliss/services/mail/ews/ntlm_client.dart';

void main() {
  /// Сервер пускает без входа; на запрос с телом обрывает соединение.
  Future<Object?> post({required bool sending, bool refuse = false}) async {
    final srv = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    srv.listen((r) async {
      final body = await r.fold<int>(0, (n, d) => n + d.length);
      if (body == 0) {
        r.response.statusCode = 200;
        await r.response.close();
        return;
      }
      (await r.response.detachSocket(writeHeaders: false)).destroy();
    });
    final url = Uri.parse('http://127.0.0.1:${srv.port}/EWS/Exchange.asmx');
    if (refuse) await srv.close(force: true);
    final c = NtlmClient(username: 'u', password: 'p', domain: 'd');
    try {
      await c.post(url, headers: const {}, body: '<x/>', timeoutSeconds: 5, sending: sending);
      return null;
    } catch (e) {
      return e;
    } finally {
      c.close();
      if (!refuse) await srv.close(force: true);
    }
  }

  test('письмо ушло, ответа нет — исход неизвестен', () async {
    expect(await post(sending: true), isA<SendOutcomeUnknown>());
  });

  test('сервер не ответил на подключение — письмо не уходило', () async {
    expect(await post(sending: true, refuse: true), isA<SocketException>());
  });

  test('обычный запрос — прежняя ошибка сети', () async {
    expect(await post(sending: false), isA<HttpException>());
  });
}

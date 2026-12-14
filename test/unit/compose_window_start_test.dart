// Окно письма (отдельный движок Flutter) готовит сеть так же, как
// главное: User-Agent устройства и режим совместимости со шлюзом. Без
// этого окно ходило на Exchange с «Ogneliss/1.0.0» и TLS Dart, и шлюз
// перед сервером отвечал 403 (журнал окна, 2.7.20).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('окно письма прогревает User-Agent и режим совместимости до запросов', () {
    final src = File('lib/main.dart').readAsStringSync();
    final start = src.indexOf('Future<void> _runComposeWindow(');
    expect(start, greaterThan(0));
    final body = src.substring(start, src.indexOf('runApp(', start));
    final warm = body.indexOf('DeviceUserAgent.warmUp()');
    expect(warm, greaterThan(0), reason: 'без warmUp окно представляется «Ogneliss/1.0.0»');
    // После копии настроек главного окна (режим совместимости — в них) и
    // до базы и контейнера (первые запросы к серверу).
    expect(warm, greaterThan(body.indexOf('SharedPreferences.setMockInitialValues')));
    expect(warm, lessThan(body.indexOf('ProviderContainer(')));
  });

  test('окно письма пишет медленные кадры в свой журнал', () {
    final src = File('lib/main.dart').readAsStringSync();
    final start = src.indexOf('Future<void> _runComposeWindow(');
    final body = src.substring(start, src.indexOf('} catch (e, st) {', start));
    expect(body, contains('JankMonitor.start()'));
  });
}

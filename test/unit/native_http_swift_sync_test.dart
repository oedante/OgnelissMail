// Режим совместимости со шлюзом на Mac (2.7.20): код NSURLSession — копия
// iPhone (packages/ogneliss_native_http/ios → macos). Тест сторожит, чтобы
// копии не разошлись: исправление в одной части без другой даст на Mac или
// на iPhone старое поведение (сертификаты, NTLM, перенаправления, метрики).
// Отличаются только вступительный комментарий, импорт FlutterMacOS и
// registrar.messenger (на macOS — свойство, на iOS — метод).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const root = 'packages/ogneliss_native_http';

  String read(String platform, String file) => File('$root/$platform/Classes/$file').readAsStringSync();

  /// Код без вступительного комментария — с первой строки import.
  String body(String src) => src.substring(src.indexOf(RegExp(r'^import ', multiLine: true)));

  test('NativeHttpPlugin.swift: Mac — тот же код, что у iPhone', () {
    final ios = body(read('ios', 'NativeHttpPlugin.swift'));
    final mac = body(read('macos', 'NativeHttpPlugin.swift'));
    expect(mac, contains('import FlutterMacOS\n'));
    expect(mac, contains('binaryMessenger: registrar.messenger)'));
    final normalized = mac
        .replaceFirst('import FlutterMacOS\n', 'import Flutter\n')
        .replaceFirst('binaryMessenger: registrar.messenger)', 'binaryMessenger: registrar.messenger())');
    expect(normalized, ios);
  });

  test('NativeHttpPlugin.swift на Mac: запросы, прокси, сертификаты, NTLM', () {
    final mac = read('macos', 'NativeHttpPlugin.swift');
    expect(mac, contains('call.method == "proxyFor"'));
    expect(mac, contains('call.method == "send"'));
    expect(mac, contains('NSURLAuthenticationMethodServerTrust'));
    expect(mac, contains('code: "CERT"'));
    expect(mac, contains('NSURLAuthenticationMethodNTLM'));
    expect(mac, contains('willPerformHTTPRedirection'));
  });

  test('SystemProxyResolver.swift: одинаковый на iPhone и Mac', () {
    expect(read('macos', 'SystemProxyResolver.swift'), read('ios', 'SystemProxyResolver.swift'));
  });

  test('podspec Mac: FlutterMacOS и минимум macOS 12 (SecTrustCopyCertificateChain)', () {
    final spec = File('$root/macos/ogneliss_native_http.podspec').readAsStringSync();
    expect(spec, contains("s.dependency 'FlutterMacOS'"));
    expect(spec, contains("s.platform         = :osx, '12.0'"));
  });

  test('режим совместимости на Mac — через сетевой стек системы', () {
    final src = File('lib/core/network/corporate_http_client_io.dart').readAsStringSync();
    expect(src, contains('Platform.isAndroid || Platform.isIOS || Platform.isMacOS'));
  });
}

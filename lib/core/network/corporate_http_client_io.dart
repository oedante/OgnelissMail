// lib/core/network/corporate_http_client_io.dart
// Реализация для мобильных/десктопа (dart:io).
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';

import '../device/device_user_agent.dart';
import 'certificate_pinning_bridge.dart';
import 'native_android_http_client.dart';
import 'strict_pinning.dart';

/// HTTP-клиент движка почты. Решение о сертификате, который не прошёл
/// системную проверку, принимает CertificatePinningService — как у всех
/// остальных клиентов приложения. Раньше здесь всегда был отказ: движок
/// (основной путь EAS) не видел ни доверенных пользователем сертификатов,
/// ни доверенных корпоративных доменов, и вход на сервер с сертификатом
/// внутреннего центра (или без промежуточного) был невозможен.
http.Client createCorporateHttpClient({bool? compat}) {
  final hc = HttpClient();
  bool decide(X509Certificate cert, String host, int port) {
    final svc = CertificatePinningBridge.instance;
    if (svc == null) return false; // до инициализации — строгая проверка
    return svc.evaluate(cert, host, port);
  }

  hc.badCertificateCallback = decide;
  // Закрепление администратора — и при успешной системной проверке (фоновый
  // изолят может работать без AppHttpOverrides).
  installStrictPinning(hc, onBadCertificate: decide);
  final io = IOClient(hc);
  // Режим «Совместимость со шлюзом» на Android: запросы через сетевой стек
  // системы (TLS как у почтовых приложений Android). Принятые вручную
  // сертификаты и доверенные ЦС передаются в Kotlin с каждым запросом
  // (NativeAndroidHttpClient: trustedSha256, extraCas).
  // 1.6.12: на iPhone то же через NSURLSession (плагин ogneliss_native_http,
  // ios/Classes/NativeHttpPlugin.swift): с User-Agent Почты iPhone и TLS
  // Dart VM шлюз отвечал 403 «If you are not a bot».
  // 2.7.20: на Mac — тот же код NSURLSession (macos/Classes): с User-Agent
  // Почты iPad и TLS Dart шлюз отвечал 403 и там (HANDOFF 4.28). Windows —
  // пока TLS Dart (план — WinHTTP).
  final nativeAll =
      (Platform.isAndroid || Platform.isIOS || Platform.isMacOS) && (compat ?? DeviceUserAgent.compatMode);
  if (nativeAll) return NativeAndroidHttpClient(io);
  // Сертификат устройства (Android KeyChain, 2.6.5): запросы к его
  // серверам — через Android и вне режима совместимости. Проверяется на
  // каждый запрос: сертификат могли добавить, пока ящик работает.
  if (Platform.isAndroid) return NativeAndroidHttpClient(io, nativeAll: false);
  return io;
}

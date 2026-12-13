// Цепочка сертификатов сервера на Mac (2.7.20). SecTrustCopyCertificateChain
// есть с macOS 12, а сборка на GitHub собирает плагины для macOS 10.15
// (.github/workflows/ci.yml, Podfile) — для старых систем прежний способ.
// На iPhone (минимум iOS 15) NativeHttpPlugin.swift вызывает
// SecTrustCopyCertificateChain сам; в остальном код Mac и iPhone одинаков
// (test/unit/native_http_swift_sync_test.dart).

import Foundation
import Security

func trustChain(_ trust: SecTrust) -> [SecCertificate]? {
  if #available(macOS 12.0, *) {
    return SecTrustCopyCertificateChain(trust) as? [SecCertificate]
  }
  return (0..<SecTrustGetCertificateCount(trust)).compactMap { SecTrustGetCertificateAtIndex(trust, $0) }
}

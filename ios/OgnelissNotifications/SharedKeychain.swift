import Foundation
import Security

// Пароли и токены ящиков — в связке ключей приложения. Их пишет
// flutter_secure_storage (lib/core/security/secure_storage_service.dart):
// kSecClassGenericPassword, служба «flutter_secure_storage_service», имя
// записи — ключ: pwd_<id> (пароль), at_<id> / rt_<id> (токены OAuth),
// exp_<id> (срок токена, DateTime.toIso8601String() Dart — местное время без
// пояса). Группа записей приложения — его App ID
// ($(AppIdentifierPrefix)com.ogneliss.mail); расширение видит её, потому что
// она указана в keychain-access-groups его прав (OgnelissNotifications.entitlements).
enum SharedKeychain {
  static let service = "flutter_secure_storage_service"

  static func read(_ key: String) -> String? {
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: key,
      kSecReturnData: true,
      kSecMatchLimit: kSecMatchLimitOne,
    ]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
          let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  /// Обновить запись (там, где она лежит), нет её — добавить в группу
  /// приложения (первая в keychain-access-groups расширения).
  @discardableResult
  static func write(_ key: String, _ value: String) -> Bool {
    let data = Data(value.utf8)
    let query: [CFString: Any] = [
      kSecClass: kSecClassGenericPassword,
      kSecAttrService: service,
      kSecAttrAccount: key,
    ]
    let status = SecItemUpdate(query as CFDictionary, [kSecValueData: data] as CFDictionary)
    if status == errSecSuccess { return true }
    guard status == errSecItemNotFound else { return false }
    var add = query
    add[kSecValueData] = data
    add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
  }
}

/// Дата в формате DateTime.toIso8601String() Dart: «2026-12-07T10:15:00.000»
/// (местное время) или с «Z» (UTC).
enum DartDate {
  static func parse(_ raw: String?) -> Date? {
    guard var text = raw?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
    var utc = false
    if text.hasSuffix("Z") {
      utc = true
      text.removeLast()
    }
    if let dot = text.firstIndex(of: ".") { text = String(text[..<dot]) }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    f.timeZone = utc ? TimeZone(identifier: "UTC") : TimeZone.current
    return f.date(from: text)
  }

  static func format(_ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS"
    f.timeZone = TimeZone.current
    return f.string(from: date)
  }
}

/// Токен OAuth ящика: действующий — из связки ключей, истекает — обновить у
/// самой службы тем же клиентом, что при входе (как DirectOAuth.refresh в
/// приложении), и записать обратно в том же виде.
enum Tokens {
  static func access(for box: ExtConfig.Mailbox, deadline: Date) async -> String? {
    let token = SharedKeychain.read("at_\(box.id)")
    let expiry = DartDate.parse(SharedKeychain.read("exp_\(box.id)"))
    let hasToken = !(token ?? "").isEmpty
    let stillValid = hasToken && (expiry.map { $0 > Date() } ?? true)
    let longEnough = expiry.map { $0.timeIntervalSinceNow > 120 } ?? true
    if stillValid && longEnough { return token }
    guard let client = box.refresh,
          let refresh = SharedKeychain.read("rt_\(box.id)"), !refresh.isEmpty,
          let fresh = await refreshed(client, refresh: refresh, account: box.id, deadline: deadline)
    else {
      // Обновить нечем или служба не ответила — токен, пока он не истёк.
      return stillValid ? token : nil
    }
    return fresh
  }

  private static func refreshed(
    _ client: ExtConfig.OAuthClient, refresh: String, account: String, deadline: Date
  ) async -> String? {
    let left = deadline.timeIntervalSinceNow
    guard left > 3 else { return nil }
    var form: [(String, String)] = [
      ("grant_type", "refresh_token"),
      ("refresh_token", refresh),
      ("client_id", client.client),
    ]
    if let secret = client.secret { form.append(("client_secret", secret)) }
    if let scope = client.scope { form.append(("scope", scope)) }
    var request = URLRequest(url: client.url, timeoutInterval: min(left - 1, 10))
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.httpBody = Data(form.map { "\(encode($0.0))=\(encode($0.1))" }.joined(separator: "&").utf8)
    do {
      let (data, response) = try await URLSession.shared.data(for: request)
      guard (response as? HTTPURLResponse)?.statusCode == 200,
            let m = try JSONSerialization.jsonObject(with: data) as? [String: Any],
            let token = m["access_token"] as? String, !token.isEmpty
      else {
        extLog.info("токен не обновлён: ответ \((response as? HTTPURLResponse)?.statusCode ?? 0, privacy: .public)")
        return nil
      }
      let seconds = (m["expires_in"] as? NSNumber)?.doubleValue ?? 3600
      SharedKeychain.write("at_\(account)", token)
      if let next = m["refresh_token"] as? String, !next.isEmpty {
        SharedKeychain.write("rt_\(account)", next)
      }
      SharedKeychain.write("exp_\(account)", DartDate.format(Date().addingTimeInterval(seconds)))
      return token
    } catch {
      extLog.info("токен не обновлён: \(error.localizedDescription, privacy: .public)")
      return nil
    }
  }

  private static func encode(_ s: String) -> String {
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~")
    return s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s
  }
}

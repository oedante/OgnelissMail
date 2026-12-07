import Foundation

/// Адрес из заголовка: имя (раскодированное) и адрес в нижнем регистре.
struct MailAddress {
  let name: String
  let email: String
}

/// Заголовки письма из BODY[HEADER.FIELDS (…)]: разворот строк (RFC 5322),
/// закодированные слова =?…?= (RFC 2047), адреса.
struct MailHeaders {
  private var fields: [String: String] = [:]

  init(_ data: Data) {
    let text = String(data: data, encoding: .utf8)
      ?? String(data: data, encoding: .windowsCP1251)
      ?? String(decoding: data, as: UTF8.self)
    let unfolded = text
      .replacingOccurrences(of: "\r\n", with: "\n")
      .replacingOccurrences(of: "\n ", with: " ")
      .replacingOccurrences(of: "\n\t", with: " ")
    for line in unfolded.split(separator: "\n") {
      guard let colon = line.firstIndex(of: ":") else { continue }
      let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
      let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
      if fields[name] == nil { fields[name] = value }
    }
  }

  subscript(_ name: String) -> String? { fields[name] }

  var subject: String {
    Rfc2047.decode(fields["subject"] ?? "")
      .components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty }.joined(separator: " ")
  }

  var messageId: String {
    (fields["message-id"] ?? "").trimmingCharacters(in: .whitespaces).lowercased()
  }

  var from: MailAddress? { MailHeaders.addresses(fields["from"]).first }
  var to: [MailAddress] { MailHeaders.addresses(fields["to"]) }
  var cc: [MailAddress] { MailHeaders.addresses(fields["cc"]) }

  var listUnsubscribe: Bool { !(fields["list-unsubscribe"] ?? "").isEmpty }

  /// Есть вложения — приблизительно, как без структуры письма: multipart/mixed.
  var multipartMixed: Bool { (fields["content-type"] ?? "").lowercased().contains("multipart/mixed") }

  /// «Иван Петров <ivan@firm.ru>, "Петров, Иван" <i@x.ru>, a@b.ru».
  static func addresses(_ raw: String?) -> [MailAddress] {
    guard let raw = raw, !raw.isEmpty else { return [] }
    var parts: [String] = []
    var current = ""
    var quoted = false
    var angle = false
    for ch in raw {
      if ch == "\"" { quoted.toggle() }
      if ch == "<" && !quoted { angle = true }
      if ch == ">" && !quoted { angle = false }
      if ch == "," && !quoted && !angle {
        parts.append(current)
        current = ""
      } else {
        current.append(ch)
      }
    }
    parts.append(current)
    return parts.compactMap { part in
      let p = part.trimmingCharacters(in: .whitespaces)
      guard !p.isEmpty else { return nil }
      if let open = p.lastIndex(of: "<"), let close = p.lastIndex(of: ">"), open < close {
        let email = p[p.index(after: open)..<close].trimmingCharacters(in: .whitespaces).lowercased()
        var name = String(p[..<open]).trimmingCharacters(in: .whitespaces)
        if name.hasPrefix("\"") && name.hasSuffix("\"") && name.count >= 2 {
          name = String(name.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"")
        }
        return MailAddress(name: Rfc2047.decode(name).trimmingCharacters(in: .whitespaces), email: email)
      }
      return MailAddress(name: "", email: p.lowercased())
    }
  }
}

/// Закодированные слова в заголовках: =?charset?B?…?= и =?charset?Q?…?=.
/// Пробелы между соседними закодированными словами не значимы.
enum Rfc2047 {
  private static let pattern = try? NSRegularExpression(pattern: "=\\?([^?]+)\\?([bBqQ])\\?([^?]*)\\?=")

  static func decode(_ s: String) -> String {
    guard s.contains("=?"), let re = pattern else { return s }
    let ns = s as NSString
    var out = ""
    var last = 0
    var previousWasEncoded = false
    for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
      let gap = ns.substring(with: NSRange(location: last, length: m.range.location - last))
      if !(previousWasEncoded && gap.trimmingCharacters(in: .whitespaces).isEmpty) { out += gap }
      let charset = ns.substring(with: m.range(at: 1))
      let kind = ns.substring(with: m.range(at: 2)).uppercased()
      let body = ns.substring(with: m.range(at: 3))
      if let text = word(charset: charset, kind: kind, body: body) {
        out += text
      } else {
        out += ns.substring(with: m.range)
      }
      last = m.range.location + m.range.length
      previousWasEncoded = true
    }
    out += ns.substring(from: last)
    return out
  }

  private static func word(charset: String, kind: String, body: String) -> String? {
    let bytes: Data?
    if kind == "B" {
      var b64 = body
      while b64.count % 4 != 0 { b64 += "=" }
      bytes = Data(base64Encoded: b64)
    } else {
      bytes = quotedPrintable(body)
    }
    guard let data = bytes else { return nil }
    let name = charset.split(separator: "*").first.map(String.init) ?? charset
    let cf = CFStringConvertIANACharSetNameToEncoding(name as CFString)
    if cf != kCFStringEncodingInvalidId {
      let enc = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
      if let text = String(data: data, encoding: enc) { return text }
    }
    return String(data: data, encoding: .utf8)
  }

  private static func quotedPrintable(_ s: String) -> Data {
    var out = Data()
    let chars = Array(s.utf8)
    var i = 0
    while i < chars.count {
      let c = chars[i]
      if c == UInt8(ascii: "_") {
        out.append(UInt8(ascii: " "))
      } else if c == UInt8(ascii: "="), i + 2 < chars.count,
                let v = UInt8(String(bytes: chars[(i + 1)...(i + 2)], encoding: .ascii) ?? "", radix: 16) {
        out.append(v)
        i += 2
      } else {
        out.append(c)
      }
      i += 1
    }
    return out
  }
}

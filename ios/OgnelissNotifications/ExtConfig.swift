import Foundation
import os

let appGroup = "group.com.ogneliss.mail"

/// Журнал расширения (Console.app → устройство → «OgnelissNotifications»).
/// Адресов, тем и серверов в нём нет.
let extLog = Logger(subsystem: "com.ogneliss.mail.notifications", category: "check")

/// Настройки от приложения: lib/services/notifications/ios_notify_extension.dart
/// (ключ notif_ext_v1 в UserDefaults App Group). Поля — там же.
struct ExtConfig {
  struct Quiet {
    var on = false
    var from = 22 * 60
    var to = 8 * 60
    var days: Set<Int> = []
  }

  struct Focus {
    var on = false
    var times: [Int] = []
    var weekends = true
    var vip: Set<String> = []
    var keywords: [String] = []
  }

  struct Rule {
    var acc: String?
    var from: [String]
    var subject: String?
    var ccOnly: Bool
    var attachment: Bool
    var mailingList: Bool
    var notify: String
    var markRead: Bool
    var move: Bool
  }

  struct Block {
    var acc: String?
    var pattern: String
  }

  struct OAuthClient {
    var url: URL
    var client: String
    var secret: String?
    var scope: String?
  }

  struct Mailbox {
    var id: String
    var email: String
    var host: String
    var port: Int
    var tls: String
    var user: String
    var oauth: Bool
    var refresh: OAuthClient?
    var path: String
    var uidValidity: Int?
    var uid: Int?
    var mode: String
    var muted: Bool
    var wifiOnly: Bool
    var own: Set<String>
    var label: String?
    var thread: String
  }

  var at: Date
  var on: Bool
  var foreground: Bool
  var sound: Bool
  var hide: Bool
  /// Кнопка «Копировать код» (19.12.2026): нет при PIN приложения, запрете
  /// копирования политикой организации и скрытом содержимом.
  var code: Bool
  var quiet: Quiet
  var focus: Focus
  var rules: [Rule]
  var blocks: [Block]
  var noSubject: String
  var newMessage: String
  var copied: String
  var counts: [String]
  var accounts: [Mailbox]

  static let key = "notif_ext_v1"

  static func load() -> ExtConfig? {
    guard let raw = UserDefaults(suiteName: appGroup)?.string(forKey: key),
          let m = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
    else { return nil }
    let quiet = dict(m, "quiet")
    let focus = dict(m, "focus")
    let texts = dict(m, "texts")
    // По частям: одно большое выражение с замыканиями компилятор Swift
    // разбирает очень долго.
    var rules: [Rule] = []
    for case let r as [String: Any] in list(m, "rules") {
      rules.append(Rule(
        acc: r["acc"] as? String,
        from: strings(r, "from"),
        subject: r["subj"] as? String,
        ccOnly: flag(r, "cc"),
        attachment: flag(r, "att"),
        mailingList: flag(r, "list"),
        notify: (r["notify"] as? String) ?? "keep",
        markRead: flag(r, "read"),
        move: flag(r, "move")))
    }
    var blocks: [Block] = []
    for case let b as [String: Any] in list(m, "block") {
      if let p = b["p"] as? String, !p.isEmpty { blocks.append(Block(acc: b["acc"] as? String, pattern: p)) }
    }
    var accounts: [Mailbox] = []
    for case let a as [String: Any] in list(m, "accounts") {
      if let box = mailbox(a) { accounts.append(box) }
    }
    var days = Set<Int>()
    for case let d as NSNumber in list(quiet, "days") { days.insert(d.intValue) }
    var times: [Int] = []
    for t in strings(focus, "times") {
      if let v = minutes(t) { times.append(v) }
    }
    let q = Quiet(
      on: flag(quiet, "on"),
      from: Int(num(quiet, "from") ?? Double(22 * 60)),
      to: Int(num(quiet, "to") ?? Double(8 * 60)),
      days: days)
    let f = Focus(
      on: flag(focus, "on"),
      times: times,
      weekends: flag(focus, "weekends", true),
      vip: Set(strings(focus, "vip").map { $0.lowercased() }),
      keywords: strings(focus, "kw").map { $0.lowercased() })
    let at = Date(timeIntervalSince1970: (num(m, "at") ?? 0) / 1000)
    return ExtConfig(
      at: at,
      on: flag(m, "on", true),
      foreground: flag(m, "fg"),
      sound: flag(m, "sound", true),
      hide: flag(m, "hide"),
      code: flag(m, "code"),
      quiet: q,
      focus: f,
      rules: rules,
      blocks: blocks,
      noSubject: (texts["noSubject"] as? String) ?? "",
      newMessage: (texts["newMessage"] as? String) ?? "",
      copied: (texts["copied"] as? String) ?? "",
      counts: strings(texts, "count"),
      accounts: accounts)
  }

  private static func mailbox(_ a: [String: Any]) -> Mailbox? {
    guard let id = a["id"] as? String, let email = a["email"] as? String,
          let host = a["host"] as? String, !host.isEmpty else { return nil }
    var refresh: OAuthClient?
    let o = dict(a, "oauth")
    if let url = (o["url"] as? String).flatMap(URL.init(string:)), let client = o["client"] as? String {
      refresh = OAuthClient(url: url, client: client, secret: o["secret"] as? String, scope: o["scope"] as? String)
    }
    return Mailbox(
      id: id,
      email: email,
      host: host,
      port: Int(num(a, "port") ?? 993),
      tls: (a["tls"] as? String) ?? "ssl",
      user: (a["user"] as? String) ?? email,
      oauth: (a["auth"] as? String) == "oauth",
      refresh: refresh,
      path: (a["box"] as? String) ?? "INBOX",
      uidValidity: num(a, "uv").map { Int($0) },
      uid: num(a, "uid").map { Int($0) },
      mode: (a["mode"] as? String) ?? "all",
      muted: flag(a, "muted"),
      wifiOnly: flag(a, "wifi"),
      own: Set(strings(a, "own").map { $0.lowercased() }),
      label: a["label"] as? String,
      thread: (a["thread"] as? String) ?? "email_\(id)")
  }

  /// «Пришло N писем» — готовая строка от приложения (до 20).
  func countText(_ n: Int) -> String {
    guard !counts.isEmpty else { return "+\(n)" }
    return counts[min(n, counts.count - 1)]
  }

  // MARK: Разбор JSON

  private static func dict(_ m: [String: Any], _ k: String) -> [String: Any] { (m[k] as? [String: Any]) ?? [:] }
  private static func list(_ m: [String: Any], _ k: String) -> [Any] { (m[k] as? [Any]) ?? [] }
  private static func strings(_ m: [String: Any], _ k: String) -> [String] { list(m, k).compactMap { $0 as? String } }
  private static func num(_ m: [String: Any], _ k: String) -> Double? { (m[k] as? NSNumber)?.doubleValue }
  private static func flag(_ m: [String: Any], _ k: String, _ fallback: Bool = false) -> Bool {
    (m[k] as? NSNumber)?.boolValue ?? fallback
  }

  /// «09:30» → 570.
  private static func minutes(_ s: String) -> Int? {
    let p = s.split(separator: ":")
    guard p.count == 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
    return h * 60 + m
  }
}

/// Что расширение уже сделало по ящику — ключ notif_ext_done_v1 (строка JSON,
/// её читает и приложение, IosNotifyExtension.notifiedBy): UIDVALIDITY и
/// последний проверенный UID, Message-ID писем, о которых расширение
/// сообщило (или которые разобрало и решило промолчать), и когда сервер
/// отказал во входе.
struct Seen {
  var uidValidity: Int
  var uid: Int
  var mids: [String]
  var failedAt: Date?

  static let key = "notif_ext_done_v1"

  static func loadAll() -> [String: Seen] {
    guard let raw = UserDefaults(suiteName: appGroup)?.string(forKey: key),
          let m = (try? JSONSerialization.jsonObject(with: Data(raw.utf8))) as? [String: Any]
    else { return [:] }
    var out: [String: Seen] = [:]
    for (acc, value) in m {
      guard let v = value as? [String: Any] else { continue }
      out[acc] = Seen(
        uidValidity: (v["uv"] as? NSNumber)?.intValue ?? 0,
        uid: (v["uid"] as? NSNumber)?.intValue ?? 0,
        mids: ((v["mids"] as? [Any]) ?? []).compactMap { $0 as? String },
        failedAt: (v["fail"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) })
    }
    return out
  }

  static func saveAll(_ all: [String: Seen]) {
    var m: [String: Any] = [:]
    for (acc, s) in all {
      var v: [String: Any] = ["uv": s.uidValidity, "uid": s.uid, "mids": Array(s.mids.suffix(200))]
      if let f = s.failedAt { v["fail"] = Int64(f.timeIntervalSince1970 * 1000) }
      m[acc] = v
    }
    guard let data = try? JSONSerialization.data(withJSONObject: m),
          let text = String(data: data, encoding: .utf8) else { return }
    UserDefaults(suiteName: appGroup)?.set(text, forKey: key)
  }
}

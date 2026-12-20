import Foundation
import Network
import UserNotifications

/// Новое письмо «Входящих», найденное расширением.
struct NewMail {
  let uid: Int
  let mid: String
  let fromName: String
  let fromEmail: String
  let to: [String]
  let cc: [String]
  let subject: String
  let date: Date?
  let seen: Bool
  let listUnsubscribe: Bool
  let multipartMixed: Bool
}

/// Итог проверки ящика: что запомнить ([seen], nil — как было) и новые письма.
struct BoxResult {
  let box: ExtConfig.Mailbox
  let seen: Seen?
  let mails: [NewMail]
}

/// Решение показать письмо: со звуком или без, VIP.
struct Shown {
  let mail: NewMail
  let loud: Bool
  let vip: Bool
}

/// Проверки не идут одновременно: два сигнала подряд — вторая проверка ждёт
/// первую и уже не повторяет её уведомлений.
actor RunGate {
  static let shared = RunGate()
  private var busy = false
  private var waiters: [CheckedContinuation<Void, Never>] = []

  func enter() async {
    if !busy {
      busy = true
      return
    }
    await withCheckedContinuation { waiters.append($0) }
  }

  func leave() {
    if waiters.isEmpty {
      busy = false
    } else {
      waiters.removeFirst().resume()
    }
  }
}

enum MailCheck {
  /// Сколько новых писем ящика разбирать за раз (самые свежие).
  static let maxNew = 20
  /// Отдельными уведомлениями — как в приложении (_maxSingleNotifications).
  static let maxSingles = 4

  static func run(deadline: Date) async {
    await RunGate.shared.enter()
    await check(deadline: deadline)
    await RunGate.shared.leave()
  }

  private static func check(deadline: Date) async {
    guard let cfg = ExtConfig.load() else {
      extLog.info("нет настроек от приложения")
      return
    }
    // Уведомления выключены или приложение на экране (покажет само).
    if !cfg.on { return }
    if cfg.foreground && Date().timeIntervalSince(cfg.at) < 30 * 60 { return }
    var seen = Seen.loadAll()
    var wifi = true
    if cfg.accounts.contains(where: { $0.wifiOnly }) { wifi = await onWifi() }
    let boxes = cfg.accounts.filter { box in
      if box.wifiOnly && !wifi { return false }
      // Сервер отказал во входе — до новых настроек от приложения не
      // пробуем: каждая попытка — ещё один неудачный вход.
      if let failed = seen[box.id]?.failedAt, failed > cfg.at { return false }
      return true
    }
    if boxes.isEmpty { return }
    let prior = seen
    let session = URLSession(configuration: .ephemeral)
    let results = await withTaskGroup(of: BoxResult.self) { group -> [BoxResult] in
      for box in boxes {
        group.addTask { await MailCheck.checkBox(box, prior: prior[box.id], deadline: deadline, session: session) }
      }
      var out: [BoxResult] = []
      for await r in group { out.append(r) }
      return out
    }
    session.invalidateAndCancel()
    let now = Date()
    // Сначала уведомления, потом отметка «проверено»: оборвётся между ними —
    // письмо придёт ещё раз, а не пропадёт.
    for r in results {
      let shown = r.mails.compactMap { decide($0, box: r.box, cfg: cfg, now: now) }
      await post(shown, box: r.box, cfg: cfg)
      guard var s = r.seen else { continue }
      s.mids = Array((s.mids + r.mails.map(\.mid).filter { !$0.isEmpty }).suffix(200))
      seen[r.box.id] = s
      extLog.info("ящик: новых \(r.mails.count, privacy: .public), показано \(shown.count, privacy: .public)")
    }
    Seen.saveAll(seen)
  }

  // MARK: Ящик

  static func checkBox(_ box: ExtConfig.Mailbox, prior: Seen?, deadline: Date, session: URLSession) async -> BoxResult {
    let imap = MiniImap(session: session, host: box.host, port: box.port, deadline: deadline)
    defer { imap.close() }
    do {
      try await imap.connect(implicitTLS: box.tls == "ssl")
      if box.tls == "starttls" { try await imap.startTLS() }
      if box.oauth {
        guard let token = await Tokens.access(for: box, deadline: deadline) else { throw ImapError.noCredentials }
        try await imap.xoauth2(user: box.email, token: token)
      } else {
        guard let password = SharedKeychain.read("pwd_\(box.id)"), !password.isEmpty else {
          throw ImapError.noCredentials
        }
        try await imap.login(user: box.user, password: password)
      }
      let status = try await imap.examine(box.path)
      let uv = status.uidValidity ?? 0
      // До какого UID письма уже видели: приложение (его последняя
      // проверка) или расширение — при той же UIDVALIDITY.
      var mark: Int?
      if let v = box.uidValidity, v == uv, let uid = box.uid { mark = uid }
      if let p = prior, p.uidValidity == uv, p.uid > (mark ?? -1) { mark = p.uid }
      var keep = prior ?? Seen(uidValidity: uv, uid: 0, mids: [], failedAt: nil)
      keep.uidValidity = uv
      keep.failedAt = nil
      if (status.exists ?? 1) == 0 {
        keep.uid = max(mark ?? 0, (status.uidNext ?? 1) - 1)
        return BoxResult(box: box, seen: keep, mails: [])
      }
      guard let from = mark else {
        // Первая проверка или папку пересоздали: только запомнить, где конец.
        let last: Int?
        if let next = status.uidNext { last = next - 1 } else { last = try await imap.lastUid() }
        keep.uid = last ?? 0
        return BoxResult(box: box, seen: keep, mails: [])
      }
      if let next = status.uidNext, next - 1 <= from {
        keep.uid = from
        return BoxResult(box: box, seen: keep, mails: [])
      }
      let all = try await imap.uids(from: from + 1)
      let uids = Array(all.filter { $0 > from }.suffix(maxNew))
      keep.uid = max(from, uids.last ?? from)
      let fetched = try await imap.headers(uids)
      let mails = fetched.filter { $0.uid > from }.map(parse)
      return BoxResult(box: box, seen: keep, mails: mails)
    } catch ImapError.rejected(let why) {
      // Отказ во входе или в папке — запомнить, чтобы не повторять.
      extLog.info("сервер отказал: \(why, privacy: .private)")
      var keep = prior ?? Seen(uidValidity: 0, uid: 0, mids: [], failedAt: nil)
      keep.failedAt = Date()
      return BoxResult(box: box, seen: keep, mails: [])
    } catch {
      // Сеть, тайм-аут, сертификат — в следующий раз.
      extLog.info("ящик не проверен: \(String(describing: error), privacy: .private)")
      return BoxResult(box: box, seen: nil, mails: [])
    }
  }

  static func parse(_ f: FetchedMail) -> NewMail {
    let h = MailHeaders(f.header)
    let from = h.from
    return NewMail(
      uid: f.uid,
      mid: h.messageId,
      fromName: from.map { $0.name.isEmpty ? $0.email : $0.name } ?? "",
      fromEmail: from?.email ?? "",
      to: h.to.map(\.email),
      cc: h.cc.map(\.email),
      subject: h.subject,
      date: f.internalDate,
      seen: f.flags.contains("\\seen") || f.flags.contains("\\deleted"),
      listUnsubscribe: h.listUnsubscribe,
      multipartMixed: h.multipartMixed)
  }

  /// Wi-Fi или кабель сейчас (ящики «только по Wi-Fi»).
  static func onWifi() async -> Bool {
    let monitor = NWPathMonitor()
    monitor.start(queue: DispatchQueue(label: "ogneliss.ext.path"))
    try? await Task.sleep(nanoseconds: 300_000_000)
    let path = monitor.currentPath
    monitor.cancel()
    return path.status == .satisfied && (path.usesInterfaceType(.wifi) || path.usesInterfaceType(.wiredEthernet))
  }

  // MARK: Показывать ли (как SyncService._showNewMailNotifications)

  static func decide(_ m: NewMail, box: ExtConfig.Mailbox, cfg: ExtConfig, now: Date) -> Shown? {
    if m.seen { return nil }
    // Только недавние: «новое» бывает старым письмом.
    if let d = m.date, now.timeIntervalSince(d) > 2 * 86400 { return nil }
    if isMine(m.fromEmail, box) { return nil }
    let blocked = cfg.blocks.contains {
      ($0.acc == nil || $0.acc == box.id) && senderMatches($0.pattern, m.fromEmail)
    }
    if blocked { return nil }
    let rules = cfg.rules.filter { ruleMatches($0, m, box) }
    var notify = "keep"
    var handled = false
    for r in rules {
      // Самое «громкое» решение побеждает: всегда > без звука > не уведомлять.
      if r.notify == "always" || (r.notify == "silent" && notify != "always")
        || (r.notify == "none" && notify == "keep") {
        notify = r.notify
      }
      if r.markRead { handled = true }
    }
    if notify != "always" && rules.contains(where: { $0.move }) { handled = true }
    let vipByFocus = isVip(m, cfg.focus)
    let muted = box.muted || (box.mode == "vip" && !vipByFocus)
    let show: Bool
    if notify == "always" {
      show = true
    } else if muted {
      show = false
    } else if rules.isEmpty {
      show = focusAllows(m, cfg.focus, now: now)
    } else if notify == "none" || handled {
      show = false
    } else {
      show = focusAllows(m, cfg.focus, now: now)
    }
    guard show else { return nil }
    let vip = vipByFocus || notify == "always"
    // Тихие часы — VIP пробивают.
    if !vip && quietNow(cfg.quiet, now: now) { return nil }
    return Shown(mail: m, loud: cfg.sound && box.mode != "quiet" && notify != "silent", vip: vip)
  }

  static func isMine(_ email: String, _ box: ExtConfig.Mailbox) -> Bool {
    let e = email.lowercased()
    if e.isEmpty { return false }
    if box.own.contains(e) { return true }
    let g = gmailKey(e)
    return g != e && box.own.contains { gmailKey($0) == g }
  }

  /// Gmail не различает точки и «+метку».
  static func gmailKey(_ e: String) -> String {
    guard let at = e.lastIndex(of: "@") else { return e }
    let domain = e[e.index(after: at)...]
    guard domain == "gmail.com" || domain == "googlemail.com" else { return e }
    var local = String(e[..<at])
    if let plus = local.firstIndex(of: "+") { local = String(local[..<plus]) }
    return local.replacingOccurrences(of: ".", with: "") + "@gmail.com"
  }

  /// «firm.ru», «@firm.ru» — домен и поддомены; иначе — адрес целиком.
  static func senderMatches(_ pattern: String, _ from: String) -> Bool {
    let p = pattern.trimmingCharacters(in: .whitespaces).lowercased()
    if p.isEmpty || from.isEmpty { return false }
    if p.contains("@") && !p.hasPrefix("@") { return from == p }
    let domain = p.hasPrefix("@") ? String(p.dropFirst()) : p
    let fd = from.split(separator: "@").last.map(String.init) ?? from
    return fd == domain || fd.hasSuffix(".\(domain)")
  }

  static let bulkLocal: Set<String> = [
    "noreply", "no-reply", "donotreply", "do-not-reply", "newsletter", "news", "mailer", "digest",
    "notifications", "notification", "info", "promo", "marketing", "rassylka", "subscribe",
  ]

  static func ruleMatches(_ r: ExtConfig.Rule, _ m: NewMail, _ box: ExtConfig.Mailbox) -> Bool {
    if let acc = r.acc, acc != box.id { return false }
    if !r.from.isEmpty && !r.from.contains(where: { senderMatches($0, m.fromEmail) }) { return false }
    if let s = r.subject, !s.isEmpty, !m.subject.lowercased().contains(s) { return false }
    if r.ccOnly {
      let inTo = m.to.contains { isMine($0, box) }
      let inCc = m.cc.contains { isMine($0, box) }
      if inTo || !inCc { return false }
    }
    if r.attachment && !m.multipartMixed { return false }
    if r.mailingList {
      let local = m.fromEmail.split(separator: "@").first.map(String.init) ?? ""
      if !m.listUnsubscribe && !bulkLocal.contains(local) { return false }
    }
    return true
  }

  static func isVip(_ m: NewMail, _ f: ExtConfig.Focus) -> Bool {
    if f.vip.contains(m.fromEmail) { return true }
    let subject = m.subject.lowercased()
    return f.keywords.contains { !$0.isEmpty && subject.contains($0) }
  }

  /// Фокус-режим: вне окна доставки (±15 минут) — только VIP.
  static func focusAllows(_ m: NewMail, _ f: ExtConfig.Focus, now: Date) -> Bool {
    if !f.on { return true }
    let wd = weekday(now)
    if f.weekends && (wd == 6 || wd == 7) { return true }
    if isVip(m, f) { return true }
    let cur = minutes(now)
    return f.times.contains { abs(cur - $0) <= 15 }
  }

  /// Тихие часы (QuietHours.isQuietNow): ночь через полночь принадлежит
  /// дню, с которого началась.
  static func quietNow(_ q: ExtConfig.Quiet, now: Date) -> Bool {
    guard q.on, q.from != q.to else { return false }
    let days: Set<Int> = q.days.isEmpty ? [1, 2, 3, 4, 5, 6, 7] : q.days
    let cur = minutes(now)
    let wd = weekday(now)
    if q.from < q.to { return days.contains(wd) && cur >= q.from && cur < q.to }
    if cur >= q.from { return days.contains(wd) }
    if cur < q.to { return days.contains(wd == 1 ? 7 : wd - 1) }
    return false
  }

  /// День недели как в Dart: 1 — понедельник … 7 — воскресенье.
  static func weekday(_ d: Date) -> Int {
    let w = Calendar.current.component(.weekday, from: d) // 1 — воскресенье
    return (w + 5) % 7 + 1
  }

  static func minutes(_ d: Date) -> Int {
    let c = Calendar.current.dateComponents([.hour, .minute], from: d)
    return (c.hour ?? 0) * 60 + (c.minute ?? 0)
  }

  // MARK: Уведомления

  static func post(_ shown: [Shown], box: ExtConfig.Mailbox, cfg: ExtConfig) async {
    guard !shown.isEmpty else { return }
    let center = UNUserNotificationCenter.current()
    let newestFirst = shown.sorted { $0.mail.uid > $1.mail.uid }
    // Самые старые из показываемых — первыми: сверху окажется самое свежее.
    for s in newestFirst.prefix(maxSingles).reversed() {
      let key = "ext|\(box.id)|\(s.mail.mid.isEmpty ? String(s.mail.uid) : s.mail.mid)"
      let request = UNNotificationRequest(identifier: String(stableId(key)), content: content(s, box: box, cfg: cfg), trigger: nil)
      try? await center.add(request)
    }
    let rest = Array(newestFirst.dropFirst(maxSingles))
    guard !rest.isEmpty else { return }
    let c = UNMutableNotificationContent()
    c.title = cfg.countText(rest.count)
    if !cfg.hide {
      c.body = rest.prefix(5).map { "\($0.mail.fromName) — \(subjectLine($0.mail.subject, cfg))" }
        .joined(separator: "\n")
    }
    if let label = box.label { c.subtitle = label }
    c.threadIdentifier = box.thread
    c.sound = rest.contains(where: { $0.loud }) ? UNNotificationSound.default : nil
    c.userInfo = userInfo(payload: json(["type": "mail_summary", "accountId": box.id]), loud: c.sound != nil)
    let id = String(stableId("ext_summary|\(box.id)|\(rest.first?.mail.uid ?? 0)"))
    try? await center.add(UNNotificationRequest(identifier: id, content: c, trigger: nil))
  }

  /// Как уведомление приложения на iPhone: заголовок — отправитель,
  /// подзаголовок — тема, текст — VIP и подпись ящика.
  static func content(_ s: Shown, box: ExtConfig.Mailbox, cfg: ExtConfig) -> UNMutableNotificationContent {
    let c = UNMutableNotificationContent()
    c.title = cfg.hide ? cfg.newMessage : s.mail.fromName
    if !cfg.hide { c.subtitle = subjectLine(s.mail.subject, cfg) }
    c.body = [s.vip ? "VIP" : nil, box.label].compactMap { $0 }.joined(separator: " · ")
    c.threadIdentifier = s.vip ? "email_vip_\(s.mail.fromEmail)" : box.thread
    c.sound = s.loud ? UNNotificationSound.default : nil
    var payload: [String: Any] = [
      "type": "email", "accountId": box.id, "emailId": "", "folderId": box.path, "mid": s.mail.mid,
    ]
    if !cfg.hide {
      payload["fromEmail"] = s.mail.fromEmail
      payload["subject"] = s.mail.subject
    }
    // Одноразовый код в теме (19.12.2026) — кнопка «Копировать код»: она
    // открывает приложение, и оно копирует код из payload. Категорию
    // CODE_EXT регистрирует приложение (NotificationService.initialize).
    if cfg.code && !cfg.hide, let code = OneTimeCode.find(s.mail.subject) {
      c.categoryIdentifier = "CODE_EXT"
      payload["code"] = code
      if !cfg.copied.isEmpty { payload["copied"] = cfg.copied }
    }
    c.userInfo = userInfo(payload: json(payload), loud: s.loud)
    return c
  }

  /// Поля, по которым flutter_local_notifications признаёт уведомление своим:
  /// нажатие придёт в приложение (NotificationRouter) с этим payload.
  static func userInfo(payload: String, loud: Bool) -> [AnyHashable: Any] {
    [
      "NotificationId": 0,
      "presentAlert": true,
      "presentSound": loud,
      "presentBadge": false,
      "presentBanner": true,
      "presentList": true,
      "payload": payload,
    ]
  }

  /// Тема без «RE:», «FW:» (SubjectPrefix.display), пустая — «без темы».
  static func subjectLine(_ subject: String, _ cfg: ExtConfig) -> String {
    let stripped = prefixes.map {
      $0.stringByReplacingMatches(
        in: subject, range: NSRange(location: 0, length: (subject as NSString).length), withTemplate: "")
    } ?? subject
    let s = stripped.trimmingCharacters(in: .whitespaces)
    if !s.isEmpty { return s }
    let t = subject.trimmingCharacters(in: .whitespaces)
    return t.isEmpty ? cfg.noSubject : t
  }

  private static let prefixes = try? NSRegularExpression(
    pattern: "^\\s*(?:(?:re|fw|fwd|aw|wg|sv|vs|tr|rv|res|enc|antw|doorst|vb|odp|ynt|ilt|отв|ответ|пер|пересл|переслать|пересылка|переслано)"
      + "\\s*(?:\\[\\d+\\]|\\(\\d+\\))?\\s*[:：]\\s*)+",
    options: [.caseInsensitive])

  static func json(_ m: [String: Any]) -> String {
    guard let d = try? JSONSerialization.data(withJSONObject: m) else { return "{}" }
    return String(data: d, encoding: .utf8) ?? "{}"
  }

  /// FNV-1a, 31 бит — как NotificationService.stableId в приложении.
  static func stableId(_ key: String) -> Int {
    var h: UInt32 = 0x811c9dc5
    for c in key.utf16 {
      h = (h ^ UInt32(c)) &* 0x01000193
    }
    return Int(h & 0x7FFF_FFFF)
  }
}

/// Одноразовый код в теме письма («482913 — ваш код», «G-123456 is your
/// Google verification code») для кнопки «Копировать код». Копия правил
/// OneTimeCode из приложения (lib/services/mail/one_time_code.dart): правите
/// там — поправьте и здесь. Текста письма расширение не загружает, поэтому —
/// только по теме.
enum OneTimeCode {
  static let maxAfterKeyword = 60
  static let maxBeforeKeyword = 40

  private static let word = try? NSRegularExpression(
    pattern: [
      #"(?<![\p{L}\p{N}])("#,
      #"код(?:а|у|ом|е|ы|ов)?|пароль|пароля|паролем|одноразов\p{L}*|подтвержд\p{L}*|підтвердж\p{L}*|верификац\p{L}*|"#,
      #"codes?|passcode|otp|pin|verification|verify|one[- ]time|2fa|"#,
      #"código|codigo|codice|verificaci\p{L}*|verificação|verifica|vérification|"#,
      #"bestätigungscode|sicherheitscode|einmalcode|anmeldecode|verifizierungscode|zugangscode|"#,
      #"verificatiecode|beveiligingscode|verifieringskod|bekræftelseskode|bekreftelseskode|vahvistuskoodi|"#,
      #"kod|kodu|kodunuz|kód|kódu|koodi|kode|weryfikac\p{L}*|doğrulama|ověřovací|overovací|"#,
      #"κωδικ\p{L}*|رمز|קוד"#,
      #")(?![\p{L}])"#,
    ].joined(),
    options: [.caseInsensitive])

  private static let wordCjk = try? NSRegularExpression(
    pattern: #"(验证码|驗證碼|校验码|动态码|認証コード|確認コード|認証番号|ワンタイム|인증\s?번호|인증\s?코드)"#)

  private static let number = try? NSRegularExpression(
    pattern: [
      #"(?<![\p{L}\p{N}#№+\-/.,:@_\$€£₽=\&?%])(?<!\p{N}[ \u00A0])(?:G-)?([0-9]{3}[ \-][0-9]{3}|[0-9]{4,8})"#,
      #"(?![\p{N}\p{L}]|[.,:/\-]\p{N}|[ \u00A0]\p{N}|@)"#,
    ].joined())

  private static let currency = try? NSRegularExpression(
    pattern: #"^[ \u00A0]?(₽|\$|€|£|¥|₸|₴|руб|р\.|rub|usd|eur|грн|тенге|сум)"#, options: [.caseInsensitive])

  private static let wordOrNumber = try? NSRegularExpression(pattern: #"[\p{L}\p{N}]+"#)
  private static let letters = try? NSRegularExpression(pattern: #"\p{L}+"#)

  private static let badBefore = [
    "promo", "промо", "discount", "скидоч", "coupon", "купон", "voucher", "gift", "подароч",
    "zip", "post", "area", "country", "region", "qr", "bar", "source", "error", "ошибк", "status",
    "referral", "invite", "invitation", "реферал", "пригласит", "card",
  ]
  private static let badAfter = [
    "товар", "город", "регион", "стран", "подразделен", "продукт", "ошибк", "скидк", "акци", "купон",
    "error", "product", "postal", "qr", "промо", "promo", "discount", "coupon",
  ]
  private static let badLeft = [
    "заказ", "order", "номер", "тел", "phone", "счет", "счёт", "invoice", "инн", "огрн", "бик",
    "кпп", "договор", "contract", "ticket", "билет", "рейс", "flight", "трек", "track", "copyright",
  ]
  private static let badSigns = ["№", "#", "©", "(c)"]

  static func find(_ text: String) -> String? {
    guard let word, let number else { return nil }
    let ns = text as NSString
    let all = NSRange(location: 0, length: ns.length)

    func slice(_ from: Int, _ to: Int) -> String {
      let a = max(0, from)
      let b = min(ns.length, to)
      return a < b ? ns.substring(with: NSRange(location: a, length: b - a)).lowercased() : ""
    }
    func tokens(_ re: NSRegularExpression?, _ s: String) -> [String] {
      let n = s as NSString
      return (re?.matches(in: s, range: NSRange(location: 0, length: n.length)) ?? []).map { n.substring(with: $0.range) }
    }

    var words: [NSRange] = []
    for m in word.matches(in: text, range: all) {
      let start = m.range.location
      let end = m.range.location + m.range.length
      if let prev = tokens(wordOrNumber, slice(start - 24, start)).last,
         badBefore.contains(where: { prev.hasPrefix($0) }) { continue }
      let after = slice(end, end + 16).trimmingCharacters(in: .whitespaces)
      if badAfter.contains(where: { after.hasPrefix($0) }) { continue }
      words.append(m.range)
    }
    for m in wordCjk?.matches(in: text, range: all) ?? [] { words.append(m.range) }
    if words.isEmpty { return nil }

    var best: String?
    var bestDistance = maxAfterKeyword + 1
    for m in number.matches(in: text, range: all) {
      let start = m.range.location
      let end = m.range.location + m.range.length
      let left = slice(start - 12, start)
      if badSigns.contains(where: { left.contains($0) }) { continue }
      if tokens(letters, left).contains(where: { w in badLeft.contains(where: { w.hasPrefix($0) }) }) { continue }
      let tail = ns.substring(from: end)
      if let currency, currency.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)) != nil {
        continue
      }
      let digits = ns.substring(with: m.range(at: 1))
        .replacingOccurrences(of: " ", with: "")
        .replacingOccurrences(of: "-", with: "")
      var distance = maxAfterKeyword + 1
      for w in words {
        let ws = w.location
        let we = w.location + w.length
        if we <= start && start - we < distance { distance = start - we }
        if ws >= end && ws - end <= maxBeforeKeyword && ws - end < distance { distance = ws - end }
      }
      if distance > maxAfterKeyword { continue }
      // Год («© 2026») — только сразу после слова «код».
      if digits.count == 4, let n = Int(digits), n >= 1900 && n <= 2099 && distance > 15 { continue }
      if distance < bestDistance {
        bestDistance = distance
        best = digits
      }
    }
    return best
  }
}

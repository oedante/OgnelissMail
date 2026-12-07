import Foundation

// Самый короткий клиент IMAP (RFC 9051 / 3501) — ровно на одну проверку
// «Входящих»: соединение (TLS сразу или STARTTLS), вход (LOGIN, AUTHENTICATE
// PLAIN или XOAUTH2), EXAMINE (только чтение — отметки «прочитано» и
// \Recent не меняются), UID FETCH заголовков новых писем, LOGOUT.
// Соединение — URLSessionStreamTask: сертификат сервера проверяет система, как
// у приложения. Сертификаты, принятые в приложении вручную, расширение не
// знает — такой ящик оно пропустит (уведомит приложение при своей проверке).

enum ImapError: Error {
  case closed
  case timeout
  case greeting
  case rejected(String)
  case failed(String)
  case noCredentials
}

/// Ответ сервера одной строкой: текст (литералы {n} остаются отметками) и
/// сами литералы по порядку.
struct ImapLine {
  let text: String
  let literals: [Data]
}

struct MailboxStatus {
  var uidValidity: Int?
  var uidNext: Int?
  var exists: Int?
}

struct FetchedMail {
  let uid: Int
  let flags: [String]
  let internalDate: Date?
  let header: Data
}

final class MiniImap {
  private let task: URLSessionStreamTask
  private let deadline: Date
  private var buffer = Data()
  private var counter = 0

  /// Заголовки, которые нужны уведомлению и правилам (как в приложении).
  static let headerFields = "FROM TO CC SUBJECT MESSAGE-ID LIST-UNSUBSCRIBE CONTENT-TYPE"

  init(session: URLSession, host: String, port: Int, deadline: Date) {
    task = session.streamTask(withHostName: host, port: port)
    self.deadline = deadline
  }

  // MARK: Соединение

  func connect(implicitTLS: Bool) async throws {
    if implicitTLS { task.startSecureConnection() }
    task.resume()
    let greeting = try await readResponse()
    let t = greeting.text.uppercased()
    guard t.hasPrefix("* OK") || t.hasPrefix("* PREAUTH") else { throw ImapError.greeting }
  }

  func startTLS() async throws {
    try await run("STARTTLS")
    task.startSecureConnection()
  }

  func login(user: String, password: String) async throws {
    if MiniImap.quotable(user) && MiniImap.quotable(password) {
      try await run("LOGIN \(MiniImap.quoted(user)) \(MiniImap.quoted(password))")
    } else {
      // Не-ASCII в логине или пароле — AUTHENTICATE PLAIN (RFC 4616), UTF-8.
      let blob = Data("\u{0}\(user)\u{0}\(password)".utf8).base64EncodedString()
      try await authenticate("PLAIN", blob)
    }
  }

  func xoauth2(user: String, token: String) async throws {
    let blob = Data("user=\(user)\u{1}auth=Bearer \(token)\u{1}\u{1}".utf8).base64EncodedString()
    try await authenticate("XOAUTH2", blob)
  }

  /// SASL с ответом после «+»; второе «+» — ошибка в base64, ответ — пустая
  /// строка, затем сервер отвечает NO.
  private func authenticate(_ mechanism: String, _ blob: String) async throws {
    var sent = false
    try await run("AUTHENTICATE \(mechanism)") { _ in
      if sent { return "" }
      sent = true
      return blob
    }
  }

  func examine(_ path: String) async throws -> MailboxStatus {
    let lines = try await run("EXAMINE \(MiniImap.quoted(path))")
    var status = MailboxStatus()
    for line in lines {
      let t = line.text.uppercased()
      if let v = MiniImap.number(after: "[UIDVALIDITY ", in: t) { status.uidValidity = v }
      if let v = MiniImap.number(after: "[UIDNEXT ", in: t) { status.uidNext = v }
      if t.hasSuffix(" EXISTS"), let v = MiniImap.number(after: "* ", in: t) { status.exists = v }
    }
    return status
  }

  /// UID писем начиная с [from] (по возрастанию).
  func uids(from: Int) async throws -> [Int] {
    let lines = try await run("UID FETCH \(max(from, 1)):* (UID)")
    return lines.compactMap { MiniImap.number(after: "UID ", in: $0.text.uppercased()) }
      .filter { $0 >= from }
      .sorted()
  }

  /// UID последнего письма папки (у сервера без UIDNEXT в EXAMINE).
  func lastUid() async throws -> Int? {
    let lines = try await run("UID FETCH * (UID)")
    return lines.compactMap { MiniImap.number(after: "UID ", in: $0.text.uppercased()) }.max()
  }

  func headers(_ uids: [Int]) async throws -> [FetchedMail] {
    guard !uids.isEmpty else { return [] }
    let set = uids.map(String.init).joined(separator: ",")
    let lines = try await run(
      "UID FETCH \(set) (UID FLAGS INTERNALDATE BODY.PEEK[HEADER.FIELDS (\(MiniImap.headerFields))])")
    var out: [FetchedMail] = []
    for line in lines {
      let upper = line.text.uppercased()
      guard upper.contains(" FETCH ("), let uid = MiniImap.number(after: "UID ", in: upper) else { continue }
      out.append(FetchedMail(
        uid: uid,
        flags: MiniImap.flags(in: line.text),
        internalDate: MiniImap.internalDate(in: line.text),
        header: line.literals.first ?? Data()))
    }
    return out
  }

  /// Выйти, не дожидаясь ответа, и закрыть соединение.
  func close() {
    counter += 1
    let task = self.task
    task.write(Data("x\(counter) LOGOUT\r\n".utf8), timeout: 2) { _ in task.cancel() }
  }

  // MARK: Команды

  /// Команда; результат — ответы без тега. На «+» отвечает [onContinue]
  /// (нет — пустая строка).
  @discardableResult
  private func run(_ command: String, onContinue: ((String) -> String)? = nil) async throws -> [ImapLine] {
    counter += 1
    let tag = "x\(counter)"
    try await send("\(tag) \(command)\r\n")
    var out: [ImapLine] = []
    while true {
      let line = try await readResponse()
      if line.text.hasPrefix("\(tag) ") {
        let rest = String(line.text.dropFirst(tag.count + 1))
        let word = rest.uppercased()
        if word.hasPrefix("OK") { return out }
        if word.hasPrefix("NO") { throw ImapError.rejected(String(rest.prefix(160))) }
        throw ImapError.failed(String(rest.prefix(160)))
      }
      if line.text.hasPrefix("+") {
        try await send((onContinue?(line.text) ?? "") + "\r\n")
        continue
      }
      if line.text.uppercased().hasPrefix("* BYE") { throw ImapError.closed }
      out.append(line)
    }
  }

  private func timeLeft() throws -> TimeInterval {
    let left = deadline.timeIntervalSinceNow
    if left < 0.5 || Task.isCancelled { throw ImapError.timeout }
    return min(left, 10)
  }

  private func send(_ text: String) async throws {
    try await task.write(Data(text.utf8), timeout: try timeLeft())
  }

  private func fill() async throws {
    let (data, atEOF) = try await task.readData(ofMinLength: 1, maxLength: 64 * 1024, timeout: try timeLeft())
    if let data = data, !data.isEmpty {
      buffer.append(data)
    } else if atEOF {
      throw ImapError.closed
    }
  }

  private func readLine() async throws -> Data {
    let crlf = Data([13, 10])
    while true {
      if let r = buffer.range(of: crlf) {
        let line = buffer.subdata(in: buffer.startIndex..<r.lowerBound)
        buffer = Data(buffer[r.upperBound...])
        return line
      }
      if buffer.count > 2_000_000 { throw ImapError.failed("слишком длинная строка") }
      try await fill()
    }
  }

  private func readBytes(_ count: Int) async throws -> Data {
    while buffer.count < count { try await fill() }
    let out = Data(buffer.prefix(count))
    buffer = Data(buffer.dropFirst(count))
    return out
  }

  /// Ответ целиком: строка, оканчивающаяся на {n}, продолжается n байтами
  /// литерала и следующей строкой.
  private func readResponse() async throws -> ImapLine {
    var text = ""
    var literals: [Data] = []
    while true {
      let line = String(decoding: try await readLine(), as: UTF8.self)
      text += line
      if let n = MiniImap.literalLength(line) {
        literals.append(try await readBytes(n))
        continue
      }
      return ImapLine(text: text, literals: literals)
    }
  }

  // MARK: Разбор

  static func literalLength(_ line: String) -> Int? {
    guard line.hasSuffix("}"), let open = line.lastIndex(of: "{") else { return nil }
    var digits = line[line.index(after: open)..<line.index(before: line.endIndex)]
    if digits.hasSuffix("+") { digits = digits.dropLast() }
    return Int(digits)
  }

  static func number(after key: String, in text: String) -> Int? {
    guard let r = text.range(of: key) else { return nil }
    let digits = text[r.upperBound...].prefix { $0.isASCII && $0.isNumber }
    return Int(digits)
  }

  static func flags(in text: String) -> [String] {
    guard let r = text.range(of: "FLAGS (", options: .caseInsensitive),
          let end = text[r.upperBound...].firstIndex(of: ")") else { return [] }
    return text[r.upperBound..<end].split(separator: " ").map { $0.lowercased() }
  }

  static func internalDate(in text: String) -> Date? {
    guard let r = text.range(of: "INTERNALDATE \"", options: .caseInsensitive),
          let end = text[r.upperBound...].firstIndex(of: "\"") else { return nil }
    let raw = text[r.upperBound..<end].trimmingCharacters(in: .whitespaces)
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "d-MMM-yyyy HH:mm:ss Z"
    return f.date(from: raw)
  }

  /// Строка без управляющих знаков и не-ASCII — можно в кавычках.
  static func quotable(_ s: String) -> Bool {
    s.unicodeScalars.allSatisfy { $0.value >= 0x20 && $0.value < 0x7F }
  }

  static func quoted(_ s: String) -> String {
    "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
  }
}

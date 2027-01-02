// ios/OgnelissWidgets/OgnelissWidgets.swift
// Виджеты iPhone — те же, что на Android (HomeWidgets.kt), и с 2.7.23 в том
// же виде (просьба владельца 18.12.2026: «виджеты для iOS сильно отличаются
// от Android по виду и функционалу»): шапка с числом и круглой кнопкой,
// строки на карточке, цветная метка ящика, «Мой день» разделами «Предстоит /
// В работе / Готово», в календаре — вкладки «День / Неделя / Месяц / Мой
// день», стрелки, «Подключиться» и кнопки «+ Встреча» и «+ Задача» (кнопки
// внутри виджета — iOS 17 и новее), мини-виджет «Непрочитанные».
//
// Данные готовит приложение (lib/services/home_widget_service.dart) и кладёт
// JSON с уже переведёнными строками в общий контейнер App Group
// «group.com.ogneliss.mail» (WidgetBridgePlugin.swift). Расширение только
// рисует: прошедшее прячет само по времени окончания, поэтому между
// обновлениями виджет не устаревает. Нажатие — ссылка
// com.ogneliss.mail://widget?t=<экран>.
//
// Как подключить цель в Xcode — ios/OgnelissWidgets/README.md. Новых файлов
// в 2.7.23 нет: всё в этом файле, в Xcode ничего добавлять не нужно.

import AppIntents
import SwiftUI
import WidgetKit

// MARK: - Данные

private let appGroup = "group.com.ogneliss.mail"

private func loadJSON(_ key: String) -> [String: Any]? {
  guard let raw = UserDefaults(suiteName: appGroup)?.string(forKey: key),
        let data = raw.data(using: .utf8),
        let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
  else { return nil }
  return obj
}

private func saveJSON(_ key: String, _ obj: Any) {
  guard let data = try? JSONSerialization.data(withJSONObject: obj),
        let s = String(data: data, encoding: .utf8)
  else { return }
  UserDefaults(suiteName: appGroup)?.set(s, forKey: key)
}

private extension Dictionary where Key == String, Value == Any {
  func str(_ k: String) -> String { (self[k] as? String) ?? "" }
  func num(_ k: String) -> Double { (self[k] as? NSNumber)?.doubleValue ?? 0 }
  func ms(_ k: String) -> Date { Date(timeIntervalSince1970: num(k) / 1000) }
  /// 1 или true.
  func flag(_ k: String) -> Bool { (self[k] as? NSNumber)?.intValue == 1 || (self[k] as? Bool) == true }
  func items(_ k: String) -> [[String: Any]] { (self[k] as? [[String: Any]]) ?? [] }
}

// Не «widgetURL»: внутри вида SwiftUI это имя — модификатор View.widgetURL(_:),
// и Xcode 26 подставлял его вместо этой функции («Cannot convert value of type
// 'some View' to expected argument type 'URL'», сборка 14.11.2026).
private func ognLink(_ type: String) -> URL {
  var c = URLComponents()
  c.scheme = "com.ogneliss.mail"
  c.host = "widget"
  c.queryItems = [URLQueryItem(name: "t", value: type)]
  return c.url ?? URL(string: "com.ogneliss.mail://widget")!
}

/// Миллисекунды с 1970 года строкой — для ссылки «event?day=…».
private func msText(_ d: Date) -> String { String(Int64(d.timeIntervalSince1970 * 1000)) }

/// Действие из виджета — в общую очередь (op «read», «archive», «task»);
/// приложение выполняет его при запуске или фоновой проверке
/// (lib/services/widget_mail_actions.dart, канал takeMailQueue).
private func enqueue(_ op: String, id: String, acc: String) {
  var queue: [[String: Any]] = []
  if let raw = UserDefaults(suiteName: appGroup)?.string(forKey: "widget_mail_queue"),
     let data = raw.data(using: .utf8),
     let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
    queue = arr
  }
  queue.append(["op": op, "id": id, "acc": acc, "at": Date().timeIntervalSince1970 * 1000])
  saveJSON("widget_mail_queue", queue)
}

// MARK: - Цвета (те же, что у виджетов Android: values/colors.xml и values-night)

private func dyn(_ light: UInt32, _ dark: UInt32) -> Color {
  func ui(_ v: UInt32) -> UIColor {
    UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
            blue: CGFloat(v & 0xFF) / 255, alpha: 1)
  }
  return Color(UIColor { $0.userInterfaceStyle == .dark ? ui(dark) : ui(light) })
}

// Фон — как подложка «Мой день» в приложении (чисто белый выделялся, 10.10.2026).
private let cBg = dyn(0xE8EBEE, 0x121417)
private let cCard = dyn(0xF8F9FA, 0x212529)
private let cDivider = dyn(0xD2D7DD, 0x3B4149)
private let cText = dyn(0x1A1F26, 0xE6E9ED)
private let cSub = dyn(0x4A5462, 0xB4BBC5)
private let cMuted = dyn(0x5F6875, 0x949CA7)
private let cAccent = dyn(0x075E57, 0xA2E8C7)
private let cOnAccent = dyn(0xFFFFFF, 0x0D352E)
private let cTask = dyn(0x3F6E4B, 0x8CC59A)
private let cTabSel = dyn(0xCDEBDD, 0x214849)
// Выходные в календарях (18.11.2026, просьба владельца «выделить выходные дни»).
private let cWeekend = dyn(0xB3261E, 0xF2B8B5)
// «Не обновлялось с …» (1.6.48).
private let cWarn = dyn(0x7A5E00, 0xE0B03A)

private func argb(_ v: NSNumber?) -> Color {
  let x = UInt32(truncatingIfNeeded: v?.int64Value ?? 0xFF5C7CFA)
  return Color(red: Double((x >> 16) & 0xFF) / 255, green: Double((x >> 8) & 0xFF) / 255,
               blue: Double(x & 0xFF) / 255)
}

/// Тема виджетов (1.7.0, настройка приложения «Тема виджетов»): «1» —
/// светлая, «2» — тёмная, иначе — как у телефона. Приложение кладёт значение
/// в общий контейнер App Group (ключ widget_theme).
private func forcedWidgetScheme() -> ColorScheme? {
  switch UserDefaults(suiteName: appGroup)?.string(forKey: "widget_theme") {
  case "1": return .light
  case "2": return .dark
  default: return nil
  }
}

/// Фон виджета: iOS 17 требует containerBackground, раньше — обычный фон.
/// Цвета виджетов (dyn) зависят от темы — при выбранной в приложении теме
/// она подставляется виджету вместо темы телефона.
private struct WidgetBackground: ViewModifier {
  func body(content: Content) -> some View {
    themed(filled(content))
  }

  @ViewBuilder
  private func filled(_ content: Content) -> some View {
    if #available(iOSApplicationExtension 17.0, *) {
      content.containerBackground(for: .widget) { cBg }
    } else {
      content.padding(12).background(cBg)
    }
  }

  @ViewBuilder
  private func themed<V: View>(_ v: V) -> some View {
    if let scheme = forcedWidgetScheme() {
      v.environment(\.colorScheme, scheme)
    } else {
      v
    }
  }
}

private extension View {
  func widgetBackground() -> some View { modifier(WidgetBackground()) }
}

// MARK: - Ленты обновлений

struct JSONEntry: TimelineEntry {
  let date: Date
  let json: [String: Any]?
  /// «Календарь» и «Календарь: месяц» (iOS 17+): показанный день или месяц
  /// и выбранный день; nil — сегодня.
  var anchor: Date? = nil
  var selected: Date? = nil
  /// «Календарь» (iOS 17+): вид — 0 день, 1 неделя, 2 месяц, 3 «Мой день»;
  /// день среднего виджета; данные «Моего дня» (погода, разделы).
  var mode: Int = 0
  var dayAnchor: Date? = nil
  var myDay: [String: Any]? = nil
}

/// Записи на «сейчас» и на моменты окончания ближайших встреч (прошедшее
/// исчезает вовремя); дальше система спросит снова через 30 минут.
struct JSONProvider: TimelineProvider {
  let key: String

  func placeholder(in context: Context) -> JSONEntry { JSONEntry(date: Date(), json: nil) }

  func getSnapshot(in context: Context, completion: @escaping (JSONEntry) -> Void) {
    completion(JSONEntry(date: Date(), json: loadJSON(key)))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<JSONEntry>) -> Void) {
    let now = Date()
    let json = loadJSON(key)
    var dates = [now]
    for item in json?.items("items") ?? [] {
      for k in ["end", "st"] where item[k] != nil {
        let d = item.ms(k)
        if d > now && d < now.addingTimeInterval(6 * 3600) { dates.append(d) }
      }
    }
    // Разделы «Моего дня»: прошедшее уходит из «Предстоит» вовремя.
    for col in json?.items("cols") ?? [] {
      for item in col.items("items") where item["end"] != nil {
        let d = item.ms("end")
        if d > now && d < now.addingTimeInterval(6 * 3600) { dates.append(d) }
      }
    }
    let entries = Array(Set(dates)).sorted().prefix(12).map { JSONEntry(date: $0, json: json) }
    completion(Timeline(entries: Array(entries), policy: .after(now.addingTimeInterval(30 * 60))))
  }
}

// MARK: - Общие части (как WidgetUi на Android)

/// Размеры строк по высоте виджета: маленький и средний iPhone — плотнее,
/// большой — как строки Android (44 pt).
private struct Metrics {
  let level: Int
  init(_ height: CGFloat) { level = height < 150 ? 0 : (height < 230 ? 1 : 2) }
  var row: CGFloat { level == 0 ? 30 : (level == 1 ? 34 : 44) }
  var head: CGFloat { level == 0 ? 18 : (level == 1 ? 20 : 24) }
  var more: CGFloat { level == 0 ? 18 : (level == 1 ? 20 : 26) }
  var bar: CGFloat { level == 0 ? 16 : (level == 1 ? 18 : 30) }
  var title: CGFloat { level == 0 ? 13 : 14 }
  // «10:30 AM» шире «10:30».
  var timeWidth: CGFloat { (level == 0 ? 42 : 48) + (phoneClock24 ? 0 : 12) }
}

private let headerH: CGFloat = 34
private let gapH: CGFloat = 6
private let footerH: CGFloat = 16
private let cardPad: CGFloat = 4
private let tabsH: CGFloat = 28
private let joinH: CGFloat = 30
private let addBarH: CGFloat = 30
private let stripH: CGFloat = 50
private let weatherH: CGFloat = 44

/// Сумма высот — отдельной функцией: длинные выражения с «?:» компилятор
/// Swift разбирает долго.
private func sum(_ parts: CGFloat...) -> CGFloat { parts.reduce(0, +) }

/// Число в шапке (непрочитанные, задачи, заметки) — плашкой цвета акцента.
private struct Badge: View {
  let text: String
  var body: some View {
    Text(text).font(.system(size: 11, weight: .bold)).foregroundColor(cOnAccent).lineLimit(1)
      .padding(.horizontal, 6)
      .frame(minWidth: 20, minHeight: 18)
      .background(Capsule().fill(cAccent))
  }
}

/// Круглая кнопка шапки («Новое письмо», «+»).
private struct RoundLink: View {
  let target: String
  let icon: String
  let label: String
  var body: some View {
    Link(destination: ognLink(target)) {
      Image(systemName: icon).font(.system(size: 15, weight: .semibold)).foregroundColor(cAccent)
        .frame(width: 32, height: 32)
        .background(Circle().fill(cCard))
    }
    .accessibilityLabel(Text(label))
  }
}

/// Погода в подписи: вместо эмодзи — системные значки, как на Android свои
/// (27.12.2026: эмодзи «туман» — картинка с белым фоном).
private let weatherSymbols: [Character: String] = [
  "☀": "sun.max.fill", "🌙": "moon.fill", "🌤": "cloud.sun.fill", "⛅": "cloud.sun.fill", "☁": "cloud.fill",
  "🌫": "cloud.fog.fill", "🌦": "cloud.sun.rain.fill", "🌧": "cloud.rain.fill", "🌨": "cloud.sleet.fill",
  "❄": "snowflake", "⛈": "cloud.bolt.rain.fill",
]

private func withWeatherSymbols(_ s: String) -> Text {
  var out = Text("")
  var plain = ""
  for ch in s {
    if let name = weatherSymbols[ch] {
      out = out + Text(plain) + Text(Image(systemName: name))
      plain = ""
    } else {
      plain.append(ch)
    }
  }
  return out + Text(plain)
}

/// Город с погодой над календарём (27.12.2026, просьба владельца): название,
/// градусы, фоном — погода. Вместо часов города — разница с телефоном, как в
/// «Моём дне»: между обновлениями виджет iPhone неподвижен, и время отставало
/// бы.
private struct WeatherCard: View {
  let w: [String: Any]
  let now: Date

  var body: some View {
    let shift = zoneShift(w.str("z"), now)
    VStack(alignment: .leading, spacing: 1) {
      if !w.str("n").isEmpty {
        Text(w.str("n")).font(.system(size: 12)).foregroundColor(cSub).lineLimit(1)
      }
      HStack(alignment: .firstTextBaseline, spacing: 6) {
        Text(w.str("t")).font(.system(size: 16, weight: .bold)).foregroundColor(cText)
        if !shift.isEmpty { Text(shift).font(.system(size: 12)).foregroundColor(cSub) }
      }
      .lineLimit(1)
    }
    .padding(.horizontal, 12)
    .frame(maxWidth: .infinity, minHeight: weatherH, maxHeight: weatherH, alignment: .leading)
    .background(sky)
  }

  private var sky: some View {
    ZStack(alignment: .trailing) {
      RoundedRectangle(cornerRadius: 12).fill(cCard)
      if let sign = w.str("e").first, let name = weatherSymbols[sign] {
        Image(systemName: name).font(.system(size: 30))
          .foregroundColor("☀🌙🌤⛅".contains(sign) ? Color.orange : cAccent)
          .opacity(0.45)
          .padding(.trailing, 12)
      }
    }
  }
}

/// Разница часов пояса [id] с телефоном: «+2:00»; тот же час — пусто.
private func zoneShift(_ id: String, _ now: Date) -> String {
  guard !id.isEmpty, let zone = TimeZone(identifier: id) else { return "" }
  let min = (zone.secondsFromGMT(for: now) - TimeZone.current.secondsFromGMT(for: now)) / 60
  if min == 0 { return "" }
  return String(format: "%@%d:%02d", min > 0 ? "+" : "−", abs(min) / 60, abs(min) % 60)
}

private struct HeaderText: View {
  let title: String
  var badge = ""
  var sub = ""
  var subWarn = false
  var body: some View {
    VStack(alignment: .leading, spacing: 1) {
      HStack(spacing: 6) {
        Text(title).font(.system(size: 16, weight: .bold)).foregroundColor(cText).lineLimit(1)
        if !badge.isEmpty { Badge(text: badge) }
      }
      if !sub.isEmpty {
        withWeatherSymbols(sub).font(.system(size: 12, weight: subWarn ? .semibold : .regular))
          .foregroundColor(subWarn ? cWarn : cSub).lineLimit(1)
      }
    }
  }
}

/// Шапка: название, число плашкой, подпись (дата, погода, «Обновлено в …»)
/// и круглая кнопка справа.
private struct Header: View {
  let title: String
  var badge = ""
  var sub = ""
  var subWarn = false
  var action = ""
  var actionIcon = "plus"
  var actionLabel = ""
  var body: some View {
    HStack(spacing: 8) {
      HeaderText(title: title, badge: badge, sub: sub, subWarn: subWarn)
      Spacer(minLength: 4)
      if !action.isEmpty { RoundLink(target: action, icon: actionIcon, label: actionLabel) }
    }
    .frame(height: headerH)
  }
}

/// Карточка со строками — как widget_card на Android.
private struct Card<Content: View>: View {
  let content: Content
  init(@ViewBuilder _ content: () -> Content) { self.content = content() }
  var body: some View {
    VStack(alignment: .leading, spacing: 0) { content }
      .padding(.horizontal, 12)
      .padding(.vertical, cardPad)
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(cCard))
      .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
  }
}

private struct RowDivider: View {
  var body: some View { Rectangle().fill(cDivider).frame(height: 1) }
}

/// Заголовок раздела или дня: мелко, прописными, с разрядкой.
private struct SectionHead: View {
  let text: String
  let m: Metrics
  var body: some View {
    Text(text.uppercased()).font(.system(size: 11, weight: .bold)).kerning(0.6).foregroundColor(cSub).lineLimit(1)
      .frame(maxWidth: .infinity, minHeight: m.head, maxHeight: m.head, alignment: .bottomLeading)
  }
}

private struct NoteRow: View {
  let text: String
  let m: Metrics
  var body: some View {
    Text(text).font(.system(size: 12)).foregroundColor(cSub).lineLimit(1)
      .frame(maxWidth: .infinity, minHeight: m.more, maxHeight: m.more, alignment: .leading)
  }
}

/// Строка встречи или задачи (widget_row_event на Android): колонка времени
/// (начало жирным и конец мельче; весь день — значок), цветная метка,
/// название и подпись; закончившееся — приглушённым цветом; у задачи —
/// галочка «Выполнено».
private struct RowModel {
  var time = ""
  var end = ""
  var allDay = false
  var title = ""
  var sub = ""
  var bar: Color? = nil
  var faded = false
  var link = ""
  var taskId = ""
  var taskAcc = ""
  var doneLabel = ""
}

private struct TimeColumn: View {
  let r: RowModel
  let m: Metrics
  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      if r.allDay {
        // Подпись («Весь день») — для VoiceOver: в колонку она не помещалась (1.10.2).
        Image(systemName: "calendar").font(.system(size: 14, weight: .semibold))
          .foregroundColor(r.faded ? cMuted : cAccent)
          .accessibilityLabel(Text(r.time))
      } else if !r.time.isEmpty {
        Text(r.time).font(.system(size: 13, weight: .bold)).foregroundColor(r.faded ? cMuted : cText)
          .lineLimit(1).minimumScaleFactor(0.8)
        if !r.end.isEmpty && m.level > 0 {
          Text(r.end).font(.system(size: 11)).foregroundColor(cMuted).lineLimit(1).minimumScaleFactor(0.8)
        }
      }
    }
    .frame(width: m.timeWidth, alignment: .leading)
  }
}

private struct EventRow: View {
  let r: RowModel
  let m: Metrics

  var body: some View {
    HStack(spacing: 4) {
      if r.link.isEmpty {
        main
      } else {
        Link(destination: ognLink(r.link)) { main }
      }
      if !r.taskId.isEmpty && !r.taskAcc.isEmpty {
        TaskDoneButton(taskId: r.taskId, acc: r.taskAcc, label: r.doneLabel)
      }
    }
    .frame(height: m.row)
  }

  private var main: some View {
    HStack(spacing: 8) {
      TimeColumn(r: r, m: m)
      RoundedRectangle(cornerRadius: 1.5).fill(r.bar ?? Color.clear).frame(width: 3, height: m.bar)
      VStack(alignment: .leading, spacing: 1) {
        Text(r.title).font(.system(size: m.title, weight: .medium))
          .foregroundColor(r.faded ? cMuted : cText).lineLimit(1)
        if !r.sub.isEmpty && m.level > 0 {
          Text(r.sub).font(.system(size: 12)).foregroundColor(cSub).lineLimit(1)
        }
      }
      Spacer(minLength: 0)
    }
    .contentShape(Rectangle())
  }
}

/// Куски карточки: заголовок (у дня календаря — нажатие открывает вид
/// «День»), строка, разделитель, «ещё N», пустое состояние.
private enum Piece {
  case head(String, Date?)
  case row(RowModel)
  case divider
  case note(String)
  case empty(String)
}

private func pieceHeight(_ p: Piece, _ m: Metrics) -> CGFloat {
  switch p {
  case .head: return m.head
  case .row: return m.row
  case .divider: return 1
  case .note, .empty: return m.more
  }
}

private struct DayHead: View {
  let text: String
  let day: Date?
  let m: Metrics
  var body: some View {
    if let d = day {
      if #available(iOSApplicationExtension 17.0, *) {
        Button(intent: CalNavIntent(op: "day", value: d.timeIntervalSince1970)) {
          SectionHead(text: text, m: m)
        }
        .buttonStyle(.plain)
      } else {
        SectionHead(text: text, m: m)
      }
    } else {
      SectionHead(text: text, m: m)
    }
  }
}

private struct PieceView: View {
  let p: Piece
  let m: Metrics
  var body: some View {
    switch p {
    case let .head(text, day):
      DayHead(text: text, day: day, m: m)
    case let .row(r):
      EventRow(r: r, m: m)
    case .divider:
      RowDivider()
    case let .note(text):
      NoteRow(text: text, m: m)
    case let .empty(text):
      Text(text).font(.system(size: 13)).foregroundColor(cSub).lineLimit(3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }
  }
}

/// Карточки колонками: вторая — только когда в неё что-то попало (иначе
/// первая во всю ширину), как в широком виджете Android.
private struct CardColumns: View {
  let cols: [[Piece]]
  let m: Metrics
  var body: some View {
    HStack(alignment: .top, spacing: 8) {
      ForEach(Array(cols.enumerated()), id: \.offset) { i, c in
        if i == 0 || !c.isEmpty {
          Card {
            ForEach(Array(c.enumerated()), id: \.offset) { _, p in
              PieceView(p: p, m: m)
            }
          }
        }
      }
    }
  }
}

/// Куда класть куски (Cols на Android): колонки по порядку, у каждой —
/// свой запас высоты; не поместилось — в следующую.
private final class ColFill {
  private(set) var cols: [[Piece]]
  private let budgets: [CGFloat]
  private(set) var left: CGFloat
  private var col = 0

  init(_ budgets: [CGFloat]) {
    let b = budgets.isEmpty ? [CGFloat(0)] : budgets
    self.budgets = b
    cols = b.map { _ in [Piece]() }
    left = b[0]
  }

  var last: Bool { col == budgets.count - 1 }
  /// В текущей колонке ещё пусто — разделитель перед строкой не нужен.
  var empty: Bool { cols[col].isEmpty }

  func next() -> Bool {
    if last { return false }
    col += 1
    left = budgets[col]
    return true
  }

  func add(_ p: Piece, _ m: Metrics) {
    cols[col].append(p)
    left -= pieceHeight(p, m)
  }
}

/// Сколько строк войдёт: все — или столько, чтобы осталось место под «ещё N».
private func fitRows(_ avail: CGFloat, count: Int, row: CGFloat, more: CGFloat, gap: CGFloat) -> Int {
  if count <= 0 { return 0 }
  if CGFloat(count) * (row + gap) - gap <= avail { return count }
  return max(1, Int((avail - more) / (row + gap)))
}

private func moreText(_ j: [String: Any], _ n: Int) -> String {
  (j.str("more").isEmpty ? "+{n}" : j.str("more")).replacingOccurrences(of: "{n}", with: "\(n)")
}

private func fmt(_ lang: String, _ template: String) -> DateFormatter {
  let f = DateFormatter()
  if !lang.isEmpty { f.locale = Locale(identifier: lang) }
  f.setLocalizedDateFormatFromTemplate(template)
  return f
}

/// 24 часа или 12 — выбор в настройках iPhone. Язык виджета — язык
/// приложения, и по нему формат не узнать: у «en» всегда было «2:30 PM», даже
/// если в телефоне включён 24-часовой формат (27.12.2026). Как в приложении —
/// lib/core/utils/clock_format.dart.
private let phoneClock24: Bool =
  !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")

private func timeFmt(_ lang: String) -> DateFormatter { fmt(lang, phoneClock24 ? "Hmm" : "hmma") }

private func capFirst(_ s: String, _ lang: String) -> String {
  guard let first = s.first else { return s }
  return String(first).uppercased(with: lang.isEmpty ? nil : Locale(identifier: lang)) + String(s.dropFirst())
}

/// «Суббота, 21 ноября» (коротко — «Сб, 21 нояб.»), на языке приложения.
private func longDate(_ d: Date, _ lang: String, short: Bool) -> String {
  capFirst(fmt(lang, short ? "EEEdMMM" : "EEEEdMMMM").string(from: d), lang)
}

private func dayLabel(_ d: Date, _ json: [String: Any], _ f: DateFormatter) -> String {
  let cal = Calendar.current
  if cal.isDateInToday(d) && !json.str("today").isEmpty { return json.str("today") }
  if cal.isDateInTomorrow(d) && !json.str("tomorrow").isEmpty { return json.str("tomorrow") }
  return f.string(from: d)
}

/// Заголовок дня в списке календаря: «Сегодня, 21 нояб.» или «Пн, 23 нояб.».
private func dayHeadLabel(_ d: Date, today: Date, j: [String: Any], lang: String) -> String {
  let cal = Calendar.current
  let dm = fmt(lang, "dMMM").string(from: d)
  if cal.isDate(d, inSameDayAs: today) && !j.str("today").isEmpty { return "\(j.str("today")), \(dm)" }
  if let t = cal.date(byAdding: .day, value: 1, to: today), cal.isDate(d, inSameDayAs: t), !j.str("tomorrow").isEmpty {
    return "\(j.str("tomorrow")), \(dm)"
  }
  return capFirst(fmt(lang, "EEEdMMM").string(from: d), lang)
}

private func emptyText(_ j: [String: Any]?, _ key: String = "empty") -> String {
  guard let j = j else { return NSLocalizedString("open_app", comment: "") }
  let s = j.str(key)
  return s.isEmpty ? NSLocalizedString("open_app", comment: "") : s
}

// MARK: - «Мой день»

/// Разделы «Мой день» из данных приложения («cols»): «Предстоит», «В
/// работе», «Готово». Старые данные без разделов — одним списком.
private func myDaySections(_ j: [String: Any], now: Date) -> [(String, [[String: Any]])] {
  let cols = j.items("cols")
  if cols.isEmpty {
    return [("", j.items("items").filter { $0.ms("end") > now })]
  }
  var out: [(String, [[String: Any]])] = []
  for (c, col) in cols.enumerated() {
    var items = col.items("items")
    // «Предстоит»: закончившееся по времени не показываем.
    if c == 0 { items = items.filter { $0.num("end") <= 0 || $0.ms("end") > now } }
    out.append((col.str("title"), items))
  }
  return out
}

private func myDayRow(_ it: [String: Any], section: Int, j: [String: Any]) -> RowModel {
  let task = it.str("k") == "t"
  return RowModel(time: it.str("t"), allDay: it.flag("a"), title: it.str("s"), sub: it.str("sub"),
                  bar: task ? cTask : cAccent, faded: section == 2,
                  taskId: section == 0 && task ? it.str("id") : "", taskAcc: it.str("acc"),
                  doneLabel: j.str("done"))
}

/// «Мой день» разделами (WidgetUi.fillSections на Android): «ПРЕДСТОИТ · 2»,
/// под ним дела строками; что не поместилось — «ещё N»; раздел, которому
/// не хватило места, — в следующую колонку.
private func sectionPieces(_ j: [String: Any], now: Date, budgets: [CGFloat], m: Metrics, onlyFirst: Bool) -> [[Piece]] {
  var sections = myDaySections(j, now: now)
  if onlyFirst { sections = Array(sections.prefix(1)) }
  let heads = !onlyFirst && !(sections.first?.0.isEmpty ?? true)
  let fill = ColFill(budgets)
  if sections.allSatisfy({ $0.1.isEmpty }) {
    fill.add(.empty(emptyText(j)), m)
    return fill.cols
  }
  let headH = heads ? m.head : 0
  for (index, s) in sections.enumerated() where !s.1.isEmpty {
    if fill.left < headH + m.row {
      if !fill.next() || fill.left < headH + m.row { break }
    }
    if heads { fill.add(.head("\(s.0) · \(s.1.count)", nil), m) }
    let n = fitRows(fill.left, count: s.1.count, row: m.row, more: m.more, gap: 0)
    for i in 0..<n { fill.add(.row(myDayRow(s.1[i], section: index, j: j)), m) }
    if s.1.count > n { fill.add(.note(moreText(j, s.1.count - n)), m) }
  }
  return fill.cols
}

struct MyDayView: View {
  let entry: JSONEntry
  @Environment(\.widgetFamily) var family

  var body: some View {
    GeometryReader { geo in
      content(geo.size)
    }
    .widgetURL(ognLink("myday"))
    .widgetBackground()
  }

  @ViewBuilder
  private func content(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let m = Metrics(size.height)
    let small = family == .systemSmall
    let lang = j.str("lang")
    let date = longDate(entry.date, lang, short: small)
    let weather = small ? "" : j.str("weather")
    // Непрочитанные и «в работе» — внизу большого виджета (на среднем нет места).
    let footer = family == .systemLarge
      ? [j.str("unread"), j.str("work")].filter { !$0.isEmpty }.joined(separator: "  ·  ") : ""
    let columns = family == .systemMedium ? 2 : 1
    let avail: CGFloat = size.height - sum(headerH, gapH, footer.isEmpty ? 0 : footerH + gapH, cardPad * 2, 2)
    let cols: [[Piece]] = entry.json == nil
      ? [[Piece.empty(emptyText(nil))]]
      : sectionPieces(j, now: entry.date, budgets: Array(repeating: avail, count: columns), m: m, onlyFirst: small)
    VStack(alignment: .leading, spacing: gapH) {
      Header(title: j.str("title").isEmpty ? "Ogneliss" : j.str("title"),
             sub: weather.isEmpty ? date : "\(date)  ·  \(weather)",
             action: "compose", actionIcon: "square.and.pencil", actionLabel: j.str("compose"))
      CardColumns(cols: cols, m: m)
      if !footer.isEmpty {
        Text(footer).font(.system(size: 12)).foregroundColor(cSub).lineLimit(1).frame(height: footerH)
      }
    }
  }
}

struct MyDayWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissMyDay", provider: JSONProvider(key: "widget_myday")) {
      MyDayView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("myday_label", comment: ""))
    .description(NSLocalizedString("myday_desc", comment: ""))
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - «Почта»

/// «Обновлено в 15:40» / «Не обновлялось с 15:40» (1.6.48): когда почта
/// обновлялась, по данным приложения; давно — по staleAt (считает
/// приложение по интервалам ящиков) на момент показа записи.
private func updatedText(_ j: [String: Any], now: Date) -> (String, Bool)? {
  guard let n = j["upd"] as? NSNumber, n.doubleValue > 0 else { return nil }
  let upd = Date(timeIntervalSince1970: n.doubleValue / 1000)
  let lang = j.str("lang")
  let today = Calendar.current.isDate(upd, inSameDayAs: now)
  var stamp = timeFmt(lang).string(from: upd)
  if !today {
    stamp = fmt(lang, "dMMM").string(from: upd) + ", " + stamp
  }
  let staleAt = j.num("staleAt")
  let stale = staleAt > 0 && now.timeIntervalSince1970 * 1000 > staleAt
  let text: String
  if stale {
    text = j.str("updStale").replacingOccurrences(of: "{time}", with: stamp)
  } else if today {
    text = j.str("updAt").replacingOccurrences(of: "{time}", with: stamp)
  } else {
    text = j.str("updOn").replacingOccurrences(of: "{date}", with: stamp)
  }
  return text.isEmpty ? nil : (text, stale)
}

/// Убрать письмо из данных виджета (и на одно меньше в счётчике).
private func dropMail(_ key: String, id: String, acc: String) {
  guard var j = loadJSON(key) else { return }
  let items = j.items("items")
  let left = items.filter { !($0.str("id") == id && $0.str("acc") == acc) }
  guard left.count != items.count else { return }
  j["items"] = left
  if let n = Int(j.str("count")) { j["count"] = n > 1 ? String(n - 1) : "" }
  saveJSON(key, j)
}

/// «Прочитано» или «В архив» у письма в виджете (08.11.2026, iOS 17 и
/// новее): строка сразу уходит из виджета, действие — в очередь общей
/// группы. С 2.7.23 письмо уходит и из виджетов «Почта: выбор» (данные
/// widget_mail_f_*) и «Непрочитанные».
@available(iOS 17.0, *)
struct MailActionIntent: AppIntent {
  static let title: LocalizedStringResource = "Mail action"
  static let isDiscoverable = false

  @Parameter(title: "Action") var op: String
  @Parameter(title: "Message") var mailId: String
  @Parameter(title: "Mailbox") var acc: String

  init() {}
  init(op: String, mailId: String, acc: String) {
    self.op = op
    self.mailId = mailId
    self.acc = acc
  }

  func perform() async throws -> some IntentResult {
    enqueue(op, id: mailId, acc: acc)
    var keys = ["widget_mail"]
    let all = UserDefaults(suiteName: appGroup)?.dictionaryRepresentation().keys
    keys += (all?.filter { $0.hasPrefix("widget_mail_f_") } ?? []).sorted()
    for key in keys { dropMail(key, id: mailId, acc: acc) }
    WidgetCenter.shared.reloadAllTimelines()
    return .result()
  }
}

/// Значки флажка и вложения перед строкой текста письма.
private func rowMarks(_ it: [String: Any]) -> String {
  (it.flag("fl") ? "⚑ " : "") + (it.flag("att") ? "📎 " : "")
}

/// Убрать задачу из данных виджета: из «items» и из разделов «cols»
/// («Мой день» рисуется разделами). true — что-то убрано.
private func dropTask(_ j: inout [String: Any], id: String, acc: String) -> Bool {
  func strip(_ items: [[String: Any]]) -> [[String: Any]]? {
    let left = items.filter { !($0.str("k") == "t" && $0.str("id") == id && $0.str("acc") == acc) }
    return left.count == items.count ? nil : left
  }
  var removed = false
  if let l = strip(j.items("items")) {
    j["items"] = l
    removed = true
  }
  var cols = j.items("cols")
  var colsChanged = false
  for i in cols.indices {
    if let l = strip(cols[i].items("items")) {
      cols[i]["items"] = l
      colsChanged = true
    }
  }
  if colsChanged {
    j["cols"] = cols
    removed = true
  }
  return removed
}

/// Галочка «Выполнено» у задачи (08.11.2026, план п. 8.2): задача сразу
/// уходит из виджетов «Мой день», «Задачи» и вкладки «Мой день» календаря,
/// отметка — в общую очередь (op «task»); приложение отмечает её тем же
/// путём, что на экране задач.
@available(iOS 17.0, *)
struct TaskDoneIntent: AppIntent {
  static let title: LocalizedStringResource = "Task done"
  static let isDiscoverable = false

  @Parameter(title: "Task") var taskId: String
  @Parameter(title: "Account") var acc: String

  init() {}
  init(taskId: String, acc: String) {
    self.taskId = taskId
    self.acc = acc
  }

  func perform() async throws -> some IntentResult {
    enqueue("task", id: taskId, acc: acc)
    for key in ["widget_myday", "widget_tasks"] {
      guard var j = loadJSON(key) else { continue }
      if dropTask(&j, id: taskId, acc: acc) {
        if key == "widget_tasks", let n = Int(j.str("count")) { j["count"] = n > 1 ? String(n - 1) : "" }
        saveJSON(key, j)
      }
    }
    WidgetCenter.shared.reloadAllTimelines()
    return .result()
  }
}

private struct TaskDoneButton: View {
  let taskId: String
  let acc: String
  let label: String
  var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      Button(intent: TaskDoneIntent(taskId: taskId, acc: acc)) {
        Image(systemName: "circle").font(.system(size: 18)).foregroundColor(cTask)
          .frame(width: 30, height: 30)
      }
      .buttonStyle(.plain)
      .accessibilityLabel(Text(label))
    }
  }
}

/// «Прочитано» и «В архив» строки письма (iOS 17+, письма с id): значок с
/// подписью, как на Android (21.11.2026: «кнопки непонятные»).
private struct MailRowActions: View {
  let item: [String: Any]
  let readLabel: String
  let archiveLabel: String

  var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      if !item.str("id").isEmpty && !item.str("acc").isEmpty {
        HStack(spacing: 0) {
          action("read", "checkmark.circle", readLabel)
          action("archive", "archivebox", archiveLabel)
        }
      }
    }
  }

  @available(iOSApplicationExtension 17.0, *)
  private func action(_ op: String, _ icon: String, _ label: String) -> some View {
    Button(intent: MailActionIntent(op: op, mailId: item.str("id"), acc: item.str("acc"))) {
      VStack(spacing: 1) {
        Image(systemName: icon).font(.system(size: 16)).foregroundColor(cAccent)
        if !label.isEmpty {
          Text(label).font(.system(size: 9)).foregroundColor(cSub).lineLimit(1).minimumScaleFactor(0.7)
        }
      }
      .frame(width: 46, height: 32)
    }
    .buttonStyle(.plain)
    .accessibilityLabel(Text(label))
  }
}

/// Строка письма (widget_row_mail на Android): метка цвета ящика ·
/// отправитель и время · тема · на большом — строка текста письма и значки.
private struct MailRow: View {
  let it: [String: Any]
  let j: [String: Any]
  /// 0 — маленький виджет, 1 — средний, 2 — большой.
  let style: Int
  let height: CGFloat

  var body: some View {
    // Ссылка — только на текст: кнопки рядом, не внутри ссылки.
    HStack(spacing: 4) {
      Link(destination: ognLink(it.str("open"))) { main }
      if style > 0 {
        MailRowActions(item: it, readLabel: j.str("actRead"), archiveLabel: j.str("actArchive"))
      }
    }
    .frame(height: height)
  }

  private var main: some View {
    HStack(spacing: 8) {
      RoundedRectangle(cornerRadius: 1.5)
        .fill(it["c"] == nil ? cAccent : argb(it["c"] as? NSNumber))
        .frame(width: 3, height: max(14, height - 14))
      VStack(alignment: .leading, spacing: 1) {
        HStack(spacing: 6) {
          Text(it.str("f")).font(.system(size: style == 0 ? 13 : 14, weight: .bold)).foregroundColor(cText).lineLimit(1)
          Spacer(minLength: 2)
          Text(it.str("t")).font(.system(size: 11)).foregroundColor(cSub).lineLimit(1)
        }
        Text(it.str("s")).font(.system(size: style == 0 ? 12 : 13)).foregroundColor(cSub).lineLimit(1)
        if style == 2 && !(rowMarks(it) + it.str("p")).isEmpty {
          Text(rowMarks(it) + it.str("p")).font(.system(size: 12)).foregroundColor(cMuted).lineLimit(1)
        }
      }
      Spacer(minLength: 0)
    }
    .contentShape(Rectangle())
  }
}

/// Экран блокировки и StandBy (08.11.2026, план п. 8.3, iOS 16+): кружок —
/// значок и число непрочитанных, строка — число и последнее письмо, надпись
/// над часами — число и отправитель. Отправитель и тема — privacySensitive:
/// на заблокированном телефоне система скрывает их, если так настроено.
@available(iOSApplicationExtension 16.0, *)
private struct MailAccessoryView: View {
  let j: [String: Any]
  let family: WidgetFamily

  var body: some View {
    let count = j.str("count")
    let first = j.items("items").first
    switch family {
    case .accessoryCircular:
      ZStack {
        AccessoryWidgetBackground()
        VStack(spacing: 0) {
          Image(systemName: "envelope").font(.system(size: 13, weight: .semibold))
          Text(count.isEmpty ? "0" : count).font(.system(size: 17, weight: .bold)).minimumScaleFactor(0.5)
        }
      }
    case .accessoryInline:
      if let f = first, !count.isEmpty {
        Label("\(count) · \(f.str("f"))", systemImage: "envelope").privacySensitive()
      } else {
        Label(j.str("empty"), systemImage: "envelope")
      }
    default:
      VStack(alignment: .leading, spacing: 1) {
        Label(count.isEmpty ? j.str("empty") : count, systemImage: "envelope")
          .font(.system(size: 14, weight: .semibold))
        if let f = first {
          Text(f.str("f")).font(.system(size: 13, weight: .semibold)).lineLimit(1).privacySensitive()
          if !f.str("s").isEmpty {
            Text(f.str("s")).font(.system(size: 12)).lineLimit(1).privacySensitive()
          }
        }
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}

private func isAccessory(_ family: WidgetFamily) -> Bool {
  if #available(iOSApplicationExtension 16.0, *) {
    return family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline
  }
  return false
}

struct MailView: View {
  let entry: JSONEntry
  @Environment(\.widgetFamily) var family

  var body: some View {
    if isAccessory(family) {
      if #available(iOSApplicationExtension 16.0, *) {
        MailAccessoryView(j: entry.json ?? [:], family: family)
          .widgetURL(ognLink("mail"))
          .widgetBackground()
      }
    } else {
      GeometryReader { geo in
        full(geo.size)
      }
      .widgetURL(ognLink("mail"))
      .widgetBackground()
    }
  }

  @ViewBuilder
  private func full(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let style = family == .systemSmall ? 0 : (family == .systemLarge ? 2 : 1)
    let rowH: CGFloat = style == 0 ? 34 : (style == 1 ? 35 : 54)
    let upd = style == 0 ? nil : updatedText(j, now: entry.date)
    // Счётчики ящиков — внизу большого виджета (на среднем нет места).
    let accounts = style == 2 ? j.str("accounts") : ""
    let items = j.items("items")
    let avail: CGFloat = size.height - sum(headerH, gapH, accounts.isEmpty ? 0 : footerH + gapH, cardPad * 2)
    let n = min(items.count, max(1, Int((avail + 1) / (rowH + 1))))
    VStack(alignment: .leading, spacing: gapH) {
      Header(title: j.str("title").isEmpty ? "Mail" : j.str("title"), badge: j.str("count"),
             sub: upd?.0 ?? "", subWarn: upd?.1 ?? false,
             action: "compose", actionIcon: "square.and.pencil", actionLabel: j.str("compose"))
      Card {
        if entry.json == nil || items.isEmpty {
          PieceView(p: .empty(emptyText(entry.json)), m: Metrics(size.height))
        }
        ForEach(Array(items.prefix(n).enumerated()), id: \.offset) { i, it in
          if i > 0 { RowDivider() }
          MailRow(it: it, j: j, style: style, height: rowH)
        }
      }
      if !accounts.isEmpty {
        Text(accounts).font(.system(size: 12)).foregroundColor(cSub).lineLimit(1).frame(height: footerH)
      }
    }
  }
}

struct MailWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissMail", provider: JSONProvider(key: "widget_mail")) {
      MailView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("mail_label", comment: ""))
    .description(NSLocalizedString("mail_desc", comment: ""))
    .supportedFamilies(mailFamilies)
  }

  /// С iOS 16 — и экран блокировки (кружок, строка, надпись над часами).
  private var mailFamilies: [WidgetFamily] {
    var f: [WidgetFamily] = [.systemSmall, .systemMedium, .systemLarge]
    if #available(iOSApplicationExtension 16.0, *) {
      f += [.accessoryCircular, .accessoryRectangular, .accessoryInline]
    }
    return f
  }
}

// MARK: - «Непрочитанные» (мини-виджет, как MailCountWidget на Android, 2.7.23)

/// Значок почты и число непрочитанных во «Входящих» (с учётом фильтра
/// виджета «Почта»); нажатие — почта.
struct MailCountView: View {
  let entry: JSONEntry

  var body: some View {
    let count = (entry.json ?? [:]).str("count")
    let label = NSLocalizedString("count_label", comment: "")
    VStack(spacing: 2) {
      Image(systemName: "envelope.fill").font(.system(size: 24, weight: .semibold)).foregroundColor(cAccent)
      Text(count.isEmpty ? "0" : count).font(.system(size: 40, weight: .bold)).foregroundColor(cText)
        .lineLimit(1).minimumScaleFactor(0.5)
      Text(label).font(.system(size: 12, weight: .medium)).foregroundColor(cSub)
        .lineLimit(1).minimumScaleFactor(0.7)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(Text(count.isEmpty ? label : "\(label): \(count)"))
    .widgetURL(ognLink("mail"))
    .widgetBackground()
  }
}

struct MailCountWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissMailCount", provider: JSONProvider(key: "widget_mail")) {
      MailCountView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("count_label", comment: ""))
    .description(NSLocalizedString("count_desc", comment: ""))
    .supportedFamilies([.systemSmall])
  }
}

// MARK: - Календарь: данные и общие части

private struct CalEv {
  let st: Date
  let en: Date
  let allDay: Bool
  let title: String
  let loc: String
  let color: Color
  let open: String
  let join: String
}

/// Встречи из «events» (с начала прошлого месяца на три месяца вперёд,
/// включая прошедшие): весь день — первыми, затем по началу.
private func calEvents(_ j: [String: Any]) -> [CalEv] {
  j.items("events").map {
    CalEv(st: $0.ms("st"), en: $0.ms("en"), allDay: $0.flag("a"), title: $0.str("s"), loc: $0.str("l"),
          color: argb($0["c"] as? NSNumber), open: $0.str("o"), join: $0.str("j"))
  }.sorted { ($0.allDay ? 0 : 1, $0.st) < ($1.allDay ? 0 : 1, $1.st) }
}

/// Выходные из JSON («weekend»: дни ISO, 1 — понедельник … 7 — воскресенье;
/// в Израиле и арабских странах — пятница и суббота) в номера
/// Calendar.weekday (1 — воскресенье … 7 — суббота).
private func weekendDays(_ j: [String: Any]) -> Set<Int> {
  let iso = (j["weekend"] as? [NSNumber])?.map { $0.intValue } ?? [6, 7]
  return Set(iso.map { $0 % 7 + 1 })
}

/// Встречи, задевающие день.
private func events(_ evs: [CalEv], on day: Date, _ cal: Calendar) -> [CalEv] {
  let start = cal.startOfDay(for: day)
  guard let next = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
  return evs.filter { $0.st < next && $0.en > start }
}

/// Ближайшая встреча со ссылкой: идёт или начнётся в ближайшие 15 минут.
private func joinEvent(_ evs: [CalEv], now: Date) -> CalEv? {
  evs.first { !$0.join.isEmpty && $0.en > now && $0.st.timeIntervalSince(now) <= 15 * 60 }
}

/// Строка встречи дня [day] (eventRow календаря на Android): весь день или
/// на весь этот день — значок; началась раньше — «…»; закончившаяся —
/// приглушённо; нажатие — встреча в приложении.
private func calRow(_ e: CalEv, day: Date, now: Date, j: [String: Any], tf: DateFormatter) -> RowModel {
  let cal = Calendar.current
  let start = cal.startOfDay(for: day)
  let next = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
  let allDayLabel = j.str("allDay").isEmpty ? "—" : j.str("allDay")
  let whole = e.allDay || (e.st <= start && e.en >= next)
  let time = whole ? allDayLabel : (e.st < start ? "…" : tf.string(from: e.st))
  let end = whole ? "" : (e.en > next ? "…" : tf.string(from: e.en))
  return RowModel(time: time, end: end, allDay: whole, title: e.title, sub: e.loc, bar: e.color,
                  faded: e.en <= now, link: e.open)
}

/// Встречи дня строками с разделителями; что не вошло — «ещё N».
private func addDay(_ fill: ColFill, _ evs: [CalEv], day: Date, now: Date, j: [String: Any],
                    tf: DateFormatter, m: Metrics) {
  let list = events(evs, on: day, Calendar.current)
  if list.isEmpty {
    fill.add(.note(j.str("free").isEmpty ? emptyText(j) : j.str("free")), m)
    return
  }
  var i = 0
  while i < list.count && i < 24 {
    // В последней колонке — место под «ещё N», если всё не войдёт.
    let rest = list.count - i
    let reserve: CGFloat = fill.last && rest > 1 && fill.left < CGFloat(rest) * (m.row + 1) ? m.more + 1 : 0
    if fill.left < m.row + 1 + reserve {
      if fill.next() { continue }
      break
    }
    if !fill.empty { fill.add(.divider, m) }
    fill.add(.row(calRow(list[i], day: day, now: now, j: j, tf: tf)), m)
    i += 1
  }
  if i < list.count {
    if !fill.empty { fill.add(.divider, m) }
    fill.add(.note(moreText(j, list.count - i)), m)
  }
}

private func dayColumns(_ evs: [CalEv], day: Date, now: Date, j: [String: Any], tf: DateFormatter,
                        budgets: [CGFloat], m: Metrics, head: Piece? = nil) -> [[Piece]] {
  let fill = ColFill(budgets)
  if let h = head { fill.add(h, m) }
  addDay(fill, evs, day: day, now: now, j: j, tf: tf, m: m)
  return fill.cols
}

/// Встречи недели с сегодняшнего дня (или с начала недели) по дням
/// (renderWeek на Android): заголовок дня — нажатие открывает вид «День».
private func weekColumns(_ evs: [CalEv], weekStart: Date, today: Date, now: Date, j: [String: Any], lang: String,
                         tf: DateFormatter, budgets: [CGFloat], m: Metrics, tappable: Bool) -> [[Piece]] {
  let cal = Calendar.current
  let fill = ColFill(budgets)
  let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
  var d = today >= weekStart && today < weekEnd ? today : weekStart
  // Последний день со встречами: после его последней строки «ещё N» не нужно.
  var lastWithEvents: Date? = nil
  var x = d
  while x < weekEnd {
    if !events(evs, on: x, cal).isEmpty { lastWithEvents = x }
    x = cal.date(byAdding: .day, value: 1, to: x) ?? weekEnd
  }
  var added = 0
  var hidden = 0
  while d < weekEnd {
    let list = events(evs, on: d, cal)
    var headed = false
    var k = 0
    while k < list.count {
      if hidden > 0 {
        hidden += list.count - k
        break
      }
      let lastRow = k == list.count - 1 && d == lastWithEvents
      let reserve: CGFloat = fill.last && !lastRow ? m.more + 1 : 0
      let head: CGFloat = headed ? 1 : m.head
      if fill.left < head + m.row + reserve {
        if fill.next() {
          headed = false
          continue
        }
        hidden += list.count - k
        break
      }
      if headed {
        fill.add(.divider, m)
      } else {
        fill.add(.head(dayHeadLabel(d, today: today, j: j, lang: lang), tappable ? d : nil), m)
        headed = true
      }
      fill.add(.row(calRow(list[k], day: d, now: now, j: j, tf: tf)), m)
      added += 1
      k += 1
    }
    d = cal.date(byAdding: .day, value: 1, to: d) ?? weekEnd
  }
  if added == 0 && hidden == 0 {
    fill.add(.note(j.str("freeWeek").isEmpty ? j.str("free") : j.str("freeWeek")), m)
  } else if hidden > 0 {
    fill.add(.note(moreText(j, hidden)), m)
  }
  return fill.cols
}

/// Номер недели по ISO 8601 для строки с началом [rowStart]: по дню в
/// середине строки (при неделе с воскресенья номер — у большинства дней).
private func isoWeek(_ rowStart: Date) -> Int {
  var iso = Calendar(identifier: .iso8601)
  iso.timeZone = Calendar.current.timeZone
  let mid = Calendar.current.date(byAdding: .day, value: 3, to: rowStart) ?? rowStart
  return iso.component(.weekOfYear, from: mid)
}

/// Сколько недель занимает месяц в сетке (5 или 6, как monthRows на Android).
private func monthRows(_ monthStart: Date, _ gridStart: Date) -> Int {
  let cal = Calendar.current
  let month = cal.component(.month, from: monthStart)
  var rows = 0
  for w in 0..<6 {
    let day = cal.date(byAdding: .day, value: w * 7, to: gridStart) ?? gridStart
    if w >= 4 && cal.component(.month, from: day) != month && day > monthStart { break }
    rows += 1
  }
  return rows
}

/// До трёх цветных точек встреч дня (разные ящики — разные цвета).
private struct Dots: View {
  let evs: [CalEv]
  var body: some View {
    HStack(spacing: 2) {
      ForEach(Array(evs.prefix(3).enumerated()), id: \.offset) { _, e in
        Circle().fill(e.color).frame(width: 5, height: 5)
      }
    }
    .frame(height: 6)
  }
}

/// «▶ Подключиться · 15:00 Планёрка» — кнопкой цвета акцента.
private struct JoinButton: View {
  let e: CalEv
  let label: String
  let time: String
  var body: some View {
    if let url = URL(string: e.join) {
      Link(destination: url) {
        Text(verbatim: "▶  \(label) · \(time) \(e.title)")
          .font(.system(size: 13, weight: .bold)).foregroundColor(cOnAccent).lineLimit(1)
          .padding(.horizontal, 12)
          .frame(maxWidth: .infinity, minHeight: joinH, maxHeight: joinH, alignment: .leading)
          .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(cAccent))
      }
    }
  }
}

/// «+ Встреча» и «+ Задача» внизу (2.7.7 на Android): встреча — на день,
/// открытый в виджете.
private struct AddBar: View {
  let day: Date
  let j: [String: Any]
  var body: some View {
    let qc = (j["qc"] as? [String: Any]) ?? [:]
    let event = qc.str("event").isEmpty ? j.str("add") : qc.str("event")
    let task = qc.str("task").isEmpty ? NSLocalizedString("tasks_label", comment: "") : qc.str("task")
    HStack(spacing: 8) {
      button("+  \(event)", "event?day=\(msText(day))")
      button("+  \(task)", "newtask")
    }
    .frame(height: addBarH)
  }

  private func button(_ text: String, _ target: String) -> some View {
    Link(destination: ognLink(target)) {
      Text(text).font(.system(size: 13, weight: .semibold)).foregroundColor(cAccent).lineLimit(1)
        .frame(maxWidth: .infinity, minHeight: addBarH, maxHeight: addBarH)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(cCard))
    }
  }
}

/// Полоса недели: день недели, число (сегодня — кружком акцента), точки
/// встреч; на iOS 17 в «Календаре» нажатие — вид «День».
private struct WeekStrip: View {
  let weekStart: Date
  let today: Date
  let evs: [CalEv]
  let lang: String
  let weekend: Set<Int>
  let label: String
  let tappable: Bool

  var body: some View {
    let cal = Calendar.current
    let wd = fmt(lang, "EEE")
    HStack(spacing: 0) {
      if !label.isEmpty {
        Text(label).font(.system(size: 10, weight: .semibold)).foregroundColor(cMuted).lineLimit(1)
          .minimumScaleFactor(0.7).frame(width: 28)
      }
      ForEach(0..<7, id: \.self) { i in
        let d = cal.date(byAdding: .day, value: i, to: weekStart) ?? weekStart
        WeekCell(day: d,
                 name: capFirst(wd.string(from: d), lang).trimmingCharacters(in: CharacterSet(charactersIn: ".")),
                 isToday: cal.isDate(d, inSameDayAs: today),
                 off: weekend.contains(cal.component(.weekday, from: d)),
                 dots: events(evs, on: d, cal), tappable: tappable)
          .frame(maxWidth: .infinity)
      }
    }
    .frame(height: stripH)
  }
}

private struct WeekCell: View {
  let day: Date
  let name: String
  let isToday: Bool
  let off: Bool
  let dots: [CalEv]
  let tappable: Bool

  var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      if tappable {
        Button(intent: CalNavIntent(op: "day", value: day.timeIntervalSince1970)) { cell }
          .buttonStyle(.plain)
      } else {
        cell
      }
    } else {
      cell
    }
  }

  private var cell: some View {
    VStack(spacing: 2) {
      Text(name).font(.system(size: 11)).foregroundColor(off ? cWeekend : cSub).lineLimit(1)
      Text("\(Calendar.current.component(.day, from: day))")
        .font(.system(size: 14, weight: isToday ? .bold : .regular))
        .foregroundColor(isToday ? cOnAccent : (off ? cWeekend : cText))
        .frame(width: 26, height: 26)
        .background(Circle().fill(isToday ? cAccent : Color.clear))
      Dots(evs: dots)
    }
    .frame(maxWidth: .infinity)
    .contentShape(Rectangle())
  }
}

/// День сетки месяца: сегодня — заливкой акцента, выбранный — светлой.
/// [target]: 0 — без нажатия, 1 — «Календарь: месяц», 2 — «Календарь».
private struct MonthCell: View {
  let day: Date
  let inMonth: Bool
  let isToday: Bool
  let picked: Bool
  let off: Bool
  let dots: [CalEv]
  let target: Int

  var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      if target == 1 {
        Button(intent: SelectMonthDayIntent(day: day)) { cell }.buttonStyle(.plain)
      } else if target == 2 {
        Button(intent: CalNavIntent(op: "sel", value: day.timeIntervalSince1970)) { cell }.buttonStyle(.plain)
      } else {
        cell
      }
    } else {
      cell
    }
  }

  private var cell: some View {
    let plain: Color = inMonth ? (off ? cWeekend : cText) : cMuted.opacity(0.6)
    return VStack(spacing: 1) {
      Text("\(Calendar.current.component(.day, from: day))")
        .font(.system(size: 13, weight: isToday || picked ? .bold : .regular))
        .foregroundColor(isToday ? cOnAccent : plain)
        .frame(width: 22, height: 22)
        .background(Circle().fill(isToday ? cAccent : (picked ? cTabSel : Color.clear)))
      Dots(evs: dots)
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .contentShape(Rectangle())
  }
}

/// Сетка месяца: дни недели (выходные — цветом), строки недель постоянной
/// высоты, номера недель — по настройке приложения.
private struct MonthGrid: View {
  let anchor: Date
  let today: Date
  let sel: Date?
  let evs: [CalEv]
  let lang: String
  let weekend: Set<Int>
  let weekNums: Bool
  let cellH: CGFloat
  let target: Int

  var body: some View {
    let cal = Calendar.current
    let monthStart = cal.dateInterval(of: .month, for: anchor)?.start ?? cal.startOfDay(for: anchor)
    let gridStart = cal.dateInterval(of: .weekOfYear, for: monthStart)?.start ?? monthStart
    let rows = monthRows(monthStart, gridStart)
    let month = cal.component(.month, from: monthStart)
    let wd = fmt(lang, "EEEEEE")
    VStack(spacing: 0) {
      HStack(spacing: 0) {
        if weekNums { Color.clear.frame(width: 20, height: 1) }
        ForEach(0..<7, id: \.self) { i in
          let d = cal.date(byAdding: .day, value: i, to: gridStart) ?? gridStart
          Text(capFirst(wd.string(from: d), lang)).font(.system(size: 11, weight: .medium))
            .foregroundColor(weekend.contains(cal.component(.weekday, from: d)) ? cWeekend : cSub)
            .frame(maxWidth: .infinity)
        }
      }
      .frame(height: 16)
      ForEach(0..<rows, id: \.self) { w in
        let rowStart = cal.date(byAdding: .day, value: w * 7, to: gridStart) ?? gridStart
        HStack(spacing: 0) {
          if weekNums {
            Text("\(isoWeek(rowStart))").font(.system(size: 9)).foregroundColor(cMuted).frame(width: 20)
          }
          ForEach(0..<7, id: \.self) { i in
            let d = cal.date(byAdding: .day, value: w * 7 + i, to: gridStart) ?? gridStart
            let inMonth = cal.component(.month, from: d) == month
            let isToday = cal.isDate(d, inSameDayAs: today)
            MonthCell(day: d, inMonth: inMonth, isToday: isToday,
                      picked: !isToday && sel.map { cal.isDate(d, inSameDayAs: $0) } == true,
                      off: inMonth && weekend.contains(cal.component(.weekday, from: d)),
                      dots: events(evs, on: d, cal), target: target)
          }
        }
        .frame(height: cellH)
      }
    }
  }
}

/// Высота сетки месяца при высоте строки [cellH].
private func monthGridHeight(_ anchor: Date, cellH: CGFloat) -> CGFloat {
  let cal = Calendar.current
  let monthStart = cal.dateInterval(of: .month, for: anchor)?.start ?? cal.startOfDay(for: anchor)
  let gridStart = cal.dateInterval(of: .weekOfYear, for: monthStart)?.start ?? monthStart
  return 16 + CGFloat(monthRows(monthStart, gridStart)) * cellH
}

// MARK: - Календарь: переходы (iOS 17+)
//
// Как на Android (CalendarWidget.navigate): вкладки, стрелки, нажатие на
// день. Выбор хранится в App Group и через 6 часов сбрасывается на
// «сегодня»; вид (вкладка) — остаётся. У среднего виджета — свой день.

private let calModeKey = "widget_cal_mode"
private let calAnchorKey = "widget_cal_anchor"
private let calSelKey = "widget_cal_sel"
private let calAtKey = "widget_cal_at"
private let calDayAnchorKey = "widget_cald_anchor"
private let calDayAtKey = "widget_cald_at"
private let navStale: TimeInterval = 6 * 3600

private struct CalState {
  let mode: Int
  /// nil — сегодня.
  let anchor: Date?
  /// nil — сегодня, если показан текущий месяц, иначе первое число.
  let sel: Date?
  /// День среднего виджета; nil — сегодня.
  let day: Date?
}

/// Не дальше данных: с начала прошлого месяца до конца третьего вперёд.
private func clampToData(_ d: Date, now: Date) -> Date {
  let cal = Calendar.current
  let thisMonth = cal.dateInterval(of: .month, for: now)?.start ?? cal.startOfDay(for: now)
  let lo = cal.date(byAdding: .month, value: -1, to: thisMonth) ?? thisMonth
  let end = cal.date(byAdding: .month, value: 3, to: thisMonth) ?? thisMonth
  let hi = cal.date(byAdding: .day, value: -1, to: end) ?? end
  return min(max(d, lo), hi)
}

private func calState(now: Date) -> CalState {
  let cal = Calendar.current
  let d = UserDefaults(suiteName: appGroup)
  func fresh(_ key: String) -> Bool {
    let at = d?.double(forKey: key) ?? 0
    return at > 0 && now.timeIntervalSince1970 - at < navStale
  }
  func saved(_ key: String) -> Date? {
    let v = d?.double(forKey: key) ?? 0
    return v > 0 ? clampToData(cal.startOfDay(for: Date(timeIntervalSince1970: v)), now: now) : nil
  }
  let mode = max(0, min(3, d?.integer(forKey: calModeKey) ?? 0))
  let live = fresh(calAtKey)
  let anchor = live ? saved(calAnchorKey) : nil
  var sel = live ? saved(calSelKey) : nil
  let shown = anchor ?? cal.startOfDay(for: now)
  if let s = sel, !cal.isDate(s, equalTo: shown, toGranularity: .month) { sel = nil }
  return CalState(mode: mode, anchor: anchor, sel: sel, day: fresh(calDayAtKey) ? saved(calDayAnchorKey) : nil)
}

private func calNavigate(op: String, value: Double, now: Date) {
  let cal = Calendar.current
  let d = UserDefaults(suiteName: appGroup)
  let st = calState(now: now)
  let today = cal.startOfDay(for: now)
  let anchor = st.anchor ?? today
  let stamp = now.timeIntervalSince1970
  switch op {
  case "mode":
    // Вкладка — всегда с сегодняшнего дня, недели, месяца (как на Android,
    // 19.12.2026: «плашка День должна быть на текущий день»).
    d?.set(max(0, min(3, Int(value))), forKey: calModeKey)
    d?.removeObject(forKey: calAnchorKey)
    d?.removeObject(forKey: calSelKey)
    d?.set(stamp, forKey: calAtKey)
  case "today":
    d?.removeObject(forKey: calAnchorKey)
    d?.removeObject(forKey: calSelKey)
    d?.set(stamp, forKey: calAtKey)
  case "sel":
    // День соседнего месяца (серые числа по краям сетки) — переход к его месяцу.
    let day = Date(timeIntervalSince1970: value)
    d?.set(value, forKey: calSelKey)
    d?.set((cal.isDate(day, equalTo: anchor, toGranularity: .month) ? anchor : day).timeIntervalSince1970,
           forKey: calAnchorKey)
    d?.set(stamp, forKey: calAtKey)
  case "prev", "next":
    let step = op == "next" ? 1 : -1
    let next: Date
    switch st.mode {
    case 0:
      next = cal.date(byAdding: .day, value: step, to: anchor) ?? anchor
    case 1:
      next = cal.date(byAdding: .day, value: 7 * step, to: anchor) ?? anchor
    default:
      let first = cal.dateInterval(of: .month, for: anchor)?.start ?? anchor
      next = cal.date(byAdding: .month, value: step, to: first) ?? first
    }
    d?.removeObject(forKey: calSelKey)
    d?.set(clampToData(cal.startOfDay(for: next), now: now).timeIntervalSince1970, forKey: calAnchorKey)
    d?.set(stamp, forKey: calAtKey)
  case "day":
    d?.set(0, forKey: calModeKey)
    d?.set(value, forKey: calAnchorKey)
    d?.removeObject(forKey: calSelKey)
    d?.set(stamp, forKey: calAtKey)
  case "dprev", "dnext":
    let base = st.day ?? today
    let next = cal.date(byAdding: .day, value: op == "dnext" ? 1 : -1, to: base) ?? base
    d?.set(clampToData(cal.startOfDay(for: next), now: now).timeIntervalSince1970, forKey: calDayAnchorKey)
    d?.set(stamp, forKey: calDayAtKey)
  case "dtoday":
    d?.removeObject(forKey: calDayAnchorKey)
    d?.set(stamp, forKey: calDayAtKey)
  default:
    break
  }
}

/// Вкладка, стрелки, день недели или месяца, «сегодня» — в виджете
/// «Календарь» (iOS 17+).
@available(iOS 17.0, *)
struct CalNavIntent: AppIntent {
  static let title: LocalizedStringResource = "Calendar view"
  static let isDiscoverable = false

  @Parameter(title: "Action") var op: String
  /// Вкладка или день (секунды с 1970 года).
  @Parameter(title: "Value") var value: Double

  init() {}
  init(op: String, value: Double = 0) {
    self.op = op
    self.value = value
  }

  func perform() async throws -> some IntentResult {
    calNavigate(op: op, value: value, now: Date())
    WidgetCenter.shared.reloadTimelines(ofKind: "OgnelissCalendar")
    return .result()
  }
}

/// Лента «Календаря»: записи на «сейчас», на начала и концы встреч и за 15
/// минут до встреч со ссылкой («Подключиться»); в полночь — заново.
struct CalProvider: TimelineProvider {
  func placeholder(in context: Context) -> JSONEntry { JSONEntry(date: Date(), json: nil) }

  func getSnapshot(in context: Context, completion: @escaping (JSONEntry) -> Void) {
    let now = Date()
    completion(entry(now, now: now, json: loadJSON("widget_calendar"), myDay: loadJSON("widget_myday")))
  }

  func getTimeline(in context: Context, completion: @escaping (Timeline<JSONEntry>) -> Void) {
    let now = Date()
    let json = loadJSON("widget_calendar")
    let myDay = loadJSON("widget_myday")
    let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(24 * 3600))
    let horizon = min(midnight, now.addingTimeInterval(6 * 3600))
    var dates = [now]
    for e in json?.items("events") ?? [] {
      var marks = [e.ms("st"), e.ms("en")]
      if !e.str("j").isEmpty { marks.append(e.ms("st").addingTimeInterval(-15 * 60)) }
      for d in marks where d > now && d < horizon { dates.append(d) }
    }
    let entries = Array(Set(dates)).sorted().prefix(12).map { entry($0, now: now, json: json, myDay: myDay) }
    completion(Timeline(entries: Array(entries), policy: .after(min(midnight, now.addingTimeInterval(30 * 60)))))
  }

  private func entry(_ at: Date, now: Date, json: [String: Any]?, myDay: [String: Any]?) -> JSONEntry {
    var e = JSONEntry(date: at, json: json)
    e.myDay = myDay
    if #available(iOSApplicationExtension 17.0, *) {
      let st = calState(now: now)
      e.mode = st.mode
      e.anchor = st.anchor
      e.selected = st.sel
      e.dayAnchor = st.day
    }
    return e
  }
}

/// Шапка «Календаря»: период (нажатие — «сегодня»), погода, «Сегодня»
/// (показан другой день, неделя или месяц), стрелки, «+».
@available(iOSApplicationExtension 17.0, *)
private struct CalHeader: View {
  let title: String
  let sub: String
  let arrows: Bool
  let prev: String
  let next: String
  let home: String
  let plus: String
  let plusLabel: String
  /// Показан не сегодняшний период — рядом со стрелками «Сегодня».
  var away = false
  var todayLabel = ""

  var body: some View {
    HStack(spacing: 4) {
      Button(intent: CalNavIntent(op: home)) {
        HeaderText(title: title, sub: sub)
      }
      .buttonStyle(.plain)
      Spacer(minLength: 4)
      if arrows && away && !todayLabel.isEmpty {
        Button(intent: CalNavIntent(op: home)) { TodayChip(label: todayLabel) }
          .buttonStyle(.plain)
      }
      if arrows {
        arrow(prev, "chevron.left")
        arrow(next, "chevron.right")
      }
      if !plus.isEmpty { RoundLink(target: plus, icon: "plus", label: plusLabel) }
    }
    .frame(height: headerH)
  }

  private func arrow(_ op: String, _ icon: String) -> some View {
    Button(intent: CalNavIntent(op: op)) {
      Image(systemName: icon).font(.system(size: 14, weight: .semibold)).foregroundColor(cAccent)
        .frame(width: 30, height: 30)
        .background(Circle().fill(cCard))
    }
    .buttonStyle(.plain)
  }
}

/// «Сегодня» рядом со стрелками календаря (21.12.2026, просьба владельца:
/// пользователи не всегда понимают, куда перелистнули; нажатие на период в
/// шапке делает то же, но о нём мало кто знает).
private struct TodayChip: View {
  let label: String
  var body: some View {
    Text(label).font(.system(size: 12, weight: .bold)).foregroundColor(cAccent)
      .lineLimit(1).minimumScaleFactor(0.8)
      .padding(.horizontal, 10)
      .frame(height: 30)
      .background(Capsule().fill(cTabSel))
  }
}

/// Вкладки «День / Неделя / Месяц / Мой день».
@available(iOSApplicationExtension 17.0, *)
private struct CalTabs: View {
  let mode: Int
  let labels: [String]

  var body: some View {
    HStack(spacing: 2) {
      ForEach(0..<4, id: \.self) { i in
        Button(intent: CalNavIntent(op: "mode", value: Double(i))) {
          Text(labels[i]).font(.system(size: 12, weight: i == mode ? .bold : .medium))
            .foregroundColor(i == mode ? cText : cSub).lineLimit(1).minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, minHeight: tabsH - 4, maxHeight: tabsH - 4)
            .background(Capsule().fill(i == mode ? cTabSel : Color.clear))
        }
        .buttonStyle(.plain)
      }
    }
    .padding(2)
    .frame(height: tabsH)
    .background(Capsule().fill(cCard))
  }
}

/// Название периода в шапке (как на Android): день — «Сегодня, 21 ноября»
/// или «Пн, 23 ноября», неделя — «16 нояб. – 22 нояб.», месяц — «Ноябрь
/// 2026», «Мой день» — «Суббота, 21 ноября».
private func periodTitle(mode: Int, anchor: Date, weekStart: Date, now: Date, j: [String: Any], lang: String) -> String {
  let cal = Calendar.current
  switch mode {
  case 0:
    let today = cal.startOfDay(for: now)
    var rel = ""
    if cal.isDate(anchor, inSameDayAs: today) {
      rel = j.str("today")
    } else if let t = cal.date(byAdding: .day, value: 1, to: today), cal.isDate(anchor, inSameDayAs: t) {
      rel = j.str("tomorrow")
    }
    let date = fmt(lang, rel.isEmpty ? "EEEdMMMM" : "dMMMM").string(from: anchor)
    return capFirst(rel.isEmpty ? date : "\(rel), \(date)", lang)
  case 1:
    let end = cal.date(byAdding: .day, value: 6, to: weekStart) ?? weekStart
    let f = fmt(lang, "dMMM")
    return "\(f.string(from: weekStart)) – \(f.string(from: end))"
  case 2:
    return capFirst(fmt(lang, "LLLLyyyy").string(from: anchor), lang)
  default:
    return longDate(now, lang, short: false)
  }
}

private func tabLabels(_ j: [String: Any]) -> [String] {
  let tabs = (j["tabs"] as? [String]) ?? []
  let fallback = ["Day", "Week", "Month", NSLocalizedString("myday_label", comment: "")]
  return (0..<4).map { i in i < tabs.count && !tabs[i].isEmpty ? tabs[i] : fallback[i] }
}

/// «Календарь» на iOS 17: средний — день со стрелками; большой — вкладки,
/// как на Android.
@available(iOSApplicationExtension 17.0, *)
private struct CalendarNavView: View {
  let entry: JSONEntry
  let large: Bool

  var body: some View {
    GeometryReader { geo in
      if large {
        largeBody(geo.size)
      } else {
        mediumBody(geo.size)
      }
    }
  }

  @ViewBuilder
  private func mediumBody(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let lang = j.str("lang")
    let now = entry.date
    let today = Calendar.current.startOfDay(for: now)
    let day = entry.dayAnchor ?? today
    let m = Metrics(size.height)
    let evs = calEvents(j)
    let isToday = Calendar.current.isDate(day, inSameDayAs: today)
    let join = isToday && !j.flag("private") ? joinEvent(evs, now: now) : nil
    let avail: CGFloat = size.height - sum(headerH, gapH, join == nil ? 0 : joinH + gapH, cardPad * 2, 2)
    let tf = timeFmt(lang)
    let cols = dayColumns(evs, day: day, now: now, j: j, tf: tf, budgets: [avail], m: m)
    VStack(alignment: .leading, spacing: gapH) {
      CalHeader(title: periodTitle(mode: 0, anchor: day, weekStart: day, now: now, j: j, lang: lang),
                sub: (entry.myDay ?? [:]).str("weather"), arrows: true, prev: "dprev", next: "dnext",
                home: "dtoday", plus: "event?day=\(msText(day))", plusLabel: j.str("add"),
                away: !isToday, todayLabel: j.str("today"))
      if let jn = join {
        JoinButton(e: jn, label: j.str("joinLabel"), time: tf.string(from: jn.st))
      }
      CardColumns(cols: cols, m: m)
    }
  }

  @ViewBuilder
  private func largeBody(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let lang = j.str("lang")
    let cal = Calendar.current
    let now = entry.date
    let today = cal.startOfDay(for: now)
    let mode = entry.mode
    let anchor = entry.anchor ?? today
    let sel = entry.selected ?? (cal.isDate(anchor, equalTo: today, toGranularity: .month)
      ? today : (cal.dateInterval(of: .month, for: anchor)?.start ?? anchor))
    let m = Metrics(size.height)
    let evs = calEvents(j)
    let weekStart = cal.dateInterval(of: .weekOfYear, for: anchor)?.start ?? anchor
    let weekEnd = cal.date(byAdding: .day, value: 7, to: weekStart) ?? weekStart
    let showsToday = (mode == 0 && cal.isDate(anchor, inSameDayAs: today))
      || (mode == 1 && today >= weekStart && today < weekEnd) || mode == 3
    // «Сегодня» рядом со стрелками: показан не сегодняшний день, неделя или месяц.
    let away = !showsToday && !(mode == 2 && cal.isDate(anchor, equalTo: today, toGranularity: .month))
    let join = showsToday && !j.flag("private") ? joinEvent(evs, now: now) : nil
    let myDay = entry.myDay ?? [:]
    let line = mode == 3 ? [myDay.str("unread"), myDay.str("work")].filter { !$0.isEmpty }.joined(separator: "  ·  ") : ""
    // Месяц занимает почти всё место: «+» — в шапке, кнопок внизу нет.
    let addBar = mode != 2
    let createDay = mode == 0 ? anchor : (mode == 2 ? sel : today)
    let fixed: CGFloat = sum(headerH, gapH, tabsH, gapH, line.isEmpty ? 0 : footerH + gapH,
                             join == nil ? 0 : joinH + gapH, addBar ? addBarH + gapH : 0)
    let tf = timeFmt(lang)
    // Месяц: сетка 26 pt на неделю и под ней встречи выбранного дня, если
    // входит заголовок и строка; иначе — сетка на всю высоту.
    let gridH = monthGridHeight(anchor, cellH: 26)
    // Города с погодой — карточками сверху, если ниже остаётся место; иначе —
    // строкой под периодом.
    let wx = myDay.items("wx")
    let above: CGFloat = mode == 2 ? gridH + gapH : (mode == 1 ? stripH + gapH : m.row)
    let need: CGFloat = sum(above, cardPad * 2, 2, m.head, m.row)
    let wxShown = !wx.isEmpty && size.height - fixed - weatherH - gapH >= need
    let rest: CGFloat = size.height - fixed - (wxShown ? weatherH + gapH : 0)
    let listAvail: CGFloat = rest - sum(gridH, gapH, cardPad * 2, 2)
    let monthList = listAvail >= m.head + m.row
    let weeks: CGFloat = max(1, (gridH - 16) / 26)
    let cellH: CGFloat = monthList ? 26 : max(26, (rest - 16) / weeks)
    let cols = largeColumns(mode: mode, j: j, lang: lang, evs: evs, anchor: anchor, sel: sel, weekStart: weekStart,
                            today: today, now: now, tf: tf, m: m, rest: rest, listAvail: listAvail, myDay: entry.myDay)
    VStack(alignment: .leading, spacing: gapH) {
      if wxShown {
        HStack(spacing: gapH) {
          ForEach(0..<min(wx.count, 2), id: \.self) { i in WeatherCard(w: wx[i], now: now) }
        }
      }
      CalHeader(title: periodTitle(mode: mode, anchor: anchor, weekStart: weekStart, now: now, j: j, lang: lang),
                sub: wxShown ? "" : myDay.str("weather"), arrows: mode != 3, prev: "prev", next: "next", home: "today",
                plus: addBar ? "" : "event?day=\(msText(createDay))", plusLabel: j.str("add"),
                away: away, todayLabel: j.str("today"))
      CalTabs(mode: mode, labels: tabLabels(j))
      if !line.isEmpty {
        Text(line).font(.system(size: 12)).foregroundColor(cSub).lineLimit(1).frame(height: footerH)
      }
      if let jn = join {
        JoinButton(e: jn, label: j.str("joinLabel"), time: tf.string(from: jn.st))
      }
      if mode == 1 {
        WeekStrip(weekStart: weekStart, today: today, evs: evs, lang: lang, weekend: weekendDays(j),
                  label: j.str("weekShort").replacingOccurrences(of: "{n}", with: "\(isoWeek(weekStart))"),
                  tappable: true)
      }
      if mode == 2 {
        MonthGrid(anchor: anchor, today: today, sel: sel, evs: evs, lang: lang, weekend: weekendDays(j),
                  weekNums: j.flag("weekNums"), cellH: cellH, target: 2)
        if monthList {
          CardColumns(cols: cols, m: m)
        } else {
          Spacer(minLength: 0)
        }
      } else {
        CardColumns(cols: cols, m: m)
      }
      if addBar { AddBar(day: createDay, j: j) }
    }
  }

  private func largeColumns(mode: Int, j: [String: Any], lang: String, evs: [CalEv], anchor: Date, sel: Date,
                            weekStart: Date, today: Date, now: Date, tf: DateFormatter, m: Metrics,
                            rest: CGFloat, listAvail: CGFloat, myDay: [String: Any]?) -> [[Piece]] {
    let avail: CGFloat = rest - cardPad * 2 - 2
    switch mode {
    case 1:
      return weekColumns(evs, weekStart: weekStart, today: today, now: now, j: j, lang: lang, tf: tf,
                         budgets: [avail - stripH - gapH], m: m, tappable: true)
    case 2:
      // Заголовок выбранного дня (нажатие — вид «День») и его встречи.
      return dayColumns(evs, day: sel, now: now, j: j, tf: tf, budgets: [listAvail], m: m,
                        head: .head(dayHeadLabel(sel, today: today, j: j, lang: lang), sel))
    case 3:
      guard let md = myDay else { return [[.empty(emptyText(nil))]] }
      return sectionPieces(md, now: now, budgets: [avail], m: m, onlyFirst: false)
    default:
      return dayColumns(evs, day: anchor, now: now, j: j, tf: tf, budgets: [avail], m: m)
    }
  }
}

/// Список встреч из «items» по дням — маленький виджет и iOS 15–16.
private func agendaColumns(_ j: [String: Any], now: Date, small: Bool, budgets: [CGFloat], m: Metrics) -> [[Piece]] {
  let cal = Calendar.current
  let today = cal.startOfDay(for: now)
  let items = j.items("items").filter { $0.ms("end") > now }
  let fill = ColFill(budgets)
  if items.isEmpty {
    fill.add(.empty(emptyText(j)), m)
    return fill.cols
  }
  let df = fmt(j.str("lang"), "EEEdMMM")
  var prev: Date? = nil
  var shown = 0
  for (i, it) in items.enumerated() {
    let day = max(cal.startOfDay(for: it.ms("day")), today)
    // Маленький виджет: сегодняшние встречи — без заголовка дня.
    let needHead = prev != day && !(small && prev == nil && day == today)
    let lead: CGFloat = needHead ? m.head : (prev == nil ? 0 : 1)
    let reserve: CGFloat = i < items.count - 1 ? m.more : 0
    if fill.left < lead + m.row + reserve && shown > 0 { break }
    if needHead {
      fill.add(.head(dayLabel(day, j, df), nil), m)
    } else if prev != nil {
      fill.add(.divider, m)
    }
    fill.add(.row(RowModel(time: it.str("t"), allDay: it.flag("a"), title: it.str("s"),
                           bar: argb(it["c"] as? NSNumber), link: it.str("open"))), m)
    prev = day
    shown += 1
  }
  if shown < items.count { fill.add(.note(moreText(j, items.count - shown)), m) }
  return fill.cols
}

private struct CalendarAgendaView: View {
  let entry: JSONEntry
  let family: WidgetFamily

  var body: some View {
    GeometryReader { geo in
      content(geo.size)
    }
  }

  @ViewBuilder
  private func content(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let small = family == .systemSmall
    let m = Metrics(size.height)
    let lang = j.str("lang")
    let join = small || j.flag("private") ? nil : joinEvent(calEvents(j), now: entry.date)
    let avail: CGFloat = size.height - sum(headerH, gapH, join == nil ? 0 : joinH + gapH, cardPad * 2, 2)
    let cols: [[Piece]] = entry.json == nil
      ? [[Piece.empty(emptyText(nil))]]
      : agendaColumns(j, now: entry.date, small: small, budgets: [avail], m: m)
    let weather = (entry.myDay ?? [:]).str("weather")
    let date = longDate(entry.date, lang, short: true)
    VStack(alignment: .leading, spacing: gapH) {
      Header(title: j.str("title").isEmpty ? "Calendar" : j.str("title"),
             sub: small ? "" : (weather.isEmpty ? date : "\(date)  ·  \(weather)"),
             action: "event", actionIcon: "plus", actionLabel: j.str("add"))
      if let jn = join {
        JoinButton(e: jn, label: j.str("joinLabel"), time: timeFmt(lang).string(from: jn.st))
      }
      CardColumns(cols: cols, m: m)
    }
  }
}

struct CalendarView: View {
  let entry: JSONEntry
  @Environment(\.widgetFamily) var family

  var body: some View {
    calBody
      .widgetURL(ognLink(family == .systemLarge && entry.mode == 3 ? "myday" : "calendar"))
      .widgetBackground()
  }

  @ViewBuilder
  private var calBody: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      if family == .systemSmall || entry.json == nil {
        CalendarAgendaView(entry: entry, family: family)
      } else {
        CalendarNavView(entry: entry, large: family == .systemLarge)
      }
    } else {
      CalendarAgendaView(entry: entry, family: family)
    }
  }
}

struct CalendarWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissCalendar", provider: CalProvider()) {
      CalendarView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("cal_label", comment: ""))
    .description(NSLocalizedString("cal_desc", comment: ""))
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - «Заметки»

struct NotesView: View {
  let entry: JSONEntry
  @Environment(\.widgetFamily) var family

  var body: some View {
    GeometryReader { geo in
      content(geo.size)
    }
    .widgetURL(ognLink("notes"))
    .widgetBackground()
  }

  @ViewBuilder
  private func content(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let m = Metrics(size.height)
    let items = j.items("items")
    let rowH: CGFloat = m.level == 0 ? 36 : 42
    let avail: CGFloat = size.height - headerH - gapH - cardPad * 2
    let n = min(items.count, max(1, Int((avail + 1) / (rowH + 1))))
    VStack(alignment: .leading, spacing: gapH) {
      Header(title: j.str("title").isEmpty ? "Notes" : j.str("title"), badge: j.str("count"),
             action: "newnote", actionIcon: "plus", actionLabel: j.str("add"))
      Card {
        if entry.json == nil || items.isEmpty {
          PieceView(p: .empty(emptyText(entry.json)), m: m)
        }
        ForEach(Array(items.prefix(n).enumerated()), id: \.offset) { i, it in
          if i > 0 { RowDivider() }
          Link(destination: ognLink(it.str("open"))) {
            VStack(alignment: .leading, spacing: 1) {
              Text(it.str("s")).font(.system(size: m.title, weight: .semibold)).foregroundColor(cText).lineLimit(1)
              if !it.str("p").isEmpty {
                Text(it.str("p")).font(.system(size: 12)).foregroundColor(cSub).lineLimit(1)
              }
            }
            .frame(maxWidth: .infinity, minHeight: rowH, maxHeight: rowH, alignment: .leading)
            .contentShape(Rectangle())
          }
        }
      }
    }
  }
}

struct NotesWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissNotes", provider: JSONProvider(key: "widget_notes")) {
      NotesView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("notes_label", comment: ""))
    .description(NSLocalizedString("notes_desc", comment: ""))
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - «Задачи» (08.11.2026, план п. 8.4)

/// Открытые задачи всех ящиков: галочка «Выполнено» (iOS 17+), название и
/// срок (просроченный — цветом предупреждения), «+» — новая задача.
struct TasksView: View {
  let entry: JSONEntry
  @Environment(\.widgetFamily) var family

  var body: some View {
    GeometryReader { geo in
      content(geo.size)
    }
    .widgetURL(ognLink("tasks"))
    .widgetBackground()
  }

  @ViewBuilder
  private func content(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let m = Metrics(size.height)
    let items = j.items("items")
    let rowH: CGFloat = m.level == 0 ? 36 : 42
    let avail: CGFloat = size.height - headerH - gapH - cardPad * 2
    let n = min(items.count, max(1, Int((avail + 1) / (rowH + 1))))
    VStack(alignment: .leading, spacing: gapH) {
      Header(title: j.str("title").isEmpty ? "Tasks" : j.str("title"), badge: j.str("count"),
             action: "newtask", actionIcon: "plus", actionLabel: j.str("add"))
      Card {
        if entry.json == nil || items.isEmpty {
          PieceView(p: .empty(emptyText(entry.json)), m: m)
        }
        ForEach(Array(items.prefix(n).enumerated()), id: \.offset) { i, it in
          if i > 0 { RowDivider() }
          HStack(spacing: 6) {
            if !it.str("id").isEmpty && !it.str("acc").isEmpty {
              TaskDoneButton(taskId: it.str("id"), acc: it.str("acc"), label: j.str("done"))
            }
            Link(destination: ognLink(it.str("open"))) {
              VStack(alignment: .leading, spacing: 1) {
                Text(it.str("s")).font(.system(size: m.title, weight: .medium)).foregroundColor(cText).lineLimit(1)
                if !it.str("d").isEmpty {
                  Text(it.str("d")).font(.system(size: 12, weight: it.flag("od") ? .semibold : .regular))
                    .foregroundColor(it.flag("od") ? cWarn : cSub).lineLimit(1)
                }
              }
              .frame(maxWidth: .infinity, alignment: .leading)
              .contentShape(Rectangle())
            }
          }
          .frame(height: rowH)
        }
      }
    }
  }
}

struct TasksWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissTasks", provider: JSONProvider(key: "widget_tasks")) {
      TasksView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("tasks_label", comment: ""))
    .description(NSLocalizedString("tasks_desc", comment: ""))
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - «Почта: выбор» (08.11.2026, план п. 8.1, iOS 17+)

/// Вариант «Почты» для этого виджета: все, VIP, с флажком, «На контроле»
/// или один ящик. Список и подписи — от приложения (App Group,
/// widget_mail_filters), данные по варианту — widget_mail_f_<вариант>
/// (HomeWidgetService.mailKeyFor). Обычный виджет «Почта» по-прежнему
/// показывает то, что выбрано в настройках приложения.
@available(iOS 17.0, *)
struct MailFilterEntity: AppEntity {
  static let typeDisplayRepresentation: TypeDisplayRepresentation = "Mail"
  static let defaultQuery = MailFilterQuery()
  let id: String
  let title: String
  var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

@available(iOS 17.0, *)
struct MailFilterQuery: EntityQuery {
  func all() -> [MailFilterEntity] {
    guard let j = loadJSON("widget_mail_filters") else { return [] }
    return j.items("items").compactMap { it in
      let f = it.str("f")
      return f.isEmpty ? nil : MailFilterEntity(id: f, title: it.str("t").isEmpty ? f : it.str("t"))
    }
  }
  func entities(for identifiers: [String]) async throws -> [MailFilterEntity] {
    all().filter { identifiers.contains($0.id) }
  }
  func suggestedEntities() async throws -> [MailFilterEntity] { all() }
  func defaultResult() async -> MailFilterEntity? { all().first }
}

@available(iOS 17.0, *)
struct MailFilterIntent: WidgetConfigurationIntent {
  static let title: LocalizedStringResource = "mailpick_label"
  @Parameter(title: "mailpick_param") var filter: MailFilterEntity?
  init() {}
}

@available(iOS 17.0, *)
struct MailFilterProvider: AppIntentTimelineProvider {
  private func key(_ c: MailFilterIntent) -> String {
    guard let f = c.filter?.id, !f.isEmpty else { return "widget_mail" }
    return "widget_mail_f_" + f.replacingOccurrences(of: ":", with: "_")
  }
  private func json(_ c: MailFilterIntent) -> [String: Any]? { loadJSON(key(c)) ?? loadJSON("widget_mail") }

  func placeholder(in context: Context) -> JSONEntry { JSONEntry(date: Date(), json: nil) }

  func snapshot(for configuration: MailFilterIntent, in context: Context) async -> JSONEntry {
    JSONEntry(date: Date(), json: json(configuration))
  }

  func timeline(for configuration: MailFilterIntent, in context: Context) async -> Timeline<JSONEntry> {
    let now = Date()
    return Timeline(entries: [JSONEntry(date: now, json: json(configuration))],
                    policy: .after(now.addingTimeInterval(30 * 60)))
  }
}

@available(iOS 17.0, *)
struct MailPickWidget: Widget {
  var body: some WidgetConfiguration {
    AppIntentConfiguration(kind: "OgnelissMailPick", intent: MailFilterIntent.self, provider: MailFilterProvider()) {
      MailView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("mailpick_label", comment: ""))
    .description(NSLocalizedString("mailpick_desc", comment: ""))
    .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
  }
}

// MARK: - «Календарь: неделя» и «Календарь: месяц» (10.10.2026)
//
// Отдельные виджеты — для iOS 15–16 (вкладки «Календаря» — с iOS 17) и для
// тех, кому нужна только неделя или только месяц. Неделя и сетка месяца —
// с первого дня недели по настройкам телефона (Calendar.current), подписи —
// на языке приложения.

/// Обновление — в полночь (сменится «сегодня») или через 30 минут.
struct DayProvider: TimelineProvider {
  let key: String
  func placeholder(in context: Context) -> JSONEntry { JSONEntry(date: Date(), json: nil) }
  func getSnapshot(in context: Context, completion: @escaping (JSONEntry) -> Void) {
    completion(JSONEntry(date: Date(), json: loadJSON(key)))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<JSONEntry>) -> Void) {
    let now = Date()
    let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(24 * 3600))
    let next = min(midnight, now.addingTimeInterval(30 * 60))
    completion(Timeline(entries: [JSONEntry(date: now, json: loadJSON(key))], policy: .after(next)))
  }
}

struct CalendarWeekView: View {
  let entry: JSONEntry
  @Environment(\.widgetFamily) var family

  var body: some View {
    GeometryReader { geo in
      content(geo.size)
    }
    .widgetURL(ognLink("calendar"))
    .widgetBackground()
  }

  @ViewBuilder
  private func content(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let lang = j.str("lang")
    let cal = Calendar.current
    let now = entry.date
    let today = cal.startOfDay(for: now)
    let m = Metrics(size.height)
    let evs = calEvents(j)
    let weekStart = cal.dateInterval(of: .weekOfYear, for: today)?.start ?? today
    let avail: CGFloat = size.height - sum(headerH, gapH, stripH, gapH, cardPad * 2, 2)
    // Средний виджет низкий: встречи — когда входят заголовок дня и строка.
    let list = entry.json != nil && avail >= m.head + m.row
    let cols = list
      ? weekColumns(evs, weekStart: weekStart, today: today, now: now, j: j, lang: lang, tf: timeFmt(lang),
                    budgets: [avail], m: m, tappable: false)
      : [[Piece]]()
    VStack(alignment: .leading, spacing: gapH) {
      Header(title: j.str("title").isEmpty ? "Calendar" : j.str("title"),
             sub: periodTitle(mode: 1, anchor: today, weekStart: weekStart, now: now, j: j, lang: lang),
             action: "event", actionIcon: "plus", actionLabel: j.str("add"))
      WeekStrip(weekStart: weekStart, today: today, evs: evs, lang: lang, weekend: weekendDays(j),
                label: "", tappable: false)
      if entry.json == nil {
        Text(emptyText(nil)).font(.system(size: 13)).foregroundColor(cSub).lineLimit(2)
      } else if list {
        CardColumns(cols: cols, m: m)
      }
      Spacer(minLength: 0)
    }
  }
}

struct CalendarWeekWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissCalendarWeek", provider: DayProvider(key: "widget_calendar")) {
      CalendarWeekView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("calweek_label", comment: ""))
    .description(NSLocalizedString("calweek_desc", comment: ""))
    .supportedFamilies([.systemMedium, .systemLarge])
  }
}

// MARK: - Выбор дня в «Календарь: месяц» (1.7.0, iOS 17+)
//
// Как на Android: касание дня — его встречи под сеткой, стрелки — соседний
// месяц (от прошлого до третьего вперёд: столько встреч приложение кладёт
// виджету). Выбор хранится в App Group и через 6 часов сбрасывается на
// «сегодня» (как на Android). Кнопки внутри виджета iOS умеет с iOS 17
// (AppIntents); на iOS 15–16 виджет показывает текущий месяц и встречи
// сегодняшнего дня, касание открывает календарь приложения.

private let monthSelKey = "widget_month_sel"
private let monthAnchorKey = "widget_month_anchor"
private let monthAtKey = "widget_month_at"
private let monthStale: TimeInterval = 6 * 3600

/// Показанный месяц (его первое число) и выбранный день — сохранённые, если
/// не устарели.
private func monthState(now: Date) -> (anchor: Date, selected: Date) {
  let cal = Calendar.current
  let today = cal.startOfDay(for: now)
  let thisMonth = cal.dateInterval(of: .month, for: today)?.start ?? today
  let d = UserDefaults(suiteName: appGroup)
  let at = d?.double(forKey: monthAtKey) ?? 0
  guard at > 0, now.timeIntervalSince1970 - at < monthStale else { return (thisMonth, today) }
  let a = d?.double(forKey: monthAnchorKey) ?? 0
  let s = d?.double(forKey: monthSelKey) ?? 0
  var anchor = a > 0 ? Date(timeIntervalSince1970: a) : thisMonth
  // Не дальше данных: прошлый месяц … +2.
  if let lo = cal.date(byAdding: .month, value: -1, to: thisMonth),
     let hi = cal.date(byAdding: .month, value: 2, to: thisMonth) {
    anchor = min(max(anchor, lo), hi)
  }
  let sel = s > 0 ? Date(timeIntervalSince1970: s) : nil
  if let sel = sel, cal.isDate(sel, equalTo: anchor, toGranularity: .month) {
    return (anchor, cal.startOfDay(for: sel))
  }
  if cal.isDate(today, equalTo: anchor, toGranularity: .month) { return (anchor, today) }
  return (anchor, anchor)
}

private func saveMonthState(anchor: Date, selected: Date) {
  let d = UserDefaults(suiteName: appGroup)
  d?.set(anchor.timeIntervalSince1970, forKey: monthAnchorKey)
  d?.set(selected.timeIntervalSince1970, forKey: monthSelKey)
  d?.set(Date().timeIntervalSince1970, forKey: monthAtKey)
}

/// Касание дня в сетке месяца.
@available(iOS 17.0, *)
struct SelectMonthDayIntent: AppIntent {
  static let title: LocalizedStringResource = "Select day"
  static let isDiscoverable = false

  /// Начало дня, секунды с 1970 года.
  @Parameter(title: "Day") var day: Double

  init() {}
  init(day: Date) { self.day = day.timeIntervalSince1970 }

  func perform() async throws -> some IntentResult {
    let cal = Calendar.current
    let d = Date(timeIntervalSince1970: day)
    // День соседнего месяца (серые числа по краям сетки) — переход к нему.
    let anchor = cal.dateInterval(of: .month, for: d)?.start ?? d
    saveMonthState(anchor: anchor, selected: cal.startOfDay(for: d))
    return .result()
  }
}

/// Стрелки «‹ ›» — соседний месяц.
@available(iOS 17.0, *)
struct ShiftMonthIntent: AppIntent {
  static let title: LocalizedStringResource = "Change month"
  static let isDiscoverable = false

  @Parameter(title: "Months") var delta: Int

  init() {}
  init(delta: Int) { self.delta = delta }

  func perform() async throws -> some IntentResult {
    let cal = Calendar.current
    let now = Date()
    let current = monthState(now: now).anchor
    let next = cal.date(byAdding: .month, value: delta, to: current) ?? current
    let today = cal.startOfDay(for: now)
    // В текущем месяце — сегодня, в другом — первое число (как на Android).
    let sel = cal.isDate(today, equalTo: next, toGranularity: .month) ? today : next
    saveMonthState(anchor: next, selected: sel)
    return .result()
  }
}

/// «Сегодня» — текущий месяц и сегодняшний день (21.12.2026).
@available(iOS 17.0, *)
struct MonthTodayIntent: AppIntent {
  static let title: LocalizedStringResource = "Today"
  static let isDiscoverable = false

  init() {}

  func perform() async throws -> some IntentResult {
    let cal = Calendar.current
    let today = cal.startOfDay(for: Date())
    saveMonthState(anchor: cal.dateInterval(of: .month, for: today)?.start ?? today, selected: today)
    return .result()
  }
}

/// Лента «Календарь: месяц»: как [DayProvider] и выбранный день с месяцем.
struct MonthProvider: TimelineProvider {
  let key: String
  func placeholder(in context: Context) -> JSONEntry { JSONEntry(date: Date(), json: nil) }
  func getSnapshot(in context: Context, completion: @escaping (JSONEntry) -> Void) {
    completion(entry(Date()))
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<JSONEntry>) -> Void) {
    let now = Date()
    let midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(24 * 3600))
    let next = min(midnight, now.addingTimeInterval(30 * 60))
    completion(Timeline(entries: [entry(now)], policy: .after(next)))
  }
  private func entry(_ now: Date) -> JSONEntry {
    var e = JSONEntry(date: now, json: loadJSON(key))
    if #available(iOSApplicationExtension 17.0, *) {
      let st = monthState(now: now)
      e.anchor = st.anchor
      e.selected = st.selected
    }
    return e
  }
}

/// Заголовок месяца: на iOS 17 — со стрелками «‹ ›» (и «Сегодня», когда
/// показан другой месяц), раньше — обычный.
private struct MonthHeader: View {
  let title: String
  let sub: String
  let interactive: Bool
  let canBack: Bool
  let canFwd: Bool
  let plus: String
  let plusLabel: String
  var away = false
  var todayLabel = ""

  var body: some View {
    if #available(iOSApplicationExtension 17.0, *) {
      if interactive {
        HStack(spacing: 4) {
          HeaderText(title: title, sub: sub)
          Spacer(minLength: 4)
          if away && !todayLabel.isEmpty {
            Button(intent: MonthTodayIntent()) { TodayChip(label: todayLabel) }
              .buttonStyle(.plain)
          }
          arrow(-1, "chevron.left", canBack)
          arrow(1, "chevron.right", canFwd)
          RoundLink(target: plus, icon: "plus", label: plusLabel)
        }
        .frame(height: headerH)
      } else {
        Header(title: title, sub: sub, action: plus, actionIcon: "plus", actionLabel: plusLabel)
      }
    } else {
      Header(title: title, sub: sub, action: plus, actionIcon: "plus", actionLabel: plusLabel)
    }
  }

  @available(iOSApplicationExtension 17.0, *)
  private func arrow(_ delta: Int, _ icon: String, _ enabled: Bool) -> some View {
    Button(intent: ShiftMonthIntent(delta: delta)) {
      Image(systemName: icon).font(.system(size: 14, weight: .semibold))
        .foregroundColor(enabled ? cAccent : cMuted.opacity(0.35))
        .frame(width: 30, height: 30)
        .background(Circle().fill(cCard))
    }
    .buttonStyle(.plain)
    .disabled(!enabled)
  }
}

/// «Календарь: месяц» (1.6.49+95, как на Android): сетка месяца строками
/// постоянной высоты, сегодня — кружком акцента, под сеткой — встречи
/// выбранного дня. С 1.7.0 на iOS 17 и новее день выбирается касанием, а
/// месяц — стрелками; на iOS 15–16 — сегодняшний день, касание открывает
/// календарь приложения.
struct CalendarMonthView: View {
  let entry: JSONEntry

  var body: some View {
    GeometryReader { geo in
      content(geo.size)
    }
    .widgetURL(ognLink("calendar"))
    .widgetBackground()
  }

  @ViewBuilder
  private func content(_ size: CGSize) -> some View {
    let j = entry.json ?? [:]
    let lang = j.str("lang")
    let cal = Calendar.current
    let now = entry.date
    let today = cal.startOfDay(for: now)
    let evs = calEvents(j)
    let shown = entry.anchor ?? today
    let selDay = entry.selected ?? today
    let interactive = entry.anchor != nil
    let m = Metrics(size.height)
    let monthStart = cal.dateInterval(of: .month, for: shown)?.start ?? cal.startOfDay(for: shown)
    let thisMonth = cal.dateInterval(of: .month, for: now)?.start ?? now
    let canBack = interactive && monthStart > (cal.date(byAdding: .month, value: -1, to: thisMonth) ?? thisMonth)
    let canFwd = interactive && monthStart < (cal.date(byAdding: .month, value: 2, to: thisMonth) ?? thisMonth)
    let rest: CGFloat = size.height - headerH - gapH
    let gridH = monthGridHeight(shown, cellH: 28)
    let listAvail: CGFloat = rest - sum(gridH, gapH, cardPad * 2, 2)
    let cols = dayColumns(evs, day: selDay, now: now, j: j, tf: timeFmt(lang), budgets: [listAvail], m: m,
                          head: .head(dayHeadLabel(selDay, today: today, j: j, lang: lang), nil))
    VStack(alignment: .leading, spacing: gapH) {
      MonthHeader(title: capFirst(fmt(lang, "LLLLyyyy").string(from: shown), lang), sub: j.str("title"),
                  interactive: interactive, canBack: canBack, canFwd: canFwd,
                  plus: "event?day=\(msText(selDay))", plusLabel: j.str("add"),
                  away: monthStart != thisMonth, todayLabel: j.str("today"))
      MonthGrid(anchor: shown, today: today, sel: interactive ? selDay : nil, evs: evs, lang: lang,
                weekend: weekendDays(j), weekNums: j.flag("weekNums"), cellH: 28, target: interactive ? 1 : 0)
      if entry.json == nil {
        Text(emptyText(nil)).font(.system(size: 13)).foregroundColor(cSub).lineLimit(2)
      } else if listAvail >= m.head + m.row {
        // Встречи выбранного дня (без выбора — сегодняшнего) — под сеткой.
        CardColumns(cols: cols, m: m)
      }
      Spacer(minLength: 0)
    }
  }
}

struct CalendarMonthWidget: Widget {
  var body: some WidgetConfiguration {
    StaticConfiguration(kind: "OgnelissCalendarMonth", provider: MonthProvider(key: "widget_calendar")) {
      CalendarMonthView(entry: $0)
    }
    .configurationDisplayName(NSLocalizedString("calmonth_label", comment: ""))
    .description(NSLocalizedString("calmonth_desc", comment: ""))
    .supportedFamilies([.systemLarge])
  }
}

// MARK: - Набор

@main
struct OgnelissWidgets: WidgetBundle {
  var body: some Widget {
    MyDayWidget()
    MailWidget()
    if #available(iOSApplicationExtension 17.0, *) {
      MailPickWidget()
    }
    MailCountWidget()
    TasksWidget()
    CalendarWidget()
    CalendarWeekWidget()
    CalendarMonthWidget()
    NotesWidget()
  }
}

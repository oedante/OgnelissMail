import UserNotifications

/// Расширение уведомлений (этап В, C1). Сервер сигналов в режиме alert
/// присылает видимый push с mutable-content: iOS будит это расширение
/// (до 30 секунд, около 24 МБ памяти). Расширение само заходит в IMAP-ящики,
/// которые приложение разрешило проверять (ExtConfig), и показывает новые
/// письма отдельными местными уведомлениями — так же, как приложение.
///
/// Сам сигнал не показывается: обработчик получает пустое содержимое. Это
/// действует только с правом com.apple.developer.usernotifications.filtering
/// (выдаёт Apple по заявке); без него iOS показала бы текст сигнала, поэтому
/// режим alert включается сборкой (PUSH_WAKE_MODE=alert) только после
/// одобрения заявки. Подробно — README.md рядом.
final class NotificationService: UNNotificationServiceExtension {
  private var contentHandler: ((UNNotificationContent) -> Void)?
  private var task: Task<Void, Never>?
  private let lock = NSLock()
  private var delivered = false

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    self.contentHandler = contentHandler
    // Чужое уведомление (не сигнал проверки почты) — показать как есть.
    guard request.content.userInfo["w"] != nil else {
      deliver(request.content)
      return
    }
    // iOS даёт около 30 секунд; 24 — с запасом на показ уведомлений.
    let deadline = Date().addingTimeInterval(24)
    task = Task { [weak self] in
      await MailCheck.run(deadline: deadline)
      self?.deliver(UNNotificationContent())
    }
  }

  override func serviceExtensionTimeWillExpire() {
    task?.cancel()
    deliver(UNNotificationContent())
  }

  /// Обработчик вызывается ровно один раз.
  private func deliver(_ content: UNNotificationContent) {
    lock.lock()
    let first = !delivered
    delivered = true
    let handler = contentHandler
    lock.unlock()
    if first { handler?(content) }
  }
}

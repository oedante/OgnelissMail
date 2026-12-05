// lib/core/errors/error_text.dart
// Короткий понятный текст ошибки связи — без стека, типа исключения
// («Exception: …») и простыней. Общий для синхронизации (экран ящика,
// строка статуса) и «Ожидают отправки» (04.12.2026: в карточке письма было
// «Exception: EAS SendMail: HTTP 0 (письмо не отправлено)»).

import '../../l10n/app_localizations.dart';
import '../utils/text_safe.dart';

String shortErrorText(Object e, AppLocalizations l10n) {
  var t = '$e'.replaceFirst(RegExp(r'^(Exception|[A-Za-z]+Exception|[A-Za-z]+Error):\s*'), '');
  final l = t.toLowerCase();
  if (l.contains('failed host lookup') ||
      l.contains('no address associated') ||
      l.contains('unable to resolve host') ||
      l.contains('nodename nor servname')) {
    return l10n.tr('syncErrDns');
  }
  if (l.contains('connection refused')) return l10n.tr('syncErrRefused');
  if (l.contains('timed out') || l.contains('timeout')) return l10n.tr('syncErrTimeout');
  // Обрыв при установке защищённого соединения — не сертификат (журнал
  // пользователя 25.11.2026: на мобильном интернете сервер обрывал
  // соединение, а ящик показывал «ошибка сертификата сервера»).
  if (l.contains('certificate') || l.contains('cert_') || l.contains('сертифик')) return l10n.tr('syncErrCert');
  if (l.contains('handshake')) return l10n.tr('syncErrTlsDropped');
  // «HTTP 0» — ответа не было вовсе (ActiveSync: сеть оборвала запрос).
  if (l.contains('network is unreachable') ||
      l.contains('socketexception') ||
      RegExp(r'\bhttp 0\b').hasMatch(l) ||
      l.contains('нет ответа')) {
    return l10n.tr('syncErrNoLink');
  }
  t = t.split('\n').first;
  return t.length > 140 ? '${cutSafe(t, 140)}…' : t;
}

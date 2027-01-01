// lib/core/errors/error_text.dart
// Короткий понятный текст ошибки связи — без стека, типа исключения
// («Exception: …») и простыней. Общий для синхронизации (экран ящика,
// строка статуса) и «Ожидают отправки» (04.12.2026: в карточке письма было
// «Exception: EAS SendMail: HTTP 0 (письмо не отправлено)»).

import 'package:mail_engine/mail_engine.dart' show AddressNeedsUtf8, readableAddress;
import '../../l10n/app_localizations.dart';
import '../../services/security/cms/cms.dart' show CmsException;
import '../logging/app_logger.dart';
import '../utils/text_safe.dart';
import 'app_exceptions.dart';

/// То же для экрана (26.12.2026): человеку — коротко, полный текст — в
/// журнал: по нему поддержка и разбирается. Строится и при перерисовке
/// экрана, поэтому одна и та же ошибка подряд записывается один раз.
String shownErrorText(Object e, AppLocalizations l10n) {
  final full = '$e';
  if (full != _lastShown) {
    _lastShown = full;
    AppLogger.warning('Ошибка на экране: $full');
  }
  return shortErrorText(e, l10n);
}

String? _lastShown;

String shortErrorText(Object e, AppLocalizations l10n) {
  final known = knownErrorText(e, l10n);
  if (known != null) return known;
  final t = _bare(e).split('\n').first;
  return t.length > 140 ? '${cutSafe(t, 140)}…' : t;
}

String _bare(Object e) => '$e'.replaceFirst(RegExp(r'^(Exception|Bad state|Unsupported operation|[A-Za-z]+Exception|[A-Za-z]+Error):\s*'), '');

/// Причина словами; null — понятных слов для неё нет.
String? knownErrorText(Object e, AppLocalizations l10n) {
  // У своих ошибок текст уже человеческий и переведён.
  if (e is AppException) return e.localizedMessage(l10n);
  if ('$e'.contains('offline_queue_full')) return l10n.tr('offlineQueueFull');
  // Подпись или шифрование письма: что нужно сделать, а не «ошибка
  // сертификата сервера» (в тексте этих ошибок есть «certificate»).
  if (e is CmsException) {
    switch (e.code) {
      case 'needKey':
        return l10n.tr('smimeNeedCert');
      case 'noPeer':
        return l10n.tr('smimeNoPeer').replaceAll('{list}', e.message);
      case 'peerRequired':
        return l10n.tr('smimeNoPeerRequired').replaceAll('{list}', e.message);
    }
  }
  if (e is AddressNeedsUtf8) return l10n.tr('errAddressUtf8').replaceAll('{email}', readableAddress(e.email));
  // Тип исключения тоже говорит о причине: «TimeoutException after …».
  final l = '$e'.toLowerCase();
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
  return null;
}

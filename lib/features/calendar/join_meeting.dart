// lib/features/calendar/join_meeting.dart
// «Подключиться» — одно на все места (02.01.2027): карточка встречи, список,
// удержание, приглашение в письме, «Мой день». Ссылка приходит из приглашения
// — открывается только адрес сайта; не открылась — человек видит почему.

import 'package:url_launcher/url_launcher.dart';

import '../../l10n/app_localizations.dart';
import '../../services/calendar/meeting_link_service.dart';
import '../../widgets/common/inline_notice.dart' show showInlineError;

Future<void> joinMeeting(String link, AppLocalizations l10n) async {
  final uri = Uri.tryParse(link.trim());
  var ok = false;
  if (uri != null && (uri.isScheme('https') || uri.isScheme('http')) && uri.host.isNotEmpty) {
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {}
  }
  if (ok) return;
  showInlineError(l10n.tr('cannotOpenFile').replaceAll('{e}', link),
      log: 'ссылка встречи не открылась (${MeetingLinkService.platformOf(link) ?? 'другая площадка'})');
}

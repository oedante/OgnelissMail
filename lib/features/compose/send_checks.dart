// lib/features/compose/send_checks.dart
// О чём спросить перед отправкой письма: получатели и само письмо. Вынесено
// из редактора (A6, 01.01.2027) — правила проверяются тестами без экрана
// (test/unit/send_checks_test.dart).

import '../../core/theme/app_icons.dart';
import '../../data/models/account_model.dart';
import '../../data/models/email_model.dart';
import '../../l10n/app_localizations.dart';
import '../../services/mail/attachment_hint_service.dart';
import '../../services/mail/paste_cleaner.dart';
import 'widgets/recipients_check.dart';
import 'widgets/send_check.dart';

/// Порог «большого списка» для предупреждения о reply-all.
const manyRecipientsThreshold = 8;

/// Что проверить в получателях: группы рассылки, большой список, адреса вне
/// организации. [groups] — адреса групп (в нижнем регистре); [confirm] —
/// настройка «Проверять получателей»; [spoken] — адреса, продиктованные по
/// буквам и не найденные в контактах: распознаватель мог ослышаться;
/// [sizes] — сколько людей в группе, если это удалось узнать.
List<SendCheckItem> recipientChecks(
  AppLocalizations l10n, {
  required AccountModel? account,
  required List<EmailAddress> to,
  required List<EmailAddress> cc,
  required List<EmailAddress> bcc,
  required Set<String> groups,
  required bool confirm,
  Iterable<String> spoken = const [],
  Map<String, int> sizes = const {},
}) {
  String group(EmailAddress g) => switch (sizes[g.email.toLowerCase()]) {
        final n? => '${g.label} (${l10n.tr('groupMembersN').replaceAll('{n}', '$n')})',
        null => g.label,
      };
  // Группы рассылки: письмо уйдёт всем их участникам — одна строка в «Кому»
  // может означать сотни человек (раскрыть группу можно нажатием).
  final lists = [...to, ...cc].where((r) => groups.contains(r.email.toLowerCase())).toList();
  // Внешние адресаты — только у рабочего ящика (recipients_check.dart: та же
  // проверка у поручений). Защита от случайной отправки за пределы
  // организации и от «ответить всем» на сотню адресов.
  final all = [...to, ...cc, ...bcc];
  final external = confirm ? externalDomainsOf(account, [for (final r in all) r.email]) : const <String>{};
  final lines = [
    if (confirm && all.length >= manyRecipientsThreshold)
      l10n.tr('goesToNRecipients').replaceAll('{n}', '${all.length}'),
    if (external.isNotEmpty) externalRecipientsLine(external, l10n),
    if (confirm && spoken.isNotEmpty) l10n.tr('spokenAddressCheck').replaceAll('{emails}', spoken.join(', ')),
  ];
  return [
    if (lists.isNotEmpty)
      SendCheckItem(
        icon: AppIcons.groups,
        title: l10n.tr('groupSendTitle'),
        lines: [l10n.tr('groupSendBody').replaceAll('{groups}', lists.map(group).join(', '))],
      ),
    if (lines.isNotEmpty) SendCheckItem(icon: AppIcons.group, title: l10n.tr('checkRecipients'), lines: lines),
  ];
}

/// Что проверить в самом письме: размер и забытое вложение. [bodyText] —
/// текст без цитаты: иначе предупреждение о вложении было бы почти на каждый
/// ответ.
List<SendCheckItem> contentChecks(
  AppLocalizations l10n, {
  required String bodyHtml,
  required String bodyText,
  required bool hasAttachments,
}) {
  // Встроенные картинки (скриншот вставили прямо в письмо) раздувают тело:
  // base64 длиннее оригинала на треть, а серверы режут письма по общему
  // размеру. Решение оставляем за человеком.
  final bytes = PasteCleaner.bodyBytes(bodyHtml);
  return [
    if (bytes > PasteCleaner.warnBodyBytes)
      SendCheckItem(
        icon: AppIcons.photo_size_select_large,
        title: l10n.tr('largeBodyTitle'),
        lines: [
          l10n
              .tr('largeBodyBody')
              .replaceAll('{mb}', (bytes / 1048576).toStringAsFixed(1))
              .replaceAll('{n}', '${PasteCleaner.inlineImages(bodyHtml).count}'),
        ],
      ),
    // «Вы упомянули вложение, но не прикрепили файл» — типовая ошибка
    // деловой переписки.
    if (AttachmentHintService.shouldWarn(bodyText: bodyText, hasAttachments: hasAttachments))
      SendCheckItem(
        icon: AppIcons.attach_file,
        title: l10n.tr('attachmentMissingTitle'),
        lines: [l10n.tr('attachmentMissingBody')],
        offersAttach: true,
      ),
  ];
}

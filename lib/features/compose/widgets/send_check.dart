// lib/features/compose/widgets/send_check.dart
// «Проверьте письмо» — всё, что стоит проверить перед отправкой, одним окном
// (26.12.2026, решение владельца). Раньше вопросы шли друг за другом: группа
// рассылки, «Защита данных», получатели, размер, забытое вложение — до пяти
// окон, и последние нажимали не читая.

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/ui/app_dialog.dart';

/// Одно замечание к письму.
class SendCheckItem {
  final IconData icon;
  final String title;
  final List<String> lines;

  /// Забытое вложение: рядом — «Добавить вложение».
  final bool offersAttach;

  const SendCheckItem({
    required this.icon,
    required this.title,
    required this.lines,
    this.offersAttach = false,
  });
}

/// Что выбрал человек: отправлять, вернуться к письму или выбрать файл.
enum SendCheckAnswer { send, back, attach }

/// Окно с замечаниями [items]. Одно замечание — его собственный заголовок,
/// несколько — «Проверьте письмо» и список. [sendLabel] — подпись кнопки
/// отправки (по умолчанию «Всё равно отправить»). Касание мимо окна —
/// вернуться к письму. Без замечаний окна нет.
Future<SendCheckAnswer> showSendCheck(
  BuildContext context,
  List<SendCheckItem> items, {
  String? sendLabel,
}) async {
  if (items.isEmpty) return SendCheckAnswer.send;
  final l10n = AppLocalizations.of(context);
  final single = items.length == 1 ? items.first : null;
  final answer = await showAppDialog<SendCheckAnswer>(
    context: context,
    builder: (ctx) {
      final theme = Theme.of(ctx);
      final send = FilledButton(
        onPressed: () => Navigator.pop(ctx, SendCheckAnswer.send),
        child: Text(sendLabel ?? l10n.tr('sendAnyway')),
      );
      Widget attach() => TextButton(
            onPressed: () => Navigator.pop(ctx, SendCheckAnswer.attach),
            child: Text(l10n.tr('addAttachment')),
          );
      final warn = AppColors.accentOrangeText(ctx);
      return AlertDialog(
        icon: Icon(single?.icon ?? AppIcons.warning, color: warn),
        title: Text(single?.title ?? l10n.tr('checkMessageTitle')),
        // Несколько замечаний и крупный шрифт — длиннее экрана.
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: single != null
              ? [
                  for (final t in single.lines)
                    Padding(padding: const EdgeInsets.only(bottom: Space.xs), child: Text(t)),
                ]
              : [
                  for (final (i, item) in items.indexed)
                    Padding(
                      padding: EdgeInsets.only(top: i == 0 ? 0 : Space.l),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Icon(item.icon, size: 20, color: warn),
                        const SizedBox(width: Space.m),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(item.title, style: theme.textTheme.titleSmall),
                            for (final t in item.lines)
                              Padding(
                                padding: const EdgeInsets.only(top: Space.xxs),
                                child: Text(t, style: theme.textTheme.bodyMedium),
                              ),
                            if (item.offersAttach)
                              // Подпись кнопки — вровень с текстом замечания.
                              Transform.translate(
                                offset: Offset(Directionality.of(ctx) == TextDirection.rtl ? Space.m : -Space.m, 0),
                                child: attach(),
                              ),
                          ]),
                        ),
                      ]),
                    ),
                ],
        ),
        actions: [
          if (single?.offersAttach ?? false)
            attach()
          else
            TextButton(onPressed: () => Navigator.pop(ctx, SendCheckAnswer.back), child: Text(l10n.cancel)),
          send,
        ],
      );
    },
  );
  return answer ?? SendCheckAnswer.back;
}

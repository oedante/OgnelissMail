// lib/features/mail/widgets/mail_marks.dart
// Значки «На контроле» и «Позже» — одни для ленты, беседы и «Моего дня».
//
// С 27.12.2026 (решение владельца) состояния различаются рисунком, а не только
// цветом: «Ждём ответа» и «Нужно ответить» были одной закладкой, «Отложено» и
// «Вернулось» — одними часами; человек, который не различает цвета, видел
// одно и то же.

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../services/mail/control_service.dart' show ControlState;
import '../../../services/mail/later_service.dart' show LaterState;

abstract final class MailMarks {
  /// Песочные часы — ждём ответа, закладка — ответить самому, закладка с
  /// галочкой — исполнено.
  static IconData controlIcon(int state) => switch (state) {
        ControlState.done => AppIcons.bookmark_added,
        ControlState.awaitingReply => AppIcons.hourglass_empty,
        _ => AppIcons.bookmark,
      };

  static Color controlColor(BuildContext context, int state) => switch (state) {
        ControlState.done => AppColors.successText(context),
        ControlState.mustReply => AppColors.accentOrangeText(context),
        _ => Theme.of(context).colorScheme.primary,
      };

  /// Ключ подписи состояния.
  static String controlLabel(int state) => switch (state) {
        ControlState.done => 'controlDone',
        ControlState.awaitingReply => 'controlAwaiting',
        _ => 'controlMustReply',
      };

  /// Часы — отложено, звонящий колокольчик — письмо вернулось.
  static IconData laterIcon(int state) =>
      state == LaterState.returned ? AppIcons.notifications_active : AppIcons.watch_later;

  static Color laterColor(BuildContext context, int state) =>
      state == LaterState.returned ? AppColors.accentOrangeText(context) : AppColors.laterText(context);
}

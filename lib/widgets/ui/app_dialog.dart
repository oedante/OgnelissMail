// lib/widgets/ui/app_dialog.dart
// Окно с вопросом: обычный showDialog, но появляется и исчезает со «Скоростью
// анимаций» (docs/design/MOTION.md); «Без анимаций» — сразу.

import 'package:material_ui/material_ui.dart';

import '../../core/utils/motion.dart';

Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
  bool useRootNavigator = true,
  Color? barrierColor,
}) =>
    showDialog<T>(
      context: context,
      builder: builder,
      barrierDismissible: barrierDismissible,
      useRootNavigator: useRootNavigator,
      barrierColor: barrierColor,
      animationStyle: AnimationStyle(
        duration: Motion.ms(context, Motion.swap),
        reverseDuration: Motion.ms(context, Motion.press),
        curve: Motion.enter,
      ),
    );

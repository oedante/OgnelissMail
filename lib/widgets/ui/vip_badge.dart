// lib/widgets/ui/vip_badge.dart
// Звёздочка VIP на портрете, слева вверху (владелец 01.01.2027): в строке
// контакта остаются звонок и письмо, имени больше места. Добавить и убрать —
// удержанием строки и в карточке контакта.

import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../l10n/app_localizations.dart';

class VipBadge extends StatelessWidget {
  final bool vip;
  final Widget child;
  const VipBadge({super.key, required this.vip, required this.child});

  @override
  Widget build(BuildContext context) => !vip
      ? child
      : Stack(clipBehavior: Clip.none, children: [
          child,
          PositionedDirectional(
            top: -3,
            start: -3,
            child: Semantics(
              label: AppLocalizations.of(context).tr('vip'),
              child: Container(
                width: 18,
                height: 18,
                // Ободок цвета страницы: звёздочка видна и на светлом фото.
                decoration: BoxDecoration(color: Theme.of(context).colorScheme.surface, shape: BoxShape.circle),
                child: const Icon(AppIcons.star, size: 15, fill: 1, color: AppColors.brandAmber),
              ),
            ),
          ),
        ]);
}

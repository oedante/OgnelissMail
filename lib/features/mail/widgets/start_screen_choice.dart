// lib/features/mail/widgets/start_screen_choice.dart
// Выбор начального экрана карточками (01.12.2026, предложение владельца:
// «при первом открытии показать пользователю, что первым экраном можно
// выбрать „Мои аккаунты“, „Мой день“ или оставить почту»):
//  · в первой настройке (шаг 2, SetupMailboxScreen) — разделом;
//  · у тех, кто настроил приложение раньше и начальный экран не выбирал, —
//    один раз окном (maybeOfferStartScreen, после первой настройки).
// Тот же выбор — «Настройки → Список писем → Начальный экран».

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/app_sheet.dart';
import '../../settings/providers/settings_provider.dart';
import '../providers/start_screen.dart';

/// Путь к настройке: «Настройки → Список писем → Начальный экран».
String startScreenSettingPath(AppLocalizations l10n) =>
    '${l10n.tr('settings')} → ${l10n.tr('mailListSettings')} → ${l10n.tr('startScreen')}';

/// Окно выбора уже показано (или выбор сделан в первой настройке).
const startScreenOfferedKey = 'start_screen_offered_v1';

/// Один раз: окно выбора начального экрана — тем, кто его ещё не выбирал.
/// Выбрал сам в настройках — не спрашиваем. «Готово» с другим экраном —
/// сразу на него: видно, что выбрано.
Future<void> maybeOfferStartScreen(BuildContext context, SharedPreferences prefs) async {
  if (prefs.getBool(startScreenOfferedKey) ?? false) return;
  await prefs.setBool(startScreenOfferedKey, true);
  if (prefs.getString(StartScreenNotifier.prefKey) != null) return;
  if (!context.mounted) return;
  final go = await showAppSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _StartScreenSheet(),
  );
  if (go == true && context.mounted) {
    final route = ProviderScope.containerOf(context, listen: false).read(startRouteProvider);
    if (route != '/mail') GoRouter.of(context).go(route);
  }
}

class _StartScreenSheet extends StatelessWidget {
  const _StartScreenSheet();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(l10n.tr('startChoiceTitle'), style: theme.textTheme.titleLarge),
          const SizedBox(height: Space.xs),
          Text(l10n.tr('startChoiceHint').replaceAll('{path}', startScreenSettingPath(l10n)),
              style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.mutedText(context))),
          const SizedBox(height: Space.m),
          const StartScreenChoice(),
          const SizedBox(height: Space.m),
          FilledButton(
            key: const ValueKey('start_choice_done'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.tr('done')),
          ),
        ]),
      ),
    );
  }
}

/// Три карточки: почта, «Мой день» (если он включён в «Профиле»), «Мои
/// аккаунты». Нажатие — сразу выбор.
class StartScreenChoice extends ConsumerWidget {
  const StartScreenChoice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final myDayOn = ref.watch(settingsProvider.select((s) => s.myDay));
    final saved = ref.watch(startScreenProvider);
    final current = !myDayOn && saved == StartScreen.myDay ? StartScreen.mail : saved;
    final options = [
      (StartScreen.mail, AppIcons.mail, l10n.mail, l10n.tr('startChoiceMail')),
      if (myDayOn) (StartScreen.myDay, AppIcons.myDay, l10n.tr('myDay'), l10n.tr('startChoiceMyDay')),
      (StartScreen.board, AppIcons.dashboard, l10n.tr('boardTitle'), l10n.tr('startChoiceBoard')),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (value, icon, title, hint) in options)
        Padding(
          padding: const EdgeInsets.only(bottom: Space.s),
          child: _ChoiceCard(
            key: ValueKey('start_choice_${value.name}'),
            icon: icon,
            title: title,
            hint: hint,
            selected: current == value,
            onTap: () => ref.read(startScreenProvider.notifier).set(value),
          ),
        ),
    ]);
  }
}

class _ChoiceCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  const _ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? scheme.secondaryContainer : scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 2 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.m, vertical: Space.m),
            child: Row(children: [
              Icon(icon, color: selected ? scheme.primary : scheme.onSurfaceVariant),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: theme.textTheme.titleMedium),
                  Text(hint, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.mutedText(context))),
                ]),
              ),
              if (selected) Icon(AppIcons.check_circle, fill: 1, color: scheme.primary),
            ]),
          ),
        ),
      ),
    );
  }
}

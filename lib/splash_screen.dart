// lib/splash_screen.dart
// Экран запуска — с проверкой PIN-блокировки.
//
// 05.12.2026 (внешний аудит и решение владельца: «может и не нужна
// заставка?»): своей заставки больше нет. Раньше после системной (белый фон
// и знак) шла вторая — тёмная, с анимацией знака и не короче 1,8 с при
// каждом запуске. Теперь экран выглядит как системная заставка (белый фон,
// тот же знак, без анимации), поэтому переход незаметен, и ждёт только
// подготовку: ящики есть — сразу почта. Подготовка дольше секунды — под
// знаком индикатор. Ошибка — текст и «Повторить» (раньше через 2 с молча
// открывался вход, который с той же ошибкой тоже не работал).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/constants/exchange_feature.dart';
import 'core/logging/app_logger.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/theme_palette.dart' show ThemePalette;
import 'core/theme/tokens.dart';
import 'data/models/account_model.dart' show AccountType;
import 'data/providers/database_provider.dart';
import 'features/mail/providers/start_screen.dart';
import 'features/settings/providers/settings_provider.dart';
import 'l10n/app_localizations.dart';
import 'services/security/remote_wipe_tasks.dart';
import 'services/background/background_service.dart';
import 'services/security/pin_lock_service.dart';
import 'widgets/common/app_logo.dart';

/// Фон системной заставки: splash_background (Android) и LaunchBackground
/// (iPhone) — белый в светлой теме телефона, тёмный — в тёмной (2.7.23:
/// раньше на Android и здесь он был белым всегда, и при тёмной теме запуск
/// мигал белым — отзыв пользователя на форуме: «вспышка белым цветом, в
/// результате бьёт по глазам»). На Android 12+ системная заставка берёт тему
/// приложения (GraphicsMode.setNightMode) — тогда и platformBrightness она.
const launchBackground = Color(0xFFFFFFFF);
const launchBackgroundDark = Color(0xFF161A1E);

Color launchBackgroundFor(Brightness b) => b == Brightness.dark ? launchBackgroundDark : launchBackground;

class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> {
  /// Подготовка идёт дольше секунды — показать индикатор.
  bool _slow = false;
  bool _failed = false;
  Timer? _slowTimer;

  @override
  void initState() {
    super.initState();
    _start();
  }

  void _start() {
    _slowTimer?.cancel();
    _slowTimer = Timer(const Duration(seconds: 1), () {
      if (mounted) setState(() => _slow = true);
    });
    unawaited(_initAndNavigate());
  }

  void _retry() {
    setState(() {
      _failed = false;
      _slow = false;
    });
    _start();
  }

  Future<void> _initAndNavigate() async {
    try {
      try {
        final bgService = ref.read(backgroundServiceProvider);
        await bgService.initialize();
      } catch (e) {
        AppLogger.warning('Splash bg init: $e');
      }
      if (!mounted) return;

      final settings = ref.read(settingsProvider);
      // Аккаунты грузятся асинхронно — читаем напрямую из БД, чтобы не уйти
      // на /login преждевременно (пока провайдер ещё пуст).
      final db = ref.read(databaseProvider);
      final accountRows = await db.select(db.accounts).get();
      final hasAccounts = accountRows.any((r) =>
          !exchangeHidden(AccountType.values[r.type]) &&
          !RemoteWipeTasks.blocks(r.id, parentId: r.parentAccountId));
      if (!mounted) return;

      // Если есть подключённые аккаунты — сразу на почту.
      if (hasAccounts) {
        final pinState = ref.read(pinLockProvider);
        if (pinState.isPinSet) {
          ref.read(pinLockProvider.notifier).lock();
        }
        // Начальный экран (2.7.4): почта, «Мой день» или «Сводка ящиков».
        context.go(ref.read(startRouteProvider));
      } else if (!settings.licenseAccepted) {
        // Перед первой авторизацией — ознакомление с лицензионным соглашением.
        context.go('/license');
      } else {
        context.go('/login');
      }
    } catch (e) {
      AppLogger.error('Splash error', e);
      _slowTimer?.cancel();
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _slowTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final brightness = MediaQuery.platformBrightnessOf(context);
    final dark = brightness == Brightness.dark;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      child: Scaffold(
        backgroundColor: launchBackgroundFor(brightness),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const AppLogo(size: 112),
              const SizedBox(height: Space.xl),
              // Место под индикатор и ошибку — всегда, чтобы знак не прыгал.
              SizedBox(
                height: 120,
                child: _failed
                    ? _StartupFailed(onRetry: _retry)
                    : _slow
                        ? Align(
                            alignment: Alignment.topCenter,
                            child: SizedBox.square(
                              dimension: 24,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: dark ? ThemePalette.malachiteMint : ThemePalette.malachite),
                            ),
                          )
                        : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Запуск не удался: коротко и «Повторить». Тема — как у фона заставки
/// (светлая или тёмная по телефону), какая бы ни была выбрана в приложении.
class _StartupFailed extends StatelessWidget {
  const _StartupFailed({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    return Theme(
      data: dark ? AppTheme.darkTheme(scale) : AppTheme.lightTheme(scale),
      child: Builder(
        builder: (context) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: Space.xl),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(l10n.tr('startupFailed'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: dark ? null : AppColors.brandNavy)),
            const SizedBox(height: Space.l),
            FilledButton(onPressed: onRetry, child: Text(l10n.tr('retry'))),
          ]),
        ),
      ),
    );
  }
}

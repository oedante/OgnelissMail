// lib/features/mail/widgets/background_hint_strip.dart
// Строка вверху ленты на телефонах, где оболочка производителя останавливает
// свёрнутые приложения (Honor/Huawei, Xiaomi, OPPO/OnePlus/realme, vivo…):
// «Уведомления могут опаздывать · Настроить». По журналам 10.10.2026 на
// Honor приложение «замораживалось» на 10–30 минут даже со службой —
// пользователь не знал, что нужно разрешение в настройках телефона.
//
// Показывается один раз, пока не нажато «Настроить» или «✕»; снова — если
// приложение заметило заморозку (ForegroundSyncController.frozenRecently),
// но не чаще раза в 7 дней (отзыв на форуме: все разрешения выданы, а строка
// возвращалась после каждой заморозки). «✕» предлагает и «Больше не
// показывать».
// Состояние телефона читается после первого кадра, а решение «показывать»
// запоминается: на следующих запусках строка есть сразу, без появления
// «из ниоткуда».
//
// iPhone (1.6.40, жалобы тестировщиков 19.10.2026 «уведомления приходят с
// задержкой»): при выключенном «Обновлении контента» iOS не будит приложение
// в фоне вовсе — о письмах оно узнаёт только при открытии. Строка с тем же
// видом: «Уведомления — только при открытии · Включить».

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:permission_handler/permission_handler.dart' show openAppSettings;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/permissions/app_permissions.dart';
import '../../../core/platform/platform_diagnostics.dart';
import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../l10n/app_localizations.dart';
import '../../../services/background/foreground_sync_controller.dart';
import '../../../widgets/ui/action_sheet.dart';
import 'feed_strips.dart';

class BackgroundHintStrip extends ConsumerStatefulWidget {
  const BackgroundHintStrip({super.key});

  static const _dismissedKey = 'bg_hint_dismissed';
  static const _wantedKey = 'bg_hint_wanted';

  /// 1.6.44: уведомления выключены (разрешение или категория «Почта»).
  /// Закрытая строка возвращается через 3 дня, пока уведомления выключены:
  /// это главная причина «приложение перестало сообщать о почте».
  static const _notifOffKey = 'notif_hint_off';
  static const _notifDismissedAtKey = 'notif_hint_dismissed_at';

  /// Строка о фоне: когда закрыта и скрыта ли насовсем.
  static const _dismissedAtKey = 'bg_hint_dismissed_at';
  static const _neverKey = 'bg_hint_never';

  /// Для тестов: строка Android на компьютере.
  @visibleForTesting
  static bool? debugAndroid;

  /// Показать строку из-за замеченной заморозки. Выданные разрешения её не
  /// исключают (телефон всё равно останавливает приложение), и исправить это
  /// человеку часто нечем — поэтому напоминание редкое.
  static bool _frozenWanted(SharedPreferences p) {
    if (p.getBool(_neverKey) ?? false) return false;
    if (!ForegroundSyncController.frozenRecently(p)) return false;
    final at = p.getInt(_dismissedAtKey);
    return at == null ||
        DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)) >= const Duration(days: 7);
  }

  @override
  ConsumerState<BackgroundHintStrip> createState() => _BackgroundHintStripState();
}

class _BackgroundHintStripState extends ConsumerState<BackgroundHintStrip> with WidgetsBindingObserver {
  late bool _show;

  /// Что именно выключено: null — уведомления в порядке; иначе
  /// notificationsOff или mailChannelOff.
  BgIssue? _notif;

  bool get _android => BackgroundHintStrip.debugAndroid ?? (!kIsWeb && Platform.isAndroid);
  bool get _ios => !kIsWeb && Platform.isIOS;

  bool _notifDismissedRecently(SharedPreferences p) {
    final at = p.getInt(BackgroundHintStrip._notifDismissedAtKey);
    if (at == null) return false;
    return DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(at)) < const Duration(days: 3);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final p = ref.read(sharedPrefsProvider);
    // Уведомления выключены — строка сразу (по прошлой проверке), уточняется
    // после первого кадра и при каждом возврате в приложение.
    final off = p.getString(BackgroundHintStrip._notifOffKey);
    if ((_android || _ios) && off != null && !_notifDismissedRecently(p)) {
      _notif = BgIssue.values.where((i) => i.name == off).firstOrNull;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkNotifications());
    final dismissed = p.getBool(BackgroundHintStrip._dismissedKey) ?? false;
    if (_ios) {
      // iPhone: пока «Обновление контента» выключено — строка, пока её не
      // закрыли; проверяется при каждом запуске (включили — исчезает).
      _show = !dismissed && (p.getBool(BackgroundHintStrip._wantedKey) ?? false);
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
      return;
    }
    final frozen = BackgroundHintStrip._frozenWanted(p);
    _show = _android && (frozen || (!dismissed && (p.getBool(BackgroundHintStrip._wantedKey) ?? false)));
    if (_android && !dismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _check());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Вернулись из настроек телефона — уведомления могли включить.
    if (state == AppLifecycleState.resumed) unawaited(_checkNotifications());
  }

  /// Разрешены ли уведомления и включена ли категория «Почта».
  Future<void> _checkNotifications() async {
    if (!(_android || _ios)) return;
    final d = await PlatformDiagnostics.collect(light: true);
    if (d.isEmpty || !mounted) return;
    final issues = PlatformDiagnostics.issues(d);
    final off = issues.contains(BgIssue.notificationsOff)
        ? BgIssue.notificationsOff
        : issues.contains(BgIssue.mailChannelOff)
            ? BgIssue.mailChannelOff
            : null;
    final p = ref.read(sharedPrefsProvider);
    if (off == null) {
      await p.remove(BackgroundHintStrip._notifOffKey);
      await p.remove(BackgroundHintStrip._notifDismissedAtKey);
    } else {
      await p.setString(BackgroundHintStrip._notifOffKey, off.name);
    }
    if (!mounted) return;
    final shown = off != null && !_notifDismissedRecently(p) ? off : null;
    if (shown != _notif) setState(() => _notif = shown);
  }

  /// «Включить»: системный запрос (если ещё можно) или настройки телефона.
  Future<void> _fixNotifications() async {
    if (_notif == BgIssue.mailChannelOff) {
      if (!await PlatformDiagnostics.openNotificationSettings()) await openAppSettings();
      return;
    }
    if (!mounted) return;
    final ok = await AppPermissions.ensure(context, AppPermission.notifications);
    if (ok) await _checkNotifications();
  }

  Future<void> _dismissNotifications() async {
    final p = ref.read(sharedPrefsProvider);
    await p.setInt(BackgroundHintStrip._notifDismissedAtKey, DateTime.now().millisecondsSinceEpoch);
    if (mounted) setState(() => _notif = null);
  }

  /// Есть ли у телефона «оптимизатор» производителя или запрет фона.
  Future<void> _check() async {
    final d = await PlatformDiagnostics.collect(light: true);
    if (!mounted) return;
    final issues = PlatformDiagnostics.issues(d);
    // Оптимизатор производителя и приложение не исключено из экономии
    // батареи — или фоновая работа запрещена совсем.
    final wanted = _ios
        ? issues.contains(BgIssue.iosRefreshOff)
        : issues.contains(BgIssue.backgroundRestricted) ||
            (issues.contains(BgIssue.oemManager) && issues.contains(BgIssue.batteryOptimized));
    final p = ref.read(sharedPrefsProvider);
    await p.setBool(BackgroundHintStrip._wantedKey, wanted);
    final dismissed = p.getBool(BackgroundHintStrip._dismissedKey) ?? false;
    if (!mounted) return;
    // iPhone: «Обновление контента» включили — строка уходит сама.
    if (_ios && !wanted && _show) setState(() => _show = false);
    // Первый запуск: показываем сразу, как узнали; дальше — с первого кадра.
    if (wanted && !_show && !dismissed) setState(() => _show = true);
  }

  /// «✕» на Android: заморозка вернёт строку, поэтому — выбор, скрыть её
  /// сейчас или насовсем. На iPhone закрытая строка не возвращается и так.
  Future<void> _close() async {
    if (!_android) return _dismiss();
    final l10n = AppLocalizations.of(context);
    final never = await showActionSheet<bool>(context, title: l10n.tr('bgHintStrip'), items: [
      ActionSheetItem(icon: AppIcons.close, label: l10n.tr('trayHide'), value: false),
      ActionSheetItem(icon: AppIcons.notifications_off, label: l10n.tr('bgHintNever'), value: true),
    ]);
    if (never == null || !mounted) return;
    if (never) await ref.read(sharedPrefsProvider).setBool(BackgroundHintStrip._neverKey, true);
    await _dismiss();
  }

  Future<void> _dismiss({bool open = false}) async {
    final p = ref.read(sharedPrefsProvider);
    await p.setBool(BackgroundHintStrip._dismissedKey, true);
    await p.setInt(BackgroundHintStrip._dismissedAtKey, DateTime.now().millisecondsSinceEpoch);
    // Заморозку тоже считаем увиденной — строка вернётся при новой, но не
    // раньше чем через неделю.
    await ForegroundSyncController.clearFrozen(p);
    if (!mounted) return;
    setState(() => _show = false);
    if (open) unawaited(context.push('/settings/permissions'));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final notif = _notif;
    // Уведомления выключены — важнее всего: без них о письмах не узнать
    // вовсе, как бы ни работала фоновая проверка.
    if (notif != null) {
      return _strip(
        context,
        text: l10n.tr(notif == BgIssue.mailChannelOff ? 'mailChannelOffStrip' : 'notifOffStrip'),
        action: l10n.tr('bgHintEnable'),
        onAction: _fixNotifications,
        onClose: _dismissNotifications,
      );
    }
    if (!_show) return const SizedBox.shrink();
    return _strip(
      context,
      text: l10n.tr(_ios ? 'bgHintStripIos' : 'bgHintStrip'),
      action: l10n.tr('bgHintSetup'),
      onAction: () => _dismiss(open: true),
      onClose: _close,
    );
  }

  Widget _strip(BuildContext context,
      {required String text,
      required String action,
      required VoidCallback onAction,
      required VoidCallback onClose}) {
    return FeedStrip(
      icon: AppIcons.notifications_off,
      iconColor: AppColors.warningText(context),
      text: text,
      actionLabel: action,
      onAction: onAction,
      onClose: onClose,
    );
  }
}

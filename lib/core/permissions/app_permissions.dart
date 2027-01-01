// lib/core/permissions/app_permissions.dart
// Разрешения ОС: что приложение просит, зачем и когда.
//
// Правила:
//  · при запуске ничего не спрашиваем — системный диалог появляется только
//    в момент, когда функция действительно нужна (диктовка → микрофон,
//    выгрузка в календарь телефона → календарь и т.д.);
//  · перед системным диалогом — короткое пояснение «зачем», чтобы
//    пользователь не отказал по привычке;
//  · если разрешение отклонено навсегда, Android больше не покажет диалог —
//    предлагаем открыть настройки приложения;
//  · после входа в первый ящик один раз показываем экран «Разрешения»
//    (maybeShowSetup): все разрешения с пояснением и «Разрешить всё».
//    С 05.12.2026 (владелец: «пользователь получил сразу полностью
//    работающее надёжное приложение без необходимости разбираться в
//    настройках и переключателях; приложение должно запрашивать и получать
//    все разрешения») — запросы на этом экране идут сами, по очереди;
//    отложенное («Позже», отказ) предлагается ещё дважды, не чаще раза в
//    два дня, и только то, что приложение может проверить.
//    С 1.12.x (аудит устройств, просьба владельца 05.11.2026) — только то,
//    что нужно ЭТОМУ устройству, чтобы о письмах оно сообщало вовремя
//    (DeviceReadiness): уведомления, работа в фоне, экран оболочки
//    производителя, способ сигналов, точные напоминания; контакты и
//    календарь — если есть ящик, который пишет их в телефон (22.11.2026,
//    подтверждено 01.01.2027: почтовому приложению они нужны сразу).
//    Микрофон — при первой диктовке. Всё уже в порядке — шага нет.
//
// Все разрешения с состоянием и кнопками — экран «Настройки → Синхронизация и
// фон → Разрешения».

import 'dart:io' show Platform;
import '../theme/app_icons.dart';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logging/app_logger.dart';
import '../platform/device_readiness.dart';
import '../platform/platform_diagnostics.dart';
import '../../l10n/app_localizations.dart';
import '../../services/push/push_wake_service.dart' show PushWakeService, pushWakeServiceProvider;
import '../../services/device/phone_mirror_service.dart' show PhoneMirrorService, phoneMirrorProvider;
import '../../widgets/ui/app_dialog.dart';

enum AppPermission {
  notifications,
  contacts,
  calendar,
  exactAlarms,
  battery,

  /// Диктовка письма — только когда её начинают (27.12.2026).
  microphone,
}

/// Состояние для экрана разрешений.
enum AppPermissionState { granted, denied, blocked, notApplicable }

class AppPermissionInfo {
  final AppPermission id;
  final IconData icon;
  final String titleKey;
  final String purposeKey;

  /// Особый доступ: Android открывает отдельный экран настроек, а не диалог.
  final bool special;

  const AppPermissionInfo(this.id, this.icon, this.titleKey, this.purposeKey,
      {this.special = false});
}

class AppPermissions {
  AppPermissions._();

  static const all = <AppPermissionInfo>[
    AppPermissionInfo(AppPermission.notifications, AppIcons.notifications,
        'permNotifications', 'permNotificationsWhy'),
    AppPermissionInfo(AppPermission.contacts, AppIcons.contacts,
        'permContacts', 'permContactsWhy'),
    AppPermissionInfo(AppPermission.calendar, AppIcons.event,
        'permCalendar', 'permCalendarWhy'),
    AppPermissionInfo(AppPermission.exactAlarms, AppIcons.alarm,
        'permExactAlarms', 'permExactAlarmsWhy', special: true),
    AppPermissionInfo(AppPermission.battery, AppIcons.battery_saver,
        'permBattery', 'permBatteryWhy', special: true),
    AppPermissionInfo(AppPermission.microphone, AppIcons.mic, 'permMicrophone', 'permMicrophoneWhy'),
  ];

  static AppPermissionInfo info(AppPermission p) => all.firstWhere((i) => i.id == p);

  /// Шаг первой настройки (1.12.x): разрешения, без которых о письмах и
  /// встречах устройство вовремя не сообщит. С 2.7.0 (замечание владельца
  /// 22.11.2026: «он ожидает, что приложение будет настроено и сразу будет
  /// работать») — и контакты с календарём: ящики пишут их в телефон по
  /// умолчанию. Спрашиваются, только если есть такой ящик ([wanted]).
  static const setup = {
    AppPermission.notifications,
    AppPermission.contacts,
    AppPermission.calendar,
    AppPermission.exactAlarms,
    AppPermission.battery,
  };

  /// Разрешение нужно этому устройству сейчас: контакты и календарь — если
  /// есть ящик, который пишет их в телефон (не Google, не iCloud на iPhone).
  static bool wanted(AppPermission p, PhoneMirrorService mirror) => switch (p) {
        AppPermission.contacts => mirror.wantsContacts,
        AppPermission.calendar => mirror.wantsCalendar,
        _ => true,
      };

  /// [setup] без ненужного этому устройству.
  static Set<AppPermission> setupFor(PhoneMirrorService mirror) =>
      {for (final p in setup) if (wanted(p, mirror)) p};

  /// Разрешения ОС есть только на мобильных платформах.
  static bool get supported => debugSupportedOverride ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  /// Для тестов: считать, что разрешения ОС есть (запросы — через канал
  /// permission_handler, его подменяет тест).
  @visibleForTesting
  static bool? debugSupportedOverride;

  static Permission? _os(AppPermission p) {
    switch (p) {
      case AppPermission.notifications:
        return Permission.notification;
      case AppPermission.contacts:
        return Permission.contacts;
      case AppPermission.calendar:
        return Permission.calendarFullAccess;
      case AppPermission.exactAlarms:
        return Platform.isAndroid ? Permission.scheduleExactAlarm : null;
      case AppPermission.battery:
        return null; // не разрешение, а системный список — см. _battery*
      case AppPermission.microphone:
        // iPhone спрашивает микрофон и распознавание речи вместе, перед
        // первой диктовкой (SpeechInputPlugin).
        return Platform.isAndroid ? Permission.microphone : null;
    }
  }

  static const _fgChannel = MethodChannel('ogneliss/foreground_sync');

  /// Работа в фоне без ограничений — не разрешение, а исключение из
  /// оптимизации батареи. Прямой запрос (REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
  /// Google Play почтовым клиентам не разрешает, поэтому открываем системный
  /// список, где пользователь выбирает приложение сам.
  static Future<AppPermissionState> _batteryState() async {
    try {
      final ok = await _fgChannel.invokeMethod<bool>('batteryUnrestricted');
      return ok == true ? AppPermissionState.granted : AppPermissionState.denied;
    } catch (_) {
      return AppPermissionState.notApplicable;
    }
  }

  static Future<AppPermissionState> state(AppPermission p) async {
    if (!supported) return AppPermissionState.notApplicable;
    if (p == AppPermission.battery) {
      if (!Platform.isAndroid) return AppPermissionState.notApplicable;
      return _batteryState();
    }
    final os = _os(p);
    if (os == null) return AppPermissionState.notApplicable;
    try {
      final s = await os.status;
      if (s.isGranted || s.isLimited || s.isProvisional) return AppPermissionState.granted;
      if (s.isPermanentlyDenied || s.isRestricted) return AppPermissionState.blocked;
      return AppPermissionState.denied;
    } catch (e) {
      AppLogger.warning('Разрешение $p: статус недоступен ($e)');
      return AppPermissionState.notApplicable;
    }
  }

  /// Получить разрешение перед использованием функции. true — можно работать.
  /// [explain] — показать пояснение перед системным диалогом.
  static Future<bool> ensure(BuildContext context, AppPermission p,
      {bool explain = true}) async {
    if (!supported) return true;
    if (p == AppPermission.battery) return _ensureBattery(context);
    final os = _os(p);
    if (os == null) return true;
    final st = await state(p);
    if (st == AppPermissionState.granted || st == AppPermissionState.notApplicable) {
      return true;
    }
    if (!context.mounted) return false;
    final l10n = AppLocalizations.of(context);
    final inf = info(p);

    if (st == AppPermissionState.blocked && !inf.special) {
      // Android больше не покажет системный диалог — только настройки.
      final go = await _dialog(context,
          icon: inf.icon,
          title: l10n.tr(inf.titleKey),
          body: '${l10n.tr(inf.purposeKey)}\n\n${l10n.tr('permBlockedHint')}',
          ok: l10n.tr('permOpenSettings'),
          cancel: l10n.tr('permNotNow'));
      if (go) await openAppSettings();
      return false;
    }

    if (explain) {
      final go = await _dialog(context,
          icon: inf.icon,
          title: l10n.tr(inf.titleKey),
          body: l10n.tr(inf.purposeKey),
          ok: l10n.tr(inf.special ? 'permOpenSettings' : 'permAllow'),
          cancel: l10n.tr('permNotNow'));
      if (!go) return false;
    }
    try {
      final s = await os.request();
      AppLogger.info('Разрешение $p: ${s.isGranted ? 'разрешено' : 'не разрешено ($s)'}');
      return s.isGranted || s.isLimited;
    } catch (e) {
      AppLogger.warning('Запрос разрешения $p: $e');
      return false;
    }
  }

  static Future<bool> _ensureBattery(BuildContext context) async {
    final st = await _batteryState();
    if (st != AppPermissionState.denied) return true;
    if (!context.mounted) return false;
    final l10n = AppLocalizations.of(context);
    final inf = info(AppPermission.battery);
    final go = await _dialog(context,
        icon: inf.icon,
        title: l10n.tr(inf.titleKey),
        body: '${l10n.tr(inf.purposeKey)}\n\n${l10n.tr('permBatteryHow')}',
        ok: l10n.tr('permOpenSettings'),
        cancel: l10n.tr('permNotNow'));
    if (!go) return false;
    try {
      await _fgChannel.invokeMethod('openBatterySettings');
    } catch (e) {
      AppLogger.warning('Настройки батареи: $e');
    }
    return false; // результат станет известен после возврата из настроек
  }

  // v2 (1.6.12): новая настройка из двух шагов — показать один раз и тем,
  // кто видел прежнюю.
  static const _setupShownKey = 'perm_setup_shown_v2';

  /// Контакты и календарь спрошены у тех, кто настроил приложение до 2.7.0.
  static const _mirrorAskedKey = 'perm_mirror_asked_v1';

  /// Когда разрешения предлагались последний раз (мс) и сколько раз — снова
  /// (05.12.2026).
  static const setupAtKey = 'perm_setup_at_ms';
  static const reofferCountKey = 'perm_setup_reoffer_n';

  /// «Позже» — не «никогда», но и не надоедать: ещё два раза, не чаще раза
  /// в два дня.
  static const reofferMax = 2;
  static const reofferGap = Duration(days: 2);

  /// Пора ли снова предложить разрешения (чего не хватает — отдельно).
  static bool reofferDue({required int count, required int? lastMs, required DateTime now}) =>
      count < reofferMax && lastMs != null && now.millisecondsSinceEpoch - lastMs >= reofferGap.inMilliseconds;

  /// Чего-то не хватает для полноценной работы. [again] — повторное
  /// предложение: только то, что можно спросить снова (не «запрещено
  /// навсегда» — это выбор человека) и проверить (экран оболочки
  /// производителя проверить нельзя — он открывался в первый раз).
  static Future<bool> _missing(BuildContext context, PhoneMirrorService mirror, {bool again = false}) async {
    for (final p in setupFor(mirror)) {
      final st = await state(p);
      if (st == AppPermissionState.denied || (!again && st == AppPermissionState.blocked)) return true;
    }
    if (!context.mounted) return false;
    final steps = await readiness(context);
    if (!again) return DeviceReadiness.needsAction(steps);
    // Уведомления (и канал «Почта») выключены в системе — тоже выбор
    // человека; не выданное разрешение уже проверено выше.
    const askAgain = {
      ReadyStep.backgroundRestricted,
      ReadyStep.battery,
      ReadyStep.exactAlarms,
      ReadyStep.iosRefresh,
      ReadyStep.chooseSignals,
    };
    return steps.any(askAgain.contains);
  }

  /// Снова предложить разрешения тем, кто отложил первую настройку.
  /// true — экран открыт.
  static Future<bool> _maybeReoffer(BuildContext context, SharedPreferences prefs) async {
    if (!supported) return false;
    final now = DateTime.now();
    final last = prefs.getInt(setupAtKey);
    if (last == null) {
      // Первая настройка была до 05.12.2026 — отсчёт с этого запуска.
      await prefs.setInt(setupAtKey, now.millisecondsSinceEpoch);
      return false;
    }
    final count = prefs.getInt(reofferCountKey) ?? 0;
    if (!reofferDue(count: count, lastMs: last, now: now) || !context.mounted) return false;
    final mirror = ProviderScope.containerOf(context, listen: false).read(phoneMirrorProvider);
    final missing = await _missing(context, mirror, again: true);
    // Проверено — следующая проверка не раньше чем через два дня.
    await prefs.setInt(setupAtKey, now.millisecondsSinceEpoch);
    if (!missing || !context.mounted) return false;
    await prefs.setInt(reofferCountKey, count + 1);
    AppLogger.info('Разрешения: снова предлагаем первую настройку (${count + 1} из $reofferMax)');
    if (!context.mounted) return false;
    await GoRouter.of(context).push('/settings/permissions?setup=1&again=1');
    return true;
  }

  /// Один раз после обновления до 2.7.0: контакты и встречи ящиков теперь
  /// пишутся в телефон сами — спросить разрешения с пояснением (не
  /// «запрещено навсегда» и не выданные — молча). Ящики ещё не загружены —
  /// в следующий раз.
  static Future<void> _maybeAskPhoneMirror(BuildContext context, SharedPreferences prefs) async {
    if (!supported || (prefs.getBool(_mirrorAskedKey) ?? false)) return;
    final mirror = ProviderScope.containerOf(context, listen: false).read(phoneMirrorProvider);
    if (!mirror.accountsLoaded) return;
    await prefs.setBool(_mirrorAskedKey, true);
    final ask = [
      if (mirror.wantsContacts && await state(AppPermission.contacts) == AppPermissionState.denied)
        AppPermission.contacts,
      if (mirror.wantsCalendar && await state(AppPermission.calendar) == AppPermissionState.denied)
        AppPermission.calendar,
    ];
    var granted = false;
    for (final p in ask) {
      if (!context.mounted) return;
      granted = await ensure(context, p) || granted;
    }
    if (granted) await mirror.syncAll(force: true);
  }

  /// Один раз — сразу после входа в первый ящик (до этого приложению нечего
  /// синхронизировать и не о чем напоминать): экран «Разрешения» со всеми
  /// разрешениями, пояснением к каждому и кнопкой «Разрешить всё».
  /// Повторно — из «Настройки → Разрешения». Администратора устройства этот
  /// экран показывает, только если его требует политика ящика Exchange.
  ///
  /// 1.6.12: настройка идёт до конца всегда — после разрешений (если чего-то
  /// не хватает) шаг 2: календарь и контакты в телефоне, папки для
  /// синхронизации (/setup/mailbox). На компьютере — только шаг 2.
  ///
  /// [afterSetup] — разовые предложения тем, кто настроил приложение раньше
  /// (2.7.8: выбор начального экрана); в первой настройке они — её разделы.
  static Future<void> maybeShowSetup(BuildContext context,
      {Future<void> Function(SharedPreferences prefs)? afterSetup}) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_setupShownKey) ?? false) {
      // Первая настройка была до 2.7.0 — контакты и календарь не спрашивались.
      if (context.mounted) await _maybeAskPhoneMirror(context, prefs);
      // Что-то отложено — предложить снова (05.12.2026).
      if (context.mounted && await _maybeReoffer(context, prefs)) return;
      if (afterSetup != null && context.mounted) await afterSetup(prefs);
      return;
    }
    if (!context.mounted) return;
    final mirror = ProviderScope.containerOf(context, listen: false).read(phoneMirrorProvider);
    await prefs.setBool(_mirrorAskedKey, true);
    // Разрешения и остальное, что нужно устройству (1.12.x): «Батарея →
    // Ограничено», оболочка производителя, выбор распространителя UnifiedPush.
    final missing = supported && context.mounted && await _missing(context, mirror);
    await prefs.setBool(_setupShownKey, true);
    await prefs.setInt(setupAtKey, DateTime.now().millisecondsSinceEpoch);
    if (!context.mounted) return;
    await GoRouter.of(context).push(missing ? '/settings/permissions?setup=1' : '/setup/mailbox');
  }

  /// Что нужно этому устройству (DeviceReadiness): состояние системы и
  /// способ сигналов сервера.
  static Future<List<ReadyStep>> readiness(BuildContext context) async {
    if (!supported) return const [];
    final container = ProviderScope.containerOf(context, listen: false);
    final diag = await PlatformDiagnostics.collect(light: true);
    var signal = SignalChannel.off;
    if (PushWakeService.supported) {
      try {
        signal = await container.read(pushWakeServiceProvider).signalChannel();
      } catch (_) {}
    }
    return DeviceReadiness.steps(diag, ios: Platform.isIOS, signal: signal);
  }

  /// «Разрешить всё»: системные диалоги подряд (уведомления, контакты,
  /// календарь) — пояснения уже на экране. Особый доступ (точные будильники,
  /// работа в фоне) открывает отдельные экраны Android — по кнопкам.
  /// [only] — только эти (шаг первой настройки, 1.12.x).
  static Future<void> requestAllDialogs(BuildContext context, {Set<AppPermission>? only}) async {
    for (final i in all.where((i) => !i.special && (only == null || only.contains(i.id)))) {
      if (!context.mounted) return;
      if (await state(i.id) == AppPermissionState.denied && context.mounted) {
        await ensure(context, i.id, explain: false);
      }
    }
  }

  static Future<bool> _dialog(BuildContext context,
      {required IconData icon,
      required String title,
      required String body,
      required String ok,
      required String cancel}) async {
    final r = await showAppDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(icon),
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
        ],
      ),
    );
    return r ?? false;
  }
}

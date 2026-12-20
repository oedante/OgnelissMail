// lib/widgets/navigation/main_shell.dart
// Финальный shell:
// - PIN-блокировка (overlay)
// - Keyboard shortcuts (desktop)
// - Focus mode indicator
// - Adaptive: phone=BottomNav, tablet и desktop=узкий Rail с подписями
// - Attachment hub в FAB
// - Sync progress

import '../../features/mail/providers/mail_open_cache.dart';
import '../../features/mail/widgets/mail_html_view.dart' show MailWebViewPool;
import '../../features/compose/minimized_compose.dart';
import '../../features/compose/widgets/mail_editor.dart' show MailEditorPool;
import '../../services/notifications/ios_notify_extension.dart';
import '../../services/sync/offline_store_service.dart';
import '../../services/notifications/email_reminder_service.dart';
import '../../services/mail/auto_reply_status.dart';
import '../../features/mail/widgets/auto_reply_strip.dart' show AutoReplyBadge;
import '../../core/platform/orientation_policy.dart';
import '../../core/utils/text_safe.dart';
import '../../services/notifications/notification_service.dart' show notificationServiceProvider;
import '../../services/notifications/notification_router.dart';
import '../../services/calendar/quick_create_service.dart' show quickCreateProvider;
import '../../core/theme/app_icons.dart';
import 'app_bottom_bar.dart';
import 'system_strip.dart';
import 'panel_requests.dart';
import '../ui/action_sheet.dart';
import '../common/peek_card.dart';
import '../common/hero_email_transition.dart' show HeroEmailAvatar;
import '../../features/settings/providers/account_groups_provider.dart' show activeGroupIdProvider, accountGroupsProvider;
import '../../features/tasks/widgets/quick_task_sheet.dart' show showQuickTaskSheet;
import '../../features/assignments/assign_sheet.dart' show showAssignSheet;
import '../../features/calendar/screens/calendar_screen.dart' show CalendarScreen;
import 'dart:io';
import '../../features/settings/providers/feature_flags_provider.dart';
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/tokens.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:badges/badges.dart' as badges;

import '../../l10n/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../services/accounts/account_labels.dart' show accountLabelsProvider;
import '../../features/mail/providers/mail_providers.dart';
import '../../features/mail/providers/drawer_prefs.dart' show BarItem, PhoneBarNotifier, barIslandProvider, phoneBarProvider;
import '../../features/mail/providers/start_screen.dart' show startRouteProvider;
import 'phone_bar.dart';
import 'section_nav.dart';
import '../../features/settings/providers/settings_provider.dart';
import '../../services/security/pin_lock_service.dart';
import '../../services/maintenance/maintenance_service.dart';
import '../../services/mail/focus_mode_service.dart';
import '../../services/background/background_service.dart';
import '../../services/background/foreground_sync_controller.dart';
import '../../services/notifications/notification_action_handler.dart';
import '../common/calendar_day_icon.dart';
import '../common/error_banner.dart';
import '../common/keyboard_shortcuts.dart';
import '../../services/background/background_journal.dart';
import '../../core/logging/app_logger.dart';
import '../../core/permissions/app_permissions.dart';
import '../../services/notifications/reminder_scheduler_service.dart';
import '../../services/archive/archive_runner.dart' show archiveRunnerProvider;
import '../common/account_avatar.dart';

class MainShell extends ConsumerStatefulWidget {
  final Widget child;
  const MainShell({super.key, required this.child});

  /// Фон корневого экрана раздела — им окрашена системная полоса под
  /// панелью-островом.
  /// Лента писем и контакты — на заливке списка, остальные разделы — на
  /// фоне экрана (их Scaffold — без своего цвета).
  static Color rootBackground(BuildContext context, String path) => switch (path) {
        '/mail' || '/contacts' => AppColors.listFill(context),
        _ => Theme.of(context).scaffoldBackgroundColor,
      };

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> with WidgetsBindingObserver {
  int _currentIndex = 0;
  /// Активные маршруты с учётом флага видимости «Задач» (хвост, поэтому его
  /// скрытие не сдвигает индексы Mail/Calendar/Contacts).
  List<String> _activeRoutes() {
    final f = ref.read(featureFlagsProvider);
    return [
      '/mail', '/calendar', '/contacts',
      if (f.showTasksTab) '/tasks',
    ];
  }

  @override
  void initState() {
    super.initState();
    NotificationRouter.shellMounted();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_recheckExactAlarms()); // исходное состояние для сравнения при возврате
    // Приложение открыли нажатием на уведомление — переход к письму, встрече
    // или задаче, когда главный экран уже на месте.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(notificationRouterProvider).consumePending();
      // Запуск — приложение на экране (resumed при запуске не приходит).
      if (mounted) IosNotifyExtension.setForeground(true, ref.read);
    });
    // Значок на рабочем столе («пришли письма») — сброшен при открытии.
    // Чуть позже: сначала приложение разберёт нажатое уведомление.
    Future<void>.delayed(const Duration(seconds: 1), () {
      if (mounted) unawaited(ref.read(notificationServiceProvider).clearMailBadge());
    });
    // Разово после обновления: превью писем IMAP из сохранённых текстов и
    // разметка текстов в поиске — когда лента и первая синхронизация уже
    // на месте.
    Future<void>.delayed(const Duration(seconds: 15), () {
      if (mounted) unawaited(ref.read(maintenanceServiceProvider).afterUpdateOnce());
    });
    // Архив Ogneliss по расписанию (1.7.3) — когда первая синхронизация
    // уже прошла.
    Future<void>.delayed(const Duration(minutes: 1), () {
      if (mounted) unawaited(ref.read(archiveRunnerProvider.notifier).maybeAutoRun());
    });
  }

  @override
  void dispose() {
    NotificationRouter.shellUnmounted();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Когда приложение ушло в фон — для журнала фоновой работы.
  DateTime? _pausedAt;

  /// Последнее известное состояние разрешения на точные будильники.
  AppPermissionState? _exactAlarms;

  Future<void> _recheckExactAlarms() async {
    if (kIsWeb || !Platform.isAndroid) return;
    final now = await AppPermissions.state(AppPermission.exactAlarms);
    final before = _exactAlarms;
    _exactAlarms = now;
    if (before != null && before != now) {
      AppLogger.info('Точные будильники: ${now.name} — напоминания перевыставлены');
      await ref.read(reminderSchedulerProvider).rescheduleAll();
    }
  }

  /// Экран сменился (раскрыли или сложили складной телефон, другой дисплей):
  /// пересчитать, разрешён ли поворот.
  @override
  void didChangeMetrics() {
    unawaited(OrientationPolicy.apply());
    // Клавиатура открыта — экран не уходит под остров (иначе над ней
    // оставался бы пустой запас на высоту панели, она и так за клавиатурой).
    if (!mounted) return;
    final view = View.maybeOf(context);
    final keyboard = view != null && view.viewInsets.bottom > 0;
    if (keyboard != _keyboard) setState(() => _keyboard = keyboard);
  }

  bool _keyboard = false;

  /// Когда в журнал записано «Свёрнуто: временные данные очищены».
  DateTime? _awayTrimLogged;

  /// Системе не хватает памяти: сбросить подготовленные письма и картинки
  /// (их соберёт заново открытие письма) и кэш декодированных картинок Flutter.
  @override
  void didHaveMemoryPressure() {
    // Android и iOS присылают этот сигнал и при каждом сворачивании — это не
    // нехватка памяти, а «приберитесь в фоне». В журнале — по-разному, чтобы
    // тестировщики не пугались «Мало памяти» после каждого выхода (1.6.32).
    final away = WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    if (away) {
      // Сворачивание (2.7.23, журнал владельца 17.12.2026: 70 раз за день, и
      // каждый раз по два сигнала): подготовленное уже урезано при уходе —
      // последние письма остаются, их чаще всего открывают снова. Из кэша
      // картинок — только то, чего нет на экране: показанные фото и картинки
      // раньше тоже забывались и после возврата декодировались заново —
      // рывки в первые секунды.
      ref.read(mailOpenCacheProvider).trim();
      PaintingBinding.instance.imageCache.clear();
      final now = DateTime.now();
      final last = _awayTrimLogged;
      if (last == null || now.difference(last) > const Duration(seconds: 30)) {
        _awayTrimLogged = now;
        AppLogger.info('Свёрнуто: временные данные очищены (подготовленные письма и картинки)');
      }
      return;
    }
    ref.read(mailOpenCacheProvider).clear();
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
    AppLogger.info('Системе не хватает памяти: временные данные очищены (подготовленные письма и картинки)');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _pausedAt != null) {
      final away = DateTime.now().difference(_pausedAt!);
      _pausedAt = null;
      unawaited(BackgroundJournal.note('открыто',
          'в фоне ${away.inMinutes >= 1 ? '${away.inMinutes} мин' : '${away.inSeconds} с'}'));
    }
    // iPhone: на экране расширение уведомлений молчит (C1).
    if (state == AppLifecycleState.resumed) IosNotifyExtension.setForeground(true, ref.read);
    if (state == AppLifecycleState.paused) IosNotifyExtension.setForeground(false, ref.read);
    if (state == AppLifecycleState.paused) {
      _pausedAt = DateTime.now();
      unawaited(BackgroundJournal.note('свёрнуто', 'приложение ушло в фон'));
      // iPhone: заявки на фоновые пробуждения — заново от сворачивания.
      ref.read(backgroundServiceProvider).onPaused();
      // Память в фоне — поменьше: подготовленные письма и картинки.
      ref.read(mailOpenCacheProvider).trim();
      // Запасное окно браузера (1.5.9) — тоже: вернувшись, лента создаст его
      // заново в простое.
      unawaited(MailWebViewPool.release());
      // Запасное окно редактора — тоже (1.8.12).
      unawaited(MailEditorPool.release());
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      // Строки журнала — на диск, пока процесс не заморожен.
      AppLogger.flushNow();
    }
    if (state == AppLifecycleState.resumed) {
      // Блокировка, если приложение было свёрнуто дольше короткой паузы.
      ref.read(pinLockProvider.notifier).onForeground();
      // Записать активность
      ref.read(backgroundServiceProvider).recordActivity();
      // «Посмотреть позже» с наступившим сроком — в ленту сразу.
      ref.read(emailReminderProvider).checkNow();
      // Докачка текстов, отложенная в фоне (экономия заряда), — сразу.
      ref.read(offlineStoreProvider).wake();
      // Свежая почта сразу при возврате (троттлинг внутри — не чаще раза в 2 мин).
      unawaited(ref.read(backgroundServiceProvider).syncOnResume());
      // Кнопки уведомлений, не выполненные в фоне (не было сети).
      unawaited(ref.read(notificationActionHandlerProvider).runPending());
      // Окно открыли нажатием на уведомление, пока движок жил без окна:
      // новая активность приходит без колбэка нажатия — спрашиваем сами.
      unawaited(ref.read(notificationRouterProvider).checkLaunch(ref.read(notificationServiceProvider)));
      // Встречи и задачи, созданные в виджете без входа в приложение.
      unawaited(ref.read(quickCreateProvider).drain());
      // Открыли — значок с числом новых писем сброшен (непрочитанные остаются).
      unawaited(ref.read(notificationServiceProvider).clearMailBadge());
      // Архив Ogneliss: пора ли архивировать (не чаще проверки в 15 мин).
      unawaited(ref.read(archiveRunnerProvider.notifier).maybeAutoRun());
      // Автоответ на сервере: если при запуске сервер не ответил — ещё раз.
      unawaited(ref.read(autoReplyStatusProvider.notifier).refreshOnce(ref.read(accountsProvider)));
      // Push мог умереть, пока приложение было в фоне, — проверить сразу.
      unawaited(ref.read(backgroundServiceProvider).onResume());
      // Точные будильники дали (или отозвали) в настройках, пока приложение
      // было свёрнуто, — перевыставить напоминания нужным способом.
      unawaited(_recheckExactAlarms());
      // Фоновый сервис больше НЕ останавливается при возврате (раньше —
      // стоп/старт на каждое переключение, см. журнал 06.10): каждый запуск
      // из фона Android 12+ может запретить, и тогда процесс оставался без
      // защиты — его замораживали, push умирал. Сервис живёт, пока живо
      // приложение; на переднем плане его уведомление скрыто (IMPORTANCE_MIN).
      // Повторный start() здесь поднимает сервис, если система остановила
      // его по лимиту Android 15 (лимит сбрасывается выходом на передний план).
      final st = ref.read(settingsProvider);
      if (keepAliveNeeded(
          keepAliveSetting: st.backgroundKeepAlive,
          globalInterval: st.syncIntervalMinutes,
          accounts: ref.read(accountsProvider))) {
        unawaited(ref.read(foregroundSyncControllerProvider).start());
      } else {
        // Ящиков с мгновенной доставкой нет — сервис и уведомление не нужны.
        unawaited(ref.read(foregroundSyncControllerProvider).stop());
      }
    }
    if (state == AppLifecycleState.hidden) {
      // Windows/macOS: окно свёрнуто (paused там может не прийти).
      ref.read(pinLockProvider.notifier).onBackground();
    }
    if (state == AppLifecycleState.paused) {
      // Автоблокировка PIN: засекаем уход в фон, блокируем при возврате.
      ref.read(pinLockProvider.notifier).onBackground();
      // Обслуживание БД раз в сутки (чистка индекса + VACUUM) — в фоне, когда нет
      // активного UI. Guard по времени внутри; unawaited, чтобы не задерживать
      // сворачивание.
      unawaited(ref.read(maintenanceServiceProvider).maybeRunDaily());
      // Будильник фоновой проверки (Android, 2.3.2): интервал по текущим
      // ящикам и настройкам — на время, пока приложение свёрнуто.
      unawaited(ref.read(backgroundServiceProvider).applyBackgroundAlarm());
      // Держать процесс живым в фоне (Android), если включено и есть аккаунты —
      // тогда таймеры синка и IMAP IDLE продолжают работать свёрнутыми.
      final st = ref.read(settingsProvider);
      if (keepAliveNeeded(
          keepAliveSetting: st.backgroundKeepAlive,
          globalInterval: st.syncIntervalMinutes,
          accounts: ref.read(accountsProvider))) {
        unawaited(ref.read(foregroundSyncControllerProvider).start());
      } else {
        // Ящиков с мгновенной доставкой нет — сервис и уведомление не нужны.
        unawaited(ref.read(foregroundSyncControllerProvider).stop());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final unreadCount = ref.watch(totalUnreadCountProvider);
    ref.watch(settingsProvider); // перестроение при смене настроек
    final focusState = ref.watch(focusModeProvider);
    final screenWidth = MediaQuery.of(context).size.width;

    // Телефон в альбомной ориентации: узкий — вид телефона (05.12.2026),
    // шире разделения — лента и письмо рядом (06.12.2026, [Breakpoints.low]).
    final isTablet = screenWidth >= 600 && !AppBottomBar.inUse(context);
    final isDesktop = screenWidth >= 1200 ||
        (!kIsWeb && !AppBottomBar.debugIgnoreDesktopPlatform && (Platform.isWindows || Platform.isMacOS || Platform.isLinux));

    // Экран PIN показывается поверх всего приложения (AppLockGate в
    // MaterialApp.builder) — включая окна, открытые поверх оболочки.

    // Записать активность при взаимодействии
    ref.read(backgroundServiceProvider).recordActivity();

    // Если выбранная вкладка скрыта флагом — не выходим за границы.
    if (_currentIndex >= _activeRoutes().length) _currentIndex = 0;

    Widget body;

    if (isTablet || isDesktop) {
      // Планшет и компьютер (2.2.1, решение владельца 10.11.2026: «зачем
      // дубликаты кнопок? Давай от левой области вообще избавимся»): узкой
      // полосы разделов нет. В почте «Написать» и разделы — шапкой панели
      // папок над «Избранным» (MailDrawer); в других разделах — такая же
      // панель слева, под разделами — «Мой день», «Поручения», «Файлы»,
      // «Настройки» (SectionNav).
      final onMail = GoRouterState.of(context).uri.path.startsWith('/mail');
      body = Scaffold(
        body: _withSyncOverlay(Column(
          children: [
            if (focusState.isEnabled && focusState.isCurrentlyActive)
              _buildFocusBanner(l10n, theme),
            Expanded(
              child: Row(
                // Панель — на всю высоту, разделы — у верхнего края (2.3.2,
                // замечание владельца 12.11.2026: в «Календаре» и
                // «Контактах» разделы съезжали к середине экрана — без папок
                // и «Избранного» панель была высотой со свои кнопки, и
                // строка ставила её по центру).
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (!onMail) ...[
                    SizedBox(
                      key: const ValueKey('section_panel'),
                      width: 248,
                      child: Material(
                        color: theme.colorScheme.surfaceContainerLow,
                        child: const SafeArea(
                          right: false,
                          child: Align(
                            alignment: Alignment.topCenter,
                            child: SingleChildScrollView(child: SectionNav(extras: true)),
                          ),
                        ),
                      ),
                    ),
                    const VerticalDivider(thickness: 1, width: 1),
                  ],
                  // Смена раздела — тем же сдвигом вбок, что и открытие
                  // письма (переход экрана из темы). Второй слой — проявление
                  // со сдвигом снизу — давал движение «из правого нижнего
                  // угла» (замечание владельца 06.12.2026).
                  Expanded(child: widget.child),
                ],
              ),
            ),
          ],
        )),
      );
    } else {
      // Phone: BottomNav
      final path = GoRouterState.of(context).uri.path;
      final phoneRoot = _phoneRoots.contains(path);
      body = Scaffold(
        // Панель «островом» (13.12.2026): экран раздела уходит под неё — по
        // краям острова видно ленту (владелец: «то что за панелью видно по
        // краям»); высоту панели экран получает отступом снизу.
        extendBody: phoneRoot && ref.watch(barIslandProvider) && !_keyboard,
        body: _withSyncOverlay(Column(
          children: [
            if (focusState.isEnabled && focusState.isCurrentlyActive)
              _buildFocusBanner(l10n, theme),
            // Без своей анимации: раздел сменяется сдвигом вбок, как
            // письмо (замечание владельца 06.12.2026, см. выше).
            Expanded(child: widget.child),
          ],
        )),
        // Панель — только на корневых экранах разделов. Письмо и беседа
        // открываются внутри оболочки, и под их собственной панелью действий
        // вкладки стояли второй полосой (замечание 05.10.2026).
        // Плавающей кнопки на телефоне нет: «Создать» — в центре панели.
        bottomNavigationBar: phoneRoot ? _phoneBar(context, l10n, theme, unreadCount) : null,
      );
    }

    // Горячие клавиши: компьютер и планшет (iPad и Android-планшет с
    // клавиатурой, 1.6.28) — на сенсорном экране без клавиатуры не мешают.
    if (isDesktop || isTablet) {
      return KeyboardShortcutsWrapper(
        onCompose: () => context.push('/compose'),
        // Раньше F5 и Ctrl+E ничего не делали (пустые обработчики).
        onRefresh: () => ref.read(emailsProvider.notifier).refresh(),
        onSearch: () {
          if (_currentIndex != 0 && _activeRoutes().isNotEmpty) {
            setState(() => _currentIndex = 0);
            context.go(_activeRoutes().first);
          }
          ref.read(mailSearchRequestProvider.notifier).state++;
        },
        onSwitchTab: (index) {
          if (index < _activeRoutes().length) {
            setState(() => _currentIndex = index);
            context.go(_activeRoutes()[index]);
          }
        },
        child: body,
      );
    }

    // «Назад» на вкладке календаря, контактов или задач возвращает в почту,
    // а не закрывает приложение. Экраны внутри почты (письмо, беседа)
    // закрываются вложенным навигатором раньше, чем срабатывает эта проверка.
    final path = GoRouterState.of(context).uri.path;
    final mailWantsBack = ref.watch(mailBackHandlerProvider);
    // Начальный экран (2.7.4): почта, «Мой день» или «Сводка ящиков» —
    // «Назад» с других разделов и из ленты ведёт к нему, с него — выход.
    final home = ref.watch(startRouteProvider);
    return PopScope(
      canPop: path == home && (path != '/mail' || !mailWantsBack),
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (path == '/mail' && (mailWantsBack || home == '/mail')) {
          // Лента: выход из выбора, поиска, папки или фильтра.
          ref.read(mailBackRequestProvider.notifier).state++;
          return;
        }
        if (_activeRoutes().contains(path) || path == '/mail') {
          setState(() => _currentIndex = home == '/mail' ? 0 : 3);
          context.go(home);
        } else if (GoRouter.of(context).canPop()) {
          GoRouter.of(context).pop();
        } else {
          context.go(home);
        }
      },
      child: body,
    );
  }

  Widget _buildFocusBanner(AppLocalizations l10n, ThemeData theme) {
    final fg = AppColors.accentOrangeText(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(left: Space.l, right: Space.xs),
      color: AppColors.accentOrange.withValues(alpha: 0.1),
      child: Row(
        children: [
          Icon(AppIcons.do_not_disturb_on, size: Sizes.iconInline, color: fg),
          const SizedBox(width: Space.s),
          Expanded(
            child: Text(
              l10n.tr('focusActive'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(color: fg),
            ),
          ),
          // Кнопка, а не подчёркнутый текст: область нажатия была ~16 dp.
          TextButton(
            onPressed: () => ref.read(focusModeProvider.notifier).setEnabled(false),
            style: TextButton.styleFrom(foregroundColor: fg, visualDensity: VisualDensity.compact),
            child: Text(l10n.tr('turnOff')),
          ),
        ],
      ),
    );
  }

  // ── Телефон: панель «Почта · Календарь · [Создать] · Контакты · Меню» ──
  // С 2.2.0 разделы на четырёх местах выбирает пользователь («Общие →
  // Нижняя панель», phoneBarProvider); «Создать» — всегда в центре.

  static const _phoneRoots = {
    '/mail', '/calendar', '/contacts', '/tasks', '/notes', '/my-day', '/assignments', '/files', '/accounts',
  };

  /// Индекс боковой полосы для раздела (её выбор и смена экрана).
  static int _railIndexOf(BarItem i) => switch (i) {
        BarItem.mail => 0,
        BarItem.calendar => 1,
        BarItem.contacts => 2,
        _ => 3,
      };

  /// Разделы на панели сейчас: выключенные в «Профиле» заменены доступными.
  List<BarItem> _barItems() => PhoneBarNotifier.visible(ref.watch(phoneBarProvider), barAvailability(ref));

  Widget _phoneBar(BuildContext context, AppLocalizations l10n, ThemeData theme, int unreadCount) {
    final path = GoRouterState.of(context).uri.path;
    // 1.6.40 (решение владельца 18.10.2026): «Почта» — значком конверта;
    // портрет ящика — «Меню»: открывает меню ящиков, папок и избранного
    // (там «Мой день», задачи, заметки, настройки и тема). Сторона «Меню» —
    // та, откуда выезжает меню (menuOnRightProvider, согласована с
    // порядком панели).
    Widget unreadIcon(IconData icon, bool selected) => badges.Badge(
          showBadge: unreadCount > 0,
          badgeContent: Text(unreadCount > 99 ? '99+' : '$unreadCount',
              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold)),
          badgeStyle: const badges.BadgeStyle(badgeColor: AppColors.errorRed, padding: EdgeInsets.all(Space.xs)),
          child: Icon(icon, fill: selected ? 1.0 : 0.0),
        );
    final items = _barItems();
    // «Почту» заменили «Моими аккаунтами» (01.12.2026, они взаимозаменяемы)
    // — число непрочитанных переходит на них.
    final boardUnread = !items.contains(BarItem.mail);
    NavigationDestination dest(BarItem i) => switch (i) {
          BarItem.mail => NavigationDestination(
              icon: unreadIcon(AppIcons.mail, false), selectedIcon: unreadIcon(AppIcons.mail, true), label: l10n.mail),
          BarItem.board when boardUnread => NavigationDestination(
              icon: unreadIcon(barIcon(i), false), selectedIcon: unreadIcon(barIcon(i), true), label: barLabel(i, l10n)),
          // Число дня — по центру листа значка (CalendarDayIcon).
          BarItem.calendar => NavigationDestination(
              icon: const CalendarDayIcon(), selectedIcon: const CalendarDayIcon(), label: l10n.calendarLabel),
          BarItem.menu => NavigationDestination(
              icon: _accountAvatar(theme, selected: false),
              selectedIcon: _accountAvatar(theme, selected: true),
              label: l10n.tr('barMenu'),
            ),
          _ => NavigationDestination(
              icon: Icon(barIcon(i)), selectedIcon: Icon(barIcon(i), fill: 1), label: barLabel(i, l10n)),
        };
    // Панель «островом» (13.12.2026): системная полоса под приложением
    // (main.dart) — цвета фона экрана раздела, а не панели.
    final island = ref.watch(barIslandProvider);
    // Нижняя панель — всегда по теме (решение владельца 13.10.2026): цвет
    // ящика окрашивает только верхнюю панель ленты. В 1.6.2 окрашивались обе.
    final bar = AppBottomBar(
      island: island,
      selectedIndex: barSelected(items, path),
      destinations: [for (final i in items) dest(i)],
      // В режиме выбора писем внизу — панель действий списка; центральная
      // кнопка там не нужна.
      center: path == '/mail' && ref.watch(mailSelectionActiveProvider) ? null : _centerAction(context, l10n, path),
      onSelected: (n) {
        final item = items[n];
        final route = barRoute(item);
        if (route == null) {
          _openMenu();
          return;
        }
        // Уже в ленте — к её началу (1.6.49, как повторное нажатие на
        // «Чаты» в Telegram).
        if (item == BarItem.mail && path == '/mail') {
          ref.read(mailScrollTopRequestProvider.notifier).state++;
          return;
        }
        if (path == route) return;
        _goPhone(_railIndexOf(item), route);
      },
      // Долгое нажатие на «Почту» — «Мои аккаунты» (01.12.2026, просьба
      // владельца: «при долгом нажатии на почту теперь можно показывать мои
      // аккаунты»): карточки ящиков с новыми письмами и папками. На портрет
      // — по-прежнему быстрая смена ящика под пальцем, без меню папок.
      onLongPressed: (n) {
        if (items[n] == BarItem.mail) {
          if (path != '/accounts') _goPhone(_railIndexOf(BarItem.board), '/accounts');
        } else if (items[n] == BarItem.menu) {
          unawaited(_pickAccount(context, l10n));
        }
      },
    );
    return island ? SystemStripColor(color: MainShell.rootBackground(context, path), child: bar) : bar;
  }

  /// Портрет внизу: меню ящиков, папок и избранного. В почте — открыть или
  /// закрыть; из другого раздела — переход в почту и сразу меню.
  void _openMenu() {
    final path = GoRouterState.of(context).uri.path;
    if (path == '/mail') {
      ref.read(mailDrawerRequestProvider.notifier).state++;
      return;
    }
    ref.read(mailDrawerPendingProvider.notifier).state = true;
    _goPhone(0, '/mail');
    // Лента уже была построена — её initState не повторится: просим меню
    // после перехода. Новая лента заберёт запрос сама (mailDrawerPending).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !ref.read(mailDrawerPendingProvider)) return;
      ref.read(mailDrawerPendingProvider.notifier).state = false;
      ref.read(mailDrawerRequestProvider.notifier).state++;
    });
  }

  /// Аватар текущего ящика для вкладки «Почта»; «Все аккаунты» и группа —
  /// значком. Размер — по высоте значка вкладки.
  Widget _accountAvatar(ThemeData theme, {required bool selected}) {
    final scheme = theme.colorScheme;
    final account = ref.watch(activeAccountProvider);
    final all = ref.watch(allAccountsModeProvider);
    final groupId = ref.watch(activeGroupIdProvider);
    final hasGroup = groupId != null && ref.watch(accountGroupsProvider).any((g) => g.id == groupId);
    // Значок со стрелками — автоответ включён (1.7.2): строку в ленте можно
    // скрыть, портрет напоминает.
    if (all || hasGroup || account == null) {
      return AutoReplyBadge(
          child: Icon(hasGroup ? AppIcons.folder_shared : AppIcons.all_inbox, fill: selected ? 1.0 : 0.0));
    }
    final name = account.displayName.trim();
    return AutoReplyBadge(accountId: account.id, child: Container(
      padding: const EdgeInsets.all(1),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: selected ? scheme.onSecondaryContainer : Colors.transparent, width: 1.5),
      ),
      child: HeroEmailAvatar(
        emailId: 'bar/${account.id}',
        radius: 12,
        color: Color(account.colorValue),
        initial: name.isNotEmpty ? initialOf(name) : '?',
        hero: false,
        email: account.email,
        photo: account.avatarUrl,
      ),
    ));
  }

  Future<void> _pickAccount(BuildContext context, AppLocalizations l10n) async {
    final accounts = ref.read(accountsProvider);
    if (accounts.length < 2) return;
    final active = ref.read(activeAccountProvider)?.id;
    final all = ref.read(allAccountsModeProvider);
    // Название ящика, которое дал пользователь («Работа», «Семья»), —
    // вместо имени отправителя (замечание 18.11.2026).
    final labels = ref.read(accountLabelsProvider);
    final picked = await showActionSheet<String>(context, title: l10n.tr('accounts'), items: [
      ActionSheetItem(
        icon: AppIcons.all_inbox,
        label: l10n.tr('allAccounts'),
        value: '*',
        enabled: !all,
      ),
      for (final a in accounts)
        ActionSheetItem(
          icon: a.id == active && !all ? AppIcons.check_circle : AppIcons.forAccountType(a.type.name),
          // Портрет ящика (1.10.3); текущий — с галочкой справа.
          leading: AccountAvatar(account: a),
          label: labels[a.id] ?? (a.displayName.isEmpty ? a.email : a.displayName),
          subtitle: a.email,
          checked: a.id == active && !all,
          value: a.id,
        ),
    ]);
    if (picked == null || !mounted) return;
    ref.read(activeGroupIdProvider.notifier).state = null;
    ref.read(unifiedModeProvider.notifier).state = true;
    ref.read(selectedFolderIdProvider.notifier).state = null;
    if (picked == '*') {
      ref.read(allAccountsModeProvider.notifier).state = true;
    } else {
      ref.read(allAccountsModeProvider.notifier).state = false;
      await ref.read(settingsProvider.notifier).setActiveAccountId(picked);
    }
    if (mounted && context.mounted) _goPhone(0, '/mail');
  }

  void _goPhone(int railIndex, String route) {
    setState(() => _currentIndex = railIndex);
    context.go(route);
  }

  /// Главное действие раздела — в центре панели.
  PanelAction _centerAction(BuildContext context, AppLocalizations l10n, String path) {
    // Календарь и «Мой день» — общий план: встреча или задача (напоминание
    // себе). В «Моём дне» раньше была только задача (замечание 13.10.2026).
    if (path.startsWith('/calendar') || path.startsWith('/my-day')) {
      return PanelAction(
          icon: AppIcons.add,
          label: l10n.tr('calendarCreate'),
          onLongPress: (button) => _createMenu(context, l10n, button),
          onPressed: () async {
            final kind = await showActionSheet<String>(context, items: [
              ActionSheetItem(icon: AppIcons.event, label: l10n.tr('createMeeting'), value: 'event'),
              ActionSheetItem(
                  icon: AppIcons.add_task,
                  label: l10n.tr('newTask'),
                  subtitle: l10n.tr('newTaskHint'),
                  value: 'task'),
              // Поручение со сроком — выбранный в календаре день (2.2.0).
              ActionSheetItem(icon: AppIcons.assignment_ind, label: l10n.tr('assignNew'), value: 'assign'),
            ]);
            if (!mounted || !context.mounted) return;
            // Встреча — сразу редактор (1.10.2, просьба владельца: «встречи
            // открывать как есть»); задача — одной фразой, потом карточка
            // задачи с заполненными полями (срок по умолчанию — сегодня).
            if (kind == 'event') unawaited(context.push('/create-event'));
            if (kind == 'task') unawaited(showQuickTaskSheet(context));
            if (kind == 'assign') {
              unawaited(showAssignSheet(context, due: path.startsWith('/calendar') ? CalendarScreen.selectedDay : null));
            }
          });
    }
    // «Поручения» — новое поручение (2.2.0).
    if (path.startsWith('/assignments')) {
      return PanelAction(
          icon: AppIcons.add,
          label: l10n.tr('assignNew'),
          onPressed: () => unawaited(showAssignSheet(context)));
    }
    if (path.startsWith('/contacts')) {
      return PanelAction(
          icon: AppIcons.add,
          label: l10n.tr('create'),
          onPressed: () => ref.read(contactsAddRequestProvider.notifier).state++);
    }
    if (path.startsWith('/tasks')) {
      return PanelAction(
          icon: AppIcons.add_task,
          label: l10n.tr('newTask'),
          onPressed: () => ref.read(tasksAddRequestProvider.notifier).state++);
    }
    if (path.startsWith('/notes')) {
      return PanelAction(
          icon: AppIcons.note_add,
          label: l10n.tr('newNote'),
          onPressed: () => context.push('/notes/edit'));
    }
    // Свёрнутые письма (2.7.18): число на кнопке; нажатие — вернуться к
    // одному из них или начать новое.
    final minimized = ref.watch(minimizedComposeProvider).length;
    return PanelAction(
      icon: AppIcons.edit,
      label: l10n.compose,
      badge: minimized,
      onPressed: () => minimized == 0
          ? unawaited(context.push('/compose'))
          : unawaited(showMinimizedLetters(context, ref)),
      onLongPress: (button) => _createMenu(context, l10n, button),
    );
  }

  /// Удержание кнопки «Написать» или «+» календаря (1.6.47): письмо, встреча
  /// или задача — меню над кнопкой; палец можно довести до пункта и
  /// отпустить.
  void _createMenu(BuildContext context, AppLocalizations l10n, BuildContext button) {
    final anchor = peekAnchorOf(button);
    if (anchor == null) return;
    unawaited(showHoldMenu(context, anchor: anchor, items: [
      PeekAction(icon: AppIcons.edit, label: l10n.tr('newMessage'), onTap: () => context.push('/compose')),
      PeekAction(icon: AppIcons.event, label: l10n.tr('createMeeting'), onTap: () => context.push('/create-event')),
      PeekAction(
        icon: AppIcons.add_task,
        label: l10n.tr('newTask'),
        // Задача одной фразой (1.10.2), потом карточка задачи.
        onTap: () => unawaited(showQuickTaskSheet(context)),
      ),
      PeekAction(
        icon: AppIcons.assignment_ind,
        label: l10n.tr('assignNew'),
        onTap: () => unawaited(showAssignSheet(context,
            due: GoRouterState.of(context).uri.path.startsWith('/calendar') ? CalendarScreen.selectedDay : null)),
      ),
    ]));
  }

  /// Полоска синхронизации — поверх содержимого, сразу под строкой
  /// состояния. Раньше она стояла в колонке над экраном и рисовалась под
  /// часами и значками (приложение занимает весь экран, edge-to-edge).
  // Полоса синхронизации сверху убрана (05.10.2026): состояние показывает
  // SyncStatusDot рядом с названием папки.
  /// Ошибки синхронизации (временные, с автоскрытием и кнопкой повтора) —
  /// плашкой поверх экрана сверху (1.10.2, замечание владельца: полоса в
  /// разметке сдвигала письмо вниз, а уходя — поднимала обратно). Офлайн
  /// сюда не попадает — для него пиктограмма OfflineIndicator в шапке.
  Widget _withSyncOverlay(Widget child) => Stack(
        children: [
          Positioned.fill(child: child),
          const Positioned(top: 0, left: 0, right: 0, child: ErrorBanner()),
        ],
      );
}

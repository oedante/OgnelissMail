// lib/services/security/remote_wipe_service.dart
// Удалённое стирание по команде сервера Exchange (EAS Provision).
//
// RemoteWipe — администратор стирает устройство: удаляются ВСЕ данные
// приложения (все ящики, кэш вложений, настройки, токены, журнал).
// AccountOnlyRemoteWipe (EAS 16.1) — стирается только этот ящик.
// MDM `wipe_account` — ящик организации (account_email), любого вида: у IMAP
// своей команды стирания нет ([obeyPolicy]).
//
// Раньше команда в рабочем движке только записывалась в журнал, а в старом
// модуле стирался один ящик и не полностью (оставались поисковый индекс,
// заметки, поручения, кэш вложений).
//
// Порядок: [accept] записывает задание на диск → движок подтверждает команду
// серверу → [execute] стирает. Раньше команда жила только в памяти: процесс
// завершился, база занята или ящик закреплён (MDM account_locked) — данные
// оставались, а сервер считал команду выполненной. Теперь задание снимается
// только после проверенной очистки, а незавершённое продолжается при
// следующем запуске, в фоне и перед синхронизацией ([resume]). Пока оно есть,
// ящика нет в списке и движок к нему не подключается (RemoteWipeTasks.blocks).

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mail_engine/mail_engine.dart' show RemoteWipeCommand, RemoteWipeKind;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/logging/app_logger.dart';
import '../../core/navigation/app_router.dart' show appRouterProvider;
import '../../core/security/secure_storage_service.dart';
import '../../data/database/app_database.dart' show Account, AppDatabase;
import '../../data/models/account_model.dart' show AccountType;
import '../../data/providers/database_provider.dart';
import '../../features/compose/compose_window.dart' show ComposeWindow;
import '../../features/mail/providers/mail_providers.dart' show accountsProvider;
import '../../features/mail/message_window.dart' show MessageWindow;
import '../assignments/assignment_service.dart' show AssignmentService;
import '../background/background_service.dart' show notifyMainRemoteWipe;
import '../mail/attachment_cache_service.dart';
import '../mail/draft_files.dart' show DraftFiles;
import '../mail/focus_mode_service.dart' show FocusDigest;
import '../notifications/messenger_notifications.dart' show MessengerNotify;
import 'device_security_service.dart';
import 'managed_config.dart' show ManagedPolicy;
import 'pin_lock_service.dart';
import 'remote_wipe_tasks.dart';

final remoteWipeProvider = Provider<RemoteWipeService>((ref) {
  final service = RemoteWipeService(ref);
  ref.onDispose(service._dispose);
  return service;
});

class RemoteWipeService {
  final Ref _ref;
  RemoteWipeService(this._ref);

  /// Идущая очистка: одна на изолят; команды, пришедшие во время неё, —
  /// файлами на диске, она их подхватит.
  Future<bool>? _run;

  // ─────────────────────────── команда сервера ───────────────────────────

  /// Принять команду: записать задание на диск. Движок ждёт этого до
  /// подтверждения серверу; false — не подтверждать.
  Future<bool> accept(RemoteWipeCommand c) => _accept(c.kind, accountId: c.accountKey, email: c.email);

  /// Выполнить принятое (после подтверждения серверу).
  Future<void> execute() async {
    try {
      // Окно письма — свой движок: очистка закроет его самого, поэтому её
      // делает главное окно (не ответило — при своём запуске или проверке).
      if (ComposeWindow.inWindow) {
        await MessageWindow.ask('composeRemoteWipe', const {});
        return;
      }
      await resume();
    } catch (e, st) {
      AppLogger.error('REMOTE WIPE: сбой', e, st);
    }
  }

  /// Команда целиком: принять и выполнить. true — данные стёрты.
  Future<bool> handleRemoteWipe({
    String? accountId,
    String? email,
    required RemoteWipeKind kind,
  }) async {
    if (!await _accept(kind, accountId: accountId, email: email)) return false;
    return resume();
  }

  Future<bool> _accept(RemoteWipeKind kind, {String? accountId, String? email}) async {
    AppLogger.warning('REMOTE WIPE: команда сервера (${kind.name})');
    final tasks = kind == RemoteWipeKind.device
        ? const [RemoteWipeTask.device()]
        : await _accountTasks(accountId: accountId, email: email);
    if (tasks == null) return false;
    for (final t in tasks) {
      if (!await RemoteWipeTasks.add(t)) return false;
    }
    if (tasks.isEmpty) AppLogger.warning('REMOTE WIPE: такого ящика на устройстве нет');
    return true;
  }

  /// Какие ящики стереть; null — узнать не удалось (база недоступна).
  ///
  /// Известен id подключения — этот ящик (у общего ящика — основной: доступ
  /// и партнёрство с сервером — его). id в базе нет (проверка при входе) —
  /// по адресу, но только ящики Exchange, по ActiveSync или EWS: это один и
  /// тот же ящик на сервере, который прислал команду. Ящик IMAP с тем же
  /// адресом — другое подключение, часто к другому серверу; этот сервер им
  /// не управляет, и команда к нему не относится.
  Future<List<RemoteWipeTask>?> _accountTasks({String? accountId, String? email}) async {
    final List<Account> rows;
    try {
      final db = _ref.read(databaseProvider);
      rows = await db.select(db.accounts).get();
    } catch (e, st) {
      AppLogger.error('REMOTE WIPE: список ящиков не прочитан', e, st);
      return null;
    }
    final own = rows.where((r) => r.id == accountId).firstOrNull;
    final address = (email ?? '').trim().toLowerCase();
    final ids = <String>{
      if (own != null)
        own.parentAccountId ?? own.id
      else if (address.isNotEmpty)
        for (final r in rows)
          if (r.email.trim().toLowerCase() == address && _exchange.contains(AccountType.values[r.type])) r.id,
    };
    // Общие ящики и архив — своими заданиями: прервись очистка посередине,
    // их id после удаления строк взять неоткуда.
    return [
      for (final r in rows)
        if (ids.contains(r.id) || ids.contains(r.parentAccountId)) RemoteWipeTask.account(r.id),
    ];
  }

  /// Организация отозвала свой ящик (MDM `wipe_account`): записать задания и
  /// стереть. true — ящика на устройстве нет или отзыва не было. Повтор
  /// безвреден: ящика уже нет — делать нечего.
  Future<bool> obeyPolicy() async {
    final policy = ManagedPolicy.fromPrefs(await SharedPreferences.getInstance());
    if (!policy.wipeAccount || !policy.hasAccount) return true;
    try {
      final ids = await revokedAccounts(_ref.read(databaseProvider), policy);
      if (ids.isEmpty) return true;
      AppLogger.warning('MDM: организация отозвала свой ящик — стираем');
      for (final id in ids) {
        if (!await RemoteWipeTasks.add(RemoteWipeTask.account(id))) return false;
      }
    } catch (e, st) {
      AppLogger.error('MDM: отзыв ящика — список не прочитан', e, st);
      return false;
    }
    return resume();
  }

  /// Ящики в базе, которые отозвала организация, с их общими ящиками и
  /// архивом.
  static Future<List<String>> revokedAccounts(AppDatabase db, ManagedPolicy policy) async {
    final rows = await db.select(db.accounts).get();
    final own = {for (final r in rows) if (policy.revoked(r.email)) r.id};
    return [for (final r in rows) if (own.contains(r.id) || own.contains(r.parentAccountId)) r.id];
  }

  static const _exchange = {AccountType.exchange, AccountType.activesync, AccountType.corporate};

  // ─────────────────────────── выполнение ───────────────────────────

  /// Выполнить все незавершённые задания. true — не осталось ни одного.
  /// Вызовы во время очистки присоединяются к ней: новое задание она увидит.
  Future<bool> resume() {
    if (RemoteWipeTasks.hasPending) _hide();
    return _run ??= _drain();
  }

  /// Дождаться идущей очистки (фоновая задача закрывает базу).
  Future<void> settle({Duration timeout = const Duration(minutes: 2)}) async {
    final run = _run;
    if (run == null) return;
    try {
      await run.timeout(timeout);
    } catch (_) {}
  }

  Future<bool> _drain() async {
    // Сначала уступить: до первого await выполнялось бы раньше, чем [_run]
    // присвоен.
    await Future<void>.value();
    final tried = <RemoteWipeTask>{};
    var erased = false;
    try {
      // При запуске список ящиков ещё не загружен, а по нему обновляются
      // виджеты и напоминания оставшихся.
      if (RemoteWipeTasks.hasPending) await _ref.read(accountsProvider.notifier).reload();
      while (true) {
        final t = RemoteWipeTasks.pending().where((t) => !tried.contains(t)).firstOrNull;
        if (t != null) {
          tried.add(t);
          if (await _perform(t)) erased = true;
          continue;
        }
        // Команда могла прийти, пока обновлялись списки, — проверить ещё раз.
        if (!erased) break;
        erased = false;
        await _finished();
      }
      final left = RemoteWipeTasks.hasPending;
      if (left) {
        _retryLater();
      } else {
        _failures = 0;
      }
      return !left;
    } finally {
      _run = null;
    }
  }

  Future<bool> _perform(RemoteWipeTask t) async {
    final what = t.isDevice ? 'полная очистка' : 'очистка ящика';
    AppLogger.warning('REMOTE WIPE: $what');
    try {
      final id = t.accountId;
      final ok = id == null ? await _wipeDevice() : await wipeAccount(id);
      if (!ok) {
        AppLogger.error('REMOTE WIPE: $what не завершена — повторим');
        return false;
      }
      await RemoteWipeTasks.done(t);
      AppLogger.warning('REMOTE WIPE: $what завершена');
      return true;
    } catch (e, st) {
      AppLogger.error('REMOTE WIPE: $what — сбой', e, st);
      return false;
    }
  }

  /// Ящики исчезают с экрана сразу, очистка — следом.
  void _hide() {
    _ref.read(accountsProvider.notifier).hideWiping();
    if (AppLogger.isBackground) notifyMainRemoteWipe();
  }

  Future<void> _finished() async {
    try {
      await _ref.read(accountsProvider.notifier).reload();
    } catch (e) {
      AppLogger.warning('REMOTE WIPE: список ящиков — $e');
    }
    _leaveScreens();
    if (AppLogger.isBackground) notifyMainRemoteWipe();
  }

  /// Очистку сделала (или начала) фоновая задача рядом с приложением:
  /// настройки и список ящиков — с диска.
  Future<void> refreshFromDisk() async {
    try {
      await (await SharedPreferences.getInstance()).reload();
    } catch (_) {}
    _ref.read(accountsProvider.notifier).hideWiping();
    await _ref.read(accountsProvider.notifier).reload();
    _leaveScreens();
    // Задачу система может завершить раньше очистки — тогда продолжим здесь.
    if (RemoteWipeTasks.hasPending) _retryLater();
  }

  /// Открыто письмо или редактор стёртого ящика — на главный экран: иначе
  /// письмо оставалось бы на экране. Других экранов не трогаем.
  void _leaveScreens() {
    if (!_ref.read(appRouterProvider.exists)) return;
    try {
      final router = _ref.read(appRouterProvider);
      final alive = {for (final a in _ref.read(accountsProvider)) a.id};
      bool stale(RouteMatchBase m) {
        if (m is ImperativeRouteMatch) {
          final id = m.matches.uri.queryParameters['accountId'];
          return id != null && !alive.contains(id);
        }
        return m is ShellRouteMatch && m.matches.any(stale);
      }

      final here = router.routerDelegate.currentConfiguration;
      final base = here.uri.queryParameters['accountId'];
      if (here.matches.any(stale) || (base != null && !alive.contains(base))) router.go('/splash');
    } catch (e) {
      AppLogger.debug('REMOTE WIPE: экран — $e');
    }
  }

  // ─────────────────────────── повтор ───────────────────────────

  Timer? _retry;
  int _failures = 0;

  /// Сбой (база занята, нет места) — повтор через 1, 5 и далее 15 минут, пока
  /// приложение работает. В фоновой задаче таймер не доживёт: там повторит
  /// следующая задача или запуск.
  void _retryLater() {
    if (AppLogger.isBackground || ComposeWindow.inWindow) return;
    _failures++;
    _retry?.cancel();
    _retry = Timer(Duration(minutes: _failures == 1 ? 1 : (_failures == 2 ? 5 : 15)), () => unawaited(resume()));
  }

  void _dispose() => _retry?.cancel();

  // ─────────────────────────── очистка ───────────────────────────

  /// Полная очистка данных одного аккаунта и его общих ящиков — тем же путём,
  /// что и удаление аккаунта пользователем (все таблицы, индекс, кэш, токены,
  /// состояние синхронизации), но запрет `account_locked` не действует.
  /// true — данных не осталось.
  Future<bool> wipeAccount(String accountId) async {
    // Окна писем: какой ящик выбран в новом письме, снаружи не видно —
    // закрываются все; черновики других ящиков записаны автосохранением.
    await ComposeWindow.closeAll();
    try {
      final prefs = await SharedPreferences.getInstance();
      await FocusDigest.drop(prefs);
    } catch (_) {}
    // Ярлыки бесед Android — имена и портреты отправителей.
    if (!kIsWeb && Platform.isAndroid) await MessengerNotify.removeShortcuts();
    final notifier = _ref.read(accountsProvider.notifier);
    // Новая синхронизация не начнётся (ящик ждёт стирания), а начатая раньше
    // могла дописать контакты или заметки уже после удаления: дождаться её
    // конца и стереть ещё раз. Шла ли она, узнаём до удаления: закончиться
    // она может и между последней проверкой и ожиданием.
    final syncing = await _syncing(accountId);
    var ok = await notifier.eraseByCommand(accountId);
    await _deleteOpenedCopies();
    if (await _syncEnds(accountId) || syncing) ok = await notifier.eraseByCommand(accountId);
    return ok;
  }

  Future<bool> _syncing(String accountId) async {
    final lease = await _ref.read(databaseProvider).syncLeaseInfo(accountId);
    return lease != null && lease.expiresAt.isAfter(DateTime.now()) && lease.owner.startsWith('p$pid:');
  }

  /// Ящик синхронизируется в этом процессе — дождаться (до 30 с). true —
  /// ждали: синхронизация шла.
  Future<bool> _syncEnds(String accountId) async {
    for (var i = 0;; i++) {
      if (!await _syncing(accountId)) return i > 0;
      if (i >= 30) return true;
      await Future<void>.delayed(const Duration(seconds: 1));
    }
  }

  /// Полная очистка ВСЕХ данных приложения («Сбросить приложение» и команда
  /// сервера). Тоже по заданию: прерванная — продолжится при запуске.
  Future<bool> wipeAll() async {
    // Не записалось (нет места, веб) — стираем и без задания.
    if (!await RemoteWipeTasks.add(const RemoteWipeTask.device())) return _wipeDevice();
    return resume();
  }

  Future<bool> _wipeDevice() async {
    AppLogger.warning('REMOTE WIPE: полная очистка приложения');
    var ok = true;
    // Окна писем на Android (2.7.18): своя задача в «Недавних» — закрыть,
    // пока их черновики не удалены.
    await ComposeWindow.closeAll();
    final db = _ref.read(databaseProvider);
    final notifier = _ref.read(accountsProvider.notifier);
    try {
      final ids = [for (final a in await db.select(db.accounts).get()) a.id];
      for (final id in ids) {
        await notifier.eraseByCommand(id);
      }
      for (final id in ids) {
        await _syncEnds(id);
      }
    } catch (e) {
      AppLogger.warning('REMOTE WIPE: ящики: $e');
    }
    // Всё, что не привязано к аккаунту (журнал аудита, шаблоны, история
    // поиска, общие таблицы): очищаем каждую таблицу базы.
    try {
      await db.transaction(() async {
        // Порядок таблиц не учитывает внешние ключи — проверка в конце.
        await db.customStatement('PRAGMA defer_foreign_keys = ON');
        for (final t in db.allTables) {
          await db.customStatement('DELETE FROM "${t.actualTableName}"');
        }
        await db.customStatement('DELETE FROM emails_fts');
      });
    } catch (e) {
      ok = false;
      AppLogger.warning('REMOTE WIPE: очистка таблиц: $e');
    }
    try { await db.customStatement('VACUUM'); } catch (_) {}
    // Администратор устройства (тайм-аут экрана) больше не нужен; без этого
    // приложение нельзя удалить, не выключив его вручную в настройках.
    try { await _ref.read(deviceSecurityServiceProvider).removeAdmin(); } catch (_) {}

    try { await _ref.read(attachmentCacheProvider).clear(); } catch (_) {}
    if (!await DraftFiles.sweep(const {}, minAge: Duration.zero)) ok = false;
    if (!await AssignmentService.sweepFiles(const {})) ok = false;
    await _deleteOpenedCopies();
    try { await _ref.read(pinLockProvider.notifier).removePin(); } catch (_) {}
    try {
      await _ref.read(secureStorageProvider).deleteAll();
    } catch (e) {
      ok = false;
      AppLogger.warning('REMOTE WIPE: защищённое хранилище: $e');
    }
    // Признак задания — файл, а не настройка: он переживает эту очистку и
    // снимается последним.
    try {
      await (await SharedPreferences.getInstance()).clear();
    } catch (e) {
      ok = false;
      AppLogger.warning('REMOTE WIPE: настройки: $e');
    }
    await _deleteLogs();
    return ok;
  }

  /// Временные копии вложений, открытых в других программах, картинки и
  /// распакованные архивы: чьи они, по имени не узнать, поэтому — все. Их
  /// создаёт заново следующее открытие.
  Future<void> _deleteOpenedCopies() async {
    if (kIsWeb) return;
    try {
      final tmp = await getTemporaryDirectory();
      for (final name in const ['open', 'images', 'ogneliss-unpacked']) {
        final d = Directory('${tmp.path}/$name');
        if (await d.exists()) await d.delete(recursive: true);
      }
    } catch (e) {
      AppLogger.debug('REMOTE WIPE: временные файлы: $e');
    }
  }

  Future<void> _deleteLogs() async {
    if (kIsWeb) return;
    try {
      for (final dir in [await getApplicationSupportDirectory(), await getApplicationDocumentsDirectory()]) {
        final logs = Directory('${dir.path}/logs');
        if (await logs.exists()) await logs.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// Совместимость со старым модулем ActiveSync (вход и SmartForward).
  Future<bool> handleProvisionRemoteWipe(String accountId,
      {required bool remoteWipeRequested, bool accountOnly = false}) async {
    if (!remoteWipeRequested) return false;
    await handleRemoteWipe(
        accountId: accountId,
        kind: accountOnly ? RemoteWipeKind.account : RemoteWipeKind.device);
    return true;
  }
}

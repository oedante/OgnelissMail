// lib/features/mail/providers/mail_providers.dart
// Провайдеры почтового модуля с ПАГИНАЦИЕЙ и группировкой в беседы.
// Письма загружаются из SQLite порциями по 30 штук.
// При скролле подгружаются следующие порции (infinite scroll).
// Группировка по conversationId.
// Контроль RAM: не держим в памяти больше 200 писем.

import '../../../core/constants/exchange_feature.dart';
import '../../../services/notifications/account_notify_mode.dart' show ConversationNotify, FolderNotify;
import '../folder_order.dart' show folderOrderProvider;
import '../../../services/mail/alias_service.dart' show aliasServiceProvider;
import '../../../services/mail/auto_reply_status.dart' show autoReplyStatusProvider;
import '../../../services/mail/auto_responder_service.dart';
import '../../../services/mail/signature_service.dart' show signatureChoicesProvider;
import '../../../services/mail/special_folders.dart';
import '../../../services/mail/own_addresses.dart';
import '../../../services/device/phone_mirror_service.dart' show phoneMirrorProvider;
import '../../../core/utils/text_safe.dart';
import '../../../core/utils/symbol_fonts.dart';
import '../../../services/sync/imap_push_service.dart';
import '../../../services/security/device_security_service.dart';
import '../../../services/sync/sync_service.dart';
import '../../../services/mail/engine/mail_engine_service.dart';
import '../../../services/mail/email_actions_service.dart' show findLocalTwin;
import '../../../services/mail/dav/dav_pim_service.dart' show DavPimService;
import '../../../services/mail/oauth/oauth_revocation.dart';
import '../../../services/mail/transport_capabilities.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' show min;
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:drift/drift.dart';

import '../../../data/database/app_database.dart';
import '../../../data/models/account_model.dart';
import '../../../core/errors/app_exceptions.dart';
import '../../../data/models/email_model.dart';
import '../../../data/models/contact_model.dart' show ContactSource;
import '../../../data/models/folder_model.dart';
import '../../../data/providers/database_provider.dart';
import '../../../core/logging/app_logger.dart';
import '../../../core/logging/perf_mark.dart';
import '../../../core/security/secure_storage_service.dart';
import '../../../core/security/security_utils.dart' show SecurityUtils;
import '../../../features/settings/providers/settings_provider.dart';
import '../../settings/providers/account_groups_provider.dart';
import '../../../services/mail/attachment_cache_service.dart' show attachmentCacheProvider;
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/utils/text_entities.dart';
import '../../../services/mail/conversation_counter.dart';
import '../../../services/mail/focus_mode_service.dart' show focusModeProvider;
import '../../../services/security/smime_service.dart' show smimeServiceProvider;
import '../../../services/security/managed_config.dart';
import '../../../services/security/remote_wipe_service.dart' show remoteWipeProvider;
import '../../../services/security/remote_wipe_tasks.dart';
import '../../../services/assignments/assignment_service.dart' show AssignmentService;
import '../../../services/mail/draft_files.dart' show DraftFiles;
import '../../../services/notifications/ios_notify_extension.dart' show IosNotifyExtension;
import '../../../services/notifications/notification_service.dart' show notificationServiceProvider;
import '../../../services/notifications/reminder_scheduler_service.dart' show reminderSchedulerProvider;
import '../../../services/home_widget_service.dart' show HomeWidgetService;
import '../../compose/minimized_compose.dart' show minimizedComposeProvider;
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../services/mail/draft_sync_service.dart' show DraftSyncService;
import '../../../l10n/app_localizations.dart';
import '../../../core/utils/encoded_words.dart';
import 'smart_folders.dart';
import '../../../services/mail/mail_search_query.dart';
import '../../../services/background/work_scheduler.dart';
import '../../../services/search/attachment_text_index.dart' show attachmentTextIndexProvider;

// ════════════════════════ АККАУНТЫ ════════════════════════

/// Провайдер списка аккаунтов
/// Запрос «открыть поиск по почте» (горячая клавиша на десктопе): список
/// писем слушает изменения счётчика.
final mailSearchRequestProvider = StateProvider<int>((ref) => 0);

/// Где искать текст запроса: везде, в отправителе или в получателях
/// (кнопки «Везде / От кого / Кому» под строкой поиска, 05.12.2026).
/// Закрыли поиск — снова «Везде».
final mailSearchFieldProvider = StateProvider<MailSearchField>((ref) => MailSearchField.any);

/// Письма, которые только что вернули («Вернуть»): лента один раз
/// подсвечивает их строки, чтобы возврат было видно (docs/design/MOTION.md).
abstract final class RestoredMails {
  static final _at = <String, DateTime>{};

  static void mark(String key) => _at[key] = DateTime.now();

  /// Строка показывается впервые после возврата (прокрутили к ней позже —
  /// уже не подсвечивать).
  static bool take(String key) {
    final t = _at.remove(key);
    return t != null && DateTime.now().difference(t) < const Duration(seconds: 2);
  }
}

/// Где искать (ревью 01.01.2027, UI-04): один ящик, группа или все ящики
/// (оба поля пусты).
typedef MailScope = ({String? accountId, String? groupId});

/// Что сейчас открыто в ленте — группа, «Все ящики» или один ящик.
final mailViewScopeProvider = Provider<MailScope>((ref) {
  final group = ref.watch(activeGroupIdProvider);
  if (group != null && ref.watch(accountGroupsProvider).any((g) => g.id == group)) return (accountId: null, groupId: group);
  if (ref.watch(allAccountsModeProvider)) return (accountId: null, groupId: null);
  return (accountId: ref.watch(activeAccountProvider.select((a) => a?.id)), groupId: null);
});

/// Выбрано над результатами поиска; null — там, что открыто. Само место
/// поиска не расширяется: на другие ящики — только по выбору человека.
final mailSearchScopeProvider = StateProvider<MailScope?>((ref) => null);

/// Ящики места [scope] из [accounts].
List<AccountModel> accountsOfScope(MailScope scope, List<AccountModel> accounts, List<AccountGroup> groups) {
  if (scope.accountId != null) return [for (final a in accounts) if (a.id == scope.accountId) a];
  if (scope.groupId == null) return accounts;
  final ids = groups.where((g) => g.id == scope.groupId).firstOrNull?.accountIds ?? const <String>[];
  return [for (final a in accounts) if (ids.contains(a.id)) a];
}

/// Запрос «открыть папки» — повторное нажатие «Почта» в нижней панели
/// (панель по образцу Ogneliss Dialer: «Почта» — она же «Папки»).
final mailDrawerRequestProvider = StateProvider<int>((ref) => 0);

/// Открыть меню папок, когда экран почты появится (переход из другого
/// раздела по нажатию на аватар ящика в нижней панели).
final mailDrawerPendingProvider = StateProvider<bool>((ref) => false);

/// Двойной щелчок по письму в ленте (компьютер, 14.11.2026, замечание владельца
/// 14.11.2026): письмо — в отдельное окно, как в Outlook. Ленте окно не
/// открыть — нужно уже загруженное письмо с картинками; его берёт панель
/// письма справа, когда загрузит это письмо. Запрос старше [freshFor] не
/// исполняется: письмо так и не открылось в панели (беседа, черновик).
typedef MessageWindowRequest = ({String accountId, String emailId, DateTime at});

final messageWindowRequestProvider = StateProvider<MessageWindowRequest?>((ref) => null);

const messageWindowRequestFreshFor = Duration(seconds: 15);

/// Меняется при постановке/снятии «На контроле» — «Мой день» перечитывает.
final controlRevisionProvider = StateProvider<int>((ref) => 0);

/// Меняется, когда письмо отложено («Посмотреть позже») или снято.
final laterRevisionProvider = StateProvider<int>((ref) => 0);

/// Сколько ящиков Exchange скрыто в сборке без Exchange (1.8.5).
int hiddenExchangeAccounts = 0;

/// Ящики, скрытые правилами организации (MDM `allowed_domains`, план
/// 08.11.2026 п. 1): адреса для пояснения в настройках. Данные остаются на
/// устройстве и вернутся, если организация разрешит домен.
List<String> hiddenByPolicyAccounts = const [];

final accountsProvider =
    StateNotifierProvider<AccountsNotifier, List<AccountModel>>((ref) {
  final db = ref.watch(databaseProvider);
  final secureStorage = ref.watch(secureStorageProvider);
  final notifier = AccountsNotifier(db, secureStorage, ref);
  // Организация поменяла список разрешённых доменов — список ящиков заново.
  void onDomains() => unawaited(notifier.reload());
  ManagedPolicy.allowedDomainsChanged.addListener(onDomains);
  ref.onDispose(() => ManagedPolicy.allowedDomainsChanged.removeListener(onDomains));
  return notifier;
});

/// Текущий активный аккаунт
/// Аккаунт по id, иначе — активный. Экраны настроек аккаунта (автоответ,
/// синхронизация папок, подписи, правила) открываются из экрана аккаунта с
/// его id и должны работать с ним, а не с тем, что выбран в списке писем.
/// Время последней успешной синхронизации аккаунта — прямо из БД. Через
/// список аккаунтов его не проводим: каждое обновление списка пересоздаёт
/// провайдер писем, и список дёргался бы после каждой синхронизации.
final lastSyncAtProvider = StreamProvider.family<DateTime?, String>((ref, accountId) {
  final db = ref.watch(databaseProvider);
  return (db.select(db.accounts)..where((a) => a.id.equals(accountId)))
      .watchSingleOrNull()
      .map((r) => r?.lastSyncAt);
});

final accountOrActiveProvider = Provider.family<AccountModel?, String?>((ref, id) {
  if (id != null) {
    final found = ref.watch(accountsProvider).where((a) => a.id == id).firstOrNull;
    if (found != null) return found;
  }
  return ref.watch(activeAccountProvider);
});

final activeAccountProvider = Provider<AccountModel?>((ref) {
  final accounts = ref.watch(accountsProvider);
  final settings = ref.watch(settingsProvider);
  if (accounts.isEmpty) return null;

  if (settings.activeAccountId != null) {
    final found = accounts.where((a) => a.id == settings.activeAccountId).firstOrNull;
    if (found != null) return found;
  }

  return accounts.firstWhere((a) => a.isPrimary, orElse: () => accounts.first);
});

/// Ящик, с которого уходит новое письмо (26.12.2026): открыт один ящик —
/// он; «Все ящики» — основной; группа — основной, если он в ней, иначе её
/// первый. Раньше во «Всех ящиках» и группе — последний открытый, то есть
/// случайный, а «основной» ни на что не влиял.
final newMailAccountProvider = Provider<AccountModel?>((ref) {
  final active = ref.watch(activeAccountProvider);
  final group = ref.watch(activeGroupAccountIdsProvider);
  if (group.isEmpty && !ref.watch(allAccountsModeProvider)) return active;
  final from = [
    for (final a in ref.watch(accountsProvider))
      if (a.isActive && !a.isOnlineArchive && (group.isEmpty || group.contains(a.id))) a,
  ];
  if (from.isEmpty) return active;
  return from.where((a) => a.isPrimary).firstOrNull ?? from.first;
});

/// Непрочитанные «Всей почты» по набору аккаунтов (ключ — id через запятую,
/// пустая строка — ни одного). Живой поток из базы: прочитали письмо —
/// число уменьшилось сразу, а не после следующей синхронизации.
final unifiedUnreadByKeyProvider = StreamProvider.family<int, String>((ref, key) {
  final db = ref.watch(databaseProvider);
  final ids = key.isEmpty ? const <String>[] : key.split(',');
  return db.watchUnifiedUnreadCount(ids);
});

/// Значок на вкладке «Почта»: непрочитанные «Всей почты» всех включённых
/// ящиков — то же число, что у строки «Все аккаунты» в меню папок.
///
/// Раньше — сумма `accounts.unread_count`: поле обновлялось только в конце
/// синхронизации, включало архив и виртуальные папки Gmail (одно письмо
/// считалось несколько раз) и не совпадало ни с одним числом на экране.
final totalUnreadCountProvider = Provider<int>((ref) {
  final key = ref.watch(accountsProvider.select(
      (list) => [for (final a in list) if (a.isActive) a.id].join(',')));
  return ref.watch(unifiedUnreadByKeyProvider(key)).value ?? 0;
});

class AccountsNotifier extends StateNotifier<List<AccountModel>> {
  final AppDatabase _db;
  final SecureStorageService _secureStorage;
  final Ref? _ref;

  AccountsNotifier(this._db, this._secureStorage, [this._ref]) : super([]) {
    _loadAccounts();
  }

  /// Правила организации сейчас: в приложении — от уведомителя правил, в
  /// фоновом изоляте (он их не читает) — сохранённые.
  ManagedPolicy _policy() {
    if (ManagedPolicy.current.isManaged) return ManagedPolicy.current;
    try {
      final prefs = _ref?.read(sharedPrefsProvider);
      return ManagedPolicy.fromPrefs(prefs);
    } catch (_) {
      return ManagedPolicy.current;
    }
  }

  /// Публичная загрузка аккаунтов из БД (await). Нужна фоновому изоляту
  /// (WorkManager): там контейнер создаётся заново и конструкторная загрузка
  /// (`_loadAccounts`) ещё не завершена к моменту синка.
  Future<void> reload() => _loadAccounts();

  /// Первая загрузка списка закончилась (успешно или нет). Экран, открытый
  /// сразу после запуска (письмо из уведомления, «Написать» из виджета),
  /// ждёт её, а не считает ящик удалённым.
  Future<void> get loaded => _firstLoad.future;
  final Completer<void> _firstLoad = Completer<void>();

  /// Снять отметку «вход не удался» (после повторного входа) — синхронизация
  /// и push снова включатся для аккаунта.
  Future<void> clearAuthFailure(String accountId) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
        .write(const AccountsCompanion(authFailedAt: Value(null)));
    try {
      _ref?.read(mailEngineServiceProvider).disconnect(accountId);
    } catch (_) {}
    await _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    try {
      final rows = await (_db.select(_db.accounts)
            // Порядок из настроек; при равном (старые ящики — все 0) —
            // по дате добавления, чтобы порядок не прыгал.
            ..orderBy([
              (a) => OrderingTerm(expression: a.sortOrder, mode: OrderingMode.asc),
              (a) => OrderingTerm(expression: a.createdAt, mode: OrderingMode.asc),
            ]))
          .get();
      // Сборка без Exchange (1.8.5): ящики Exchange скрыты, данные остаются.
      final hidden = rows.where((r) => exchangeHidden(AccountType.values[r.type])).length;
      hiddenExchangeAccounts = hidden;

      // Правила организации (MDM, план 08.11.2026 п. 1): `allowed_domains`
      // действует и на уже добавленные ящики, не только при добавлении.
      // Ящик чужого домена скрыт и не синхронизируется; данные остаются.
      // В фоновом изоляте правила — из сохранённых (ManagedPolicy.fromPrefs):
      // уведомлений от системы там нет.
      final policy = _policy();
      final blocked = [
        for (final r in rows)
          if (!exchangeHidden(AccountType.values[r.type]) && !policy.allowsAccount(r.email)) r.email,
      ];
      hiddenByPolicyAccounts = List.unmodifiable(blocked);
      if (blocked.isNotEmpty) {
        AppLogger.info('Ящики скрыты правилами организации: ${blocked.length}');
      }

      // Ящик ждёт удалённого стирания (команда принята, очистка прервалась
      // или ещё идёт): в приложении его уже нет, синхронизации тоже.
      final wiping = RemoteWipeTasks.pending();

      state = rows
          .where((r) =>
              !exchangeHidden(AccountType.values[r.type]) &&
              policy.allowsAccount(r.email) &&
              // Отозван организацией: стирается (RemoteWipeService.obeyPolicy).
              !policy.revoked(r.email) &&
              !RemoteWipeTasks.blocks(r.id, parentId: r.parentAccountId, tasks: wiping))
          .map(_modelOf)
          .toList();

      // Приглушённые цвета — в базу (один раз).
      for (final r in rows) {
        final m = _mutedColors[r.colorValue];
        if (m != null) {
          await (_db.update(_db.accounts)..where((x) => x.id.equals(r.id)))
              .write(AccountsCompanion(colorValue: Value(m)));
        }
      }
      await _assignDistinctColors();
      AppLogger.info('Загружено ${state.length} аккаунтов');
    } catch (e, stack) {
      AppLogger.error('Ошибка загрузки аккаунтов', e, stack);
    } finally {
      if (!_firstLoad.isCompleted) _firstLoad.complete();
    }
  }

  /// Ящик из строки базы.
  AccountModel _modelOf(Account row) => AccountModel(
        id: row.id,
        type: AccountType.values[row.type],
        email: row.email,
        displayName: row.displayName,
        username: row.username,
        domain: row.domain,
        exchangeServer: row.exchangeServer,
        exchangeAuthMethod: row.exchangeAuthMethod != null
            ? ExchangeAuthMethod.values[row.exchangeAuthMethod!]
            : null,
        ewsUrl: row.ewsUrl,
        imapServer: row.imapServer,
        imapPort: row.imapPort,
        imapEncryption: row.imapEncryption != null
            ? EncryptionType.values[row.imapEncryption!]
            : null,
        smtpServer: row.smtpServer,
        smtpPort: row.smtpPort,
        smtpEncryption: row.smtpEncryption != null
            ? EncryptionType.values[row.smtpEncryption!]
            : null,
        syncInterval: SyncInterval.values[row.syncInterval],
        syncOnlyWifi: row.syncOnlyWifi,
        // Предел организации (MDM max_sync_days, 2.2.0).
        syncDays: _policy().capSyncDays(row.syncDays),
        isActive: row.isActive,
        authFailedAt: row.authFailedAt,
        sharedMailboxEmail: row.sharedMailboxEmail,
        parentAccountId: row.parentAccountId,
        accountKind: row.accountKind,
        isPrimary: row.isPrimary,
        // Цвета прежней яркой палитры (и старый жёлтый по умолчанию) —
        // приглушённые; свои цвета вне палитры не трогаем.
        colorValue: _mutedColors[row.colorValue] ?? row.colorValue,
        avatarUrl: row.avatarUrl,
        signatureId: row.signatureId,
        certificatePath: row.certificatePath,
        createdAt: row.createdAt,
        lastSyncAt: row.lastSyncAt,
        unreadCount: row.unreadCount,
      );

  /// Цвета аккаунтов: различимые, белый текст читается на каждом.
  /// Первые восемь — прежние (порядок не менять: по нему раздаются цвета
  /// новым ящикам). Белый или чёрный текст поверх подбирается по яркости
  /// (onAccountColor), поэтому в палитре есть и светлые цвета.
  static const accountPalette = <int>[
    0xFF2F5C93, // синий (фирменный, приглушённый)
    0xFFB9773F, // охра
    0xFF4B7D58, // зелёный
    0xFF7A5C92, // фиолетовый
    0xFFA4554F, // красный
    0xFF3E7F86, // бирюзовый
    0xFF77604F, // коричневый
    0xFF51609C, // индиго
    0xFF9E5A76, // малиновый
    0xFFB89A4C, // горчичный
    0xFF7D9658, // салатовый
    0xFF4D88B4, // голубой
    0xFF675B98, // тёмно-фиолетовый
    0xFF3F6B64, // тёмно-бирюзовый
    0xFFAD6A4F, // кирпичный
    0xFF5E717B, // серо-синий
    0xFF7B7747, // оливковый
    0xFF8E5068, // вишнёвый
    0xFF34507A, // тёмно-синий
    0xFF3B4347, // графит
    // 1.6.2: ещё 12 спокойных цветов (замечание 13.10.2026: «можно
    // добавить больше цветов»).
    0xFF6A8CAF, // стальной голубой
    0xFF2E6E8E, // морской
    0xFF5C9A8C, // мятный
    0xFF4F6B3A, // хвойный
    0xFF8A9A5B, // шалфей
    0xFFC08A5A, // карамельный
    0xFF9C8A6E, // бежевый
    0xFFB3676E, // пыльная роза
    0xFF8B3F3F, // бордовый
    0xFF8C7AA8, // лавандовый
    0xFF6E4F7A, // сливовый
    0xFF757575, // серый
  ];

  /// Прежняя яркая палитра → приглушённая (замечание 09.10.2026: цвета
  /// ящиков слишком яркие и отвлекают от остального интерфейса).
  static const _mutedColors = <int, int>{
    0xFF1D4F91: 0xFF2F5C93, 0xFFE07A1F: 0xFFB9773F, 0xFF2E7D32: 0xFF4B7D58,
    0xFF8E24AA: 0xFF7A5C92, 0xFFC62828: 0xFFA4554F, 0xFF00838F: 0xFF3E7F86,
    0xFF6D4C41: 0xFF77604F, 0xFF3949AB: 0xFF51609C, 0xFFD81B60: 0xFF9E5A76,
    0xFFF9A825: 0xFFB89A4C, 0xFF7CB342: 0xFF7D9658, 0xFF039BE5: 0xFF4D88B4,
    0xFF5E35B1: 0xFF675B98, 0xFF00695C: 0xFF3F6B64, 0xFFF4511E: 0xFFAD6A4F,
    0xFF546E7A: 0xFF5E717B, 0xFF827717: 0xFF7B7747, 0xFFAD1457: 0xFF8E5068,
    0xFF0D47A1: 0xFF34507A, 0xFF263238: 0xFF3B4347, 0xFFFFC928: 0xFF2F5C93,
  };

  /// У всех аккаунтов был один цвет по умолчанию — отличить ящики было
  /// нельзя. Аккаунтам с одинаковым цветом раздаём разные из палитры
  /// (первый сохраняет свой). Выбранные пользователем цвета не повторяются.
  Future<void> _assignDistinctColors() async {
    final used = <int>{};
    final next = <AccountModel>[];
    var changed = false;
    for (final a in state) {
      var c = a.colorValue;
      if (used.contains(c)) {
        c = accountPalette.firstWhere((p) => !used.contains(p),
            orElse: () => accountPalette[used.length % accountPalette.length]);
        await (_db.update(_db.accounts)..where((x) => x.id.equals(a.id)))
            .write(AccountsCompanion(colorValue: Value(c)));
        changed = true;
      }
      used.add(c);
      next.add(c == a.colorValue ? a : a.copyWith(colorValue: c));
    }
    if (changed) state = next;
  }

  /// Цвет аккаунта (экран аккаунта).
  Future<void> setAccountColor(String accountId, int color) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
        .write(AccountsCompanion(colorValue: Value(color)));
    state = [for (final a in state) a.id == accountId ? a.copyWith(colorValue: color) : a];
  }

  /// Фото аккаунта (из адресной книги организации или профиля Google).
  Future<void> setAccountPhoto(String accountId, String? photo) async {
    if (state.where((a) => a.id == accountId).firstOrNull?.avatarUrl == photo) return;
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
        .write(AccountsCompanion(avatarUrl: Value(photo)));
    state = [for (final a in state) a.id == accountId ? a.copyWith(avatarUrl: photo) : a];
  }

  /// Добавить аккаунт (пароль сохраняется в secure storage)
  Future<void> addAccount(AccountModel account, {String? password}) async {
    // Политика организации (MDM, 1.10.5): только ящики разрешённых доменов —
    // при любом способе входа (пароль, Google, Microsoft…).
    final mdm = ManagedPolicy.current;
    if (!account.isOnlineArchive && !mdm.allowsAccount(account.email)) {
      throw AccountNotAllowedException(domains: mdm.allowedDomains.join(', '));
    }
    if (mdm.revoked(account.email)) throw const AccountRevokedException();
    // Ждёт полная очистка: новый ящик стёрла бы и она — сначала закончить.
    if (RemoteWipeTasks.devicePending &&
        !await (_ref?.read(remoteWipeProvider).resume() ?? Future.value(false))) {
      throw const AuthException(technicalMessage: 'не завершена удалённая очистка устройства');
    }
    // Защита от дублей: один и тот же email повторно не добавляем. Архив
    // Exchange (1.6.49) — с адресом основного ящика: для него — по id.
    final dup = account.isOnlineArchive
        ? state.any((a) => a.id == account.id)
        : state.any(
            (a) => !a.isOnlineArchive && a.email.trim().toLowerCase() == account.email.trim().toLowerCase(),
          );
    if (dup) {
      throw AccountAlreadyExistsException(email: account.email);
    }
    try {
      if (password != null) {
        await _secureStorage.saveAccountPassword(account.id, password);
      }
      // Новому ящику — свободный цвет палитры.
      final usedColors = state.map((a) => a.colorValue).toSet();
      if (usedColors.contains(account.colorValue)) {
        account = account.copyWith(
            colorValue: accountPalette.firstWhere((c) => !usedColors.contains(c),
                orElse: () => accountPalette[state.length % accountPalette.length]));
      }

      // Новый ящик — в конец списка (порядок задаётся в настройках).
      final maxOrder = await _db
          .customSelect('SELECT COALESCE(MAX(sort_order), -1) AS m FROM accounts')
          .map((r) => r.read<int>('m'))
          .getSingle();
      await _db.into(_db.accounts).insert(AccountsCompanion.insert(
            id: account.id,
            sortOrder: Value(maxOrder + 1),
            type: account.type.index,
            email: account.email,
            displayName: account.displayName,
            username: account.username,
            domain: Value(account.domain),
            exchangeServer: Value(account.exchangeServer),
            exchangeAuthMethod: Value(account.exchangeAuthMethod?.index),
            ewsUrl: Value(account.ewsUrl),
            imapServer: Value(account.imapServer),
            imapPort: Value(account.imapPort),
            imapEncryption: Value(account.imapEncryption?.index),
            smtpServer: Value(account.smtpServer),
            smtpPort: Value(account.smtpPort),
            smtpEncryption: Value(account.smtpEncryption?.index),
            syncInterval: Value(account.syncInterval.index),
            syncOnlyWifi: Value(account.syncOnlyWifi),
            syncDays: Value(account.syncDays),
            isActive: Value(account.isActive),
            isPrimary: Value(account.isPrimary),
            colorValue: Value(account.colorValue),
            // Общий ящик: без этих полей после перезапуска он становился
            // обычным аккаунтом без пароля и не синхронизировался.
            sharedMailboxEmail: Value(account.sharedMailboxEmail),
            parentAccountId: Value(account.parentAccountId),
            createdAt: account.createdAt,
          ));

      state = [...state, account];
      AppLogger.info('Аккаунт добавлен: ${account.email}');
      // Первая синхронизация — сразу (1.9.x, журнал владельца 31.10.2026).
      // Её ждали от проверки при возврате в приложение, но после входа через
      // браузер (OAuth: Outlook, Gmail, Яндекс) приложение возвращается
      // раньше, чем ящик записан, — письма появлялись только по «обновить»
      // или через 5 минут, по таймеру.
      final ref = _ref;
      if (ref != null && !AppLogger.isBackground) {
        final added = account;
        unawaited(Future<void>(() => ref.read(syncServiceProvider).syncNewAccount(added)).catchError(
            (Object e) => AppLogger.warning('Первая синхронизация ${SecurityUtils.maskEmail(added.email)}: $e')));
      }
    } catch (e, stack) {
      AppLogger.error('Ошибка добавления аккаунта', e, stack);
      rethrow;
    }
  }

  /// Удалить аккаунт и все связанные данные.
  ///
  /// Всё в одной транзакции: раньше удаление шло по шагам, и ошибка внешнего
  /// ключа (у аккаунта были поручения) оставляла его наполовину удалённым —
  /// без писем и паролей, но в списке. Контакты, заметки, поручения,
  /// поисковый индекс, состояние синхронизации и кэш вложений тоже удаляются:
  /// данные ящика не должны оставаться на устройстве после его удаления.
  Future<void> removeAccount(String accountId) async {
    // Ящик организации закреплён (MDM account_locked): не удаляется ни
    // откуда (экран ящика, меню, ссылки). Команда администратора стирает и
    // его — другим входом ([eraseByCommand]).
    final locked = state.where((a) => a.id == accountId).firstOrNull;
    if (locked != null && _policy().lockedAccount(locked.email)) {
      AppLogger.info('MDM: ящик организации закреплён — не удаляется');
      return;
    }
    // Общие ящики, открытые через этот аккаунт, без его пароля не работают —
    // удаляются вместе с ним.
    for (final child in state.where((a) => a.parentAccountId == accountId).toList()) {
      await removeAccount(child.id);
    }
    await _erase(accountId, byCommand: false);
  }

  /// Стереть ящик и его общие ящики по команде сервера (удалённое стирание).
  /// Запрет `account_locked` здесь не действует: он — для человека, а
  /// команду дал администратор. Список ящиков берётся из базы: в памяти
  /// скрытых ящиков (ждут стирания, чужой домен) нет.
  ///
  /// true — данных ящика на устройстве не осталось (проверено); false —
  /// нужен повтор. Повтор безвреден, в том числе когда строк уже нет.
  Future<bool> eraseByCommand(String accountId) async {
    var ok = true;
    try {
      final children = await (_db.select(_db.accounts)..where((a) => a.parentAccountId.equals(accountId))).get();
      for (final c in children) {
        if (c.id != accountId && !await eraseByCommand(c.id)) ok = false;
      }
    } catch (e, st) {
      AppLogger.error('Стирание: список общих ящиков не прочитан', e, st);
      ok = false;
    }
    return await _erase(accountId, byCommand: true) && ok;
  }

  /// Убрать из списка ящики, которые ждут удалённого стирания, — сразу, без
  /// чтения базы.
  void hideWiping() {
    final tasks = RemoteWipeTasks.pending();
    if (tasks.isEmpty) return;
    final left = [
      for (final a in state)
        if (!RemoteWipeTasks.blocks(a.id, parentId: a.parentAccountId, tasks: tasks)) a,
    ];
    if (left.length != state.length) state = left;
  }

  /// Общий путь удаления ящика. true — всё, что относится к ящику, стёрто.
  Future<bool> _erase(String accountId, {required bool byCommand}) async {
    // Ящик исчезает из приложения сразу (замечание 09.10.2026: удаление
    // «срабатывало со второго нажатия» — первое долго ждало сети и базы,
    // а на экране ничего не менялось). Синхронизация удалённого ящика больше
    // не запускается; данные стираются следом.
    final shown = state.where((a) => a.id == accountId).firstOrNull;
    var removed = shown;
    if (shown != null) state = state.where((a) => a.id != accountId).toList();
    // Шаг, который не удался, не отменяет остальные, но стирание по команде
    // тогда не считается завершённым.
    var ok = true;
    var rowsGone = false;
    Future<void> step(String what, Future<void> Function() run) async {
      try {
        await run();
      } catch (e) {
        ok = false;
        AppLogger.warning('Удаление ящика: $what — $e');
      }
    }

    try {
      if (removed == null) {
        final row = await (_db.select(_db.accounts)..where((a) => a.id.equals(accountId))).getSingleOrNull();
        if (row != null) removed = _modelOf(row);
      }
      final gone = removed;
      // Сеанс ActiveSync — по адресу, а его после удаления строки не узнать.
      if (gone != null) {
        await step('сеанс ActiveSync', () async =>
            (await SharedPreferences.getInstance()).remove('eassession_${gone.email.toLowerCase()}'));
      }
      // Push (IMAP IDLE, EAS Ping, EWS) держит свои соединения: без остановки
      // он продолжал входить на сервер уже удалённого ящика.
      try {
        await _ref?.read(imapPushServiceProvider).stopForAccount(accountId).timeout(const Duration(seconds: 5));
      } catch (_) {}
      try {
        _ref?.read(mailEngineServiceProvider).disconnect(accountId);
      } catch (_) {}
      // Показанные и отложенные уведомления — с темами и отправителями.
      try {
        await _ref
            ?.read(notificationServiceProvider)
            .cancelAccount(accountId)
            .timeout(const Duration(seconds: 10));
      } catch (_) {}
      // Контакты и календарь ящика в телефоне — удалить вместе с ящиком.
      try {
        if (gone != null) await _ref?.read(phoneMirrorProvider).forget(gone).timeout(const Duration(seconds: 20));
      } catch (_) {}
      // Файлы черновиков и поручений лежат в папках по их id — после
      // удаления строк узнать, чьи они, нельзя.
      final drafts = await _idsOf(
          "SELECT id FROM emails WHERE account_id = ? AND attachments_json LIKE '%\"draftFile\"%'", [accountId]);
      final works = await _idsOf('SELECT id FROM assignments WHERE account_id = ?', [accountId]);
      // Идущая синхронизация могла держать базу — несколько попыток.
      for (var attempt = 1;; attempt++) {
        try {
          await _deleteAccountRows(accountId);
          break;
        } catch (e) {
          if (attempt >= 3) rethrow;
          AppLogger.warning('Удаление ящика: попытка $attempt не удалась ($e) — повтор');
          await Future<void>.delayed(Duration(seconds: attempt));
        }
      }
      rowsGone = true;
      if (gone != null) {
        try {
          await OAuthRevocation.revoke(gone, _secureStorage).timeout(const Duration(seconds: 10));
        } catch (_) {}
      }
      await step('пароли и токены', () async {
        await _secureStorage.deleteAccountTokens(accountId);
        await _secureStorage.deleteAccountPassword(accountId);
      });
      // Закрытый ключ S/MIME и пароль к нему (07.11.2026, аудит: оставались
      // в защищённом хранилище после удаления ящика).
      await step('ключ S/MIME', () async => _ref?.read(smimeServiceProvider).removeIdentity(accountId));
      for (final id in drafts) {
        if (!await DraftFiles.remove(id)) ok = false;
      }
      if (!await AssignmentService.removeFiles(works)) ok = false;
      // Прошлый проход мог прерваться между строками и файлами: чьи они, уже
      // не узнать — убираются все папки, которых нет в базе. Кроме самых
      // свежих: у письма другого ящика папка появляется раньше строки.
      if (byCommand) {
        final live = await _idsOf('SELECT id FROM emails WHERE attachments_json IS NOT NULL', const []);
        if (!await DraftFiles.sweep(live.toSet(), minAge: const Duration(minutes: 1))) ok = false;
        final liveWorks = await _idsOf('SELECT id FROM assignments', const []);
        if (!await AssignmentService.sweepFiles(liveWorks.toSet(), minAge: const Duration(minutes: 1))) ok = false;
      }
      await clearSyncState(accountId);
      await DavPimService.forgetAccount(accountId);
      await OwnAddresses.forget(accountId);
      try {
        final m = _ref?.read(minimizedComposeProvider);
        if (m != null) {
          await _ref?.read(minimizedComposeProvider.notifier).remove([
            for (final l in m)
              if (l.accountId == accountId) l.draftId,
          ]);
        }
      } catch (_) {}
      await step('настройки ящика', () async {
        final p = await SharedPreferences.getInstance();
        // Уведомления по папкам этого ящика (1.7.2).
        await FolderNotify.forgetAccount(p, accountId);
        // Беседы без уведомлений (1.8.13).
        await ConversationNotify.forgetAccount(p, accountId);
        // Выбранные вручную папки «Архив» и «Спам» (1.7.2+106).
        await SpecialFolders.forgetAccount(p, accountId);
        await _forgetPrefs(p, accountId);
        _ref?.invalidate(autoResponderProvider);
        // Эти таблицы держатся и в памяти: следующая запись вернула бы
        // удалённое.
        _ref?.invalidate(aliasServiceProvider);
        _ref?.invalidate(autoReplyStatusProvider);
        _ref?.invalidate(signatureChoicesProvider);
        _ref?.invalidate(folderOrderProvider);
        OwnAddresses.refreshAliases();
      });
      await step('кэш вложений', () async {
        final cache = _ref?.read(attachmentCacheProvider);
        if (cache == null) return;
        // Команда приходит и в фоне, и до загрузки индекса при запуске.
        if (byCommand) await cache.ensureLoaded();
        await cache.removeForAccount(accountId);
      });

      state = state.where((a) => a.id != accountId).toList();
      AppLogger.info('Аккаунт и все данные удалены: $accountId');
      // Последний ящик удалён — администратор устройства (тайм-аут экрана по
      // политике) больше не нужен и мешал бы удалить приложение.
      // Команда может прийти раньше, чем список загрузился, — смотрим в базу.
      if (byCommand ? (await _db.select(_db.accounts).get()).isEmpty : state.isEmpty) {
        try {
          await _ref?.read(deviceSecurityServiceProvider).removeAdmin();
        } catch (_) {}
      }
      final outside = _forgetOutside(accountId);
      if (byCommand) {
        await outside.timeout(const Duration(seconds: 30), onTimeout: () {});
      } else {
        unawaited(outside);
      }
      if (byCommand && await _db.hasAccountData(accountId)) {
        AppLogger.warning('Удаление ящика: в базе остались его строки');
        ok = false;
      }
      return ok;
    } catch (e, stack) {
      AppLogger.error('Ошибка удаления аккаунта', e, stack);
      // Данные не стёрлись — ящик возвращается в список, а не «воскресает»
      // молча после перезапуска. По команде — не возвращается: он скрыт, пока
      // есть задание на стирание, и очистка повторится.
      if (!byCommand && !rowsGone && shown != null && !state.any((a) => a.id == accountId)) state = [...state, shown];
      return false;
    }
  }

  Future<List<String>> _idsOf(String sql, List<String> args) async => [
        for (final r in await _db.customSelect(sql, variables: [for (final a in args) Variable.withString(a)]).get())
          r.read<String>('id'),
      ];

  /// Настройки, в ключе которых есть id ящика: состояние синхронизации,
  /// своя карточка, данные виджета ящика и т. п. Раньше стирались только
  /// перечисленные поимённо, и новые ключи забывались.
  static Future<void> _forgetPrefs(SharedPreferences p, String accountId) async {
    final own = RegExp('(^|[_:/|])${RegExp.escape(accountId)}(\$|[_:/|])');
    for (final k in p.getKeys().toList()) {
      if (own.hasMatch(k)) await p.remove(k);
    }
    // Общие списки, где у записи есть id ящика: отложенные действия и ответы
    // из уведомлений (с текстом), нажатия в виджетах, спорные правки,
    // поручения «на контроль», порядок ящиков. Записи остальных ящиков целы.
    final mention = RegExp('(^|[^A-Za-z0-9])${RegExp.escape(accountId)}(\$|[^A-Za-z0-9])');
    for (final k in p.getKeys().toList()) {
      final v = p.get(k);
      if (v is List) {
        final all = v.whereType<String>().toList();
        final left = [for (final x in all) if (!mention.hasMatch(x)) x];
        if (left.length != all.length) await p.setStringList(k, left);
      } else if (v is String && v.startsWith('[') && mention.hasMatch(v)) {
        try {
          final all = jsonDecode(v) as List;
          final left = [for (final x in all) if (!mention.hasMatch(jsonEncode(x))) x];
          if (left.length != all.length) await p.setString(k, jsonEncode(left));
        } catch (_) {}
      } else if (v is String && v.startsWith('{') && mention.hasMatch(v)) {
        // Таблицы «ящик — значение» (ревизия 02.01.2027): адреса «от имени»,
        // состояние автоответа, выбор подписей, порядок папок.
        try {
          final next = jsonEncode(_without(jsonDecode(v) as Map, mention));
          if (next == '{}') {
            await p.remove(k);
          } else if (next != v) {
            await p.setString(k, next);
          }
        } catch (_) {}
      }
    }
    await AutoResponderNotifier.forgetAccount(p, accountId);
  }

  /// [m] без записей ящика: его id — в ключе, в строке списка или внутри
  /// записи. Простые значения самой таблицы остаются: это настройки
  /// приложения, а не данные ящика.
  static Map<String, Object?> _without(Map m, RegExp mention) => {
        for (final e in m.entries)
          if (!mention.hasMatch('${e.key}') &&
              !(e.value is Map && (e.value as Map).values.any((x) => x is String && mention.hasMatch(x))))
            '${e.key}': switch (e.value) {
              final Map v => _without(v, mention),
              final List v => [for (final x in v) if (!mention.hasMatch(jsonEncode(x))) x],
              final v => v,
            },
      };

  /// Копии данных ящика вне приложения: напоминания о встречах и задачах,
  /// виджеты, настройки расширения уведомлений iPhone. Раньше они жили до
  /// следующей синхронизации — а ящик мог быть последним.
  Future<void> _forgetOutside(String accountId) async {
    final ref = _ref;
    if (ref == null || kIsWeb || !(Platform.isAndroid || Platform.isIOS || Platform.isMacOS)) return;
    try {
      await ref.read(reminderSchedulerProvider).rescheduleAll();
    } catch (_) {}
    try {
      await HomeWidgetService.forgetAccount(ref, accountId);
    } catch (_) {}
    try {
      await IosNotifyExtension.publish(ref.read);
    } catch (_) {}
  }

  Future<void> _deleteAccountRows(String accountId) async {
      await _db.transaction(() async {
        await _db.customStatement('DELETE FROM emails_fts WHERE account_id = ?', [accountId]);
        await (_db.delete(_db.emails)..where((e) => e.accountId.equals(accountId))).go();
        await (_db.delete(_db.folders)..where((f) => f.accountId.equals(accountId))).go();
        await (_db.delete(_db.calendarEvents)..where((c) => c.accountId.equals(accountId))).go();
        await (_db.delete(_db.tasks)..where((t) => t.accountId.equals(accountId))).go();
        await (_db.delete(_db.contacts)..where((c) => c.accountId.equals(accountId))).go();
        await (_db.delete(_db.notes)..where((n) => n.accountId.equals(accountId))).go();
        await (_db.delete(_db.signatures)..where((s) => s.accountId.equals(accountId))).go();
        await (_db.delete(_db.syncQueue)..where((q) => q.accountId.equals(accountId))).go();
        // Отчёты о доставке (адресаты писем) и записи журнала действий ящика.
        await (_db.delete(_db.deliveryStatuses)..where((d) => d.accountId.equals(accountId))).go();
        await (_db.delete(_db.auditLog)..where((l) => l.accountId.equals(accountId))).go();
        // Службы ящика, записи DAV и метки синхронизации.
        await (_db.delete(_db.serviceBindings)..where((t) => t.accountId.equals(accountId))).go();
        await (_db.delete(_db.davResources)..where((t) => t.accountId.equals(accountId))).go();
        await (_db.delete(_db.syncCursors)..where((t) => t.accountId.equals(accountId))).go();
        // Поручения и их подчинённые таблицы (внешние ключи — сначала дети).
        const sub = 'SELECT id FROM assignments WHERE account_id = ?';
        await _db.customStatement(
            'DELETE FROM assignment_votes WHERE proposal_id IN '
            '(SELECT id FROM assignment_proposals WHERE assignment_id IN ($sub))',
            [accountId]);
        for (final t in const [
          'assignment_proposals', 'assignment_participants', 'assignment_events',
          'assignment_meetings', 'assignment_reports',
        ]) {
          await _db.customStatement('DELETE FROM $t WHERE assignment_id IN ($sub)', [accountId]);
        }
        await _db.customStatement('DELETE FROM assignments WHERE account_id = ?', [accountId]);
        await (_db.delete(_db.accounts)..where((a) => a.id.equals(accountId))).go();
      });
  }

  /// Забыть всё состояние синхронизации аккаунта (SyncKey ActiveSync,
  /// состояние дельты EWS, отметки перечитывания календаря) — тогда
  /// следующая синхронизация загрузит ящик с нуля. Ключи лежат в
  /// SharedPreferences: «…_<аккаунт>_<папка>».
  Future<void> clearSyncState(String accountId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      for (final k in prefs.getKeys().toList()) {
        final isSyncKey = k.startsWith('synctok_') || k.startsWith('ews_delta_') || k.startsWith('calfull_');
        if (isSyncKey && k.contains('_${accountId}_') ||
            k == 'calfull_req_$accountId' ||
            k == 'easfolders_$accountId') {
          await prefs.remove(k);
        }
      }
      _ref?.read(mailEngineServiceProvider).disconnect(accountId);
    } catch (e) {
      AppLogger.warning('Сброс состояния синхронизации $accountId: $e');
    }
  }

  /// Обновить аккаунт
  Future<void> updateAccount(AccountModel account) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(account.id)))
        .write(AccountsCompanion(
      displayName: Value(account.displayName),
      // Логин тоже: раньше его нельзя было поменять без удаления ящика.
      username: Value(account.username),
      domain: Value(account.domain),
      exchangeServer: Value(account.exchangeServer),
      ewsUrl: Value(account.ewsUrl),
      imapServer: Value(account.imapServer),
      imapPort: Value(account.imapPort),
      // Шифрование тоже (01.01.2027): изменённое во «Войти снова» действовало
      // только до перезапуска.
      imapEncryption: Value(account.imapEncryption?.index),
      smtpServer: Value(account.smtpServer),
      smtpPort: Value(account.smtpPort),
      smtpEncryption: Value(account.smtpEncryption?.index),
      syncInterval: Value(account.syncInterval.index),
      syncOnlyWifi: Value(account.syncOnlyWifi),
      syncDays: Value(account.syncDays),
      isActive: Value(account.isActive),
      isPrimary: Value(account.isPrimary),
      signatureId: Value(account.signatureId),
    ));

    state = state.map((a) => a.id == account.id ? account : a).toList();
  }

  /// Сервер отправки, найденный после добавления ящика. Ящик за это время
  /// удалили или сервер поправили вручную — ничего не меняется.
  Future<void> setFoundSmtp(AccountModel was, AccountModel found) async {
    final now = state.where((a) => a.id == was.id).firstOrNull;
    if (now == null ||
        now.smtpServer != was.smtpServer ||
        now.smtpPort != was.smtpPort ||
        now.smtpEncryption != was.smtpEncryption) {
      return;
    }
    await updateAccount(now.copyWith(
        smtpServer: found.smtpServer, smtpPort: found.smtpPort, smtpEncryption: found.smtpEncryption));
  }

  /// Рабочий / личный ('work' / 'personal'; null — автоматически по типу).
  Future<void> setAccountKind(String accountId, String? kind) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
        .write(AccountsCompanion(accountKind: Value(kind)));
    state = [
      for (final a in state)
        if (a.id == accountId) a.copyWith(accountKind: kind, clearAccountKind: kind == null) else a,
    ];
  }

  /// Назначить основной аккаунт (для отправки по умолчанию)
  Future<void> setPrimary(String accountId) async {
    for (final a in state) {
      await (_db.update(_db.accounts)..where((x) => x.id.equals(a.id)))
          .write(AccountsCompanion(isPrimary: Value(a.id == accountId)));
    }
    state = state.map((a) => a.copyWith(isPrimary: a.id == accountId)).toList();
    AppLogger.info('Основной аккаунт: $accountId');
  }

  /// Полная пересинхронизация: очищает локальные письма/папки аккаунта
  /// и помечает для полной загрузки при следующей синхронизации.
  ///
  /// Календарь, контакты, задачи и заметки тоже перекачиваются (09.10.2026:
  /// раньше контакты оставались прежними — «пересинхронизация не помогает»).
  /// Только то, что хранится на сервере: у IMAP без CalDAV задачи живут лишь
  /// на устройстве, заметки без serverId — тоже; их удаление было бы потерей.
  /// Удаляются личные контакты ящика; избранные и VIP, контакты из переписки,
  /// с телефона и кэш адресной книги организации остаются.
  Future<void> fullResync(String accountId) async {
    try {
      final acc0 = state.where((a) => a.id == accountId).firstOrNull;
      final pimOnServer = acc0 != null &&
          (acc0.usesEas || acc0.usesEws || DavPimService.providerOf(acc0) != null);
      await (_db.delete(_db.emails)..where((e) => e.accountId.equals(accountId))).go();
      await (_db.delete(_db.folders)..where((f) => f.accountId.equals(accountId))).go();
      await (_db.delete(_db.calendarEvents)..where((c) => c.accountId.equals(accountId))).go();
      if (pimOnServer) {
        await (_db.delete(_db.tasks)..where((t) => t.accountId.equals(accountId))).go();
        await (_db.delete(_db.contacts)
              ..where((c) =>
                  c.accountId.equals(accountId) &
                  c.isFavorite.equals(false) &
                  c.isVip.equals(false) &
                  c.source.equals(ContactSource.personal.index)))
            .go();
      }
      await (_db.delete(_db.notes)..where((n) => n.accountId.equals(accountId) & n.serverId.isNotNull())).go();
      await DavPimService.forgetAccount(accountId, keepOwn: true);
      await _db.customStatement('DELETE FROM emails_fts WHERE account_id = ?', [accountId]);
      // Изменения писем и задач в очереди относятся к только что удалённым
      // строкам — после пересинхронизации они бессмысленны и «висели» в
      // очереди навсегда. Письма к отправке не трогаем.
      await (_db.delete(_db.syncQueue)
            ..where((q) =>
                q.accountId.equals(accountId) &
                q.operationType.isNotIn(const ['send_email', 'send_pending', 'send_inflight', 'send_failed', 'sent_copy'])))
          .go();
      // Токены синхронизации лежат НЕ в папках, а в SharedPreferences (и в
      // памяти движка) — раньше они оставались, и «полная» пересинхронизация
      // запрашивала у сервера только изменения: ящик оставался пустым.
      await clearSyncState(accountId);
      // Контакты и календарь — тоже целиком (1.8.0, владелец 26.10.2026:
      // «полная пересинхронизация на контакты и календарь вообще не
      // действует»). Сервер присылает всё заново: изменённые контакты
      // обновятся, удалённые уйдут, встречи развернутся на год вперёд.
      final r0 = _ref;
      if (acc0 != null && r0 != null) {
        final engine = r0.read(mailEngineServiceProvider);
        await engine.requestFullContactsResync(acc0);
        await engine.requestFullCalendarResync(acc0);
      }
      AppLogger.info('Полная пересинхронизация запущена: $accountId');
      // Раньше на этом всё и заканчивалось: данные удалены, а загрузка ждала
      // планового синка (до часа) — кнопка «ничего не делала», ящик был пуст.
      final acc = state.where((a) => a.id == accountId).firstOrNull;
      final r = _ref;
      if (acc != null && r != null) unawaited(r.read(syncServiceProvider).syncAccount(acc));
    } catch (e, stack) {
      AppLogger.error('Ошибка пересинхронизации', e, stack);
    }
  }

  /// Обновить количество непрочитанных. Число то же — ничего не делаем:
  /// раньше каждая синхронизация пересобирала список ящиков, и всё, что от
  /// него зависит (меню, лента, «Мой день»), перестраивалось (план
  /// 08.11.2026 п. 3).
  /// Число непрочитанных ящика — только в базу (2.7.2, микрофризы
  /// 24.11.2026). Раньше оно меняло и список ящиков, а за списком следят
  /// десятки экранов и служб (лента, меню, «Мой день», календарь, словарь
  /// имён): каждая синхронизация с новым письмом или прочтение пересобирали
  /// их посреди перехода. Живые числа на экранах — из потоков базы
  /// ([unifiedUnreadByKeyProvider]).
  final Map<String, int> _unreadWritten = {};

  Future<void> updateUnreadCount(String accountId, int count) async {
    final cur = _unreadWritten[accountId] ?? state.where((a) => a.id == accountId).firstOrNull?.unreadCount;
    if (cur == count) return;
    _unreadWritten[accountId] = count;
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId)))
        .write(AccountsCompanion(unreadCount: Value(count)));
  }

  /// Изменить порядок аккаунтов
  /// Порядок — везде, где ящики идут списком: меню почты (аватарки), общая
  /// лента, выбор отправителя, переключатель ящиков, настройки.
  Future<void> reorderAccounts(List<String> accountIds) async {
    // Сразу в состоянии — без мигания списка, пока пишется база.
    final byId = {for (final a in state) a.id: a};
    state = [
      for (final id in accountIds)
        if (byId[id] != null) byId[id]!,
      ...state.where((a) => !accountIds.contains(a.id)),
    ];
    await _db.transaction(() async {
      for (int i = 0; i < accountIds.length; i++) {
        await (_db.update(_db.accounts)..where((a) => a.id.equals(accountIds[i])))
            .write(AccountsCompanion(sortOrder: Value(i)));
      }
    });
    AppLogger.info('Порядок аккаунтов изменён');
  }
}

// ════════════════════════ ПАПКИ ════════════════════════

/// Текущая выбранная папка
final selectedFolderIdProvider = StateProvider<String?>((ref) => null);


/// Список писем в режиме выбора. Оболочка прячет кнопку «Написать»: она
/// плавала поверх нижней панели действий выбора и закрывала её кнопки.
final mailSelectionActiveProvider = StateProvider<bool>((ref) => false);

/// Лента писем хочет обработать «Назад» сама (выбор, поиск, папка, фильтр,
/// прокрутка) — оболочка не закрывает приложение, а передаёт нажатие ленте
/// через [mailBackRequestProvider].
final mailBackHandlerProvider = StateProvider<bool>((ref) => false);
final mailBackRequestProvider = StateProvider<int>((ref) => 0);

/// Режим Unified Inbox (один аккаунт)
final unifiedModeProvider = StateProvider<bool>((ref) => true);

/// Режим All Accounts (все аккаунты в одной ленте)
final allAccountsModeProvider = StateProvider<bool>((ref) => false);

/// Строка БД → модель папки (одно место вместо копий по провайдерам).
FolderModel folderFromRow(Folder row) => FolderModel(
      id: row.id,
      accountId: row.accountId,
      parentId: row.parentId,
      displayName: row.displayName,
      type: FolderType.values[row.type],
      serverPath: row.serverPath,
      unreadCount: row.unreadCount,
      totalCount: row.totalCount,
      showInUnified: row.showInUnified,
      isFavorite: row.isFavorite,
      sortOrder: row.sortOrder,
      isSynced: row.isSynced,
      iconName: row.iconName,
    );

/// Папки конкретного аккаунта — живой поток из базы. Экраны, открытые для
/// определённого ящика (настройки синхронизации папок), берут папки отсюда,
/// а не из [foldersProvider]: тот всегда про активный ящик, и экран
/// «Синхронизация папок» любого аккаунта показывал папки Exchange.
final accountFoldersProvider =
    StreamProvider.family<List<FolderModel>, String>((ref, accountId) {
  return _watchFolders(ref.watch(databaseProvider), accountId);
});

Stream<List<FolderModel>> _watchFolders(AppDatabase db, String accountId) {
  return (db.select(db.folders)
        ..where((f) => f.accountId.equals(accountId))
        ..orderBy([(f) => OrderingTerm(expression: f.sortOrder, mode: OrderingMode.asc)]))
      .watch()
      .map((rows) => rows.map(folderFromRow).toList())
      // Таблица папок меняется после каждой синхронизации (ключи, время),
      // а то, что видно в меню, — редко: без сравнения меню папок и всё,
      // что от него зависит, перестраивались на каждую синхронизацию (план
      // 08.11.2026 п. 3).
      .distinct(_sameFolders);
}

bool _sameFolders(List<FolderModel> a, List<FolderModel> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    final x = a[i], y = b[i];
    if (x.id != y.id ||
        x.parentId != y.parentId ||
        x.displayName != y.displayName ||
        x.type != y.type ||
        x.serverPath != y.serverPath ||
        x.unreadCount != y.unreadCount ||
        x.totalCount != y.totalCount ||
        x.showInUnified != y.showInUnified ||
        x.isFavorite != y.isFavorite ||
        x.sortOrder != y.sortOrder ||
        x.isSynced != y.isSynced ||
        x.iconName != y.iconName) {
      return false;
    }
  }
  return true;
}

/// Папки активного аккаунта. Поток, а не разовый запрос: избранное,
/// переименование и новые папки появляются в меню без ручного обновления.
final foldersProvider = StreamProvider<List<FolderModel>>((ref) {
  final accountId = ref.watch(activeAccountProvider.select((a) => a?.id));
  if (accountId == null) return Stream.value(const <FolderModel>[]);
  return _watchFolders(ref.watch(databaseProvider), accountId);
});

/// Непрочитанные по папкам аккаунта (folder_id → число) — из базы, живые.
final folderUnreadProvider =
    StreamProvider.family<Map<String, int>, String>((ref, accountId) {
  return ref.watch(databaseProvider).watchFolderUnread(accountId);
});

// ════════════════════════ ПИСЬМА (ПАГИНАЦИЯ) ════════════════════════

/// Состояние пагинации писем
class EmailListState {
  final List<EmailModel> emails;
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;
  final int currentPage;
  final String? error;

  /// В ленте [maxListRows] писем, а в базе есть ещё: дальше — поиском
  /// (строка в конце ленты).
  final bool limitReached;

  /// Поиск просмотрел не всё: индекс не ответил.
  final bool searchLimited;

  const EmailListState({
    this.emails = const [],
    this.isLoading = true,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.currentPage = 0,
    this.error,
    this.limitReached = false,
    this.searchLimited = false,
  });

  EmailListState copyWith({
    List<EmailModel>? emails,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    int? currentPage,
    String? error,
    bool? limitReached,
  }) {
    return EmailListState(
      emails: emails ?? this.emails,
      isLoading: isLoading ?? this.isLoading,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      hasMore: hasMore ?? this.hasMore,
      currentPage: currentPage ?? this.currentPage,
      error: error,
      limitReached: limitReached ?? this.limitReached,
      searchLimited: searchLimited,
    );
  }
}

/// Размер страницы
const int _pageSize = 30;

/// Меньше строк в ленте при заполненном окне — окно расширяется само.
const int _minVisibleRows = 15;

/// Живое окно ленты: столько писем подписано на базу и перечитывается при
/// каждом её изменении. Дальше — «хвост» ([EmailsNotifier]): порции по
/// [_tailPage] без подписки.
const int _maxInMemory = 2000;

/// Порция «хвоста» ленты.
const int _tailPage = 500;

/// «Хвост» начинается внутри живого окна на столько писем раньше его конца:
/// новые письма сверху сдвигают окно, и письма у его края не теряются.
const int _tailOverlap = 200;

/// Мягкий предел ленты (память): дальше — поиском.
const int maxListRows = 20000;

/// Спец-фильтр списка писем (избранные категории из drawer).
/// Фильтры списка писем.
///
/// `toMe` отвечает на частый вопрос при разборе: «что адресовано лично мне, а
/// что прислали для сведения». Письма, где пользователь только в копии, обычно
/// достаточно просмотреть — а личные требуют ответа.
enum MailFilter { none, unread, flagged, vip, attachments, toMe, today, control, later, mentions }
final mailFilterProvider = StateProvider<MailFilter>((ref) => MailFilter.none);
/// Фильтр по тегу (null = нет). Ортогонален mailFilterProvider.
final tagFilterProvider = StateProvider<String?>((ref) => null);
/// Сортировка списка писем.
final mailSortProvider = StateProvider<MailSort>((ref) => MailSort.dateNewest);

/// Провайдер списка писем с пагинацией
final emailsProvider = StateNotifierProvider<EmailsNotifier, EmailListState>((ref) {
  final db = ref.watch(databaseProvider);
  // Подписка только на то, что меняет СОСТАВ списка. Раньше провайдер следил
  // за всем списком аккаунтов и всеми настройками: каждая синхронизация
  // (меняет счётчик непрочитанных) и любая смена настройки пересоздавали
  // список — он мигал скелетоном, сбрасывался на первые 30 писем, и
  // прокрутка терялась.
  ref.watch(activeAccountProvider.select((a) => a?.id));
  ref.watch(accountsProvider.select((list) => [
        for (final a in list) '${a.id}:${a.isActive}:${a.sharedMailboxEmail ?? ''}',
      ].join('|')));
  final groupByConversation = ref.watch(settingsProvider.select((s) => s.groupByConversation));
  final account = ref.read(activeAccountProvider);
  final accounts = ref.read(accountsProvider);
  final folderId = ref.watch(selectedFolderIdProvider);
  final isUnified = ref.watch(unifiedModeProvider);
  final allAccounts = ref.watch(allAccountsModeProvider);
  final filter = ref.watch(mailFilterProvider);
  final tagFilter = ref.watch(tagFilterProvider);
  final sort = ref.watch(mailSortProvider);

  return EmailsNotifier(
    ref: ref,
    db: db,
    account: account,
    accounts: accounts,
    folderId: folderId,
    isUnified: isUnified,
    allAccountsMode: allAccounts,
    groupAccountIds: ref.watch(activeGroupAccountIdsProvider),
    groupByConversation: groupByConversation,
    filter: filter,
    tagFilter: tagFilter,
    sortBy: sort,
    smart: ref.watch(openSmartFolderProvider),
  );
});

class EmailsNotifier extends StateNotifier<EmailListState> {
  final Ref ref;
  final AppDatabase db;
  final AccountModel? account;
  final List<AccountModel> accounts;
  final String? folderId;
  final bool isUnified;
  final bool allAccountsMode;

  /// Аккаунты активной группы. Пустой список — группировка не используется.
  /// Когда группа выбрана, она имеет приоритет над «все аккаунты»: человек
  /// осознанно ограничил область, и показывать сверх неё нельзя.
  final List<String> groupAccountIds;
  final bool groupByConversation;
  final MailFilter filter;
  final String? tagFilter;
  final MailSort sortBy;

  /// Открытая умная папка (29.11.2026): лента — письма её ящиков по её
  /// условиям; быстрый фильтр и категория ленты сужают её ещё.
  final SmartFolder? smart;

  EmailsNotifier({
    required this.ref,
    required this.db,
    this.account,
    required this.accounts,
    this.folderId,
    required this.isUnified,
    required this.allAccountsMode,
    this.groupAccountIds = const [],
    required this.groupByConversation,
    this.filter = MailFilter.none,
    this.tagFilter,
    this.sortBy = MailSort.dateNewest,
    this.smart,
  }) : super(const EmailListState()) {
    _subscribe();
    unawaited(_checkOpenedFolder());
  }

  /// Открыта папка, которую ящик Exchange сам не проверяет, — проверить её в
  /// фоне (2.7.23; условия и пауза — [SyncService.checkOpenedFolder]).
  Future<void> _checkOpenedFolder() async {
    final acc = account;
    if (acc == null || !acc.isMsExchange || smart != null) return;
    if (allAccountsMode || isUnified || groupAccountIds.isNotEmpty || folderId == null) return;
    try {
      final folder = await _currentFolder();
      if (folder == null || folder.isSynced || !mounted) return;
      await ref.read(syncServiceProvider).checkOpenedFolder(acc, folder);
    } catch (e) {
      AppLogger.debug('Проверка открытой папки: $e');
    }
  }

  /// Подписка на БД. Окно растёт при пагинации; поток переизлучает данные при
  /// ЛЮБОМ изменении таблицы писем — фоновая синхронизация, локальные действия
  /// (прочитано/флаг/удаление), разбор офлайн-очереди. Интерфейс не ждёт сеть.
  StreamSubscription<List<Email>>? _sub;
  int _window = _pageSize;
  Timer? _emitTimer;
  List<Email>? _pendingRows;
  bool _firstEmit = true;

  /// Папки вне сводной ленты по ТИПУ (корзина, спам, черновики, исходящие),
  /// с учётом аккаунта. Раньше исключение шло только по именам папок
  /// («Корзина», «Deleted Items»…) — папки с другим именем и письма,
  /// перенесённые в спам, оставались в ленте.
  Map<String, List<String>> _excluded = const {};

  Future<void> _loadExcludedFolders() async {
    try {
      const types = [FolderType.trash, FolderType.junk, FolderType.drafts, FolderType.outbox];
      final rows = await (db.select(db.folders)
            ..where((f) => f.type.isIn([for (final t in types) t.index])))
          .get();
      final map = <String, List<String>>{};
      for (final r in rows) {
        (map[r.accountId] ??= []).add(r.id);
      }
      _excluded = map;
    } catch (_) {}
  }

  EmailListFilter _sqlFilter() {
    final now = DateTime.now();
    final sf = smart;
    if (sf != null) {
      // Условия папки и быстрый фильтр ленты — вместе.
      final f = SmartFolder(
        id: sf.id,
        name: sf.name,
        flags: {...sf.flags, if (filter != MailFilter.none && filter != MailFilter.today) filter},
        category: sf.category ?? tagFilter,
        from: sf.from,
        words: sf.words,
        days: filter == MailFilter.today ? 1 : sf.days,
      );
      return f.sqlFilter(
        now: now,
        vipEmails: [for (final v in ref.read(focusModeProvider).vipEmails) v.trim().toLowerCase()],
        vipKeywords: [for (final v in ref.read(focusModeProvider).vipKeywords) v.trim().toLowerCase()],
        excludedFolders: _excluded,
      );
    }
    final unifiedView = groupAccountIds.isNotEmpty || allAccountsMode || isUnified || folderId == null;
    return EmailListFilter(
      unread: filter == MailFilter.unread,
      flagged: filter == MailFilter.flagged,
      control: filter == MailFilter.control,
      later: filter == MailFilter.later,
      attachments: filter == MailFilter.attachments,
      mentions: filter == MailFilter.mentions,
      vip: filter == MailFilter.vip,
      vipEmails: filter == MailFilter.vip
          ? [for (final v in ref.read(focusModeProvider).vipEmails) v.trim().toLowerCase()]
          : const [],
      vipKeywords: filter == MailFilter.vip
          ? [for (final v in ref.read(focusModeProvider).vipKeywords) v.trim().toLowerCase()]
          : const [],
      since: filter == MailFilter.today ? DateTime(now.year, now.month, now.day) : null,
      // «Мне» — точная проверка в памяти по всем адресам ящика письма
      // (адрес входа, основной с сервера, алиасы); SQL по одному адресу
      // отсекал письма на основной адрес и письма других ящиков.
      toMe: null,
      tag: tagFilter,
      excludedFolders: unifiedView ? _excluded : const {},
    );
  }

  int _subTurn = 0;

  void _subscribe() {
    _sub?.cancel();
    // Обнулить, а не только остановить (21.12.2026): остановленный таймер
    // оставался в поле, «_emitTimer ??=» новый не заводил, и после догрузки
    // ленты во время синхронизации изменения из базы до неё больше не
    // доходили — до следующего перезапуска подписки.
    _emitTimer?.cancel();
    _emitTimer = null;
    _pendingRows = null;
    final turn = ++_subTurn;
    () async {
      if (_firstEmit) await _loadExcludedFolders();
      // Пока читались папки, начался поиск или другая подписка — эта не
      // нужна (24.12.2026): включилась бы поверх найденного.
      if (!mounted || turn != _subTurn) return;
      final stream = _watchWindow(_window);
      if (stream == null) {
        state = const EmailListState(isLoading: false, emails: []);
        return;
      }
      _sub = stream.listen(
        (rows) {
          if (!mounted) return;
          // Во время синхронизации таблица писем меняется десятки раз в
          // секунду, и поток переизлучает всё окно на каждое изменение.
          // Первую порцию показываем сразу, последующие — не чаще раза в
          // 250 мс (последняя побеждает): без этого список дёргался.
          // Сразу — и выборку, которую ждут письма после выполненного
          // действия (unhideLocally): она уже без них. Выборка, сделанная
          // до действия, их ещё содержит — ждём следующую.
          if (_releaseWaiting(rows) || _firstEmit) {
            _firstEmit = false;
            _emitTimer?.cancel();
            _emitTimer = null;
            _pendingRows = null;
            _emit(rows);
            return;
          }
          _pendingRows = rows;
          _emitTimer ??= Timer(const Duration(milliseconds: 250), () {
            _emitTimer = null;
            final r = _pendingRows;
            _pendingRows = null;
            // Те же строки — лента не перестраивается (12.12.2026): поток
            // переизлучает окно на любую запись в таблицу писем — синхронизация
            // соседней папки или другого ящика, перечитывание базы при
            // возврате в приложение, — а сборка ленты занимала до 100 мс.
            // Фильтр «Сегодня» зависит и от даты — его пересчитываем всегда.
            if (r != null && mounted && (_byDate || !sameRows(r, _lastRows))) _emit(r);
          });
        },
        onError: (Object e, StackTrace st) {
          AppLogger.error('Emails: ошибка потока писем', e, st);
          if (mounted) state = EmailListState(isLoading: false, error: e.toString());
        },
      );
    }();
  }

  /// Письма, скрытые из списка до выполнения отложенного действия (удаление
  /// или архивирование с «Отменить»). Ключ — «аккаунт|id».
  final Set<String> _hidden = {};
  List<Email> _lastRows = const [];

  /// Отбор по дате («Сегодня»): итог меняется и без новых строк.
  bool get _byDate => filter == MailFilter.today || (smart?.flags.contains(MailFilter.today) ?? false);

  /// Строки потока те же, что показаны (сравнение полей, без тел писем).
  @visibleForTesting
  static bool sameRows(List<Email> a, List<Email> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  void hideLocally(EmailModel e) {
    final key = '${e.accountId}|${e.id}';
    _releasing.remove(key)?.timer.cancel();
    _hidden.add(key);
    if (mounted) {
      state = state.copyWith(
          emails: state.emails.where((x) => !(x.id == e.id && x.accountId == e.accountId)).toList());
    }
  }

  /// Снять скрытие письма.
  ///
  /// [now] — «Вернуть»: действие отменено, база не менялась — письмо в ленту
  /// сразу. Без [now] действие выполнено (перенос, удаление): последняя
  /// выборка ленты могла прийти до его записи в базу (поток — не чаще раза в
  /// 250 мс), и показ её возвращал письмо в ленту на мгновение (21.12.2026,
  /// отзыв: «после второго свайпа список передёргивается и появляется значок
  /// непрочитанного» — второе удаление выполняет первое сразу, а у быстрого
  /// сервера перенос завершается раньше, чем лента получит свежую выборку).
  /// Тогда письмо скрыто до выборки, где его на прежнем месте уже нет, или,
  /// если действие базу не изменило (сбой), — 2 секунды. Просто следующей
  /// выборки мало (27.12.2026): при двух удалениях подряд первой приходит
  /// сделанная до второго.
  void unhideLocally(EmailModel e, {bool now = false}) {
    final key = '${e.accountId}|${e.id}';
    _releasing.remove(key)?.timer.cancel();
    if (!_hidden.contains(key)) return;
    // В режиме поиска (_sub == null) список строится не из потока — только
    // снимаем отметку.
    if (now || !mounted || _sub == null) {
      _hidden.remove(key);
      if (now) RestoredMails.mark(key);
      // Поиск: действие выполнено — письма нет и среди найденного.
      if (_sub == null && _sources.isNotEmpty) {
        if (!now) _found.remove(key);
        if (mounted) _showFound(_searchSeq);
      }
      if (mounted && _sub != null) _emit(_lastRows);
      return;
    }
    bool same(Email r) => r.id == e.id && r.accountId == e.accountId;
    bool has(List<Email>? rows) => rows != null && rows.any(same);
    // Действие выполнено — из «хвоста» (он не перечитывается сам) письмо
    // убирается сразу: иначе оно вернулось бы в ленту оттуда.
    if (_tail.any(same)) {
      _tail = [for (final r in _tail) if (!same(r)) r];
      _scheduleTailRefresh();
    }
    if (!has(_lastRows) && !has(_pendingRows)) {
      // В выборках письма уже нет — возвращать в ленту нечего.
      _hidden.remove(key);
      return;
    }
    _releasing[key] = (
      folderId: e.folderId,
      timer: Timer(const Duration(seconds: 2), () {
        _releasing.remove(key);
        if (_hidden.remove(key) && mounted && _sub != null) _emit(_lastRows);
      }),
    );
  }

  /// Письма после выполненного действия, которые ждут свежей выборки из
  /// базы ([unhideLocally]): папка до действия и запасной таймер.
  final Map<String, ({String folderId, Timer timer})> _releasing = {};

  /// Снять скрытие с писем, которых в выборке [rows] на прежнем месте уже
  /// нет. true — такие нашлись: выборку пора показать.
  bool _releaseWaiting(List<Email> rows) {
    if (_releasing.isEmpty) return false;
    final stale = {
      for (final r in rows)
        if (_releasing[_rowKey(r)]?.folderId == r.folderId) _rowKey(r),
    };
    final done = [for (final k in _releasing.keys) if (!stale.contains(k)) k];
    for (final k in done) {
      _releasing.remove(k)?.timer.cancel();
      _hidden.remove(k);
    }
    return done.isNotEmpty;
  }

  bool _groupLogged = false;

  Set<String> _shadowedDrafts(List<Email> rows) {
    try {
      return DraftSyncService.shadowed(ref.read(sharedPrefsProvider), rows);
    } catch (_) {
      return const {};
    }
  }

  void _emit(List<Email> rows) {
    // Живое окно изменилось — «хвост» перечитать (не чаще раза в 3 секунды).
    if (_tail.isNotEmpty && !identical(rows, _lastRows) && !sameRows(rows, _lastRows)) _scheduleTailRefresh();
    _lastRows = rows;
    // Группа ящиков: в журнал — сколько писем каждого ящика попало в ленту
    // (1.6.27, замечание «письма только с одного ящика»).
    if (groupAccountIds.isNotEmpty && !_groupLogged) {
      _groupLogged = true;
      final per = <String, int>{for (final id in groupAccountIds) id: 0};
      for (final r in rows) {
        per[r.accountId] = (per[r.accountId] ?? 0) + 1;
      }
      final names = {for (final a in accounts) a.id: a.email};
      AppLogger.info('Группа ящиков: ${per.entries.map((e) => '${SecurityUtils.maskEmail(names[e.key] ?? e.key)} ${e.value}').join(', ')}'
          '${per.keys.any((id) => !names.containsKey(id)) ? ' (в группе есть удалённый ящик)' : ''}'
          '${accounts.any((a) => per.containsKey(a.id) && !a.isActive) ? ' (есть выключенный ящик)' : ''}');
    }
    // Серверная копия черновика, который правится здесь (выгружена во время
    // правки, 2.6.8), — не второй строкой рядом с ним.
    final shadow = _shadowedDrafts(rows);
    final all = _withTail(rows);
    var filtered = _dedupByMessageId(_applyFilters(all).where((e) =>
            (_hidden.isEmpty || !_hidden.contains('${e.accountId}|${e.id}')) &&
            (shadow.isEmpty || !shadow.contains('${e.accountId}|${e.id}'))))
        .toList();
    if (groupByConversation) filtered = _collapseConversations(filtered);
    final models = _modelsFor(filtered);
    final full = rows.length >= _window;
    // Окно на пределе — дальше «хвост»: есть ещё, пока база отдаёт порции и
    // лента не дошла до мягкого предела.
    final limitReached = full && _window >= _maxInMemory && !_tailDone && all.length >= maxListRows;
    final hasMore = full && (_window < _maxInMemory || (!_tailDone && !limitReached));
    final page = (_window ~/ _pageSize) - 1;
    // Строк в ленте мало, а окно заполнено (15.11.2026: беседа из 41 письма
    // заняла все 30 писем окна — в «Всей почте» одна строка): прокрутки нет,
    // и догрузка по прокрутке не срабатывала. Расширяем окно сами — так же
    // после фильтров, которые оставили от окна несколько писем.
    if (hasMore && models.length < _minVisibleRows) {
      scheduleMicrotask(() {
        if (mounted) unawaited(loadNextPage());
      });
    }
    // Ничего не изменилось — состояние прежнее (07.11.2026, аудит
    // микрофризов): drift присылает выборку на любую запись в таблицу
    // писем, и во время синхронизации лента целиком перестраивалась до
    // 4 раз в секунду, даже когда видимые письма те же. Модели
    // переиспользуются (_modelsFor), поэтому сравнение — по ссылкам.
    final old = state;
    if (!old.isLoading &&
        !old.isLoadingMore &&
        old.error == null &&
        old.hasMore == hasMore &&
        old.limitReached == limitReached &&
        old.currentPage == page &&
        _sameModels(old.emails, models)) {
      return;
    }
    state = EmailListState(
      emails: models,
      isLoading: false,
      isLoadingMore: false,
      // Окно заполнено — вероятно, в БД есть ещё.
      hasMore: hasMore,
      currentPage: page,
      limitReached: limitReached,
    );
  }

  /// «Хвост» ленты (22.12.2026, отзыв пользователя на форуме: «не получается
  /// загрузить письма старше одного года во „Входящих“»): лента
  /// останавливалась на 2000 письмах — во «Входящих» это около года, а в
  /// других папках писем меньше, и там видна вся история. Живое окно
  /// по-прежнему не больше [_maxInMemory] писем; дальше при прокрутке —
  /// порции по [_tailPage] разовым запросом, с [_tailOverlap] писем внутри
  /// окна. Перечитывается «хвост» одним запросом, только когда изменилось
  /// живое окно (не чаще раза в 3 секунды), — не на каждую запись в базу.
  List<Email> _tail = const [];
  bool _tailDone = false;
  bool _tailLoading = false;
  Timer? _tailRefresh;

  int get _tailFrom => _maxInMemory - _tailOverlap;

  static String _rowKey(Email r) => '${r.accountId}|${r.id}';

  /// Живое окно и за ним «хвост» — без повторов. Письма «хвоста» до
  /// последнего письма окна уже есть в окне (или удалены — тогда их нет
  /// нигде). Последнего письма окна в «хвосте» нет (сдвиг больше запаса или
  /// письмо новое) — «хвост» без писем окна, и он перечитывается.
  List<Email> _withTail(List<Email> live) {
    if (_tail.isEmpty) return live;
    if (live.length < _window) {
      // Всё поместилось в окно — «хвост» больше не нужен.
      _tail = const [];
      _tailDone = false;
      return live;
    }
    final last = _rowKey(live.last);
    final j = _tail.indexWhere((r) => _rowKey(r) == last);
    if (j >= 0) return [...live, ..._tail.skip(j + 1)];
    _scheduleTailRefresh();
    final seen = {for (final r in live) _rowKey(r)};
    return [...live, for (final r in _tail) if (!seen.contains(_rowKey(r))) r];
  }

  void _scheduleTailRefresh() {
    if (_tail.isEmpty || _tailRefresh != null) return;
    _tailRefresh = Timer(const Duration(seconds: 3), () {
      _tailRefresh = null;
      unawaited(_readTail(refresh: true));
    });
  }

  void _dropTail() {
    _tailRefresh?.cancel();
    _tailRefresh = null;
    _tail = const [];
    _tailDone = false;
  }

  /// Следующая порция «хвоста» или ([refresh]) весь «хвост» заново.
  Future<void> _readTail({bool refresh = false}) async {
    if (!mounted || _tailLoading || _sub == null) return;
    if (refresh ? _tail.isEmpty : _tailDone) return;
    // До мягкого предела ленты — не дальше.
    final room = maxListRows - _tailFrom - (refresh ? 0 : _tail.length);
    if (room <= 0) return;
    _tailLoading = true;
    final sub = _sub;
    // Заново — с запасом на сдвиг: новые письма сверху сдвигают «хвост» вниз.
    final want = min(refresh ? _tail.length + _tailOverlap : _tailPage, room);
    final offset = refresh ? _tailFrom : _tailFrom + _tail.length;
    if (!refresh) state = state.copyWith(isLoadingMore: true);
    try {
      final rows = await PerfMark.run(
          'лента: письма дальше 2000', () async => await _watchWindow(want, offset: offset)?.first ?? const <Email>[]);
      // Подписка сменилась (сброс ленты, поиск) — порция уже не к месту.
      if (!mounted || sub != _sub) return;
      final end = rows.length < want;
      if (refresh) {
        // Конец «хвоста» — прежний: запас на сдвиг не догружает ленту сам.
        final last = _tail.isEmpty ? null : _rowKey(_tail.last);
        final k = end || last == null ? -1 : rows.indexWhere((r) => _rowKey(r) == last);
        _tail = k >= 0 ? rows.sublist(0, k + 1) : rows;
      } else {
        _tail = [..._tail, ...rows];
      }
      _tailDone = end;
    } catch (e) {
      AppLogger.warning('Лента: письма дальше 2000 не прочитаны — $e');
      if (mounted && !refresh) _tailDone = true;
    } finally {
      _tailLoading = false;
    }
    if (mounted && _sub != null) {
      if (!refresh) state = state.copyWith(isLoadingMore: false);
      _emit(_lastRows);
    }
  }

  static bool _sameModels(List<EmailModel> a, List<EmailModel> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }

  /// Одно письмо — одна строка: у Gmail письмо с ярлыком лежит и во
  /// «Входящих», и в папке ярлыка, а в общих списках («Все ящики», группа,
  /// поиск) оно показывалось дважды. Ключ — аккаунт и Message-ID; письма
  /// без Message-ID не склеиваются.
  /// Из копий оставляется та, что не в служебной папке Gmail («Вся почта»,
  /// «Важные»): иначе во «Входящих» строка была с меткой «Вся почта».
  static Iterable<Email> _dedupByMessageId(Iterable<Email> rows) => AppDatabase.dedupCopies(rows.toList());

  /// Беседы свёрнуты: из каждой беседы в списке остаётся одна строка —
  /// первая в порядке сортировки (при сортировке по дате — самое новое
  /// письмо). Нажатие на неё открывает экран беседы.
  List<Email> _collapseConversations(List<Email> rows) {
    final seen = <String>{};
    final out = <Email>[];
    for (final e in rows) {
      final conv = e.conversationId;
      if (conv == null || conv.isEmpty) {
        out.add(e);
        continue;
      }
      if (seen.add(conversationKey(e.accountId, conv))) out.add(e);
    }
    // Подпись учитывает прочитанность, «На контроле» и беседу (1.8.13:
    // беседы IMAP сливаются, когда пришло связывающее письмо): изменились —
    // сводка бесед (число писем, непрочитанные, отметка) пересчитывается.
    _loadConversationSizes(out,
        Object.hashAll(rows.map((e) => Object.hash(e.id, e.isRead, e.controlState, e.controlReplied, e.conversationId))));
    return out;
  }

  int? _sizedSignature;

  /// Размеры видимых бесед — одним запросом, только когда набор писем
  /// изменился (переизлучение потока из-за флажка запрос не повторяет).
  void _loadConversationSizes(List<Email> visible, int signature) {
    final ids = <String>{
      for (final e in visible)
        if (e.conversationId != null && e.conversationId!.isNotEmpty) e.conversationId!,
    };
    final keys = <String>{
      for (final e in visible)
        if (e.conversationId != null && e.conversationId!.isNotEmpty)
          conversationKey(e.accountId, e.conversationId!),
    };
    if (ids.isEmpty || signature == _sizedSignature) return;
    _sizedSignature = signature;
    unawaited(() async {
      try {
        final stats = await db.conversationStats(ids);
        if (!mounted) return;
        ref.read(conversationCountProvider.notifier).merge({for (final e in stats.entries) e.key: e.value.count}, keys);
        ref.read(conversationStatsProvider.notifier).merge(stats, keys);
      } catch (e) {
        AppLogger.debug('Conversation sizes failed: $e');
      }
    }());
  }

  /// Число писем в беседах могло измениться (новое письмо, удаление):
  /// следующий вывод списка пересчитает размеры.
  void invalidateConversationSizes() => _sizedSignature = null;

  /// Поток для текущего режима списка. null — показывать нечего.
  Stream<List<Email>>? _watchWindow(int limit, {int offset = 0}) {
    // Умная папка — свои ящики (все подключённые или выбранные в ней).
    final sf = smart;
    if (sf != null) {
      final active = [for (final a in accounts) if (a.isActive) a.id];
      // Открытые в меню ящики — для папки «Открытый ящик».
      final view = groupAccountIds.isNotEmpty
          ? groupAccountIds
          : allAccountsMode
              ? active
              : [if (account case final a?) a.id];
      final ids = sf.scope(active, view: view);
      if (ids.isEmpty) return null;
      return db.watchAllAccountsUnifiedPage(
          accountIds: ids, limit: limit, offset: offset, sortBy: sortBy, filter: _sqlFilter());
    }
    // Группа задаёт область явно: если она выбрана, работаем по её аккаунтам
    // независимо от режима «все/один» — иначе выбор группы ничего не значил бы.
    if (groupAccountIds.isNotEmpty) {
      final ids = accounts
          .where((a) => a.isActive && groupAccountIds.contains(a.id))
          .map((a) => a.id)
          .toList();
      if (ids.isEmpty) return null;
      return db.watchAllAccountsUnifiedPage(
          accountIds: ids, limit: limit, offset: offset, sortBy: sortBy, filter: _sqlFilter());
    }
    if (allAccountsMode) {
      final ids = accounts.where((a) => a.isActive).map((a) => a.id).toList();
      if (ids.isEmpty) return null;
      return db.watchAllAccountsUnifiedPage(
          accountIds: ids, limit: limit, offset: offset, sortBy: sortBy, filter: _sqlFilter());
    }
    final acc = account;
    if (acc == null) return null;
    if (isUnified || folderId == null) {
      return db.watchUnifiedInboxPage(
          accountId: acc.id, limit: limit, offset: offset, sortBy: sortBy, filter: _sqlFilter());
    }
    return db.watchEmailsPage(
        accountId: acc.id, folderId: folderId!, limit: limit, offset: offset, sortBy: sortBy, filter: _sqlFilter());
  }

  /// Фильтры уже выполнены в SQL (_sqlFilter); здесь — только точные
  /// проверки, которые LIKE выразить не может (тег целиком, адрес в «Кому»).
  Iterable<Email> _applyFilters(List<Email> raw) {
    Iterable<Email> result = raw;
    // Быстрый фильтр ленты и условия умной папки — все вместе.
    final flags = {if (filter != MailFilter.none) filter, ...?smart?.flags};
    for (final filter in flags) {
      result = result.where((e) {
        switch (filter) {
          case MailFilter.unread: return !e.isRead;
          case MailFilter.flagged: return e.isFlagged;
          case MailFilter.control: return e.controlState > 0;
          case MailFilter.later: return e.laterState > 0;
          case MailFilter.attachments: return e.hasAttachments;
          case MailFilter.mentions: return e.mentionsMe == true;
          case MailFilter.vip:
            return true; // отбор — в SQL (_sqlFilter: список VIP)
          case MailFilter.toMe:
            // Адресовано лично: пользователь в «Кому», а не только в копии.
            final acc = accounts.where((a) => a.id == e.accountId).firstOrNull ?? account;
            if (acc == null) return true;
            return emailModelFromRow(e).to.any((a) => OwnAddresses.isMine(acc, a.email));
          case MailFilter.today:
            final now = DateTime.now();
            final d = e.receivedAt.toLocal();
            return d.year == now.year && d.month == now.month && d.day == now.day;
          case MailFilter.none: return true;
        }
      });
    }
    // Категория целиком — среди тегов на телефоне или категорий Exchange
    // (2.7.6: категории Exchange отбирались в SQL, а здесь отсекались).
    for (final tag in {tagFilter, smart?.category}) {
      if (tag == null || tag.isEmpty) continue;
      result = result.where((e) => {
            ...(e.tagsStr ?? '').split(';'),
            ...(e.categoriesStr ?? '').split(';'),
          }.contains(tag));
    }
    return result;
  }

  @override
  void dispose() {
    _sub?.cancel();
    _emitTimer?.cancel();
    _tailRefresh?.cancel();
    _searchNext?.cancel();
    for (final w in _releasing.values) {
      w.timer.cancel();
    }
    super.dispose();
  }

  /// Найденные на сервере письма — в базу, чтобы их можно было открыть
  /// (экран письма читает его из базы). Письма ActiveSync — в псевдопапку
  /// «search» (её нет в списке папок); прежние результаты убираются.
  Future<void> _storeServerHits(List<EmailModel> hits, {bool replace = true}) async {
    try {
      final accIds = {for (final h in hits) h.accountId};
      // Следующие порции того же поиска — к прежним, не вместо них. Найденное
      // этим поиском раньше (оно и в ленте) не убирается.
      for (final a in replace ? accIds : const <String>{}) {
        final keep = [
          for (final f in _found.values)
            if (f.accountId == a && f.folderId == 'search') f.id,
        ];
        await (db.delete(db.emails)
              ..where((e) => e.accountId.equals(a) & e.folderId.equals('search') & e.id.isNotIn(keep)))
            .go();
      }
      for (final h in hits) {
        await db.into(db.emails).insert(
              EmailsCompanion.insert(
                id: h.id,
                accountId: h.accountId,
                folderId: h.folderId,
                fromEmail: h.from.email,
                fromName: Value(h.from.displayName),
                toRecipients: jsonEncode([for (final a in h.to) a.toMap()]),
                subject: h.subject,
                bodyPreview: Value(h.bodyPreview),
                bodyHtml: Value(h.bodyHtml),
                bodyPlain: Value(h.bodyPlain),
                receivedAt: h.receivedAt,
                // IMAP-письмо лежит в своей папке — с настоящими флагами.
                isRead: Value(h.folderId == 'search' ? true : h.isRead),
                isFlagged: Value(h.isFlagged),
              ),
              mode: InsertMode.insertOrIgnore,
            );
      }
    } catch (e) {
      AppLogger.debug('Результаты поиска не сохранены: $e');
    }
  }

  /// Номер последнего поиска: ответ более раннего запроса (пользователь
  /// продолжал печатать) не должен затирать результаты более позднего.
  int _searchSeq = 0;

  /// Поиск на устройстве берёт совпадения по дате: самые старые при
  /// «Сначала старые», иначе самые новые (14.11.2026).
  bool get _oldestFirst => sortBy == MailSort.dateOldest;

  /// Найденное — в порядке выбранной сортировки, как обычная лента
  /// (14.11.2026, замечание владельца: при «Сначала новые» результаты поиска
  /// шли вперемешку — по релевантности, по ящикам, найденное на сервере — в
  /// конце, и заголовки дней повторялись).
  void _sortFound(List<EmailModel> list) => list.sort((a, b) => compareForSort(sortBy, a, b));

  @visibleForTesting
  static int compareForSort(MailSort sort, EmailModel a, EmailModel b) {
    int newest() {
      final c = b.receivedAt.compareTo(a.receivedAt);
      return c != 0 ? c : b.id.compareTo(a.id);
    }

    String sender(EmailModel e) {
      final n = (e.from.displayName ?? '').trim();
      return (n.isEmpty ? e.from.email : n).toLowerCase();
    }

    int then(int c) => c != 0 ? c : newest();
    return switch (sort) {
      MailSort.dateNewest => newest(),
      MailSort.dateOldest => -newest(),
      MailSort.senderAZ => then(sender(a).compareTo(sender(b))),
      MailSort.subjectAZ => then(a.subject.toLowerCase().compareTo(b.subject.toLowerCase())),
      MailSort.sizeLargest => then((b.size ?? 0).compareTo(a.size ?? 0)),
      MailSort.sizeSmallest => then((a.size ?? 0).compareTo(b.size ?? 0)),
    };
  }

  Future<void> search(String query) async {
    final seq = ++_searchSeq;
    final q = query.trim();
    // Отправитель и получатели (05.12.2026): ключи from:/to: в запросе или
    // кнопка «От кого» / «Кому» над лентой.
    final sq = MailSearchQuery.parse(q, field: ref.read(mailSearchFieldProvider));
    if (q.isEmpty || sq.isEmpty) {
      await loadFirstPage();
      return;
    }
    final scoped = sq.scoped ? sq : null;
    // Группа ящиков раньше искалась только в последнем открытом ящике.
    final scope = ref.read(mailSearchScopeProvider);
    final targets = scope != null
        ? accountsOfScope(scope, accounts, ref.read(accountGroupsProvider))
        : groupAccountIds.isNotEmpty
            ? [for (final a in accounts) if (groupAccountIds.contains(a.id)) a]
            : allAccountsMode
                ? accounts
                : [?account];
    if (targets.isEmpty) return;
    // Во время поиска отписываемся от потока списка: иначе любое изменение в БД
    // (фоновая синхронизация) переизлучит письма папки и затрёт результаты
    // поиска. Подписка вернётся при сбросе поиска — search('') → loadFirstPage().
    _subTurn++;
    final feed = _sub;
    _sub = null;
    // И отложенный показ ленты — он затёр бы найденное.
    _emitTimer?.cancel();
    _emitTimer = null;
    _pendingRows = null;
    await feed?.cancel();
    // Пока подписка закрывалась, начался другой поиск или поиск закрыли.
    if (seq != _searchSeq || !mounted) return;
    _dropTail();
    _searchNext?.cancel();
    _searchNext = null;
    _searchQ = q;
    _searchScoped = scoped;
    _found.clear();
    _foundMsg.clear();
    _shownEdge = null;
    _shownAll = false;
    _searchLimited = false;
    _sources = [for (final a in targets) _SearchSource(a.id)];
    state = state.copyWith(isLoading: true, error: null);
    try {
      // Найденное на телефоне — сразу, когда прочитаны первые порции всех
      // ящиков (иначе письма второго ящика встали бы в середину показанного).
      _searchStarting = true;
      try {
        await Future.wait([for (final s in _sources) _readLocal(seq, s)]);
      } finally {
        if (seq == _searchSeq) _searchStarting = false;
      }
      if (seq != _searchSeq || !mounted) return;
      AppLogger.info('Поиск: на телефоне ${_found.length}${_sources.any((s) => !s.done) ? ', есть ещё' : ''}');
      _showFound(seq);
      // Серверный поиск — когда пользователь перестал печатать (ещё 0,7 с):
      // иначе каждая пауза в наборе уходила запросом на сервер и занимала
      // соединение ящика (у IMAP — единственное). Находит письма вне
      // локального кэша (вся почта).
      await Future<void>.delayed(const Duration(milliseconds: 700));
      if (seq != _searchSeq || !mounted) return;
      final server = [
        for (final a in targets)
          if (TransportCapabilities.forAccount(a).serverSearch) _SearchSource(a.id, account: a),
      ];
      if (server.isEmpty) return;
      _sources = [..._sources, ...server];
      await Future.wait([for (final s in server) _readServer(seq, s)]);
    } catch (e, stack) {
      if (seq != _searchSeq) return;
      AppLogger.error('Emails: ошибка поиска', e, stack);
      state = EmailListState(isLoading: false, error: e.toString());
    }
  }

  // ─────────── Поиск порциями (22.12.2026) ───────────
  //
  // Просьба владельца: «снять ограничения и догружать при прокрутке или по
  // мере нахождения. Иначе получается, что старые письма вообще никогда не
  // покажутся пользователю». Раньше — 100 самых новых совпадений на телефоне
  // (по 50 на ящик в «Моих аккаунтах») и 50 на сервере. Теперь у каждого
  // ящика два источника — телефон (порции по [_searchLocalPage]) и сервер
  // (по [_searchServerPage]); следующие порции — при прокрутке. При
  // сортировке по дате лента показывает найденное только до края самого
  // «короткого» источника: письма следующих порций всегда ниже уже
  // показанных, строки не перескакивают.

  static const _searchLocalPage = 200;
  static const _searchServerPage = 50;

  List<_SearchSource> _sources = const [];
  final Map<String, EmailModel> _found = {};
  final Set<String> _foundMsg = {};
  String _searchQ = '';
  MailSearchQuery? _searchScoped;
  DateTime? _shownEdge;
  bool _shownAll = false;
  bool _searchStarting = false;
  bool _searchLimited = false;

  /// Номер поиска, порции которого сейчас догружает [_searchMore]. Порция
  /// прежнего запроса (сервер отвечает до 30 с) новому поиску не мешает.
  int _searchBusyFor = -1;
  bool get _searchBusy => _searchBusyFor == _searchSeq;
  Timer? _searchNext;

  Future<void> _readLocal(int seq, _SearchSource s) async {
    if (s.done || s.loading) return;
    s.loading = true;
    try {
      final p = await db.searchPage(
          accountId: s.accountId,
          query: _searchQ,
          scoped: _searchScoped,
          after: s.after,
          limit: _searchLocalPage,
          oldestFirst: _oldestFirst);
      if (seq != _searchSeq || !mounted) return;
      if (p.limited && !_searchLimited) {
        _searchLimited = true;
        unawaited(_repairSearch());
      }
      s
        ..after = p.last ?? s.after
        ..done = p.scanned < _searchLocalPage
        ..started = true
        ..edge = p.last?.at ?? s.edge;
      // Копии одного письма (ярлыки Gmail) — одной строкой и между порциями.
      final rows = [
        for (final r in _dedupByMessageId(p.rows))
          if ((r.internetMessageId?.trim() ?? '').isEmpty ||
              _foundMsg.add('${r.accountId}|${r.internetMessageId!.trim().toLowerCase()}'))
            r,
      ];
      // Найдено только в тексте вложения (1.12.x): вместо начала письма —
      // фрагмент вложения, видно, почему письмо в результатах.
      final words = _searchScoped?.text ?? _searchQ;
      final inAttachment = words.isEmpty || rows.isEmpty
          ? const <String, String>{}
          : await db.ftsAttachmentHits(accountId: s.accountId, query: words, ids: [for (final r in rows) r.id]);
      if (seq != _searchSeq || !mounted) return;
      final l10n = inAttachment.isEmpty ? null : AppLocalizations(ref.read(settingsProvider).locale);
      for (final r in rows) {
        final m = _rowToListModel(r);
        final hit = inAttachment[r.id];
        _found.putIfAbsent('${r.accountId}|${r.id}',
            () => hit != null && l10n != null ? m.copyWith(bodyPreview: l10n.tr('searchFoundInAttachment').replaceAll('{text}', hit)) : m);
      }
    } catch (e, st) {
      // Порция не прочитана — дальше по этому ящику не ищем (найденное остаётся).
      AppLogger.error('Поиск на устройстве', e, st);
      s.done = true;
    } finally {
      s.loading = false;
    }
    if (seq == _searchSeq && mounted) _showFound(seq);
  }

  /// Индекс повреждён — создать заново, один раз за запуск: без него поиск не
  /// видит текст писем и вложения. Готово, а ищут то же — искать снова.
  static bool _repairTried = false;
  @visibleForTesting
  static void debugResetRepair() => _repairTried = false;

  Future<void> _repairSearch() async {
    if (_repairTried) return;
    _repairTried = true;
    try {
      if (!await db.ftsBroken()) return;
      AppLogger.warning('Поиск: индекс повреждён, создаётся заново');
      await WorkScheduler.instance.run(WorkPriority.idle, db.recreateFts);
      AppLogger.info('Поиск: индекс создан заново');
    } catch (e) {
      AppLogger.error('Поиск: индекс не восстановлен (${e.runtimeType})');
      return;
    }
    if (!mounted) return;
    if (_searchLimited && _sources.isNotEmpty) unawaited(search(_searchQ));
    ref.read(attachmentTextIndexProvider).indexRecreated();
  }

  Future<void> _readServer(int seq, _SearchSource s) async {
    if (s.done || s.loading) return;
    s.loading = true;
    if (seq == _searchSeq && mounted) _showFound(seq);
    final first = s.offset == 0;
    try {
      final p = await ref
          .read(mailEngineServiceProvider)
          .serverSearchPage(s.account!, _searchQ, limit: _searchServerPage, offset: s.offset, scoped: _searchScoped)
          .timeout(const Duration(seconds: 30));
      if (seq != _searchSeq || !mounted) return;
      // Сервер повторяет уже отданное или не продвигается — дальше не
      // спрашиваем: догрузка короткой ленты шла бы без конца (24.12.2026).
      var fresher = false;
      for (final e in p.emails) {
        if (s.seen.add('${e.id}|${e.receivedAt.microsecondsSinceEpoch}')) fresher = true;
        if (s.edge == null || e.receivedAt.isBefore(s.edge!)) s.edge = e.receivedAt;
      }
      s
        ..repeats = p.emails.isEmpty || fresher ? 0 : s.repeats + 1
        ..done = !p.more || p.next <= s.offset || s.repeats >= 3
        ..offset = p.next
        ..started = true;
      // Письмо ActiveSync из серверного поиска приходит с LongId, а не с
      // id папки: локальная копия того же письма показывалась вторым
      // экземпляром, и действия над «поисковым» не доходили до сервера.
      // Есть копия в папке — показываем её (все действия работают как
      // обычно); нет — найденное на сервере.
      bool same(EmailModel a, EmailModel b) =>
          a.accountId == b.accountId &&
          a.subject == b.subject &&
          a.from.email.toLowerCase() == b.from.email.toLowerCase() &&
          a.receivedAt.difference(b.receivedAt).abs() <= const Duration(minutes: 2);
      final fresh = <EmailModel>[];
      for (final h in p.emails) {
        final key = '${h.accountId}|${h.id}';
        if (_found.containsKey(key) || _found.values.any((e) => same(e, h))) continue;
        if (h.folderId == 'search') {
          final twin = await findLocalTwin(db, h.accountId,
              subject: h.subject, fromEmail: h.from.email, receivedAt: h.receivedAt);
          if (seq != _searchSeq || !mounted) return;
          if (twin != null) {
            _found.putIfAbsent('${twin.accountId}|${twin.id}', () => _rowToListModel(twin));
            continue;
          }
        }
        fresh.add(h);
        _found[key] = h;
      }
      AppLogger.info('Поиск: с сервера ${p.emails.length}, новых ${fresh.length}, всего ${_found.length}${s.done ? '' : ', есть ещё'}');
      await _storeServerHits(fresh, replace: first);
    } catch (e) {
      // Сервер не ответил или отказал — дальше по этому ящику только то, что
      // на телефоне (без сообщения: поиск на телефоне работает).
      AppLogger.error('Серверный поиск (${s.account!.email}): $e');
      s.done = true;
    } finally {
      s.loading = false;
    }
    if (seq == _searchSeq && mounted) _showFound(seq);
  }

  /// Источник, до края которого видна лента; null — граница не нужна.
  _SearchSource? _searchLimiter() {
    final newest = sortBy == MailSort.dateNewest;
    if (!newest && sortBy != MailSort.dateOldest) return null;
    _SearchSource? best;
    for (final s in _sources) {
      // Сервер отдаёт новые первыми — при «Сначала старые» он ленту не ограничивает.
      if (s.done || !s.started || s.edge == null || (s.server && !newest)) continue;
      if (best == null || (newest ? s.edge!.isAfter(best.edge!) : s.edge!.isBefore(best.edge!))) best = s;
    }
    return best;
  }

  void _showFound(int seq) {
    // Поиск закрыт (лента снова из потока) — опоздавшая порция не показывается.
    if (seq != _searchSeq || !mounted || _searchStarting || _sub != null) return;
    final all = [
      for (final e in _found.entries)
        if (!_hidden.contains(e.key)) e.value,
    ];
    _sortFound(all);
    var shown = all;
    final limiter = _searchLimiter();
    if (sortBy == MailSort.dateNewest || sortBy == MailSort.dateOldest) {
      final newest = sortBy == MailSort.dateNewest;
      if (_shownAll || limiter == null) {
        _shownAll = true;
      } else {
        // Край ленты не поднимается: показанное остаётся на месте.
        var edge = limiter.edge!;
        final was = _shownEdge;
        if (was != null && (newest ? was.isBefore(edge) : was.isAfter(edge))) edge = was;
        _shownEdge = edge;
        shown = [
          for (final e in all)
            if (newest ? !e.receivedAt.isBefore(edge) : !e.receivedAt.isAfter(edge)) e,
        ];
      }
    }
    final more = _sources.any((s) => !s.done);
    state = EmailListState(
        emails: shown,
        isLoading: false,
        isLoadingMore: _sources.any((s) => s.loading),
        hasMore: more,
        currentPage: 0,
        searchLimited: _searchLimited);
    _fillShortSearch();
  }

  /// Лента поиска короткая (не прокрутить — догрузка по прокрутке не
  /// сработает) — следующая порция сама.
  ///
  /// Только когда есть что читать (24.12.2026, отзыв владельца: «при поиске
  /// приложение зависло, выдало черный экран и вылетело»). Раньше догрузка
  /// повторяла себя микрозадачей, даже когда единственный источник — сервер
  /// — ещё отвечал: читать нечего, она сразу повторялась снова, и очередь
  /// микрозадач не кончалась. Ответ сервера, касания и отрисовка так и не
  /// выполнялись — Android закрывал приложение (ANR). Источник, который
  /// грузит, по окончании сам вызовет [_showFound]. И повтор — таймером, а
  /// не микрозадачей: между шагами приложение отвечает и рисует.
  void _fillShortSearch() {
    if (!mounted || _searchBusy || _searchNext != null || _sub != null) return;
    if (!state.hasMore || state.emails.length >= _minVisibleRows || _nextSources().isEmpty) return;
    final seq = _searchSeq;
    _searchNext = Timer(Duration.zero, () {
      _searchNext = null;
      if (mounted && seq == _searchSeq) unawaited(_searchMore());
    });
  }

  /// У кого читать следующую порцию: у источника, до края которого видна
  /// лента (при сортировке не по дате — у всех). Пусто — нечего или порция
  /// этого источника уже грузится.
  List<_SearchSource> _nextSources() {
    final limiter = _searchLimiter();
    if (limiter != null) return limiter.loading ? const [] : [limiter];
    return [
      for (final s in _sources)
        if (!s.done && !s.loading && s.started) s,
    ];
  }

  /// Следующие порции поиска ([_nextSources]), пока лента не прирастёт.
  Future<void> _searchMore() async {
    final seq = _searchSeq;
    if (_searchBusy || _sources.isEmpty) return;
    _searchBusyFor = seq;
    final before = state.emails.length;
    try {
      for (var i = 0; i < 8; i++) {
        final pick = _nextSources();
        if (pick.isEmpty) break;
        await Future.wait([for (final s in pick) s.server ? _readServer(seq, s) : _readLocal(seq, s)]);
        if (seq != _searchSeq || !mounted) return;
        if (state.emails.length >= before + 30) break;
      }
    } finally {
      if (_searchBusyFor == seq) _searchBusyFor = -1;
    }
    if (seq == _searchSeq) _fillShortSearch();
  }

  /// Сбросить список к первой странице. Данные придут из потока — ждать нечего.
  Future<void> loadFirstPage() async {
    if (!mounted) return;
    _window = _pageSize;
    _dropTail();
    _searchSeq++;
    _searchStarting = false;
    _searchNext?.cancel();
    _searchNext = null;
    _sources = const [];
    _found.clear();
    _foundMsg.clear();
    _firstEmit = true;
    _subscribe();
  }

  /// Подгрузить ещё (infinite scroll): расширяем окно потока, а не докачиваем
  /// страницу вручную. Поток сам переизлучит расширенный список.
  Future<void> loadNextPage() async {
    if (!mounted) return;
    // Поиск — следующие порции найденного (свои проверки занятости).
    if (_sub == null && _sources.isNotEmpty) return _searchMore();
    if (!state.hasMore || state.isLoadingMore) return;
    // Окно на пределе — дальше «хвост» порциями.
    if (_window >= _maxInMemory) return _readTail();
    state = state.copyWith(isLoadingMore: true);
    // Шаг растёт с глубиной прокрутки: 30, 60, 120 … — к 2000-му письму
    // это десяток запросов, а не 66.
    _window += _window < 120 ? _pageSize : _window;
    if (_window > _maxInMemory) _window = _maxInMemory;
    _firstEmit = true;
    _subscribe();
  }


  // reloadFromDb() удалён: список подписан на поток из БД (.watch()) и сам
  // обновляется на любое изменение — включая локальные действия (прочитано,
  // флаг, удаление) и разбор офлайн-очереди. Ручное перечитывание не нужно.

  /// Мгновенно отразить изменение isRead/isFlagged в текущем списке (оптимистично),
  /// чтобы UI реагировал без ожидания БД/сервера.
  void applyLocalFlags(String emailId,
      {bool? isRead, bool? isFlagged, int? controlState, int? laterState, DateTime? remindAt, bool clearRemind = false}) {
    if (!mounted) return;
    // «Хвост» сам не перечитывается — отметка и в нём, иначе следующий вывод
    // ленты вернул бы прежнюю.
    if (_tail.any((r) => r.id == emailId)) {
      _tail = [
        for (final r in _tail)
          if (r.id != emailId)
            r
          else
            r.copyWith(
              isRead: isRead ?? r.isRead,
              isFlagged: isFlagged ?? r.isFlagged,
              controlState: controlState ?? r.controlState,
              laterState: laterState ?? r.laterState,
              remindAt: clearRemind ? const Value(null) : (remindAt != null ? Value(remindAt) : const Value.absent()),
            ),
      ];
    }
    for (final k in [for (final e in _found.entries) if (e.value.id == emailId) e.key]) {
      final e = _found[k]!;
      _found[k] = e.copyWith(
        isRead: isRead ?? e.isRead,
        isFlagged: isFlagged ?? e.isFlagged,
        controlState: controlState ?? e.controlState,
        laterState: laterState ?? e.laterState,
        remindAt: remindAt,
        clearReminder: clearRemind,
      );
    }
    final updated = state.emails.map((e) {
      if (e.id != emailId) return e;
      return e.copyWith(
        isRead: isRead ?? e.isRead,
        isFlagged: isFlagged ?? e.isFlagged,
        controlState: controlState ?? e.controlState,
        laterState: laterState ?? e.laterState,
        remindAt: remindAt,
        clearReminder: clearRemind,
      );
    }).toList();
    state = state.copyWith(emails: updated);
  }

  /// Обновить (pull-to-refresh)
  Future<void> refresh() async {
    if (!mounted) return;
    // Синхронизация с сервером. Скелетон — только если показывать нечего:
    // раньше «потянуть вниз» на полном списке заменяло его заглушкой и
    // сбрасывало прокрутку.
    if (state.emails.isEmpty) state = state.copyWith(isLoading: true);
    invalidateConversationSizes();
    try {
      final sync = ref.read(syncServiceProvider);

      // Пользователь открыл КОНКРЕТНУЮ папку и потянул вниз (или нажал
      // «обновить») — это явный запрос синхронизировать ИМЕННО ЕЁ. Делаем
      // разово, даже если папка отключена в настройках синхронизации:
      // техническую папку можно не тянуть автоматически, но посмотреть по
      // требованию — можно. syncSingleFolder по isSynced не фильтрует.
      final oneFolder = !allAccountsMode && !isUnified && account != null && folderId != null;
      if (oneFolder) {
        final folder = await _currentFolder();
        if (folder != null) {
          await sync.syncSingleFolder(account!, folder, userAsked: true);
        } else {
          // Папка не найдена в БД (редко) — не молчим, обновим аккаунт целиком.
          await sync.syncAccount(account!);
        }
      } else if (allAccountsMode) {
        // «Вся почта» / все аккаунты — как и раньше, с учётом настроек папок.
        await sync.syncAll();
      } else if (account != null) {
        await sync.syncAccount(account!);
      }
    } catch (e, stack) {
      AppLogger.error('Emails: ошибка синхронизации', e, stack);
    }
    if (!mounted) return;
    // Перечитывать вручную не нужно: поток из БД уже отдал новые письма по ходу
    // синхронизации. И не сбрасываем окно — иначе после свайпа у пользователя,
    // пролиставшего список, осталась бы только первая страница.
    state = state.copyWith(isLoading: false);
  }

  /// Текущая папка списка (для разовой синхронизации по требованию).
  Future<FolderModel?> _currentFolder() async {
    final acc = account;
    final fid = folderId;
    if (acc == null || fid == null) return null;
    final row = await (db.select(db.folders)
          ..where((f) => f.id.equals(fid) & f.accountId.equals(acc.id)))
        .getSingleOrNull();
    if (row == null) return null;
    return folderFromRow(row);
  }

  /// Запрос к БД с пагинацией + применение спец-фильтра (flagged/vip/unread/attachments).
  /// Конвертация строки БД в модель
  EmailModel rowToModel(Email row) => _rowToModel(row);
  EmailModel _rowToModel(Email row) => emailModelFromRow(row);

  // Для СПИСКА: без полных тел (только превью+метаданные) — накопленный при скролле
  // список не раздувает память. Тред-вид и карточка используют _rowToModel с телом.
  EmailModel _rowToListModel(Email row) => emailModelFromRow(row).copyWith(clearBody: true);

  /// Готовые модели строк ленты: ключ — аккаунт, письмо и папка, проверка —
  /// хеш строки. Лента переизлучается при каждом изменении таблицы писем
  /// (во время синхронизации — несколько раз в секунду), и раньше каждый
  /// раз все строки окна (до 2000) заново разбирались: адреса и вложения из
  /// JSON, тема, превью (сущности HTML, стрелки Outlook) — в главном потоке.
  /// Теперь заново — только изменившиеся строки (аудит 11.10.2026).
  final Map<String, ({int hash, EmailModel model})> _models = {};

  // Метка производительности (2.6.8): в главном потоке при каждом
  // изменении таблицы писем.
  List<EmailModel> _modelsFor(List<Email> rows) => PerfMark.sync('лента: письма из базы', () => _modelsOf(rows));

  List<EmailModel> _modelsOf(List<Email> rows) {
    final next = <String, ({int hash, EmailModel model})>{};
    final out = <EmailModel>[];
    for (final r in rows) {
      final k = '${r.accountId}|${r.id}|${r.folderId}';
      final h = r.hashCode;
      final hit = _models[k];
      final m = (hit != null && hit.hash == h) ? hit.model : _rowToListModel(r);
      next[k] = (hash: h, model: m);
      out.add(m);
    }
    _models
      ..clear()
      ..addAll(next);
    return out;
  }
}

/// Публичная конвертация строки БД в модель письма (переиспользуется в экранах).
EmailModel emailModelFromRow(Email row) {
  List<EmailAddress> parseAddresses(String? json) {
    if (json == null || json.isEmpty) return [];
    try {
      final list = jsonDecode(json) as List;
      // fromMap: имя с остатком разрезанного закодированного слова —
      // восстановленным (12.11.2026).
      return [for (final m in list.whereType<Map>()) EmailAddress.fromMap(m.cast<String, dynamic>())];
    } catch (_) {
      return [];
    }
  }

  List<EmailAttachment> parseAttachments(String? json) {
    if (json == null || json.isEmpty) return [];
    try {
      final list = jsonDecode(json) as List;
      return list.map((m) => EmailAttachment.fromMap(m as Map<String, dynamic>)).toList();
    } catch (_) {
      return [];
    }
  }

  return EmailModel(
    id: row.id,
    accountId: row.accountId,
    folderId: row.folderId,
    folderName: row.folderName,
    conversationId: row.conversationId,
    parentId: row.parentId,
    internetMessageId: row.internetMessageId,
    references: row.referencesStr?.split(' ').where((s) => s.isNotEmpty).toList(),
    from: EmailAddress(
        email: row.fromEmail,
        displayName: row.fromName == null
            ? null
            : (row.fromName!.contains('?=') ? repairedDisplayName(row.fromName) : fixUtf16(row.fromName!))),
    to: parseAddresses(row.toRecipients),
    cc: parseAddresses(row.ccJson),
    bcc: parseAddresses(row.bccJson),
    // «Ответить на»: без него ответ на письмо из базы уходил отправителю, а
    // предупреждение о чужом адресе ответа не появлялось.
    replyTo: parseAddresses(row.replyToEmail),
    // Половинки эмодзи без пары (обрезанные сервером или старой версией)
    // роняли отрисовку строки — заменяются на «�».
    subject: fixUtf16(row.subject),
    bodyPlain: decodeTextEntities(row.bodyPlain),
    bodyHtml: row.bodyHtml,
    // Стрелки Wingdings из Outlook («11:40 à 10:30») — настоящими стрелками.
    bodyPreview: row.bodyPreview == null
        ? null
        : SymbolFonts.fixPlain(fixUtf16(decodeTextEntities(row.bodyPreview)!)),
    authResults: row.authResults,
    listUnsubscribe: row.listUnsubscribe,
    meetingJson: row.meetingJson,
    controlState: row.controlState,
    laterState: row.laterState,
    controlReplied: row.controlReplied,
    followUpAt: row.followUpAt,
    attachments: parseAttachments(row.attachmentsJson),
    receivedAt: row.receivedAt,
    sentAt: row.sentAt,
    isRead: row.isRead,
    isFlagged: row.isFlagged,
    isDraft: row.isDraft,
    isReplied: row.isReplied,
    isForwarded: row.isForwarded,
    hasAttachments: row.hasAttachments,
    mentionsMe: row.mentionsMe == true,
    priority: EmailPriority.values[row.priority],
    status: EmailStatus.values[row.status],
    tags: row.tagsStr?.split(';').where((s) => s.isNotEmpty).toList() ?? [],
    categories: row.categoriesStr?.split(';').where((s) => s.isNotEmpty).toList() ?? [],
    classification: row.classification,
    sensitivity: row.sensitivity,
    sentimentScore: row.sentimentScore,
    aiCategory: row.aiCategory,
    aiRecommendation: row.aiRecommendation,
    extractedDeadline: row.extractedDeadline,
    size: row.size,
    readReceiptRequested: row.readReceiptRequested,
    isLocallyModified: row.isLocallyModified,
    cachedAt: row.cachedAt,
    remindAt: row.remindAt,
  );
}

/// Провайдер беседы (conversation thread) — в аккаунте САМОГО ПИСЬМА.
/// Раньше брался активный аккаунт: в сводной ленте беседа письма из другого
/// ящика оказывалась пустой (или чужой — при совпадении идентификаторов).
final conversationProvider = FutureProvider.family<List<EmailModel>,
    ({String conversationId, String accountId})>((ref, key) async {
  final db = ref.watch(databaseProvider);
  final rows = await db.getConversation(
    conversationId: key.conversationId,
    accountId: key.accountId,
  );

  final notifier = ref.read(emailsProvider.notifier);
  return rows.map((r) => notifier._rowToModel(r)).toList();
});

/// Провайдер количества писем в папке
final folderEmailCountProvider = FutureProvider.family<int, String>((ref, folderId) async {
  final account = ref.watch(activeAccountProvider);
  if (account == null) return 0;

  final db = ref.watch(databaseProvider);
  return db.countEmailsInFolder(account.id, folderId);
});

/// Источник найденного ([EmailsNotifier.search]): ящик на телефоне или на
/// сервере ([account] задан).
class _SearchSource {
  _SearchSource(this.accountId, {this.account});
  final String accountId;
  final AccountModel? account;
  bool get server => account != null;

  /// Сервер: сколько уже просмотрено (следующая порция — отсюда).
  int offset = 0;

  /// Телефон: последнее просмотренное письмо (следующая порция — за ним).
  ({DateTime at, String id})? after;
  bool done = false;
  bool loading = false;

  /// Первая порция получена.
  bool started = false;

  /// Дата последнего письма полученных порций: дальше источник ещё не смотрел.
  DateTime? edge;

  /// Уже отданное сервером и сколько порций подряд — без новых писем.
  final Set<String> seen = {};
  int repeats = 0;
}

// lib/features/mail/providers/smart_folders.dart
// Умные папки (29.11.2026, просьба владельца: «умная папка поиска, которая не
// уходит на сервер, с фильтрами — подход популярен в Gmail и Outlook»).
//
// Папка хранится только на этом устройстве (настройки приложения), на сервер
// не уходит. Условия — те же, что у быстрых фильтров ленты (непрочитанные, с
// флажком, мне, упоминания, с вложениями, VIP, на контроле, позже), плюс
// категория, отправитель, слова (в теме, тексте и вложениях — по индексу
// поиска на телефоне), период и ящики. Все условия должны выполняться
// вместе. Письма остаются в своих папках: лента собирает их из «Всей почты»
// выбранных ящиков (без корзины, спама, черновиков и исходящих) и обновляется
// сама, как любая лента.

import 'dart:async' show scheduleMicrotask, unawaited;
import 'dart:convert';

import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;

import '../../../core/theme/app_icons.dart';

import '../../../data/database/app_database.dart' show EmailListFilter;
import '../../../data/providers/database_provider.dart';
import '../../../data/providers/shared_prefs_provider.dart';
import '../../../services/mail/focus_mode_service.dart' show focusModeProvider;
import '../../settings/providers/account_groups_provider.dart' show activeGroupAccountIdsProvider, activeGroupIdProvider;
import 'drawer_prefs.dart' show DrawerQuickItem, hiddenQuickItemsProvider;
import 'favorites_merge.dart';
import 'mail_providers.dart';

class SmartFolder {
  final String id;
  final String name;

  /// Быстрые фильтры ленты — все сразу.
  final Set<MailFilter> flags;

  /// Категория (тег или категория Exchange); null — любая.
  final String? category;

  /// Отправители: имя, адрес или домен; несколько — через запятую.
  final String from;

  /// Слова — все должны встретиться в теме, отправителе, тексте или
  /// вложениях (начала слов, как в поиске).
  final String words;

  /// Период: 0 — за всё время, 1 — сегодня, иначе — последние N дней.
  final int days;

  /// Выбранные ящики; пусто — все подключённые (или открытый, см.
  /// [followView]).
  final List<String> accountIds;

  /// «Открытый ящик» (29.11.2026, просьба владельца: «для рабочего и
  /// личного ящика предпочтения разные»): письма ящика, открытого в меню, —
  /// в «Хабе аккаунтов» и группе всех их ящиков.
  final bool followView;

  /// Предустановленная папка (ключ строки её названия); у переименованной
  /// пользователем — его название.
  final String? preset;

  /// Выключенная папка в меню не показывается (как папка, выключенная в
  /// «Синхронизации папок»).
  final bool enabled;

  /// Значок, выбранный человеком (01.12.2026, просьба владельца) — ключ
  /// [smartFolderIcons]; null — по главному условию ([smartFolderIcon]).
  final String? icon;

  const SmartFolder({
    required this.id,
    required this.name,
    this.flags = const {},
    this.category,
    this.from = '',
    this.words = '',
    this.days = 0,
    this.accountIds = const [],
    this.followView = false,
    this.preset,
    this.enabled = true,
    this.icon,
  });

  /// Предустановленные папки (29.11.2026, просьба владельца): как «папки
  /// поиска» Outlook. Первые три включены, остальные — выключены, их можно
  /// включить в «Настроить избранное» и в «Умных папках».
  static const presets = <SmartFolder>[
    SmartFolder(id: 'preset_unread', name: '', preset: 'smartPresetUnread', flags: {MailFilter.unread}, followView: true),
    SmartFolder(id: 'preset_flagged', name: '', preset: 'smartPresetFlagged', flags: {MailFilter.flagged}, followView: true),
    SmartFolder(id: 'preset_tome', name: '', preset: 'smartPresetToMe', flags: {MailFilter.toMe}, followView: true),
    SmartFolder(
        id: 'preset_files',
        name: '',
        preset: 'smartPresetFiles',
        flags: {MailFilter.attachments},
        followView: true,
        enabled: false),
    SmartFolder(
        id: 'preset_week',
        name: '',
        preset: 'smartPresetWeekUnread',
        flags: {MailFilter.unread},
        days: 7,
        followView: true,
        enabled: false),
    SmartFolder(
        id: 'preset_mentions',
        name: '',
        preset: 'smartPresetMentions',
        flags: {MailFilter.mentions},
        followView: true,
        enabled: false),
    // Бывшие отборы «Избранного» (29.11.2026: «у нас теперь умные папки —
    // убрать лишнее из Избранного»).
    SmartFolder(
        id: 'preset_control',
        name: '',
        preset: 'controlFilter',
        flags: {MailFilter.control},
        followView: true,
        enabled: false),
    SmartFolder(
        id: 'preset_later', name: '', preset: 'laterFilter', flags: {MailFilter.later}, followView: true, enabled: false),
    SmartFolder(id: 'preset_vip', name: '', preset: 'vip', flags: {MailFilter.vip}, followView: true, enabled: false),
  ];

  /// Отбор «Избранного» до 2.7.6 → предустановленная умная папка.
  static const fromFavorites = <DrawerQuickItem, String>{
    DrawerQuickItem.unread: 'preset_unread',
    DrawerQuickItem.flagged: 'preset_flagged',
    DrawerQuickItem.control: 'preset_control',
    DrawerQuickItem.later: 'preset_later',
    DrawerQuickItem.vip: 'preset_vip',
    DrawerQuickItem.attachments: 'preset_files',
  };

  /// Название в меню: своё или (у предустановленной без своего) — на языке
  /// приложения. [tr] — перевод строки по ключу.
  String title(String Function(String key) tr) => name.trim().isNotEmpty || preset == null ? name : tr(preset!);

  /// Условия, которые можно выбрать (порядок — как в окне папки).
  static const flagChoices = [
    MailFilter.unread,
    MailFilter.flagged,
    MailFilter.toMe,
    MailFilter.mentions,
    MailFilter.attachments,
    MailFilter.vip,
    MailFilter.control,
    MailFilter.later,
  ];

  /// Периоды в окне папки.
  static const periods = [0, 1, 7, 30, 90, 365];

  bool get hasConditions =>
      flags.isNotEmpty ||
      (category?.trim().isNotEmpty ?? false) ||
      from.trim().isNotEmpty ||
      words.trim().isNotEmpty ||
      days > 0;

  /// Отправители по отдельности.
  List<String> get senders => [
        for (final s in from.split(RegExp(r'[,;]')))
          if (s.trim().isNotEmpty) s.trim(),
      ];

  /// Начало периода; null — за всё время.
  DateTime? since(DateTime now) {
    if (days <= 0) return null;
    final today = DateTime(now.year, now.month, now.day);
    return days == 1 ? today : today.subtract(Duration(days: days - 1));
  }

  /// Ящики папки среди подключённых ([active] — id включённых ящиков,
  /// [view] — ящики, открытые в меню: один, группа или все).
  List<String> scope(List<String> active, {List<String> view = const []}) => followView
      ? [for (final a in active) if (view.contains(a)) a]
      : accountIds.isEmpty
          ? active
          : [for (final a in active) if (accountIds.contains(a)) a];

  /// Видна ли папка в меню при открытых ящиках [view]: с выбранными
  /// ящиками — только когда открыт один из них.
  bool visibleIn(List<String> view) => followView || accountIds.isEmpty || accountIds.any(view.contains);

  SmartFolder copyWith({
    String? name,
    Set<MailFilter>? flags,
    String? category,
    bool clearCategory = false,
    String? from,
    String? words,
    int? days,
    List<String>? accountIds,
    bool? followView,
    bool? enabled,
    String? icon,
    bool clearIcon = false,
  }) =>
      SmartFolder(
        id: id,
        name: name ?? this.name,
        flags: flags ?? this.flags,
        category: clearCategory ? null : (category ?? this.category),
        from: from ?? this.from,
        words: words ?? this.words,
        days: days ?? this.days,
        accountIds: accountIds ?? this.accountIds,
        followView: followView ?? this.followView,
        preset: preset,
        enabled: enabled ?? this.enabled,
        icon: clearIcon ? null : (icon ?? this.icon),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (flags.isNotEmpty) 'flags': [for (final f in flags) f.name],
        if (category != null) 'cat': category,
        if (from.isNotEmpty) 'from': from,
        if (words.isNotEmpty) 'words': words,
        if (days > 0) 'days': days,
        if (accountIds.isNotEmpty) 'acc': accountIds,
        if (followView) 'cur': true,
        if (preset != null) 'preset': preset,
        if (!enabled) 'off': true,
        if (icon != null) 'icon': icon,
      };

  static SmartFolder? fromJson(Object? j) {
    if (j is! Map) return null;
    final id = '${j['id'] ?? ''}';
    final name = '${j['name'] ?? ''}'.trim();
    final preset = j['preset'] is String ? j['preset'] as String : null;
    if (id.isEmpty || (name.isEmpty && preset == null)) return null;
    final byName = {for (final f in MailFilter.values) f.name: f};
    return SmartFolder(
      id: id,
      name: name,
      flags: {
        for (final f in (j['flags'] as List? ?? const []))
          if (byName['$f'] case final m? when m != MailFilter.none) m,
      },
      category: j['cat'] is String && (j['cat'] as String).isNotEmpty ? j['cat'] as String : null,
      from: j['from'] is String ? j['from'] as String : '',
      words: j['words'] is String ? j['words'] as String : '',
      days: (j['days'] as num?)?.toInt() ?? 0,
      accountIds: [for (final a in (j['acc'] as List? ?? const [])) '$a'],
      followView: j['cur'] == true,
      preset: preset,
      enabled: j['off'] != true,
      icon: j['icon'] is String && smartFolderIcons.containsKey(j['icon']) ? j['icon'] as String : null,
    );
  }

  /// Фильтр ленты в базе. [vipEmails] и [vipKeywords] — список VIP
  /// (нужен, если среди условий есть VIP). «Мне» и точное совпадение
  /// категории проверяются в памяти ([EmailsNotifier]).
  EmailListFilter sqlFilter({
    DateTime? now,
    List<String> vipEmails = const [],
    List<String> vipKeywords = const [],
    Map<String, List<String>> excludedFolders = const {},
    bool unreadOnly = false,
  }) =>
      EmailListFilter(
        unread: unreadOnly || flags.contains(MailFilter.unread),
        flagged: flags.contains(MailFilter.flagged),
        control: flags.contains(MailFilter.control),
        later: flags.contains(MailFilter.later),
        attachments: flags.contains(MailFilter.attachments),
        mentions: flags.contains(MailFilter.mentions),
        vip: flags.contains(MailFilter.vip),
        vipEmails: flags.contains(MailFilter.vip) ? vipEmails : const [],
        vipKeywords: flags.contains(MailFilter.vip) ? vipKeywords : const [],
        since: since(now ?? DateTime.now()),
        tag: category,
        fromAny: senders,
        words: words.trim().isEmpty ? null : words.trim(),
        excludedFolders: excludedFolders,
      );
}

/// Список умных папок (настройки приложения, только это устройство).
class SmartFoldersNotifier extends Notifier<List<SmartFolder>> {
  static const prefsKey = 'smart_folders_v1';

  static const _seenKey = 'smart_presets_seen_v1';
  static const _followKey = 'smart_presets_follow_v1';

  @override
  List<SmartFolder> build() {
    final prefs = ref.read(sharedPrefsProvider);
    mergeSmartIntoFavorites(prefs);
    var list = <SmartFolder>[];
    try {
      final raw = prefs.getString(prefsKey);
      if (raw != null) {
        list = [
          for (final j in (jsonDecode(raw) as List))
            ?SmartFolder.fromJson(j),
        ];
      }
    } catch (_) {}
    // Предустановленные, которых пользователь ещё не видел (первый запуск
    // или новые в обновлении), — в список; удалённые им не возвращаются.
    // 2.7.7: готовые папки 2.7.6 (все ящики), которые не меняли, — для
    // открытого ящика, один раз.
    if (prefs.getBool(_followKey) != true) {
      list = [
        for (final f in list)
          if (f.preset != null && f.accountIds.isEmpty && !f.followView && f.name.isEmpty)
            f.copyWith(followView: true)
          else
            f,
      ];
      unawaited(prefs.setBool(_followKey, true));
      unawaited(prefs.setString(prefsKey, jsonEncode([for (final f in list) f.toJson()])));
    }
    final seen = {...?prefs.getStringList(_seenKey)};
    final fresh = [for (final p in SmartFolder.presets) if (!seen.contains(p.id) && !list.any((f) => f.id == p.id)) p];
    if (fresh.isEmpty) return list;
    // Отборы, включённые в «Избранном» до 2.7.6, — включёнными умными
    // папками (из «Избранного» они убраны).
    final hidden = ref.read(hiddenQuickItemsProvider);
    final on = {
      for (final e in SmartFolder.fromFavorites.entries)
        if (!hidden.contains(e.key)) e.value,
    };
    list = [
      for (final f in list) on.contains(f.id) ? f.copyWith(enabled: true) : f,
      for (final p in fresh) on.contains(p.id) ? p.copyWith(enabled: true) : p,
    ];
    unawaited(prefs.setStringList(_seenKey, [...seen, for (final p in SmartFolder.presets) p.id]));
    unawaited(prefs.setString(prefsKey, jsonEncode([for (final f in list) f.toJson()])));
    return list;
  }

  static String newId() => 'sf${DateTime.now().microsecondsSinceEpoch}';

  /// Сохранить: новую — в конец, прежнюю — на её место.
  Future<void> save(SmartFolder folder) async {
    state = state.any((f) => f.id == folder.id)
        ? [for (final f in state) f.id == folder.id ? folder : f]
        : [...state, folder];
    await _persist();
  }

  Future<void> remove(String id) async {
    state = [for (final f in state) if (f.id != id) f];
    await _persist();
  }

  /// Включить или выключить: выключенная пропадает из меню (открытая —
  /// закрывается), но остаётся кнопкой на карточке ящика в «Моих аккаунтах»,
  /// если её туда вынесли.
  Future<void> setEnabled(String id, bool on) async {
    state = [for (final f in state) f.id == id ? f.copyWith(enabled: on) : f];
    if (!on && ref.read(smartFolderSelectionProvider)?.id == id) {
      ref.read(smartFolderSelectionProvider.notifier).close();
    }
    await _persist();
  }

  /// Вернуть предустановленные, которых нет в списке (удалённые).
  Future<void> restorePresets() async {
    state = [
      ...state,
      for (final p in SmartFolder.presets)
        if (!state.any((f) => f.id == p.id)) p,
    ];
    await _persist();
  }

  Future<void> _persist() =>
      ref.read(sharedPrefsProvider).setString(prefsKey, jsonEncode([for (final f in state) f.toJson()]));
}

final smartFoldersProvider = NotifierProvider<SmartFoldersNotifier, List<SmartFolder>>(SmartFoldersNotifier.new);

/// Что сейчас выбрано в ленте (папка, «Вся почта», «Все ящики», группа,
/// ящик) — одной строкой. [get] — ref.read или ref.watch.
String smartViewKey(T Function<T>(ProviderListenable<T> provider) get) => [
      get(selectedFolderIdProvider),
      get(unifiedModeProvider),
      get(allAccountsModeProvider),
      get(activeGroupIdProvider),
      get(activeAccountProvider.select((a) => a?.id)),
    ].join('|');

/// Открытая умная папка и вид ленты, в котором её открыли. Выбрали папку,
/// ящик, группу, «Все ящики» или «Всю почту» — папка закрывается.
class SmartFolderSelection extends Notifier<({String id, String view})?> {
  @override
  ({String id, String view})? build() {
    void check(Object? prev, Object? next) {
      if (prev == next || state == null) return;
      // Не во время построения экрана (меню пересчитывает ящик, когда
      // строится): после кадра, если вид действительно сменился.
      scheduleMicrotask(() {
        final s = state;
        if (s != null && smartViewKey(ref.read) != s.view) state = null;
      });
    }

    ref.listen<String?>(selectedFolderIdProvider, check);
    ref.listen<bool>(unifiedModeProvider, check);
    ref.listen<bool>(allAccountsModeProvider, check);
    ref.listen<String?>(activeGroupIdProvider, check);
    ref.listen<String?>(activeAccountProvider.select((a) => a?.id), check);
    return null;
  }

  /// Открыть папку: лента — её письма (фильтр и категория ленты сброшены).
  void open(String id) {
    ref.read(mailFilterProvider.notifier).state = MailFilter.none;
    ref.read(tagFilterProvider.notifier).state = null;
    ref.read(unifiedModeProvider.notifier).state = true;
    ref.read(selectedFolderIdProvider.notifier).state = null;
    state = (id: id, view: smartViewKey(ref.read));
  }

  void close() => state = null;
}

final smartFolderSelectionProvider =
    NotifierProvider<SmartFolderSelection, ({String id, String view})?>(SmartFolderSelection.new);

/// Открытая умная папка (id); null — обычная лента. Вид ленты сменился,
/// папку удалили — null сразу, без ожидания.
final selectedSmartFolderProvider = Provider<String?>((ref) {
  final sel = ref.watch(smartFolderSelectionProvider);
  if (sel == null || smartViewKey(ref.watch) != sel.view) return null;
  return ref.watch(smartFoldersProvider).any((f) => f.id == sel.id) ? sel.id : null;
});

/// Открытая умная папка; null — обычная лента.
final openSmartFolderProvider = Provider<SmartFolder?>((ref) {
  final id = ref.watch(selectedSmartFolderProvider);
  if (id == null) return null;
  return ref.watch(smartFoldersProvider).where((f) => f.id == id).firstOrNull;
});

/// Ящики, открытые в меню: группа, все (в «Хабе аккаунтов») или один.
List<String> smartViewAccounts(T Function<T>(ProviderListenable<T> provider) get) {
  final group = get(activeGroupAccountIdsProvider);
  if (group.isNotEmpty) return group;
  if (get(allAccountsModeProvider)) {
    final ids = get(accountsProvider.select((l) => [for (final a in l) if (a.isActive) a.id].join(',')));
    return ids.isEmpty ? const [] : ids.split(',');
  }
  return [?get(activeAccountProvider.select((a) => a?.id))];
}

/// Непрочитанные в умной папке — число на её плитке. Условие «Мне»
/// проверяется только в ленте: у такой папки числа нет (null).
final smartFolderUnreadProvider =
    StreamProvider.family<int?, String>((ref, id) => _smartUnread(ref, id, smartViewAccounts(ref.watch)));

/// Непрочитанные в умной папке на карточке ящика [account] в «Моих
/// аккаунтах» (30.11.2026): столько, сколько покажет папка, открытая из
/// этого ящика.
final smartFolderAccountUnreadProvider = StreamProvider.family<int?, ({String id, String account})>(
    (ref, key) => _smartUnread(ref, key.id, [key.account]));

Stream<int?> _smartUnread(Ref ref, String id, List<String> view) async* {
  final folder = ref.watch(smartFoldersProvider).where((f) => f.id == id).firstOrNull;
  if (folder == null || folder.flags.contains(MailFilter.toMe)) {
    yield null;
    return;
  }
  final active = ref.watch(accountsProvider.select((list) => [for (final a in list) if (a.isActive) a.id].join(',')));
  final ids = folder.scope(active.isEmpty ? const [] : active.split(','), view: view);
  if (ids.isEmpty) {
    yield 0;
    return;
  }
  final db = ref.watch(databaseProvider);
  final focus = ref.read(focusModeProvider);
  final excluded = await db.excludedFolderIds();
  yield* db.watchAllAccountsCount(
    accountIds: ids,
    filter: folder.sqlFilter(
      vipEmails: [for (final v in focus.vipEmails) v.trim().toLowerCase()],
      vipKeywords: [for (final v in focus.vipKeywords) v.trim().toLowerCase()],
      excludedFolders: excluded,
      unreadOnly: true,
    ),
  );
}

/// Значки на выбор в окне умной папки (01.12.2026, просьба владельца:
/// «возможность выбора иконки при создании или редактировании умной
/// папки»). Ключ хранится в папке — порядок и значки можно менять, ключи —
/// нет.
const smartFolderIcons = <String, IconData>{
  'search': AppIcons.manage_search,
  'unread': AppIcons.mark_email_unread,
  'flag': AppIcons.flag,
  'star': AppIcons.star,
  'person': AppIcons.person,
  'group': AppIcons.group,
  'work': AppIcons.work,
  'home': AppIcons.home,
  'mention': AppIcons.alternate_email,
  'attach': AppIcons.attach_file,
  'label': AppIcons.label,
  'task': AppIcons.task_alt,
  'later': AppIcons.watch_later,
  'event': AppIcons.event,
  'today': AppIcons.today,
  'bills': AppIcons.receipt_long,
  'payments': AppIcons.payments,
  'bank': AppIcons.account_balance,
  'savings': AppIcons.savings,
  'shop': AppIcons.shopping_cart,
  'delivery': AppIcons.local_shipping,
  'travel': AppIcons.flight,
  'school': AppIcons.school,
  'news': AppIcons.newspaper,
  'campaign': AppIcons.campaign,
  'chat': AppIcons.chat,
  'deal': AppIcons.handshake,
  'support': AppIcons.support_agent,
  'docs': AppIcons.description,
  'code': AppIcons.code,
  'important': AppIcons.priority_high,
  'secure': AppIcons.lock,
  'favorite': AppIcons.favorite,
  'bolt': AppIcons.bolt,
  'notify': AppIcons.notifications,
  'special': AppIcons.folder_special,
};

/// Значок умной папки: выбранный человеком, иначе — по главному условию.
IconData smartFolderIcon(SmartFolder f) {
  if (smartFolderIcons[f.icon] case final chosen?) return chosen;
  return smartFolderAutoIcon(f);
}

/// Значок по главному условию (выбор «Авто» в окне папки).
IconData smartFolderAutoIcon(SmartFolder f) {
  if (f.words.trim().isNotEmpty || f.from.trim().isNotEmpty) return AppIcons.manage_search;
  for (final (flag, icon) in const [
    (MailFilter.unread, AppIcons.mark_email_unread),
    (MailFilter.flagged, AppIcons.flag),
    (MailFilter.toMe, AppIcons.person),
    (MailFilter.mentions, AppIcons.alternate_email),
    (MailFilter.attachments, AppIcons.attach_file),
    (MailFilter.vip, AppIcons.star),
    (MailFilter.control, AppIcons.task_alt),
    (MailFilter.later, AppIcons.watch_later),
  ]) {
    if (f.flags.contains(flag)) return icon;
  }
  if (f.category != null) return AppIcons.label;
  if (f.days > 0) return AppIcons.today;
  return AppIcons.manage_search;
}

/// Свёрнутые разделы бокового меню (29.11.2026, просьба владельца: «Папки»
/// свернуть и пользоваться только умными папками): «folders».
class DrawerSectionsNotifier extends Notifier<Set<String>> {
  static const prefsKey = 'drawer_collapsed_sections_v1';
  static const folders = 'folders';

  @override
  Set<String> build() => {...?ref.read(sharedPrefsProvider).getStringList(prefsKey)};

  Future<void> toggle(String section) async {
    state = state.contains(section) ? ({...state}..remove(section)) : {...state, section};
    await ref.read(sharedPrefsProvider).setStringList(prefsKey, state.toList());
  }
}

final drawerCollapsedSectionsProvider =
    NotifierProvider<DrawerSectionsNotifier, Set<String>>(DrawerSectionsNotifier.new);

// lib/features/mail/providers/drawer_prefs.dart
// Настройки бокового меню, которые пользователь меняет сам:
//  · какие быстрые разделы видны в «Избранном» (Все письма, Непрочитанные…);
//  · какие ветки дерева папок свёрнуты.
// Хранятся в SharedPreferences — это вид меню, а не данные ящика; при
// переустановке теряются без вреда. Избранные ПАПКИ хранятся в базе
// (folders.is_favorite), рядом с самой папкой.

import 'dart:async' show scheduleMicrotask, unawaited;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart' show SharedPreferences;

import '../../../data/providers/shared_prefs_provider.dart';
import 'peek_buttons.dart' show MailMoreAction;
import '../../../services/assignments/assignment_service.dart' show assignmentsProvider;
import 'favorites_merge.dart';

/// Быстрые разделы «Избранного». Порядок — как в меню.
/// fileHub — «Файлы из писем»: по умолчанию виден.
/// notes — «Заметки» (раньше отдельный раздел «Разделы»), tasks — «Задачи»,
/// показываются, только если их вкладка скрыта в нижней панели.
/// myDay, settings, theme — из бывшего меню «Ещё» (1.6.40): по умолчанию
/// видны (у тех, кто уже настраивал избранное, тоже — их нет в сохранённом
/// списке скрытых).
/// calendar, contacts — «Календарь» и «Контакты» (2.2.0, просьба
/// пользователя 10.11.2026: раздел, убранный с нижней панели, — в
/// «Избранном»); по умолчанию скрыты, пока их не включат или не уберут с
/// панели.
/// board — «Сводка ящиков» (2.7.4): по умолчанию видна.
enum DrawerQuickItem { allAccounts, allMail, unread, flagged, vip, attachments, fileHub, notes, tasks, control, later, triage, myDay, settings, assignments, calendar, contacts, board }

const _kHiddenQuick = 'drawer_quick_hidden';
const _kCollapsed = 'drawer_collapsed_folders';

/// Скрытые быстрые разделы (по умолчанию видны все).
class HiddenQuickItemsNotifier extends Notifier<Set<DrawerQuickItem>> {
  @override
  Set<DrawerQuickItem> build() {
    mergeSmartIntoFavorites(ref.read(sharedPrefsProvider));
    final raw = ref.read(sharedPrefsProvider).getStringList(_kHiddenQuick);
    // По умолчанию фильтры (Непрочитанные, С флагом, VIP, Вложения) скрыты:
    // они дублируют кнопку фильтра в шапке списка и занимали полменю.
    // Включаются в настройке избранного.
    if (raw == null) {
      return {
        ..._defaultHidden,
        if (ref.read(sharedPrefsProvider).getBool(newUserKey) ?? false) DrawerQuickItem.assignments,
      };
    }
    return {
      for (final name in raw)
        for (final v in DrawerQuickItem.values)
          if (v.name == name) v,
      // Появились позже — скрыты, пока их не включат явно (11.10.2026):
      // иначе у тех, кто уже менял избранное, они показались бы сами.
      for (final v in _optIn)
        if (!(ref.read(sharedPrefsProvider).getBool('$_kOptInOn${v.name}') ?? false)) v,
    };
  }

  /// «Поручения» скрыты как у нового пользователя, а не им самим.
  static const newUserKey = 'drawer_quick_new_user';

  /// Первый запуск (27.12.2026, решение владельца): «Поручения» в меню не
  /// показываются, пока их не включат или пока не появится первое поручение.
  /// У тех, кто пользовался приложением раньше, всё остаётся.
  Future<void> startAsNewUser() async {
    final prefs = ref.read(sharedPrefsProvider);
    if (prefs.getStringList(_kHiddenQuick) != null) return;
    await prefs.setBool(newUserKey, true);
    // И меню компьютера — сразу в новом порядке, с ящиками сверху.
    await ref.read(drawerOrderProvider(true).notifier).set(DrawerOrderNotifier.standard);
    state = {...state, DrawerQuickItem.assignments};
  }

  /// Убрать все быстрые разделы (перенос прежнего меню).
  static Future<void> hideAll(SharedPreferences prefs) async {
    for (final v in _optIn) {
      unawaited(prefs.setBool('$_kOptInOn${v.name}', false));
    }
    await prefs.setStringList(_kHiddenQuick, [for (final v in DrawerQuickItem.values) v.name]);
  }

  /// Появилось первое поручение — раздел нужен, правило для новых снято.
  Future<void> revealAssignments() async {
    if (ref.read(sharedPrefsProvider).getBool(newUserKey) ?? false) {
      await setVisible(DrawerQuickItem.assignments, true);
    }
  }

  Future<void> setVisible(DrawerQuickItem item, bool visible) async {
    // Решил сам — дальше только его выбор.
    if (item == DrawerQuickItem.assignments) await ref.read(sharedPrefsProvider).remove(newUserKey);
    if (_optIn.contains(item)) {
      await ref.read(sharedPrefsProvider).setBool('$_kOptInOn${item.name}', visible);
    }
    final next = {...state};
    visible ? next.remove(item) : next.add(item);
    state = next;
    await ref.read(sharedPrefsProvider)
        .setStringList(_kHiddenQuick, [for (final v in next) v.name]);
  }
}

/// Разделы, которые нужно включить явно (по умолчанию скрыты всегда).
const _optIn = {DrawerQuickItem.triage, DrawerQuickItem.calendar, DrawerQuickItem.contacts};
const _kOptInOn = 'drawer_quick_on_';

const _defaultHidden = {
  DrawerQuickItem.triage,
  DrawerQuickItem.calendar,
  DrawerQuickItem.contacts,
  DrawerQuickItem.unread,
  DrawerQuickItem.flagged,
  DrawerQuickItem.vip,
  DrawerQuickItem.attachments,
};

final hiddenQuickItemsProvider =
    NotifierProvider<HiddenQuickItemsNotifier, Set<DrawerQuickItem>>(
        HiddenQuickItemsNotifier.new);

/// true — «Поручения» скрыты как у нового пользователя. Кто показывает меню,
/// следит за этим провайдером: первое поручение (своё или пришедшее) открывает
/// раздел насовсем.
final assignmentsHiddenForNewUserProvider = Provider.autoDispose<bool>((ref) {
  if (!ref.watch(hiddenQuickItemsProvider).contains(DrawerQuickItem.assignments)) return false;
  if (!(ref.read(sharedPrefsProvider).getBool(HiddenQuickItemsNotifier.newUserKey) ?? false)) return false;
  final items = ref.read(hiddenQuickItemsProvider.notifier);
  ref.listen(assignmentsProvider, fireImmediately: true, (_, next) {
    // Во время построения чужое состояние менять нельзя — сразу после него.
    if (next.value?.isNotEmpty ?? false) scheduleMicrotask(items.revealAssignments);
  });
  return true;
});

/// Разделы приложения в «Избранном» — ключи плиток, в порядке меню (по
/// умолчанию — после почты, умных папок и избранных папок).
final favoriteSections = [
  for (final v in const [
    DrawerQuickItem.calendar,
    DrawerQuickItem.contacts,
    DrawerQuickItem.myDay,
    DrawerQuickItem.board,
    DrawerQuickItem.assignments,
    DrawerQuickItem.fileHub,
    DrawerQuickItem.notes,
    DrawerQuickItem.tasks,
    DrawerQuickItem.settings,
  ])
    v.name,
];

/// Плитки «Избранного» (1.10.2, просьба владельца: «панелями в стиле пуска
/// Windows 10»): ключи пунктов, показанных только значком; остальные — значок
/// с подписью. Ключ — DrawerQuickItem.name, «group:<id>»,
/// «folder:<ящик>/<папка>» или «smart:<id>» (умная папка). Разделы
/// приложения по умолчанию маленькие (27.12.2026): почта и папки важнее.
class FavoriteIconOnlyNotifier extends Notifier<Set<String>> {
  static const prefKey = 'drawer_fav_icon_only';

  @override
  Set<String> build() {
    final prefs = ref.read(sharedPrefsProvider);
    mergeSmartIntoFavorites(prefs);
    return (prefs.getStringList(prefKey) ?? const []).toSet();
  }

  static String folderKey(String accountId, String folderId) => 'folder:$accountId/$folderId';
  static String groupKey(String id) => 'group:$id';

  /// Плитка умной папки.
  static String smartKey(String id) => 'smart:$id';

  Future<void> set(String key, bool iconOnly) async {
    final next = {...state};
    iconOnly ? next.add(key) : next.remove(key);
    state = next;
    await ref.read(sharedPrefsProvider).setStringList(prefKey, next.toList());
  }
}

final favoriteIconOnlyProvider =
    NotifierProvider<FavoriteIconOnlyNotifier, Set<String>>(FavoriteIconOnlyNotifier.new);

/// Свёрнутые ветки дерева папок: ключ «аккаунт|папка». По умолчанию дерево
/// развёрнуто — как было раньше; свёрнутое запоминается между запусками.
class CollapsedFoldersNotifier extends Notifier<Set<String>> {
  @override
  Set<String> build() =>
      (ref.read(sharedPrefsProvider).getStringList(_kCollapsed) ?? const []).toSet();

  static String key(String accountId, String folderId) => '$accountId|$folderId';

  bool isCollapsed(String accountId, String folderId) =>
      state.contains(key(accountId, folderId));

  Future<void> toggle(String accountId, String folderId) async {
    final k = key(accountId, folderId);
    final next = {...state};
    if (!next.remove(k)) next.add(k);
    state = next;
    await ref.read(sharedPrefsProvider).setStringList(_kCollapsed, next.toList());
  }
}

final collapsedFoldersProvider =
    NotifierProvider<CollapsedFoldersNotifier, Set<String>>(CollapsedFoldersNotifier.new);

/// Разделы бокового меню, которые пользователь убрал (2.7.17, просьба
/// пользователей 07.12.2026): «Папки», «Избранное» (умные папки с 27.12.2026 —
/// его плитки). По умолчанию видны все. Вернуть — «Настройки → Текст и экран → Разделы
/// бокового меню»; вход в настройки в меню остаётся всегда (MailDrawer:
/// без плитки «Настройки» и ряда ящиков — строка «Настройки» внизу).
enum DrawerSection { folders, favorites }

class HiddenDrawerSectionsNotifier extends Notifier<Set<DrawerSection>> {
  static const prefKey = 'drawer_sections_hidden';

  @override
  Set<DrawerSection> build() {
    final prefs = ref.read(sharedPrefsProvider);
    mergeSmartIntoFavorites(prefs);
    return {
      for (final name in prefs.getStringList(prefKey) ?? const <String>[])
        for (final v in DrawerSection.values)
          if (v.name == name) v,
    };
  }

  Future<void> setVisible(DrawerSection section, bool visible) async {
    final next = {...state};
    visible ? next.remove(section) : next.add(section);
    state = next;
    await ref.read(sharedPrefsProvider).setStringList(prefKey, [for (final v in next) v.name]);
  }
}

final hiddenDrawerSectionsProvider =
    NotifierProvider<HiddenDrawerSectionsNotifier, Set<DrawerSection>>(HiddenDrawerSectionsNotifier.new);

/// Части бокового меню планшета и компьютера (02.01.2027). Имена хранятся в
/// настройках — не менять.
enum DrawerBlock { boxes, sections, folders, favorites }

/// Порядок частей бокового меню — отдельно для планшета и для компьютера. На
/// телефоне порядок один: ящики внизу, под большим пальцем.
///
/// Кто ничего не менял, у того всё на прежних местах: на планшете ящики
/// сверху, на компьютере — внизу (или как выбрано прежним «Ящики сверху»).
/// Поставивший приложение впервые видит ящики сверху везде ([standard]).
class DrawerOrderNotifier extends Notifier<List<DrawerBlock>> {
  DrawerOrderNotifier(this.desktop);
  final bool desktop;

  static const standard = DrawerBlock.values;
  static const _before = [DrawerBlock.sections, DrawerBlock.folders, DrawerBlock.favorites, DrawerBlock.boxes];

  /// Прежний выключатель «Ящики сверху» (ревью 01.01.2027, UI-06).
  static const _kBoxesOnTop = 'drawer_boxes_on_top';
  String get _key => 'drawer_blocks_${desktop ? 'desktop' : 'tablet'}';

  @override
  List<DrawerBlock> build() {
    final prefs = ref.read(sharedPrefsProvider);
    final saved = prefs.getStringList(_key);
    if (saved != null) return repair(saved);
    return (prefs.getBool(_kBoxesOnTop) ?? !desktop) ? standard : _before;
  }

  /// Повторы и неизвестные имена — убрать, недостающие части — один раз, на
  /// своём обычном месте (перед той, что стоит за ними в [standard]).
  static List<DrawerBlock> repair(List<String> names) {
    final out = <DrawerBlock>{
      for (final n in names) ?DrawerBlock.values.asNameMap()[n],
    }.toList();
    for (final b in standard.reversed) {
      if (out.contains(b)) continue;
      final next = b.index + 1 < standard.length ? out.indexOf(standard[b.index + 1]) : -1;
      next < 0 ? out.add(b) : out.insert(next, b);
    }
    return out;
  }

  Future<void> set(List<DrawerBlock> order) async {
    state = repair([for (final b in order) b.name]);
    await ref.read(sharedPrefsProvider).setStringList(_key, [for (final b in state) b.name]);
  }
}

/// Ключ — компьютер (true) или планшет (false).
final drawerOrderProvider =
    NotifierProvider.family<DrawerOrderNotifier, List<DrawerBlock>, bool>(DrawerOrderNotifier.new);

/// Меню папок закреплено постоянной панелью (планшет и компьютер, 1.6.40,
/// просьба владельца — «значок фиксации панели»). null — как раньше: на
/// широком окне (от 1040) закреплено, уже — выдвигается.
class DrawerPinnedNotifier extends Notifier<bool?> {
  static const _k = 'drawer_pinned';

  @override
  bool? build() => ref.read(sharedPrefsProvider).getBool(_k);

  Future<void> set(bool pinned) async {
    state = pinned;
    await ref.read(sharedPrefsProvider).setBool(_k, pinned);
  }
}

final drawerPinnedProvider = NotifierProvider<DrawerPinnedNotifier, bool?>(DrawerPinnedNotifier.new);

/// Меню ящиков и папок на телефоне — справа (портрет «Меню» внизу справа,
/// свайп от правого края) или слева (по умолчанию: портрет внизу слева,
/// свайп от левого края). Настройка — «Общие → Меню», 1.6.40: части
/// тестировщиков удобнее справа, части — слева.
class MenuOnRightNotifier extends Notifier<bool> {
  static const _k = 'menu_on_right';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? false;

  /// Сторона меню; портрет «Меню» на нижней панели — с края этой стороны
  /// (phoneBarProvider следит сам).
  Future<void> set(bool right) async {
    state = right;
    await ref.read(sharedPrefsProvider).setBool(_k, right);
  }
}

final menuOnRightProvider = NotifierProvider<MenuOnRightNotifier, bool>(MenuOnRightNotifier.new);

/// Нижняя панель телефона «островом» (13.12.2026, просьба владельца: «не от
/// края до края, а островом», как в Telegram): скруглённая, с полями по
/// краям и снизу. По умолчанию включена; выключатель — «Общие → Нижняя
/// панель» (вернуть панель во всю ширину).
class BarIslandNotifier extends Notifier<bool> {
  static const _k = 'phone_bar_island';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? true;

  Future<void> set(bool island) async {
    state = island;
    await ref.read(sharedPrefsProvider).setBool(_k, island);
  }
}

final barIslandProvider = NotifierProvider<BarIslandNotifier, bool>(BarIslandNotifier.new);

/// Разделы нижней панели телефона (2.2.0, просьба пользователя 10.11.2026:
/// «контакты редко нужны — в избранное, а „Мой день“ — в нижний бар»).
/// Четыре места — по два слева и справа от кнопки «Создать», она всегда в
/// центре. «Почта» и «Меню» на панели всегда (решение владельца 10.11.2026):
/// «Почту» можно поставить на любое место, «Меню» — только с края, слева
/// или справа, с той же стороны выезжает меню (настройка «Общие → Меню
/// ящиков и папок», menuOnRightProvider).
enum BarItem { mail, calendar, contacts, tasks, myDay, board, notes, assignments, files, menu }

/// Пункт «Избранного» того же раздела (у почты и меню — нет).
DrawerQuickItem? quickItemOf(BarItem i) => switch (i) {
      BarItem.calendar => DrawerQuickItem.calendar,
      BarItem.contacts => DrawerQuickItem.contacts,
      BarItem.tasks => DrawerQuickItem.tasks,
      BarItem.myDay => DrawerQuickItem.myDay,
      BarItem.board => DrawerQuickItem.board,
      BarItem.notes => DrawerQuickItem.notes,
      BarItem.assignments => DrawerQuickItem.assignments,
      BarItem.files => DrawerQuickItem.fileHub,
      BarItem.mail || BarItem.menu => null,
    };

/// Порядок разделов на панели: «Меню» с края по стороне меню и три места
/// рядом. Хранятся только три места (без «Меню»); пока пользователь панель
/// не менял — как раньше: «Почта · Календарь · Контакты».
class PhoneBarNotifier extends Notifier<List<BarItem>> {
  static const prefKey = 'phone_bar';
  static const slots = 4;
  static const defaultRest = [BarItem.mail, BarItem.calendar, BarItem.contacts];

  /// Вся панель: три места [rest] и «Меню» с края.
  static List<BarItem> compose(List<BarItem> rest, {required bool menuOnRight}) =>
      List.unmodifiable(menuOnRight ? [...rest, BarItem.menu] : [BarItem.menu, ...rest]);

  static List<BarItem> defaults({required bool menuOnRight}) => compose(defaultRest, menuOnRight: menuOnRight);

  /// Сохранённые три места: разные разделы, среди них «Почта» или «Мои
  /// аккаунты»; «Меню» из записи (её первого вида, где оно было одним из
  /// четырёх) — убирается. Иначе null.
  static List<BarItem>? parse(List<String>? raw) {
    if (raw == null) return null;
    final out = <BarItem>[];
    for (final name in raw) {
      final v = BarItem.values.where((e) => e.name == name).firstOrNull;
      if (v == null || out.contains(v)) return null;
      if (v != BarItem.menu) out.add(v);
    }
    if (out.length != slots - 1 || !out.any(anchor)) return null;
    return List.unmodifiable(out);
  }

  /// Что показать: раздел, выключенный в «Профиле» (задачи, заметки, файлы,
  /// «Мой день»), заменяется первым доступным, которого на панели нет.
  /// Сохранённый порядок не меняется — включил раздел снова, и он на месте.
  static List<BarItem> visible(List<BarItem> bar, bool Function(BarItem) available) {
    const spare = [
      BarItem.mail, BarItem.calendar, BarItem.contacts, BarItem.tasks, BarItem.myDay, BarItem.notes,
      BarItem.assignments, BarItem.files, BarItem.board,
    ];
    final out = [...bar];
    for (var i = 0; i < out.length; i++) {
      if (out[i] == BarItem.menu || out[i] == BarItem.mail || available(out[i])) continue;
      final sub = spare.where((s) => available(s) && !out.contains(s)).firstOrNull;
      if (sub != null) out[i] = sub;
    }
    return out;
  }

  bool get customized => ref.read(sharedPrefsProvider).getStringList(prefKey) != null;

  /// «Почта» и «Мои аккаунты» взаимозаменяемы (01.12.2026, замечание
  /// владельца: «почту можно поменять на „Мои аккаунты“»): на панели всегда
  /// хотя бы один из них — вход в почту. Последний из них можно только
  /// переставить или заменить другим.
  static bool anchor(BarItem i) => i == BarItem.mail || i == BarItem.board;

  @override
  List<BarItem> build() => compose(
        parse(ref.read(sharedPrefsProvider).getStringList(prefKey)) ?? defaultRest,
        menuOnRight: ref.watch(menuOnRightProvider),
      );

  /// [item] — на место [slot]. Место «Меню» не меняется (его сторона — в
  /// menuOnRightProvider). Раздел, который уже на панели, меняется местами с
  /// прежним. Без «Почты» и «Моих аккаунтов» сразу панель не остаётся:
  /// последний из них можно переставить или заменить другим. Возвращает раздел,
  /// ушедший с панели, или null.
  Future<BarItem?> place(int slot, BarItem item) async {
    final old = state[slot];
    if (old == item || old == BarItem.menu || item == BarItem.menu) return null;
    final rest = [for (final v in state) if (v != BarItem.menu) v];
    final i = rest.indexOf(old);
    final at = rest.indexOf(item);
    if (at >= 0) {
      rest[at] = old;
      rest[i] = item;
      await _save(rest);
      return null;
    }
    rest[i] = item;
    if (!rest.any(anchor)) return null;
    await _save(rest);
    // Убранный раздел — в «Избранное», чтобы не потерять к нему дорогу.
    final quick = quickItemOf(old);
    if (quick != null && ref.read(hiddenQuickItemsProvider).contains(quick)) {
      await ref.read(hiddenQuickItemsProvider.notifier).setVisible(quick, true);
    }
    return old;
  }

  /// Как по умолчанию.
  Future<void> reset() async {
    await ref.read(sharedPrefsProvider).remove(prefKey);
    state = defaults(menuOnRight: ref.read(menuOnRightProvider));
  }

  Future<void> _save(List<BarItem> rest) async {
    state = compose(rest, menuOnRight: ref.read(menuOnRightProvider));
    await ref.read(sharedPrefsProvider).setStringList(prefKey, [for (final v in rest) v.name]);
  }
}

final phoneBarProvider = NotifierProvider<PhoneBarNotifier, List<BarItem>>(PhoneBarNotifier.new);

/// Быстрые фильтры строкой над лентой (1.6.45, из плана интерфейса 05.10:
/// «фильтры — чипами над списком»): «Непрочитанные», «Мне лично», «Сегодня»…
/// одним нажатием, без шторки фильтров. Включаются в «Настройки → Список
/// писем»; по умолчанию выключены — лента остаётся спокойной, фильтр есть в
/// меню «⋮» (телефон) и в шапке (широкое окно).
class QuickFiltersNotifier extends Notifier<bool> {
  static const _k = 'mail_quick_filters';

  @override
  // Снова выключены по умолчанию (02.01.2027, просьба владельца: «не хочется,
  // чтобы они всё время занимали место в ленте»); кто включал сам — останутся.
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? false;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_k, on);
  }
}

final quickFiltersProvider = NotifierProvider<QuickFiltersNotifier, bool>(QuickFiltersNotifier.new);

/// Поле поиска первой строкой ленты на телефоне (02.01.2027, просьба
/// владельца — настраиваемое, как быстрые фильтры). По умолчанию выключено:
/// поиск — в меню «⋮». В широком окне поле поиска стоит в шапке всегда.
class FeedSearchNotifier extends Notifier<bool> {
  static const _k = 'mail_feed_search';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? false;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_k, on);
  }
}

final feedSearchProvider = NotifierProvider<FeedSearchNotifier, bool>(FeedSearchNotifier.new);

/// Строка «Ответить…» внизу письма (1.6.49, как поле ввода в Telegram) —
/// по умолчанию включена.
class QuickReplyBarNotifier extends Notifier<bool> {
  static const _k = 'mail_quick_reply_bar';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? true;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_k, on);
  }
}

final quickReplyBarProvider = NotifierProvider<QuickReplyBarNotifier, bool>(QuickReplyBarNotifier.new);

/// Беседа «как чат» (1.6.49): старые письма сверху, новые — внизу, у строки
/// ответа; экран открывается на последнем письме. По умолчанию — как
/// раньше (новые сверху).
class ConvChatOrderNotifier extends Notifier<bool> {
  static const _k = 'conv_chat_order';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? false;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_k, on);
  }
}

final convChatOrderProvider = NotifierProvider<ConvChatOrderNotifier, bool>(ConvChatOrderNotifier.new);

/// Листать письма ленты свайпом влево-вправо (1.6.49+95) — по умолчанию
/// включено.
class MailSwipePagerNotifier extends Notifier<bool> {
  static const _k = 'mail_swipe_pager';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? true;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_k, on);
  }
}

final mailSwipePagerProvider = NotifierProvider<MailSwipePagerNotifier, bool>(MailSwipePagerNotifier.new);

/// Кнопки под открытым письмом (1.7.3; просьба тестировщиков 25.10.2026 —
/// порядок; владелец 16.12.2026 — набор: «эти кнопки нельзя изменить, а
/// только изменить порядок»). Действия — [MailMoreAction]: любое из «Ещё»
/// можно поставить на панель, любую кнопку, кроме самой «Ещё», — убрать (она
/// уходит в «Ещё»). На панели — до [maxBar] кнопок вместе с «Ещё»: шире
/// телефон их не вмещает. Черновику к ним добавляется «Изменить» рядом с
/// «Ответить».
///
/// По умолчанию с 2.6.9 (решение владельца 22.11.2026) — стандартно, как в
/// большинстве почтовых программ: слева направо «Ответить», «Ответить всем»,
/// «Переслать», «Позже», «Удалить», «Ещё». Под правую руку — зеркально:
/// «Ответить» под большим пальцем, «Удалить» подальше от системной «Назад».
/// Сохранённый выбор не трогается: имена прежних кнопок те же.
class MailBarOrderNotifier extends Notifier<List<MailMoreAction>> {
  static const _k = 'mail_bar_order';

  /// Кнопок на панели вместе с «Ещё».
  static const maxBar = 6;

  /// Под правую руку: «Ответить» — справа (по умолчанию в 1.7.3–2.6.8).
  static const rightHand = [
    MailMoreAction.more,
    MailMoreAction.delete,
    MailMoreAction.later,
    MailMoreAction.forward,
    MailMoreAction.replyAll,
    MailMoreAction.reply,
  ];

  /// Стандартно (по умолчанию): «Ответить» — слева.
  static const leftHand = [
    MailMoreAction.reply,
    MailMoreAction.replyAll,
    MailMoreAction.forward,
    MailMoreAction.later,
    MailMoreAction.delete,
    MailMoreAction.more,
  ];

  @override
  List<MailMoreAction> build() {
    final raw = ref.read(sharedPrefsProvider).getStringList(_k);
    if (raw == null) return leftHand;
    return clean([
      for (final name in raw)
        for (final v in MailMoreAction.values)
          if (v.name == name) v,
    ]);
  }

  /// Без повторов, не больше [maxBar], «Ещё» — всегда (нет — в конец: без
  /// неё до остальных действий не добраться).
  static List<MailMoreAction> clean(List<MailMoreAction> list) {
    final out = <MailMoreAction>[];
    for (final a in list) {
      if (!out.contains(a)) out.add(a);
    }
    if (!out.contains(MailMoreAction.more)) out.add(MailMoreAction.more);
    while (out.length > maxBar) {
      out.removeAt(out.lastIndexWhere((a) => a != MailMoreAction.more));
    }
    return List.unmodifiable(out);
  }

  Future<void> set(List<MailMoreAction> order) async {
    state = clean(order);
    await ref.read(sharedPrefsProvider).setStringList(_k, [for (final v in state) v.name]);
  }

  /// Переставить кнопку (ReorderableListView: [to] — до удаления [from]).
  Future<void> move(int from, int to) async {
    final list = [...state];
    if (to > from) to -= 1;
    final v = list.removeAt(from);
    list.insert(to, v);
    await set(list);
  }

  /// Кнопку — на панель, перед «Ещё» (панель полна — ничего).
  Future<void> add(MailMoreAction a) async {
    if (state.contains(a) || state.length >= maxBar) return;
    final list = [...state];
    final at = list.indexOf(MailMoreAction.more);
    // «Ещё» справа — новая кнопка перед ней; «Ещё» слева (под правую руку)
    // — после неё.
    list.insert(at == list.length - 1 ? at : at + 1, a);
    await set(list);
  }

  /// Кнопку — с панели в «Ещё»; саму «Ещё» не убрать.
  Future<void> remove(MailMoreAction a) async {
    if (a == MailMoreAction.more) return;
    await set([for (final x in state) if (x != a) x]);
  }

  static bool same(List<MailMoreAction> a, List<MailMoreAction> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

final mailBarOrderProvider =
    NotifierProvider<MailBarOrderNotifier, List<MailMoreAction>>(MailBarOrderNotifier.new);

/// Спрашивать перед удалением письма кнопкой «Удалить» в письме (1.7.3):
/// по умолчанию — да (письма удаляли случайно; «Вернуть» над лентой
/// замечают не все). Свайп в ленте и выбор нескольких писем — без вопроса,
/// как раньше: там «Удалено · Вернуть» видно сразу.
class ConfirmMailDeleteNotifier extends Notifier<bool> {
  static const _k = 'mail_confirm_delete';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(_k) ?? true;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(_k, on);
  }
}

final confirmMailDeleteProvider =
    NotifierProvider<ConfirmMailDeleteNotifier, bool>(ConfirmMailDeleteNotifier.new);

/// Порядок плиток «Избранного» (1.10.5, просьба владельца 03.11.2026:
/// «возможность менять порядок пунктов»): ключи плиток в нужном порядке
/// (те же, что у [FavoriteIconOnlyNotifier]). Плитки, которых в списке нет
/// (новые), — за своей обычной соседкой ([orderFavorites]).
class FavoriteOrderNotifier extends Notifier<List<String>> {
  static const _k = 'drawer_fav_order';

  @override
  List<String> build() => ref.read(sharedPrefsProvider).getStringList(_k) ?? const [];

  /// [keys] — плитки, которые сейчас в меню, в новом порядке. Остальные
  /// (папки другого ящика, выключенные пункты) сохраняют свои места.
  Future<void> set(List<String> keys) async {
    final next = keys.iterator;
    final order = [
      for (final k in state)
        if (!keys.contains(k)) k else if (next.moveNext()) next.current,
    ];
    while (next.moveNext()) {
      order.add(next.current);
    }
    state = List.unmodifiable(order);
    await ref.read(sharedPrefsProvider).setStringList(_k, order);
  }

  Future<void> reset() async {
    state = const [];
    await ref.read(sharedPrefsProvider).remove(_k);
  }
}

final favoriteOrderProvider =
    NotifierProvider<FavoriteOrderNotifier, List<String>>(FavoriteOrderNotifier.new);

/// Обычное место плитки: группы, «Все ящики», «Вся почта», умные папки,
/// прочее почтовое, избранные папки, разделы приложения.
int _favoriteRank(String key) {
  if (key.startsWith('group:')) return 0;
  if (key == DrawerQuickItem.allAccounts.name) return 1;
  if (key == DrawerQuickItem.allMail.name) return 2;
  if (key.startsWith('smart:')) return 3;
  if (key.startsWith('folder:')) return 5;
  final section = favoriteSections.indexOf(key);
  return section < 0 ? 4 : 10 + section;
}

/// [items] в порядке [order] (по ключу [key]). Не упомянутая (новая) плитка —
/// сразу за той, что стоит перед ней в обычном порядке: умная папка — рядом с
/// почтой, раздел — рядом с разделами, а не в конце.
List<T> orderFavorites<T>(List<T> items, String Function(T) key, List<String> order) {
  final usual = [for (final (i, t) in items.indexed) (i, t)]
    ..sort((a, b) {
      final d = _favoriteRank(key(a.$2)).compareTo(_favoriteRank(key(b.$2)));
      return d != 0 ? d : a.$1.compareTo(b.$1);
    });
  if (order.isEmpty) return [for (final e in usual) e.$2];
  final pos = {for (final (i, k) in order.indexed) k: i};
  final result = [
    for (final e in usual)
      if (pos.containsKey(key(e.$2))) e.$2,
  ]..sort((a, b) => pos[key(a)]!.compareTo(pos[key(b)]!));
  for (final (i, e) in usual.indexed) {
    if (pos.containsKey(key(e.$2))) continue;
    final before = i == 0 ? -1 : result.indexWhere((t) => key(t) == key(usual[i - 1].$2));
    result.insert(before + 1, e.$2);
  }
  return result;
}

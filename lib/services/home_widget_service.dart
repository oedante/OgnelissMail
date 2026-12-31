// lib/services/home_widget_service.dart
// Виджеты рабочего стола («Мой день», «Почта», «Календарь», «Заметки»):
// данные готовит приложение, рисует система — Android (HomeWidgets.kt,
// RemoteViews), iPhone (ios/OgnelissWidgets, WidgetKit; данные — через
// App Group, см. WidgetBridgePlugin.swift).
//
// Приложение после синхронизации (и при открытии/сворачивании) пишет в
// SharedPreferences ключ widget_myday — JSON с уже переведёнными строками:
// дата, ближайшие встречи и задачи на сегодня (со временем окончания),
// число непрочитанных и писем «в работе». Виджет сам скрывает прошедшее по
// времени окончания, поэтому между обновлениями он не устаревает.
// Обновить виджет сразу — канал ogneliss/widget («refresh»); в фоновом
// процессе WorkManager канала нет — тогда виджет перечитает данные при
// плановом обновлении системы (раз в 30 минут).

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform, visibleForTesting;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/logging/app_logger.dart';
import '../core/utils/birthday_title.dart';
import '../data/database/app_database.dart';
import '../data/models/account_model.dart' show AccountModel;
import '../data/models/email_model.dart' show EmailMeeting;
import '../data/models/folder_model.dart' show FolderType;
import '../data/providers/database_provider.dart';
import '../features/settings/providers/widget_prefs.dart'
    show WidgetMailFilterNotifier, WidgetThemeNotifier, WidgetTitlesWithPinNotifier, widgetThemeProvider, widgetTitlesWithPinProvider;
import '../features/mail/providers/mail_providers.dart' show accountsProvider;
import '../features/settings/providers/settings_provider.dart';
import 'security/pin_lock_service.dart' show pinLockProvider;
import '../l10n/app_localizations.dart';
import 'mail/control_service.dart' show ControlState;
import 'security/managed_config.dart' show ManagedPolicy;
import 'weather/weather_service.dart'
    show WeatherApi, WeatherCache, WeatherKind, WeatherSettings, WeatherSettingsNotifier, refreshWidgetWeather, weatherHttpProvider, widgetMaxAge;
import 'accounts/account_labels.dart' show AccountLabels;
import 'calendar/meeting_link_service.dart';
import 'calendar/pending_invites.dart' show loadPendingInvites;
import 'sync/mail_freshness.dart';
import 'sync/sync_schedule.dart';
import '../core/utils/clock_format.dart';

class HomeWidgetService {
  HomeWidgetService._();

  static const prefKey = 'widget_myday';
  static const mailKey = 'widget_mail';
  static const calendarKey = 'widget_calendar';
  static const notesKey = 'widget_notes';
  static const tasksKey = 'widget_tasks';

  /// Варианты «Почты» для виджетов со своим фильтром (08.11.2026, план
  /// п. 8.1): Android — фильтр выбирается при добавлении виджета, iPhone
  /// (iOS 17+) — виджет «Почта: выбор». Ключ данных — по фильтру.
  static const mailFiltersKey = 'widget_mail_filters';
  static String mailKeyFor(String filter) => 'widget_mail_f_${filter.replaceAll(':', '_')}';
  static const _channel = MethodChannel('ogneliss/widget');
  static String? _lastJson;
  static DateTime? _lastAt;

  static bool get _supported =>
      !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);
  static bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  /// Обновить данные виджета из Riverpod (синхронизация).
  static Future<void> updateFrom(Ref ref, {bool force = false}) async {
    if (!_supported) return;
    await _refreshWeather(() => ref.read(weatherHttpProvider));
    try {
      await _updateFromState(ref.read(settingsProvider), ref.read(databaseProvider), ref.read(accountsProvider),
          hideTitles(pinSet: ref.read(pinLockProvider).isPinSet, showWithPin: ref.read(widgetTitlesWithPinProvider)),
          force);
    } catch (e) {
      AppLogger.debug('Виджет: $e');
    }
  }

  /// То же из ProviderContainer (запуск, сворачивание приложения).
  static Future<void> updateFromContainer(ProviderContainer c, {bool force = false}) async {
    if (!_supported) return;
    await _refreshWeather(() => c.read(weatherHttpProvider));
    try {
      await _updateFromState(c.read(settingsProvider), c.read(databaseProvider), c.read(accountsProvider),
          hideTitles(pinSet: c.read(pinLockProvider).isPinSet, showWithPin: c.read(widgetTitlesWithPinProvider)),
          force);
    } catch (e) {
      AppLogger.debug('Виджет: $e');
    }
  }

  /// Ящик удалён: виджеты — без него сейчас, а не после следующей
  /// синхронизации, и его собственный вариант «Почты» — пустой.
  static Future<void> forgetAccount(Ref ref, String accountId) async {
    if (!_supported) return;
    final key = mailKeyFor('acc:$accountId');
    try {
      await (await SharedPreferences.getInstance()).remove(key);
      if (_ios) await _channel.invokeMethod<void>('save', {'key': key, 'json': ''});
      await _updateFromState(ref.read(settingsProvider), ref.read(databaseProvider), ref.read(accountsProvider),
          hideTitles(pinSet: ref.read(pinLockProvider).isPinSet, showWithPin: ref.read(widgetTitlesWithPinProvider)),
          true);
    } catch (e) {
      AppLogger.debug('Виджет: $e');
    }
  }

  static Future<void>? _weatherRun;

  /// Прогноз для виджетов старше часа — обновить перед сборкой (не дольше
  /// 15 с; сбой — виджет с сохранённым прогнозом).
  static Future<void> _refreshWeather(http.Client Function() client) async {
    final run = _weatherRun ??= () async {
      try {
        final prefs = await SharedPreferences.getInstance();
        await refreshWidgetWeather(prefs, client()).timeout(const Duration(seconds: 15));
      } catch (e) {
        AppLogger.debug('Виджет: погода не обновлена — $e');
      }
    }();
    try {
      await run;
    } finally {
      if (identical(_weatherRun, run)) _weatherRun = null;
    }
  }

  /// Скрывать ли названия в виджетах: PIN-код задан и не включено
  /// «Названия в виджетах» (19.12.2026); PIN-код требует организация —
  /// скрывать всегда.
  @visibleForTesting
  static bool hideTitles({required bool pinSet, required bool showWithPin}) =>
      pinSet && (!showWithPin || ManagedPolicy.current.requireAppLock);

  static Future<void> _updateFromState(
      AppSettings settings, AppDatabase db, List<AccountModel> all, bool hide, bool force) {
    // Выключенные ящики в виджетах не показываем — как и в приложении.
    final accounts = [for (final a in all) if (a.isActive) a];
    return update(
      db,
      [for (final a in accounts) a.id],
      AppLocalizations(settings.locale),
      showControl: settings.mailControl,
      // С PIN-кодом на рабочем столе — только время, вид и счётчики: темы
      // писем и названия встреч видны без разблокировки. Названия — по
      // настройке «Названия в виджетах» ([hideTitles]).
      private: hide,
      colors: {for (final a in accounts) a.id: a.colorValue},
      // Название ящика, заданное пользователем («Работа», «Семья»), — как в
      // приложении (21.11.2026: виджет показывал имя отправителя).
      labels: {
        for (final a in accounts)
          a.id: a.displayName.trim().isNotEmpty && a.displayName.trim().toLowerCase() != a.email.toLowerCase()
              ? a.displayName.trim()
              : a.email.split('@').first,
      },
      force: force,
      activeAccountId: settings.activeAccountId,
      // «Обновлено в …» в виджете «Почта» (1.6.48): после скольких минут
      // без обновления ящик «давний». Ящики «вручную» не в счёт.
      staleMin: {
        for (final a in accounts)
          if (MailFreshness.expectedMinutes(a, DateTime.now()) case final m?) a.id: widgetStaleMinutes(a, m),
      },
    );
  }

  /// Виджет перерисовывается редко (данные — после синхронизации, иначе —
  /// раз в 30 минут), поэтому порог мягче, чем в шапке ленты: не меньше
  /// часа (ночью Android откладывает фоновые задачи), у push — его резервная
  /// проверка раз в 30 минут.
  static int widgetStaleMinutes(AccountModel a, int everyMin) {
    final every = SyncSchedule.pushNow(a) ? 30 : everyMin;
    return math.max(every * 2 + 5, 60);
  }

  static Future<void> update(AppDatabase db, List<String> ids, AppLocalizations l10n,
      {bool showControl = true,
      bool private = false,
      Map<String, String> labels = const {},
      Map<String, int> colors = const {},
      bool force = false,
      String? activeAccountId,
      Map<String, int> staleMin = const {}}) async {
    if (!_supported) return;
    // Не чаще раза в 20 секунд: синхронизации идут пачками по ящикам.
    final now = DateTime.now();
    if (!force && _lastAt != null && now.difference(_lastAt!) < const Duration(seconds: 20)) return;
    _lastAt = now;
    try {
      final prefs = await SharedPreferences.getInstance();
      // «Мой день» — доска (решение владельца 09.11.2026: список убран);
      // виджет показывает колонки.
      const board = true;
      final json = jsonEncode(await _build(db, ids, l10n, showControl, now, private,
          board: board, colors: colors, weather: weatherLine(prefs, now), weatherCards: weatherCards(prefs, now)));
      // Что показывает виджет «Почта» (08.11.2026, план п. 8.1): все
      // входящие, VIP, с флажком, «На контроле» или один ящик.
      final mailFilter = prefs.getString(mailFilterKey) ?? 'all';
      List<String> vip = const [];
      try {
        final fm = jsonDecode(prefs.getString('focus_mode') ?? '{}');
        vip = [for (final v in (fm is Map ? (fm['vipEmails'] as List?) ?? const [] : const [])) '$v'.toLowerCase()];
      } catch (_) {}
      // Заданные названия ящиков — из настроек (их читает и фоновая проверка).
      final named = {for (final e in labels.entries) e.key: AccountLabels.of(prefs, e.key) ?? e.value};
      final mail = jsonEncode(
          await _buildMailFiltered(db, ids, l10n, now, private, named, colors, staleMin, mailFilter, vip));
      // Календарь — те ящики, что включены в «хабе» календаря в приложении.
      final hidden = {...?prefs.getStringList('cal_hidden_accounts')};
      final calIds = [for (final id in ids) if (!hidden.contains(id)) id];
      final cal = jsonEncode(await _buildCalendar(db, calIds, l10n, now, private, colors, named, ids, activeAccountId,
          prefs.getBool('mod_week_numbers') ?? false));
      final notes = jsonEncode(await _buildNotes(db, l10n, private));
      final tasks = jsonEncode(await _buildTasks(db, ids, l10n, now, private));
      // Все варианты «Почты» для виджетов со своим фильтром (запросы
      // короткие: по 10 писем на вариант).
      final filters = <(String, String)>[
        ('all', l10n.tr('widgetMailAll')),
        ('vip', l10n.tr('widgetMailVip')),
        ('flagged', l10n.tr('widgetMailFlagged')),
        if (showControl) ('control', l10n.tr('widgetMailControl')),
        for (final id in ids) ('acc:$id', named[id] ?? id),
      ];
      final variants = <String, String>{
        mailFiltersKey: jsonEncode({
          'title': l10n.tr('widgetMailTitle'),
          'items': [for (final f in filters) {'f': f.$1, 't': f.$2}],
        }),
      };
      for (final f in filters) {
        variants[mailKeyFor(f.$1)] = f.$1 == mailFilter
            ? mail
            : jsonEncode(
                await _buildMailFiltered(db, ids, l10n, now, private, named, colors, staleMin, f.$1, vip));
      }
      final all = json + mail + cal + notes + tasks + variants.values.join();
      if (all == _lastJson && !force) return;
      _lastJson = all;
      await prefs.setString(notesKey, notes);
      await prefs.setString(prefKey, json);
      await prefs.setString(mailKey, mail);
      await prefs.setString(calendarKey, cal);
      await prefs.setString(tasksKey, tasks);
      for (final e in variants.entries) {
        await prefs.setString(e.key, e.value);
      }
      // iPhone: расширение виджетов читает общий контейнер App Group, а не
      // настройки приложения — те же JSON передаются туда.
      if (_ios) {
        try {
          for (final e in {
            prefKey: json,
            mailKey: mail,
            calendarKey: cal,
            notesKey: notes,
            tasksKey: tasks,
            ...variants,
          }.entries) {
            await _channel.invokeMethod<void>('save', {'key': e.key, 'json': e.value});
          }
        } on MissingPluginException {
          // Канал не зарегистрирован (старый движок) — виджеты без данных.
        }
      }
      try {
        await _channel.invokeMethod<void>('refresh');
      } on MissingPluginException {
        // Фоновый процесс: виджет обновится по расписанию системы.
      }
    } catch (e) {
      AppLogger.debug('Виджет «Мой день»: $e');
    }
  }

  static Future<Map<String, Object?>> _build(
      AppDatabase db, List<String> ids, AppLocalizations l10n, bool showControl, DateTime now, bool private,
      {bool board = false, Map<String, int> colors = const {}, String? weather, List<Map<String, Object>> weatherCards = const []}) async {
    final lang = l10n.locale.languageCode;
    String date;
    try {
      date = DateFormat('EEE, d MMM', lang).format(now);
    } catch (_) {
      date = '${now.day}.${now.month.toString().padLeft(2, '0')}';
    }
    final hm = ClockFormat.time(l10n.localeCode);
    final start = DateTime(now.year, now.month, now.day);
    final end = start.add(const Duration(days: 1));
    final items = <Map<String, Object?>>[];
    final inWork = <Map<String, Object?>>[];
    final done = <Map<String, Object?>>[];
    var unread = 0;
    var work = 0;

    if (ids.isNotEmpty) {
      final events = await (db.select(db.calendarEvents)
            ..where((e) => e.accountId.isIn(ids))
            ..where((e) => e.isCancelled.equals(false))
            ..where((e) => e.startTime.isSmallerThanValue(end))
            ..where((e) => e.endTime.isBiggerThanValue(now))
            ..orderBy([(e) => OrderingTerm(expression: e.startTime)])
            ..limit(20))
          .get();
      for (final e in events) {
        items.add({
          't': e.isAllDay ? l10n.tr('myDayAllDay') : hm.format(e.startTime),
          // Весь день — значок в колонке времени виджета (1.10.2).
          if (e.isAllDay) 'a': 1,
          's': private ? hiddenEvent(l10n, e.title) : (e.title.trim().isEmpty ? '—' : e.title.trim()),
          'at': e.isAllDay ? start.millisecondsSinceEpoch : e.startTime.millisecondsSinceEpoch,
          'end': (e.isAllDay ? end : e.endTime).millisecondsSinceEpoch,
          'k': 'e',
        });
      }
      // Задачи на сегодня со временем (срок или напоминание), невыполненные.
      final tasks = await (db.select(db.tasks)
            ..where((t) => t.accountId.isIn(ids))
            ..where((t) => t.status.isNotIn(const [2, 3]))
            ..where((t) =>
                (t.reminderAt.isNotNull() & t.reminderAt.isBiggerOrEqualValue(start) & t.reminderAt.isSmallerThanValue(end)) |
                (t.dueDate.isNotNull() & t.dueDate.isBiggerOrEqualValue(start) & t.dueDate.isSmallerThanValue(end)))
            ..limit(20))
          .get();
      for (final t in tasks) {
        final at = t.reminderAt ?? t.dueDate!;
        final hasTime = at.hour != 0 || at.minute != 0;
        items.add({
          't': hasTime ? hm.format(at) : '✓',
          's': private ? l10n.tr('myDayTask') : t.title.trim(),
          'at': at.millisecondsSinceEpoch,
          // Задача без времени — до конца дня; со временем — час после.
          'end': (hasTime ? at.add(const Duration(hours: 1)) : end).millisecondsSinceEpoch,
          'k': 't',
          // Галочка «Выполнено» в виджете (08.11.2026): по ним Dart найдёт задачу.
          'id': t.id,
          'acc': t.accountId,
          // «В работе» — на доске в своей колонке, не в «Предстоит».
          if (t.status == 1) 'ip': true,
        });
      }
      // Поручения со сроком и письма с напоминанием на сегодня — как в
      // календаре (18.11.2026); задачи — выше, со своей галочкой.
      for (final d in await layerItems(db, ids, start, end, l10n, private, tasks: false, colors: colors)) {
        final st = DateTime.fromMillisecondsSinceEpoch(d['st']! as int);
        final allDay = d['a'] == 1;
        items.add({
          't': allDay ? l10n.tr('myDayAllDay') : hm.format(st),
          if (allDay) 'a': 1,
          's': d['s'],
          'at': (allDay ? start : st).millisecondsSinceEpoch,
          'end': d['en'],
          'k': 'e',
        });
      }
      items.sort((a, b) => (a['at'] as int).compareTo(b['at'] as int));

      if (board) {
        // Колонки доски — как на экране «Мой день»: в работе — задачи «в
        // работе»; готово — выполненные сегодня и прошедшие сегодня встречи.
        String title(String s, String fallback) => private ? fallback : (s.trim().isEmpty ? '—' : s.trim());
        for (final t in await (db.select(db.tasks)
              ..where((t) => t.accountId.isIn(ids))
              ..where((t) => t.status.equals(1))
              ..limit(20))
            .get()) {
          inWork.add({'s': title(t.title, l10n.tr('myDayTask')), 'sub': l10n.tr('myDayTask'), 'k': 't'});
        }
        // Письма «На контроле» — тоже «В работе», как на экране «Мой день»
        // (21.11.2026: в виджете колонка была пустой, а в шапке — «2 в работе»).
        if (showControl) {
          for (final m in (await db.controlledEmails(accountIds: ids, activeOnly: true)).take(20)) {
            final due = m.followUpAt?.toLocal();
            final label = l10n.tr(m.controlState == ControlState.mustReply ? 'controlMustReply' : 'controlAwaiting');
            String when(DateTime d) {
              final diff = DateTime(d.year, d.month, d.day).difference(start).inDays;
              if (diff == 0) return l10n.tr('today').toLowerCase();
              if (diff == 1) return l10n.tr('tomorrow').toLowerCase();
              return DateFormat('d MMM', lang).format(d);
            }

            inWork.add({
              's': title(m.subject, l10n.tr('noSubject')),
              'sub': due == null ? label : '$label · ${l10n.tr('controlUntil').replaceAll('{when}', when(due))}',
              'k': 'm',
            });
          }
        }
        for (final t in await (db.select(db.tasks)
              ..where((t) => t.accountId.isIn(ids))
              ..where((t) => t.status.equals(2))
              ..where((t) => t.completedAt.isBiggerOrEqualValue(start))
              ..orderBy([(t) => OrderingTerm(expression: t.completedAt, mode: OrderingMode.desc)])
              ..limit(20))
            .get()) {
          done.add({'s': title(t.title, l10n.tr('myDayTask')), 't': '✓', 'k': 't'});
        }
        for (final e in await (db.select(db.calendarEvents)
              ..where((e) => e.accountId.isIn(ids))
              ..where((e) => e.isCancelled.equals(false))
              ..where((e) => e.isAllDay.equals(false))
              ..where((e) => e.startTime.isBiggerOrEqualValue(start))
              ..where((e) => e.endTime.isSmallerOrEqualValue(now))
              ..orderBy([(e) => OrderingTerm(expression: e.startTime, mode: OrderingMode.desc)])
              ..limit(20))
            .get()) {
          done.add({
            's': title(e.title, hiddenEvent(l10n, e.title)),
            't': hm.format(e.startTime),
            'sub': '${hm.format(e.startTime)}–${hm.format(e.endTime)}',
            'k': 'e',
          });
        }
      }

      final inboxIds = await (db.selectOnly(db.folders)
            ..addColumns([db.folders.id])
            ..where(db.folders.accountId.isIn(ids) & db.folders.type.equals(FolderType.inbox.index)))
          .map((r) => r.read(db.folders.id)!)
          .get();
      if (inboxIds.isNotEmpty) {
        unread = await (db.selectOnly(db.emails)
              ..addColumns([db.emails.id.count()])
              ..where(db.emails.accountId.isIn(ids) &
                  db.emails.folderId.isIn(inboxIds) &
                  db.emails.isRead.equals(false)))
            .map((r) => r.read(db.emails.id.count()) ?? 0)
            .getSingle();
      }
      if (showControl) {
        work = (await db.controlledEmails(accountIds: ids))
            .where((m) => ControlState.isActive(m.controlState))
            .length;
      }
    }

    return {
      'lang': lang,
      'title': l10n.tr('myDay'),
      'date': date,
      'empty': l10n.tr('myDayNoMore'),
      'compose': l10n.tr('shortcutCompose'),
      // Подпись галочки у задачи (для TalkBack/VoiceOver).
      'done': l10n.tr('taskMarkDone'),
      'unread': unread > 0 ? l10n.tr('myDayUnreadCount').replaceAll('{n}', '$unread') : '',
      'work': work > 0 ? l10n.tr('myDayInWorkCount').replaceAll('{n}', '$work') : '',
      'items': items.take(12).toList(),
      'more': l10n.tr('widgetMore'),
      if (board) ...{
        'board': true,
        'cols': [
          {
            'title': l10n.tr('boardUpcoming'),
            'items': [
              for (final i in items.take(20))
                if (i['ip'] != true)
                  {
                    't': i['t'],
                    's': i['s'],
                    'end': i['end'],
                    'k': i['k'],
                    if (i['a'] == 1) 'a': 1,
                    // Галочка «Выполнено» у задачи в виджете «Мой день».
                    if (i['id'] != null) 'id': i['id'],
                    if (i['acc'] != null) 'acc': i['acc'],
                  },
            ],
          },
          {'title': l10n.tr('boardInWork'), 'items': inWork},
          {'title': l10n.tr('boardDone'), 'items': done},
        ],
      },
      // Погода (21.11.2026) — из прогноза «Моего дня», без сети.
      'weather': ?weather,
      if (weatherCards.isNotEmpty) 'wx': weatherCards,
      'updated': now.millisecondsSinceEpoch,
    };
  }

  /// Погода для виджета: «☁ −9° Екатеринбург» из сохранённого прогноза
  /// «Моего дня»; второй город — через «·» (2.7.2, просьба пользователей
  /// 23.11.2026: «название города к значку погоды», «погода в двух
  /// городах»). Погода выключена, запрещена организацией или прогноз старше
  /// 6 часов — null (виджет без неё).
  ///
  /// 2.7.2 (просьба владельца 24.11.2026): городов в «Моём дне» до пяти,
  /// в виджетах — отмеченные «в виджетах» (не больше двух).
  static String? weatherLine(SharedPreferences prefs, DateTime now) {
    try {
      if (prefs.getBool('weather_on') != true) return null;
      if (ManagedPolicy.current.blockWeather) return null;
      final r = WeatherSettingsNotifier.readPlaces(prefs);
      final s = WeatherSettings(enabled: true, places: r.places, widgetKeys: r.widgets);
      final parts = [
        for (final p in s.widgetPlaces) ?_weatherOne(prefs, now, WeatherSettingsNotifier.cacheKeyFor(s, p), p.name),
      ];
      // Города в настройках нет (не записался), а прогноз своего города
      // сохранён — без названия, как до 2.7.2.
      if (parts.isEmpty && s.places.isEmpty) return _weatherOne(prefs, now, WeatherCache.key, '');
      return parts.isEmpty ? null : parts.join('  ·  ');
    } catch (_) {
      return null;
    }
  }

  static String? _weatherOne(SharedPreferences prefs, DateTime now, String cacheKey, String city) {
    final w = _weatherNow(prefs, now, cacheKey);
    if (w == null) return null;
    final icon = _weatherSign(w.kind, w.night);
    return '${icon.isEmpty ? '' : '$icon '}${_degrees(w.temp)}${city.isEmpty ? '' : ' $city'}';
  }

  /// Города с погодой карточками над календарём (27.12.2026, просьба
  /// владельца): название, градусы, рисунок фоном и часовой пояс — время города
  /// виджет показывает сам. Пусто — погоды нет, как у [weatherLine].
  static List<Map<String, Object>> weatherCards(SharedPreferences prefs, DateTime now) {
    try {
      if (prefs.getBool('weather_on') != true || ManagedPolicy.current.blockWeather) return const [];
      final r = WeatherSettingsNotifier.readPlaces(prefs);
      final s = WeatherSettings(enabled: true, places: r.places, widgetKeys: r.widgets);
      return [
        for (final p in s.widgetPlaces)
          if (_weatherNow(prefs, now, WeatherSettingsNotifier.cacheKeyFor(s, p)) case final w?)
            {
              'n': p.name,
              't': _degrees(w.temp),
              'e': _weatherSign(w.kind, w.night),
              'sky': weatherSky(w.kind, night: w.night, temp: w.temp),
              'z': ?p.tz,
            },
      ];
    } catch (_) {
      return const [];
    }
  }

  static ({WeatherKind? kind, bool night, double temp})? _weatherNow(
      SharedPreferences prefs, DateTime now, String cacheKey) {
    final cached = WeatherCache.read(prefs, key: cacheKey);
    if (cached == null) return null;
    final fetched = cached.fetched;
    if (fetched != null && now.difference(fetched) > widgetMaxAge) return null;
    final f = WeatherApi.parseMet(cached.body, now: now);
    return f == null ? null : (kind: f.now.kind, night: f.now.night, temp: f.now.temp);
  }

  static String _degrees(double temp) {
    final t = temp.round();
    return '${t < 0 ? '−${-t}' : '$t'}°';
  }

  /// Знак погоды в тексте; виджет показывает вместо него свой значок
  /// (HomeWidgets.kt, OgnelissWidgets.swift).
  static String _weatherSign(WeatherKind? kind, bool night) => switch (kind) {
        WeatherKind.clear => night ? '🌙' : '☀',
        WeatherKind.fair => night ? '🌙' : '🌤',
        WeatherKind.partlyCloudy => '⛅',
        WeatherKind.cloudy => '☁',
        WeatherKind.fog => '🌫',
        WeatherKind.lightRain => '🌦',
        WeatherKind.rain || WeatherKind.heavyRain => '🌧',
        WeatherKind.sleet => '🌨',
        WeatherKind.snow => '❄',
        WeatherKind.thunder => '⛈',
        null => '',
      };

  /// Рисунок фоном карточки — widget_sky_<имя> (tool/dev/weather_art/widget.py),
  /// по тем же правилам, что карточка «Сейчас» (weatherLayers).
  @visibleForTesting
  static String weatherSky(WeatherKind? kind, {required bool night, required double temp}) {
    final disc = night ? '_night' : (temp <= -5 ? '_cold' : '');
    return switch (kind) {
      WeatherKind.clear => 'clear$disc',
      WeatherKind.fair => 'fair$disc',
      WeatherKind.partlyCloudy => 'partly$disc',
      WeatherKind.cloudy => night ? 'cloudy_night' : 'cloudy',
      WeatherKind.fog => 'fog',
      WeatherKind.lightRain => 'drizzle',
      WeatherKind.rain => 'rain',
      WeatherKind.heavyRain => 'heavy_rain',
      WeatherKind.sleet => 'sleet',
      WeatherKind.snow => 'snow',
      WeatherKind.thunder => 'thunder',
      null => '',
    };
  }

  /// Виджет «Почта»: непрочитанные во «Входящих» по ящикам и четыре
  /// последних непрочитанных письма (нажатие — письмо).
  /// Ключ настройки «что показывать» виджета «Почта».
  static const mailFilterKey = 'widget_mail_filter';

  static Future<Map<String, Object?>> _buildMailFiltered(AppDatabase db, List<String> allIds, AppLocalizations l10n,
      DateTime now, bool private, Map<String, String> labels, Map<String, int> colors, Map<String, int> staleMin,
      String filter, List<String> vip) async {
    // Один ящик — только он (если ещё есть); VIP без адресов — как «все».
    final one = filter.startsWith('acc:') ? filter.substring(4) : null;
    final ids = one != null && allIds.contains(one) ? [one] : allIds;
    final kind = one != null ? 'all' : (filter == 'vip' && vip.isEmpty ? 'all' : filter);
    final rows = <Map<String, Object?>>[];
    final perAccount = <String, int>{};
    var total = 0;
    if (ids.isNotEmpty && kind != 'all') {
      final picked = await _filteredMail(db, ids, kind, vip);
      total = picked.length;
      for (final m in picked) {
        perAccount[m.accountId] = (perAccount[m.accountId] ?? 0) + 1;
      }
      final top = picked.take(10).toList();
      _addMailRows(rows, top, ids, l10n.localeCode, now, private, labels, colors, await _previews(db, top, private));
    }
    if (ids.isNotEmpty && kind == 'all') {
      final inboxes = await (db.select(db.folders)
            ..where((f) => f.accountId.isIn(ids) & f.type.equals(FolderType.inbox.index)))
          .get();
      final inboxIds = [for (final f in inboxes) f.id];
      if (inboxIds.isNotEmpty) {
        final cnt = db.emails.id.count();
        final counts = await (db.selectOnly(db.emails)
              ..addColumns([db.emails.accountId, cnt])
              ..where(db.emails.accountId.isIn(ids) &
                  db.emails.folderId.isIn(inboxIds) &
                  db.emails.isRead.equals(false))
              ..groupBy([db.emails.accountId]))
            .get();
        for (final r in counts) {
          final n = r.read(cnt) ?? 0;
          perAccount[r.read(db.emails.accountId)!] = n;
          total += n;
        }
        // Без текстов писем (15.11.2026: строки с телами после каждой
        // синхронизации копировались в основной поток); строка текста —
        // из готового превью. Android показывает столько, сколько
        // помещается по высоте виджета (до 10), iPhone — первые строки.
        final latest = await db
            .emailsLight((e) => e.accountId.isIn(ids) & e.folderId.isIn(inboxIds) & e.isRead.equals(false),
                orderBy: (e) => [OrderingTerm(expression: e.receivedAt, mode: OrderingMode.desc)], limit: 10)
            .get();
        _addMailRows(rows, latest, ids, l10n.localeCode, now, private, labels, colors, await _previews(db, latest, private));
      }
    }
    // Когда почта обновлялась (1.6.48): по самому давнему ящику с
    // автоматической проверкой; «давно» виджет считает сам при показе
    // (staleAt — когда первый из ящиков станет давним).
    int? upd;
    int? staleAt;
    if (ids.isNotEmpty) {
      final accRows = await (db.select(db.accounts)..where((a) => a.id.isIn(ids))).get();
      final auto = [for (final r in accRows) if (staleMin.containsKey(r.id)) r];
      final prefs = await SharedPreferences.getInstance();
      for (final r in auto.isNotEmpty ? auto : accRows) {
        final inbox = prefs.getInt('$inboxCheckedPrefix${r.id}');
        final at = MailFreshness.latest(
            r.lastSyncAt, inbox == null ? null : DateTime.fromMillisecondsSinceEpoch(inbox));
        if (at == null) continue;
        final ms = at.millisecondsSinceEpoch;
        if (upd == null || ms < upd) upd = ms;
        final lim = staleMin[r.id];
        if (lim != null) {
          final s = ms + lim * 60000;
          if (staleAt == null || s < staleAt) staleAt = s;
        }
      }
    }
    final suffix = switch (kind) {
      'vip' => 'VIP',
      'flagged' => l10n.tr('widgetMailFlagged'),
      'control' => l10n.tr('widgetMailControl'),
      _ => one != null && ids.length == 1 ? (labels[one] ?? '') : '',
    };
    return {
      'title': suffix.isEmpty ? l10n.tr('mail') : '${l10n.tr('mail')} · $suffix',
      'lang': l10n.locale.languageCode,
      'upd': ?upd,
      'staleAt': ?staleAt,
      'updAt': l10n.tr('mailUpdatedAt'),
      'updOn': l10n.tr('mailUpdatedOn'),
      'updStale': l10n.tr('mailNotUpdatedSince'),
      'count': total > 0 ? '$total' : '',
      'empty': l10n.tr('widgetNoUnread'),
      'compose': l10n.tr('shortcutCompose'),
      // Счётчики ящиков — в порядке из настроек.
      // Один ящик — строка не нужна: число уже в шапке (21.11.2026).
      'accounts': ids.length < 2
          ? ''
          : [
              for (final id in ids)
                if ((perAccount[id] ?? 0) > 0) '${labels[id] ?? ''} ${perAccount[id]}',
            ].join(' · '),
      'items': rows,
      // Подписи кнопок строки (для озвучивания) — на языке приложения.
      'actRead': l10n.tr('markRead'),
      'actArchive': l10n.tr('archiveLbl'),
    };
  }

  /// Строка текста для писем без готового превью — началом текста письма,
  /// вычисленным в базе (тексты целиком в основной поток не читаются).
  static Future<Map<String, String>> _previews(AppDatabase db, List<Email> mails, bool private) async {
    final out = <String, String>{};
    if (private) return out;
    final need = <String, List<String>>{};
    for (final m in mails) {
      if ((m.bodyPreview ?? '').trim().isEmpty) (need[m.accountId] ??= []).add(m.id);
    }
    for (final e in need.entries) {
      try {
        // Только начало текста (с переносами строк — цитаты отсекаются по
        // строкам), а не письмо целиком.
        final got = await db.customSelect(
          'SELECT id, substr(body_plain, 1, 600) AS p FROM emails '
          'WHERE account_id = ? AND id IN (${List.filled(e.value.length, '?').join(', ')}) AND body_plain IS NOT NULL',
          variables: [Variable.withString(e.key), for (final id in e.value) Variable.withString(id)],
          readsFrom: {db.emails},
        ).get();
        for (final r in got) {
          out['${e.key}|${r.read<String>('id')}'] = r.read<String?>('p') ?? '';
        }
      } catch (_) {}
    }
    return out;
  }

  static void _addMailRows(List<Map<String, Object?>> rows, Iterable<Email> mails, List<String> ids, String locale,
      DateTime now, bool private, Map<String, String> labels, Map<String, int> colors,
      [Map<String, String> previews = const {}]) {
final today = DateTime(now.year, now.month, now.day);
for (final m in mails) {
      final at = m.receivedAt;
      final name = (m.fromName ?? '').trim().isNotEmpty ? m.fromName!.trim() : m.fromEmail;
      rows.add({
        'f': private ? (labels[m.accountId] ?? '') : name,
        's': private ? '' : (m.subject.trim().isEmpty ? '—' : m.subject.trim()),
        't': at.isBefore(today) ? DateFormat('dd.MM').format(at) : ClockFormat.time(locale).format(at),
        // Цвет ящика — метка слева от письма (несколько ящиков).
        if (ids.length > 1 && colors[m.accountId] != null) 'c': colors[m.accountId],
        'open': Uri(path: 'email', queryParameters: {'id': m.id, 'acc': m.accountId}).toString(),
        // Для «Прочитано» и «В архив» в самом виджете (08.11.2026).
        'id': m.id,
        'acc': m.accountId,
        // Строка текста письма и значки (вложение, флажок) — как в
        // виджетах Outlook и Gmail; в режиме приватности — нет.
        if (!private)
          'p': _previewLine((m.bodyPreview ?? '').trim().isNotEmpty ? m.bodyPreview : previews['${m.accountId}|${m.id}']),
        if (!private && m.hasAttachments) 'att': 1,
        if (m.isFlagged) 'fl': 1,
      });
    }
  }

  /// Письма для виджета по фильтру: «vip» — непрочитанные от VIP во
  /// «Входящих», «flagged» — с флажком (любые), «control» — «На контроле»
  /// (ещё не исполненные). Новые сверху.
  static Future<List<Email>> _filteredMail(AppDatabase db, List<String> ids, String kind, List<String> vip) async {
    if (kind == 'control') {
      final all = await db.controlledEmails(accountIds: ids);
      return [for (final m in all) if (m.controlState != ControlState.done) m];
    }
    final inboxes = await (db.select(db.folders)
          ..where((f) => f.accountId.isIn(ids) & f.type.equals(FolderType.inbox.index)))
        .get();
    final inboxIds = [for (final f in inboxes) f.id];
    if (inboxIds.isEmpty) return const [];
    return db
        .emailsLight(
            (e) =>
                e.accountId.isIn(ids) &
                e.folderId.isIn(inboxIds) &
                (kind == 'flagged'
                    ? e.isFlagged.equals(true)
                    : e.isRead.equals(false) & e.fromEmail.lower().isIn(vip)),
            orderBy: (e) => [OrderingTerm(expression: e.receivedAt, mode: OrderingMode.desc)],
            limit: 100)
        .get();
  }

  /// Первая строка текста письма для виджета: без пустых строк, цитат и
  /// лишних пробелов, не длиннее 120 знаков.
  static String _previewLine(String? plain) {
    if (plain == null || plain.isEmpty) return '';
    final lines = plain
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('>'))
        .take(3)
        .join(' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    return lines.length > 120 ? '${lines.substring(0, 120)}…' : lines;
  }

  /// Встреча при PIN-коде: название скрыто, вид — виден («День рождения»
  /// или «Встреча»; замечание владельца 19.12.2026: день рождения в виджете
  /// назывался «Встреча»).
  @visibleForTesting
  static String hiddenEvent(AppLocalizations l10n, String title) =>
      l10n.tr(looksLikeBirthday(title) ? 'birthday' : 'widgetMeeting');

  /// Дела в календаре виджетов — те же слои, что на экране «Календарь»
  /// (замечание владельца 18.11.2026: «не все события, которые есть в
  /// календаре, отображаются в виджете» — задача «Проверка, срок сегодня»
  /// была на экране и не было в виджете): задачи со сроком, письма с
  /// напоминанием, поручения со сроком. Слои — по настройке календаря
  /// («Календари → Задачи / Письма / Поручения»). Цвета — как в приложении
  /// (зелёный, оранжевый, цвет поручений); значок перед названием.
  /// Ещё — приглашения без ответа, которых сервер пока не положил в
  /// календарь (как в календаре приложения, 1.6.34): «?» перед названием,
  /// цвет ящика [colors]; касание открывает письмо с «Принять / Отклонить».
  @visibleForTesting
  static Future<List<Map<String, Object?>>> layerItems(
      AppDatabase db, List<String> ids, DateTime from, DateTime to, AppLocalizations l10n, bool private,
      {bool tasks = true, Map<String, int> colors = const {}}) async {
    final out = <Map<String, Object?>>[];
    if (ids.isEmpty) return out;
    SharedPreferences? prefs;
    try {
      prefs = await SharedPreferences.getInstance();
    } catch (_) {}
    bool on(String key) => prefs?.getBool(key) ?? true;
    // При PIN-коде — без названия, но по виду: «✓ Задача», «⚑ Поручение»
    // (19.12.2026: задача в виджете была «✓ Встреча»).
    Map<String, Object?> item(String mark, String title, String hidden, DateTime st, bool allDay, int color, String open) {
      final en = allDay ? DateTime(st.year, st.month, st.day + 1) : st.add(const Duration(minutes: 30));
      return {
        'st': st.millisecondsSinceEpoch,
        'en': en.millisecondsSinceEpoch,
        if (allDay) 'a': 1,
        's': '$mark ${private ? l10n.tr(hidden) : (title.trim().isEmpty ? '—' : title.trim())}',
        'c': color,
        'o': open,
        'todo': 1,
      };
    }

    bool dateOnly(DateTime d) => d.hour == 0 && d.minute == 0;
    if (tasks && on('cal_layer_tasks')) {
      final rows = await (db.select(db.tasks)
            ..where((t) => t.accountId.isIn(ids))
            ..where((t) => t.dueDate.isNotNull())
            ..where((t) => t.dueDate.isBiggerOrEqualValue(from))
            ..where((t) => t.dueDate.isSmallerThanValue(to))
            ..where((t) => t.status.isNotIn(const [2, 3]))
            ..limit(200))
          .get();
      for (final t in rows) {
        // Срок на день и напоминание в тот же день — время напоминания, как в
        // «Моём дне» (замечание владельца 21.11.2026: в виджете задачи шли
        // «весь день» и не по порядку, в «Моём дне» — 11:40, 12:00, 17:00).
        var due = t.dueDate!.toLocal();
        final rem = t.reminderAt?.toLocal();
        if (dateOnly(due) && rem != null && rem.year == due.year && rem.month == due.month && rem.day == due.day) {
          due = rem;
        }
        out.add(item('✓', t.title, 'myDayTask', due, dateOnly(due), _taskColor,
            Uri(path: 'task', queryParameters: {'id': t.id, 'acc': t.accountId}).toString()));
      }
    }
    if (on('cal_layer_mail')) {
      final mails = await db
          .emailsLight(
              (e) =>
                  e.accountId.isIn(ids) &
                  e.followUpAt.isNotNull() &
                  e.followUpAt.isBiggerOrEqualValue(from) &
                  e.followUpAt.isSmallerThanValue(to),
              limit: 100)
          .get();
      for (final m in mails) {
        out.add(item('✉', m.subject, 'emailWord', m.followUpAt!.toLocal(), false, _mailColor,
            Uri(path: 'email', queryParameters: {'id': m.id, 'acc': m.accountId}).toString()));
      }
    }
    if (on('cal_layer_assignments')) {
      final rows = await (db.select(db.assignments)
            ..where((a) => a.accountId.isIn(ids))
            ..where((a) => a.dueAt.isNotNull())
            ..where((a) => a.dueAt.isBiggerOrEqualValue(from))
            ..where((a) => a.dueAt.isSmallerThanValue(to))
            ..where((a) => a.status.isIn(const [1, 2, 3]))
            ..where((a) => a.isTemplate.equals(false))
            ..where((a) => a.isArchived.equals(false))
            ..limit(200))
          .get();
      for (final a in rows) {
        final due = a.dueAt!.toLocal();
        out.add(item('⚑', a.title, 'assignTitle', due, dateOnly(due), _assignColor,
            Uri(path: 'assign', queryParameters: {'id': a.id}).toString()));
      }
    }
    for (final m in await loadPendingInvites(db, ids)) {
      final meet = EmailMeeting.parse(m.meetingJson);
      final st = meet?.start?.toLocal();
      if (meet == null || st == null) continue;
      final en = meet.end?.toLocal() ?? st.add(const Duration(minutes: 30));
      if (!st.isBefore(to) || !en.isAfter(from)) continue;
      // Сервер уже положил встречу в календарь — второй раз не показываем
      // (то же правило, что в календаре приложения).
      final subj = m.subject.trim().toLowerCase();
      final same = await (db.select(db.calendarEvents)
            ..where((e) => e.accountId.equals(m.accountId))
            ..where((e) => e.isCancelled.equals(false))
            ..where((e) => e.startTime.isBiggerOrEqualValue(st.subtract(const Duration(minutes: 1))))
            ..where((e) => e.startTime.isSmallerOrEqualValue(st.add(const Duration(minutes: 1))))
            ..limit(10))
          .get();
      if (same.any((e) => subj.isEmpty || subj.endsWith(e.title.trim().toLowerCase()))) continue;
      // Встреча, а не дело: конец — из приглашения, без пометки «todo».
      out.add(item('?', m.subject, 'myDayInvite', st, meet.allDay, colors[m.accountId] ?? 0xFF5C7CFA,
          Uri(path: 'email', queryParameters: {'id': m.id, 'acc': m.accountId}).toString())
        ..['en'] = en.millisecondsSinceEpoch
        ..remove('todo'));
    }
    return out;
  }

  /// Цвета дел — как в календаре приложения (AppColors).
  static const _taskColor = 0xFF2E8B57;
  static const _mailColor = 0xFFD9822B;
  static const _assignColor = 0xFFA3536F;

  /// Виджет «Календарь»: встречи всех включённых ящиков на 14 дней вперёд,
  /// с цветом ящика. Подписи дней («Сегодня», «Завтра», дата) виджет
  /// считает сам по началу дня — после полуночи они не устаревают.
  static Future<Map<String, Object?>> _buildCalendar(AppDatabase db, List<String> ids, AppLocalizations l10n,
      DateTime now, bool private, Map<String, int> colors,
      [Map<String, String> labels = const {}, List<String> allIds = const [], String? activeAccountId,
      bool weekNums = false]) async {
    final hm = ClockFormat.time(l10n.localeCode);
    final today = DateTime(now.year, now.month, now.day);
    final until = today.add(const Duration(days: 14));
    final items = <Map<String, Object?>>[];
    if (ids.isNotEmpty) {
      final events = await (db.select(db.calendarEvents)
            ..where((e) => e.accountId.isIn(ids))
            ..where((e) => e.isCancelled.equals(false))
            ..where((e) => e.startTime.isSmallerThanValue(until))
            ..where((e) => e.endTime.isBiggerThanValue(now))
            ..orderBy([(e) => OrderingTerm(expression: e.startTime)])
            ..limit(40))
          .get();
      for (final e in events) {
        final st = e.startTime.toLocal();
        final en = e.endTime.toLocal();
        // Многодневное, начавшееся раньше, — показываем на сегодня.
        final s0 = st.isBefore(today) ? today : st;
        final day = DateTime(s0.year, s0.month, s0.day);
        // Онлайн-встреча — кнопка «Подключиться» в виджете (ссылка не
        // передаётся при PIN-коде: она открывает встречу без разблокировки).
        final link = (e.onlineMeetingUrl ?? '').isNotEmpty
            ? MeetingLink(MeetingLinkService.platformOf(e.onlineMeetingUrl!) ?? '', e.onlineMeetingUrl!)
            : MeetingLinkService.find(location: e.location, description: e.description);
        items.add({
          'day': day.millisecondsSinceEpoch,
          'st': st.millisecondsSinceEpoch,
          if (link != null && !private) 'join': link.url,
          't': e.isAllDay || st.isBefore(today) ? l10n.tr('myDayAllDay') : hm.format(st),
          // Весь день — значок в колонке времени (виджеты iPhone, 1.10.2).
          if (e.isAllDay || st.isBefore(today)) 'a': 1,
          's': private ? hiddenEvent(l10n, e.title) : (e.title.trim().isEmpty ? '—' : e.title.trim()),
          'end': en.millisecondsSinceEpoch,
          'c': colors[e.accountId] ?? 0xFF5C7CFA,
          'open': Uri(path: 'calevent', queryParameters: {'id': e.id, 'acc': e.accountId}).toString(),
        });
      }
      // Дела на 14 дней — в том же списке (виджеты iPhone).
      for (final d in await layerItems(db, ids, today, until, l10n, private, colors: colors)) {
        final st = DateTime.fromMillisecondsSinceEpoch(d['st']! as int);
        final allDay = d['a'] == 1;
        items.add({
          'day': DateTime(st.year, st.month, st.day).millisecondsSinceEpoch,
          'st': st.millisecondsSinceEpoch,
          't': allDay ? l10n.tr('myDayAllDay') : hm.format(st),
          if (allDay) 'a': 1,
          's': d['s'],
          'end': d['en'],
          'c': d['c'],
          'open': d['o'],
        });
      }
      items.sort((a, b) => (a['st']! as int).compareTo(b['st']! as int));
    }
    // Android: три вида (день, неделя, месяц) с листанием — встречи с начала
    // прошлого месяца до конца позапрошлого вперёд, включая прошедшие
    // (точки в сетке месяца). Время подписывает сам виджет.
    final events = <Map<String, Object?>>[];
    if (ids.isNotEmpty) {
      final from = DateTime(now.year, now.month - 1, 1);
      final to = DateTime(now.year, now.month + 3, 1);
      final rows = await (db.select(db.calendarEvents)
            ..where((e) => e.accountId.isIn(ids))
            ..where((e) => e.isCancelled.equals(false))
            ..where((e) => e.startTime.isSmallerThanValue(to))
            ..where((e) => e.endTime.isBiggerThanValue(from))
            ..orderBy([(e) => OrderingTerm(expression: e.startTime)])
            ..limit(600))
          .get();
      for (final e in rows) {
        final st = e.startTime.toLocal();
        var en = e.endTime.toLocal();
        if (!en.isAfter(st)) en = st.add(Duration(minutes: e.isAllDay ? 24 * 60 : 30));
        final link = private
            ? null
            : (e.onlineMeetingUrl ?? '').isNotEmpty
                ? e.onlineMeetingUrl
                : MeetingLinkService.find(location: e.location, description: e.description)?.url;
        events.add({
          'st': st.millisecondsSinceEpoch,
          'en': en.millisecondsSinceEpoch,
          if (e.isAllDay) 'a': 1,
          's': private ? hiddenEvent(l10n, e.title) : (e.title.trim().isEmpty ? '—' : e.title.trim()),
          if (!private && (e.location ?? '').trim().isNotEmpty) 'l': e.location!.trim(),
          'c': colors[e.accountId] ?? 0xFF5C7CFA,
          'o': Uri(path: 'calevent', queryParameters: {'id': e.id, 'acc': e.accountId}).toString(),
          if (link != null && link.isNotEmpty) 'j': link,
        });
      }
      events.addAll(await layerItems(db, ids, from, to, l10n, private, colors: colors));
    }
    return {
      'lang': l10n.locale.languageCode,
      'private': private,
      'events': events,
      // Выходные (выделяются цветом в сетке месяца и недели): 1 — пн … 7 —
      // вс; в Израиле и арабских странах — пятница и суббота.
      'weekend': const {'he', 'ar'}.contains(l10n.locale.languageCode) ? [5, 6] : [6, 7],
      // Четвёртая вкладка Android — «Мой день» (доска из widget_myday,
      // 18.11.2026: «чтобы отдельный виджет не показывать»).
      'tabs': [l10n.tr('viewDay'), l10n.tr('viewWeek'), l10n.tr('viewMonth'), l10n.tr('myDay')],
      // Номер недели (22.11.2026, «как в приложении»): во «Неделе» — всегда
      // («Н47» слева от дней), в «Месяце» — столбцом, если в приложении
      // включено «Настройки → Календарь → Номера недель».
      'weekShort': l10n.tr('calWeekShort'),
      'weekNums': weekNums,
      // Окно «Создать» виджета: ящики (порядок из настроек; первым —
      // активный) и подписи на языке приложения.
      'defaultAccount': activeAccountId ?? '',
      'accounts': [
        for (final id in allIds) {'id': id, 'label': labels[id] ?? '', 'c': colors[id] ?? 0xFF5C7CFA},
      ],
      'qc': {
        'title': l10n.tr('calendarCreate'),
        'event': l10n.tr('qcMeeting'),
        'task': l10n.tr('qcTask'),
        'name': l10n.tr('qcName'),
        'allDay': l10n.tr('myDayAllDay'),
        'remind': l10n.tr('qcRemind'),
        'noDate': l10n.tr('qcNoDate'),
        'account': l10n.tr('qcAccount'),
        'cancel': l10n.tr('cancel'),
        'create': l10n.tr('create'),
        'empty': l10n.tr('qcNameEmpty'),
        'done': l10n.tr('qcCreated'),
      },
      'allDay': l10n.tr('myDayAllDay'),
      'free': l10n.tr('widgetDayFree'),
      'freeWeek': l10n.tr('widgetWeekFree'),
      'more': l10n.tr('widgetMore'),
      'title': l10n.tr('calendar'),
      'today': l10n.tr('today'),
      'tomorrow': l10n.tr('tomorrow'),
      'empty': l10n.tr('widgetNoEvents'),
      'add': l10n.tr('calendarCreate'),
      'joinLabel': l10n.tr('joinMeeting'),
      'items': items,
    };
  }

  /// Виджет «Заметки»: пять последних заметок (заголовок и первая строка
  /// текста), «+» — новая заметка. С PIN-кодом — только число заметок.
  static Future<Map<String, Object?>> _buildNotes(AppDatabase db, AppLocalizations l10n, bool private) async {
    final rows = await (db.select(db.notes)
          ..where((n) => n.isDeleted.equals(false))
          ..orderBy([(n) => OrderingTerm(expression: n.modifiedAt, mode: OrderingMode.desc)])
          ..limit(8))
        .get();
    final total = await (db.selectOnly(db.notes)
          ..addColumns([db.notes.id.count()])
          ..where(db.notes.isDeleted.equals(false)))
        .map((r) => r.read(db.notes.id.count()) ?? 0)
        .getSingle();
    String plain(String s) => s
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll(RegExp(r'[#*_>`\[\]]'), '')
        .trim();
    final items = <Map<String, Object?>>[];
    if (!private) {
      for (final n in rows) {
        final lines = plain(n.body).split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
        final title = n.title.trim().isNotEmpty ? n.title.trim() : (lines.isNotEmpty ? lines.removeAt(0) : '—');
        items.add({
          's': title,
          'p': lines.isNotEmpty ? lines.first : '',
          'open': Uri(path: 'note', queryParameters: {'id': n.id}).toString(),
        });
      }
    }
    return {
      'title': l10n.tr('notes'),
      'count': total > 0 ? '$total' : '',
      'empty': private ? l10n.tr('widgetNotesLocked') : l10n.tr('widgetNoNotes'),
      'add': l10n.tr('newNote'),
      'items': items,
    };
  }

  /// Виджет «Задачи» (08.11.2026, план п. 8.4): открытые задачи всех
  /// ящиков — сначала просроченные и с ближайшим сроком, потом без срока;
  /// у каждой — галочка «Выполнено» (та же очередь, что у «Моего дня»).
  /// С PIN-кодом названия не передаются.
  static Future<Map<String, Object?>> _buildTasks(
      AppDatabase db, List<String> ids, AppLocalizations l10n, DateTime now, bool private) async {
    // Без ящиков — изменяемый пустой список: ниже он сортируется (03.12.2026:
    // с `const []` сборка падала, и после удаления последнего ящика виджеты
    // оставались с его письмами и встречами).
    final rows = ids.isEmpty
        ? <Task>[]
        : await (db.select(db.tasks)
              ..where((t) => t.accountId.isIn(ids))
              ..where((t) => t.status.isNotIn(const [2, 3])))
            .get();
    final today = DateTime(now.year, now.month, now.day);
    DateTime? when(Task t) => t.dueDate ?? t.reminderAt;
    rows.sort((a, b) {
      final wa = when(a), wb = when(b);
      if (wa != null && wb != null) return wa.compareTo(wb);
      if (wa != null) return -1;
      if (wb != null) return 1;
      if (a.isFlagged != b.isFlagged) return a.isFlagged ? -1 : 1;
      return b.createdAt.compareTo(a.createdAt);
    });
    String due(DateTime d) {
      final day = DateTime(d.year, d.month, d.day);
      final diff = day.difference(today).inDays;
      final hasTime = d.hour != 0 || d.minute != 0;
      final time = hasTime ? ' ${ClockFormat.time(l10n.localeCode).format(d)}' : '';
      if (diff < 0) return l10n.tr('overdue');
      if (diff == 0) return '${l10n.tr('today')}$time';
      if (diff == 1) return '${l10n.tr('tomorrow')}$time';
      try {
        return DateFormat('d MMM', l10n.locale.languageCode).format(d);
      } catch (_) {
        return '${d.day}.${d.month.toString().padLeft(2, '0')}';
      }
    }

    final items = <Map<String, Object?>>[];
    if (!private) {
      for (final t in rows.take(12)) {
        final w = when(t);
        items.add({
          's': t.title.trim().isEmpty ? '—' : t.title.trim(),
          if (w != null) 'd': due(w),
          if (w != null && w.isBefore(today)) 'od': true,
          if (t.isFlagged) 'fl': true,
          'k': 't',
          'id': t.id,
          'acc': t.accountId,
          'open': Uri(path: 'task', queryParameters: {'id': t.id, 'acc': t.accountId}).toString(),
        });
      }
    }
    return {
      'title': l10n.tr('tasksLabel'),
      'count': rows.isNotEmpty ? '${rows.length}' : '',
      'empty': private ? l10n.tr('widgetTasksLocked') : l10n.tr('noTasks'),
      'add': l10n.tr('newTask'),
      'done': l10n.tr('taskMarkDone'),
      'items': items,
    };
  }

  /// Запуск: нажатия на виджет, первое заполнение и обновление при
  /// сворачивании приложения (на рабочем столе виджет сразу свежий).
  static AppLifecycleListener? _life;

  /// Разбор очереди «Создать» из виджета (подключается в main).
  static Future<void> Function()? onCreate;

  /// Нажали «Прочитано» или «В архив» у письма в виджете «Почта».
  static Future<void> Function()? onMailAction;
  static StreamSubscription<Set<TableUpdate>>? _notesSub;
  static Future<void> init(ProviderContainer container, Future<void> Function(String type) open) async {
    if (!_supported) return;
    // Сменили «что показывает виджет „Почта“» — данные сразу.
    WidgetMailFilterNotifier.onChanged = (ref) => updateFrom(ref, force: true);
    WidgetTitlesWithPinNotifier.onChanged = (ref) => updateFrom(ref, force: true);
    _life ??= AppLifecycleListener(
      onHide: () => updateFromContainer(container, force: true),
      onResume: () => updateFromContainer(container),
    );
    await listenOpens(open);
    // Заметку сохранили или удалили — виджет «Заметки» обновляется через
    // пару секунд (без ожидания синхронизации).
    Timer? debounce;
    _notesSub ??= container
        .read(databaseProvider)
        .tableUpdates(const TableUpdateQuery.onTableName('notes'))
        .listen((_) {
      debounce?.cancel();
      debounce = Timer(const Duration(seconds: 2), () => updateFromContainer(container, force: true));
    });
    // Аккаунты грузятся асинхронно — первое заполнение чуть позже.
    Future<void>.delayed(const Duration(seconds: 5), () => updateFromContainer(container, force: true));
    // Тема виджетов iPhone — в общий контейнер (после переустановки его нет).
    unawaited(WidgetThemeNotifier.pushToIos(container.read(widgetThemeProvider)));
  }

  /// Нажатие на виджет: какой экран открыть («myday», «compose»). Холодный
  /// запуск — значение забирается при старте; приложение уже открыто —
  /// приходит вызов «open».
  static Future<void> listenOpens(Future<void> Function(String type) open) async {
    if (!_supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'open') {
        final t = await _take();
        if (t != null) await open(t);
      } else if (call.method == 'create') {
        // Окно виджета «Создать» положило встречу или задачу в очередь.
        await onCreate?.call();
      } else if (call.method == 'mailAction') {
        await onMailAction?.call();
      }
      return null;
    });
    final t = await _take();
    if (t != null) await open(t);
  }

  /// iPhone: очередь «Прочитано»/«В архив» виджета — из общей группы
  /// (MailActionIntent расширения), забирается и очищается. Android пишет
  /// очередь прямо в SharedPreferences — там null.
  static Future<String?> takeIosMailQueue() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return null;
    try {
      return await _channel.invokeMethod<String>('takeMailQueue');
    } catch (_) {
      return null;
    }
  }

  static Future<String?> _take() async {
    try {
      return await _channel.invokeMethod<String>('take');
    } catch (_) {
      return null;
    }
  }
}

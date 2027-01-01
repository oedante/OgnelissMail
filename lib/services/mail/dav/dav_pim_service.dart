// lib/services/mail/dav/dav_pim_service.dart
// Календарь (CalDAV) и контакты (CardDAV) для почты, где PIM не приходит по
// IMAP: Google, Яндекс, Mail.ru, Yahoo.
//
// Как входим (заголовок готовит DavCredentials):
//   Google — OAuth-токен «Bearer», scope calendar + carddav;
//   Яндекс — OAuth-токен «OAuth», права calendar:all + addressbook:all;
//            без OAuth — пароль приложения;
//   Mail.ru — только пароль внешнего приложения (OAuth календарь не даёт),
//             контакты Mail.ru по CardDAV не отдаёт;
//   Yahoo  — пароль приложения.
// Отказ сервера (401/403) — нормальный исход: пустой список и пауза 6 часов.

import 'dart:async';
import 'dart:math' show Random;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:mail_engine/mail_engine.dart' show AuthOrigins, ServiceState;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../data/models/account_model.dart';
import '../../../data/models/calendar_event_model.dart';
import '../../../data/models/contact_model.dart';
import '../../../data/models/task_model.dart';
import '../../../core/logging/app_logger.dart';
import '../../calendar/eas_recurrence.dart';
import '../account_services.dart';
import 'dav_client.dart';
import 'dav_discovery.dart';
import 'dav_merge.dart';
import 'dav_store.dart';
import 'ical_parser.dart';
import 'vcard_parser.dart';

/// Запомнить метку изменений — после записи данных в базу.
typedef Commit = Future<void> Function();

class DavPimService {
  /// Откуда начинать обнаружение и куда идти, если сервер не отдал список
  /// коллекций. У Google корень `/caldav/v2` и `/carddav/v1` — не ресурсы:
  /// начинать нужно с principal пользователя. Остальные серверы отвечают на
  /// current-user-principal от корня.
  static ({String start, List<String> fallback})? _calendarEndpoints(String provider, AccountModel account) {
    final e = Uri.encodeComponent(account.email);
    switch (provider) {
      case 'google':
        return (
          start: 'https://apidata.googleusercontent.com/caldav/v2/$e/user',
          fallback: ['https://apidata.googleusercontent.com/caldav/v2/$e/events/'],
        );
      case 'yandex':
        return (start: 'https://caldav.yandex.ru/', fallback: const []);
      case 'mailru':
        return (start: 'https://calendar.mail.ru/', fallback: const []);
      case 'yahoo':
        return (start: 'https://caldav.calendar.yahoo.com/', fallback: const []);
      // iCloud (1.6.12): principal с корня, пароль приложения Apple.
      case 'icloud':
        return (start: 'https://caldav.icloud.com/', fallback: const []);
      // Рабочая почта по IMAP (2.6.0): адрес нашёл DavDiscovery (RFC 6764).
      case 'custom':
        final s = DavDiscovery.calendarFor(account);
        return s == null ? null : (start: s, fallback: const []);
    }
    return null;
  }

  static ({String start, List<String> fallback})? _contactsEndpoints(String provider, AccountModel account) {
    final e = Uri.encodeComponent(account.email);
    switch (provider) {
      case 'google':
        return (
          start: 'https://www.googleapis.com/carddav/v1/principals/$e',
          fallback: ['https://www.googleapis.com/carddav/v1/principals/$e/lists/default/'],
        );
      case 'yandex':
        return (start: 'https://carddav.yandex.ru/', fallback: const []);
      case 'yahoo':
        return (start: 'https://carddav.address.yahoo.com/', fallback: const []);
      case 'icloud':
        return (start: 'https://contacts.icloud.com/', fallback: const []);
      case 'custom':
        final s = DavDiscovery.contactsFor(account);
        return s == null ? null : (start: s, fallback: const []);
      // mail.ru: CardDAV нет.
    }
    return null;
  }

  /// Откуда начинается служба ящика; null — её нет.
  static String? startOf(AccountModel account, MailService s) {
    final provider = providerFor(account, s);
    if (provider == null) return null;
    return (s == MailService.calendar ? _calendarEndpoints(provider, account) : _contactsEndpoints(provider, account))
        ?.start;
  }

  /// Проверить службу сейчас (экран «Службы ящика»): вход и список разделов,
  /// без выгрузки записей. Паузу после прежнего отказа не ждёт; итог
  /// запоминается — ответившую службу снова читает и синхронизация.
  Future<ServiceState> check(AccountModel account, MailService s, String authorization) async {
    final contacts = s == MailService.contacts;
    final client = _client(account, authorization, contacts: contacts);
    if (contacts) {
      final ep = _contactsEndpoints(providerFor(account, s) ?? '', account);
      if (ep == null) return ServiceState.unsupported;
      await client.discoverBooks(ep.start, fallback: ep.fallback);
    } else {
      await _calendarsOf(account, client, fresh: true);
    }
    // Последний запрос — сам список разделов: удался он — служба работает.
    final ok = client.lastFailure == null;
    if (ok || client.denied) await _noteResult(account.id, s, client, !ok);
    if (ok) return ServiceState.available;
    if (client.denied) return ServiceState.forbidden;
    return client.unreachable ? ServiceState.unreachable : ServiceState.unknown;
  }

  /// Клиент DAV ящика. Пароль или токен уходит только узлам его службы:
  /// известной — откуда начинаем (у iCloud — и узлам разделов), рабочей
  /// почты — домену организации и серверу IMAP ящика. Проверяется и адрес,
  /// сохранённый на устройстве раньше.
  static DavClient _client(AccountModel account, String authorization, {bool contacts = false}) {
    final service = contacts ? MailService.contacts : MailService.calendar;
    final provider = providerFor(account, service);
    final ep = provider == null
        ? null
        : contacts
            ? _contactsEndpoints(provider, account)
            : _calendarEndpoints(provider, account);
    return DavClient(authorization,
        origins: provider == 'custom'
            ? DavDiscovery.originsFor(account, ep?.start ?? '', own: AccountServices.own(account.id, service) != null)
            : AuthOrigins.of(ep?.start ?? ''));
  }

  static const _yandexDomains = {
    'yandex.ru', 'yandex.com', 'yandex.by', 'yandex.kz', 'yandex.ua', 'ya.ru', 'narod.ru',
  };
  static const _icloudDomains = {'icloud.com', 'me.com', 'mac.com'};
  static const _mailruDomains = {
    'mail.ru', 'inbox.ru', 'list.ru', 'bk.ru', 'internet.ru', 'mail.ua', 'xmail.ru',
  };

  /// Провайдер почты — по типу аккаунта, а для IMAP — по домену; null — рабочая
  /// почта (её службы ищет DavDiscovery). Яндекс 360 и Google Workspace на
  /// своих доменах узнаются только по типу аккаунта.
  static String? knownProviderOf(AccountModel account) {
    switch (account.type) {
      case AccountType.google:
        return 'google';
      case AccountType.yandex:
        return 'yandex';
      case AccountType.mailru:
        return 'mailru';
      case AccountType.yahoo:
        return 'yahoo';
      case AccountType.imap:
        break;
      default:
        return null; // Exchange/EAS — PIM приходит по своему протоколу
    }
    final d = account.email.split('@').last.toLowerCase();
    if (_yandexDomains.contains(d)) return 'yandex';
    if (_mailruDomains.contains(d)) return 'mailru';
    if (d == 'gmail.com' || d == 'googlemail.com') return 'google';
    if (d.startsWith('yahoo.') || d == 'ymail.com') return 'yahoo';
    if (_icloudDomains.contains(d) || (account.imapServer ?? '').toLowerCase() == 'imap.mail.me.com') {
      return 'icloud';
    }
    return null;
  }

  /// Берутся ли календарь и контакты ящика по CalDAV/CardDAV вообще (у
  /// Exchange они приходят вместе с почтой).
  static bool davAccount(AccountModel a) => switch (a.type) {
        AccountType.google || AccountType.yandex || AccountType.mailru || AccountType.yahoo || AccountType.imap => true,
        _ => false,
      };

  /// Чей сервер у этой службы ящика (A5: календарь и контакты независимы):
  /// 'custom' — свой, указанный человеком, или найденный у организации;
  /// null — службы нет.
  static String? providerFor(AccountModel account, MailService service) {
    if (!davAccount(account)) return null;
    if (AccountServices.own(account.id, service) != null) return 'custom';
    return knownProviderOf(account) ?? (AccountServices.endpoint(account, service) != null ? 'custom' : null);
  }

  /// Провайдер ящика: есть ли у него хоть одна служба.
  static String? providerOf(AccountModel account) =>
      knownProviderOf(account) ?? (davAccount(account) && DavDiscovery.has(account) ? 'custom' : null);

  /// Есть ли у ящика календарь по CalDAV.
  static bool hasCalendar(AccountModel account) => providerFor(account, MailService.calendar) != null;

  /// Есть ли у ящика контакты по CardDAV (у Mail.ru их нет).
  static bool hasContacts(AccountModel account) => switch (providerFor(account, MailService.contacts)) {
        null || 'mailru' => false,
        _ => true,
      };

  /// Нужен ли пароль приложения для календаря и контактов (1.7.2+110 —
  /// пункт «Календарь и контакты» в настройках ящика показывается только
  /// тогда; раньше он был у всех ящиков с текстом про Яндекс):
  ///  · Яндекс по паролю — да: пароль почты к CalDAV и CardDAV не подходит,
  ///    нужны пароли приложений «Календарь» и «Контакты»; через Яндекс ID —
  ///    нет, подходит токен;
  ///  · Mail.ru и Yahoo через вход в аккаунт — да (токен к DAV не подходит);
  ///    по паролю приложения — нет, подходит тот же пароль;
  ///  · Google, iCloud и остальные — нет.
  static bool needsAppPassword(AccountModel account) => {
        providerFor(account, MailService.calendar),
        if (hasContacts(account)) providerFor(account, MailService.contacts),
      }.any((p) => switch (p) {
            'yandex' => !account.isOAuth,
            'mailru' || 'yahoo' => account.isOAuth,
            _ => false,
          });

  /// Сбросить паузу после отказа — например, пользователь ввёл пароль.
  static void clearPause(String accountId) {
    unawaited(AccountServices.retryNow(accountId: accountId));
  }

  /// Отказ сервера (нет scope календаря/контактов у токена) не меняется от
  /// синхронизации к синхронизации: после него не повторяем запросы 6 часов,
  /// иначе каждые несколько минут в журнал шли по 8 предупреждений.
  /// Пауза — по ящику и службе и переживает перезапуск: фоновые проверки
  /// (каждая — новый процесс) раньше спрашивали заново.
  static const _deniedPause = Duration(hours: 6);

  static Future<void> _noteResult(String accountId, MailService s, DavClient client, bool empty) =>
      AccountServices.note(accountId, s, pause: client.denied && empty ? _deniedPause : null);

  /// Сервер отказал в доступе (нет разрешения у токена): календарь и/или
  /// контакты — для настроек ящика (2.6.8, случай пользователя 21.11.2026:
  /// на странице Google галочки календаря и контактов не отмечены — календарь
  /// и фото молчали, а настройки писали «подключены»).
  static ({bool calendar, bool contacts}) accessDenied(String accountId) =>
      (
        calendar: _googleRefused(accountId, MailService.calendar),
        contacts: _googleRefused(accountId, MailService.contacts),
      );

  /// Отказал свой сервер человека, а не почта, — Google тут ни при чём.
  static bool _googleRefused(String accountId, MailService s) =>
      AccountServices.own(accountId, s) == null && AccountServices.paused(accountId, s);

  /// Поддерживается ли DAV-PIM для аккаунта.
  static bool isSupported(AccountModel account) => providerOf(account) != null;

  // ── Календарь ──

  /// Период выборки: три месяца назад, год вперёд. Без него серверы отдавали
  /// весь архив, а повторяющиеся события не разворачивались совсем.
  static ({DateTime from, DateTime to}) window() {
    final now = DateTime.now();
    return (
      from: DateTime(now.year, now.month, now.day).subtract(const Duration(days: 90)),
      to: DateTime(now.year, now.month, now.day).add(const Duration(days: 366)),
    );
  }

  /// Календари аккаунта (кэш на время работы процесса — обнаружение стоит
  /// трёх запросов).
  static final Map<String, List<DavCalendar>> _calendars = {};

  /// Когда список календарей/адресных книг обнаруживался (ключ «id:cal» /
  /// «id:card»). Обнаружение — три запроса; раньше оно шло на каждой
  /// синхронизации (раз в 15 минут), хотя календари добавляют редко.
  /// Теперь — раз в 6 часов и по «обновить» ([invalidateTags]).
  static final Map<String, DateTime> _discoveredAt = {};
  static const _discoverEvery = Duration(hours: 6);

  static bool _discoveryStale(String key) {
    final at = _discoveredAt[key];
    return at == null || DateTime.now().difference(at) >= _discoverEvery;
  }

  Future<List<DavCalendar>> _calendarsOf(AccountModel account, DavClient client, {bool fresh = false}) async {
    if (!fresh && _calendars[account.id] != null) return _calendars[account.id]!;
    final provider = providerFor(account, MailService.calendar);
    final ep = provider == null ? null : _calendarEndpoints(provider, account);
    if (ep == null) return const [];
    final cals = await client.discoverCalendars(ep.start, fallback: ep.fallback);
    // Сервер промолчал: в запасном списке — один основной календарь. Раньше он
    // запоминался на 6 часов, и события остальных пропадали с телефона
    // (01.01.2027).
    if (client.undiscovered) {
      final known = _calendars[account.id] ?? const <DavCalendar>[];
      return known.isNotEmpty ? known : cals;
    }
    if (!client.denied) {
      _calendars[account.id] = cals;
      if (cals.isNotEmpty) _discoveredAt['${account.id}:cal'] = DateTime.now();
    }
    return cals;
  }

  /// Куда создавать новые события: у Google — основной календарь, у
  /// остальных — первый календарь событий с правом записи («по умолчанию»,
  /// если такой есть), не список дел и не подписка.
  DavCalendar? _targetCalendar(String provider, String email, List<DavCalendar> cals) {
    final ok = cals.where((c) => c.events && c.writable).toList();
    if (ok.isEmpty) return null;
    if (provider == 'google') {
      // У Google у каждого календаря адрес «…/caldav/v2/<id>/events/»;
      // основной — тот, чей id совпадает с адресом почты.
      final enc = Uri.encodeComponent(email).toLowerCase();
      return ok.where((c) {
            final u = c.url.toLowerCase();
            return u.contains('/$enc/') || u.contains('/${email.toLowerCase()}/');
          }).firstOrNull ??
          ok.first;
    }
    return ok.where((c) => c.url.toLowerCase().contains('default')).firstOrNull ??
        ok.where((c) => !c.todos).firstOrNull ??
        ok.first;
  }

  /// [keepOwn] — пересинхронизация: указанные человеком серверы остаются.
  static Future<void> forgetAccount(String accountId, {bool keepOwn = false}) async {
    await AccountServices.forget(accountId, keepOwn: keepOwn);
    await DavStore.forget(accountId);
    _forgetLists(accountId, MailService.values);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_hiddenKey(accountId));
    } catch (_) {}
  }

  static void _forgetLists(String accountId, Iterable<MailService> services) {
    if (services.contains(MailService.calendar)) {
      _calendars.remove(accountId);
      _scheduling.remove(accountId);
      _discoveredAt.remove('$accountId:cal');
    }
    if (services.contains(MailService.contacts)) {
      _books.remove(accountId);
      _directories.remove(accountId);
      _discoveredAt.remove('$accountId:card');
    }
  }

  /// Служба ящика теперь на другом сервере: где что лежало на прежнем, не
  /// годится.
  static Future<void> movedTo(String accountId, MailService service) async {
    await DavStore.forget(accountId, services: [service]);
    _forgetLists(accountId, [service]);
  }

  /// Префикс id событий аккаунта.
  static String idPrefix(String accountId) => 'dav_${accountId}_';

  /// Разобрать id события: UID и ключ дня вхождения серии (или null).
  static ({String uid, String? day})? parseId(String accountId, String id) {
    final p = idPrefix(accountId);
    if (!id.startsWith(p)) return null;
    var rest = id.substring(p.length);
    String? day;
    final hash = rest.lastIndexOf('#');
    if (hash > 0 && RegExp(r'^\d{8}$').hasMatch(rest.substring(hash + 1))) {
      day = rest.substring(hash + 1);
      rest = rest.substring(0, hash);
    }
    return rest.isEmpty ? null : (uid: rest, day: day);
  }

  static RecurrenceType _recType(String? rrule) {
    if (rrule == null) return RecurrenceType.none;
    final u = rrule.toUpperCase();
    final interval = int.tryParse(RegExp(r'INTERVAL=(\d+)').firstMatch(u)?.group(1) ?? '') ?? 1;
    if (u.contains('FREQ=DAILY')) return RecurrenceType.daily;
    if (u.contains('FREQ=WEEKLY')) return interval == 2 ? RecurrenceType.biweekly : RecurrenceType.weekly;
    if (u.contains('FREQ=MONTHLY')) return RecurrenceType.monthly;
    if (u.contains('FREQ=YEARLY')) return RecurrenceType.yearly;
    return RecurrenceType.none;
  }

  static String? rruleFor(RecurrenceType t) => switch (t) {
        RecurrenceType.none => null,
        RecurrenceType.daily => 'FREQ=DAILY',
        RecurrenceType.weekly => 'FREQ=WEEKLY',
        RecurrenceType.biweekly => 'FREQ=WEEKLY;INTERVAL=2',
        RecurrenceType.monthly => 'FREQ=MONTHLY',
        RecurrenceType.yearly => 'FREQ=YEARLY',
      };

  static int _partstat(String? s) => switch (s) {
        'ACCEPTED' => 1,
        'TENTATIVE' => 2,
        'DECLINED' => 3,
        _ => 0,
      };

  CalendarEventModel _model(AccountModel account, String id, VEvent ev,
      {DateTime? start, DateTime? end, RecurrenceType rec = RecurrenceType.none}) {
    return CalendarEventModel(
      id: id,
      accountId: account.id,
      title: ev.summary ?? '(без темы)',
      description: ev.description,
      location: ev.location,
      onlineMeetingUrl: _meetingUrl(ev),
      startTime: start ?? ev.start!,
      endTime: end ?? ev.end!,
      isAllDay: ev.isAllDay,
      organizerEmail: ev.organizerEmail,
      attendees: [
        for (final a in ev.attendees)
          if (a.email.toLowerCase() != (ev.organizerEmail ?? '').toLowerCase())
            EventAttendee(email: a.email, displayName: a.name, isRequired: a.required,
                response: _partstat(a.partstat)),
      ],
      recurrence: rec,
      // Все напоминания события (1.7.2+110; раньше — только первое).
      reminders: [
        for (final m in ev.alarms.isNotEmpty ? ev.alarms : [if (ev.alarmMinutes != null) ev.alarmMinutes!])
          EventReminder(minutesBefore: m),
      ],
      createdAt: DateTime.now(),
    );
  }

  /// Ссылка на видеовстречу из описания или места (Google Meet, Zoom,
  /// Телемост, Teams).
  static String? _meetingUrl(VEvent ev) {
    final text = '${ev.location ?? ''}\n${ev.description ?? ''}';
    final m = RegExp(r'https://(?:meet\.google\.com|[\w.-]*zoom\.us|telemost\.yandex\.ru|teams\.microsoft\.com|teams\.live\.com)/[^\s<>"]+')
        .firstMatch(text);
    return m?.group(0);
  }

  /// Развернуть содержимое одного ресурса (серия + изменённые вхождения)
  /// в события периода.
  List<CalendarEventModel> _expandResource(AccountModel account, String data, DateTime from, DateTime to) {
    final out = <CalendarEventModel>[];
    final all = ICalParser.parse(data).where((e) => e.start != null && e.end != null).toList();
    final byUid = <String, List<VEvent>>{};
    for (final ev in all) {
      byUid.putIfAbsent(ev.uid ?? 'h${data.hashCode}', () => []).add(ev);
    }
    for (final entry in byUid.entries) {
      final base = '${idPrefix(account.id)}${entry.key}';
      final master = entry.value.where((e) => e.recurrenceId == null).firstOrNull;
      _logLongAllDay(entry.key, master, data);
      final overrides = entry.value.where((e) => e.recurrenceId != null).toList();
      final occs = master == null || master.cancelled
          ? null
          : ICalSeries.expand(master, from, to, skip: [for (final o in overrides) o.recurrenceId!]);
      if (master != null && !master.cancelled && occs == null) {
        // Одиночное событие (или правило, которое мы не умеем развернуть).
        if (!master.end!.isBefore(from) && !master.start!.isAfter(to)) {
          out.add(_model(account, base, master, rec: _recType(master.rrule)));
        }
      } else if (master != null && occs != null) {
        final rec = _recType(master.rrule);
        for (final occ in occs) {
          out.add(_model(account, '$base#${occ.day}', master, start: occ.start, end: occ.end, rec: rec));
        }
      }
      for (final o in overrides) {
        if (o.cancelled || o.end!.isBefore(from) || o.start!.isAfter(to)) continue;
        final day = master == null ? EasRecurrence.dayKey(o.recurrenceId!) : ICalSeries.dayOf(master, o.recurrenceId!);
        out.add(_model(account, '$base#$day', o, rec: _recType(master?.rrule)));
      }
    }
    return out;
  }

  /// Событие «на весь день» длиннее суток — в журнал, один раз на событие:
  /// даты и программа, которая его записала (PRODID), без названия
  /// (замечание владельца 04.11.2026: события iCloud на день показывались и
  /// следующим днём — по журналу видно, лишний день в данных сервера или
  /// появляется у нас).
  static final Set<String> _loggedLong = {};

  static void _logLongAllDay(String uid, VEvent? ev, String data) {
    final s = ev?.start, e = ev?.end;
    if (ev == null || !ev.isAllDay || s == null || e == null) return;
    final days = DateTime.utc(e.year, e.month, e.day).difference(DateTime.utc(s.year, s.month, s.day)).inDays;
    if (days <= 1 || !_loggedLong.add(uid)) return;
    String day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final prodId = RegExp(r'^PRODID:(.*)$', multiLine: true).firstMatch(data)?.group(1)?.trim() ?? '?';
    // Только в подробном журнале: в обычном было по 50 строк на каждый
    // запуск (журнал 17.11.2026), вопрос 04.11 о лишнем дне закрыт.
    AppLogger.debug('CalDAV: событие на весь день, $days дн.: ${day(s)} — ${day(e)} (конец не включается), '
        '${ev.rrule != null ? 'серия, ' : ''}записано: ${prodId.length > 60 ? prodId.substring(0, 60) : prodId}');
  }

  /// События периода [window] со всех календарей аккаунта. [ok] = false —
  /// хотя бы один календарь не прочитался (тогда пропавшие события локально
  /// не удаляются).
  ///
  /// [allowSkip] — события уже есть локально: если метки изменений всех
  /// календарей не изменились (и окно дат то же), выгрузка пропускается —
  /// результат пустой с ok = false, локально ничего не удаляется.
  ///
  /// [commit] — вызвать, когда события записаны в базу: только тогда
  /// запоминается метка изменений. Раньше она сохранялась сразу, и прерванная
  /// запись или выгрузка «по дороге» (поиск адреса перед правкой) оставляли
  /// календарь старым до следующей полной выгрузки.
  Future<({List<CalendarEventModel> events, bool ok, DateTime from, DateTime to, Commit commit})> fetchEventsResult(
      AccountModel account, String authorization, {bool allowSkip = false}) async {
    final w = window();
    final provider = providerFor(account, MailService.calendar);
    final ep = provider == null ? null : _calendarEndpoints(provider, account);
    if (ep == null) return (events: const <CalendarEventModel>[], ok: false, from: w.from, to: w.to, commit: _nothing);
    if (AccountServices.paused(account.id, MailService.calendar)) {
      AppLogger.debug('CalDAV $provider: пауза после отказа в доступе');
      return (events: const <CalendarEventModel>[], ok: false, from: w.from, to: w.to, commit: _nothing);
    }
    final client = _client(account, authorization);
    try {
      final cals = (await _calendarsOf(account, client,
              fresh: _calendars[account.id]?.isEmpty != false || _discoveryStale('${account.id}:cal')))
          .where((c) => c.events)
          .toList();
      if (allowSkip && client.undiscovered && client.unreachable) {
        AppLogger.info('CalDAV $provider: сервер не ответил — выгрузка отложена до следующей проверки');
        return (events: const <CalendarEventModel>[], ok: false, from: w.from, to: w.to, commit: _nothing);
      }
      // Метки изменений календарей + начало окна: при смене дня окно
      // сдвигается и серии нужно развернуть заново. Полная выгрузка — не
      // реже раза в 6 часов.
      String? tagLine;
      if (cals.isNotEmpty) {
        final tags = <String>['${w.from.year}-${w.from.month}-${w.from.day}'];
        for (final c in cals) {
          final t = await client.collectionTag(c.url);
          if (t == null) {
            tags.clear();
            break;
          }
          tags.add('${c.url}=$t');
        }
        if (tags.isNotEmpty) tagLine = tags.join('\n');
        // Сервер не ответил даже на запрос метки, а события в телефоне есть —
        // выгрузка до следующей проверки (как у контактов, см. ниже).
        if (tags.isEmpty && allowSkip && client.unreachable) {
          AppLogger.info('CalDAV $provider: сервер не ответил — выгрузка отложена до следующей проверки');
          return (events: const <CalendarEventModel>[], ok: false, from: w.from, to: w.to, commit: _nothing);
        }
      }
      if (allowSkip && tagLine != null && !client.denied) {
        final prev = await DavStore.cursor(account.id, DavStore.calendarScope);
        if (prev != null &&
            prev.tag == tagLine &&
            DateTime.now().difference(prev.at) < const Duration(hours: 6)) {
          AppLogger.debug('CalDAV $provider: календари без изменений — выгрузка пропущена');
          return (events: const <CalendarEventModel>[], ok: false, from: w.from, to: w.to, commit: _nothing);
        }
      }
      final out = <CalendarEventModel>[];
      final seen = <String>{};
      final res = <String, DavRes>{};
      var ok = cals.isNotEmpty && !client.denied && !client.undiscovered;
      var resources = 0;
      final slow = <String>[];
      for (final cal in cals) {
        final items = await client.reportCalendarItems(cal.url, from: w.from, to: w.to);
        if (items == null) {
          ok = false;
          if (client.unreachable) {
            slow.add(cal.name?.trim().isNotEmpty == true ? '«${cal.name!.trim()}»' : 'без названия');
          }
          continue;
        }
        if (client.partial) ok = false;
        for (final it in items) {
          resources++;
          final evs = _expandResource(account, it.data, w.from, w.to);
          final uid = ICalParser.parse(it.data).map((e) => e.uid).whereType<String>().firstOrNull;
          if (uid != null && it.href.isNotEmpty) {
            res[uid] = (href: it.href, etag: it.etag, writable: cal.writable, print: null);
          }
          for (final e in evs) {
            if (seen.add(e.id)) out.add(e);
          }
        }
      }
      final hidden = await hiddenIds(account.id);
      if (hidden.isNotEmpty) out.removeWhere((e) => isHidden(hidden, e.id));
      if (ok || res.isNotEmpty) await DavStore.saveFetched(account.id, DavKind.event, res, all: ok);
      // Остальные календари прочитаны, а один не успел ответить (сеть): метка
      // сохраняется — без изменений следующая проверка выгрузку пропустит,
      // медленный календарь — со следующей полной выгрузкой (раз в 6 часов).
      // Раньше вся выгрузка повторялась каждые 15 минут (журнал 17.11.2026).
      final tag = ok || (res.isNotEmpty && slow.isNotEmpty && !client.denied && !client.undiscovered) ? tagLine : null;
      if (slow.isNotEmpty) AppLogger.info('CalDAV $provider: не успел ответить календарь ${slow.join(', ')}');
      await _noteResult(account.id, MailService.calendar, client, out.isEmpty);
      AppLogger.info('CalDAV $provider: календарей ${cals.length}, ресурсов $resources, событий ${out.length}'
          '${ok ? '' : ', не все календари прочитаны'}${client.denied ? ', отказ в доступе (401/403)' : ''}');
      return (events: out, ok: ok, from: w.from, to: w.to, commit: _mark(account.id, DavStore.calendarScope, tag));
    } finally {
      client.dispose();
    }
  }

  /// [authorization] — полное значение заголовка Authorization (DavCredentials).
  Future<List<CalendarEventModel>> fetchEvents(AccountModel account, String authorization) async =>
      (await fetchEventsResult(account, authorization)).events;

  static String _newUid() {
    final r = Random.secure();
    final hex = List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
    return '$hex@ogneliss';
  }

  /// Создать событие на сервере. Возвращает id, под которым оно придёт при
  /// синхронизации (null — сервер не принял).
  Future<String?> createEvent(AccountModel account, String authorization, CalendarEventModel e) async {
    final provider = providerFor(account, MailService.calendar);
    if (provider == null) return null;
    final client = _client(account, authorization);
    try {
      final target = _targetCalendar(provider, account.email, await _calendarsOf(account, client));
      if (target == null) {
        AppLogger.warning('CalDAV $provider: нет календаря для записи');
        return null;
      }
      final uid = _newUid();
      final url = '${target.url.endsWith('/') ? target.url : '${target.url}/'}${Uri.encodeComponent(uid)}.ics';
      final ics = ICalWriter.event(
        uid: uid,
        summary: e.title,
        description: e.description,
        location: e.location ?? e.onlineMeetingUrl,
        start: e.startTime,
        end: e.endTime,
        allDay: e.isAllDay,
        alarms: [for (final r in e.reminders) r.minutesBefore],
        organizerEmail: account.email,
        attendees: [for (final a in e.attendees) (email: a.email, name: a.displayName, required: a.isRequired)],
        rrule: rruleFor(e.recurrence),
      );
      final r = await client.putResource(url, ics, create: true);
      if (r.status < 200 || r.status >= 300) {
        AppLogger.warning('CalDAV $provider: событие не создано (HTTP ${r.status})');
        // Встреча с людьми, оставшаяся только на телефоне, никого не
        // пригласит: об отказе человек должен узнать сразу.
        if (e.attendees.isNotEmpty) {
          throw r.status == 0
              ? Exception('CalDAV: нет ответа (HTTP 0)')
              : DavRefused(r.status, 'Сервер не принял встречу (HTTP ${r.status})', reason: r.reason);
        }
        return null;
      }
      final tag = await _tagAfterPut(client, url, r.etag, (body) => _sameEvent(ics, body));
      await DavStore.put(account.id, DavKind.event, uid, (href: url, etag: tag, writable: true, print: null));
      AppLogger.info('CalDAV $provider: событие создано');
      return '${idPrefix(account.id)}$uid';
    } finally {
      client.dispose();
    }
  }

  /// Адрес ресурса события: из сохранённой карты, иначе — после полной выборки.
  Future<DavRes?> _resOf(AccountModel account, String authorization, String uid) async {
    final known = await DavStore.get(account.id, DavKind.event, uid);
    if (known != null) return known;
    await fetchEventsResult(account, authorization);
    return DavStore.get(account.id, DavKind.event, uid);
  }

  /// Исходное начало вхождения серии по ключу дня.
  DateTime? _originalStart(String ics, String day) {
    final evs = ICalParser.parse(ics);
    final master = evs.where((e) => e.recurrenceId == null && e.start != null && e.end != null).firstOrNull;
    for (final o in evs.where((e) => e.recurrenceId != null)) {
      final d = master == null ? EasRecurrence.dayKey(o.recurrenceId!) : ICalSeries.dayOf(master, o.recurrenceId!);
      if (d == day) return o.recurrenceId;
    }
    if (master == null) return null;
    if (master.rrule == null) return master.start;
    final d = DateTime(int.parse(day.substring(0, 4)), int.parse(day.substring(4, 6)), int.parse(day.substring(6, 8)));
    final occs = ICalSeries.expand(master, d.subtract(const Duration(days: 2)), d.add(const Duration(days: 3)));
    if (occs == null) return master.start;
    for (final occ in occs) {
      if (occ.day == day) return occ.original;
    }
    return null;
  }

  /// Прочитать ресурс, применить правку и записать с проверкой версии
  /// (If-Match); ресурс успели изменить — ещё одна попытка с новой версией.
  /// newer — версия не та, что была при последней выгрузке (или неизвестно).
  Future<void> _modify(AccountModel account, String authorization, String uid,
      String Function(String ics, bool newer) change) async {
    final res = await _resOf(account, authorization, uid);
    if (res == null) throw Exception('Событие на сервере не найдено');
    final href = res.href;
    final known = _bareTag(res.etag);
    final client = _client(account, authorization);
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final cur = await client.getResource(href);
        if (cur == null) throw Exception('Событие на сервере не найдено');
        final body = change(cur.body, known.isEmpty || known != _bareTag(cur.etag));
        final r = await client.putResource(href, body, ifMatch: cur.etag);
        if (r.status >= 200 && r.status < 300) {
          await DavStore.put(
              account.id,
              DavKind.event,
              uid,
              (
                href: href,
                etag: await _tagAfterPut(client, href, r.etag, (b) => _sameEvent(body, b)),
                writable: res.writable,
                print: null
              ));
          return;
        }
        if (r.status != 412) {
          throw DavRefused(
              r.status,
              client.denied
                  ? 'Нет прав на изменение этого календаря'
                  : 'Сервер не принял изменение (HTTP ${r.status})',
              reason: r.reason);
        }
      }
      throw Exception('Событие изменено на сервере, повторите');
    } finally {
      client.dispose();
    }
  }

  /// Изменить событие: серию или одиночное событие — целиком, вхождение
  /// серии — отдельным изменённым вхождением.
  ///
  /// [seen] — событие, каким его видел человек до правки: чего он не менял,
  /// остаётся как на сервере; одно поле изменили оба — [DavEventConflict], на
  /// сервер ничего не записано. Возвращает событие, каким оно записано.
  Future<CalendarEventModel> updateEvent(AccountModel account, String authorization, CalendarEventModel mine,
      {CalendarEventModel? seen}) async {
    final id = parseId(account.id, mine.id);
    if (id == null) return mine;
    var e = mine;
    await _modify(account, authorization, id.uid, (ics, newer) {
      e = mine;
      final server = seen == null ? null : _current(account, id, mine.id, ics);
      if (seen != null && server != null) {
        final m = mergeEvent(seen: seen, mine: mine, server: server);
        if (newer && m.conflicts.isNotEmpty) {
          throw DavEventConflict(
              server: server,
              mine: m.event,
              theirs: mergeEvent(seen: seen, mine: mine, server: server, conflictsToServer: true).event,
              parts: m.conflicts);
        }
        e = m.event;
      }
      // Все напоминания (1.7.2+110): CalDAV хранит несколько VALARM.
      final alarms = [for (final r in e.reminders) r.minutesBefore];
      final seriesType = _recType(
          ICalParser.parse(ics).where((x) => x.recurrenceId == null).firstOrNull?.rrule);
      // Вхождение серии правится отдельно; сменили тип повторения — правится
      // вся серия.
      if (id.day != null && seriesType == e.recurrence) {
        final orig = _originalStart(ics, id.day!);
        if (orig != null) {
          return ICalPatch.upsertOverride(ics,
              uid: id.uid,
              originalStart: orig,
              summary: e.title,
              description: e.description,
              location: e.location ?? e.onlineMeetingUrl,
              start: e.startTime,
              end: e.endTime,
              allDay: e.isAllDay,
              alarms: alarms);
        }
      }
      // Правило не трогаем, если тип повторения не меняли: сложные правила
      // («по понедельникам и средам») иначе упростились бы.
      final master = ICalParser.parse(ics).where((x) => x.recurrenceId == null).firstOrNull;
      final oldType = _recType(master?.rrule);
      final String? rrule = oldType == e.recurrence ? null : (rruleFor(e.recurrence) ?? '');
      // У вхождения серии время берём из серии: правится всё повторение.
      return ICalPatch.patchMaster(ics,
          summary: e.title,
          description: e.description,
          location: e.location ?? e.onlineMeetingUrl,
          start: id.day != null && master?.start != null ? master!.start! : e.startTime,
          end: id.day != null && master?.end != null ? master!.end! : e.endTime,
          allDay: e.isAllDay,
          alarms: alarms,
          rrule: rrule);
    });
    return e;
  }

  /// Событие (или вхождение серии), каким его отдаёт сервер сейчас; null — в
  /// файле его нет.
  CalendarEventModel? _current(AccountModel account, ({String uid, String? day}) id, String modelId, String ics) {
    final day = id.day;
    if (day == null) {
      final ev = ICalParser.parse(ics).where((e) => e.recurrenceId == null).firstOrNull;
      if (ev?.start == null || ev?.end == null) return null;
      return _model(account, modelId, ev!, rec: _recType(ev.rrule));
    }
    final d = DateTime(int.parse(day.substring(0, 4)), int.parse(day.substring(4, 6)), int.parse(day.substring(6, 8)));
    // Перенесённое вхождение ищем и далеко от своего дня.
    for (final days in const [3, 400]) {
      final found = _expandResource(account, ics, d.subtract(Duration(days: days)), d.add(Duration(days: days)))
          .where((e) => e.id == modelId)
          .firstOrNull;
      if (found != null) return found;
    }
    return null;
  }

  /// Ответ на приглашение в своём календаре: событие уже есть (Google сам
  /// кладёт приглашения в календарь) — меняется наш PARTSTAT; нет — при
  /// «Принять»/«Под вопросом» событие создаётся из приглашения. Приглашение
  /// новее события (встречу перенесли) — событие становится как в нём.
  /// [partstat] — ACCEPTED, TENTATIVE, DECLINED.
  ///
  /// saved — что-то записано в календарь; told — сервер календаря сам
  /// сообщил ответ организатору (SCHEDULE-STATUS, RFC 6638), и письмо с тем
  /// же ответом было бы вторым.
  Future<({bool saved, bool told})> applyInvite(AccountModel account, String authorization, String inviteIcs, String partstat) async {
    const nothing = (saved: false, told: false);
    final provider = providerFor(account, MailService.calendar);
    final ev = ICalITip.parse(inviteIcs)?.event;
    final uid = ev?.uid;
    if (provider == null || uid == null || uid.isEmpty) return nothing;
    final name = account.displayName.isNotEmpty ? account.displayName : null;
    if (await _resOf(account, authorization, uid) != null) {
      await _modify(account, authorization, uid,
          (ics, _) => ICalITip.merge(ics, inviteIcs, email: account.email, name: name, partstat: partstat));
      return (saved: true, told: await _told(account, authorization, uid));
    }
    if (partstat == 'DECLINED') return nothing;
    final client = _client(account, authorization);
    try {
      final target = _targetCalendar(provider, account.email, await _calendarsOf(account, client));
      if (target == null) return nothing;
      final url = '${target.url.endsWith('/') ? target.url : '${target.url}/'}${Uri.encodeComponent(uid)}.ics';
      final r = await client.putResource(
          url, ICalITip.forCalendar(inviteIcs, email: account.email, name: name, partstat: partstat),
          create: true);
      if (r.status < 200 || r.status >= 300) {
        AppLogger.warning('CalDAV $provider: приглашение не добавлено в календарь (HTTP ${r.status})');
        return nothing;
      }
      await DavStore.put(account.id, DavKind.event, uid, (href: url, etag: r.etag, writable: true, print: null));
    } finally {
      client.dispose();
    }
    return (saved: true, told: await _told(account, authorization, uid));
  }

  /// Сервер отметил в событии, что ответ организатору ушёл. Нет отметки или
  /// не прочиталось — не знаем: ответ уйдёт письмом.
  Future<bool> _told(AccountModel account, String authorization, String uid) async {
    // Своя почта Google ответ сообщает сама и отметки не ставит.
    if (providerFor(account, MailService.calendar) == 'google') return true;
    final res = await DavStore.get(account.id, DavKind.event, uid);
    if (res == null) return false;
    final client = _client(account, authorization);
    try {
      final cur = await client.getResource(res.href);
      if (cur == null) return false;
      if (ICalITip.organizerTold(cur.body)) return true;
      // SOGo отвечает организатору сам, но отметки не ставит — второе письмо
      // пришло бы следом. Верим серверу, только если организатор — его же
      // пользователь: на чужие адреса рассылка на сервере может быть выключена.
      final organizer = ICalITip.unmarkedOrganizer(cur.body);
      if (organizer == null || !mayFreeBusy(account) || !await client.autoSchedules(Uri.parse(res.href).resolve('.').toString())) {
        return false;
      }
      final now = DateTime.now().toUtc();
      final known = await freeBusy(account, authorization, [organizer], now, now.add(const Duration(hours: 1)));
      return known.containsKey(organizer);
    } finally {
      client.dispose();
    }
  }

  /// Запись из книги или списка, открытых только для чтения, менять не пробуем.
  /// Права неизвестны — решает сервер.
  static void _mayWrite(DavRes? res, String refusal) {
    if (res?.writable == false) throw DavRefused(403, refusal);
  }

  /// Метка версии без «слабой» приставки и кавычек — серверы пишут её в списке
  /// и в заголовке по-разному.
  static String _bareTag(String? t) => (t ?? '').trim().replaceFirst(RegExp('^W/'), '').replaceAll('"', '');

  /// Удалить ресурс той версии ([seen] — запись последней выгрузки), которую
  /// видел человек: чужая правка, сделанная после неё, не пропадёт — тогда
  /// [DavChanged], и следующая синхронизация покажет новую версию.
  /// Возвращает код ответа HTTP (404 — уже удалён).
  ///
  /// [print] — отпечаток полей содержимого: им сверяется запись, у которой
  /// метки версии нет. Сверить нечем — не удаляем, а выгружаем заново: метка
  /// появится, и повторное удаление пройдёт (ревью 01.01.2027, DATA-01).
  static Future<int> _deleteSeen(DavClient client, String accountId, DavRes seen, String changed,
      {String? Function(String body)? print}) async {
    final href = seen.href;
    final tag = seen.etag?.trim() ?? '';
    Future<Never> keep() async {
      AppLogger.info('DAV: версия записи на сервере не та, что выгружена, — не удалена');
      await invalidateTags(accountId);
      throw DavChanged(changed);
    }

    var refused = false;
    // «Слабая» метка (W/…) в If-Match не годится (RFC 9110, 13.1.1): версию
    // сверяем чтением.
    if (tag.isNotEmpty && !tag.startsWith('W/')) {
      final st = await client.deleteResource(href, ifMatch: tag.startsWith('"') ? tag : '"$tag"');
      if (st != 412) return st;
      refused = true;
    }
    final cur = await client.getResource(href);
    if (cur == null) return client.gone ? 404 : client.lastStatus;
    final now = _bareTag(cur.etag);
    final same = seen.print != null && print?.call(cur.body) == seen.print;
    if (tag.isEmpty) {
      // Сервер без меток вовсе (RFC 4791 их требует): сверять нечем и после
      // новой выгрузки — иначе запись нельзя было бы удалить никогда.
      if (!same && (now.isNotEmpty || seen.print != null)) return keep();
    } else if (now.isEmpty ? refused || (seen.print != null && !same) : now != _bareTag(tag)) {
      return keep();
    }
    // Удаляется именно прочитанная версия: меткой, а если она «слабая» —
    // датой изменения.
    final weak = now.isEmpty || cur.etag!.trim().startsWith('W/');
    final st = await client.deleteResource(href,
        ifMatch: weak ? null : cur.etag, ifUnmodifiedSince: weak ? cur.modified : null);
    return st == 412 ? keep() : st;
  }

  /// Метка только что записанного ресурса. Сервер её не вернул (RFC 4791,
  /// 5.3.4: изменил запись при сохранении) — спрашиваем чтением, но только
  /// если запись всё ещё наша: [same] сверяет содержимое. Иначе — null.
  static Future<String?> _tagAfterPut(
      DavClient client, String href, String? etag, bool Function(String body) same) async {
    if ((etag ?? '').trim().isNotEmpty) return etag;
    final cur = await client.getResource(href);
    return cur != null && same(cur.body) ? cur.etag : null;
  }

  /// Те же время, название и место: [a] — записанное, [b] — прочитанное.
  static bool _sameEvent(String a, String b) {
    List<Object?> of(String ics) => [
          for (final e in ICalParser.parse(ics))
            (e.recurrenceId, e.start?.toUtc(), e.end?.toUtc(), (e.summary ?? '').trim(), (e.location ?? '').trim()),
        ];
    final x = of(a), y = of(b);
    return x.isNotEmpty && x.length == y.length && [for (var i = 0; i < x.length; i++) x[i] == y[i]].every((v) => v);
  }

  /// Удалить событие; вхождение серии — только его (EXDATE), не всю серию.
  ///
  /// Сервер не принял EXDATE (400) — отменённое вхождение (RECURRENCE-ID,
  /// STATUS:CANCELLED). Не принял и его, или календарь только для чтения —
  /// вхождение скрывается в приложении ([hide]): у дня рождения из контактов
  /// Google даты не меняются (2.7.1, журнал пользователя 22.11.2026 18:48:
  /// «Удаление события …#20261220: Сервер не принял изменение (HTTP 400)»),
  /// а у чужого календаря (праздники, общий только для чтения) прав нет.
  Future<void> deleteEvent(AccountModel account, String authorization, String modelId) async {
    final id = parseId(account.id, modelId);
    if (id == null) return;
    // Календарь только для чтения (права из PROPFIND): отказ сервера — не
    // ошибка, событие скрывается в приложении.
    final readOnly = (await DavStore.get(account.id, DavKind.event, id.uid))?.writable == false;
    Future<void> hideReadOnly() async {
      await hide(account.id, modelId);
      AppLogger.info('CalDAV: событие календаря только для чтения скрыто в приложении');
    }

    if (id.day != null) {
      try {
        await _modify(account, authorization, id.uid, (ics, _) {
          final orig = _originalStart(ics, id.day!);
          if (orig == null) return ics;
          final allDay = ICalParser.parse(ics).where((x) => x.recurrenceId == null).firstOrNull?.isAllDay ?? false;
          return ICalPatch.addExdate(ics, orig, allDay: allDay);
        });
      } on DavRefused catch (e) {
        if (readOnly && (e.status == 401 || e.status == 403)) return await hideReadOnly();
        if (e.status != 400) rethrow;
        AppLogger.info('CalDAV: сервер не принял исключение даты (HTTP 400) — отменённое вхождение');
        try {
          await _modify(account, authorization, id.uid, (ics, _) {
            final orig = _originalStart(ics, id.day!);
            final master = ICalParser.parse(ics).where((x) => x.recurrenceId == null).firstOrNull;
            if (orig == null || master == null || master.start == null) return ics;
            final len = master.end == null ? Duration(days: master.isAllDay ? 1 : 0) : master.end!.difference(master.start!);
            return ICalPatch.cancelOccurrence(ics,
                uid: id.uid,
                originalStart: orig,
                end: orig.add(len),
                allDay: master.isAllDay,
                summary: master.summary ?? '');
          });
        } on DavRefused catch (e2) {
          if (e2.status != 400 && e2.status != 403) rethrow;
          await hide(account.id, modelId);
          AppLogger.info('CalDAV: даты события на сервере не меняются (HTTP ${e2.status}, например день рождения '
              'из контактов Google) — вхождение ${id.day} скрыто в приложении');
        }
      }
      return;
    }
    final res = await _resOf(account, authorization, id.uid);
    if (res == null) return; // на сервере уже нет
    final client = _client(account, authorization);
    try {
      final st = await _deleteSeen(client, account.id, res, 'Событие обновлено с сервера: проверьте его и удалите ещё раз');
      if (readOnly && (st == 401 || st == 403)) return await hideReadOnly();
      if (st != 404 && (st < 200 || st >= 300)) {
        throw Exception(client.denied
            ? 'Нет прав на изменение этого календаря'
            : 'Сервер не удалил событие (HTTP $st)');
      }
      await DavStore.remove(account.id, DavKind.event, id.uid);
    } finally {
      client.dispose();
    }
  }

  // Скрытые в приложении события и вхождения (id модели): сервер их не
  // меняет — при следующих синхронизациях они не возвращаются.
  static String _hiddenKey(String accountId) => 'dav_hidden_$accountId';

  /// Не больше стольких скрытых — старые забываются.
  static const _maxHidden = 300;

  static Future<Set<String>> hiddenIds(String accountId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return {...?prefs.getStringList(_hiddenKey(accountId))};
    } catch (_) {
      return {};
    }
  }

  /// Скрыть событие (id без «#день» — все вхождения) или вхождение.
  static Future<void> hide(String accountId, String modelId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final list = [...?prefs.getStringList(_hiddenKey(accountId))]
        ..remove(modelId)
        ..add(modelId);
      await prefs.setStringList(
          _hiddenKey(accountId), list.length > _maxHidden ? list.sublist(list.length - _maxHidden) : list);
    } catch (_) {}
  }

  /// Скрыто ли событие [id] ([hidden] — из [hiddenIds]).
  static bool isHidden(Set<String> hidden, String id) {
    if (hidden.isEmpty) return false;
    if (hidden.contains(id)) return true;
    final hash = id.lastIndexOf('#');
    return hash > 0 && hidden.contains(id.substring(0, hash));
  }

  Future<List<ContactModel>> fetchContacts(AccountModel account, String authorization) async =>
      (await fetchContactsResult(account, authorization)).contacts;

  /// Контакты всех адресных книг. [ok] = false — не все книги прочитались
  /// (тогда пропавшие контакты локально не удаляются).
  ///
  /// [allowSkip] — локально контакты уже есть: если метки изменений всех
  /// адресных книг (getctag / sync-token) совпали с прошлой полной выгрузкой,
  /// карточки не скачиваются (`unchanged` = true). Раньше каждая
  /// синхронизация выгружала всю книгу — сотни карточек с фото.
  ///
  /// commit — как у [fetchEventsResult].
  Future<({List<ContactModel> contacts, bool ok, bool unchanged, Commit commit})> fetchContactsResult(
      AccountModel account, String authorization, {bool allowSkip = false}) async {
    const none = (contacts: <ContactModel>[], ok: false, unchanged: false, commit: _nothing);
    final provider = providerFor(account, MailService.contacts);
    final ep = provider == null ? null : _contactsEndpoints(provider, account);
    if (ep == null) return none;
    if (AccountServices.paused(account.id, MailService.contacts)) return none;
    final client = _client(account, authorization, contacts: true);
    try {
      final cached = _books[account.id];
      var all = cached != null && cached.isNotEmpty && !_discoveryStale('${account.id}:card')
          ? cached
          : await client.discoverBooks(ep.start, fallback: ep.fallback);
      if (client.undiscovered) {
        if (allowSkip && client.unreachable) {
          AppLogger.info('CardDAV $provider: сервер не ответил — выгрузка отложена до следующей проверки');
          return (contacts: const <ContactModel>[], ok: false, unchanged: true, commit: _nothing);
        }
        if (cached != null && cached.isNotEmpty) all = cached;
      } else if (!identical(all, cached) && all.isNotEmpty && !client.denied) {
        _discoveredAt['${account.id}:card'] = DateTime.now();
      }
      // Справочник организации на телефон не выгружается: по нему ищет сервер
      // ([searchDirectory]).
      final books = all.where((b) => !b.directory).toList();
      // Метки изменений книг. Полная выгрузка всё равно раз в 12 часов —
      // на случай сервера, который метку не обновляет.
      final tags = <String>[];
      for (final b in books) {
        // Нет общей метки у книги — отпечаток по меткам карточек (2.7.16).
        final t = await client.collectionTag(b.url) ?? (client.unreachable ? null : await client.etagFingerprint(b.url));
        if (t == null) {
          tags.clear();
          break;
        }
        tags.add('${b.url}=$t');
      }
      // Сервер не ответил даже на короткий запрос метки (журнал владельца
      // 05.12.2026: www.googleapis.com временами молчал по 25 с — тогда
      // список карточек ждал ещё 25 с, а если отвечал, выгружалась вся книга,
      // 454 карточки, хотя ничего не менялось; синхронизация Gmail шла
      // 50–120 с). Контакты в телефоне есть — выгрузка до следующей проверки.
      if (allowSkip && tags.isEmpty && books.isNotEmpty && client.unreachable) {
        AppLogger.info('CardDAV $provider: сервер не ответил — выгрузка отложена до следующей проверки');
        return (contacts: const <ContactModel>[], ok: false, unchanged: true, commit: _nothing);
      }
      final tagLine = tags.isEmpty ? null : tags.join('\n');
      if (allowSkip && tagLine != null && !client.denied) {
        final prev = await DavStore.cursor(account.id, DavStore.contactsScope);
        if (prev != null &&
            prev.tag == tagLine &&
            DateTime.now().difference(prev.at) < const Duration(hours: 12)) {
          _books[account.id] = books;
          AppLogger.info('CardDAV $provider: адресные книги без изменений — выгрузка пропущена');
          return (contacts: const <ContactModel>[], ok: false, unchanged: true, commit: _nothing);
        }
      }
      final out = <ContactModel>[];
      final seen = <String>{};
      final res = <String, DavRes>{};
      var ok = !client.denied && !client.undiscovered;
      for (final book in books) {
        final items = await client.reportAddressItems(book.url);
        if (items == null) {
          ok = false;
          continue;
        }
        if (client.partial) ok = false;
        for (final item in items) {
          for (final vc in VCardParser.parse(item.data)) {
            final key = _contactKey(vc);
            if (key.isEmpty || !seen.add(key)) continue;
            out.add(_contactOf(account, key, vc));
            if (item.href.isNotEmpty) {
              res[key] = (
                href: item.href, etag: item.etag, writable: book.writable, print: fieldPrint(contactFields(out.last)));
            }
          }
        }
      }
      if (!client.undiscovered) _books[account.id] = books;
      if (ok || res.isNotEmpty) await DavStore.saveFetched(account.id, DavKind.contact, res, all: ok);
      await _noteResult(account.id, MailService.contacts, client, out.isEmpty);
      AppLogger.info('CardDAV $provider: адресных книг ${books.length}, контактов ${out.length}'
          '${client.denied ? ', отказ в доступе (401/403)' : ''}');
      return (
        contacts: out,
        ok: ok && books.isNotEmpty,
        unchanged: false,
        commit: _mark(account.id, DavStore.contactsScope, ok && books.isNotEmpty ? tagLine : null),
      );
    } finally {
      client.dispose();
    }
  }

  static Future<void> _nothing() async {}

  // ── Занятость (RFC 6638) ──

  static final Map<String, ({String outbox, String? me, DateTime until})> _scheduling = {};

  /// Может ли сервер календаря назвать занятость коллег: только свой сервер
  /// организации. Уже ответил, что не умеет, — нет.
  static bool mayFreeBusy(AccountModel a) {
    if (providerFor(a, MailService.calendar) != 'custom' || AccountServices.paused(a.id, MailService.calendar)) return false;
    final s = _scheduling[a.id];
    return s == null || s.outbox.isNotEmpty || DateTime.now().isAfter(s.until);
  }

  /// Занятость [emails]: адрес строчными → статусы по интервалам, как у
  /// Exchange (0 — свободен, 1 — под вопросом, 2 — занят, 3 — нет на месте).
  /// О ком сервер не знает, в ответе нет.
  Future<Map<String, String>> freeBusy(
      AccountModel account, String authorization, List<String> emails, DateTime start, DateTime end,
      {int intervalMinutes = 30}) async {
    final ep = _calendarEndpoints('custom', account);
    if (emails.isEmpty || ep == null || !mayFreeBusy(account)) return const {};
    final client = _client(account, authorization);
    try {
      var s = _scheduling[account.id];
      if (s == null || DateTime.now().isAfter(s.until)) {
        final found = await client.scheduling(ep.start);
        if (found == null) return const {};
        s = (outbox: found.outbox, me: found.me, until: DateTime.now().add(_discoverEvery));
        _scheduling[account.id] = s;
      }
      if (s.outbox.isEmpty) return const {};
      final answer = await client.askFreeBusy(
          s.outbox, ICalFreeBusy.request(s.me ?? 'mailto:${account.email}', emails, start, end));
      return {
        for (final MapEntry(:key, :value) in (answer ?? const <String, String>{}).entries)
          key: ICalFreeBusy.statuses(value, start, end, intervalMinutes),
      };
    } finally {
      client.dispose();
    }
  }

  // ── Справочник организации ──

  /// Найденные справочники ящика: ищутся по первому запросу человека.
  static final Map<String, ({List<String> urls, DateTime until})> _directories = {};

  static List<String>? _knownDirectories(String accountId) {
    final d = _directories[accountId];
    return d == null || DateTime.now().isAfter(d.until) ? null : d.urls;
  }

  /// Может ли у ящика быть справочник сотрудников: только свой сервер
  /// организации. У личной почты (Google, Яндекс, iCloud) его не ищем.
  static bool hasDirectory(AccountModel a) =>
      providerFor(a, MailService.contacts) == 'custom' &&
      !AccountServices.paused(a.id, MailService.contacts) &&
      (_knownDirectories(a.id)?.isNotEmpty ?? true);

  /// Поиск коллег в справочнике (B2, I10): отбирает сервер, найденное на
  /// устройстве не хранится. Несколько слов — в любом порядке: серверу уходит
  /// самое длинное, остальные проверяются здесь.
  Future<List<ContactModel>> searchDirectory(AccountModel account, String authorization, String query,
      {int maxResults = 20}) async {
    final words = query.trim().toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    if (words.isEmpty || words.first.length < 3 || !hasDirectory(account)) return const [];
    final ep = _contactsEndpoints('custom', account);
    if (ep == null) return const [];
    final client = _client(account, authorization, contacts: true);
    try {
      var urls = _knownDirectories(account.id);
      if (urls == null) {
        final found = await client.discoverDirectories(ep.start, fallback: ep.fallback);
        urls = found ?? const [];
        // Сервер не ответил — спросить снова, но не на каждую букву.
        _directories[account.id] =
            (urls: urls, until: DateTime.now().add(found == null ? const Duration(minutes: 5) : _discoverEvery));
        if (found != null) AppLogger.info('CardDAV: справочников для поиска — ${urls.length}');
      }
      final out = <String, ContactModel>{};
      for (final url in urls) {
        // Слов несколько — с запасом: часть ответа отсеется.
        final cards = await client.searchCards(url, words.first, limit: words.length > 1 ? maxResults * 3 : maxResults);
        for (final vc in VCardParser.parse((cards ?? const []).join('\r\n'))) {
          final email = vc.email.trim();
          final key = email.toLowerCase();
          if (key.isEmpty || out.containsKey(key)) continue;
          // Сервер мог не понять условие и отдать лишнее.
          final hay = '${vc.displayName} ${vc.emails.join(' ')}'.toLowerCase();
          if (!words.every(hay.contains)) continue;
          out[key] = ContactModel(
            id: 'gal_${key.hashCode}',
            accountId: account.id,
            email: email,
            displayName: vc.displayName,
            firstName: vc.given,
            lastName: vc.family,
            middleName: vc.middle,
            jobTitle: vc.title,
            company: vc.org,
            phoneWork: vc.phoneWork,
            phoneMobile: vc.phoneMobile,
            isGroup: vc.isGroup,
          );
          if (out.length >= maxResults) return out.values.toList();
        }
      }
      return out.values.toList();
    } finally {
      client.dispose();
    }
  }

  static Commit _mark(String accountId, String scope, String? tag) =>
      tag == null ? _nothing : () => DavStore.saveCursor(accountId, scope, tag);

  /// Сбросить метки изменений — следующая синхронизация выгрузит календари и
  /// адресные книги целиком (ручное «Обновить»).
  static Future<void> invalidateTags(String accountId) async {
    // «Обновить» — и списки календарей/книг обнаружить заново.
    _discoveredAt.remove('$accountId:cal');
    _discoveredAt.remove('$accountId:card');
    await DavStore.clearCursors(accountId);
  }

  // ── Контакты: запись ──

  static final Map<String, List<DavBook>> _books = {};
  static String contactKey(ContactModel c) =>
      c.email.trim().isNotEmpty ? c.email.trim().toLowerCase() : c.displayName.toLowerCase();

  /// Ключ контакта: адрес, а без него — имя.
  static String _contactKey(VCardData vc) => (vc.email.trim().isNotEmpty ? vc.email.trim() : vc.displayName).toLowerCase();

  static ContactModel _contactOf(AccountModel account, String key, VCardData vc) => ContactModel(
      id: 'dav_${account.id}_$key',
      accountId: account.id,
      email: vc.email.trim(),
      additionalEmails: vc.emails.length > 1 ? vc.emails.sublist(1) : const [],
      displayName: vc.displayName,
      firstName: vc.given,
      lastName: vc.family,
      middleName: vc.middle,
      jobTitle: vc.title,
      company: vc.org,
      phoneWork: vc.phoneWork,
      phoneMobile: vc.phoneMobile,
      avatarUrl: vc.photo,
      source: ContactSource.personal,
      );

  /// Отпечаток карточки с сервера — сверить с тем, что видел человек.
  static String? _contactPrint(AccountModel account, String body) {
    final vc = VCardParser.parse(body).firstOrNull;
    return vc == null ? null : fieldPrint(contactFields(_contactOf(account, _contactKey(vc), vc)));
  }

  /// Поля карточки, которые пишет приложение, — в одном порядке для отпечатка и
  /// сверки с сервером ([mergeFields]).
  @visibleForTesting
  static List<String?> contactFields(ContactModel c) => [
        c.displayName, c.firstName, c.lastName, c.middleName, c.email, //
        c.phoneWork, c.phoneMobile, c.company, c.jobTitle,
      ];

  /// Можно ли записывать контакты: служба есть, и хоть одна из известных книг
  /// открыта для записи.
  static bool canWriteContacts(AccountModel account) {
    final books = _books[account.id];
    return hasContacts(account) && (books == null || books.isEmpty || books.any((b) => b.writable));
  }

  /// Создать или изменить контакт на сервере. Возвращает id, под которым он
  /// придёт при синхронизации (null — сервер не принял).
  /// [onConflict] — одно поле изменили и здесь, и на сервере.
  Future<String?> saveContact(AccountModel account, String authorization, ContactModel c,
      {OnConflict onConflict = OnConflict.mine}) async {
    final provider = providerFor(account, MailService.contacts);
    if (provider == null || !hasContacts(account)) return null;
    final prefix = idPrefix(account.id);
    final oldKey = c.id.startsWith(prefix) ? c.id.substring(prefix.length) : null;
    var res = oldKey == null ? null : await DavStore.get(account.id, DavKind.contact, oldKey);
    if (oldKey != null && res == null) {
      await fetchContacts(account, authorization);
      res = await DavStore.get(account.id, DavKind.contact, oldKey);
    }
    _mayWrite(res, 'Нет прав на изменение этой адресной книги');
    final href = res?.href;
    var newKey = contactKey(c);
    if (newKey.isEmpty) return null;
    final print = fieldPrint(contactFields(c));
    final client = _client(account, authorization, contacts: true);
    try {
      if (href != null) {
        for (var attempt = 0; attempt < 2; attempt++) {
          final cur = await client.getResource(href);
          if (cur == null) {
            if (client.gone) break; // удалён на сервере — создадим заново
            // Не прочитался (сеть, посторонний узел) — это не «удалён»:
            // новая карточка стала бы второй.
            throw Exception(client.denied
                ? 'Нет прав на изменение контактов'
                : 'Сервер не отдал контакт (HTTP ${client.lastStatus})');
          }
          // Чего человек не менял, а на сервере новое, — остаётся с сервера.
          final vc = VCardParser.parse(cur.body).firstOrNull;
          final mine = contactFields(c);
          final theirs = vc == null
              ? mine
              : <String?>[
                  vc.displayName, vc.given, vc.family, vc.middle, vc.email.trim(), //
                  vc.phoneWork, vc.phoneMobile, vc.org, vc.title,
                ];
          final known = _bareTag(res?.etag);
          final newer = known.isEmpty || known != _bareTag(cur.etag);
          final both = <int, String?>{};
          final f = mergeFields<String?>(res?.print, mine, theirs, (v) => v,
              conflict: !newer || onConflict == OnConflict.mine
                  ? null
                  : (i) => both[i] = theirs[i]);
          if (both.isNotEmpty && onConflict == OnConflict.ask) throw DavContactConflict(both);
          final name = f[0] ?? '', email = f[4] ?? '';
          if (name.isNotEmpty || email.isNotEmpty) {
            newKey = email.trim().isNotEmpty ? email.trim().toLowerCase() : name.toLowerCase();
          }
          final body = VCardWriter.patch(cur.body,
              displayName: name,
              firstName: f[1],
              lastName: f[2],
              middleName: f[3],
              email: email,
              phoneWork: f[5],
              phoneMobile: f[6],
              company: f[7],
              jobTitle: f[8]);
          final r = await client.putResource(href, body,
              ifMatch: cur.etag, contentType: 'text/vcard; charset=utf-8');
          if (r.status >= 200 && r.status < 300) {
            await DavStore.put(account.id, DavKind.contact, newKey,
                (href: href, etag: r.etag, writable: res?.writable, print: print), was: oldKey);
            return '$prefix$newKey';
          }
          if (r.status != 412) {
            throw Exception(client.denied
                ? 'Нет прав на изменение контактов'
                : 'Сервер не принял изменение контакта (HTTP ${r.status})');
          }
          if (attempt == 1) throw Exception('Контакт изменён на сервере, повторите');
        }
      }
      // Новый контакт — в первую адресную книгу, куда можно писать.
      var books = _books[account.id];
      if (books == null || books.isEmpty) {
        final ep = _contactsEndpoints(provider, account)!;
        books = await client.discoverBooks(ep.start, fallback: ep.fallback);
        if (!client.denied && !client.undiscovered) _books[account.id] = books;
      }
      final book = books.where((b) => b.writable).firstOrNull?.url;
      if (book == null) {
        AppLogger.warning('CardDAV $provider: нет адресной книги, куда можно писать');
        return null;
      }
      final uid = _newUid().replaceFirst('@ogneliss', '');
      final url = '${book.endsWith('/') ? book : '$book/'}$uid.vcf';
      final r = await client.putResource(
          url,
          VCardWriter.card(
            uid: uid,
            displayName: c.displayName,
            firstName: c.firstName,
            lastName: c.lastName,
            middleName: c.middleName,
            email: c.email,
            phoneWork: c.phoneWork,
            phoneMobile: c.phoneMobile,
            company: c.company,
            jobTitle: c.jobTitle,
          ),
          create: true,
          contentType: 'text/vcard; charset=utf-8');
      if (r.status < 200 || r.status >= 300) {
        AppLogger.warning('CardDAV $provider: контакт не создан (HTTP ${r.status})');
        return null;
      }
      await DavStore.put(account.id, DavKind.contact, newKey,
          (href: url, etag: r.etag, writable: true, print: print), was: oldKey);
      AppLogger.info('CardDAV $provider: контакт создан');
      return '$prefix$newKey';
    } finally {
      client.dispose();
    }
  }

  /// Удалить контакт на сервере.
  Future<void> deleteContact(AccountModel account, String authorization, String modelId) async {
    final prefix = idPrefix(account.id);
    if (!modelId.startsWith(prefix)) return;
    final key = modelId.substring(prefix.length);
    var res = await DavStore.get(account.id, DavKind.contact, key);
    if (res == null) {
      await fetchContacts(account, authorization);
      res = await DavStore.get(account.id, DavKind.contact, key);
    }
    if (res == null) return;
    _mayWrite(res, 'Нет прав на изменение этой адресной книги');
    final client = _client(account, authorization, contacts: true);
    try {
      final st = await _deleteSeen(
          client, account.id, res, 'Контакт обновлён с сервера: проверьте его и удалите ещё раз',
          print: (body) => _contactPrint(account, body));
      if (st != 404 && (st < 200 || st >= 300)) {
        throw Exception(client.denied
            ? 'Нет прав на изменение контактов'
            : 'Сервер не удалил контакт (HTTP $st)');
      }
      await DavStore.remove(account.id, DavKind.contact, key);
    } finally {
      client.dispose();
    }
  }

  // ── Задачи (VTODO): Яндекс, Mail.ru и другие серверы со списками дел ──
  // У Google задачи не в CalDAV (отдельный Tasks API) — там список дел не найдётся.

  /// Префикс id задач аккаунта.
  static String taskPrefix(String accountId) => 'davt_${accountId}_';

  static TaskPriority _taskPriority(int p) => p >= 1 && p <= 4
      ? TaskPriority.high
      : (p >= 6 ? TaskPriority.low : TaskPriority.normal);

  // «Важная» (звезда) — локальная отметка: в PRIORITY не пишется, иначе после
  // синхронизации задача становилась ещё и «высокой важности».
  static int _icalPriority(TaskModel t) => t.priority == TaskPriority.high || t.priority == TaskPriority.urgent
      ? 1
      : (t.priority == TaskPriority.low ? 9 : 5);

  static String _icalStatus(TaskModel t) => switch (t.status) {
        TaskStatus.completed => 'COMPLETED',
        TaskStatus.inProgress => 'IN-PROCESS',
        TaskStatus.cancelled => 'CANCELLED',
        TaskStatus.pending => 'NEEDS-ACTION',
      };

  static TaskStatus _taskStatus(VTodo v) => v.isDone
      ? TaskStatus.completed
      : switch (v.status) {
          'IN-PROCESS' => TaskStatus.inProgress,
          'CANCELLED' => TaskStatus.cancelled,
          _ => TaskStatus.pending,
        };

  static TaskModel _taskOf(AccountModel account, String uid, VTodo v) => TaskModel(
        id: '${taskPrefix(account.id)}$uid',
        accountId: account.id,
        title: v.summary ?? '(без названия)',
        description: v.description,
        status: _taskStatus(v),
        priority: _taskPriority(v.priority),
        createdAt: v.created ?? DateTime.now(),
        dueDate: v.due,
        completedAt: v.completed,
        reminderAt: v.reminderAt,
      );

  /// Отпечаток задачи с сервера — сверить с тем, что видел человек.
  static String? _taskPrint(AccountModel account, String uid, String body) {
    final v = ICalTodoParser.parse(body).where((x) => x.uid == uid).firstOrNull;
    return v == null ? null : fieldPrint(_taskFields(_taskOf(account, uid, v)));
  }

  /// Поля задачи, которые пишет приложение (см. [_contactFields]).
  static List<String> _taskFields(TaskModel t) {
    String at(DateTime? d) => d == null ? '' : '${d.millisecondsSinceEpoch ~/ 60000}';
    return [t.title, t.description ?? '', at(t.dueDate), _icalStatus(t), '${_icalPriority(t)}', at(t.reminderAt)];
  }

  /// Есть ли у аккаунта списки дел (по последнему обнаружению календарей).
  static bool? hasTodoLists(String accountId) {
    final c = _calendars[accountId];
    return c?.any((x) => x.todos);
  }

  /// Задачи всех списков дел. [ok] = false — не все списки прочитались.
  Future<({List<TaskModel> tasks, bool ok})> fetchTasks(AccountModel account, String authorization) async {
    final provider = providerFor(account, MailService.calendar);
    if (provider == null || provider == 'google' || AccountServices.paused(account.id, MailService.calendar)) {
      return (tasks: const <TaskModel>[], ok: false);
    }
    final client = _client(account, authorization);
    try {
      final lists = (await _calendarsOf(account, client)).where((c) => c.todos).toList();
      if (lists.isEmpty) return (tasks: const <TaskModel>[], ok: false);
      final out = <TaskModel>[];
      final res = <String, DavRes>{};
      var ok = true;
      for (final list in lists) {
        final items = await client.reportCalendarItems(list.url, component: 'VTODO');
        if (items == null) {
          ok = false;
          continue;
        }
        if (client.partial) ok = false;
        for (final it in items) {
          for (final v in ICalTodoParser.parse(it.data)) {
            final uid = v.uid;
            if (uid == null || uid.isEmpty) continue;
            final t = _taskOf(account, uid, v);
            out.add(t);
            if (it.href.isNotEmpty) {
              res[uid] = (href: it.href, etag: it.etag, writable: list.writable, print: fieldPrint(_taskFields(t)));
            }
          }
        }
      }
      if (ok || res.isNotEmpty) await DavStore.saveFetched(account.id, DavKind.task, res, all: ok);
      AppLogger.info('CalDAV $provider: списков дел ${lists.length}, задач ${out.length}');
      return (tasks: out, ok: ok);
    } finally {
      client.dispose();
    }
  }

  /// Создать или изменить задачу. Возвращает id задачи на сервере (null —
  /// у аккаунта нет списка дел или сервер не принял).
  Future<String?> saveTask(AccountModel account, String authorization, TaskModel t) async {
    final provider = providerFor(account, MailService.calendar);
    if (provider == null || provider == 'google') return null;
    final prefix = taskPrefix(account.id);
    final uid0 = t.id.startsWith(prefix) ? t.id.substring(prefix.length) : null;
    if (uid0 != null) {
      var res = await DavStore.get(account.id, DavKind.task, uid0);
      if (res == null) {
        await fetchTasks(account, authorization);
        res = await DavStore.get(account.id, DavKind.task, uid0);
      }
      return _saveExistingTask(account, authorization, t, uid0, res);
    }
    final client = _client(account, authorization);
    try {
      final lists = (await _calendarsOf(account, client)).where((c) => c.todos).toList();
      final target = lists.where((c) => c.writable).firstOrNull;
      if (target == null) return null; // писать некуда — задача остаётся на телефоне
      final uid = _newUid();
      final url = '${target.url.endsWith('/') ? target.url : '${target.url}/'}${Uri.encodeComponent(uid)}.ics';
      final r = await client.putResource(
          url,
          ICalTodoWriter.todo(
            uid: uid,
            summary: t.title,
            description: t.description,
            due: t.dueDate,
            status: _icalStatus(t),
            priority: _icalPriority(t),
            reminderAt: t.reminderAt,
          ),
          create: true);
      if (r.status < 200 || r.status >= 300) {
        AppLogger.warning('CalDAV $provider: задача не создана (HTTP ${r.status})');
        return null;
      }
      await DavStore.put(account.id, DavKind.task, uid,
          (href: url, etag: r.etag, writable: true, print: fieldPrint(_taskFields(t))));
      return '$prefix$uid';
    } finally {
      client.dispose();
    }
  }

  Future<String?> _saveExistingTask(AccountModel account, String authorization, TaskModel t, String uid,
      DavRes? res) async {
    if (res == null) return null; // на сервере задачи уже нет
    _mayWrite(res, 'Нет прав на изменение этого списка дел');
    final href = res.href, seen = res.print;
    final client = _client(account, authorization);
    try {
      for (var attempt = 0; attempt < 2; attempt++) {
        final cur = await client.getResource(href);
        if (cur == null) return null;
        // Чего человек не менял, а на сервере новое, — остаётся с сервера.
        final v = ICalTodoParser.parse(cur.body).where((v) => v.uid == uid).firstOrNull;
        final now = v == null ? t : _taskOf(account, uid, v);
        final mine = _taskFields(t), theirs = _taskFields(now);
        final from = mergeFields<(TaskModel, String)>(
            seen, [for (final f in mine) (t, f)], [for (final f in theirs) (now, f)], (x) => x.$2);
        final body = ICalTodoWriter.patch(cur.body,
            summary: from[0].$1.title,
            description: from[1].$1.description,
            due: from[2].$1.dueDate,
            status: _icalStatus(from[3].$1),
            priority: _icalPriority(from[4].$1),
            reminderAt: from[5].$1.reminderAt);
        final r = await client.putResource(href, body, ifMatch: cur.etag);
        if (r.status >= 200 && r.status < 300) {
          await DavStore.put(account.id, DavKind.task, uid,
              (href: href, etag: r.etag, writable: res.writable, print: fieldPrint(_taskFields(t))));
          return t.id;
        }
        if (r.status != 412) {
          throw Exception(client.denied
              ? 'Нет прав на изменение списка дел'
              : 'Сервер не принял изменение задачи (HTTP ${r.status})');
        }
      }
      throw Exception('Задача изменена на сервере, повторите');
    } finally {
      client.dispose();
    }
  }

  /// Удалить задачу на сервере.
  Future<void> deleteTask(AccountModel account, String authorization, String modelId) async {
    final prefix = taskPrefix(account.id);
    if (!modelId.startsWith(prefix)) return;
    final uid = modelId.substring(prefix.length);
    final res = await DavStore.get(account.id, DavKind.task, uid);
    if (res == null) return;
    _mayWrite(res, 'Нет прав на изменение этого списка дел');
    final client = _client(account, authorization);
    try {
      final st = await _deleteSeen(
          client, account.id, res, 'Задача обновлена с сервера: проверьте её и удалите ещё раз',
          print: (body) => _taskPrint(account, uid, body));
      if (st != 404 && (st < 200 || st >= 300)) {
        throw Exception('Сервер не удалил задачу (HTTP $st)');
      }
      await DavStore.remove(account.id, DavKind.task, uid);
    } finally {
      client.dispose();
    }
  }
}

/// Сервер отказал в изменении ресурса: [status] — код ответа HTTP.
class DavRefused implements Exception {
  final int status;
  final String message;

  /// Причина словами сервера, если он её написал.
  final String? reason;
  const DavRefused(this.status, this.message, {this.reason});

  @override
  String toString() => 'Exception: $message';
}

/// Запись на сервере изменилась после того, как её видел человек.
class DavChanged implements Exception {
  final String message;
  const DavChanged(this.message);

  @override
  String toString() => 'Exception: $message';
}

// Правка записи, которую одновременно изменил кто-то ещё (ревью 30.12.2026,
// пункт 7): три версии — какую видел человек, что он сохранил и что сейчас на
// сервере. Чего человек не менял, остаётся как на сервере; одно и то же поле
// изменили оба — у события и у контакта из редактора спрашиваем
// ([DavEventConflict], [DavContactConflict]), у задачи и у правок из очереди
// (сохраняются без экрана) остаётся правка человека.

import '../../../data/models/calendar_event_model.dart';

/// Что могли изменить оба.
enum EventPart { title, time, location, description }

/// Контакт: одни и те же поля изменили и здесь, и на сервере — на сервер ничего
/// не записано. [fields] — номер поля (порядок DavPimService.contactFields) и
/// что там сейчас.
class DavContactConflict implements Exception {
  final Map<int, String?> fields;
  const DavContactConflict(this.fields);
}

/// Что делать, когда одно поле изменили оба: оставить мою правку (очередь без
/// человека), взять с сервера или спросить ([DavContactConflict]).
enum OnConflict { mine, theirs, ask }

/// Событие изменили и здесь, и на сервере — одно и то же поле.
class DavEventConflict implements Exception {
  /// Версия на сервере.
  final CalendarEventModel server;

  /// Что записать, если человек оставит свою правку ([mine]) или версию сервера
  /// ([theirs]) в спорных полях; остальные его правки — в обеих. Записывать с
  /// seen = [server].
  final CalendarEventModel mine, theirs;

  /// Спорные поля.
  final Set<EventPart> parts;
  const DavEventConflict({required this.server, required this.mine, required this.theirs, required this.parts});

  @override
  String toString() => 'Exception: Событие изменено на сервере, повторите';
}

String _text(String? s) => (s ?? '').replaceAll('\r\n', '\n').trim();

/// Место события; пусто — ссылка на встречу (так пишется в LOCATION).
String _place(CalendarEventModel e) => _text(e.location).isNotEmpty ? _text(e.location) : _text(e.onlineMeetingUrl);

bool _sameTime(CalendarEventModel a, CalendarEventModel b) =>
    a.isAllDay == b.isAllDay && a.startTime.isAtSameMomentAs(b.startTime) && a.endTime.isAtSameMomentAs(b.endTime);

bool _sameReminders(CalendarEventModel a, CalendarEventModel b) {
  Set<int> m(CalendarEventModel e) => {for (final r in e.reminders) r.minutesBefore};
  final x = m(a), y = m(b);
  return x.length == y.length && x.containsAll(y);
}

/// Правка [mine] поверх [server]: неизменённое относительно [seen] — с
/// сервера. [conflicts] — поля, которые изменили оба и по-разному;
/// [conflictsToServer] — в них берётся версия сервера.
({CalendarEventModel event, Set<EventPart> conflicts}) mergeEvent(
    {required CalendarEventModel seen,
    required CalendarEventModel mine,
    required CalendarEventModel server,
    bool conflictsToServer = false}) {
  final conflicts = <EventPart>{};
  // true — брать с сервера.
  bool theirs(EventPart part, bool Function(CalendarEventModel a, CalendarEventModel b) same) {
    if (same(mine, seen)) return true;
    if (same(server, seen) || same(server, mine)) return false;
    conflicts.add(part);
    return conflictsToServer;
  }

  final title = theirs(EventPart.title, (a, b) => _text(a.title) == _text(b.title));
  final time = theirs(EventPart.time, _sameTime);
  final place = theirs(EventPart.location, (a, b) => _place(a) == _place(b));
  final text = theirs(EventPart.description, (a, b) => _text(a.description) == _text(b.description));
  final event = CalendarEventModel(
    id: mine.id,
    accountId: mine.accountId,
    calendarId: mine.calendarId,
    title: title ? server.title : mine.title,
    description: text ? server.description : mine.description,
    location: place ? server.location : mine.location,
    onlineMeetingUrl: place ? server.onlineMeetingUrl : mine.onlineMeetingUrl,
    startTime: time ? server.startTime : mine.startTime,
    endTime: time ? server.endTime : mine.endTime,
    isAllDay: time ? server.isAllDay : mine.isAllDay,
    attendees: mine.attendees,
    organizerEmail: mine.organizerEmail,
    recurrence: mine.recurrence,
    isPrivate: mine.isPrivate,
    showAs: mine.showAs,
    colorValue: mine.colorValue,
    reminders: _sameReminders(mine, seen) ? server.reminders : mine.reminders,
    isCancelled: mine.isCancelled,
    createdAt: mine.createdAt,
    priority: mine.priority,
    linkedEmailId: mine.linkedEmailId,
    responseRequested: mine.responseRequested,
    allowNewTimeProposal: mine.allowNewTimeProposal,
    descriptionHtml: mine.descriptionHtml,
    attachments: mine.attachments,
  );
  return (event: event, conflicts: conflicts);
}

String _hash(String? s) {
  var h = 0x811c9dc5;
  for (final c in _text(s).codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(36);
}

/// Отпечаток полей записи, как её видит человек: хранится рядом с адресом
/// ресурса вместо самих данных.
String fieldPrint(List<String?> fields) => fields.map(_hash).join('.');

/// Значения для записи: поле, которое человек не менял с отпечатка [seen], а на
/// сервере оно новое, — с сервера; остальные — [mine]. Отпечатка нет — [mine].
/// [conflict] — поле изменили оба и по-разному: вернуть, чьё значение писать.
List<T> mergeFields<T>(String? seen, List<T> mine, List<T> server, String? Function(T) text,
    {T Function(int i)? conflict}) {
  final was = seen?.split('.') ?? const [];
  if (was.length != mine.length || server.length != mine.length) return mine;
  return [
    for (var i = 0; i < mine.length; i++)
      _hash(text(mine[i])) == was[i]
          ? server[i]
          : conflict != null && _hash(text(server[i])) != was[i] && _hash(text(server[i])) != _hash(text(mine[i]))
              ? conflict(i)
              : mine[i],
  ];
}

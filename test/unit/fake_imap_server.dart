// test/unit/fake_imap_server.dart
// Поддельный IMAP-сервер для тестов (1.9.x, просьба владельца 31.10.2026):
// по локальному сокету, как сервер «как Яндекс» в
// smtp_yandex_xoauth2_test.dart. Умеет ровно то, что нужно синхронизации
// и push: LOGIN, CAPABILITY, ENABLE, LIST, SELECT (CONDSTORE, QRESYNC),
// FETCH / UID FETCH (CHANGEDSINCE), UID SEARCH (ESEARCH, HEADER Message-ID, SUBJECT),
// APPEND, IDLE, NOTIFY, UID MOVE (с COPYUID) и UID EXPUNGE.
// «Чёрная дыра» (2.7.16): соединение принято, но ни приветствия, ни ответов
// ([blackhole]); соединения замолкают посреди работы ([deafen]) — так
// выглядят белые списки и забывчивый NAT оператора.
// Возможности — строкой CAPABILITY, как у настоящего сервера.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

class FakeMessage {
  FakeMessage(this.uid, this.subject, this.flags, this.modSeq, {String? messageId})
      : messageId = messageId ?? '<$uid@example.com>';
  final int uid;
  final String subject;

  /// Время прихода на сервер (INTERNALDATE, «26-Oct-2026 13:05:00 +0300»);
  /// null — сервер его не сообщает.
  String? internalDate;

  /// Message-ID письма (у добавленных APPEND — из заголовка).
  final String messageId;

  /// Имя до «@» в скрытой копии (example.com).
  String? bcc;
  Set<String> flags;
  int modSeq;

  /// Письмо уже получило UID, но серверу «не видно» (как у Яндекса
  /// 10.11.2026): нет ни в числе писем, ни в ответах FETCH и SEARCH.
  bool hidden = false;

  /// Ответ на BODYSTRUCTURE (без слова BODYSTRUCTURE), как у настоящего
  /// сервера; null — письмо из одной текстовой части.
  String? bodyStructure;

  /// Письмо целиком (ответ на BODY[] / BODY.PEEK[] — литералом); null —
  /// сервер BODY[] не отдаёт.
  String? raw;

  /// Текст письма, добавленного APPEND (для проверки заголовков).
  String? appended;
}

class FakeMailbox {
  FakeMailbox(this.name, {this.uidValidity = 1000, this.listFlags = ''});
  final String name;

  /// Признаки папки в ответе LIST (например, «\Sent»).
  final String listFlags;
  int uidValidity;
  int uidNext = 1;
  int highestModSeq = 1;
  final messages = <FakeMessage>[];

  /// UIDNEXT в ответе на SELECT, если сервер его не обновляет (отстал).
  int? reportedUidNext;

  /// UID, которые сервер пропускает в ответе с заголовками на запрос
  /// диапазона (отдельным запросом по одному UID — отдаёт).
  final skipInRange = <int>{};

  /// Права ящика на папку (ответ MYRIGHTS); null — все.
  String? rights;

  /// Письма, которые сервер показывает.
  List<FakeMessage> get visible => [for (final m in messages) if (!m.hidden) m];

  /// UID → MODSEQ удаления (для VANISHED).
  final expunged = <int, int>{};

  FakeMessage add(String subject, {Set<String>? flags, String? messageId}) {
    final m = FakeMessage(uidNext++, subject, {...?flags}, ++highestModSeq, messageId: messageId);
    messages.add(m);
    return m;
  }

  void setFlags(int uid, Set<String> flags) {
    final m = messages.firstWhere((m) => m.uid == uid);
    m.flags = {...flags};
    m.modSeq = ++highestModSeq;
  }

  void expunge(int uid) {
    messages.removeWhere((m) => m.uid == uid);
    expunged[uid] = ++highestModSeq;
  }
}

class FakeImapServer {
  FakeImapServer({
    this.caps = 'IMAP4rev1 IDLE',
    this.greetingCaps = 'IMAP4rev1 LITERAL+ AUTH=PLAIN',
    this.capsAtLogin = false,
  });

  /// Возможности после входа (ответ на CAPABILITY).
  String caps;

  /// Возможности в приветствии (до входа).
  final String greetingCaps;

  /// Присылать полный список возможностей в ответе на вход.
  final bool capsAtLogin;

  final boxes = <String, FakeMailbox>{};

  /// Команды клиента без метки, по порядку.
  final commands = <String>[];

  /// На команду, содержащую одну из строк, — BAD (сбой сервера).
  final failOn = <String>{};

  /// На команду, содержащую одну из строк, — молчание: ответ не приходит
  /// (связь встала посреди скачивания).
  final hangOn = <String>{};

  /// То же, но один раз: первая такая команда остаётся без ответа, следующие —
  /// как обычно (ответ на вход потерялся на мобильном интернете).
  final hangOnceOn = <String>{};

  /// Сколько соединений было открыто.
  int get connectionCount => _conns.length;

  /// Отклонять NOTIFY SET (NO [BADEVENT]).
  bool rejectNotify = false;

  /// Новые соединения — «чёрная дыра»: приняты, но сервер молчит.
  bool blackhole = false;

  /// Открытые соединения замолкают: команды без ответа, события IDLE не
  /// приходят, сокет «жив» (оператор забыл соединение, пакеты пропадают).
  void deafen() {
    for (final c in _conns) {
      c.deaf = true;
    }
  }

  /// Соединения, которые клиент ещё не закрыл.
  int get openConnections => _conns.where((c) => !c.closed).length;

  /// Ответ PERMANENTFLAGS на SELECT; null — строки нет. С «\*» сервер
  /// хранит свои ключевые слова ($OgnControl, $OgnLater).
  String? permanentFlags;

  /// Строки без метки в ответ на NOTIFY SET — до OK (NOTIFY подразумевает NOOP).
  final beforeNotifyOk = <String>[];

  ServerSocket? _server;
  final _conns = <_Conn>[];

  int get port => _server!.port;

  bool get _modSeq => caps.split(' ').any((c) => c == 'CONDSTORE' || c == 'QRESYNC');

  FakeMailbox box(String name, {int uidValidity = 1000, String listFlags = ''}) =>
      boxes[name] = FakeMailbox(name, uidValidity: uidValidity, listFlags: listFlags);

  Future<void> start() async {
    final server = _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((s) => _conns.add(_Conn(this, s)..start()));
  }

  Future<void> close() async {
    for (final c in _conns) {
      c.socket.destroy();
    }
    await _server?.close();
  }

  /// Строка без метки соединениям, ждущим в IDLE (EXISTS, STATUS по NOTIFY).
  void pushToIdle(String line) {
    for (final c in _conns) {
      if (c.idleTag != null) c.write(line);
    }
  }

  bool get anyIdle => _conns.any((c) => c.idleTag != null && !c.deaf);

  /// Закрыть соединения, ждущие в IDLE (сервер Яндекса закрывает их сам).
  void dropIdle() {
    for (final c in _conns.where((c) => c.idleTag != null)) {
      c.idleTag = null;
      c.socket.destroy();
    }
  }

  Future<void> waitIdle() => waitFor(() => anyIdle);
}

/// Подождать условия (не дольше 5 с).
Future<void> waitFor(bool Function() ok, {Duration limit = const Duration(seconds: 5)}) async {
  final until = DateTime.now().add(limit);
  while (!ok()) {
    if (DateTime.now().isAfter(until)) throw TimeoutException('условие не выполнилось', limit);
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

class _Conn {
  _Conn(this.srv, this.socket);
  final FakeImapServer srv;
  final Socket socket;
  final _bytes = <int>[];

  /// APPEND ждёт текст письма: метка, папка, признаки и число байт.
  ({String tag, FakeMailbox box, Set<String> flags, int size})? _append;
  FakeMailbox? _selected;
  var _condStore = false;
  var _qresync = false;
  String? idleTag;

  /// Молчит (см. [FakeImapServer.deafen], [FakeImapServer.blackhole]).
  bool deaf = false;

  /// Клиент закрыл соединение.
  bool closed = false;

  void write(String s) {
    if (deaf) return;
    try {
      socket.write('$s\r\n');
    } catch (_) {}
  }

  void _ok(String tag, [String text = 'completed']) => write('$tag OK $text');

  void start() {
    deaf = srv.blackhole;
    write('* OK [CAPABILITY ${srv.greetingCaps}] Fake IMAP ready');
    socket.listen((data) {
      _bytes.addAll(data);
      while (true) {
        final a = _append;
        if (a != null) {
          // Текст письма (литерал) и перевод строки после него.
          if (_bytes.length < a.size + 2) break;
          final text = utf8.decode(_bytes.sublist(0, a.size), allowMalformed: true);
          _bytes.removeRange(0, a.size + 2);
          _append = null;
          String? header(String name) =>
              RegExp('^$name:\\s*(.*)\$', multiLine: true, caseSensitive: false).firstMatch(text)?.group(1)?.trim();
          final m = a.box.add(header('Subject') ?? '', flags: a.flags, messageId: header('Message-ID'))
            ..appended = text;
          _ok(a.tag, '[APPENDUID ${a.box.uidValidity} ${m.uid}] APPEND completed');
          continue;
        }
        var i = -1;
        for (var k = 0; k + 1 < _bytes.length; k++) {
          if (_bytes[k] == 13 && _bytes[k + 1] == 10) {
            i = k;
            break;
          }
        }
        if (i < 0) break;
        final line = utf8.decode(_bytes.sublist(0, i), allowMalformed: true);
        _bytes.removeRange(0, i + 2);
        _handle(line);
      }
    }, onError: (_) {}, onDone: () => closed = true);
  }

  void _handle(String line) {
    if (deaf) return;
    final tag0 = idleTag;
    if (tag0 != null) {
      if (line.toUpperCase() == 'DONE') {
        idleTag = null;
        _ok(tag0, 'IDLE terminated');
      }
      return;
    }
    final sp = line.indexOf(' ');
    if (sp < 0) return;
    final tag = line.substring(0, sp);
    final cmd = line.substring(sp + 1);
    srv.commands.add(cmd);
    if (srv.failOn.any(cmd.contains)) {
      write('$tag BAD injected failure');
      return;
    }
    if (srv.hangOn.any(cmd.contains)) return;
    final once = srv.hangOnceOn.where(cmd.contains).firstOrNull;
    if (once != null) {
      srv.hangOnceOn.remove(once);
      return;
    }
    final upper = cmd.toUpperCase();
    if (upper == 'CAPABILITY') {
      write('* CAPABILITY ${srv.caps}');
      _ok(tag);
    } else if (upper.startsWith('LOGIN ')) {
      if (srv.capsAtLogin) write('* CAPABILITY ${srv.caps}');
      _ok(tag, 'Logged in');
    } else if (upper.startsWith('ENABLE ')) {
      final have = srv.caps.toUpperCase().split(' ');
      final on = [
        for (final w in cmd.substring(7).toUpperCase().split(' '))
          if (have.contains(w)) w,
      ];
      if (on.contains('QRESYNC')) _qresync = _condStore = true;
      write(on.isEmpty ? '* ENABLED' : '* ENABLED ${on.join(' ')}');
      _ok(tag);
    } else if (upper.startsWith('LIST ')) {
      for (final b in srv.boxes.values) {
        write('* LIST (${b.listFlags}) "/" "${b.name}"');
      }
      _ok(tag);
    } else if (upper.startsWith('APPEND ')) {
      // APPEND Папка (\Seen) {N} — затем текст письма после «+».
      final m = RegExp(r'^APPEND (?:"([^"]*)"|(\S+))(?: \(([^)]*)\))? \{(\d+)\}$', caseSensitive: false)
          .firstMatch(cmd);
      final b = m == null ? null : srv.boxes[m.group(1) ?? m.group(2)];
      if (b == null) {
        write('$tag NO [TRYCREATE] no such mailbox');
      } else {
        _append = (
          tag: tag,
          box: b,
          flags: {...(m!.group(3) ?? '').split(' ').where((f) => f.isNotEmpty)},
          size: int.parse(m.group(4)!),
        );
        write('+ Ready for literal data');
      }
    } else if (upper.startsWith('SELECT ')) {
      _select(tag, cmd);
    } else if (upper.startsWith('UID FETCH ')) {
      _fetch(tag, cmd.substring('UID FETCH '.length), uid: true);
    } else if (upper.startsWith('FETCH ')) {
      _fetch(tag, cmd.substring('FETCH '.length), uid: false);
    } else if (upper.startsWith('UID STORE ')) {
      // UID STORE 7 +FLAGS.SILENT ($OgnControl) — один UID.
      final m = RegExp(r'^UID STORE (\d+) ([+-])FLAGS(?:\.SILENT)? \(([^)]*)\)$', caseSensitive: false).firstMatch(cmd);
      final b = _selected;
      final msg = m == null || b == null ? null : b.messages.where((x) => x.uid == int.parse(m.group(1)!)).firstOrNull;
      if (msg != null) {
        final fl = m!.group(3)!.split(' ').where((f) => f.isNotEmpty);
        if (m.group(2) == '+') {
          msg.flags.addAll(fl);
        } else {
          msg.flags.removeAll(fl);
        }
        msg.modSeq++;
      }
      _ok(tag);
    } else if (upper.startsWith('MYRIGHTS ')) {
      final name = RegExp(r'"(.*)"$').firstMatch(cmd)?.group(1);
      final b = srv.boxes[name];
      if (b == null) {
        write('$tag NO no such mailbox');
      } else {
        write('* MYRIGHTS "$name" ${b.rights ?? 'lrswipkxtea'}');
        _ok(tag);
      }
    } else if (upper.startsWith('UID COPY ')) {
      final m = RegExp(r'^UID COPY (\d+) "([^"]*)"$', caseSensitive: false).firstMatch(cmd);
      final msg = _selected?.messages.where((x) => x.uid == int.parse(m!.group(1)!)).firstOrNull;
      if (msg != null) srv.boxes[m!.group(2)]!.add(msg.subject, flags: msg.flags, messageId: msg.messageId);
      _ok(tag);
    } else if (upper.startsWith('UID MOVE ')) {
      // UID MOVE 7 "Папка" — один UID; ответ с COPYUID (UIDPLUS).
      final m = RegExp(r'^UID MOVE (\d+) (?:"([^"]*)"|(\S+))$', caseSensitive: false).firstMatch(cmd);
      final from = _selected;
      final to = m == null ? null : srv.boxes[m.group(2) ?? m.group(3)];
      final msg = m == null || from == null ? null : from.messages.where((x) => x.uid == int.parse(m.group(1)!)).firstOrNull;
      if (to == null) {
        write('$tag NO [TRYCREATE] no such mailbox');
      } else if (msg == null) {
        _ok(tag, 'no messages');
      } else {
        final copy = to.add(msg.subject, flags: msg.flags, messageId: msg.messageId);
        final src = from!;
        final seq = src.visible.indexOf(msg) + 1;
        src.expunge(msg.uid);
        write('* OK [COPYUID ${to.uidValidity} ${msg.uid} ${copy.uid}] moved');
        write('* $seq EXPUNGE');
        _ok(tag);
      }
    } else if (upper.startsWith('UID EXPUNGE ')) {
      // UID EXPUNGE 7 — стирает письмо, только если на нём \Deleted.
      final uid = int.tryParse(cmd.substring('UID EXPUNGE '.length).trim());
      final b = _selected;
      final msg = uid == null || b == null ? null : b.messages.where((x) => x.uid == uid).firstOrNull;
      if (msg != null && msg.flags.contains(r'\Deleted')) {
        final seq = b!.visible.indexOf(msg) + 1;
        b.expunge(msg.uid);
        write('* $seq EXPUNGE');
      }
      _ok(tag);
    } else if (upper.startsWith('UID SEARCH ')) {
      _search(tag, cmd.substring('UID SEARCH '.length));
    } else if (upper == 'NOOP') {
      _ok(tag);
    } else if (upper == 'IDLE') {
      idleTag = tag;
      write('+ idling');
    } else if (upper.startsWith('NOTIFY ')) {
      if (srv.rejectNotify) {
        write('$tag NO [BADEVENT (MessageNew MessageExpunge)] not supported');
      } else {
        srv.beforeNotifyOk.forEach(write);
        _ok(tag, 'NOTIFY completed');
      }
    } else if (upper == 'LOGOUT') {
      write('* BYE logging out');
      _ok(tag);
      socket.destroy();
    } else {
      write('$tag BAD unknown command');
    }
  }

  void _select(String tag, String cmd) {
    final m = RegExp(r'^SELECT "([^"]*)"(?: \((.*)\))?$', caseSensitive: false).firstMatch(cmd);
    final b = m == null ? null : srv.boxes[m.group(1)];
    if (b == null) {
      write('$tag NO no such mailbox');
      return;
    }
    final params = m!.group(2) ?? '';
    if (params.toUpperCase().contains('CONDSTORE')) _condStore = true;
    final q = RegExp(r'QRESYNC \((\d+) (\d+)(?: ([0-9:,*]+))?\)', caseSensitive: false).firstMatch(params);
    if (q != null && !_qresync) {
      write('$tag BAD QRESYNC is not enabled');
      return;
    }
    _selected = b;
    write(r'* FLAGS (\Seen \Flagged \Deleted)');
    if (srv.permanentFlags != null) write('* OK [PERMANENTFLAGS ${srv.permanentFlags}] Limited');
    write('* ${b.visible.length} EXISTS');
    write('* 0 RECENT');
    write('* OK [UIDVALIDITY ${b.uidValidity}] UIDs valid');
    write('* OK [UIDNEXT ${b.reportedUidNext ?? b.uidNext}] Predicted next UID');
    if (srv._modSeq) write('* OK [HIGHESTMODSEQ ${b.highestModSeq}] Highest');
    // RFC 7162, 3.2.5: другой UIDVALIDITY — параметры QRESYNC не действуют.
    if (q != null && int.parse(q.group(1)!) == b.uidValidity) {
      final since = int.parse(q.group(2)!);
      final known = q.group(3) == null ? null : _parseSet(q.group(3)!);
      final star = b.uidNext - 1;
      bool inKnown(int uid) => known == null || _contains(known, uid, star);
      final gone = [
        for (final e in b.expunged.entries)
          if (e.value > since && inKnown(e.key)) e.key,
      ]..sort();
      if (gone.isNotEmpty) write('* VANISHED (EARLIER) ${_compact(gone)}');
      final shown = b.visible;
      for (var i = 0; i < shown.length; i++) {
        final msg = shown[i];
        if (msg.modSeq > since && inKnown(msg.uid)) {
          write('* ${i + 1} FETCH (UID ${msg.uid} FLAGS (${msg.flags.join(' ')}) MODSEQ (${msg.modSeq}))');
        }
      }
    }
    _ok(tag, '[READ-WRITE] SELECT completed');
  }

  void _fetch(String tag, String args, {required bool uid}) {
    final b = _selected;
    if (b == null) {
      write('$tag BAD no mailbox selected');
      return;
    }
    final sp = args.indexOf(' ');
    final set = _parseSet(args.substring(0, sp));
    var rest = args.substring(sp + 1);
    int? since;
    final cs = RegExp(r' \(CHANGEDSINCE (\d+)\)$', caseSensitive: false).firstMatch(rest);
    if (cs != null) {
      since = int.parse(cs.group(1)!);
      rest = rest.substring(0, cs.start);
      _condStore = true;
    }
    final items = rest.toUpperCase();
    final shown = b.visible;
    final star = uid ? (shown.isEmpty ? 0 : shown.last.uid) : shown.length;
    final single = set.length == 1 && set.first.$1 == set.first.$2 && set.first.$1 != 0;
    for (var i = 0; i < shown.length; i++) {
      final m = shown[i];
      if (!_contains(set, uid ? m.uid : i + 1, star)) continue;
      if (since != null && m.modSeq <= since) continue;
      if (!single && items.contains('ENVELOPE') && b.skipInRange.contains(m.uid)) continue;
      final parts = <String>[
        'UID ${m.uid}',
        if (items.contains('FLAGS')) 'FLAGS (${m.flags.join(' ')})',
        if (_condStore) 'MODSEQ (${m.modSeq})',
        if (items.contains('INTERNALDATE') && m.internalDate != null) 'INTERNALDATE "${m.internalDate}"',
        if (items.contains('RFC822.SIZE')) 'RFC822.SIZE 100',
        if (items.contains('BODYSTRUCTURE'))
          'BODYSTRUCTURE ${m.bodyStructure ?? '("TEXT" "PLAIN" ("CHARSET" "utf-8") NIL NIL "7BIT" 10 1 NIL NIL NIL NIL)'}',
        if (items.contains('ENVELOPE'))
          'ENVELOPE ("Mon, 26 Oct 2026 10:00:00 +0000" "${m.subject}" (("Anna" NIL "anna" "example.com")) '
              '(("Anna" NIL "anna" "example.com")) (("Anna" NIL "anna" "example.com")) '
              '(("Me" NIL "me" "example.com")) NIL ${m.bcc == null ? 'NIL' : '((NIL NIL "${m.bcc}" "example.com"))'} NIL "${m.messageId}")',
      ];
      final raw = m.raw;
      if (raw != null && (items.contains('BODY.PEEK[]') || items.contains('BODY[]'))) {
        // Литерал {N}: число байт, перевод строки, сами байты и «)».
        final bytes = utf8.encode(raw.replaceAll('\r\n', '\n').replaceAll('\n', '\r\n'));
        write('* ${i + 1} FETCH (${[...parts, 'BODY[] {${bytes.length}}'].join(' ')}');
        try {
          socket.add(bytes);
        } catch (_) {}
        write(')');
        continue;
      }
      write('* ${i + 1} FETCH (${parts.join(' ')})');
    }
    _ok(tag, 'FETCH completed');
  }

  void _search(String tag, String args) {
    final b = _selected;
    if (b == null) {
      write('$tag BAD no mailbox selected');
      return;
    }
    var crit = args;
    final extended = crit.toUpperCase().startsWith('RETURN (');
    if (extended) crit = crit.substring(crit.indexOf(')') + 2);
    final m = RegExp(r'^UID ([0-9:,*]+)$', caseSensitive: false).firstMatch(crit);
    final byId = RegExp(r'^HEADER Message-ID "(.*)"$', caseSensitive: false).firstMatch(crit);
    // Поиск по теме (SUBJECT "…", и внутри OR … FROM … TO …): тема содержит текст.
    final bySubject = RegExp(r'SUBJECT "([^"]*)"', caseSensitive: false).firstMatch(crit)?.group(1)?.toLowerCase();
    final shown = b.visible;
    final star = shown.isEmpty ? 0 : shown.last.uid;
    final set = m == null ? null : _parseSet(m.group(1)!);
    final uids = [
      for (final x in shown)
        if ((set != null && _contains(set, x.uid, star)) ||
            (byId != null && x.messageId == byId.group(1)) ||
            (bySubject != null && x.subject.toLowerCase().contains(bySubject)))
          x.uid,
    ];
    if (extended) {
      write('* ESEARCH (TAG "$tag") UID${uids.isEmpty ? '' : ' ALL ${_compact(uids)}'}');
    } else {
      write('* SEARCH${uids.map((u) => ' $u').join()}');
    }
    _ok(tag, 'SEARCH completed');
  }

  /// Набор «1:5,7,9:*» — пары (от, до); 0 — «*».
  static List<(int, int)> _parseSet(String s) => [
        for (final part in s.split(','))
          if (part.contains(':'))
            (_num(part.substring(0, part.indexOf(':'))), _num(part.substring(part.indexOf(':') + 1)))
          else
            (_num(part), _num(part)),
      ];

  static int _num(String s) => s == '*' ? 0 : int.parse(s);

  static bool _contains(List<(int, int)> set, int v, int star) {
    for (final (a0, b0) in set) {
      final a = a0 == 0 ? star : a0;
      final b = b0 == 0 ? star : b0;
      final lo = a < b ? a : b;
      final hi = a < b ? b : a;
      if (v >= lo && v <= hi) return true;
    }
    return false;
  }

  static String _compact(List<int> ids) {
    final out = <String>[];
    var i = 0;
    while (i < ids.length) {
      var j = i;
      while (j + 1 < ids.length && ids[j + 1] == ids[j] + 1) {
        j++;
      }
      out.add(i == j ? '${ids[i]}' : '${ids[i]}:${ids[j]}');
      i = j + 1;
    }
    return out.join(',');
  }
}

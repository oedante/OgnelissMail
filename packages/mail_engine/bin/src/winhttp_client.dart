// HTTP-клиент для connect_test через WinHTTP — сетевую библиотеку самой
// Windows (27.12.2026). Тот же движок и те же запросы, но соединение, TLS и
// порядок служебных заголовков — такие, какими они были бы у приложения,
// переведённого на системную сеть.
//
// Чем отличается от --via curl: у curl в Windows тоже Schannel, но своё
// приветствие TLS (ClientHello): список протоколов ALPN и расширений
// задаёт сам curl. Анти-бот шлюз узнаёт программы именно по приветствию,
// поэтому отказ curl ещё не значит, что откажут WinHTTP, — и наоборот.
//
// WinHTTP вызывается прямо из Dart (dart:ffi): ни сборки, ни новых
// зависимостей. Вызовы блокирующие, поэтому каждый запрос — в своём
// изоляте; сеанс общий, и соединение переиспользуется, как в приложении.

import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'body_decoder.dart';

/// Каким приветствием TLS представляется WinHTTP.
enum WinHttpMode {
  /// Как по умолчанию у программ на WinHTTP: только HTTP/1.1.
  plain('WinHTTP'),

  /// Предлагает и HTTP/2 (ALPN h2) — так соединяются Почта и Edge.
  http2('WinHTTP, предлагает HTTP/2'),

  /// Только TLS 1.2 — как Outlook и Почта на Windows 10.
  tls12('WinHTTP, только TLS 1.2');

  const WinHttpMode(this.title);
  final String title;
}

class WinHttpClient extends http.BaseClient {
  WinHttpClient({this.mode = WinHttpMode.plain, this.insecure = false}) {
    if (!Platform.isWindows) throw UnsupportedError('WinHTTP есть только в Windows');
  }

  final WinHttpMode mode;
  final bool insecure;
  int _session = 0;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = await request.finalize().toBytes();
    if (_session == 0) _session = _WinHttp().openSession(mode);
    final job = _Job(
      session: _session,
      method: request.method,
      url: request.url.toString(),
      // Имена — как их задал движок: «User-Agent», а не «user-agent».
      headers: [
        for (final e in request.headers.entries)
          if (e.value.isNotEmpty && e.key.toLowerCase() != 'content-length') '${e.key}: ${e.value}',
      ].join('\r\n'),
      body: body,
      insecure: insecure,
    );
    final r = await Isolate.run(() => _WinHttp().send(job));
    if (r.error != 0) throw http.ClientException(_errorText(r.step, r.error), request.url);
    final headers = parseHeaderLines(r.rawHeaders.split('\r\n').skip(1));
    headers['x-ogneliss-net'] = r.net;
    final bytes = decodeBody(headers, r.body);
    final status = RegExp(r'^HTTP/\S+\s+\d{3}\s*(.*)$').firstMatch(r.rawHeaders.split('\r\n').first);
    return http.StreamedResponse(Stream.value(bytes), r.status,
        contentLength: bytes.length, request: request, headers: headers, reasonPhrase: status?.group(1));
  }

  @override
  void close() {
    if (_session != 0) _WinHttp().closeHandle(_session);
    _session = 0;
  }

  static String _errorText(String step, int code) => switch (code) {
        12175 || 12037 || 12038 || 12044 || 12045 || 12055 || 12057 || 12169 || 12170 || 12179 =>
          '$certificateRefused (WinHTTP $code)',
        12002 => 'WinHTTP: сервер не ответил вовремя ($code)',
        12007 => 'WinHTTP: адрес сервера не найден ($code)',
        12029 => 'WinHTTP: нет соединения с сервером ($code)',
        12030 => 'WinHTTP: сервер закрыл соединение ($code)',
        _ => 'WinHTTP: ошибка $code ($step)',
      };
}

class _Job {
  const _Job({
    required this.session,
    required this.method,
    required this.url,
    required this.headers,
    required this.body,
    required this.insecure,
  });
  final int session;
  final String method, url, headers;
  final Uint8List body;
  final bool insecure;
}

class _Reply {
  const _Reply(this.status, this.rawHeaders, this.body, this.net) : step = '', error = 0;
  const _Reply.failed(this.step, this.error)
      : status = 0,
        rawHeaders = '',
        body = const [],
        net = '';
  final int status, error;
  final String rawHeaders, net, step;
  final List<int> body;
}

typedef _P = Pointer<Void>;

class _WinHttp {
  static const _flagSecure = 0x00800000, _escapeDisable = 0x40, _escapeDisableQuery = 0x80;
  static const _optSecurityFlags = 31, _optClientCert = 47, _optDisableFeature = 63;
  static const _optSecureProtocols = 84, _optEnableProtocol = 133, _optProtocolUsed = 134;
  static const _optSecurityInfo = 151;

  _WinHttp() {
    // Первый вызов ищет функцию в библиотеке и сам может сбросить код
    // ошибки — вызываем заранее.
    _lastError();
  }

  static final _dll = DynamicLibrary.open('winhttp.dll');
  static final _kernel = DynamicLibrary.open('kernel32.dll');

  final _lastError = _kernel.lookupFunction<Uint32 Function(), int Function()>('GetLastError');
  final _heap = _Heap(_kernel);
  final _open = _dll.lookupFunction<_P Function(_P, Uint32, _P, _P, Uint32), _P Function(_P, int, _P, _P, int)>(
      'WinHttpOpen');
  final _connect =
      _dll.lookupFunction<_P Function(_P, _P, Uint16, Uint32), _P Function(_P, _P, int, int)>('WinHttpConnect');
  final _openRequest = _dll.lookupFunction<_P Function(_P, _P, _P, _P, _P, _P, Uint32),
      _P Function(_P, _P, _P, _P, _P, _P, int)>('WinHttpOpenRequest');
  final _setOption =
      _dll.lookupFunction<Int32 Function(_P, Uint32, _P, Uint32), int Function(_P, int, _P, int)>('WinHttpSetOption');
  final _queryOption = _dll.lookupFunction<Int32 Function(_P, Uint32, _P, Pointer<Uint32>),
      int Function(_P, int, _P, Pointer<Uint32>)>('WinHttpQueryOption');
  final _setTimeouts = _dll.lookupFunction<Int32 Function(_P, Int32, Int32, Int32, Int32),
      int Function(_P, int, int, int, int)>('WinHttpSetTimeouts');
  final _sendRequest = _dll.lookupFunction<Int32 Function(_P, _P, Uint32, _P, Uint32, Uint32, IntPtr),
      int Function(_P, _P, int, _P, int, int, int)>('WinHttpSendRequest');
  final _receive = _dll.lookupFunction<Int32 Function(_P, _P), int Function(_P, _P)>('WinHttpReceiveResponse');
  final _queryHeaders = _dll.lookupFunction<Int32 Function(_P, Uint32, _P, _P, Pointer<Uint32>, _P),
      int Function(_P, int, _P, _P, Pointer<Uint32>, _P)>('WinHttpQueryHeaders');
  final _read = _dll.lookupFunction<Int32 Function(_P, _P, Uint32, Pointer<Uint32>),
      int Function(_P, _P, int, Pointer<Uint32>)>('WinHttpReadData');
  final _close = _dll.lookupFunction<Int32 Function(_P), int Function(_P)>('WinHttpCloseHandle');

  void closeHandle(int handle) => _close(_P.fromAddress(handle));

  /// Прокси — из настроек Windows (WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY).
  int openSession(WinHttpMode mode) {
    final s = _open(nullptr, 4, nullptr, nullptr, 0);
    if (s == nullptr) throw http.ClientException('WinHTTP: ошибка ${_lastError()} (WinHttpOpen)');
    _setTimeouts(s, 20000, 20000, 120000, 120000);
    if (mode == WinHttpMode.http2) _dword(s, _optEnableProtocol, 1);
    if (mode == WinHttpMode.tls12) _dword(s, _optSecureProtocols, 0x800);
    return s.address;
  }

  bool _dword(_P handle, int option, int value) {
    final p = _heap.allocate<Uint32>(4)..value = value;
    try {
      return _setOption(handle, option, p.cast(), 4) != 0;
    } finally {
      _heap.free(p);
    }
  }

  _Reply send(_Job job) {
    final url = Uri.parse(job.url);
    final owned = <Pointer>[];
    Pointer<T> alloc<T extends NativeType>(int bytes) {
      final p = _heap.allocate<T>(bytes);
      owned.add(p);
      return p;
    }

    _P wide(String s) {
      final units = s.codeUnits;
      final p = alloc<Uint16>((units.length + 1) * 2);
      p.asTypedList(units.length + 1).setAll(0, units);
      return p.cast();
    }

    var connect = nullptr as _P, request = nullptr as _P;
    _Reply fail(String step) => _Reply.failed(step, _lastError());
    try {
      connect = _connect(_P.fromAddress(job.session), wide(url.host), url.port, 0);
      if (connect == nullptr) return fail('WinHttpConnect');
      final path = '${url.path.isEmpty ? '/' : url.path}${url.hasQuery ? '?${url.query}' : ''}';
      // Адрес уже закодирован движком — второй раз не кодировать.
      final flags = (url.scheme == 'https' ? _flagSecure : 0) | _escapeDisable | _escapeDisableQuery;
      request = _openRequest(connect, wide(job.method), wide(path), nullptr, nullptr, nullptr, flags);
      if (request == nullptr) return fail('WinHttpOpenRequest');
      // Cookie, перенаправления и вход ведёт движок.
      _dword(request, _optDisableFeature, 1 | 2 | 4);
      if (url.scheme == 'https') {
        _setOption(request, _optClientCert, nullptr, 0);
        if (job.insecure) _dword(request, _optSecurityFlags, 0x100 | 0x200 | 0x1000 | 0x2000);
      }
      final body = job.body.isEmpty ? nullptr : alloc<Uint8>(job.body.length);
      if (body != nullptr) body.cast<Uint8>().asTypedList(job.body.length).setAll(0, job.body);
      if (_sendRequest(request, wide(job.headers), job.headers.length, body.cast(), job.body.length, job.body.length,
              0) ==
          0) {
        return fail('WinHttpSendRequest');
      }
      if (_receive(request, nullptr) == 0) return fail('WinHttpReceiveResponse');

      final len = alloc<Uint32>(4)..value = 4;
      final code = alloc<Uint32>(4);
      if (_queryHeaders(request, 19 | 0x20000000, nullptr, code.cast(), len, nullptr) == 0) {
        return fail('WinHttpQueryHeaders');
      }
      len.value = 0;
      _queryHeaders(request, 22, nullptr, nullptr, len, nullptr);
      final size = len.value;
      final raw = alloc<Uint16>(size + 2);
      if (_queryHeaders(request, 22, nullptr, raw.cast(), len, nullptr) == 0) return fail('WinHttpQueryHeaders');
      final rawHeaders = String.fromCharCodes(raw.asTypedList(len.value ~/ 2));

      final out = BytesBuilder(copy: true);
      const chunk = 64 * 1024;
      final buf = alloc<Uint8>(chunk);
      while (true) {
        if (_read(request, buf.cast(), chunk, len) == 0) return fail('WinHttpReadData');
        if (len.value == 0) break;
        out.add(buf.asTypedList(len.value));
      }
      return _Reply(code.value, rawHeaders, out.takeBytes(), _net(request, alloc));
    } finally {
      if (request != nullptr) _close(request);
      if (connect != nullptr) _close(connect);
      owned.forEach(_heap.free);
    }
  }

  /// Чем кончилось рукопожатие — для сравнения с журналом телефона.
  String _net(_P request, Pointer<T> Function<T extends NativeType>(int) alloc) {
    final len = alloc<Uint32>(4)..value = 4;
    final used = alloc<Uint32>(4);
    final h2 = _queryOption(request, _optProtocolUsed, used.cast(), len) != 0 && (used.value & 1) != 0;
    final info = alloc<Uint32>(1024);
    len.value = 1024;
    if (_queryOption(request, _optSecurityInfo, info.cast(), len) == 0) return h2 ? 'h2' : 'http/1.1';
    // SecPkgContext_ConnectionInfo (7 × DWORD) и SecPkgContext_CipherInfo.
    final proto = info[0];
    final tls = (proto & 0x3000) != 0
        ? 'TLS 1.3'
        : (proto & 0xC00) != 0
            ? 'TLS 1.2'
            : 'TLS 0x${proto.toRadixString(16)}';
    return '${h2 ? 'h2' : 'http/1.1'}, $tls, шифр 0x${info[9].toRadixString(16)}';
  }
}

/// Память процесса (HeapAlloc) — чтобы не подключать пакет ffi.
class _Heap implements Allocator {
  _Heap(DynamicLibrary kernel)
      : _alloc = kernel.lookupFunction<_P Function(_P, Uint32, IntPtr), _P Function(_P, int, int)>('HeapAlloc'),
        _free = kernel.lookupFunction<Int32 Function(_P, Uint32, _P), int Function(_P, int, _P)>('HeapFree'),
        _process = kernel.lookupFunction<_P Function(), _P Function()>('GetProcessHeap')();

  final _P Function(_P, int, int) _alloc;
  final int Function(_P, int, _P) _free;
  final _P _process;

  @override
  Pointer<T> allocate<T extends NativeType>(int byteCount, {int? alignment}) {
    final p = _alloc(_process, 8, byteCount);
    if (p == nullptr) throw const OutOfMemoryError();
    return p.cast();
  }

  @override
  void free(Pointer pointer) => _free(_process, 0, pointer.cast());
}

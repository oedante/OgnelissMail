// Проверка подключения движка из консоли (1.6.12): тот же код, что в
// приложении (EngineFactory → OPTIONS → Provision → FolderSync → Sync), с
// выбором, кем представиться серверу.
//
//   cd packages/mail_engine
//   dart pub get
//   dart run bin/connect_test.dart --email ivanov@corp.ru --server mail.corp.ru --domain CORP --as iphone
//
// Параметры:
//   --email     адрес (обязательно)
//   --server    сервер Exchange (пусто — Autodiscover по домену адреса)
//   --domain    домен Windows для входа DOMAIN\логин (пусто — вход по адресу)
//   --as        iphone | android | windows | mac | ogneliss — профиль (по умолчанию iphone):
//                 iphone   — как Почта iPhone (режим совместимости приложения на iPhone);
//                 android  — как режим совместимости на Android;
//                 windows  — как режим совместимости на Windows: ActiveSync — Почта
//                            Windows (MSFT-WIN-3, тип WindowsMail), EWS — Outlook;
//                 mac      — как режим совместимости на Mac: ActiveSync — Почта iPad,
//                            EWS — Mail на Mac;
//                 ogneliss — без совместимости (честный User-Agent приложения).
//   --ua        свой User-Agent вместо профильного; --ua none — без User-Agent
//   --via       dart | dart-case | curl — чем соединяться (по умолчанию dart, как приложение):
//                 dart-case — TLS Dart, но имена заголовков как у почтовых
//                 программ («User-Agent», а не «user-agent»);
//                 curl — тот же движок и те же запросы, но соединение и TLS —
//                 системного curl: в Windows 10/11 это Schannel, как у Почты
//                 Windows и Outlook. ЦС организации curl берёт из хранилища
//                 Windows (--ca ему не нужен), прокси — из HTTPS_PROXY.
//   --curl      путь к curl (по умолчанию curl.exe в Windows, curl в остальных)
//   --compare   три подключения подряд — curl, dart, dart-case — и вывод, в чём причина 403
//   --winbuild  сборка Windows для профиля windows (по умолчанию — этого компьютера
//               или 19045)
//   --macos     версия и сборка macOS для профиля mac (по умолчанию «15.1 24B83»)
//   --model     модель iPhone для профиля iphone (по умолчанию iPhone15,2)
//   --ios       версия и сборка iOS (по умолчанию «18.1 22B83»)
//   --transport eas | ews | auto (по умолчанию eas — как вход по ActiveSync)
//   --base64    командная строка EAS как у Почты iPhone (один Base64-токен),
//               а не ?Cmd=..&User=..&DeviceId=..&DeviceType=.. — проверить, не
//               по этому ли анти-бот шлюз различает клиентов (OPTIONS проходит,
//               а Provision plain-query → 403). --no-base64 — обычный plain-query.
//   --ca        файл .pem/.crt/.cer с сертификатом ЦС организации (можно несколько раз);
//               ЦС приложения (assets/certs, Минцифры) подключаются сами
//   --insecure  принять любой сертификат сервера (только для проверки!)
//   --quiet     без подробного журнала запросов
//   --mail      заодно получить 5 последних писем «Входящих» (только чтение)
//
// Пароль — из переменной окружения OGN_PASSWORD или вводится скрыто.
// Заголовок Authorization в журнале скрыт. Ничего не отправляется и не
// удаляется; на сервере появится «мобильное устройство» с DeviceId OGNCLI…
// (одно на адрес и профиль — повторные запуски его переиспользуют).
//
// ВАЖНО: TLS здесь — Dart (как у приложения на компьютерах и без режима
// совместимости), а не сетевой стек iOS. Шлюз, различающий клиентов по
// отпечатку TLS, может ответить 403 «If you are not a bot» даже профилю
// iphone — это не значит, что iPhone не войдёт. Настоящий сетевой стек iOS —
// в симуляторе iPhone на Mac (docs/guides/IOS_XCODE_SETUP.md, «Проверка в
// симуляторе»). На Windows сетевой стек системы проверяется --via curl
// (12.12.2026: на Windows и Mac режим совместимости получал 403 от шлюза):
//
//   dart run bin/connect_test.dart --email ivanov@corp.ru --server mail.corp.ru --as windows --compare
//
// Подробно — docs/guides/GATEWAY_CHECK.md.

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:mail_engine/mail_engine.dart';

import 'src/curl_client.dart';

Future<void> main(List<String> argv) async {
  final (a, cas, stray) = _args(argv);
  if (stray.isNotEmpty) {
    // «--domain CORP android» — слово без «--» молча терялось (17.10).
    stderr.writeln('Непонятные параметры: ${stray.join(' ')}'
        '${stray.any((s) => const ['iphone', 'android', 'windows', 'mac', 'ogneliss'].contains(s.toLowerCase())) ? ' — может быть, «--as ${stray.first}»?' : ''}');
    exit(2);
  }
  final email = a['email'];
  if (email == null || email.isEmpty || a.containsKey('help')) {
    stdout.writeln(_usage);
    exit(email == null ? 2 : 0);
  }
  final profile = (a['as'] ?? 'iphone').toLowerCase();
  final model = a['model'] ?? 'iPhone15,2';
  final ios = a['ios'] ?? '18.1 22B83';

  String ua;
  final String deviceType;
  String? ewsUa;
  var devModel = 'Android', devOs = 'Android', friendly = 'Mail';
  switch (profile) {
    case 'iphone':
      ua = _appleMailUa(model, ios);
      deviceType = model.startsWith('iPad') ? 'iPad' : 'iPhone';
      devModel = model.replaceAll(',', 'C');
      devOs = 'iOS $ios';
      friendly = deviceType;
    case 'android':
      ua = 'Android-Android/13 (Pixel 6/TP1A.221005.002)';
      deviceType = 'Android';
    case 'windows':
      // Как DeviceUserAgent на Windows в режиме совместимости.
      final build = int.tryParse(a['winbuild'] ?? '') ??
          int.tryParse(RegExp(r'Build\s+(\d+)').firstMatch(Platform.operatingSystemVersion)?.group(1) ?? '') ??
          19045;
      ua = 'MSFT-WIN-3/10.0.$build';
      ewsUa = 'Microsoft Office/16.0 (Windows NT 10.0; Microsoft Outlook 16.0.18129; Pro)';
      deviceType = 'WindowsMail';
      devModel = 'PC';
      devOs = 'Windows 10.0.$build';
      friendly = Platform.localHostname.isEmpty ? 'PC' : Platform.localHostname;
    case 'mac':
      // Как DeviceUserAgent на Mac в режиме совместимости: ActiveSync —
      // Почта iPad той же поры, что macOS; EWS — Mail на Mac.
      final mac = (a['macos'] ?? '15.1 24B83').trim();
      final version = mac.split(' ').first;
      final build = mac.contains(' ') ? mac.split(' ').last : '';
      final ios = _iosForMac(version);
      ua = _appleMailUa('iPad13,1', ios);
      ewsUa = _macMailEwsUa(version, build);
      deviceType = 'iPad';
      devModel = 'iPad13C1';
      devOs = 'iOS $ios';
      friendly = 'iPad';
    case 'ogneliss':
      ua = 'Ogneliss/1.6.12 (console)';
      deviceType = 'Computer';
    default:
      stderr.writeln('--as: iphone, android, windows, mac или ogneliss');
      exit(2);
  }
  // --ua: свой User-Agent; none — без заголовка (и для EWS тоже).
  final uaOverride = a['ua'];
  if (uaOverride != null && uaOverride.isNotEmpty) {
    ua = uaOverride.toLowerCase() == 'none' ? '' : uaOverride;
    ewsUa = null;
  }
  final via = a.containsKey('compare') ? 'compare' : (a['via'] ?? 'dart').toLowerCase();
  if (!const ['dart', 'dart-case', 'curl', 'compare'].contains(via)) {
    stderr.writeln('--via: dart, dart-case или curl');
    exit(2);
  }
  final curlExe = (a['curl'] ?? '').isNotEmpty ? a['curl']! : (Platform.isWindows ? 'curl.exe' : 'curl');
  String? curlVersion;
  if (via == 'curl' || via == 'compare') {
    curlVersion = await CurlClient.version(curlExe);
    if (curlVersion == null) {
      stderr.writeln('curl не запускается ($curlExe). В Windows 10/11 он есть в C:\\Windows\\System32; путь — --curl.');
      exit(2);
    }
  }

  var password = Platform.environment['OGN_PASSWORD'];
  if (password == null || password.isEmpty) {
    stdout.write('Пароль для $email: ');
    try {
      stdin.echoMode = false;
    } catch (_) {}
    password = stdin.readLineSync(encoding: utf8) ?? '';
    try {
      stdin.echoMode = true;
    } catch (_) {}
    stdout.writeln();
  }

  final transport = switch ((a['transport'] ?? 'eas').toLowerCase()) {
    'ews' => MailTransportKind.ews,
    'auto' => null,
    _ => MailTransportKind.eas,
  };
  final deviceId = 'OGNCLI${_hash('$email|$profile').toUpperCase()}';

  // Форма командной строки EAS: --base64 (Base64 из MS-ASHTTP), --no-base64
  // (plain-query), по умолчанию — авто движка (plain-query). Почта iPhone по
  // журналам Exchange шлёт plain-query с Cmd в конце — профиль iphone так и
  // делает (appleMailProfile).
  final bool? base64Override = a.containsKey('base64')
      ? true
      : a.containsKey('no-base64')
          ? false
          : null;

  final cfg = AccountConfig(
    email: email,
    password: password,
    domain: (a['domain'] ?? '').isEmpty ? null : a['domain'],
    exchangeServer: (a['server'] ?? '').isEmpty ? null : a['server'],
    forceTransport: transport,
    userAgent: ua,
    ewsUserAgent: ewsUa,
    deviceType: deviceType,
    deviceModel: devModel,
    deviceOs: devOs,
    deviceFriendlyName: friendly,
    deviceId: deviceId,
    bodyType: 2,
    bodyTruncationBytes: 4096,
    easBase64Override: base64Override,
    appleMailProfile: profile == 'iphone',
  );

  stdout.writeln('== Профиль: $profile');
  stdout.writeln('   User-Agent: ${ua.isEmpty ? '(нет)' : ua}${ewsUa == null ? '' : '; EWS: $ewsUa'}');
  stdout.writeln('   Соединение: ${switch (via) {
    'curl' => 'curl — $curlVersion',
    'compare' => 'curl, dart, затем dart-case — $curlVersion',
    'dart-case' => 'Dart, имена заголовков как у почтовых программ',
    _ => 'Dart (TLS Dart, как у приложения на компьютере)',
  }}');
  stdout.writeln('   Командная строка EAS: '
      '${base64Override == null ? "авто (plain-query${profile == 'iphone' ? ', порядок Почты iPhone' : ''})" : base64Override ? "Base64" : "plain-query"}');
  stdout.writeln('   DeviceType: $deviceType, Model: $devModel, OS: $devOs, DeviceId: $deviceId');
  stdout.writeln('   Сервер: ${cfg.exchangeServer ?? '(Autodiscover)'}, '
      'вход: ${cfg.domain == null ? email : '${cfg.domain}\\${email.split('@').first}'}, '
      'транспорт: ${transport?.name ?? 'auto'}');

  // Доверенные ЦС: системные + ЦС приложения (assets/certs) + --ca.
  final ctx = SecurityContext(withTrustedRoots: true);
  final caFiles = <File>[
    for (final dir in const ['assets/certs', '../../assets/certs'])
      if (Directory(dir).existsSync())
        ...Directory(dir).listSync().whereType<File>().where((f) => f.path.endsWith('.pem')),
    for (final c in cas) File(c),
  ];
  final caNames = <String>[];
  for (final f in caFiles) {
    try {
      ctx.setTrustedCertificatesBytes(_pemOrDer(f.readAsBytesSync()));
      caNames.add(f.uri.pathSegments.last);
    } on TlsException catch (e) {
      // Уже добавлен (тот же ЦС из двух папок) — не ошибка.
      if (!e.toString().contains('already')) stderr.writeln('ЦС ${f.path}: $e');
    } catch (e) {
      stderr.writeln('ЦС ${f.path}: $e');
      if (cas.contains(f.path)) exit(2);
    }
  }
  if (caNames.isNotEmpty) stdout.writeln('   ЦС: ${caNames.join(', ')}');
  // Свой HttpClient на каждое подключение: клиент закрывается вместе с ним.
  var certWarned = false;
  HttpClient newHc() {
    final hc = HttpClient(context: ctx);
    // Без User-Agent (--ua none) Dart не подставляет и свой «Dart/3.x».
    if (ua.isEmpty) hc.userAgent = null;
    if (a.containsKey('insecure')) {
      hc.badCertificateCallback = (cert, host, port) => true;
    } else {
      hc.badCertificateCallback = (cert, host, port) {
        if (!certWarned) {
          certWarned = true;
          stdout.writeln('   ✗ Сертификат $host не подтверждён: ${cert.subject} (выдан ${cert.issuer}).');
          stdout.writeln('     Укажите ЦС организации: --ca <файл.cer> (экспорт из Windows: certmgr.msc → '
              'Доверенные корневые центры → сертификат → Экспорт, Base64 X.509) или для проверки --insecure.');
        }
        return false;
      };
    }
    return hc;
  }
  if (a.containsKey('insecure')) stdout.writeln('   ⚠ --insecure: сертификат сервера не проверяется');

  final quiet = a.containsKey('quiet');
  final wantMail = a.containsKey('mail');
  if (via == 'compare') {
    stdout.writeln();
    // Первым — системный curl: до него шлюз ещё не получал отказов, и итог
    // самой важной попытки ничем не испорчен.
    stdout.writeln('== 1/3: соединение curl ($curlVersion)');
    final curl = await _attempt(cfg, CurlClient(curlExe, insecure: a.containsKey('insecure')), quiet: quiet, mail: wantMail);
    stdout.writeln();
    stdout.writeln('== 2/3: соединение Dart (как приложение)');
    final dart = await _attempt(cfg, IOClient(newHc()), quiet: quiet, mail: false);
    stdout.writeln();
    stdout.writeln('== 3/3: соединение Dart, имена заголовков как у почтовых программ');
    final dartCase = await _attempt(cfg, PreserveCaseClient(newHc()), quiet: quiet, mail: false);
    stdout.writeln();
    stdout.writeln('== Итог (профиль $profile)');
    stdout.writeln('   curl:      ${curl.ok ? 'подключилось' : 'нет — ${curl.error}'}');
    stdout.writeln('   Dart:      ${dart.ok ? 'подключилось' : 'нет — ${dart.error}'}');
    stdout.writeln('   Dart-case: ${dartCase.ok ? 'подключилось' : 'нет — ${dartCase.error}'}');
    if (!dart.ok && dartCase.ok) {
      stdout.writeln('   → Шлюзу важен регистр имён заголовков: исправляется в самом приложении, '
          'без смены сетевого стека.');
    } else if (!dart.ok && curl.ok) {
      stdout.writeln('   → Шлюз пропускает системный TLS и не пропускает TLS Dart с теми же заголовками: '
          'причина — отпечаток TLS. Приложению на этом компьютере нужен сетевой стек системы.');
    } else if (!dart.ok && !curl.ok && dart.forbidden && curl.forbidden) {
      stdout.writeln('   → 403 и через системный TLS: шлюз смотрит не только на TLS. Попробуйте другие '
          'профили (--as iphone, --as android) и --ua none, а также другой компьютер или сеть.');
    } else if (dart.ok && curl.ok) {
      stdout.writeln('   → Оба подключились: с этим профилем шлюз пропускает и Dart.');
    }
    exit(dart.ok || dartCase.ok || curl.ok ? 0 : 1);
  }
  final http.Client client = switch (via) {
    'curl' => CurlClient(curlExe, insecure: a.containsKey('insecure')),
    'dart-case' => PreserveCaseClient(newHc()),
    _ => IOClient(newHc()),
  };
  final r = await _attempt(cfg, client, quiet: quiet, mail: wantMail);
  exit(r.ok ? 0 : 1);
}

/// Одно подключение: EngineFactory → папки (и письма при [mail]).
Future<({bool ok, bool forbidden, String? error})> _attempt(AccountConfig cfg, http.Client inner,
    {required bool quiet, required bool mail}) async {
  final client = RecordingClient(inner);
  final log = DebugLog(verbose: !quiet, echo: true);
  final sw = Stopwatch()..start();
  final (engine, res) = await EngineFactory.connect(cfg, logger: log, httpClient: client);
  stdout.writeln();
  if (engine == null || !res.success) {
    final e = res.error ?? '';
    stdout.writeln('✗ НЕ ПОДКЛЮЧИЛОСЬ за ${sw.elapsed.inSeconds} с: $e');
    final refusal = client.lastRefusal;
    if (refusal != null) stdout.writeln('  Последний отказ сервера: $refusal');
    final forbidden = e.contains('403') || (refusal?.startsWith('403') ?? false);
    if (forbidden) {
      stdout.writeln('  403: шлюз или политика Exchange. «If you are not a bot» или чужой Server — шлюз; '
          'ответ Exchange (Server: Microsoft-IIS) — правило доступа устройств Exchange.');
    } else if (e.contains('ни один URL') && !e.contains('insecure')) {
      stdout.writeln('  Сервер не ответил: если выше «Сертификат … не подтверждён» — нужен --ca или --insecure.');
    } else if (e.contains('401')) {
      stdout.writeln('  401: логин/пароль/домен (или сервер принимает только NTLM — его консоль не умеет).');
    }
    client.close();
    return (ok: false, forbidden: forbidden, error: refusal ?? (e.isEmpty ? 'ошибка без текста' : e));
  }
  stdout.writeln('✓ ПОДКЛЮЧЕНО за ${sw.elapsed.inMilliseconds} мс: ${res.transport?.name} @ ${res.resolvedHost}');
  var ok = true;
  String? error;
  try {
    final folders = await engine.listFolders();
    stdout.writeln('  Папок: ${folders.length}');
    for (final f in folders.where((f) => f.type != MailFolderType.user).take(12)) {
      stdout.writeln('   · ${f.displayName} (${f.type.name}, id ${f.id})');
    }
    if (folders.isEmpty) {
      // Ответ 401/403 на FolderSync — пустой список, а не исключение.
      ok = false;
      error = client.lastRefusal ?? 'папки не получены';
      stdout.writeln('✗ Папки не получены: $error');
    }
    if (mail) {
      final inbox = folders.where((f) => f.type == MailFolderType.inbox).firstOrNull;
      if (inbox != null) {
        final r = await engine.syncFolder(inbox.id);
        final list = [...r.added]..sort((x, y) => (y.date ?? DateTime(0)).compareTo(x.date ?? DateTime(0)));
        stdout.writeln('  Входящие: ${r.added.length} писем в первом пакете${r.moreAvailable ? ' (есть ещё)' : ''}');
        for (final m in list.take(5)) {
          stdout.writeln('   · ${m.date?.toLocal().toString().substring(0, 16) ?? ''}  ${m.from.email}  ${m.subject}');
        }
      }
    }
  } catch (e) {
    stdout.writeln('✗ После подключения: $e');
    final refusal = client.lastRefusal;
    if (refusal != null) stdout.writeln('  Последний отказ сервера: $refusal');
    ok = false;
    error = refusal ?? '$e';
  } finally {
    await engine.dispose();
    client.close();
  }
  return (ok: ok, forbidden: !ok && (error?.startsWith('403') ?? false), error: error);
}

const _usage = '''
dart run bin/connect_test.dart --email <адрес> [--server <хост>] [--domain <ДОМЕН>]
    [--as iphone|android|windows|mac|ogneliss] [--ua <строка>|none] [--via dart|dart-case|curl] [--compare]
    [--model iPhone15,2] [--ios "18.1 22B83"] [--winbuild 19045] [--macos "15.1 24B83"] [--curl <путь>]
    [--transport eas|ews|auto] [--base64|--no-base64] [--ca <файл ЦС>] [--insecure] [--quiet] [--mail]
Пароль: переменная OGN_PASSWORD или скрытый ввод. Подробно — в начале файла.''';

/// --key value / --flag; --ca можно несколько раз; слова без «--» — в stray.
(Map<String, String>, List<String>, List<String>) _args(List<String> argv) {
  final m = <String, String>{};
  final cas = <String>[];
  final stray = <String>[];
  for (var i = 0; i < argv.length; i++) {
    final k = argv[i];
    if (!k.startsWith('--')) {
      stray.add(k);
      continue;
    }
    var name = k.substring(2);
    String value;
    final eq = name.indexOf('=');
    if (eq > 0) {
      value = name.substring(eq + 1);
      name = name.substring(0, eq);
    } else if (_flags.contains(name)) {
      value = '';
    } else if (i + 1 < argv.length && !argv[i + 1].startsWith('--')) {
      value = argv[++i];
    } else {
      value = '';
    }
    if (name == 'ca') {
      if (value.isNotEmpty) cas.add(value); // «--ca» без файла — пропускаем, не падаем
    } else {
      m[name] = value;
    }
  }
  return (m, cas, stray);
}

/// Параметры без значения: слово после них — не их значение.
const _flags = {'insecure', 'quiet', 'mail', 'help', 'base64', 'no-base64', 'compare'};

/// PEM как есть; DER (.cer из Windows бывает двоичным) — в PEM.
List<int> _pemOrDer(List<int> bytes) {
  final head = String.fromCharCodes(bytes.take(64));
  if (head.contains('-----BEGIN')) return bytes;
  final b64 = base64.encode(bytes);
  final lines = [for (var i = 0; i < b64.length; i += 64) b64.substring(i, i + 64 > b64.length ? b64.length : i + 64)];
  return utf8.encode('-----BEGIN CERTIFICATE-----\n${lines.join('\n')}\n-----END CERTIFICATE-----\n');
}

/// Как DeviceUserAgent.appleMailUserAgent в приложении: «Apple-iPhone15C2/2201.83».
String _appleMailUa(String model, String ios) {
  final b = RegExp(r'(\d+)([A-Z])(\d+)').firstMatch(ios.split(' ').last);
  // Без сборки — по версии системы, как в приложении («18.1» → 2201.0).
  final v = RegExp(r'(\d+)\.(\d+)').firstMatch(ios);
  final build = b != null
      ? '${b.group(1)}${(b.group(2)!.codeUnitAt(0) - 64).toString().padLeft(2, '0')}.${b.group(3)}'
      : v == null
          ? '2101.0'
          : '${int.parse(v.group(1)!) + 4}${v.group(2)!.padLeft(2, '0')}.0';
  return 'Apple-${model.replaceAll(',', 'C')}/$build';
}

/// Как DeviceUserAgent.iosVersionForMac: версия iPadOS той же поры, что
/// macOS (15 — 18; с 26 номера общие).
String _iosForMac(String macVersion) {
  final parts = macVersion.split('.');
  final major = int.tryParse(parts.first) ?? 15;
  final minor = parts.length > 1 ? parts[1] : '0';
  return '${major >= 26 ? major : major + 3}.$minor';
}

/// Как DeviceUserAgent.macMailEwsUserAgent: Mail на Mac для EWS.
String _macMailEwsUa(String version, String build) {
  final major = int.tryParse(version.split('.').first) ?? 14;
  final mail = switch (major) {
    <= 12 => '3696.120.41.1.1',
    13 => '3731.700.6',
    14 => '3774.600.62',
    _ => '3826.400.131.1.6',
  };
  return 'Mac OS X/$version${build.isEmpty ? '' : ' ($build)'}; ExchangeWebServices/10.0 (269); Mail/16.0 ($mail)';
}

String _hash(String s) {
  var h = 0x811c9dc5;
  for (final c in utf8.encode(s)) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return h.toRadixString(16).padLeft(8, '0');
}

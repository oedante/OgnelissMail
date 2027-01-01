import '../../services/push/push_wake_service.dart';
import 'package:crypto/crypto.dart' show sha256;
// lib/core/logging/diagnostics_report.dart
// Пакет диагностики для ИТ-поддержки: ZIP с журналом и сводкой
// (версия, устройство, ящики, политика Exchange, сертификаты).
//
// Адреса в сводке маскируются так же, как в журнале (i***@corp.ru);
// паролей, токенов и ключа прокси в пакете нет — только «задан / не задан».

import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:archive/archive.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/mail/providers/mail_providers.dart' show accountsProvider;
import '../../data/providers/database_provider.dart';
import '../../services/mail/engine/mail_engine_service.dart';
import '../../services/mail/service_check.dart';
import '../../services/mail/oauth/cross_platform_oauth.dart' show CrossPlatformOAuthService;
import '../../services/mail/oauth/direct_oauth.dart' show DirectOAuth;
import '../../services/security/bimi/bimi_service.dart' show BimiResolver, BimiStats;
import '../../services/security/bimi/site_icon_service.dart' show SiteIconStats;
import '../../services/contacts/google_people_photos.dart' show GooglePeoplePhotos;
import '../../data/models/account_model.dart' show AccountType;
import '../../features/settings/providers/settings_provider.dart' show settingsProvider;
import '../../features/settings/widgets/feature_settings_sections.dart' show ExperimentalKeys;
import '../../features/mail/widgets/desktop_mail_web_view.dart' show DesktopMailWebView;
import '../../features/mail/widgets/mail_html_view.dart' show mailDesktopWebViewSupported;
import '../../data/providers/shared_prefs_provider.dart' show sharedPrefsProvider;
import '../../services/security/device_security_service.dart';
import '../../services/security/eas_policy_store.dart';
import '../../services/security/policy_compliance.dart' show policyDemands;
import '../constants/app_constants.dart';
import '../security/certificate_pinning_service.dart';
import '../network/system_proxy.dart';
import '../security/client_cert_store.dart' show ClientCertStore;
import '../../services/security/managed_config.dart' show ManagedPolicy;
import 'app_logger.dart';
import '../platform/platform_diagnostics.dart';
import '../platform/graphics_mode.dart';
import '../platform/portable_mode.dart';
import '../../services/background/background_journal.dart';
import '../../services/notifications/account_notify_mode.dart';
import '../../services/mail/imap/idle_tuner.dart';
import '../../services/background/foreground_sync_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Собранный пакет: сам ZIP и то, из чего он состоит, — чтобы показать
/// человеку до отправки (01.01.2027).
class DiagnosticsPackage {
  const DiagnosticsPackage({required this.bytes, required this.summary, required this.files});
  final List<int> bytes;

  /// Сведения о приложении и устройстве — содержимое diagnostics.txt.
  final String summary;
  final List<({String name, int size, bool summary})> files;
}

class DiagnosticsReport {
  DiagnosticsReport._();

  /// Имя файла пакета: ogneliss-diagnostics-20261003-0640.zip
  static String fileName([DateTime? at]) =>
      'ogneliss-diagnostics-${DateFormat('yyyyMMdd-HHmm').format(at ?? DateTime.now())}.zip';

  /// Записать собранный пакет во временную папку. Возвращает файл ZIP.
  static Future<File> write(DiagnosticsPackage package) async {
    final dir = await getTemporaryDirectory();
    // Пакеты прошлых дней из временной папки убираем: в них журнал.
    try {
      final limit = DateTime.now().subtract(const Duration(days: 1));
      for (final e in dir.listSync()) {
        final name = e.uri.pathSegments.isEmpty ? '' : e.uri.pathSegments.last;
        if (e is File && name.startsWith('ogneliss-diagnostics-') && e.lastModifiedSync().isBefore(limit)) {
          e.deleteSync();
        }
      }
    } catch (_) {}
    final f = File('${dir.path}${Platform.pathSeparator}${fileName()}');
    await f.writeAsBytes(package.bytes, flush: true);
    return f;
  }

  /// Собрать пакет.
  static Future<DiagnosticsPackage> build(WidgetRef ref) async {
    final summary = await _summary(ref);
    await AppLogger.settle();
    final logPath = AppLogger.logFilePath;
    // Чтение и сжатие журнала (до 15 МБ) — в отдельном изоляте, иначе
    // интерфейс замирает на секунды. В изолят передаём только строки.
    return Isolate.run(() => pack(summary, logPath));
  }

  @visibleForTesting
  static DiagnosticsPackage pack(String summary, String? logPath) {
    final archive = Archive();
    final s = utf8.encode(summary);
    archive.addFile(ArchiveFile('diagnostics.txt', s.length, s));
    if (logPath != null) {
      final f = File(logPath);
      if (f.existsSync()) {
        final l = f.readAsBytesSync();
        archive.addFile(ArchiveFile('ogneliss.log', l.length, l));
      }
      // Журнал окон редактора на компьютере (2.5.4) — рядом с основным.
      final w = File('${f.parent.path}${Platform.pathSeparator}ogneliss-window.log');
      if (w.existsSync()) {
        final l = w.readAsBytesSync();
        archive.addFile(ArchiveFile('ogneliss-window.log', l.length, l));
      }
    }
    // Журнал до 15 МБ сжимается примерно в 10 раз — пакет проходит
    // ограничение размера вложения почтового сервера.
    // archive 4.5+ (pubspec): encode возвращает не-null байты.
    return DiagnosticsPackage(
      bytes: ZipEncoder().encode(archive),
      summary: summary,
      files: [for (final f in archive.files) (name: f.name, size: f.size, summary: f.name == 'diagnostics.txt')],
    );
  }

  static Future<String> _summary(WidgetRef ref) async {
    final b = StringBuffer();
    void line(String s) => b.writeln(s);
    String yes(bool v) => v ? 'да' : 'нет';

    line('${AppConstants.appName} — диагностика');
    line('Создан: ${DateTime.now().toIso8601String()} (${DateTime.now().timeZoneName})');
    try {
      final p = await PackageInfo.fromPlatform();
      line('Версия: ${p.version} (сборка ${p.buildNumber}), '
          '${kReleaseMode ? 'release' : (kProfileMode ? 'profile' : 'debug')}');
    } catch (_) {
      line('Версия: ${AppConstants.appVersion}');
    }
    line('Устройство: ${await _device()}');
    line('Подробный журнал: ${AppLogger.detailed ? 'до ${AppLogger.detailedUntil}' : 'выключен'}');
    // Логотипы отправителей (1.10.1): видно, включены ли и что ответил сервер.
    try {
      // 2.6.1: одна настройка «Иконки организаций» — BIMI и значки сайтов.
      final on = ref.read(settingsProvider).orgIcons;
      line('Иконки организаций: ${on ? 'включены' : 'выключены в настройках'}'
          '${on ? '; BIMI: ${BimiResolver.configured ? BimiStats.summary() : 'нет сервера в сборке'}; '
              'значки сайтов: ${SiteIconStats.summary()}' : ''}');
    } catch (_) {}
    // Компьютер: сложные письма во встроенном окне (16.11.2026) — включено
    // ли, есть ли движок, показывало ли окно письма и почему отказывало.
    try {
      if (mailDesktopWebViewSupported) {
        final on = ref.read(sharedPrefsProvider).getBool(ExperimentalKeys.macWebMail) ?? ExperimentalKeys.desktopWebDefault;
        line('Сложные письма в окне: ${on ? 'включено' : 'выключено в настройках'}; ${DesktopMailWebView.summary()}');
      }
    } catch (_) {}
    // Фоновая работа: ограничения устройства и история запусков.
    try {
      final d = await PlatformDiagnostics.collect();
      if (d.isNotEmpty) {
        line('Платформа: ${PlatformDiagnostics.summary(d)}');
        final iss = PlatformDiagnostics.issues(d);
        line('Ограничения фоновой работы: ${iss.isEmpty ? 'не обнаружены' : iss.map((e) => e.name).join(', ')}');
      }
      // Движок рисования и память (08.11.2026): чёрный экран на Huawei —
      // падение Impeller; видно, на чём рисуем и хватает ли памяти.
      final g = await GraphicsMode.state();
      if (g != null) {
        line('Графика: ${g.summary}');
        if (g.gpu != null) line('Видео: ${g.gpu}');
        if (g.memorySummary.isNotEmpty) line('Память: ${g.memorySummary}');
      }
      final sp = await SharedPreferences.getInstance();
      final frozenN = sp.getInt(ForegroundSyncController.frozenCountKey) ?? 0;
      if (frozenN > 0) {
        final last = DateTime.fromMillisecondsSinceEpoch(sp.getInt(ForegroundSyncController.frozenLastKey) ?? 0);
        line('Замораживание системой: ×$frozenN, последнее $last '
            '(~${sp.getInt(ForegroundSyncController.frozenMinutesKey) ?? 0} мин)');
      }
      line('Фоновая работа (история):');
      line(await BackgroundJournal.report());
    } catch (_) {}
    line('');

    final engine = ref.read(mailEngineServiceProvider);
    final accounts = ref.read(accountsProvider);
    // Режим уведомлений ящика и проверка (1.6.45): «уведомления не приходят»
    // бывает и из-за «Только VIP», выбранного когда-то у ящика.
    final notifyPrefs = await SharedPreferences.getInstance();
    line('Ящики (${accounts.length}):');
    for (final (i, a) in accounts.indexed) {
      final server = a.exchangeServer ?? a.imapServer ?? '—';
      final err = engine.lastConnectError(a.id);
      line('  ${i + 1}. ${AppLogger.mask(a.email)} — ${a.type.name}, сервер $server'
          '${a.ewsUrl != null ? ', EWS ${Uri.tryParse(a.ewsUrl!)?.host ?? '?'}' : ''}'
          '${a.domain != null && a.domain!.isNotEmpty ? ', домен ${a.domain}' : ''}'
          ', активен: ${yes(a.isActive)}'
          ', проверка: ${a.syncInterval.name}'
          ', уведомления: ${AccountNotify.of(notifyPrefs, a.id).name}'
          '${a.isImap ? ', цикл IDLE: ${IdleTuner.describe(a.id)}' : ''}'
          // Через VPN соединение рвётся за минуты (07.12.2026) — совет сразу в отчёте.
          '${a.isImap && IdleTuner.vpnHint(a.id) != null ? ' (${IdleTuner.vpnHint(a.id)})' : ''}'
          ', службы: ${[
            for (final s in ServiceCheck.servicesOf(a)) '${s.name} — ${ref.read(serviceCheckProvider).known(a, s).state.name}'
          ].join(', ')}'
          '${a.authFailedAt != null ? ', требуется вход с ${a.authFailedAt}' : ''}'
          '${err != null ? ', последняя ошибка подключения: ${AppLogger.mask(err)}' : ''}');
    }
    // Контакты и фото по источникам (1.5.12): по журналу было не понять,
    // есть ли фото в базе или они не показываются.
    try {
      final db = ref.read(databaseProvider);
      final rows = await db.customSelect(
        "SELECT source, COUNT(*) AS n, SUM(CASE WHEN avatar_url IS NOT NULL AND avatar_url <> '' THEN 1 ELSE 0 END) AS ph "
        'FROM contacts GROUP BY source',
      ).get();
      const names = ['адресная книга', 'личные', 'телефон', 'из переписки'];
      final parts = [
        for (final r in rows)
          '${(r.read<int>('source') < names.length) ? names[r.read<int>('source')] : r.read<int>('source')} '
              '${r.read<int>('n')} (с фото ${r.readNullable<int>('ph') ?? 0})',
      ];
      final sp = await SharedPreferences.getInstance();
      final tried = sp.getString('gal_photo_tried');
      final noPhoto = tried == null ? 0 : (jsonDecode(tried) as Map).length;
      line('Контакты: ${parts.isEmpty ? 'нет' : parts.join(', ')}; без фото в адресной книге (неделя): $noPhoto');
      // Фото собеседников Google (18.11.2026): по журналу было не понять,
      // проверялись ли профили и что ответил Google.
      for (final acc in accounts.where((x) => x.type == AccountType.google)) {
        final k = '${GooglePeoplePhotos.prefsKey}:${acc.id}';
        final at = sp.getString(k);
        line('Фото собеседников Google (${AppLogger.mask(acc.email)}): '
            '${at == null ? 'ещё не проверялись' : '${sp.getString('$k:last') ?? '—'} (проверка $at)'}');
      }
    } catch (_) {}
    line('');

    final p = ref.read(easPolicyProvider);
    line('Политика Exchange: пароль=${yes(p.pinRequired)}, длина≥${p.minPasswordLength}, '
        'простые PIN=${yes(p.allowSimplePassword)}, буквы=${yes(p.alphanumericRequired)}, '
        'тайм-аут=${p.maxInactivitySeconds} с, шифрование=${yes(p.requireEncryption)}, '
        'попыток до стирания=${p.maxFailedAttempts}');
    final d = await ref.read(deviceSecurityServiceProvider).status();
    if (d.supported) {
      line('Устройство и политика: блокировка=${d.complexity.name}, защищено=${yes(d.deviceSecure)}, '
          'шифрование=${d.encryption.name}, администратор=${yes(d.adminActive)}, '
          'тайм-аут экрана=${d.maxTimeToLockMs ~/ 1000} с, SDK ${d.sdk}');
    }
    final demands = policyDemands(p, d);
    if (demands.isNotEmpty) {
      line('Требования Exchange: ${demands.entries.map((e) => '${e.key}=${e.value.name}').join(', ')}');
    }

    try {
      final pin = ref.read(certPinningProvider);
      final hosts = pin.rules.map((r) => r.domain.startsWith('=') ? r.domain.substring(1) : r.domain);
      line('Сертификаты: режим=${pin.mode.name}, правил=${pin.rules.length}'
          '${hosts.isEmpty ? '' : ' (${hosts.join(', ')})'}, доверенных доменов=${pin.trustedCaDomains.length}');
    } catch (_) {}
    // Прокси (2.6.5): задан ли MDM, что решено для серверов ящиков.
    {
      final mdmProxy = ManagedPolicy.current.httpProxy;
      final seen = SystemProxy.summary();
      line('Прокси: ${mdmProxy != null ? 'MDM ${SystemProxy.parseProxy(mdmProxy) ?? 'неверный'}' : 'системы'}'
          '${seen.isEmpty ? '' : '; ${seen.take(8).join('; ')}'}');
    }
    // Сертификаты клиента (2.6.5): владелец, срок, домены — без файла и пароля.
    {
      final certs = ClientCertStore.instance?.items ?? const [];
      if (certs.isNotEmpty) {
        line('Сертификаты клиента: ${certs.map((c) => '${c.name}${c.managed ? ' (MDM)' : ''}${c.isDevice ? ' (устройство)' : ''}, '
            'до ${c.validTo == null ? '—' : DateFormat('dd.MM.yyyy').format(c.validTo!)}'
            '${c.expired ? ' ИСТЁК' : ''}, для ${c.domains.join(' ')}').join('; ')}');
      }
    }
    // С 2.5.5 вход напрямую у служб; сервер входа — только Яндекс на Windows
    // и Linux. Ключ — для него и сигналов сервера; логотипы BIMI — служба
    // погоды.
    line('Вход: напрямую у служб (Google ${_direct('google')}, Microsoft ${_direct('microsoft')}, '
        'Exchange Online ${_direct('exchange')}, Яндекс ${_direct('yandex')}); '
        'ключ служб ${AppConstants.oauthProxyApiKey.isEmpty ? 'НЕ задан' : 'задан, отпечаток ${sha256.convert(utf8.encode(AppConstants.oauthProxyApiKey)).toString().substring(0, 8)}'}; '
        'логотипы BIMI: ${AppConstants.bimiUrl.isEmpty ? 'выключены' : AppConstants.bimiUrl}');
    // Сигналы сервера на iPhone (1.7.2) и Android (FCM, 1.9.x): включены ли,
    // регистрация, последний сигнал.
    if (PushWakeService.supported) {
      try {
        final st = ref.read(pushWakeServiceProvider).state();
        final pw = ref.read(pushWakePrefsProvider);
        final android = PushWakeService.platformOs == PushWakeOs.android;
        line('Сигналы сервера (${android ? 'Android, FCM' : 'iPhone'}): ${pw.enabled ? 'вкл' : 'выкл (все ящики «Вручную»)'}, раз в ${pw.interval} мин, '
            'режим ${android ? AppConstants.pushWakeAndroidPriority : AppConstants.pushWakeMode}, '
            '${android ? 'проект ${AppConstants.firebaseProjectId}, ' : ''}адрес ${AppConstants.pushRelayUrl}; регистрация: '
            '${st.registered ? '${st.env}, ${st.registeredAt?.toIso8601String() ?? '?'}' : 'нет'}'
            '${st.lastWake == null ? '' : '; последний сигнал ${st.lastWake!.toIso8601String()}'}'
            '${st.lastError == null ? '' : '; ошибка: ${st.lastError}'}');
      } catch (_) {}
    }
    // Будильник фоновой проверки (Android, 2.7.10): события пишет нативная
    // часть — по журналу Dart не видно, срабатывал ли он, когда процесса
    // не было (журнал владельца 01.12.2026, ночь без проверок).
    if (!kIsWeb && Platform.isAndroid) {
      final log = await ref.read(foregroundSyncControllerProvider).alarmLog();
      final rows = [for (final l in (log ?? '').split('\n')) if (l.trim().isNotEmpty) l.trim()];
      line('Будильник фоновой проверки (последние события):${rows.isEmpty ? ' нет' : ''}');
      for (final l in rows) {
        line('  $l');
      }
    }
    return b.toString();
  }

  static Future<String> _device() async {
    if (kIsWeb) return 'web';
    try {
      final info = DeviceInfoPlugin();
      if (Platform.isAndroid) {
        final a = await info.androidInfo;
        return 'Android ${a.version.release} (SDK ${a.version.sdkInt}), ${a.manufacturer} ${a.model}';
      }
      if (Platform.isIOS) {
        final i = await info.iosInfo;
        return '${i.systemName} ${i.systemVersion}, ${i.utsname.machine} (${i.model})';
      }
      if (Platform.isWindows) {
        final w = await info.windowsInfo;
        // Переносная версия (13.11.2026): где лежат данные.
        final portable = PortableMode.active
            ? '; переносная версия, данные: ${PortableMode.root}'
            : (PortableMode.failure == null ? '' : '; portable.txt есть, но ${PortableMode.failure}');
        return '${w.productName} ${w.displayVersion} (сборка ${w.buildNumber})$portable';
      }
    } catch (_) {}
    return '${Platform.operatingSystem} ${Platform.operatingSystemVersion}';
  }
}

/// Как служба входит на этой платформе: напрямую, через сервер входа
/// (Яндекс на Windows и Linux) или паролем приложения.
String _direct(String provider) => !kIsWeb && DirectOAuth.clientFor(provider) != null
    ? 'напрямую'
    : CrossPlatformOAuthService.yandexViaServer(provider)
        ? 'через сервер входа ${AppConstants.oauthProxyBaseUrl}'
        : 'нет — пароль приложения';

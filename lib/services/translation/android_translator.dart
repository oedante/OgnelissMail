// lib/services/translation/android_translator.dart
//
// Перевод писем на Android без Google (01.01.2027, просьба владельца):
// к Google ML Kit добавлен Bergamot (Mozilla, MPL-2.0) — тот же, что на
// Windows. Движок — в файлах приложения, языки — с сервера Ogneliss. Здесь —
// чем переводить:
//
//  · выбрали в «Настройки → Перевод» — этим; Bergamot на телефоне не
//    работает — Google, как раньше;
//  · не выбирали — Google, а на телефоне без сервисов Google (или где не
//    запускается ML Kit) — Bergamot. Языки Google там уже скачаны — значит,
//    работал он, и молча его не меняем.
//
// Bergamot работает, если он есть в сборке, WebView — 97 или новее
// (WebAssembly под политикой страницы) и телефон не из слабых по памяти:
// движок с одной парой занимает ~360 МБ. Проверка — TranslationBridge.kt.

import 'dart:async';
import 'dart:io' show Directory;

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/logging/app_logger.dart';
import 'bergamot/bergamot_models.dart';
import 'bergamot/bergamot_server.dart';
import 'bergamot/bergamot_translator.dart';
import 'translation_prefs.dart';
import 'translator.dart';

/// Телефон: [bergamot] — движок на нём работает, [googleServices] — сервисы
/// Google есть.
typedef AndroidTranslateProbe = ({bool bergamot, bool googleServices});

const _ch = MethodChannel('ogneliss/translate');

Future<AndroidTranslateProbe> _probeDevice() async {
  final r = await _ch.invokeMapMethod<String, Object?>('engineInfo') ?? const {};
  final webView = r['webView'] as int? ?? 0;
  final present = r['present'] == true;
  final lowRam = r['lowRam'] == true;
  final ok = present && !lowRam && webView >= kBergamotMinWebView;
  if (!ok) AppLogger.info('Bergamot недоступен: в сборке $present, WebView $webView, мало памяти $lowRam');
  return (bergamot: ok, googleServices: r['googleServices'] == true);
}

/// 'wasm-unsafe-eval' в политике страницы движка — с Chrome 97.
const kBergamotMinWebView = 97;

/// Папка движка на телефоне; null — его нет в сборке.
Future<Directory?> bergamotAndroidEngineDir() async {
  final path = await _ch.invokeMethod<String>('engineDir');
  return path == null ? null : Directory(path);
}

/// Bergamot на Android.
Future<BergamotTranslator> _androidBergamot() async {
  final dir = await bergamotAndroidEngineDir();
  if (dir == null) throw StateError('Bergamot: движка нет в сборке');
  final support = await getApplicationSupportDirectory();
  return BergamotTranslator(
    enginePresent: () => true,
    store: () async => BergamotStore(Directory('${support.path}/translate/bergamot')),
    engine: (s) => WebViewBergamotEngine(
      // Одна модель в памяти — один поток перевода.
      BergamotServer(engineDir: dir, store: s, workers: 1),
      phone: true,
      // Папку кода Android чистит («Очистить кэш», обновление) — распаковка
      // перед каждым запуском движка, если файлов нет.
      prepare: () async => bergamotAndroidEngineDir(),
    ),
  );
}

class AndroidTranslator implements Translator {
  final Translator google;
  final Future<BergamotTranslator> Function() _bergamotFactory;
  final Future<AndroidTranslateProbe> Function() _probeDeviceFn;

  /// Что выбрал человек (null — не выбирал).
  final TranslateEngine? Function() choice;

  AndroidTranslator({
    required this.choice,
    Translator? google,
    Future<BergamotTranslator> Function()? bergamot,
    Future<AndroidTranslateProbe> Function()? probe,
  })  : google = google ?? PlatformTranslator(),
        _bergamotFactory = bergamot ?? _androidBergamot,
        _probeDeviceFn = probe ?? _probeDevice;

  Future<AndroidTranslateProbe>? _probe;
  Future<AndroidTranslateProbe> get _device => _probe ??= _probeDeviceFn().catchError((Object e) {
        AppLogger.debug('Перевод: проверка телефона: $e');
        return (bergamot: false, googleServices: true);
      });

  BergamotTranslator? _bergamot;
  Future<BergamotTranslator>? _bergamotStarting;
  Future<BergamotTranslator> _getBergamot() => _bergamotStarting ??= _bergamotFactory().then((b) => _bergamot = b)
        ..then<void>((_) {}, onError: (_) => _bergamotStarting = null);

  TranslateEngine? _auto;

  /// Без выбора человека — один раз за запуск.
  Future<TranslateEngine> _autoEngine(AndroidTranslateProbe d) async {
    final known = _auto;
    if (known != null) return known;
    if (d.googleServices && await google.isAvailable()) return _auto = TranslateEngine.google;
    try {
      // Английский у ML Kit встроенный.
      final have = await google.isAvailable() ? await google.downloadedModels() : null;
      if (have != null && have.any((l) => l != 'en')) return _auto = TranslateEngine.google;
    } catch (_) {}
    return _auto = TranslateEngine.bergamot;
  }

  TranslateEngine _active = TranslateEngine.google;

  /// Каким движком переводим сейчас.
  Future<TranslateEngine> engine() async {
    final d = await _device;
    var next = !d.bergamot ? TranslateEngine.google : choice() ?? await _autoEngine(d);
    // Выбран Google, но ML Kit на телефоне не запускается.
    if (d.bergamot && next == TranslateEngine.google && !await google.isAvailable()) next = TranslateEngine.bergamot;
    if (_active == TranslateEngine.bergamot && next == TranslateEngine.google) {
      // Сотни мегабайт памяти — сразу обратно.
      unawaited(_bergamot?.release());
    }
    return _active = next;
  }

  /// Есть из чего выбирать: оба движка работают.
  Future<bool> canChooseEngine() async => (await _device).bergamot && await google.isAvailable();

  Future<Translator> _pick() async => await engine() == TranslateEngine.bergamot ? await _getBergamot() : google;

  /// Окно приложения закрыто.
  Future<void> close() async => _bergamot?.close();

  @override
  Future<bool> isAvailable() async => (await _pick()).isAvailable();
  @override
  Future<String?> detectLanguage(String text) async => (await _pick()).detectLanguage(text);
  @override
  Future<LangDetection?> identifyLanguage(String text) async => (await _pick()).identifyLanguage(text);
  @override
  Future<List<String>> supportedLanguages() async => (await _pick()).supportedLanguages();
  @override
  Future<Map<String, String>> languageNames(List<String> codes, String displayLang) async =>
      (await _pick()).languageNames(codes, displayLang);
  @override
  Future<Set<String>?> downloadedModels() async => (await _pick()).downloadedModels();
  @override
  Future<List<String>> missingModels(String from, String to) async => (await _pick()).missingModels(from, to);
  @override
  Future<void> download(String from, String to, {required bool wifiOnly}) async =>
      (await _pick()).download(from, to, wifiOnly: wifiOnly);
  @override
  Future<void> deleteModel(String lang) async => (await _pick()).deleteModel(lang);
  @override
  Future<List<String>> translate(List<String> texts, {required String from, required String to}) async =>
      (await _pick()).translate(texts, from: from, to: to);

  // Спрашивают после перевода или проверки языков — движок уже известен.
  Translator get _now => _active == TranslateEngine.bergamot ? _bergamot ?? google : google;
  @override
  bool get googleAttribution => _now.googleAttribution;
  @override
  int? get modelSizeMb => _now.modelSizeMb;
  @override
  bool get canManageModels => _now.canManageModels;
}

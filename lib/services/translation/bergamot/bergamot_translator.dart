// lib/services/translation/bergamot/bergamot_translator.dart
//
// Перевод писем на Windows (2.2.0, план 08.11.2026; решение владельца
// 09.11.2026 — модели с ogneliss.ru) и на Android без Google (01.01.2027,
// просьба владельца; выбор движка — ../android_translator.dart). Движок — Bergamot (Mozilla и
// университеты проекта Bergamot, MPL-2.0): тот же, что в переводе Firefox.
// Текст писем переводится на компьютере, в интернет уходят только запросы
// моделей к серверу Ogneliss (при скачивании языка).
//
//  · движок — data\bergamot рядом с exe (сборка Windows кладёт его туда:
//    tool/bergamot/fetch_engine.dart, ci.yml и scripts/build_windows.ps1);
//    нет папки — перевода на этом компьютере нет, как раньше. В Android —
//    в файлах приложения (assets/bergamot), перед запуском
//    распаковывается в папку кода (TranslationBridge.kt);
//  · модели — BergamotStore (bergamot_models.dart);
//  · работает в скрытом WebView2 (flutter_inappwebview) со страницей
//    локального сервера (bergamot_server.dart);
//  · язык письма — detectLanguageHeuristic (lang_detect.dart): Bergamot
//    языки не определяет;
//  · названия языков — language_names.g.dart (CLDR).

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:path_provider/path_provider.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/platform/windows_webview_env.dart';
import '../lang_detect.dart';
import '../language_names.g.dart';
import '../translator.dart';
import 'bergamot_models.dart';
import 'bergamot_server.dart';

/// Папка движка рядом с exe: data\bergamot.
Directory bergamotEngineDir() =>
    Directory('${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}data'
        '${Platform.pathSeparator}bergamot');

/// Движок в этой сборке есть (проверка один раз за запуск).
bool get bergamotEnginePresent => _present ??= Platform.isWindows && BergamotServer.engineComplete(bergamotEngineDir());
bool? _present;

/// Запуск перевода в движке.
abstract class BergamotEngine {
  /// [from], [to] — коды моделей («en», «ru», «nb»).
  Future<List<String>> translate(String from, String to, List<String> texts);

  /// Языки скачали или удалили — движок перечитает registry.json.
  Future<void> reset();

  /// Выгрузить модели из памяти (перешли на другой движок).
  Future<void> release();
}

/// Движок в скрытом WebView2.
class WebViewBergamotEngine implements BergamotEngine {
  final BergamotServer server;

  /// Телефон: памяти мало. В движке — модели одного направления (каждая
  /// пара — ещё ~130 МБ), без переводов и в фоне он выгружается быстрее.
  final bool phone;

  /// Перед запуском: файлы движка на месте (Android распаковывает их).
  final Future<void> Function()? prepare;
  WebViewBergamotEngine(this.server, {this.phone = false, this.prepare}) {
    if (phone) _life = AppLifecycleListener(onHide: _onHide);
  }

  AppLifecycleListener? _life;
  int _busy = 0;
  bool _hidden = false;
  String? _route;

  /// Процесс WebView завершила система (мало памяти) — ответа не будет.
  Completer<Never>? _gone;

  void _onHide() {
    _hidden = true;
    if (_busy == 0) unawaited(_dispose());
  }

  HeadlessInAppWebView? _view;
  InAppWebViewController? _controller;
  Future<InAppWebViewController>? _starting;
  Timer? _idle;

  /// Без переводов 5 минут — WebView и модели выгружаются (сотни МБ памяти).
  static const idleTimeout = Duration(minutes: 5);
  static const phoneIdleTimeout = Duration(minutes: 1);

  Future<InAppWebViewController> _start() => _starting ??= () async {
        await prepare?.call();
        final url = await server.start();
        final loaded = Completer<void>();
        // Windows: папка данных WebView2 — в данных приложения (рядом с exe
        // её может быть не создать).
        final env = await WindowsWebViewEnv.get();
        final view = HeadlessInAppWebView(
          webViewEnvironment: env,
          initialUrlRequest: URLRequest(url: WebUri(url.toString())),
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            javaScriptCanOpenWindowsAutomatically: false,
            supportMultipleWindows: false,
            cacheEnabled: false,
            useShouldOverrideUrlLoading: true,
            isInspectable: false,
            // Страница — своя, с этого же устройства: проверять адрес у
            // Google незачем.
            safeBrowsingEnabled: false,
          ),
          shouldOverrideUrlLoading: (c, action) async {
            final u = action.request.url;
            return u != null && server.owns(u.uriValue)
                ? NavigationActionPolicy.ALLOW
                : NavigationActionPolicy.CANCEL;
          },
          onCreateWindow: (c, a) async => false,
          onLoadStop: (c, u) {
            if (!loaded.isCompleted) loaded.complete();
          },
          onReceivedError: (c, req, err) {
            if (req.isForMainFrame != false && !loaded.isCompleted) {
              loaded.completeError(StateError('страница движка: ${err.description}'));
            }
          },
          // Без обработчика Android закрыл бы всё приложение.
          onRenderProcessGone: (c, d) async => _onGone(),
          onConsoleMessage: (c, m) => AppLogger.debug('Bergamot: ${m.message}'),
        );
        _view = view;
        final gone = _gone = Completer<Never>();
        unawaited(gone.future.then<void>((_) {}, onError: (_) {}));
        await view.run();
        await Future.any([loaded.future, gone.future]).timeout(const Duration(seconds: 20));
        final c = view.webViewController;
        if (c == null) throw StateError('WebView2 не запустился');
        // Модуль-мост загружается после onLoadStop не всегда сразу.
        for (var i = 0; i < 100; i++) {
          if (await c.evaluateJavascript(source: 'window.ognReady === true') == true) {
            return _controller = c;
          }
          await Future<void>.delayed(const Duration(milliseconds: 50));
        }
        throw StateError('движок перевода не загрузился');
      }()
          .catchError((Object e) async {
        await _dispose();
        throw e;
      });

  @override
  Future<List<String>> translate(String from, String to, List<String> texts) async {
    _idle?.cancel();
    _busy++;
    _hidden = false;
    try {
      final c = await _start();
      final route = '$from$to';
      if (phone && _route != null && _route != route) {
        await c.evaluateJavascript(source: 'window.ognReset()');
      }
      _route = route;
      final r = await Future.any([
        c.callAsyncJavaScript(
          functionBody: 'return await window.ognTranslate(from, to, texts);',
          arguments: {'from': from, 'to': to, 'texts': texts},
        ),
        _gone!.future,
      ]);
      if (r == null || r.error != null) throw StateError('Bergamot: ${r?.error ?? 'нет ответа'}');
      final v = r.value;
      if (v is! List || v.length != texts.length) throw StateError('Bergamot: ответ не тот');
      return [for (final s in v) s is String ? s : '$s'];
    } finally {
      _busy--;
      if (phone && _hidden && _busy == 0) {
        unawaited(_dispose());
      } else {
        _idle?.cancel();
        _idle = Timer(phone ? phoneIdleTimeout : idleTimeout, () => unawaited(_dispose()));
      }
    }
  }

  /// Процесс WebView завершился: ждущий перевод падает, а не висит;
  /// следующий запустит движок заново.
  Future<void> _onGone() async {
    AppLogger.warning('Bergamot: процесс WebView завершила система');
    final g = _gone;
    await _dispose();
    if (g != null && !g.isCompleted) g.completeError(StateError('Bergamot: процесс WebView завершён'));
  }

  @override
  Future<void> release() async {
    if (_busy == 0) await _dispose();
  }

  /// Движок больше не нужен (закрыто окно приложения).
  Future<void> close() async {
    _life?.dispose();
    _life = null;
    await _dispose();
  }

  @override
  Future<void> reset() async {
    final c = _controller;
    if (c == null) return;
    try {
      await c.evaluateJavascript(source: 'window.ognReset()');
    } catch (_) {
      await _dispose();
    }
  }

  Future<void> _dispose() async {
    _idle?.cancel();
    final v = _view;
    _view = null;
    _controller = null;
    _starting = null;
    _route = null;
    try {
      await v?.dispose();
    } catch (_) {}
    await server.close();
  }
}

/// [Translator] на Bergamot.
class BergamotTranslator implements Translator {
  final Future<BergamotStore> Function() _storeFactory;
  final BergamotEngine Function(BergamotStore store) _engineFactory;
  final bool Function() _enginePresent;

  BergamotTranslator({
    Future<BergamotStore> Function()? store,
    BergamotEngine Function(BergamotStore store)? engine,
    bool Function()? enginePresent,
  })  : _storeFactory = store ?? _defaultStore,
        _engineFactory = engine ??
            ((s) => WebViewBergamotEngine(BergamotServer(engineDir: bergamotEngineDir(), store: s))),
        _enginePresent = enginePresent ?? (() => bergamotEnginePresent);

  static Future<BergamotStore> _defaultStore() async {
    final dir = await getApplicationSupportDirectory();
    final sep = Platform.pathSeparator;
    return BergamotStore(Directory('${dir.path}${sep}translate${sep}bergamot'));
  }

  Future<BergamotStore>? _store;
  Future<BergamotStore> get store => _store ??= _storeFactory();

  BergamotEngine? _engine;
  Future<BergamotEngine> get _eng async => _engine ??= _engineFactory(await store);

  /// Выгрузить движок из памяти; следующий перевод запустит его снова.
  Future<void> release() async => _engine?.release();

  /// Закрыть совсем (вместе с окном приложения).
  Future<void> close() async {
    final e = _engine;
    if (e is WebViewBergamotEngine) await e.close();
  }

  /// Вызовы движка и скачивания — по одному.
  Future<void> _tail = Future.value();
  Future<T> _serial<T>(Future<T> Function() f) {
    final c = Completer<T>();
    _tail = _tail.then((_) => f().then(c.complete, onError: c.completeError));
    return c.future;
  }

  @override
  Future<bool> isAvailable() async => _enginePresent();

  @override
  Future<String?> detectLanguage(String text) async => (await identifyLanguage(text))?.lang;

  @override
  Future<LangDetection?> identifyLanguage(String text) async =>
      text.trim().isEmpty ? null : detectLanguageHeuristic(text);

  @override
  Future<List<String>> supportedLanguages() async {
    if (!_enginePresent()) return const [];
    final idx = await (await store).index();
    return idx.languages.toList()..sort();
  }

  @override
  Future<Map<String, String>> languageNames(List<String> codes, String displayLang) async =>
      bergamotLanguageNames(codes, displayLang);

  @override
  Future<Set<String>?> downloadedModels() async {
    final s = await store;
    final idx = await s.index();
    final have = s.installed().keys.toSet();
    return {
      for (final l in idx.languages)
        if (l != 'en' && idx.pairsOf(l).isNotEmpty && idx.pairsOf(l).every(have.contains)) l,
    };
  }

  @override
  Future<List<String>> missingModels(String from, String to) async {
    final s = await store;
    final idx = await s.index();
    final route = idx.route(from, to);
    if (route == null) throw UnsupportedError('Bergamot: нет пути $from → $to');
    final have = s.installed().keys.toSet();
    return {
      for (final k in route)
        if (!have.contains(k)) bergamotAppLang(k.substring(0, 2) == 'en' ? k.substring(2, 4) : k.substring(0, 2)),
    }.toList();
  }

  @override
  Future<void> download(String from, String to, {required bool wifiOnly}) => _serial(() async {
        final missing = await missingModels(from, to);
        if (missing.isEmpty) return;
        final s = await store;
        final idx = await s.index(refresh: true);
        final have = s.installed().keys.toSet();
        for (final lang in missing) {
          for (final k in idx.pairsOf(lang)) {
            if (have.contains(k)) continue;
            await s.download(idx.pairs[k]!);
            AppLogger.info('Перевод: скачана пара $k');
          }
        }
        await (await _eng).reset();
      });

  @override
  Future<void> deleteModel(String lang) => _serial(() async {
        final s = await store;
        final idx = await s.index();
        for (final k in {...idx.pairsOf(lang), ...s.installed().keys.where((k) => _side(k) == lang)}) {
          await s.delete(k);
        }
        await (await _eng).reset();
      });

  static String _side(String key) =>
      bergamotAppLang(key.substring(0, 2) == 'en' ? key.substring(2, 4) : key.substring(0, 2));

  @override
  Future<List<String>> translate(List<String> texts, {required String from, required String to}) => _serial(() async {
        if (from == to || texts.isEmpty) return texts;
        final s = await store;
        final idx = await s.index();
        final f = idx.modelLang(from, asSource: true);
        final t = idx.modelLang(to, asSource: false);
        if (f == null || t == null) throw UnsupportedError('Bergamot: нет языка $from или $to');
        return (await _eng).translate(f, t, texts);
      });

  @override
  bool get googleAttribution => false;

  // Пара Firefox Translations — около 22 МБ, язык — две пары (с английского
  // и на английский).
  @override
  int? get modelSizeMb => 45;

  @override
  bool get canManageModels => true;
}

/// Названия языков [codes] на языке [display] (CLDR); нет — английское,
/// нет и его — код.
Map<String, String> bergamotLanguageNames(List<String> codes, String display) {
  List<String>? row(String lang) => kLanguageNames[lang]?.split('|');
  final names = row(display) ?? row(display == 'no' ? 'nb' : 'en');
  final en = row('en')!;
  final out = <String, String>{};
  for (final c in codes) {
    final i = kLanguageNameCodes.indexOf(c);
    final n = i < 0 ? '' : (names != null && names[i].isNotEmpty ? names[i] : en[i]);
    out[c] = n.isEmpty ? c.toUpperCase() : n;
  }
  return out;
}

/// «Тексты лицензий» на Windows и Android: движок Bergamot (MPL-2.0, исходный код —
/// по ссылке, как требует MPL), библиотеки внутри его WebAssembly, модели
/// Firefox Translations (MPL-2.0) и названия языков CLDR (Unicode License
/// v3). Тексты лицензий движка лежат рядом с ним (data\bergamot, их кладёт
/// tool/bergamot/fetch_engine.dart); в Android — в файлах приложения.
/// [dir] — папка движка; null — его в этой сборке нет.
void registerBergamotLicenses({Future<Directory?> Function()? dir}) {
  LicenseRegistry.addLicense(() async* {
    final d = dir == null ? bergamotEngineDir() : await dir();
    if (d == null) return;
    String read(String name) {
      try {
        return File('${d.path}${Platform.pathSeparator}$name').readAsStringSync();
      } catch (_) {
        return '';
      }
    }

    final mpl = read('LICENSE-MPL-2.0.txt');
    yield LicenseEntryWithLineBreaks(const ['Bergamot Translator'],
        'Bergamot Translator $kBergamotEngineVersion (npm @browsermt/bergamot-translator), '
        'used for on-device translation on Windows and Android.\n'
        'Developed by the Bergamot Project (University of Edinburgh, Charles University, '
        'University of Sheffield, University of Tartu, Mozilla) and contributors.\n'
        'Licensed under the Mozilla Public License 2.0. The files are distributed unmodified; '
        'Source Code Form: https://github.com/browsermt/bergamot-translator '
        '(npm package: https://www.npmjs.com/package/@browsermt/bergamot-translator/v/$kBergamotEngineVersion).\n\n$mpl');
    final third = read('THIRD-PARTY-NOTICES.txt');
    if (third.isNotEmpty) yield LicenseEntryWithLineBreaks(const ['Bergamot Translator (components)'], third);
    yield LicenseEntryWithLineBreaks(const ['Firefox Translations models'],
        'Translation models (language pairs) by Mozilla, Firefox Translations models, '
        'downloaded on request from the Ogneliss server unmodified.\n'
        'Licensed under the Mozilla Public License 2.0. Source: '
        'https://github.com/mozilla/firefox-translations-models\n\n$mpl');
    yield const LicenseEntryWithLineBreaks(['Unicode CLDR (language names)'], kCldrLicense);
  });
}

/// Версия движка в сборке (tool/bergamot/fetch_engine.dart).
const kBergamotEngineVersion = '0.4.9';

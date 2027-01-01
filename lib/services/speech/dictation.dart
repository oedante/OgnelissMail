// lib/services/speech/dictation.dart
// Диктовка текста письма (27.12.2026, просьба владельца): распознаёт речь сам
// телефон — SpeechRecognizer Android (SpeechInput.kt), SFSpeechRecognizer
// iPhone (SpeechInputPlugin в AppDelegate.swift). Своей библиотеки и своего
// сервера нет, звук приложение не сохраняет.
//
// Где телефон умеет распознавать язык без сети — так и делает. Где не умеет,
// звук уходит в Google или Apple, и об этом спрашивает экран
// (dictation_strip.dart) до начала записи.

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show Locale, PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/logging/app_logger.dart';
import 'dictation_doc.dart' show Heard;
import '../../data/providers/shared_prefs_provider.dart';

/// Что умеет телефон для языка.
class SpeechSupport {
  final bool available;

  /// Распознаёт сам, без сети.
  final bool onDevice;

  /// Язык для распознавания без сети можно скачать (Android 13+).
  final bool downloadable;

  /// Чья служба получает звук, когда телефон сам не умеет: «Google», «Apple»
  /// или название другой службы, выбранной в телефоне. null — не узнали.
  final String? service;

  const SpeechSupport({this.available = false, this.onDevice = false, this.downloadable = false, this.service});
}

/// Почему диктовка остановилась: `permission`, `network`, `language`, `audio`,
/// `busy`, `other`.
typedef DictationFailed = void Function(String reason);

class Dictation extends ChangeNotifier {
  static const _channel = MethodChannel('ogneliss/speech');

  /// Телефон и планшет; на компьютерах кнопки нет.
  static bool get supported => debugSupported ?? (!kIsWeb && (Platform.isAndroid || Platform.isIOS));

  @visibleForTesting
  static bool? debugSupported;

  /// Канал один на окно приложения — говорит с последней начатой диктовкой.
  static Dictation? _current;
  static int _ids = 0;

  int _id = 0;
  bool _listening = false;
  String _partial = '';
  Future<void> Function(String phrase, Heard heard)? _onPhrase;
  Future<void> Function(String partial)? _onPartial;
  Future<void> Function()? _onDone;
  DictationFailed? _onFailed;
  Future<void> _tail = Future.value();

  /// Приложение свернули — микрофон выключается: в фоне не слушаем.
  AppLifecycleListener? _life;

  bool get listening => _listening;

  /// Микрофон уже слушает: до этого сказанное пропадёт.
  bool get ready => _ready;
  bool _ready = false;
  var _times = _Times();

  /// Фраза, которую телефон ещё уточняет.
  String get partial => _partial;

  static Future<SpeechSupport> support(String locale) async {
    if (!supported) return const SpeechSupport();
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('support', {'locale': locale});
      if (m?['available'] != true) {
        AppLogger.warning('Диктовка: $locale недоступен — ${m?['why'] ?? 'телефон не объяснил'}');
      }
      return SpeechSupport(
        available: m?['available'] == true,
        onDevice: m?['onDevice'] == true,
        downloadable: m?['downloadable'] == true,
        // «|» — разделитель в согласии ([DictationCloudNotifier]).
        service: switch (m?['service']) {
          final String s when s.trim().isNotEmpty => s.replaceAll('|', ' ').trim(),
          _ => null,
        },
      );
    } catch (e) {
      AppLogger.warning('Диктовка: возможности телефона не узнаны — $e');
      return const SpeechSupport();
    }
  }

  /// iPhone: спросить распознавание речи и микрофон. На Android микрофон
  /// спрашивает AppPermissions.
  static Future<bool> permit() async {
    if (kIsWeb || !Platform.isIOS) return true;
    try {
      return await _channel.invokeMethod<bool>('permit') ?? false;
    } catch (e) {
      AppLogger.warning('Диктовка: разрешение не спрошено — $e');
      return false;
    }
  }

  /// Скачать язык для распознавания на телефоне (показывает сам Android).
  static Future<void> download(String locale) async {
    try {
      await _channel.invokeMethod('download', {'locale': locale});
    } catch (e) {
      AppLogger.warning('Диктовка: язык не скачивается — $e');
    }
  }

  /// Начать слушать. [onPhrase] получает готовые фразы по одной, по порядку;
  /// [onPartial] — ту, что ещё говорят (если прежняя ещё вставляется — только
  /// последнюю); [onDone] — после последней, когда запись закончена.
  Future<void> start({
    required String locale,
    required bool onDevice,
    required Future<void> Function(String phrase, Heard heard) onPhrase,
    Future<void> Function(String partial)? onPartial,
    Future<void> Function()? onDone,
    required DictationFailed onFailed,
  }) async {
    final other = _current;
    if (other != null && !identical(other, this)) await other.stop();
    if (_listening) await stop();
    _current = this;
    _id = ++_ids;
    _onPhrase = onPhrase;
    _onPartial = onPartial;
    _onDone = onDone;
    _onFailed = onFailed;
    _partial = '';
    _listening = true;
    _ready = false;
    _times = _Times();
    _channel.setMethodCallHandler(_onCall);
    _life ??= AppLifecycleListener(onHide: () => unawaited(stop()));
    notifyListeners();
    // В журнал — только язык и способ, без сказанного.
    AppLogger.info('Диктовка: $locale, ${onDevice ? 'на телефоне' : 'через сервис системы'}');
    try {
      final id = _id;
      await _channel.invokeMethod('start', {'id': id, 'locale': locale, 'onDevice': onDevice});
      // iPhone отвечает, когда запись уже идёт; Android скажет отдельно.
      if (!Platform.isAndroid && _listening && id == _id) _isReady();
    } catch (e) {
      AppLogger.warning('Диктовка не началась: $e');
      _finish('other');
    }
  }

  /// Остановить: недоговорённая фраза тоже попадает в письмо.
  Future<void> stop() async {
    if (_listening) {
      _listening = false;
      final last = _partial;
      _partial = '';
      _times.log();
      if (last.trim().isNotEmpty) _phrase(last, Heard.partial);
      _done();
      try {
        await _channel.invokeMethod('stop', {'id': _id});
      } catch (_) {}
      if (!_gone) notifyListeners();
    }
    await _tail;
  }

  /// Остановить сразу и вернуть недоговорённую фразу — поле забирают в
  /// другой экран, и ждать нельзя.
  String cut() {
    if (!_listening) return '';
    _listening = false;
    final last = _partial;
    _partial = '';
    unawaited(_channel.invokeMethod('stop', {'id': _id}).catchError((_) => null));
    if (!_gone) notifyListeners();
    return last;
  }

  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    _life?.dispose();
    if (_listening) {
      _listening = false;
      unawaited(_channel.invokeMethod('stop', {'id': _id}).catchError((_) => null));
    }
    if (identical(_current, this)) _current = null;
    super.dispose();
  }

  static Future<Object?> _onCall(MethodCall call) async {
    final d = _current;
    final a = (call.arguments as Map?) ?? const {};
    if (d == null || !d._listening || a['id'] != d._id) return null;
    final text = '${a['text'] ?? ''}';
    switch (call.method) {
      case 'ready':
        d._isReady();
      case 'partial':
        d._isReady();
        if (text == d._partial) return null;
        d._partial = text;
        d._times.partial();
        d.notifyListeners();
        d._live();
      case 'phrase':
        d._isReady();
        d._partial = '';
        d._times.phrase();
        if (text.trim().isNotEmpty) d._phrase(text, Heard.sure);
        d.notifyListeners();
      case 'end':
        // Долгая тишина, звонок, другое приложение заняло микрофон.
        d._finish(null);
      case 'failed':
        AppLogger.warning('Диктовка остановилась: ${a['reason']} ${a['code'] ?? ''}');
        d._finish('${a['reason'] ?? 'other'}');
    }
    return null;
  }

  void _isReady() {
    if (_ready) return;
    _ready = true;
    _times.ready();
    if (!_gone) notifyListeners();
  }

  bool _liveQueued = false;

  /// Недоговорённую фразу — в поле. Пока вставляется прежняя, новые не
  /// копятся: вставится последняя.
  void _live() {
    final f = _onPartial;
    if (f == null || _liveQueued) return;
    _liveQueued = true;
    unawaited(enqueue(() async {
      _liveQueued = false;
      // Фразу уже закончили или запись остановили.
      if (_listening && _partial.isNotEmpty) await f(_partial);
    }));
  }

  void _phrase(String text, Heard heard) {
    final f = _onPhrase;
    if (f != null) unawaited(enqueue(() => f(text, heard)));
  }

  void _done() {
    final f = _onDone;
    if (f != null) unawaited(enqueue(f));
  }

  /// После уже принятых фраз: текст меняют по одному.
  Future<void> enqueue(Future<void> Function() f) =>
      _tail = _tail.then((_) => f()).catchError((Object e) => AppLogger.warning('Диктовка: фраза не вставлена — $e'));

  void _finish(String? reason) {
    if (!_listening) return;
    _listening = false;
    final last = _partial;
    _partial = '';
    _times.log();
    if (last.trim().isNotEmpty) _phrase(last, reason == null ? Heard.partial : Heard.broken);
    _done();
    if (!_gone) notifyListeners();
    if (reason != null) _onFailed?.call(reason);
  }
}

/// Сколько ждали распознаватель: в журнал уходят только числа. По ним видно,
/// что медленно — включение микрофона, первые слова или конец фразы.
class _Times {
  final _all = Stopwatch()..start();
  int? _ready, _first, _last;
  int _phrases = 0, _worst = 0;

  void ready() => _ready ??= _all.elapsedMilliseconds;

  void partial() {
    _last = _all.elapsedMilliseconds;
    _first ??= _last;
  }

  void phrase() {
    final now = _all.elapsedMilliseconds;
    _first ??= now;
    _phrases++;
    if (_last case final l? when now - l > _worst) _worst = now - l;
    _last = null;
  }

  void log() => AppLogger.info('Диктовка закончена: ${_all.elapsed.inSeconds} с, фраз $_phrases; микрофон через '
      '${_ready ?? '—'} мс, первые слова через ${_first ?? '—'} мс, конец фразы ждали до $_worst мс');
}

// ── Язык и согласие ───────────────────────────────────────────────────────

/// Язык диктовки: выбранный в полоске записи; null — язык приложения.
class DictationLangNotifier extends Notifier<String?> {
  static const key = 'dictation_lang';

  @override
  String? build() => ref.read(sharedPrefsProvider).getString(key);

  Future<void> set(String tag) async {
    state = tag;
    await ref.read(sharedPrefsProvider).setString(key, tag);
  }
}

final dictationLangProvider = NotifierProvider<DictationLangNotifier, String?>(DictationLangNotifier.new);

/// Кому и из каких ящиков можно отправлять звук, когда сам телефон язык не
/// распознаёт: «ящик|служба» (31.12.2026). Согласие для личного ящика — не для
/// рабочего, и новая служба распознавания спросит заново. Спрашивается один
/// раз, отменяется в «Настройки → Почта».
class DictationCloudNotifier extends Notifier<Set<String>> {
  static const key = 'dictation_cloud_accounts';

  /// Прежнее согласие (27.12.2026) — одно на все ящики, для Google и Apple.
  static const oldKey = 'dictation_cloud_ok';
  static const _any = '*';

  @override
  Set<String> build() {
    final prefs = ref.read(sharedPrefsProvider);
    final list = prefs.getStringList(key);
    if (list != null) return list.toSet();
    return prefs.getBool(oldKey) ?? false ? const {'$_any|Google', '$_any|Apple'} : const {};
  }

  /// [service] — [SpeechSupport.service]; неизвестная — отдельное согласие.
  bool allowed(String accountId, String? service) => state.any((e) {
        final at = e.lastIndexOf('|');
        if (at < 0) return false;
        final (who, whom) = (e.substring(0, at), e.substring(at + 1));
        return (who == _any || who == accountId) && (whom == _any || whom == (service ?? ''));
      });

  Future<void> allow(String accountId, String? service) =>
      save({...state, '$accountId|${service ?? ''}'});

  /// Переключатель в настройках: для ящиков, которые есть сейчас.
  Future<void> allowAll(Iterable<String> accountIds) => save({for (final id in accountIds) '$id|$_any'});

  Future<void> save(Iterable<String> entries) async {
    state = entries.toSet();
    await ref.read(sharedPrefsProvider).setStringList(key, state.toList());
  }
}

/// «Скачать язык» уже нажимали: дальше в вопросе его нет — скачивание идёт
/// или телефону не удалось.
const kDictationDownloadAsked = 'dictation_download_asked';

final dictationCloudProvider = NotifierProvider<DictationCloudNotifier, Set<String>>(DictationCloudNotifier.new);

/// Чья служба распознаёт речь через интернет — для строки в настройках.
final speechServiceProvider =
    FutureProvider.autoDispose<String?>((ref) async => (await Dictation.support('en-US')).service);

/// «Деловой стиль» (business_tone.dart): выключен, пока не включили в полоске
/// записи (решение владельца 01.01.2027: сказанное само не меняется).
class DictationBusinessNotifier extends Notifier<bool> {
  static const key = 'dictation_business';

  @override
  bool build() => ref.read(sharedPrefsProvider).getBool(key) ?? false;

  Future<void> set(bool on) async {
    state = on;
    await ref.read(sharedPrefsProvider).setBool(key, on);
  }
}

final dictationBusinessProvider = NotifierProvider<DictationBusinessNotifier, bool>(DictationBusinessNotifier.new);

/// Языки диктовки: язык приложения, языки телефона, английский.
abstract final class DictationLangs {
  static const _regions = {
    'ru': 'RU', 'en': 'US', 'de': 'DE', 'fr': 'FR', 'ar': 'SA', 'cs': 'CZ', 'da': 'DK', 'es': 'ES', 'fi': 'FI', //
    'he': 'IL', 'hi': 'IN', 'hu': 'HU', 'id': 'ID', 'it': 'IT', 'ja': 'JP', 'ko': 'KR', 'nb': 'NO', 'nl': 'NL', //
    'pl': 'PL', 'pt': 'BR', 'ro': 'RO', 'sk': 'SK', 'sv': 'SE', 'th': 'TH', 'tr': 'TR', 'vi': 'VN', 'zh': 'CN',
  };

  /// «ru» → «ru-RU»: страна — как у языка в телефоне, иначе главная.
  static String tagOf(String code, {List<Locale>? device}) {
    for (final l in device ?? PlatformDispatcher.instance.locales) {
      if (l.languageCode == code && (l.countryCode ?? '').isNotEmpty) return '$code-${l.countryCode}';
    }
    final region = _regions[code];
    return region == null ? code : '$code-$region';
  }

  static String codeOf(String tag) => tag.split('-').first;

  static List<String> options(String appCode, {String? chosen, List<Locale>? device}) {
    final locales = device ?? PlatformDispatcher.instance.locales;
    final codes = <String>{appCode, for (final l in locales) l.languageCode, 'en', if (chosen != null) codeOf(chosen)};
    return [for (final c in codes) if (_regions.containsKey(c)) tagOf(c, device: locales)];
  }
}

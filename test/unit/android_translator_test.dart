// Чем переводить на Android (01.01.2027): Google ML Kit или Bergamot.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/translation/android_translator.dart';
import 'package:ogneliss/services/translation/bergamot/bergamot_models.dart';
import 'package:ogneliss/services/translation/bergamot/bergamot_translator.dart';
import 'package:ogneliss/services/translation/translation_prefs.dart';
import 'package:ogneliss/services/translation/translator.dart';

class _Google implements Translator {
  bool works = true;
  Set<String> have = {'en'};
  int calls = 0;

  @override
  Future<bool> isAvailable() async {
    calls++;
    return works;
  }

  @override
  Future<Set<String>?> downloadedModels() async {
    calls++;
    return have;
  }

  @override
  Future<List<String>> translate(List<String> texts, {required String from, required String to}) async {
    calls++;
    return [for (final s in texts) 'google:$s'];
  }

  @override
  Future<LangDetection?> identifyLanguage(String text) async {
    calls++;
    return (lang: 'de', confident: true);
  }

  @override
  bool get googleAttribution => true;
  @override
  int? get modelSizeMb => 30;
  @override
  bool get canManageModels => true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Engine implements BergamotEngine {
  int releases = 0;
  @override
  Future<List<String>> translate(String from, String to, List<String> texts) async =>
      [for (final s in texts) 'bergamot:$s'];
  @override
  Future<void> reset() async {}
  @override
  Future<void> release() async => releases++;
}

void main() {
  late _Google google;
  late _Engine engine;
  late Directory tmp;
  TranslateEngine? choice;

  setUp(() {
    google = _Google();
    engine = _Engine();
    choice = null;
    tmp = Directory.systemTemp.createTempSync('android_translator');
    // Список языков — сохранённый: в сеть тест не ходит.
    File('${tmp.path}/index.json').writeAsStringSync('{${[
      for (final p in ['enru', 'ruen'])
        '"$p": {${[
          for (final r in ['model', 'lex', 'vocab'])
            '"$r": {"name": "$r.bin", "size": 1, "expectedSha256Hash": "${'a' * 64}"}',
        ].join(',')}}',
    ].join(',')}}');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  AndroidTranslator make({bool bergamot = true, bool gms = true}) => AndroidTranslator(
        choice: () => choice,
        google: google,
        probe: () async => (bergamot: bergamot, googleServices: gms),
        bergamot: () async => BergamotTranslator(
            store: () async => BergamotStore(tmp), engine: (_) => engine, enginePresent: () => true),
      );

  Future<String> say(Translator t) async => (await t.translate(['x'], from: 'en', to: 'ru')).single;

  test('Не выбирали: с сервисами Google — Google, без них — Bergamot', () async {
    expect(await say(make()), 'google:x');
    final t = make(gms: false);
    expect(await say(t), 'bergamot:x');
    expect(t.googleAttribution, isFalse, reason: 'подписи «Переведено Google» нет');
    expect(t.modelSizeMb, 45);
  });

  test('Без сервисов Google, но языки Google уже скачаны — движок не меняется молча', () async {
    google.have = {'en', 'ru'};
    expect(await say(make(gms: false)), 'google:x');
  });

  test('ML Kit не запускается — Bergamot, даже если выбран Google', () async {
    google.works = false;
    expect(await say(make()), 'bergamot:x');
    choice = TranslateEngine.google;
    final t = make();
    expect(await say(t), 'bergamot:x');
    expect(await t.canChooseEngine(), isFalse, reason: 'выбирать не из чего');
  });

  test('Выбран Bergamot — к ML Kit не обращаемся вовсе, язык определяем сами', () async {
    choice = TranslateEngine.bergamot;
    final t = make();
    expect(await say(t), 'bergamot:x');
    final d = await t.identifyLanguage('Добрый день! Договор подписан, отправим оригинал в понедельник.');
    expect(d?.lang, 'ru');
    expect(google.calls, 0);
  });

  test('Bergamot на телефоне не работает — Google, выбора нет', () async {
    choice = TranslateEngine.bergamot;
    final t = make(bergamot: false);
    expect(await say(t), 'google:x');
    expect(t.googleAttribution, isTrue);
    expect(await t.canChooseEngine(), isFalse);
  });

  test('Вернулись на Google — движок выгружается из памяти', () async {
    choice = TranslateEngine.bergamot;
    final t = make();
    await say(t);
    choice = TranslateEngine.google;
    expect(await say(t), 'google:x');
    expect(engine.releases, 1);
    expect(t.googleAttribution, isTrue);
  });
}

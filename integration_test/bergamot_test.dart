// integration_test/bergamot_test.dart
// Перевод без Google (01.01.2027) в настоящем WebView Android: движок из
// файлов приложения, локальный сервер, WebAssembly. Модели — из хранилища
// проекта Bergamot (те же файлы, что раздаёт сервер Ogneliss). Нет сети —
// тест пропускается: выпуск от чужого хранилища не зависит.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:ogneliss/services/translation/android_translator.dart';
import 'package:ogneliss/services/translation/bergamot/bergamot_models.dart';
import 'package:ogneliss/services/translation/bergamot/bergamot_server.dart';
import 'package:ogneliss/services/translation/bergamot/bergamot_translator.dart';
import 'package:ogneliss/services/translation/translation_prefs.dart';
import 'package:path_provider/path_provider.dart';

import 'support/harness.dart';

/// Список на сервере Ogneliss — index.json, в хранилище Bergamot —
/// registry.json.
class _Source extends http.BaseClient {
  final _c = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final u = request.url;
    if (!u.path.endsWith('/index.json')) return _c.send(request);
    return _c.send(http.Request('GET', u.resolve('registry.json')));
  }

  @override
  void close() => _c.close();
}

void bergamotTests() {
  testWidgets('Перевод без Google: движок в WebView переводит письмо', (tester) async {
    final t = AndroidTranslator(choice: () => TranslateEngine.bergamot);
    expect(await t.engine(), TranslateEngine.bergamot, reason: 'движок в сборке, WebView подходит');

    final dir = (await bergamotAndroidEngineDir())!;
    expect(BergamotServer.engineComplete(dir), isTrue);
    final root = Directory('${(await getTemporaryDirectory()).path}/bergamot_test');
    final store = BergamotStore(root,
        base: Uri.parse('https://storage.googleapis.com/bergamot-models-sandbox/0.3.3/'), client: _Source.new);
    final engine = WebViewBergamotEngine(BergamotServer(engineDir: dir, store: store, workers: 1), phone: true);
    final b = BergamotTranslator(store: () async => store, engine: (_) => engine, enginePresent: () => true);
    final w = Stopwatch()..start();
    try {
      await b.download('en', 'ru', wifiOnly: false);
    } on IOException catch (e) {
      markTestSkipped('Модели не скачаны: $e');
      return;
    } on http.ClientException catch (e) {
      markTestSkipped('Модели не скачаны: $e');
      return;
    }
    debugPrint('Bergamot: модели ${w.elapsedMilliseconds} мс');

    Future<List<String>> run(String from, String to, List<String> texts) async {
      w.reset();
      final r = await b.translate(texts, from: from, to: to);
      debugPrint('Bergamot: $from-$to ${w.elapsedMilliseconds} мс, RSS ${ProcessInfo.currentRss >> 20} МБ: '
          '${jsonEncode(r.first)}');
      return r;
    }

    final ru = await run('en', 'ru', ['Please send the signed contract by Friday.', '']);
    expect(ru.first, contains('контракт'));
    expect(ru.last, '');
    // Другое направление — прежняя модель выгружается.
    final en = await run('ru', 'en', ['Договор подписан.']);
    expect(en.first.toLowerCase(), contains('signed'));
    await run('en', 'ru', [for (var i = 0; i < 20; i++) 'Letter $i. The finance department has checked the invoice and will transfer the payment by Friday.']);
    // Выгрузили — следующий перевод запускает движок заново.
    await b.release();
    expect((await run('en', 'ru', ['The contract is signed.'])).first, contains('подписан'));
    await b.close();
    await root.delete(recursive: true);
  }, skip: !onAndroid, timeout: const Timeout(Duration(minutes: 5)));
}

void main() {
  ensureBinding();
  bergamotTests();
}

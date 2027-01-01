// Испорченные файлы (ревизия, этап 2): разборщики вложений получают чужие
// данные. Настоящие файлы портятся случайно — байты, длины, обрывы, а у
// документов-архивов и содержимое частей. Разбор обязан кончиться: вернуть
// что-то или сообщить «файл повреждён», за ограниченное время.
//
// По умолчанию — короткий прогон; долгий: DAMAGE_RUNS=300 flutter test …
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/documents/office_reader.dart';
import 'package:ogneliss/services/documents/pdf_text.dart';
import 'package:ogneliss/services/mail/eml_reader.dart';
import 'package:ogneliss/services/mail/msg_reader.dart';
import 'package:ogneliss/services/mail/tnef/tnef_decoder.dart';

final _runs = int.tryParse(Platform.environment['DAMAGE_RUNS'] ?? '') ?? 12;
final _seed = int.tryParse(Platform.environment['DAMAGE_SEED'] ?? '') ?? 20270102;

/// Дольше этого один файл разбираться не должен (на телефоне — в фоне, с
/// пределом 30 с: OfficeReader.timeout).
const _limit = Duration(seconds: 8);

Uint8List _hurt(Uint8List src, Random r) {
  var d = Uint8List.fromList(src);
  if (d.isEmpty) return d;
  final n = 1 + r.nextInt(8);
  for (var i = 0; i < n; i++) {
    if (d.length < 8) break;
    final at = r.nextInt(d.length);
    switch (r.nextInt(7)) {
      case 0: // один бит
        d[at] ^= 1 << r.nextInt(8);
      case 1: // случайный байт
        d[at] = r.nextInt(256);
      case 2: // огромная или нулевая длина
        final v = const [0, 0xFF, 0x7F, 0x80][r.nextInt(4)];
        for (var k = at; k < min(at + 4, d.length); k++) {
          d[k] = v;
        }
      case 3: // обрыв
        d = Uint8List.sublistView(d, 0, at + 1);
      case 4: // кусок повторяется
        final len = min(1 + r.nextInt(64), d.length - at);
        d = Uint8List.fromList([...d.sublist(0, at + len), ...d.sublist(at, at + len), ...d.sublist(at + len)]);
      case 5: // кусок пропал
        final len = min(1 + r.nextInt(64), d.length - at);
        d = Uint8List.fromList([...d.sublist(0, at), ...d.sublist(at + len)]);
      case 6: // две части поменялись местами
        final b = r.nextInt(d.length), len = min(16, d.length - max(at, b));
        for (var k = 0; k < len; k++) {
          final t = d[at + k];
          d[at + k] = d[b + k];
          d[b + k] = t;
        }
    }
  }
  return d;
}

/// Порча внутри архива: части остаются читаемыми, испорчено их содержимое.
Uint8List _hurtInside(Uint8List src, Random r) {
  final a = ZipDecoder().decodeBytes(src);
  final out = Archive();
  final files = [for (final f in a.files) if (f.isFile) f];
  final hit = r.nextInt(files.length);
  for (final (i, f) in files.indexed) {
    final data = Uint8List.fromList(f.content as List<int>);
    final now = i == hit || r.nextInt(4) == 0 ? _hurt(data, r) : data;
    out.addFile(ArchiveFile(f.name, now.length, now));
  }
  return Uint8List.fromList(ZipEncoder().encode(out));
}

var _opened = 0, _refused = 0;

/// Разобрать; повреждённый файл — исключение, но не зависание, не
/// переполнение стека и не исчерпанная память.
void _check(String name, int run, void Function() parse) {
  final sw = Stopwatch()..start();
  try {
    parse();
    _opened++;
  } on StackOverflowError {
    fail('$name, проход $run: переполнение стека');
  } on OutOfMemoryError {
    fail('$name, проход $run: не хватило памяти');
  } catch (_) {
    _refused++;
  }
  expect(sw.elapsed, lessThan(_limit), reason: '$name, проход $run');
}

void main() {
  // Порча не должна упираться в первую же проверку заголовка: иначе тест
  // ничего не проверяет.
  tearDownAll(() {
    // ignore: avoid_print
    print('Испорченных файлов: открылось $_opened, отклонено $_refused');
    if (_opened + _refused > 100) expect(_opened, greaterThan((_opened + _refused) ~/ 5));
  });

  final office = Directory('test/fixtures/office').listSync(recursive: true).whereType<File>().where(
      (f) => RegExp(r'\.(docx?|xlsx?|pptx?|od[tsp]|rtf|csv)$').hasMatch(f.path)).toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  test('образцы на месте', () => expect(office.length, greaterThan(20)));

  for (final f in office) {
    final name = f.uri.pathSegments.last;
    test('документ $name', () {
      final src = f.readAsBytesSync();
      final r = Random(_seed ^ name.hashCode);
      final zip = src.length > 2 && src[0] == 0x50 && src[1] == 0x4B;
      for (var i = 0; i < _runs; i++) {
        final d = zip && i.isEven ? _hurtInside(src, r) : _hurt(src, r);
        _check(name, i, () => OfficeReader.readBytes(d, name));
      }
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  void each(String dir, String ext, void Function(Uint8List d) parse) {
    final files = Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith(ext)).toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    test('образцы $ext на месте', () => expect(files, isNotEmpty));
    for (final f in files) {
      final name = f.uri.pathSegments.last;
      test('файл $name', () {
        final src = f.readAsBytesSync();
        final r = Random(_seed ^ name.hashCode);
        for (var i = 0; i < _runs; i++) {
          final d = _hurt(src, r);
          _check(name, i, () => parse(d));
        }
      }, timeout: const Timeout(Duration(minutes: 10)));
    }
  }

  each('test/fixtures', '.pdf', PdfText.extract);
  each('test/fixtures', '.eml', EmlReader.parse);
  each('test/fixtures', '.msg', MsgReader.read);

  test('winmail.dat: случайные данные после настоящего начала', () {
    final r = Random(_seed);
    for (var i = 0; i < _runs * 20; i++) {
      final d = Uint8List(8 + r.nextInt(4000));
      for (var k = 0; k < d.length; k++) {
        d[k] = r.nextInt(3) == 0 ? r.nextInt(256) : const [0, 1, 2, 0xFF][r.nextInt(4)];
      }
      d.setAll(0, const [0x78, 0x9F, 0x3E, 0x22, 1, 0, 2]);
      _check('winmail.dat', i, () => TnefDecoder.decode(d));
    }
  });
}

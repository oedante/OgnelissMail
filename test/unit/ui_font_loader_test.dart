// «Свой шрифт» и шрифт телефона (26.12.2026, просьба на форуме): проверка
// файла, копия в папке приложения, замена и удаление прежней, запуск без
// файла.

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/font_file.dart';
import 'package:ogneliss/core/theme/ui_font_loader.dart';
import 'package:ogneliss/core/theme/ui_fonts.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/services/backup/backup_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/temp_dir.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final otf = File('assets/fonts/OpenDyslexic-Regular.otf').readAsBytesSync();
  final bold = File('assets/fonts/OpenDyslexic-Bold.otf').readAsBytesSync();
  late Directory dir;
  late SharedPreferences prefs;

  setUp(() async {
    UiFontLoader.reset();
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    dir = Directory.systemTemp.createTempSync('ui_font');
    UiFontLoader.debugDir = dir;
  });
  tearDown(() => dir.removeSync());

  test('файл шрифта: название — из файла; не шрифт и обрезанный — отказ', () {
    expect(FontFile.parse(otf)!.name, startsWith('OpenDyslexic'));
    expect(FontFile.parse(Uint8List.fromList('%PDF-1.7 не шрифт'.codeUnits)), isNull);
    expect(FontFile.parse(Uint8List(0)), isNull);
    expect(FontFile.parse(otf.sublist(0, otf.length ~/ 2)), isNull);
  });

  Future<OwnFont?> use(String name, Uint8List bytes) async {
    final f = await UiFontLoader.addOwn(prefs, name, bytes);
    if (f != null) await UiFontLoader.selectOwn(prefs, f);
    return f;
  }

  test('свой шрифт: копия в папке, после перезапуска — тот же', () async {
    final f = await use('my.otf', otf);
    expect(f!.css, startsWith('OpenDyslexic'));
    expect(UiFonts.resolve(UiFonts.customId, TargetPlatform.android).family, UiFontLoader.customFamily);
    expect(dir.listSync(), hasLength(1));
    final family = UiFontLoader.customFamily, name = UiFontLoader.customName;

    UiFontLoader.reset();
    UiFontLoader.debugDir = dir;
    expect(UiFonts.resolve(UiFonts.customId, TargetPlatform.android).id, 'roboto', reason: 'ещё не загружен');
    UiFontLoader.readOwn(prefs);
    await UiFontLoader.loadCustom(prefs);
    expect((UiFontLoader.customFamily, UiFontLoader.customName), (family, name));
  });

  test('второй шрифт — рядом с первым; тот же ещё раз — вместо прежнего', () async {
    final a = (await use('a.otf', otf))!;
    final b = (await use('b.otf', bold))!;
    expect(UiFontLoader.own.map((f) => f.name), [a.name, b.name]);
    expect(UiFontLoader.customFamily, b.family);
    expect(dir.listSync(), hasLength(2));

    final again = (await UiFontLoader.addOwn(prefs, 'b2.otf', bold))!;
    expect(UiFontLoader.own, hasLength(2));
    expect(again.file, isNot(b.file), reason: 'загруженный шрифт из Flutter не убирается — имя новое');
    expect(UiFontLoader.customFamily, again.family, reason: 'был включён — включён новый файл');
    expect(dir.listSync(), hasLength(2));
  });

  test('удаление: файл, список и шрифт интерфейса', () async {
    final a = (await use('a.otf', otf))!;
    final b = (await UiFontLoader.addOwn(prefs, 'b.otf', bold))!;
    await UiFontLoader.removeOwn(prefs, b);
    expect(UiFontLoader.customFamily, a.family, reason: 'включён другой — остаётся');
    await UiFontLoader.removeOwn(prefs, a);
    expect(UiFontLoader.own, isEmpty);
    expect(UiFontLoader.customFamily, isNull);
    expect(UiFonts.familyFor(UiFonts.customId, TargetPlatform.android), UiFonts.robotoFamily);
    expect(dir.listSync(), isEmpty);
  });

  test('не шрифт — прежний остаётся', () async {
    await use('a.otf', otf);
    final family = UiFontLoader.customFamily;
    expect(await use('b.ttf', Uint8List(100)), isNull);
    expect(UiFontLoader.customFamily, family);
    expect(dir.listSync(), hasLength(1));
  });

  test('шрифт, выбранный до списка своих шрифтов, — первым в списке', () async {
    File('${dir.path}/f1.font').writeAsBytesSync(otf);
    await prefs.setString(UiFontLoader.fileKey, 'f1.font');
    await prefs.setString(UiFontLoader.nameKey, 'Мой "шрифт"; <b>');
    UiFontLoader.readOwn(prefs);
    expect(UiFontLoader.own.single.css, 'Мой шрифт b', reason: 'имя попадает в стиль письма');
    await UiFontLoader.loadCustom(prefs);
    expect(UiFontLoader.customFamily, UiFontLoader.own.single.family);
    expect(BackupService.isServiceKey(UiFontLoader.ownKey), isTrue);
  });

  test('файла нет (настройки с другого устройства) — Roboto', () async {
    await prefs.setString(UiFontLoader.fileKey, 'f1.font');
    await UiFontLoader.loadCustom(prefs);
    expect(UiFontLoader.customFamily, isNull);
    expect(UiFonts.familyFor(UiFonts.customId, TargetPlatform.android), UiFonts.robotoFamily);
    expect(BackupService.isServiceKey(UiFontLoader.fileKey), isTrue);
    expect(BackupService.isServiceKey('s_ui_font'), isFalse);
  });

  test('«Системный» — шрифт телефона, когда он прочитан', () {
    expect(UiFonts.familyFor('system', TargetPlatform.android), isNull);
    UiFontLoader.phoneFamily = 'PhoneFont';
    expect(UiFonts.familyFor('system', TargetPlatform.android), 'PhoneFont');
    expect(UiFonts.familyFor('roboto', TargetPlatform.android), UiFonts.robotoFamily);
  });

  test('настройка «Свой шрифт» сохраняется', () async {
    final n = SettingsNotifier(prefs);
    await n.setUiFont(UiFonts.customId);
    expect(SettingsNotifier(prefs).state.uiFont, UiFonts.customId);
  });
}

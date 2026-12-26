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
  });
  tearDown(() => dir.removeSync());

  test('файл шрифта: название — из файла; не шрифт и обрезанный — отказ', () {
    expect(FontFile.parse(otf)!.name, startsWith('OpenDyslexic'));
    expect(FontFile.parse(Uint8List.fromList('%PDF-1.7 не шрифт'.codeUnits)), isNull);
    expect(FontFile.parse(Uint8List(0)), isNull);
    expect(FontFile.parse(otf.sublist(0, otf.length ~/ 2)), isNull);
  });

  test('свой шрифт: копия в папке, после перезапуска — тот же', () async {
    expect(await UiFontLoader.setCustom(prefs, 'my.otf', otf, dir: dir), isTrue);
    expect(UiFonts.resolve(UiFonts.customId, TargetPlatform.android).family, UiFontLoader.customFamily);
    expect(dir.listSync(), hasLength(1));
    final family = UiFontLoader.customFamily, name = UiFontLoader.customName;

    UiFontLoader.reset();
    expect(UiFonts.resolve(UiFonts.customId, TargetPlatform.android).id, 'roboto', reason: 'ещё не загружен');
    await UiFontLoader.loadCustom(prefs, dir: dir);
    expect((UiFontLoader.customFamily, UiFontLoader.customName), (family, name));
  });

  test('другой файл — новое семейство, прежняя копия удалена', () async {
    await UiFontLoader.setCustom(prefs, 'a.otf', otf, dir: dir);
    final first = UiFontLoader.customFamily;
    final before = UiFontLoader.revision.value;
    await UiFontLoader.setCustom(prefs, 'b.otf', bold, dir: dir);
    expect(UiFontLoader.customFamily, isNot(first));
    expect(UiFontLoader.revision.value, before + 1);
    expect(dir.listSync(), hasLength(1));
  });

  test('не шрифт — прежний остаётся', () async {
    await UiFontLoader.setCustom(prefs, 'a.otf', otf, dir: dir);
    final family = UiFontLoader.customFamily;
    expect(await UiFontLoader.setCustom(prefs, 'b.ttf', Uint8List(100), dir: dir), isFalse);
    expect(UiFontLoader.customFamily, family);
    expect(dir.listSync(), hasLength(1));
  });

  test('файла нет (настройки с другого устройства) — Roboto', () async {
    await prefs.setString(UiFontLoader.fileKey, 'f1.font');
    await UiFontLoader.loadCustom(prefs, dir: dir);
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

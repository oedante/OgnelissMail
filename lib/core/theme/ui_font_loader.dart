// lib/core/theme/ui_font_loader.dart
//
// Шрифты интерфейса, которых нет ни в приложении, ни в списке системы
// (26.12.2026, просьба на форуме: «использовать системные шрифты или те,
// что установлены на телефоне»):
//  · «Системный» на Android 12+ — шрифт, выбранный в настройках телефона
//    (Samsung, Xiaomi и другие). Flutter его не видит и рисовал Roboto;
//    файл шрифта отдаёт Android (PhoneFontPlugin.kt);
//  · «Свой шрифт» — файл TTF или OTF, выбранный пользователем. Копия лежит в
//    папке приложения, на другие устройства не переносится.
//
// Загружается до первого кадра ([prepare]) и при выборе в настройках.
// Нет файла, он не читается, Android старше — остаётся прежний шрифт.

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../logging/app_logger.dart';
import 'font_file.dart';

/// Меняется, когда шрифт загружен: корень приложения собирает темы заново.
final uiFontRevisionProvider = Provider<int>((ref) {
  void changed() => ref.invalidateSelf();
  UiFontLoader.revision.addListener(changed);
  ref.onDispose(() => UiFontLoader.revision.removeListener(changed));
  return UiFontLoader.revision.value;
});

abstract final class UiFontLoader {
  static const _ch = MethodChannel('ogneliss/phone_font');

  /// Имя файла в папке приложения и название шрифта; в копию настроек не
  /// входят (backup_service.dart) — файла на другом устройстве нет.
  static const fileKey = 'ui_font_file';
  static const nameKey = 'ui_font_name';

  /// Больше — не шрифт интерфейса (с иероглифами — до 20 МБ).
  static const maxBytes = 32 * 1024 * 1024;

  static final revision = ValueNotifier<int>(0);

  /// Семейства загруженных шрифтов; null — не загружен.
  static String? phoneFamily;
  static String? customFamily;
  static String? customName;

  static bool _phoneAsked = false;

  /// До первого кадра: выбранный шрифт — сразу. Не дольше 0,5 с: дальше
  /// запуск не ждёт, шрифт появится, когда загрузится.
  static Future<void> prepare(SharedPreferences prefs, String uiFont) async {
    final load = switch (uiFont) {
      'system' => loadPhone(),
      'custom' => loadCustom(prefs),
      _ => null,
    };
    await load?.timeout(const Duration(milliseconds: 500), onTimeout: () {});
  }

  /// Шрифт телефона (Android 12+).
  static Future<void> loadPhone() async {
    if (_phoneAsked || kIsWeb || !Platform.isAndroid) return;
    _phoneAsked = true;
    try {
      final files = await _ch.invokeListMethod<Uint8List>('read');
      if (files == null || files.isEmpty) return;
      await _load('PhoneFont', files);
      phoneFamily = 'PhoneFont';
      revision.value++;
      AppLogger.info('Шрифт телефона: ${FontFile.parse(files.first)?.name ?? 'без названия'}, файлов ${files.length}');
    } catch (e) {
      AppLogger.info('Шрифт телефона не прочитан: $e');
    }
  }

  static Future<Directory> _dir() async => Directory('${(await getApplicationSupportDirectory()).path}/ui_font');

  /// Свой шрифт из папки приложения.
  static Future<void> loadCustom(SharedPreferences prefs, {Directory? dir}) async {
    final file = prefs.getString(fileKey);
    if (file == null || customFamily != null) return;
    try {
      final bytes = await File('${(dir ?? await _dir()).path}/$file').readAsBytes();
      await _use(file, prefs.getString(nameKey) ?? file, bytes);
    } catch (e) {
      AppLogger.info('Свой шрифт не загружен: $e');
    }
  }

  /// Взять файл пользователя: проверить, скопировать в папку приложения и
  /// загрузить. false — это не шрифт TTF или OTF.
  static Future<bool> setCustom(SharedPreferences prefs, String fileName, Uint8List bytes, {Directory? dir}) async {
    final font = bytes.length > maxBytes ? null : FontFile.parse(bytes);
    if (font == null) return false;
    final name = font.name ?? fileName.replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), '');
    final folder = dir ?? await _dir();
    // Имя — новое для каждого файла: загруженный шрифт из Flutter не
    // убирается, и второй под тем же именем смешался бы с первым.
    final file = 'f${DateTime.now().microsecondsSinceEpoch}.font';
    await folder.create(recursive: true);
    await File('${folder.path}/$file').writeAsBytes(bytes, flush: true);
    await _use(file, name, bytes);
    final old = prefs.getString(fileKey);
    await prefs.setString(fileKey, file);
    await prefs.setString(nameKey, name);
    if (old != null) {
      try {
        await File('${folder.path}/$old').delete();
      } catch (_) {}
    }
    return true;
  }

  static Future<void> _use(String file, String name, Uint8List bytes) async {
    final family = 'UserFont_$file';
    await _load(family, [bytes]);
    customFamily = family;
    customName = name;
    revision.value++;
  }

  static Future<void> _load(String family, List<Uint8List> files) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(Future.value(ByteData.sublistView(f)));
    }
    return loader.load();
  }

  @visibleForTesting
  static void reset() {
    phoneFamily = customFamily = customName = null;
    _phoneAsked = false;
  }
}

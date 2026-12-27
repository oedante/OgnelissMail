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
// С 27.12.2026 своих шрифтов может быть несколько ([own]) — один список для
// интерфейса и для писем (services/mail/letter_fonts.dart).
//
// Загружается до первого кадра ([prepare]) и при выборе в настройках.
// Нет файла, он не читается, Android старше — остаётся прежний шрифт.

import 'dart:async';
import 'dart:convert';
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

/// Свой шрифт: файл в папке приложения.
class OwnFont {
  /// Имя файла.
  final String file;

  /// Название из файла («PT Sans Bold») — для списков.
  final String name;

  /// Семейство («PT Sans») — для стиля писем: только буквы, цифры, пробел,
  /// точка, дефис и подчёркивание.
  final String css;
  const OwnFont({required this.file, required this.name, required this.css});

  /// Семейство Flutter, когда файл загружен.
  String get family => 'UserFont_$file';
  bool get isLoaded => UiFontLoader._loaded.contains(file);

  static String cssOf(String name) {
    final s = name.replaceAll(RegExp(r'[^\p{L}\p{N} ._-]', unicode: true), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return s.length > 60 ? s.substring(0, 60).trim() : s;
  }

  Map<String, String> toJson() => {'f': file, 'n': name, 'c': css};
}

abstract final class UiFontLoader {
  static const _ch = MethodChannel('ogneliss/phone_font');

  /// Имя файла в папке приложения и название шрифта; в копию настроек не
  /// входят (backup_service.dart) — файла на другом устройстве нет.
  static const fileKey = 'ui_font_file';
  static const nameKey = 'ui_font_name';
  static const ownKey = 'ui_font_own';

  /// Больше — не шрифт интерфейса (с иероглифами — до 20 МБ).
  static const maxBytes = 32 * 1024 * 1024;

  static final revision = ValueNotifier<int>(0);

  /// Семейства загруженных шрифтов; null — не загружен.
  static String? phoneFamily;
  static String? customFamily;
  static String? customName;

  static bool _phoneAsked = false;

  /// Свои шрифты — в порядке добавления.
  static List<OwnFont> own = const [];
  static final Set<String> _loaded = {};

  /// Прочитать список своих шрифтов из настроек.
  static void readOwn(SharedPreferences prefs) {
    try {
      final raw = prefs.getString(ownKey);
      if (raw != null) {
        own = [
          for (final m in (jsonDecode(raw) as List).cast<Map<String, dynamic>>())
            OwnFont(file: '${m['f']}', name: '${m['n']}', css: '${m['c']}'),
        ];
        return;
      }
    } catch (_) {}
    // До 27.12.2026 свой шрифт был один.
    final file = prefs.getString(fileKey);
    final name = prefs.getString(nameKey) ?? file;
    own = file == null ? const [] : [OwnFont(file: file, name: name!, css: OwnFont.cssOf(name))];
  }

  static Future<void> _saveOwn(SharedPreferences prefs, List<OwnFont> list) async {
    own = List.unmodifiable(list);
    await prefs.setString(ownKey, jsonEncode([for (final f in list) f.toJson()]));
    revision.value++;
  }

  /// Содержимое файла своего шрифта; null — файла нет.
  static Future<Uint8List?> bytesOf(OwnFont f) async {
    try {
      return await File('${(await _dir()).path}/${f.file}').readAsBytes();
    } catch (e) {
      AppLogger.info('Свой шрифт не прочитан: $e');
      return null;
    }
  }

  /// Загрузить свои шрифты для показа их же начертанием (списки шрифтов,
  /// письмо). Уже загруженные не трогает.
  static Future<void> loadOwn({Iterable<OwnFont>? only}) async {
    var changed = false;
    for (final f in List.of(only ?? own)) {
      if (f.isLoaded) continue;
      final bytes = await bytesOf(f);
      if (bytes == null) continue;
      try {
        await _loadFile(f, bytes);
        changed = true;
      } catch (e) {
        AppLogger.info('Свой шрифт не загружен: $e');
      }
    }
    if (changed) revision.value++;
  }

  /// До первого кадра: выбранный шрифт — сразу. Не дольше 0,5 с: дальше
  /// запуск не ждёт, шрифт появится, когда загрузится.
  static Future<void> prepare(SharedPreferences prefs, String uiFont) async {
    readOwn(prefs);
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

  /// Папка своих шрифтов в тестах.
  @visibleForTesting
  static Directory? debugDir;

  static Future<Directory> _dir() async =>
      debugDir ?? Directory('${(await getApplicationSupportDirectory()).path}/ui_font');

  /// Свой шрифт интерфейса из папки приложения.
  static Future<void> loadCustom(SharedPreferences prefs) async {
    final file = prefs.getString(fileKey);
    if (file == null || customFamily != null) return;
    if (own.isEmpty) readOwn(prefs);
    final f = own.where((f) => f.file == file).firstOrNull;
    if (f == null) return;
    await loadOwn(only: [f]);
    if (f.isLoaded) _use(f);
  }

  /// Взять файл пользователя: проверить, скопировать в папку приложения,
  /// загрузить и добавить в [own]. null — это не шрифт TTF или OTF. Шрифт с
  /// тем же названием заменяется.
  static Future<OwnFont?> addOwn(SharedPreferences prefs, String fileName, Uint8List bytes) async {
    final font = bytes.length > maxBytes ? null : FontFile.parse(bytes);
    if (font == null) return null;
    final plain = fileName.replaceFirst(RegExp(r'\.[A-Za-z0-9]+$'), '');
    final name = font.name ?? plain;
    var css = OwnFont.cssOf(font.family ?? name);
    if (css.isEmpty) css = OwnFont.cssOf(plain);
    if (css.isEmpty) css = 'Own font';
    final folder = await _dir();
    // Имя — новое для каждого файла: загруженный шрифт из Flutter не
    // убирается, и второй под тем же именем смешался бы с первым.
    final file = 'f${DateTime.now().microsecondsSinceEpoch}.font';
    await folder.create(recursive: true);
    await File('${folder.path}/$file').writeAsBytes(bytes, flush: true);
    final added = OwnFont(file: file, name: name, css: css);
    await _loadFile(added, bytes);
    final old = own.where((f) => f.name == name).firstOrNull;
    final selected = old != null && prefs.getString(fileKey) == old.file;
    await _saveOwn(prefs, [
      for (final f in own) identical(f, old) ? added : f,
      if (old == null) added,
    ]);
    if (selected) await selectOwn(prefs, added);
    if (old != null) await _delete(folder, old);
    return added;
  }

  /// Свой шрифт [f] — шрифтом интерфейса.
  static Future<void> selectOwn(SharedPreferences prefs, OwnFont f) async {
    await prefs.setString(fileKey, f.file);
    await prefs.setString(nameKey, f.name);
    await loadOwn(only: [f]);
    if (f.isLoaded) _use(f);
  }

  /// Убрать свой шрифт; был шрифтом интерфейса — снова Roboto.
  static Future<void> removeOwn(SharedPreferences prefs, OwnFont f) async {
    if (prefs.getString(fileKey) == f.file) {
      await prefs.remove(fileKey);
      await prefs.remove(nameKey);
      customFamily = customName = null;
    }
    await _saveOwn(prefs, [
      for (final x in own)
        if (x.file != f.file) x,
    ]);
    await _delete(await _dir(), f);
  }

  static Future<void> _delete(Directory folder, OwnFont f) async {
    try {
      await File('${folder.path}/${f.file}').delete();
    } catch (_) {}
  }

  static void _use(OwnFont f) {
    customFamily = f.family;
    customName = f.name;
    revision.value++;
  }

  static Future<void> _loadFile(OwnFont f, Uint8List bytes) async {
    await _load(f.family, [bytes]);
    _loaded.add(f.file);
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
    own = const [];
    _loaded.clear();
    debugDir = null;
  }
}

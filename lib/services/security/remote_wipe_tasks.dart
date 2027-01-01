// lib/services/security/remote_wipe_tasks.dart
// Задания удалённого стирания на диске.
//
// Команду Exchange движок подтверждает серверу один раз, а очистка может
// прерваться: система завершила процесс, база занята. Поэтому задание
// записывается ДО подтверждения и снимается только после проверенной очистки
// (RemoteWipeService): «принято» — файл есть, «выполнено» — файла нет.
//
// Файлы, а не SharedPreferences: полная очистка стирает настройки и
// защищённое хранилище, а кэш настроек у каждого изолята свой. Одно задание —
// один файл, всё нужное — в его имени (вид и id ящика; адресов и секретов
// нет): два изолята не затирают задания друг друга, а обрыв записи не делает
// задание нечитаемым.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import '../../core/logging/app_logger.dart';

/// Задание: стереть ящик [accountId]; null — все данные приложения.
class RemoteWipeTask {
  final String? accountId;
  const RemoteWipeTask.device() : accountId = null;
  const RemoteWipeTask.account(String this.accountId);

  bool get isDevice => accountId == null;

  String get fileName => isDevice ? 'device$_ext' : 'account-${_hex(accountId!)}$_ext';

  static const _ext = '.task';

  static String _hex(String s) => utf8.encode(s).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  static RemoteWipeTask? _parse(String name) {
    if (!name.endsWith(_ext)) return null;
    final s = name.substring(0, name.length - _ext.length);
    if (s == 'device') return const RemoteWipeTask.device();
    if (!s.startsWith('account-')) return null;
    final h = s.substring(8);
    if (h.isEmpty || h.length.isOdd) return null;
    try {
      return RemoteWipeTask.account(
          utf8.decode([for (var i = 0; i < h.length; i += 2) int.parse(h.substring(i, i + 2), radix: 16)]));
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is RemoteWipeTask && other.accountId == accountId;

  @override
  int get hashCode => accountId.hashCode;
}

abstract final class RemoteWipeTasks {
  static Directory? _root;

  /// Папка для тестов (вместо папки приложения).
  static Directory? debugRoot;

  static Directory? get _dir => debugRoot ?? _root;

  /// Узнать папку заданий. Вызывается при запуске каждого изолята (main,
  /// фоновая задача, окно письма) до списка ящиков: дальше проверки
  /// синхронные.
  static Future<void> init() async {
    if (kIsWeb || _dir != null) return;
    try {
      _root = Directory('${(await getApplicationSupportDirectory()).path}/wipe_tasks');
    } catch (e) {
      AppLogger.warning('REMOTE WIPE: папка заданий недоступна — $e');
    }
  }

  /// Записать задание. true — оно на диске.
  static Future<bool> add(RemoteWipeTask t) async {
    await init();
    final dir = _dir;
    if (dir == null) return false;
    try {
      await dir.create(recursive: true);
      final f = File('${dir.path}/${t.fileName}');
      await f.writeAsString('1', flush: true);
      return await f.exists();
    } catch (e) {
      AppLogger.error('REMOTE WIPE: задание не записано', e);
      return false;
    }
  }

  /// Незавершённые задания; полная очистка — первой (она включает остальные).
  /// Читается с диска: задание мог записать или снять другой изолят.
  static List<RemoteWipeTask> pending() {
    final dir = _dir;
    if (dir == null) return const [];
    try {
      if (!dir.existsSync()) return const [];
      return [
        for (final e in dir.listSync())
          if (e is File) ?RemoteWipeTask._parse(e.path.split(RegExp(r'[\\/]')).last),
      ]..sort((a, b) => a.isDevice == b.isDevice ? 0 : (a.isDevice ? -1 : 1));
    } catch (e) {
      AppLogger.warning('REMOTE WIPE: задания не прочитаны — $e');
      return const [];
    }
  }

  static bool get hasPending => pending().isNotEmpty;

  /// Ждёт полная очистка.
  static bool get devicePending => pending().any((t) => t.isDevice);

  /// Ящик ждёт очистки — не показывать, не открывать, не синхронизировать.
  /// [parentId] — основной ящик у общего ящика и архива: стираются вместе;
  /// [tasks] — уже прочитанные задания.
  static bool blocks(String accountId, {String? parentId, List<RemoteWipeTask>? tasks}) => (tasks ?? pending())
      .any((t) => t.isDevice || t.accountId == accountId || (parentId != null && t.accountId == parentId));

  /// Очистка проверена — задание снять.
  static Future<bool> done(RemoteWipeTask t) async {
    final dir = _dir;
    if (dir == null) return true;
    try {
      final f = File('${dir.path}/${t.fileName}');
      if (await f.exists()) await f.delete();
      return true;
    } catch (e) {
      // Останется — выполнится ещё раз, это безвредно.
      AppLogger.warning('REMOTE WIPE: задание не снято — $e');
      return false;
    }
  }
}

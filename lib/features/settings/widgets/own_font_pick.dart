// lib/features/settings/widgets/own_font_pick.dart
// «Добавить шрифт»: файл TTF или OTF с устройства — в список своих шрифтов
// (UiFontLoader.own). Один и тот же выбор — для шрифта интерфейса и для
// шрифта писем (27.12.2026).

import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/logging/app_logger.dart';
import '../../../core/platform/file_pick.dart' show FilePick;
import '../../../core/theme/ui_font_loader.dart';

/// [font] null и [bad] false — файл не выбран; [bad] — это не шрифт.
Future<({OwnFont? font, bool bad})> pickOwnFont(SharedPreferences prefs) async {
  final f = await FilePick.file();
  if (f == null) return (font: null, bad: false);
  OwnFont? font;
  try {
    if (f.size <= UiFontLoader.maxBytes) font = await UiFontLoader.addOwn(prefs, f.name, await f.readBytes());
  } catch (e) {
    AppLogger.info('Свой шрифт: $e');
  }
  return (font: font, bad: font == null);
}

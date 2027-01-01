// lib/services/translation/translation_prefs.dart
//
// Перевод писем (1.9.x): что запомнить между письмами — недавние языки
// перевода своего письма и последний выбор «заменить / оставить оба».
// Это не настройки (их нет в «Настройках»), а память выбора.

import 'package:shared_preferences/shared_preferences.dart';

import 'translation_languages.dart';
import 'translation_text.dart';

/// Движок перевода на Android: Google ML Kit или Bergamot (Mozilla) — без
/// Google.
enum TranslateEngine { google, bergamot }

class TranslationMemory {
  TranslationMemory._();

  static const recentKey = 'tr_recent_targets';
  static const modeKey = 'tr_compose_mode';

  static List<String> recent(SharedPreferences p) => p.getStringList(recentKey) ?? const [];

  static Future<void> rememberTarget(SharedPreferences p, String lang) =>
      p.setStringList(recentKey, pushRecent(recent(p), lang));

  static ComposeTranslateMode mode(SharedPreferences p) =>
      ComposeTranslateMode.values.where((m) => m.name == p.getString(modeKey)).firstOrNull ??
      ComposeTranslateMode.replace;

  static Future<void> setMode(SharedPreferences p, ComposeTranslateMode m) => p.setString(modeKey, m.name);

  /// Показ перевода входящего письма (1.10.5, «Настройки → Перевод»):
  /// заменить текст (по умолчанию) или оставить оба — тема и текст.
  static const readModeKey = 'tr_read_mode';

  static ComposeTranslateMode readMode(SharedPreferences? p) =>
      ComposeTranslateMode.values.where((m) => m.name == p?.getString(readModeKey)).firstOrNull ??
      ComposeTranslateMode.replace;

  /// Чем переводить на Android (01.01.2027): null — не выбирали
  /// (android_translator.dart решает сам).
  static const engineKey = 'tr_engine';

  static TranslateEngine? engine(SharedPreferences p) =>
      TranslateEngine.values.where((e) => e.name == p.getString(engineKey)).firstOrNull;

  static Future<void> setEngine(SharedPreferences p, TranslateEngine e) => p.setString(engineKey, e.name);

  static Future<void> setReadMode(SharedPreferences p, ComposeTranslateMode m) => p.setString(readModeKey, m.name);
}

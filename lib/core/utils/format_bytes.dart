// lib/core/utils/format_bytes.dart
// Размер файла для людей: «512 Б», «1,4 КБ», «8,4 МБ» — единицами и
// десятичным разделителем языка приложения. Раньше функция жила в экране
// «Хранилище»; с 1.7.2+110 ею пользуются и вложения письма (плашки, строка
// размера, «Размер фото»), где прежде стояло «8.4 MB» по-английски.
//
// 22.12.2026 (отзыв пользователя: «5.0 МБ (5 точка 0) или 50.0 МБ?»): без
// нуля в конце дробной части («5 МБ», «50 МБ», «15 ГБ») и с разделителем
// языка — по-русски запятая. «5.0» читали как «50».

import 'package:intl/intl.dart' show NumberFormat, Intl;

import '../../l10n/app_localizations.dart';

String formatBytes(int bytes, AppLocalizations l10n) {
  if (bytes < 1024) return '$bytes ${l10n.tr('unitB')}';
  if (bytes < 1024 * 1024) return '${formatDecimal(bytes / 1024, l10n)} ${l10n.tr('unitKB')}';
  if (bytes < 1024 * 1024 * 1024) return '${formatDecimal(bytes / (1024 * 1024), l10n)} ${l10n.tr('unitMB')}';
  return '${formatDecimal(bytes / (1024 * 1024 * 1024), l10n, digits: 2)} ${l10n.tr('unitGB')}';
}

/// Число не больше чем с [digits] знаками после запятой, разделитель — языка
/// приложения; нули в конце дробной части отбрасываются: «5», «29,6»,
/// «5,25».
String formatDecimal(double value, AppLocalizations l10n, {int digits = 1}) {
  var s = value.toStringAsFixed(digits);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '');
    if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  }
  return s.replaceAll('.', _decimalSeparator(l10n.localeCode));
}

final Map<String, String> _separators = {};

String _decimalSeparator(String code) => _separators[code] ??= () {
      try {
        final locale = Intl.verifiedLocale(code, NumberFormat.localeExists, onFailure: (_) => 'en');
        return NumberFormat.decimalPattern(locale).symbols.DECIMAL_SEP;
      } catch (_) {
        return '.';
      }
    }();

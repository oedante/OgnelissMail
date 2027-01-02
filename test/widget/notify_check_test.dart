// «Почему нет уведомлений?» (02.01.2027): условия — те же, что у службы
// доставки; экран сам ничего не отправляет.

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/focus_mode_service.dart';

import '../support/settings_harness.dart';

final _ru = AppLocalizations(const Locale('ru'));

Finder _in(String key, String text) =>
    find.descendant(of: find.byKey(ValueKey(key)), matching: find.textContaining(text));

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('всё включено — настройки не мешают', (t) async {
    final app = await pumpSettings(t, [box('a', 'ivan@example.com')], location: '/settings/notify-check');
    expect(find.text(_ru.tr('whyClear')), findsOneWidget);
    expect(_in('why_switch', _ru.tr('valueOn')), findsOneWidget);
    await doneSettings(t, app);
  });

  testWidgets('тихие часы сейчас, ящик «Без звука», папка молчит, ручная проверка — найдены', (t) async {
    final now = DateTime.now();
    final end = now.add(const Duration(hours: 2)), start = now.subtract(const Duration(hours: 2));
    final app = await pumpSettings(t, [
      box('a', 'ivan@example.com', interval: SyncInterval.manual),
      box('b', 'office@example.org'),
    ], location: '/settings/notify-check', size: const Size(400, 1600), saved: {
      'qh_enabled': true,
      'qh_start_h': start.hour, 'qh_start_m': start.minute, 'qh_end_h': end.hour, 'qh_end_m': end.minute,
      'folder_notify_off': ['b|INBOX'],
    });
    expect(_in('why_quiet', _ru.tr('whyActiveUntil').split('{').first.trim()), findsOneWidget);
    expect(_in('why_background', _ru.tr('whyManual').replaceAll('{n}', '1')), findsOneWidget);
    expect(_in('why_box_b', _ru.tr('whyFoldersOff').replaceAll('{n}', '1')), findsOneWidget);
    expect(find.text(_ru.tr('whyFound').replaceAll('{n}', '3')), findsOneWidget);
    await doneSettings(t, app);
  });

  test('фокус: следующее время доставки', () {
    const f = FocusModeState(isEnabled: true, deliveryTimes: ['18:00', '10:00', '14:00']);
    expect(f.nextDelivery(DateTime(2027, 1, 4, 11)), '14:00');
    expect(f.nextDelivery(DateTime(2027, 1, 4, 19)), '10:00', reason: 'сегодня всё прошло — завтра первое');
  });
}

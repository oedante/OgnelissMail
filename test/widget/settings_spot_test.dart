// Переход к строке (02.01.2027, docs/plan/SETTINGS_MALACHITE.md): каждая
// строка поиска по настройкам открывает страницу, на которой эта строка есть,
// — страница прокручивается к ней и подсвечивает. Переименовали или
// перенесли настройку, а поиск забыли — проверка упадёт.

import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/features/settings/settings_search.dart';
import 'package:ogneliss/features/settings/widgets/settings_spot.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';

import '../support/settings_harness.dart';

final _ru = AppLocalizations(const Locale('ru'));

/// Строки, которых на машине проверок нет: их показывает сама система
/// (dart:io Platform) или другая настройка.
const _elsewhere = {
  'dynamicColor', // Android 12+
  'allowRotation', // телефон
  'callViaSetting', 'deviceCalendar', 'deviceAddressBook', 'phoneMirrorCalendar', 'phoneMirrorContacts',
  'eventAlarmClock', 'widgetBgTitle', 'widgetMailTitle', 'widgetThemeTitle', 'runInBackground', 'bgNotifHide',
  'composeWindowTitle', 'dictationCloudSetting',
  // Строки действующего архива: без него на странице — «Создать архив».
  'archiveAuto', 'archiveCopySave', 'archiveAppSection',
};

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  for (final platform in const [TargetPlatform.android, TargetPlatform.windows]) {
    testWidgets('${platform.name}: каждая строка поиска доводит до своей строки на странице', (t) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        AppBottomBar.debugIgnoreDesktopPlatform = platform == TargetPlatform.android;
        addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
        FlutterSecureStorage.setMockInitialValues({'app_pin_hash': 'h', 'app_pin_salt': 's', 'app_pin_len': '4'});
        final app = await pumpSettings(t, [
          box('a', 'ivan@example.com', primary: true),
          box('e', 'ivan@corp.example', type: AccountType.exchange),
        ], size: platform == TargetPlatform.windows ? const Size(1280, 800) : const Size(400, 800));
        final lost = <String>[];
        for (final e in settingsEntries) {
          if (e.page || _elsewhere.contains(e.key)) continue;
          // «Область чтения» — планшет и компьютер.
          if (e.key == 'readingPane' && platform == TargetPlatform.android) continue;
          final route = e.route.replaceAll('{id}', 'a');
          app.router.go('/settings');
          await t.pump();
          SettingsSpot.aim(route, [_ru.tr(e.key), if (e.near != null) _ru.tr(e.near!)]);
          unawaited(app.router.push(route));
          var seen = false;
          for (var i = 0; i < 40 && !seen; i++) {
            if (i < 6) await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 3)));
            await t.pump(const Duration(milliseconds: 60));
            seen = find.byKey(const ValueKey('settings_spot')).evaluate().isNotEmpty;
          }
          if (!seen) lost.add('${e.key} → $route');
          SettingsSpot.request.value = null;
        }
        expect(lost, isEmpty);
        await doneSettings(t, app);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  }

  testWidgets('подсветка гаснет сама, строка видна на экране', (t) async {
    final app = await pumpSettings(t, [box('a', 'ivan@example.com')]);
    SettingsSpot.aim('/settings/mail', [_ru.tr('startupFolder')]);
    unawaited(app.router.push('/settings/mail'));
    for (var i = 0; i < 20 && find.byKey(const ValueKey('settings_spot')).evaluate().isEmpty; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
    final spot = t.getRect(find.byKey(const ValueKey('settings_spot')));
    final row = t.getRect(find.widgetWithText(ListTile, _ru.tr('startupFolder')));
    expect(spot.overlaps(row), isTrue);
    expect(row.bottom, lessThanOrEqualTo(800));
    await t.pump(const Duration(seconds: 1));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.byKey(const ValueKey('settings_spot')), findsNothing);
    await doneSettings(t, app);
  });
}

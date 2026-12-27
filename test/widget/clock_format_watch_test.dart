// Формат времени сменили в настройках телефона — экран показывает время
// по-новому после возврата в приложение (27.12.2026).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/utils/app_date_format.dart';
import 'package:ogneliss/core/utils/clock_format.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/clock_format_watch.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('возврат в приложение — время в новом формате', (tester) async {
    SharedPreferences.setMockInitialValues({});
    addTearDown(() => ClockFormat.phone = null);
    var phone24 = true, changed = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('ogneliss/time_zone'),
        (c) async => c.method == 'clock24' ? phone24 : null);
    final at = DateTime(2026, 12, 27, 14, 5);
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      builder: (_, child) => ClockFormatWatch(onChanged: () => changed++, child: child!),
      home: Scaffold(
        body: ListView(children: [Builder(builder: (c) => Text(AppDateFormat.time(c, at)))]),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('14:05'), findsOneWidget);
    expect(changed, 0, reason: 'первый ответ системы — не смена');

    phone24 = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('2:05\u202fPM'), findsOneWidget);
    expect(changed, 1);
  });
}

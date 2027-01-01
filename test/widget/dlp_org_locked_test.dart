// «Защита данных», которую требует организация (MDM require_dlp, A6): на
// экране всё включено и заперто, хотя человек раньше её выключил.

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/screens/dlp_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/security/dlp_service.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Org extends ManagedPolicyNotifier {
  @override
  ManagedPolicy build() => ManagedPolicy.fromPrefs(ref.watch(sharedPrefsProvider));
}

void main() {
  testWidgets('требование организации: всё включено, менять нечего', (t) async {
    final l10n = AppLocalizations(const Locale('ru'));
    SharedPreferences.setMockInitialValues({
      ManagedPolicy.prefKey:
          jsonEncode({'account_email': 'a@corp.example', 'require_dlp': true, 'internal_domains': 'partner.example'}),
    });
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(400, 2400);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = ProviderContainer(overrides: [
      sharedPrefsProvider.overrideWithValue(prefs),
      managedPolicyProvider.overrideWith(_Org.new),
    ]);
    addTearDown(c.dispose);
    c.read(dlpSettingsProvider.notifier)
      ..setEnabled(false)
      ..setBlockClassified(false);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const DlpSettingsScreen(),
      ),
    ));
    await t.pumpAndSettle();

    final switches = t.widgetList<Switch>(find.byType(Switch)).toList();
    expect(switches, isNotEmpty);
    for (final s in switches) {
      expect(s.value, isTrue);
      expect(s.onChanged, isNull);
    }
    expect(find.text(l10n.tr('mdmPinRequired')), findsWidgets);
    expect(find.textContaining('partner.example'), findsOneWidget);
    expect(find.byIcon(AppIcons.add), findsNothing);
  });
}

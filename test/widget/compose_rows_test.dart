// Строки шапки письма одной высоты (01.01.2027, замечание владельца: «Кому»
// выше соседних, подпись прижата к верху).
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/widgets/common/ui_zoom.dart';

import '../support/menu_harness.dart' show prefsOf, seed, settle;

/// Границы строк шапки: линии-разделители сверху и снизу.
({double height, double text}) _row(WidgetTester t, Finder text) {
  final y = t.getRect(text).center.dy;
  final lines = [for (final e in find.byType(Divider).evaluate()) t.getRect(find.byWidget(e.widget)).center.dy]..sort();
  final top = lines.lastWhere((l) => l < y), bottom = lines.firstWhere((l) => l > y);
  return (height: bottom - top, text: y - (top + bottom) / 2);
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final zoom in const [1.0, 0.9]) {
    testWidgets('«Кому» — той же высоты, что «Тема», подпись посередине (масштаб $zoom)', (t) async {
      FlutterSecureStorage.setMockInitialValues({});
      final db = await seed(accounts: 1);
      await db.update(db.accounts).write(const AccountsCompanion(type: Value(7)));
      t.view.physicalSize = const Size(438, 973) * 2;
      t.view.devicePixelRatio = 2;
      addTearDown(t.view.reset);
      final prefs = await prefsOf({'s_locale': 'ru'});
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          databaseProvider.overrideWithValue(db),
          certPinningProvider.overrideWithValue(CertificatePinningService(prefs)),
        ],
        child: MaterialApp(
          theme: UiZoom.theme(AppTheme.lightTheme(1.0), zoom),
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          builder: (context, child) => UiZoomBox(
            zoom: zoom,
            child: MediaQuery(data: UiZoom.scaleData(MediaQuery.of(context), zoom), child: child!),
          ),
          home: const ComposeScreen(accountId: 'a1'),
        ),
      ));
      await settle(t, 10);

      final to = _row(t, find.text('Кому')), subject = _row(t, find.text('Тема'));
      expect(to.height, closeTo(subject.height, 1));
      expect(to.height, inInclusiveRange(48, 52), reason: 'на экране — 48 точек и линия');
      expect(to.text.abs(), lessThan(1.5), reason: 'подпись — посередине строки');
      expect(subject.text.abs(), lessThan(1.5));

      // «Копия» — такая же строка.
      await t.tap(find.text('Копия'));
      await settle(t, 4);
      final cc = _row(t, find.text('Копия'));
      expect(cc.height, closeTo(to.height, 1));
      expect(cc.text.abs(), lessThan(1.5));

      // Касание у нижнего края строки — ввод адреса.
      final r = t.getRect(find.text('Кому'));
      await t.tapAt(Offset(r.center.dx, r.center.dy + 20));
      await settle(t, 4);
      expect(t.widget<EditableText>(find.byType(EditableText).first).focusNode.hasFocus, isTrue);

      debugDisableShadows = true;
      await t.pumpWidget(const SizedBox());
      WorkScheduler.instance.releaseHold();
      await t.pump(const Duration(minutes: 2));
      await t.runAsync(db.close);
    });
  }
}

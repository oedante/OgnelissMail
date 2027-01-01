// «Что в отчёте»: человек видит состав пакета диагностики до отправки.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/logging/diagnostics_report.dart';
import 'package:ogneliss/features/settings/widgets/report_preview.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

void main() {
  test('показанный состав — ровно то, что в архиве', () {
    final dir = Directory.systemTemp.createTempSync('report');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/ogneliss.log').writeAsStringSync('журнал');
    File('${dir.path}/ogneliss-window.log').writeAsStringSync('окно');
    File('${dir.path}/other.txt').writeAsStringSync('чужое');
    final r = DiagnosticsReport.pack('Сводка', '${dir.path}/ogneliss.log');
    final zip = ZipDecoder().decodeBytes(r.bytes);
    expect({for (final f in zip.files) f.name: f.size}, {for (final f in r.files) f.name: f.size});
    expect(r.files.map((f) => f.name), ['diagnostics.txt', 'ogneliss.log', 'ogneliss-window.log']);
    expect(utf8.decode(zip.files.first.content), r.summary);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('шторка: отказ и согласие, шрифт ×$scale', (t) async {
      final l10n = AppLocalizations(const Locale('ru'));
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final answers = <bool>[];
      final report = DiagnosticsReport.pack([for (var i = 0; i < 80; i++) 'Строка $i'].join('\n'), null);
      await t.pumpWidget(MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (c, child) =>
            MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: Builder(
            builder: (c) => Scaffold(
                body: TextButton(
                    onPressed: () async => answers.add(await showReportPreview(c, report, action: 'Отправить')),
                    child: const Text('открыть')))),
      ));
      await t.pumpAndSettle();
      await t.tap(find.text('открыть'));
      await t.pumpAndSettle();
      expect(find.text(l10n.tr('reportContentsHint')), findsOneWidget);
      expect(find.text('Отправить').hitTestable(), findsOneWidget, reason: 'кнопка видна без прокрутки');
      await t.scrollUntilVisible(find.textContaining('diagnostics.txt'), 80,
          scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)).first);
      await t.tapAt(const Offset(180, 10));
      await t.pumpAndSettle();
      expect(answers, [false]);
      await t.tap(find.text('открыть'));
      await t.pumpAndSettle();
      await t.tap(find.text('Отправить'));
      await t.pumpAndSettle();
      expect(answers, [false, true]);
      expect(t.takeException(), isNull);
    });
  }
}

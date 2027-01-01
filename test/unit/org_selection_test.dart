// Запрет копирования писем (MDM block_copy) действует везде, где текст письма,
// вложения или встречи можно выделить (ревизия 2027, этап 2).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/features/mail/widgets/linkified_text.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:ogneliss/widgets/common/org_selection.dart';

void main() {
  tearDown(() => ManagedPolicy.current = ManagedPolicy.none);

  Widget screen() => MaterialApp(
        home: Scaffold(
          body: Column(children: [
            const LetterSelectionArea(child: Text('область')),
            const LetterText('вложение'),
            LinkifiedText('письмо простым текстом', onLink: (_, _) {}, selectable: true),
          ]),
        ),
      );

  testWidgets('без запрета текст выделяется, с запретом — нет', (t) async {
    await t.pumpWidget(screen());
    expect(find.byType(SelectionArea), findsOneWidget);
    expect(find.byType(SelectableText), findsNWidgets(2));

    ManagedPolicy.current = const ManagedPolicy(blockCopy: true);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(screen());
    expect(find.byType(SelectionArea), findsNothing);
    expect(find.byType(SelectableText), findsNothing);
    for (final s in ['область', 'вложение', 'письмо простым текстом']) {
      expect(find.text(s, findRichText: true), findsOneWidget, reason: s);
    }
  });

  test('почта, календарь и архив: выделение — только через общие элементы', () {
    // Здесь запрет проверяется рядом или текст — не письмо.
    const own = {
      'mail_native_body.dart', // ManagedPolicy.current.blockCopy у вызова
      'linkified_text.dart', // там же
      'peer_certificate_dialog.dart', // отпечаток сертификата
      'archive_sheets.dart', // код восстановления архива
    };
    final bad = <String>[];
    for (final dir in ['mail', 'calendar', 'archive']) {
      for (final f in Directory('lib/features/$dir').listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart') || own.contains(f.uri.pathSegments.last)) continue;
        if (RegExp(r'\b(SelectionArea|SelectableText(\.rich)?)\(').hasMatch(f.readAsStringSync())) bad.add(f.path);
      }
    }
    expect(bad, isEmpty, reason: 'LetterSelectionArea и LetterText — lib/widgets/common/org_selection.dart');
  });
}

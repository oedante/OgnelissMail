// «Удалено · Вернуть» для задач и заметок — внизу, как у писем
// (26.12.2026): над островом кнопок, 7 секунд, одно за раз.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/undo_manager.dart';
import 'package:ogneliss/widgets/common/undo_strip.dart';

final _ru = AppLocalizations(const Locale('ru'));

void main() {
  Future<void> open(WidgetTester t, {double keyboard = 0}) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(hideUndoNotice);
    await t.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: MediaQuery(
        data: MediaQueryData(size: const Size(390, 844), viewInsets: EdgeInsets.only(bottom: keyboard)),
        // Место — как в InlineNoticeLayer.
        child: const Stack(children: [
          Scaffold(resizeToAvoidBottomInset: false),
          Positioned(left: 0, right: 0, bottom: 0, child: UndoNoticeHost()),
        ]),
      ),
    ));
  }

  testWidgets('внизу, «Вернуть» возвращает и убирает строку', (t) async {
    await open(t);
    var undone = 0;
    showUndoNotice('Задача удалена', () => undone++);
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    final text = find.text('Задача удалена');
    expect(text, findsOneWidget);
    expect(t.getCenter(text).dy, greaterThan(844 / 2), reason: 'внизу, под большим пальцем');
    await t.tap(find.text(_ru.tr('undoReturn')));
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(undone, 1);
    expect(text, findsNothing);
  });

  testWidgets('сама исчезает через 7 секунд; новая заменяет прежнюю', (t) async {
    await open(t);
    showUndoNotice('Задача удалена', () {});
    await t.pump(const Duration(seconds: 5));
    showUndoNotice('Заметка удалена', () {});
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(find.text('Задача удалена'), findsNothing);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('Заметка удалена'), findsOneWidget, reason: 'у новой свой отсчёт');
    await t.pump(EmailUndoManager.delay);
    await t.pump(const Duration(milliseconds: 400));
    expect(find.text('Заметка удалена'), findsNothing);
  });

  testWidgets('открыта клавиатура — строка над ней', (t) async {
    await open(t, keyboard: 320);
    showUndoNotice('Заметка удалена', () {});
    await t.pump();
    await t.pump(const Duration(milliseconds: 300));
    expect(t.getBottomLeft(find.text('Заметка удалена')).dy, lessThan(844 - 320));
  });
}

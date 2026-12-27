// «Удалено · Вернуть» для задач и заметок — внизу, как у писем
// (26.12.2026): над островом кнопок, 7 секунд, одно за раз.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/bottom_notices.dart';
import 'package:ogneliss/widgets/common/inline_notice.dart';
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
          Positioned(left: 0, right: 0, bottom: 0, child: BottomNoticeHost()),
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

  // Замечание владельца 27.12.2026: «Часть уведомлений сверху, а часть снизу.
  // Лучше показывать все в одном стиле снизу».
  group('ошибки и сведения — там же и в том же виде', () {
    Future<void> screen(WidgetTester t, {double keyboard = 0}) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      t.view.viewInsets = FakeViewPadding(bottom: keyboard);
      addTearDown(t.view.reset);
      addTearDown(hideUndoNotice);
      addTearDown(hideInlineNotice);
      await t.pumpWidget(MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (_, child) => InlineNoticeLayer(child: child!),
        home: const Scaffold(
          resizeToAvoidBottomInset: false,
          bottomNavigationBar: BottomObstacle(child: SizedBox(key: ValueKey('bar'), height: 96)),
        ),
      ));
      await t.pump();
    }

    Future<void> shown(WidgetTester t) async {
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      await t.pump();
    }

    final bars = find.byType(FloatingStripSurface);

    testWidgets('над нижней панелью; ошибка — с крестиком, сведения — без', (t) async {
      await screen(t);
      final top = t.getTopLeft(find.byKey(const ValueKey('bar'))).dy;
      showInlineNotice('Добавлено адресатов: 5');
      await shown(t);
      expect(bars, findsOneWidget);
      expect(t.getBottomLeft(bars).dy, inInclusiveRange(top - 24, top), reason: 'сразу над панелью');
      expect(find.byType(IconButton), findsNothing);

      showInlineError('Письмо не отправлено');
      await shown(t);
      expect(find.text('Добавлено адресатов: 5'), findsNothing);
      expect(t.getBottomLeft(bars).dy, inInclusiveRange(top - 24, top));
      await t.tap(find.byType(IconButton));
      await shown(t);
      expect(bars, findsNothing);
    });

    testWidgets('вместе с «Вернуть» — друг над другом', (t) async {
      await screen(t);
      showUndoNotice('Задача удалена', () {});
      showInlineNotice('Файл сохранён');
      await shown(t);
      final undo = t.getRect(find.ancestor(of: find.text('Задача удалена'), matching: bars));
      final info = t.getRect(find.ancestor(of: find.text('Файл сохранён'), matching: bars));
      expect(info.bottom, lessThanOrEqualTo(undo.top + 0.1));
      expect(info.left, undo.left);
      expect(info.width, undo.width);
    });

    testWidgets('открыта клавиатура — над ней', (t) async {
      await screen(t, keyboard: 320);
      showInlineError('Письмо не отправлено');
      await shown(t);
      expect(t.getBottomLeft(bars).dy, lessThanOrEqualTo(844 - 320));
      hideInlineNotice();
      await shown(t);
    });

    testWidgets('поверх открыт экран без панели — строка у нижнего края', (t) async {
      await screen(t);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('второй')))).ignore();
      await t.pumpAndSettle();
      showInlineNotice('Файл сохранён');
      await shown(t);
      expect(t.getBottomLeft(bars).dy, greaterThan(844 - 24));
      // Вернулись — строка поднялась над панелью.
      nav.pop();
      await t.pump(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 500));
      await shown(t);
      expect(t.getBottomLeft(bars).dy, lessThanOrEqualTo(844 - 96));
    });

    testWidgets('движение вниз убирает', (t) async {
      await screen(t);
      showInlineNotice('Файл сохранён');
      await shown(t);
      await t.fling(bars, const Offset(0, 60), 800);
      await shown(t);
      expect(bars, findsNothing);
    });
  });
}

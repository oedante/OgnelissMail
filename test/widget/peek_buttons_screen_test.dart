// «Настройки → Список писем → Кнопки карточки письма» (12.12.2026):
// убрать кнопку из ряда, добавить из шторки, выключить в «Ещё», вернуть как
// было. Без «Контроля» в ряду вместо «На контроль» — флаг, как в карточке.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/peek_buttons.dart';
import 'package:ogneliss/features/settings/screens/peek_buttons_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _pump(WidgetTester t, Map<String, Object> prefs) async {
  t.view.physicalSize = const Size(1080, 15000);
  t.view.devicePixelRatio = 2.5;
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({'s_locale': 'ru', ...prefs});
  final sp = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(sp)]);
  addTearDown(c.dispose);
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
      home: const PeekButtonsScreen(),
    ),
  ));
  await t.pumpAndSettle();
  return c;
}

void main() {
  testWidgets('убрать, добавить, скрыть в «Ещё», вернуть как было', (t) async {
    final c = await _pump(t, {});
    PeekButtons cfg() => c.read(peekButtonsProvider);

    // По умолчанию — прежний ряд; кнопок ряда нет среди «Ещё».
    for (final a in PeekButtons.defaultRow) {
      expect(find.byKey(ValueKey('peek_row_${a.name}')), findsOneWidget);
      expect(find.byKey(ValueKey('peek_more_${a.name}')), findsNothing);
    }
    // Ряд полон — «Добавить кнопку» недоступна; «Вернуть как было» — тоже.
    expect(t.widget<ListTile>(find.descendant(of: find.byKey(const ValueKey('peek_add')), matching: find.byType(ListTile))).onTap,
        isNull);

    await t.tap(find.byKey(const ValueKey('peek_remove_sender')));
    await t.pumpAndSettle();
    expect(cfg().row, isNot(contains(MailCardAction.sender)));
    expect(find.byKey(const ValueKey('peek_row_sender')), findsNothing);
    expect(find.byKey(const ValueKey('peek_more_sender')), findsOneWidget);

    await t.tap(find.byKey(const ValueKey('peek_add')));
    await t.pumpAndSettle();
    // В шторке — только то, чего нет в ряду.
    expect(find.byKey(const ValueKey('peek_pick_forward')), findsNothing);
    await t.scrollUntilVisible(find.byKey(const ValueKey('peek_pick_archive')), 100,
        scrollable: find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)));
    await t.tap(find.byKey(const ValueKey('peek_pick_archive')));
    await t.pumpAndSettle();
    expect(cfg().row.last, MailCardAction.archive);
    expect(find.byKey(const ValueKey('peek_row_archive')), findsOneWidget);
    expect(find.byKey(const ValueKey('peek_more_archive')), findsNothing);

    await t.tap(find.descendant(of: find.byKey(const ValueKey('peek_more_sweep')), matching: find.byType(Switch)));
    await t.pumpAndSettle();
    expect(cfg().hidden, {MailCardAction.sweep});
    final sp = await SharedPreferences.getInstance();
    expect(sp.getStringList(PeekButtonsNotifier.hiddenKey), ['sweep']);

    await t.tap(find.byKey(const ValueKey('peek_reset')));
    await t.pumpAndSettle();
    expect(cfg().isDefault, isTrue);
    expect(find.byKey(const ValueKey('peek_row_sender')), findsOneWidget);
    expect(find.byKey(const ValueKey('peek_row_archive')), findsNothing);
  });

  // 2.7.21, отзыв пользователя на форуме 15.12.2026: «Ещё» под открытым
  // письмом — без кнопок панели и настраивается здесь же.
  testWidgets('«Ещё» в открытом письме: переключатели без кнопок панели', (t) async {
    final c = await _pump(t, {});
    expect(find.text('«Ещё» в открытом письме'), findsOneWidget);
    final group = find.byKey(const ValueKey('mail_more_group'));
    expect(find.descendant(of: group, matching: find.byKey(const ValueKey('mail_more_pdf'))), findsOneWidget);
    expect(find.descendant(of: group, matching: find.text('PDF и печать')), findsOneWidget);
    expect(find.descendant(of: group, matching: find.byKey(const ValueKey('mail_more_control'))), findsOneWidget);
    for (final bar in ['reply', 'replyAll', 'forward', 'later', 'delete']) {
      expect(find.byKey(ValueKey('mail_more_$bar')), findsNothing, reason: bar);
    }

    await t.tap(find.descendant(of: find.byKey(const ValueKey('mail_more_share')), matching: find.byType(Switch)));
    await t.pumpAndSettle();
    expect(c.read(peekButtonsProvider).mailHidden, {MailMoreAction.share});
    // Карточка ленты не тронута.
    expect(c.read(peekButtonsProvider).hidden, isEmpty);
    final sp = await SharedPreferences.getInstance();
    expect(sp.getStringList(PeekButtonsNotifier.mailHiddenKey), ['share']);

    await t.tap(find.byKey(const ValueKey('peek_reset')));
    await t.pumpAndSettle();
    expect(c.read(peekButtonsProvider).mailHidden, isEmpty);
  });

  // 2.7.22 (владелец 16.12.2026): набор панели под письмом — свой; в списке
  // «Ещё» — то, чего на панели нет.
  testWidgets('«Ещё» в открытом письме: убранное с панели — здесь, поставленное — нет', (t) async {
    await _pump(t, {'mail_bar_order': ['reply', 'archive', 'more']});
    final group = find.byKey(const ValueKey('mail_more_group'));
    for (final back in ['replyAll', 'forward', 'later', 'delete']) {
      expect(find.descendant(of: group, matching: find.byKey(ValueKey('mail_more_$back'))), findsOneWidget,
          reason: back);
    }
    for (final bar in ['reply', 'archive', 'more']) {
      expect(find.byKey(ValueKey('mail_more_$bar')), findsNothing, reason: bar);
    }
  });

  testWidgets('без «Контроля» — флаг в ряду, в «Ещё» — его срок', (t) async {
    final ru = AppLocalizations(const Locale('ru'));
    await _pump(t, {'s_mail_control': false});
    expect(find.byKey(const ValueKey('peek_row_control')), findsNothing);
    expect(find.byKey(const ValueKey('peek_more_control')), findsNothing);
    expect(find.byKey(const ValueKey('mail_more_control')), findsNothing);
    expect(find.byKey(const ValueKey('peek_row_flag')), findsOneWidget);
    expect(
      find.descendant(of: find.byKey(const ValueKey('peek_more_flag')), matching: find.text(ru.tr('flagDueTitle'))),
      findsOneWidget,
    );
  });
}

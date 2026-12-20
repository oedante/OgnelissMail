// «Настройки → Открытое письмо → Кнопки под письмом» (2.7.22, владелец
// 16.12.2026: «эти кнопки нельзя изменить, а только изменить порядок»):
// ⊖ убирает кнопку в «Ещё», «Добавить кнопку» ставит на панель действие из
// «Ещё»; шесть кнопок — предел, «Ещё» не убрать; стандартный набор — снова
// радиокнопкой.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart';
import 'package:ogneliss/features/mail/providers/peek_buttons.dart';
import 'package:ogneliss/features/settings/screens/mail_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<ProviderContainer> _pump(WidgetTester t, Map<String, Object> prefs) async {
  t.view.physicalSize = const Size(1080, 6000);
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
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(onPressed: () => showMailBarOrderSheet(ctx), child: const Text('open')),
        ),
      ),
    ),
  ));
  await t.pumpAndSettle();
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
  return c;
}

void main() {
  testWidgets('убрать кнопку, добавить другую, вернуть стандартный набор', (t) async {
    final c = await _pump(t, {});
    expect(c.read(mailBarOrderProvider), MailBarOrderNotifier.leftHand);
    // Полная панель: добавить нельзя, сказано почему; у «Ещё» нет ⊖.
    expect(find.text('Уже шесть кнопок — уберите одну, чтобы добавить другую'), findsOneWidget);
    expect(t.widget<ListTile>(find.byKey(const ValueKey('mail_bar_add'))).enabled, isFalse);
    expect(find.byKey(const ValueKey('mail_bar_remove_more')), findsNothing);

    await t.tap(find.byKey(const ValueKey('mail_bar_remove_forward')));
    await t.pumpAndSettle();
    expect(c.read(mailBarOrderProvider), isNot(contains(MailMoreAction.forward)));
    expect(find.text('Уже шесть кнопок — уберите одну, чтобы добавить другую'), findsNothing);

    await t.tap(find.byKey(const ValueKey('mail_bar_add')));
    await t.pumpAndSettle();
    // В выборе — то, чего на панели нет: «Переслать» вернулся, «Ответить» — нет.
    expect(find.byKey(const ValueKey('mail_bar_pick_forward')), findsOneWidget);
    expect(find.byKey(const ValueKey('mail_bar_pick_reply')), findsNothing);
    expect(find.byKey(const ValueKey('mail_bar_pick_more')), findsNothing);
    await t.ensureVisible(find.byKey(const ValueKey('mail_bar_pick_archive')));
    await t.tap(find.byKey(const ValueKey('mail_bar_pick_archive')));
    await t.pumpAndSettle();
    expect(c.read(mailBarOrderProvider), [
      MailMoreAction.reply,
      MailMoreAction.replyAll,
      MailMoreAction.later,
      MailMoreAction.delete,
      MailMoreAction.archive,
      MailMoreAction.more,
    ]);
    expect((await SharedPreferences.getInstance()).getStringList('mail_bar_order'),
        ['reply', 'replyAll', 'later', 'delete', 'archive', 'more']);

    // Стандартно — снова шесть прежних кнопок.
    await t.tap(find.text('Стандартно: «Ответить» слева'));
    await t.pumpAndSettle();
    expect(c.read(mailBarOrderProvider), MailBarOrderNotifier.leftHand);
    expect(t.takeException(), isNull);
  });
}

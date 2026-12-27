// «Проверьте письмо» (26.12.2026, решение владельца): всё, что стоит
// проверить перед отправкой, — одним окном, а не вопросами друг за другом.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/features/compose/widgets/send_check.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

final _ru = AppLocalizations(const Locale('ru'));

const _group = SendCheckItem(icon: AppIcons.group, title: 'Рассылка', lines: ['Письмо получат 40 человек']);
const _file = SendCheckItem(
    icon: AppIcons.attach_file, title: 'Нет вложения', lines: ['В тексте — «во вложении»'], offersAttach: true);

void main() {
  SendCheckAnswer? answer;

  Future<void> open(WidgetTester t, List<SendCheckItem> items, {double scale = 1, String? sendLabel}) async {
    answer = null;
    t.view.physicalSize = const Size(360, 720);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (ctx, child) =>
          MediaQuery(data: MediaQuery.of(ctx).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
      home: Scaffold(
        body: Builder(
          builder: (ctx) => TextButton(
            onPressed: () async => answer = await showSendCheck(ctx, items, sendLabel: sendLabel),
            child: const Text('открыть'),
          ),
        ),
      ),
    ));
    await t.pump(); // строки загружены
    await t.tap(find.text('открыть'));
    await t.pumpAndSettle();
  }

  testWidgets('замечаний нет — окна нет, письмо уходит', (t) async {
    await open(t, const []);
    expect(find.byType(AlertDialog), findsNothing);
    expect(answer, SendCheckAnswer.send);
  });

  testWidgets('одно замечание — его заголовок', (t) async {
    await open(t, const [_group]);
    expect(find.text('Рассылка'), findsOneWidget);
    expect(find.text(_ru.tr('checkMessageTitle')), findsNothing);
    expect(find.text(_ru.tr('addAttachment')), findsNothing);
    await t.tap(find.text(_ru.tr('sendAnyway')));
    await t.pumpAndSettle();
    expect(answer, SendCheckAnswer.send);
  });

  testWidgets('несколько — одно окно со всеми; «Добавить вложение» и касание мимо', (t) async {
    await open(t, const [_group, _file]);
    expect(find.byType(AlertDialog), findsOneWidget);
    for (final s in [_ru.tr('checkMessageTitle'), 'Рассылка', 'Письмо получат 40 человек', 'Нет вложения']) {
      expect(find.text(s), findsOneWidget, reason: s);
    }
    await t.tap(find.text(_ru.tr('addAttachment')));
    await t.pumpAndSettle();
    expect(answer, SendCheckAnswer.attach);

    await open(t, const [_group, _file]);
    await t.tapAt(const Offset(5, 5));
    await t.pumpAndSettle();
    expect(answer, SendCheckAnswer.back, reason: 'касание мимо окна письмо не отправляет');
  });

  testWidgets('узкий телефон, крупный шрифт, длинная подпись кнопки — без переполнения', (t) async {
    await open(t, const [_group, _file], scale: 2, sendLabel: 'Отправить без шифрования');
    expect(t.takeException(), isNull);
    expect(find.text('Отправить без шифрования').hitTestable(), findsOneWidget);
  });
}

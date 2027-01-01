// Событие изменили и здесь, и на сервере: что показываем и что выбирает
// человек (ревью 30.12.2026, пункт 7).
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/models/calendar_event_model.dart';
import 'package:ogneliss/features/calendar/calendar_event_actions.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/dav/dav_merge.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  CalendarEventModel event(String title, int hour) => CalendarEventModel(
        id: 'dav_a_u',
        accountId: 'a',
        title: title,
        location: 'Ромашка',
        startTime: DateTime(2027, 1, 12, hour),
        endTime: DateTime(2027, 1, 12, hour + 1),
        createdAt: DateTime(2026),
      );

  testWidgets('спорное время сервера видно, остальное не перечисляется; три исхода', (t) async {
    final c = DavEventConflict(
        server: event('Совещание', 9), mine: event('Планёрка', 11), theirs: event('Планёрка', 9), //
        parts: {EventPart.time});
    final got = <bool?>[];
    await t.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: Builder(
          builder: (ctx) => TextButton(
              onPressed: () async => got.add(await CalendarEventActions.askEventConflict(ctx, c)),
              child: const Text('открыть'))),
    ));
    await t.pumpAndSettle();
    for (final answer in ['Моя правка', 'Как на сервере', 'Отмена']) {
      await t.tap(find.text('открыть'));
      await t.pumpAndSettle();
      expect(find.textContaining('09:00 – 10:00'), findsOneWidget);
      expect(find.text('Ромашка'), findsNothing);
      await t.tap(find.text(answer));
      await t.pumpAndSettle();
    }
    expect(got, [true, false, null]);
  });
}

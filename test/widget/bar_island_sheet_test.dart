// Панель внутри письма и контакта — островом (2.7.22, владелец 15.12.2026:
// «Давай панель внутри письма и контакта тоже сделаем островом»). Шторка
// карточки контакта: действия «Изменить · QR-код · Удалить» — островом
// поверх карточки, карточка прокручивается под ним (отступ снизу — высота
// острова). Выключатель «Панель островом» — прежняя карточка с тенью под
// прокруткой.

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/contacts/screens/contacts_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/peek_card.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/bar_island_over.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle(WidgetTester tester, {int rounds = 10}) async {
  for (var i = 0; i < rounds; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  group('BarIslandOver', () {
    testWidgets('остров у нижнего края, содержимое получает его высоту', (tester) async {
      final seen = <double>[];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(1.0),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: BarIslandOver(
              initialHeight: 10,
              island: const BarIsland(child: SizedBox(height: 80, child: Text('остров'))),
              body: (_, bottom) {
                seen.add(bottom);
                return SingleChildScrollView(
                  padding: EdgeInsets.only(bottom: bottom),
                  child: const SizedBox(height: 300, child: Text('карточка')),
                );
              },
            ),
          ),
        ),
      ));
      expect(seen.first, 10);
      await tester.pump();
      final islandH = 80 + AppBottomBar.islandMargin.vertical;
      expect(seen.last, islandH);
      final over = tester.getRect(find.byType(BarIslandOver));
      final island = tester.getRect(find.byType(BarIsland));
      expect(island.bottom, over.bottom);
      expect(island.height, islandH);
      // Карточка с отступом — над островом целиком.
      expect(over.height, 300 + islandH);
    });
  });

  group('шторка контакта', () {
    Future<AppDatabase> db() async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.contacts).insert(ContactsCompanion.insert(
            id: 'p1',
            email: 'anna.smirnova@corp.example',
            displayName: 'Анна Смирнова',
            jobTitle: const Value('Ведущий инженер'),
            phoneWork: const Value('+7 495 100-10-01'),
          ));
      return db;
    }

    for (final island in [true, false]) {
      testWidgets(island ? 'действия — островом поверх карточки' : 'без острова — карточка с тенью под прокруткой',
          (tester) async {
        tester.view.physicalSize = const Size(1080, 2340);
        tester.view.devicePixelRatio = 2.75;
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({'s_locale': 'ru', if (!island) 'phone_bar_island': false});
        final prefs = await SharedPreferences.getInstance();
        final base = (await tester.runAsync(db))!;
        await tester.pumpWidget(ProviderScope(
          overrides: [databaseProvider.overrideWithValue(base), sharedPrefsProvider.overrideWithValue(prefs)],
          child: MaterialApp(
            theme: AppTheme.lightTheme(1.0),
            locale: const Locale('ru'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            home: const ContactsScreen(),
          ),
        ));
        await _settle(tester);
        await tester.tap(find.text('Анна Смирнова').first);
        await _settle(tester);

        final qr = find.text('QR-код контакта');
        expect(qr, findsOneWidget);
        final row = find.ancestor(of: qr, matching: find.byType(PeekActionsRow));
        expect(tester.widget<PeekActionsRow>(row).island, island);
        if (island) {
          expect(find.ancestor(of: qr, matching: find.byType(BarIsland)), findsOneWidget);
          expect(find.ancestor(of: qr, matching: find.byType(BarIslandOver)), findsOneWidget);
          // Конец прокрутки карточки — выше острова: отступ снизу не меньше
          // его высоты.
          final scroll = tester.widget<SingleChildScrollView>(find
              .descendant(of: find.byType(BarIslandOver), matching: find.byType(SingleChildScrollView))
              .first);
          final islandH = tester.getSize(find.byType(BarIsland)).height;
          expect((scroll.padding! as EdgeInsets).bottom, greaterThanOrEqualTo(islandH));
        } else {
          expect(find.ancestor(of: qr, matching: find.byType(BarIsland)), findsNothing);
          expect(find.byType(BarIslandOver), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(base.close);
      });
    }
  });
}

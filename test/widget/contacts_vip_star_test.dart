// Контакты (владелец 01.01.2027): звёздочка VIP — на портрете, в строке —
// звонок и письмо.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/contacts/screens/contacts_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/ui/vip_badge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('звёздочка только у VIP и на портрете', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({'focus_mode': '{"vipEmails":["anna@corp.example"]}'});
    final prefs = await SharedPreferences.getInstance();
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final db = (await t.runAsync(() async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a1', type: 7, email: 'me@corp.example', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
      for (final (n, e) in [('Анна', 'anna@corp.example'), ('Борис', 'boris@corp.example')]) {
        await db.into(db.contacts).insert(ContactsCompanion.insert(
            id: e, accountId: const Value('a1'), email: e, displayName: n, phoneWork: const Value('+7 495 100-10-01')));
      }
      return db;
    }))!;
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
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
    for (var i = 0; i < 12; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await t.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Анна'), findsOneWidget);
    expect(find.text('Борис'), findsOneWidget);
    final star = find.descendant(of: find.byType(VipBadge), matching: find.byIcon(AppIcons.star));
    expect(star, findsOneWidget, reason: 'у Бориса звёздочки нет');
    expect(t.getCenter(star).dx, lessThan(t.getTopLeft(find.text('Анна')).dx));
    expect(find.byIcon(AppIcons.phone), findsNWidgets(2));
    expect(find.byIcon(AppIcons.mail), findsNWidgets(2));

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
    await t.runAsync(db.close);
  });
}

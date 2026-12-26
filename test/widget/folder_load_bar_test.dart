// Индикатор долгой загрузки открытой папки (2.7.23, владелец 17.12.2026:
// «Может ещё можно сделать полосу загрузки при длительной синхронизации,
// чтобы пользователь понимал, что загрузка ещё идёт»): полоса над лентой и
// «Загрузка писем: N» под названием папки — только для открытой папки и
// только если загрузка идёт дольше 2 с.

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/widgets/folder_load_bar.dart';
import 'package:ogneliss/features/mail/widgets/mail_freshness_line.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/sync/folder_load.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final acc = AccountModel(
    id: 'a1',
    type: AccountType.activesync,
    email: 'oleg@corp.example',
    displayName: 'Олег',
    username: 'oleg',
    createdAt: DateTime(2026),
  );

  testWidgets('полоса и «Загрузка писем: N» — через 2 с загрузки открытой папки', (t) async {
    final db = (await t.runAsync(() async => AppDatabase.forTesting(NativeDatabase.memory())))!;
    SharedPreferences.setMockInitialValues({});
    final prefs = (await t.runAsync(SharedPreferences.getInstance))!;
    late WidgetRef r;
    await t.pumpWidget(ProviderScope(
      overrides: [databaseProvider.overrideWithValue(db), sharedPrefsProvider.overrideWithValue(prefs)],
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
          body: Consumer(builder: (context, ref, _) {
            r = ref;
            return Column(children: [
              const FolderLoadBar(accountId: 'a1', folderId: '12'),
              FolderLoadWatch(
                accountId: 'a1',
                folderId: '12',
                builder: (_, n) => MailFreshnessLine(accounts: [acc], warnColor: Colors.red, loading: n),
              ),
            ]);
          }),
        ),
      ),
    ));
    await t.pump();
    final bar = find.byKey(const ValueKey('folder_load_bar'));
    expect(bar, findsNothing);
    expect(find.textContaining('Загрузка писем'), findsNothing);

    // Папка начала загружаться — первые 2 с ничего (быстрая проверка не
    // мелькает).
    r.read(folderLoadsProvider.notifier).state = {'a1|12': 0};
    await t.pump();
    await t.pump(const Duration(seconds: 1));
    expect(bar, findsNothing);
    await t.pump(const Duration(milliseconds: 1100));
    expect(bar, findsOneWidget);
    expect(find.textContaining('Обновление…'), findsOneWidget, reason: 'писем ещё нет');

    r.read(folderLoadsProvider.notifier).state = {'a1|12': 1250};
    await t.pump();
    expect(find.textContaining(RegExp(r'Загрузка писем: 1\s250')), findsOneWidget);

    // Загружается другая папка — у открытой индикатора нет.
    r.read(folderLoadsProvider.notifier).state = {'a1|4': 50};
    await t.pump();
    expect(bar, findsNothing);
    expect(find.textContaining('Загрузка писем'), findsNothing);

    // Снова открытая — опять через 2 с.
    r.read(folderLoadsProvider.notifier).state = {'a1|12': 50};
    await t.pump();
    expect(bar, findsNothing);
    await t.pump(const Duration(milliseconds: 2100));
    expect(bar, findsOneWidget);

    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 3));
    await t.runAsync(db.close);
  });
}

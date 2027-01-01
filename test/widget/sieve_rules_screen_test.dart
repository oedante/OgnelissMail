// Экран «Фильтры на сервере» (B3): скрипт изменили в другом месте — видно и
// решает человек; прежняя версия открывается в редакторе, а не уходит сразу.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/settings/screens/sieve_rules_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/sieve/managesieve_client.dart';
import 'package:ogneliss/services/mail/sieve/sieve_rules.dart';
import 'package:ogneliss/services/mail/sieve/sieve_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _acc = AccountModel(
    id: 'a1',
    type: AccountType.imap,
    email: 'me@example.com',
    displayName: '',
    username: 'me',
    imapServer: 'imap.example.com',
    createdAt: DateTime(2027));

const _rule = SieveRule(name: 'Отчёты', field: SieveField.from, value: 'a@x.ru', action: SieveAction.markRead);

class _Fake extends SieveService {
  _Fake(SharedPreferences p) : super(SecureStorageService(), p);
  String script = SieveRules.build(const [_rule], '', const {});
  bool conflict = false;
  final written = <String>[];

  @override
  Future<SieveState> load(AccountModel a) async {
    final parts = SieveRules.parse(script);
    return SieveState(
        scriptName: 'main',
        hasActive: true,
        rules: parts.rules,
        parts: parts,
        script: script,
        extensions: const {'imap4flags'},
        host: 'imap.example.com',
        port: 4190);
  }

  @override
  Future<String> saveRules(AccountModel a, SieveState st, List<SieveRule> rules) async {
    if (conflict) throw const SieveException('x', code: SieveService.changed);
    return script = SieveRules.build(rules, st.parts.foreign, const {});
  }

  @override
  Future<void> saveRaw(AccountModel a, SieveState st, String text, {bool force = false}) async {
    if (conflict && !force && st.script != script) throw const SieveException('x', code: SieveService.changed);
    written.add(script = text);
  }

  @override
  List<SieveVersion> previous(String accountId) => [SieveVersion('main', 'keep; # old', DateTime(2027))];
}

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db) : super(db, SecureStorageService()) {
    state = [_acc];
  }

  // База пустая: её загрузка ящик не убирает.
  @override
  set state(List<AccountModel> v) => super.state = v.isEmpty ? state : v;
}

void main() {
  final l10n = AppLocalizations(const Locale('ru'));

  Future<_Fake> pump(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final svc = _Fake(prefs);
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(() => tester.runAsync(db.close));
    await tester.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        accountsProvider.overrideWith((ref) => _Accounts(db)),
        sieveServiceProvider.overrideWithValue(svc),
      ],
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const SieveRulesScreen(accountId: 'a1'),
      ),
    ));
    await tester.pumpAndSettle();
    return svc;
  }

  testWidgets('правило изменили в другом месте — показано, как на сервере', (tester) async {
    final svc = await pump(tester);
    expect(find.text('Отчёты'), findsOneWidget);
    svc
      ..conflict = true
      ..script = SieveRules.build([_rule.copyWith(name: 'Сводки')], '', const {});
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Сводки'), findsOneWidget);
    expect(find.text(l10n.tr('sieveRuleChanged')), findsOneWidget);
  });

  Future<void> conflictInEditor(WidgetTester tester, _Fake svc) async {
    await tester.tap(find.text('main'));
    await tester.pumpAndSettle();
    svc
      ..conflict = true
      ..script = 'keep; # theirs';
    await tester.enterText(find.byType(TextField), 'keep; # mine');
    await tester.tap(find.byIcon(AppIcons.check));
    // Под окном крутится «сохраняется» — pumpAndSettle не дождался бы.
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(l10n.tr('sieveChangedTitle')), findsOneWidget);
    expect(svc.written, isEmpty);
  }

  testWidgets('скрипт целиком: «Моя правка» — записана', (tester) async {
    final svc = await pump(tester);
    await conflictInEditor(tester, svc);
    await tester.tap(find.text(l10n.tr('eventChangedMine')));
    await tester.pumpAndSettle();
    expect(svc.written, ['keep; # mine']);
  });

  testWidgets('скрипт целиком: «Как на сервере» — в редакторе их текст, сохранение работает', (tester) async {
    final svc = await pump(tester);
    await conflictInEditor(tester, svc);
    await tester.tap(find.text(l10n.tr('eventChangedTheirs')));
    await tester.pumpAndSettle();
    expect(find.text('keep; # theirs'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'keep; # both');
    await tester.tap(find.byIcon(AppIcons.check));
    await tester.pumpAndSettle();
    expect(svc.written, ['keep; # both']);
  });

  testWidgets('прежняя версия — сначала в редакторе', (tester) async {
    final svc = await pump(tester);
    await tester.tap(find.text(l10n.tr('sievePrevious')));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(AppIcons.history).last);
    await tester.pumpAndSettle();
    expect(find.text('keep; # old'), findsOneWidget);
    expect(svc.written, isEmpty);
    await tester.tap(find.byIcon(AppIcons.check));
    await tester.pumpAndSettle();
    expect(svc.written, ['keep; # old']);
  });
}

// «Подписывать письма» включено, а сертификата ящика нет (перенос на другое
// устройство, срок истёк): редактор не отправляет письмо молча без подписи —
// говорит, что нужно, и даёт выключить подпись для этого письма.
import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/services/security/mail_classification.dart';
import 'package:ogneliss/widgets/common/inline_notice.dart' show appNotice;

import '../support/menu_harness.dart' show prefsOf, seed, settle;

final _ru = AppLocalizations(const Locale('ru'));

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  testWidgets('нет сертификата — подсказка и переключатель, письмо не ушло', (t) async {
    FlutterSecureStorage.setMockInitialValues({});
    final db = await seed(accounts: 1);
    await db.update(db.accounts).write(const AccountsCompanion(type: Value(7)));
    t.view.physicalSize = const Size(400, 900) * 2;
    t.view.devicePixelRatio = 2;
    addTearDown(t.view.reset);
    final prefs = await prefsOf({'s_locale': 'ru'});
    await prefs.setBool('smime_sign_a1', true);
    await t.pumpWidget(ProviderScope(
      overrides: [
        sharedPrefsProvider.overrideWithValue(prefs),
        databaseProvider.overrideWithValue(db),
        certPinningProvider.overrideWithValue(CertificatePinningService(prefs)),
      ],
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
        home: const Scaffold(body: Text('лента')),
      ),
    ));
    await settle(t, 2);
    // После отправки редактор закрывается — под ним нужен экран.
    unawaited(Navigator.of(t.element(find.text('лента'))).push(MaterialPageRoute<void>(
        builder: (_) => const ComposeScreen(accountId: 'a1', replyToId: 'e0-0'))));
    await settle(t, 10);

    Future<List<SyncQueueData>> queue() async => (await t.runAsync(() => db.select(db.syncQueue).get()))!;

    appNotice.value = null;
    await t.tap(find.byIcon(AppIcons.send).first);
    await settle(t, 10);
    expect(appNotice.value?.text, _ru.tr('smimeNeedCert'));
    expect(find.text(_ru.tr('smimeSign')), findsOneWidget);
    expect(await queue(), isEmpty);

    // Выбор человека: без подписи — письмо уходит обычным.
    await t.tap(find.text(_ru.tr('smimeSign')));
    await settle(t, 4);
    Navigator.of(t.element(find.text(_ru.tr('smimeSign')))).pop();
    await settle(t, 6);
    await t.tap(find.byIcon(AppIcons.send).first);
    await settle(t, 14);
    for (final op in await queue()) {
      expect(op.payloadJson, contains('"sensitivity":"${const MailLabel().encode()}"'));
    }
    expect(await queue(), isNotEmpty);

    debugDisableShadows = true;
    await t.pumpWidget(const SizedBox());
    WorkScheduler.instance.releaseHold();
    await t.pump(const Duration(minutes: 2));
    await t.runAsync(db.close);
  });
}

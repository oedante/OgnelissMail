// «Службы ящика» (A7): сама шторка ничего не проверяет; нажатие — одна
// служба, кнопка — все; причина видна словами.

import 'dart:async';
import 'dart:io';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mail_engine/mail_engine.dart' show ServiceState;
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show lastSyncAtProvider;
import 'package:ogneliss/features/settings/widgets/box_services.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/service_check.dart';
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _account = AccountModel(
    id: 'a1',
    type: AccountType.imap,
    email: 'a@corp.example',
    displayName: '',
    username: 'a',
    imapServer: 'imap.corp.example',
    smtpServer: 'smtp.corp.example',
    createdAt: DateTime(2027));

class _Check extends ServiceCheck {
  _Check(super.ref);
  static final asked = <BoxService>[];
  static Completer<void>? gate;

  @override
  Future<ServiceState> probe(AccountModel a, BoxService s) async {
    asked.add(s);
    await gate?.future;
    if (s == BoxService.sending) throw const SocketException('x');
    return s == BoxService.contacts ? ServiceState.forbidden : ServiceState.available;
  }
}

class _Sync implements SyncService {
  @override
  String? accountError(String accountId) => null;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  for (final scale in [1.0, 2.0]) {
    testWidgets('проверка одной и всех, шрифт ×$scale', (t) async {
      _Check.asked.clear();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final l10n = AppLocalizations(const Locale('ru'));
      t.view.physicalSize = const Size(360, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await t.pumpWidget(ProviderScope(
        overrides: [
          sharedPrefsProvider.overrideWithValue(prefs),
          serviceCheckProvider.overrideWith(_Check.new),
          syncServiceProvider.overrideWith((_) => _Sync()),
          lastSyncAtProvider.overrideWith((_, _) => Stream.value(null)),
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
          builder: (c, child) =>
              MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
          home: Builder(
              builder: (c) => Scaffold(
                  body: TextButton(onPressed: () => showBoxServices(c, _account), child: const Text('открыть')))),
        ),
      ));
      await t.pumpAndSettle();
      await t.tap(find.text('открыть'));
      await t.pumpAndSettle();
      expect(_Check.asked, isEmpty);
      expect(find.textContaining(l10n.tr('svcUnknown')), findsWidgets);

      // Идёт проверка одной — видно, что идёт; остальные строки прежние.
      _Check.gate = Completer<void>();
      final sending = find.byKey(const ValueKey('svc_sending'));
      await t.ensureVisible(sending);
      await t.tap(sending);
      await t.pump();
      expect(find.descendant(of: sending, matching: find.byType(CircularProgressIndicator)), findsOneWidget);
      _Check.gate!.complete();
      _Check.gate = null;
      await t.pumpAndSettle();
      expect(_Check.asked, [BoxService.sending]);
      expect(find.descendant(of: sending, matching: find.textContaining(l10n.tr('svcSilent'))), findsOneWidget);
      expect(find.descendant(of: sending, matching: find.textContaining('smtp.corp.example')), findsOneWidget);

      final all = find.text(l10n.tr('svcCheckAll'));
      await t.ensureVisible(all);
      await t.tap(all);
      await t.pumpAndSettle();
      expect(_Check.asked.skip(1).toSet(), BoxService.values.toSet());
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('svc_contacts'), skipOffstage: false),
              matching: find.textContaining(l10n.tr('svcForbidden'), skipOffstage: false)),
          findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
}

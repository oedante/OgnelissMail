// B5: добавление общего ящика облачного Exchange. Разрешение на общую почту
// просится только здесь; отказ оставляет основной ящик как был.

import 'dart:convert';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/auth/screens/shared_mailbox_screen.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/settings/widgets/shared_graph_item.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/graph/graph_boxes.dart';
import 'package:ogneliss/services/mail/oauth/cross_platform_oauth.dart';
import 'package:ogneliss/services/mail/oauth/graph_tokens.dart';
import 'package:ogneliss/services/mail/oauth/oauth_service.dart';
import 'package:ogneliss/services/mail/oauth/proxy_pkce.dart' show OAuthProviderError;
import 'package:ogneliss/services/sync/sync_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _parent = AccountModel(
    id: 'me',
    type: AccountType.activesync,
    email: 'me@contoso.example',
    displayName: 'Я',
    username: 'me@contoso.example',
    exchangeServer: 'outlook.office365.com',
    exchangeAuthMethod: ExchangeAuthMethod.bearer,
    createdAt: DateTime(2027));

class _OAuth extends CrossPlatformOAuthService {
  _OAuth(this.answer);
  final OAuthResult Function() answer;
  final asked = <(String?, bool)>[];

  @override
  bool available(String providerName) => true;

  @override
  Future<OAuthResult> authenticate(String providerName, {String? loginHint, bool sharedMailboxes = false}) async {
    asked.add((loginHint, sharedMailboxes));
    return answer();
  }
}

/// Разрешение есть, как только человек прошёл вход.
class _Tokens extends GraphTokens {
  _Tokens(super.storage, super.prefs, this._oauth, {required super.httpClient});
  final _OAuth _oauth;
  bool granted = false;

  @override
  bool sharedAllowed(String ownerId) => granted;

  @override
  Future<String?> token(AccountModel a, {bool force = false}) async {
    if (_oauth.asked.isNotEmpty) granted = true;
    return 'tok';
  }
}

class _Sync implements SyncService {
  final synced = <String>[];

  @override
  Future<void> syncAccount(AccountModel account, {bool userAsked = false, bool quiet = false}) async =>
      synced.add(account.id);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late SharedPreferences prefs;
  late AppDatabase db;
  late _Sync sync;
  final l10n = AppLocalizations(const Locale('ru'));

  Future<_OAuth> pump(WidgetTester t, OAuthResult Function() answer,
      {int calendar = 200, int mail = 200, Widget? home, List<AccountModel> more = const []}) async {
    FlutterSecureStorage.setMockInitialValues({'rt_me': 'old'});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    sync = _Sync();
    final oauth = _OAuth(answer);
    final client = MockClient((r) async {
      expect(r.url.host, 'graph.microsoft.com');
      final s = r.url.path.endsWith('/calendar') ? calendar : mail;
      return http.Response(jsonEncode(s == 200 ? {'id': 'x'} : {'error': {'code': 'ErrorAccessDenied'}}), s);
    });
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      crossPlatformOAuthProvider.overrideWithValue(oauth),
      graphTokensProvider.overrideWithValue(_Tokens(SecureStorageService(), prefs, oauth, httpClient: client)),
      syncServiceProvider.overrideWithValue(sync),
    ]);
    addTearDown(container.dispose);
    await t.runAsync(() async {
      for (final a in [_parent, ...more]) {
        await container.read(accountsProvider.notifier).addAccount(a);
      }
    });
    final router = GoRouter(initialLocation: '/a/b', routes: [
      GoRoute(path: '/a', builder: (_, _) => const Scaffold(), routes: [
        GoRoute(path: 'b', builder: (_, _) => home ?? const SharedMailboxScreen(parentId: 'me')),
      ]),
    ]);
    await t.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        routerConfig: router,
      ),
    ));
    await t.pumpAndSettle();
    return oauth;
  }

  Future<void> settle(WidgetTester t) async {
    for (var i = 0; i < 5; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> add(WidgetTester t) async {
    await t.enterText(find.byType(TextField), 'sklad@contoso.example');
    await t.tap(find.text(l10n.tr('sharedCheckAndAdd')));
    await settle(t);
  }

  const granted = OAuthResult(accessToken: 'a', refreshToken: 'new', email: 'me@contoso.example');
  Iterable<AccountModel> boxes() =>
      ProviderScope.containerOf(TestWidgetsFlutterBinding.instance.rootElement!.findFirst<UncontrolledProviderScope>())
          .read(accountsProvider);

  testWidgets('согласие дано — ящик добавлен и сразу работает через Graph', (t) async {
    final oauth = await pump(t, () => granted);
    expect(find.text(l10n.tr('sharedGraphAsk')), findsOneWidget);
    expect(oauth.asked, isEmpty, reason: 'сам экран ничего у Microsoft не просит');
    await add(t);
    expect(oauth.asked, [('me@contoso.example', true)]);
    final box = boxes().singleWhere((a) => a.isSharedMailbox);
    expect(GraphBoxes.isOn(prefs, box), isTrue);
    expect(box.parentAccountId, 'me');
  });

  for (final (name, error) in [
    ('человек закрыл страницу', const OAuthProviderError('access_denied')),
    ('нужно одобрение администратора', const OAuthProviderError('consent_required', 'AADSTS90094')),
  ]) {
    testWidgets('$name — объяснение, основной ящик не тронут', (t) async {
      await pump(t, () => throw error);
      await add(t);
      expect(find.text(l10n.tr('sharedGraphConsent')), findsOneWidget);
      expect(boxes().where((a) => a.isSharedMailbox), isEmpty);
      await t.runAsync(() async => expect(await SecureStorageService().getRefreshToken('me'), 'old'));
    });
  }

  testWidgets('вошли другим человеком — не подменяем', (t) async {
    await pump(t, () => const OAuthResult(accessToken: 'a', refreshToken: 'x', email: 'other@contoso.example'));
    await add(t);
    expect(find.textContaining('other@contoso.example'), findsOneWidget);
    await t.runAsync(() async => expect(await SecureStorageService().getRefreshToken('me'), 'old'));
  });

  testWidgets('доступа к ящику нет — ящик не добавлен', (t) async {
    await pump(t, () => granted, mail: 403, calendar: 404);
    await add(t);
    expect(find.text(l10n.tr('sharedNoAccess').replaceAll('{email}', 'sklad@contoso.example')), findsOneWidget);
    expect(boxes().where((a) => a.isSharedMailbox), isEmpty);
  });

  testWidgets('ящик, добавленный раньше: нажатие — согласие и синхронизация', (t) async {
    final old = _parent.copyWith(
        id: 'shared_1', type: AccountType.exchange, email: 'sklad@contoso.example',
        sharedMailboxEmail: 'sklad@contoso.example', parentAccountId: 'me');
    final oauth = await pump(t, () => granted, more: [old], home: Scaffold(body: SharedGraphItem(account: old)));
    expect(find.text(l10n.tr('sharedGraphMove')), findsOneWidget);
    await t.tap(find.text('Microsoft Graph'));
    await settle(t);
    expect(oauth.asked, [('me@contoso.example', true)]);
    expect(sync.synced, contains('shared_1'));
  });
}

extension on Element {
  /// Первый элемент с виджетом [T] внутри — чтобы достать контейнер.
  Element findFirst<T extends Widget>() {
    Element? found;
    void visit(Element e) {
      if (found != null) return;
      if (e.widget is T) {
        e.visitChildren((c) => found ??= c);
        return;
      }
      e.visitChildren(visit);
    }

    visit(this);
    return found!;
  }
}

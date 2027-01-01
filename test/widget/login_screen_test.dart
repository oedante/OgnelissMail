// Вход по адресу (1.8.0, п. 6): адрес первым, способ — по домену. Gmail —
// кнопка «Войти через Google» (без пароля), Mail.ru — пароль приложения без
// кнопки входа через Mail.ru, «Изменить» возвращает к адресу.
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/auth/providers/auth_provider.dart';
import 'package:ogneliss/features/auth/screens/login_screen.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart' show accountsProvider;
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/data/models/account_model.dart' show EncryptionType;
import 'package:ogneliss/services/mail/mail_provider_detect.dart';
import 'package:ogneliss/services/mail/oauth/cross_platform_oauth.dart';
import 'package:ogneliss/services/mail/oauth/oauth_service.dart';
import 'package:ogneliss/services/mail/oauth/proxy_pkce.dart';
import 'package:ogneliss/services/security/managed_config.dart' show ManagedPolicy;
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Вход через Google, который Google не пускает: лимит пользователей
/// непроверенного приложения (2.5.4).
/// Сборка с клиентами служб: вход через Google, Яндекс и Microsoft есть.
class _Direct extends CrossPlatformOAuthService {
  const _Direct();

  @override
  bool available(String providerName) => true;
}

/// Сборка без клиентов служб и без сервера входа: только пароль приложения.
class _NoDirect extends CrossPlatformOAuthService {
  const _NoDirect();

  @override
  bool available(String providerName) => false;
}

class _CapOAuth extends _Direct {
  const _CapOAuth();

  @override
  Future<OAuthResult> authenticate(String providerName, {String? loginHint, bool sharedMailboxes = false}) async =>
      throw const OAuthProviderError(OAuthProviderError.userCap);
}

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  testWidgets('нет входа через службу на этой платформе — пароль приложения (Gmail, Яндекс)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    tester.view.physicalSize = const Size(400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _NoDirect()),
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
        home: const LoginScreen(),
      ),
    ));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).first, 'ivan@gmail.com');
    await tester.tap(find.text('Далее'));
    await _settle(tester);
    expect(find.text('Войти через Google'), findsNothing);
    expect(find.text('Пароль приложения'), findsOneWidget);
    expect(find.textContaining('двухэтапную проверку'), findsOneWidget);
    expect(find.text('Создать пароль приложения'), findsOneWidget);
    // Входа Google на платформе нет — календарь Google не предлагается.
    expect(find.text('Календарь и контакты Google'), findsNothing);

    await tester.tap(find.text('Изменить'));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).first, 'ivan@yandex.ru');
    await tester.tap(find.text('Далее'));
    await _settle(tester);
    expect(find.text('Войти через Яндекс'), findsNothing);
    expect(find.text('Пароль'), findsOneWidget);
    expect(find.textContaining('только по паролю приложения'), findsOneWidget);
    expect(find.text('Создать пароль приложения'), findsOneWidget);
  });

  testWidgets('Gmail (2.6.7) — пароль приложения и при доступном входе Google', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    tester.view.physicalSize = const Size(400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _CapOAuth()),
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
        home: const LoginScreen(),
      ),
    ));
    await _settle(tester);
    await tester.enterText(find.byType(TextField).first, 'ivan@gmail.com');
    await tester.tap(find.text('Далее'));
    await _settle(tester);
    // Доступа к почте через вход Google приложение не просит (письмо Google
    // 19.11.2026): сразу пароль приложения — как у iCloud.
    expect(find.text('Войти через Google'), findsNothing);
    expect(find.text('Gmail — пароль приложения'), findsOneWidget);
    expect(find.text('Пароль приложения'), findsOneWidget);
    // Три шага вместо абзаца (27.12.2026): у первых двух — своя кнопка.
    for (final n in const ['1.', '2.', '3.']) {
      expect(find.text(n), findsOneWidget);
    }
    expect(find.textContaining('двухэтапную проверку'), findsOneWidget);
    expect(find.text('Открыть настройки Google'), findsOneWidget);
    expect(find.text('Создать пароль приложения'), findsOneWidget);
    expect(find.textContaining('16 букв'), findsOneWidget);
    // Календарь и контакты — вход Google сразу после почты (по умолчанию да).
    expect(find.text('Календарь и контакты Google'), findsOneWidget);
  });

  testWidgets('адрес первым: Gmail и Mail.ru — пароль приложения', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    tester.view.physicalSize = const Size(400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _Direct()),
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
        home: const LoginScreen(),
      ),
    ));
    await _settle(tester);

    // Шаг 1: адрес. Неверный адрес — ошибка у поля, шага 2 нет.
    expect(find.text('Далее'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'ivan');
    await tester.tap(find.text('Далее'));
    await _settle(tester);
    expect(find.text('Далее'), findsOneWidget);
    expect(find.text('Введите корректный email'), findsWidgets);

    // Gmail → пароль приложения (2.6.7), страницы входа Google нет.
    await tester.enterText(find.byType(TextField).first, 'ivan@gmail.com');
    await tester.tap(find.text('Далее'));
    await _settle(tester);
    expect(find.text('Войти через Google'), findsNothing);
    expect(find.text('ivan@gmail.com'), findsOneWidget);
    expect(find.text('Пароль приложения'), findsOneWidget);

    // «Изменить» — к адресу; Mail.ru — пароль приложения, без входа через Mail.ru.
    await tester.tap(find.text('Изменить'));
    await _settle(tester);
    expect(find.text('Далее'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'ivan@bk.ru');
    await tester.tap(find.text('Далее'));
    await _settle(tester);
    expect(find.text('Пароль для внешнего приложения'), findsOneWidget);
    expect(find.text('Войти через Mail.ru'), findsNothing);

    // Пустой пароль — подсказка под полем.
    await tester.ensureVisible(find.text('Войти'));
    await tester.tap(find.text('Войти'));
    await _settle(tester);
    expect(find.text('Введите пароль'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  // 1.8.8 (замечание 29.10.2026): способ входа — плиткой, без адреса;
  // у рабочей почты — переключатель «Exchange | IMAP».
  testWidgets('«Google» → «Назад» → «IMAP»: серверы Gmail не остаются (26.12.2026)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    tester.view.physicalSize = const Size(400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _NoDirect()),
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
        home: const LoginScreen(),
      ),
    ));
    await _settle(tester);
    // Адреса ещё нет: Google — по паролю приложения, шапка — «Google».
    await tester.ensureVisible(find.text('Google'));
    await tester.tap(find.text('Google'));
    await _settle(tester);
    expect(find.text('Другая почта (IMAP)'), findsNothing);
    expect(find.byType(SegmentedButton<MailKind>), findsNothing);
    await tester.binding.handlePopRoute();
    await _settle(tester);
    // Пароль от другой почты на серверы Gmail уйти не должен.
    await tester.ensureVisible(find.text('IMAP'));
    await tester.tap(find.text('IMAP'));
    await _settle(tester);
    expect(find.text('Другая почта (IMAP)'), findsOneWidget);
    for (final f in tester.widgetList<EditableText>(find.byType(EditableText, skipOffstage: false))) {
      expect(f.controller.text, isNot(contains('gmail')));
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  testWidgets('плитки способов входа и переключатель Exchange | IMAP', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    tester.view.physicalSize = const Size(400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _Direct()),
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
        home: const LoginScreen(),
      ),
    ));
    await _settle(tester);

    // На первом шаге — плитки всех способов.
    for (final t in ['Google', 'Яндекс', 'Microsoft', 'Mail.ru', 'iCloud', 'Exchange', 'IMAP']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }

    // Exchange без адреса: шаг 2 с полем адреса и переключателем.
    await tester.ensureVisible(find.text('Exchange'));
    await tester.tap(find.text('Exchange'));
    await _settle(tester);
    expect(find.byType(SegmentedButton<MailKind>), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Адрес почты'), findsOneWidget);

    // Поле адреса не пропадает, когда адрес стал похож на настоящий.
    await tester.enterText(find.widgetWithText(TextFormField, 'Адрес почты'), 'user@ogneliss.ru');
    await _settle(tester);
    expect(find.widgetWithText(TextFormField, 'Адрес почты'), findsOneWidget);

    // IMAP — серверы домена в «Расширенных настройках».
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<MailKind>), matching: find.text('IMAP')));
    await _settle(tester);
    expect(find.text('Другая почта (IMAP)'), findsOneWidget);
    expect(find.text('imap.ogneliss.ru'), findsOneWidget);
    expect(find.text('smtp.ogneliss.ru'), findsOneWidget);

    // Обратно на Exchange.
    await tester.tap(find.descendant(of: find.byType(SegmentedButton<MailKind>), matching: find.text('Exchange')));
    await _settle(tester);
    expect(find.text('imap.ogneliss.ru'), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  testWidgets('U01: найденные серверы — на выбор, введённый вручную остаётся после «Изменить» и «Далее»', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    tester.view.physicalSize = const Size(400, 1400) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    ImapPreset at(String host) => ImapPreset(
        imapHost: host, imapPort: 993, imapEncryption: EncryptionType.ssl,
        smtpHost: host, smtpPort: 465, smtpEncryption: EncryptionType.ssl);
    MailProviderDetect.debugDetect = (_) async => const MailGuess(MailKind.exchange).withServers([
          ServerOption(at('mx1.corp.example'), ServerSource.domainFile),
          ServerOption(at('mx2.corp.example'), ServerSource.dns),
        ]);
    addTearDown(() => MailProviderDetect.debugDetect = null);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _Direct()),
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
        home: const LoginScreen(),
      ),
    ));
    await _settle(tester);
    Future<void> next(String email) async {
      await tester.enterText(find.byType(TextField).first, email);
      await tester.ensureVisible(find.text('Далее'));
      await tester.tap(find.text('Далее'));
      await _settle(tester);
    }

    Finder field(String label) => find.widgetWithText(TextFormField, label);
    String text(String label) => tester.widget<TextFormField>(field(label)).controller!.text;

    await next('user@corp.example');
    final tabs = find.byType(SegmentedButton<MailKind>);
    expect(tester.widget<SegmentedButton<MailKind>>(tabs).selected, {MailKind.exchange});
    await tester.tap(find.descendant(of: tabs, matching: find.text('IMAP')));
    await _settle(tester);
    if (field('IMAP Сервер').evaluate().isEmpty) {
      await tester.tap(find.text('Расширенные настройки'));
      await _settle(tester);
    }
    expect(text('IMAP Сервер'), 'mx1.corp.example');

    // Второй найденный сервер.
    await tester.ensureVisible(find.byKey(const ValueKey('found_servers')));
    await tester.tap(find.byKey(const ValueKey('found_servers')));
    await _settle(tester);
    expect(find.text('Из записей DNS домена'), findsOneWidget);
    await tester.tap(find.text('mx2.corp.example').last);
    await _settle(tester);
    expect(text('IMAP Сервер'), 'mx2.corp.example');
    expect(text('SMTP Сервер'), 'mx2.corp.example');

    // Свой адрес — и снова «Далее» с тем же ящиком.
    await tester.enterText(field('IMAP Сервер'), 'own.corp.example');
    await tester.tap(find.text('Изменить'));
    await _settle(tester);
    await next('user@corp.example');
    expect(tester.widget<SegmentedButton<MailKind>>(tabs).selected, {MailKind.imap});
    expect(text('IMAP Сервер'), 'own.corp.example');

    // Другой домен — серверы прежнего не остаются.
    await tester.tap(find.text('Изменить'));
    await _settle(tester);
    await next('user@other.example');
    expect(find.text('own.corp.example'), findsNothing);
    expect(tester.widget<SegmentedButton<MailKind>>(tabs).selected, {MailKind.exchange});

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  testWidgets('рабочая почта: «IMAP организации» — подсказка и логин; вход организации — пояснение (2.6.0)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    tester.view.physicalSize = const Size(400, 1400) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _Direct()),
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
        home: const LoginScreen(),
      ),
    ));
    await _settle(tester);
    expect(find.text('Личная почта'), findsOneWidget);
    expect(find.text('Рабочая почта'), findsOneWidget);

    // Вход через систему организации — по запросу.
    await tester.ensureVisible(find.byKey(const ValueKey('login_sso')));
    await tester.tap(find.byKey(const ValueKey('login_sso')));
    await _settle(tester);
    expect(find.textContaining('Keycloak'), findsOneWidget);
    // Не обещаем сделать вход: форк открытого кода или консультация.
    expect(find.descendant(of: find.byType(AlertDialog), matching: find.textContaining('форк')), findsOneWidget);
    expect(find.byKey(const ValueKey('login_sso_source')), findsOneWidget);
    expect(find.text('Связаться с нами'), findsOneWidget);
    await tester.tap(find.text('Закрыть'));
    await _settle(tester);

    // IMAP организации: подсказка администратору и поле логина.
    await tester.ensureVisible(find.byKey(const ValueKey('login_work_imap')));
    await tester.tap(find.byKey(const ValueKey('login_work_imap')));
    await _settle(tester);
    expect(find.text('IMAP организации'), findsWidgets);
    expect(find.textContaining('спросите у администратора'), findsOneWidget);
    expect(find.byKey(const ValueKey('imap_login')), findsOneWidget);

    // «Без шифрования» — только когда вход с шифрованием не удался и не
    // запрещён организацией.
    Future<bool> plainOffered() async {
      await tester.ensureVisible(find.text('SSL/TLS').first);
      await tester.tap(find.text('SSL/TLS').first);
      await _settle(tester);
      expect(find.text('STARTTLS'), findsWidgets);
      final shown = find.text('Без шифрования').evaluate().isNotEmpty;
      await tester.tapAt(const Offset(5, 5));
      await _settle(tester);
      return shown;
    }

    expect(await plainOffered(), isFalse);
    final auth = ProviderScope.containerOf(tester.element(find.byType(LoginScreen))).read(authProvider.notifier);
    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    void failed(AuthErrorKind kind) => auth.state = AuthState(status: AuthStatus.error, errorMessage: 'x', errorKind: kind);
    failed(AuthErrorKind.password);
    await _settle(tester);
    expect(await plainOffered(), isFalse);
    failed(AuthErrorKind.network);
    await _settle(tester);
    expect(await plainOffered(), isTrue);
    ManagedPolicy.current = ManagedPolicy.fromMap(const {'require_tls': true});
    addTearDown(() => ManagedPolicy.current = ManagedPolicy.none);
    failed(AuthErrorKind.generic);
    await _settle(tester);
    expect(await plainOffered(), isFalse);
  });

  testWidgets('«Войти снова»: сохранённый пароль в поле, показать его нельзя, новый — можно (18.11.2026)', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({'pwd_ic': 'abcd-efgh-ijkl-mnop'});
    final prefs = await SharedPreferences.getInstance();
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    await tester.runAsync(() => db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'ic',
          type: 1,
          email: 'ivan@icloud.com',
          displayName: 'Иван',
          username: 'ivan@icloud.com',
          createdAt: DateTime(2026),
          imapServer: const Value('imap.mail.me.com'),
          smtpServer: const Value('smtp.mail.me.com'),
        )));
    tester.view.physicalSize = const Size(400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        crossPlatformOAuthProvider.overrideWithValue(const _NoDirect()),
      ],
      child: MaterialApp.router(
        theme: AppTheme.lightTheme(1.0),
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        // Экран — когда ящики уже прочитаны из базы (как в приложении).
        routerConfig: GoRouter(routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Consumer(
              builder: (_, ref, _) =>
                  ref.watch(accountsProvider).isEmpty ? const SizedBox() : const LoginScreen(reauthAccountId: 'ic'),
            ),
          ),
        ]),
      ),
    ));
    await _settle(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(LoginScreen)));
    final pw = find.byWidgetPredicate(
        (w) => w is TextField && w.obscureText && w.controller?.text == 'abcd-efgh-ijkl-mnop');
    expect(pw, findsOneWidget, reason: 'сохранённый пароль — в поле, точками');
    expect(find.textContaining(l10n.tr('reauthSavedPassword').substring(0, 18)), findsOneWidget);
    expect(find.byTooltip(l10n.tr('showPassword')), findsNothing, reason: 'сохранённый не раскрывается');
    await tester.enterText(pw, 'new-password');
    await _settle(tester);
    expect(find.byTooltip(l10n.tr('showPassword')), findsOneWidget, reason: 'новый пароль показать можно');
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(db.close);
  });
}

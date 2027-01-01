// Свой сервер календаря и контактов (A5): ошибка — под полями, по-человечески;
// строки — откуда что берётся; помещается на узком экране с крупным шрифтом.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/features/settings/widgets/own_dav_items.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/account_services.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _acc(AccountType type, String email, {String? imap}) => AccountModel(
    id: 'a', type: type, email: email, displayName: 'Ящик', username: email, imapServer: imap, createdAt: DateTime(2026));

void main() {
  final work = _acc(AccountType.imap, 'ivanov@corp.example', imap: 'imap.corp.example');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    AppDatabase.current = null;
    AccountServices.reset();
  });

  Future<void> pump(WidgetTester t, Widget w, {double scale = 1}) async {
    t.view.physicalSize = const Size(360, 740);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('ru'),
        theme: AppTheme.lightTheme(1.0),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        builder: (c, child) =>
            MediaQuery(data: MediaQuery.of(c).copyWith(textScaler: TextScaler.linear(scale)), child: child!),
        home: Scaffold(body: SingleChildScrollView(child: w)),
      ),
    ));
    await t.pumpAndSettle();
  }

  Future<void> fill(WidgetTester t, String url, String login, String pw) async {
    final f = find.byType(TextField);
    await t.enterText(f.at(0), url);
    await t.enterText(f.at(1), login);
    await t.enterText(f.at(2), pw);
    await t.ensureVisible(find.text('Сохранить'));
    await t.tap(find.text('Сохранить'));
    await t.pumpAndSettle();
  }

  testWidgets('строки: что нашлось у почты, чего нет, что на своём сервере', (t) async {
    await pump(t, OwnDavItems(account: work));
    expect(find.text('Не найдено. Можно указать сервер'), findsNWidgets(2));
    await AccountServices.setOwn('a', MailService.calendar, url: 'https://cloud.example/dav/', login: 'me');
    await AccountServices.found(work, MailService.contacts, AccountServices.state('a', MailService.calendar),
        endpoint: 'https://dav.corp.example/');
    await pump(t, OwnDavItems(key: UniqueKey(), account: work));
    expect(find.text('cloud.example'), findsOneWidget);
    expect(find.text('dav.corp.example'), findsOneWidget);
  });

  test('у Exchange строк нет: календарь приходит с почтой', () {
    expect(OwnDavItems.available(work), isTrue);
    expect(OwnDavItems.available(_acc(AccountType.exchange, 'a@corp.example')), isFalse);
  });

  testWidgets('неверный адрес и пустой пароль — сразу, без сети; отказ сервера — понятно', (t) async {
    await pump(t, OwnDavForm(account: work, service: MailService.calendar));
    await fill(t, 'http://cloud.example', 'me', 'x');
    expect(find.text('Проверьте адрес. Он должен начинаться с https://'), findsOneWidget);
    await fill(t, 'cloud.example', 'me', '');
    expect(find.text('Логин или пароль не подошли'), findsOneWidget);
    await http.runWithClient(() => fill(t, 'cloud.example', 'me', 'x'),
        () => MockClient((r) async => http.Response('', 404)));
    expect(find.text('По этому адресу не найдено: Календарь, Контакты'), findsOneWidget);
    await http.runWithClient(() => fill(t, 'cloud.example', 'me', 'x'),
        () => MockClient((r) async => http.Response('', 401, headers: {'dav': '1'})));
    expect(find.text('Логин или пароль не подошли'), findsOneWidget);
    expect(AccountServices.own('a', MailService.calendar), isNull);
  });

  testWidgets('шрифт 200 % на экране 360 — без обрезки', (t) async {
    await pump(t, OwnDavForm(account: work, service: MailService.contacts,
        saved: (url: 'https://cloud.example/remote.php/dav/', login: 'me', password: 'x')), scale: 2);
    expect(t.takeException(), isNull);
    expect(find.text('Вернуть «Вместе с почтой»'), findsOneWidget);
  });
}

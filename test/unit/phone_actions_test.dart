// Звонок и SMS контактам с полным номером (2.7.5, просьба владельца
// 28.11.2026): SMS — только на полный номер (с кодом страны или города),
// звонок — на полный, если он есть; короткий внутренний — не для SMS.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/features/contacts/phone_actions.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/settings/screens/contacts_settings_screen.dart';
import 'package:drift/native.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';

void main() {
  test('полный номер и короткий внутренний', () {
    expect(PhoneActions.isFull('+7 910 521-40-92'), isTrue);
    expect(PhoneActions.isFull('8 (3496) 39-397'), isTrue);
    expect(PhoneActions.isFull('+44 20 7946 0958'), isTrue);
    expect(PhoneActions.isFull('12-345'), isFalse);
    expect(PhoneActions.isFull('521-40-92'), isFalse);
    expect(PhoneActions.isFull(null), isFalse);
    expect(PhoneActions.isFull('39-397 доб. 1234567890'), isFalse, reason: 'добавочный — не часть номера');
  });

  test('добавочный в записи номера — после паузы, не слитно', () {
    expect(PhoneActions.clean('+7 (3496) 39-397 доб. 123'), '+7349639397');
    expect(PhoneActions.dialString('+7 (3496) 39-397 доб. 123'), '+7349639397,123');
    expect(PhoneActions.dialString('+1 212 555 0100 ext. 12'), '+12125550100,12');
    expect(PhoneActions.dialString('+7 910 521-40-92'), '+79105214092');
    expect(PhoneActions.canSms('+7 (3496) 39-397 доб. 123'), isFalse, reason: 'это коммутатор');
  });

  test('добавочный без основного номера — через основной номер организации', () {
    expect(PhoneActions.isExtension('12-345'), isTrue);
    expect(PhoneActions.isExtension('1234'), isTrue);
    expect(PhoneActions.isExtension('521-40-92'), isFalse, reason: 'городской, 7 цифр');
    expect(PhoneActions.isExtension('+7 910 521-40-92'), isFalse);
    expect(PhoneActions.viaMain('+7 (3496) 12-34-56', '12-345'), '+73496123456,12345');
  });

  test('основной номер — только для своей организации (рабочий ящик, свой домен)', () {
    AccountModel acc(String email, AccountType type, {String? kind}) =>
        AccountModel(id: email, type: type, email: email, displayName: '', username: email,
            accountKind: kind, createdAt: DateTime(2026));
    final exchange = acc('me@north.example', AccountType.activesync);
    final gmail = acc('me@gmail.com', AccountType.imap);
    final workImap = acc('me@factory.example', AccountType.imap, kind: 'work');
    final all = [exchange, gmail, workImap];
    expect(PhoneActions.orgDomainFor('ivan@north.example', all), 'north.example');
    expect(PhoneActions.orgDomainFor('ivan@factory.example', all), 'factory.example', reason: 'отмечен «рабочим»');
    expect(PhoneActions.orgDomainFor('friend@gmail.com', all), isNull, reason: 'общедоступная почта');
    expect(PhoneActions.orgDomainFor('ivan@partner.example', all), isNull, reason: 'чужая организация');
    expect(PhoneActions.orgDomainFor(null, all), isNull, reason: 'без адреса — как есть');
    expect(PhoneActions.orgDomainFor('ivan@north.example', [gmail]), isNull);
  });

  test('основной номер запоминается по домену организации', () async {
    SharedPreferences.setMockInitialValues({});
    await PhoneActions.setMainNumber('andrey@north.example', '+7 3496 12-34-56');
    expect(await PhoneActions.mainNumberFor('Ivan@North.Example'), '+7 3496 12-34-56');
    expect(await PhoneActions.mainNumberFor('x@other.example'), isNull);
    await PhoneActions.setMainNumber('andrey@north.example', '');
    expect(await PhoneActions.mainNumberFor('ivan@north.example'), isNull);
    // Без адреса — общего номера нет.
    await PhoneActions.setMainNumber(null, '+7 3496 00-00-00');
    expect(await PhoneActions.mainNumberFor(null), isNull);
  });

  testWidgets('окно «Добавочный номер»: ввели основной — запомнили', (tester) async {
    SharedPreferences.setMockInitialValues({});
    String? result;
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('ru'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      home: Builder(builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => result = await PhoneActions.askMainNumber(context, '12-345', 'a@north.example'),
              child: const Text('открыть'),
            ),
          )),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    expect(find.textContaining('12-345'), findsOneWidget);
    expect(find.textContaining('north.example'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('phone_ext_main')), '+7 3496 12-34-56');
    await tester.tap(find.byKey(const ValueKey('phone_ext_call')));
    await tester.pumpAndSettle();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    expect(result, '+7 3496 12-34-56');
    expect(await tester.runAsync(() => PhoneActions.mainNumberFor('b@north.example')), '+7 3496 12-34-56');

    // «Набрать как есть» — пустая строка, номер не меняется.
    await tester.tap(find.text('открыть'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('phone_ext_as_is')));
    await tester.pumpAndSettle();
    expect(result, '');
  });

  test('номер для звонка и SMS', () {
    expect(PhoneActions.callNumber(['12-345', '+7 967 666-05-12']), '+7 967 666-05-12');
    expect(PhoneActions.callNumber(['12-345', null]), '12-345', reason: 'полного нет — какой есть');
    expect(PhoneActions.callNumber([null, '']), isNull);
    expect(PhoneActions.smsNumber(mobile: '+7 967 666-05-12', work: '+7 910 521-40-92'), '+7 967 666-05-12');
    expect(PhoneActions.smsNumber(mobile: null, work: '+7 910 521-40-92'), '+7 910 521-40-92');
    expect(PhoneActions.smsNumber(mobile: '', work: '12-345'), isNull);
  });

  test('номер с кодом страны — для ссылок мессенджеров', () {
    expect(PhoneActions.international('+7 910 521-40-92'), '79105214092');
    expect(PhoneActions.international('8 (910) 521-40-92'), '79105214092');
    expect(PhoneActions.international('7 910 521 40 92'), '79105214092');
    expect(PhoneActions.international('00 44 20 7946 0958'), '442079460958');
    expect(PhoneActions.international('521-40-92'), isNull, reason: 'код страны неизвестен');
    expect(PhoneActions.international('+7 (3496) 39-39-70 доб. 123'), isNull, reason: 'это коммутатор');
  });

  group('чем позвонить', () {
    const chat = PhoneApp(id: 1, mime: 'vnd.android.cursor.item/vnd.com.whatsapp.profile', label: 'Сообщение +7 910', app: 'WhatsApp');
    const voice = PhoneApp(id: 2, mime: 'vnd.android.cursor.item/vnd.com.whatsapp.voip.call', label: 'Голосовой звонок +7 910', app: 'WhatsApp');
    const video = PhoneApp(id: 3, mime: 'vnd.android.cursor.item/vnd.org.telegram.messenger.android.call.video', label: 'Видеозвонок +7 910', app: 'Telegram');
    final launched = <String>[];
    final opened = <Object?>[];
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      launched.clear();
      opened.clear();
      PhoneActions.debugLaunch = (uri) {
        launched.add('$uri');
        return true;
      };
      messenger.setMockMethodCallHandler(const MethodChannel('ogneliss/device_contacts'), (c) async {
        if (c.method == 'openData') {
          opened.add((c.arguments as Map)['id']);
          return true;
        }
        return null;
      });
    });
    tearDown(() {
      PhoneActions.debugApps = null;
      PhoneActions.debugLaunch = null;
      PhoneActions.debugCanLaunch = null;
      messenger.setMockMethodCallHandler(const MethodChannel('ogneliss/device_contacts'), null);
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Builder(builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    PhoneActions.call('+7 910 521-40-92', AppLocalizations.of(context), context: context),
                child: const Text('звонок'),
              ),
            )),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('есть звонки в мессенджерах — карточка; сообщений в ней нет', (tester) async {
      PhoneActions.debugApps = (_) => const [chat, voice, video];
      await pump(tester);
      await tester.tap(find.text('звонок'));
      await tester.pumpAndSettle();
      expect(find.text('Чем позвонить'), findsOneWidget);
      expect(find.text('Сообщение +7 910'), findsNothing);
      expect(launched, isEmpty);
      await tester.tap(find.text('Telegram'));
      await tester.pumpAndSettle();
      expect(opened, [3]);

      // Без «Всегда» — спрашивает снова.
      await tester.tap(find.text('звонок'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Телефон'));
      await tester.pumpAndSettle();
      expect(launched, ['tel:+79105214092']);
    });

    testWidgets('«Всегда звонить так» — без вопроса; нет такого звонка — телефон', (tester) async {
      PhoneActions.debugApps = (_) => const [voice, video];
      await pump(tester);
      await tester.tap(find.text('звонок'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('call_via_always')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WhatsApp'));
      await tester.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(PhoneActions.viaOf(prefs), (mime: voice.mime, app: 'WhatsApp'));

      await tester.tap(find.text('звонок'));
      await tester.pumpAndSettle();
      expect(find.text('Чем позвонить'), findsNothing);
      expect(opened, [2, 2]);

      PhoneActions.debugApps = (_) => const [];
      await tester.tap(find.text('звонок'));
      await tester.pumpAndSettle();
      expect(launched, ['tel:+79105214092']);
    });

    testWidgets('мессенджеров у номера нет — сразу звонок', (tester) async {
      PhoneActions.debugApps = (_) => const [chat];
      await pump(tester);
      await tester.tap(find.text('звонок'));
      await tester.pumpAndSettle();
      expect(launched, ['tel:+79105214092']);
    });

    testWidgets('настройка: запомненный мессенджер — в списке, «Спрашивать» — забыть', (tester) async {
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await PhoneActions.setVia(prefs, (mime: voice.mime, app: 'WhatsApp'));
      await tester.pumpWidget(ProviderScope(
        overrides: [sharedPrefsProvider.overrideWithValue(prefs), databaseProvider.overrideWithValue(db)],
        child: MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: const ContactsSettingsScreen(),
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const ValueKey('call_via')), matching: find.text('WhatsApp')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('call_via')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Спрашивать'));
      await tester.pumpAndSettle();
      expect(PhoneActions.viaOf(prefs), isNull);
      expect(find.descendant(of: find.byKey(const ValueKey('call_via')), matching: find.text('Спрашивать')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(db.close);
    });

    test('удержание: установленные мессенджеры без своих строк — «Открыть чат»', () async {
      PhoneActions.debugCanLaunch = (uri) => const {'tg', 'whatsapp'}.contains(uri.scheme);
      final all = await PhoneActions.chatsFor('8 910 521-40-92', const [chat, voice]);
      expect(all.map((c) => c.app), ['Telegram'], reason: 'WhatsApp уже есть, остальные не установлены');
      expect(all.single.uri.toString(), 'tg://resolve?phone=79105214092');
    });
  });
}

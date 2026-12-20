// Автоответ и «нет на месте» адресата (2.7.19, вопрос владельца 13.12.2026:
// «заранее прочитать автоответ пользователя в Exchange, как в контактах
// Outlook, и уведомить при написании письма и в контактах»): над строкой
// быстрого ответа — когда начали отвечать, и только у ящика Exchange.

import 'package:drift/native.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/widgets/mail_tips_strip.dart';
import 'package:ogneliss/features/mail/widgets/quick_reply_bar.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:ogneliss/services/mail/ews/ews_mail_tips.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _email = EmailModel(
  id: 'INBOX:1',
  accountId: 'a1',
  folderId: 'INBOX',
  from: const EmailAddress(email: 'anna@corp.example', displayName: 'Анна Петрова'),
  to: const [EmailAddress(email: 'me@corp.example', displayName: 'Я')],
  subject: 'Отчёт',
  receivedAt: DateTime(2026, 11, 8),
);

class _Engine extends MailEngineService {
  _Engine(SharedPreferences prefs) : super(SecureStorageService(), prefs);

  final asked = <List<String>>[];

  @override
  Future<List<MailTip>> mailTips(AccountModel account, List<String> emails) async {
    asked.add(emails);
    return [
      for (final e in emails)
        if (e == 'anna@corp.example') const MailTip(email: 'anna@corp.example', name: 'Анна Петрова', calendarAway: true),
    ];
  }
}

void main() {
  late AppDatabase db;
  late SharedPreferences prefs;
  late _Engine engine;

  Future<void> setUpWith(AccountType type) async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    engine = _Engine(prefs);
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: type.index,
        email: 'me@corp.example',
        displayName: 'Иван',
        username: 'me',
        createdAt: DateTime(2026)));
  }

  tearDown(() => db.close());

  Future<void> pump(WidgetTester t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPrefsProvider.overrideWithValue(prefs),
        mailEngineServiceProvider.overrideWithValue(engine),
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
        home: Scaffold(body: Align(alignment: Alignment.bottomCenter, child: QuickReplyBar(email: _email))),
      ),
    ));
    await t.pumpAndSettle();
  }

  const away = 'Анна Петрова — нет на месте (по календарю)';

  testWidgets('ActiveSync: начали отвечать — «нет на месте» над строкой', (t) async {
    await setUpWith(AccountType.activesync);
    await pump(t);
    // Письмо просто открыто — без запросов к серверу.
    await t.pump(const Duration(seconds: 2));
    expect(find.text(away), findsNothing);
    expect(engine.asked, isEmpty);

    await t.tap(find.byType(TextField));
    await t.pump();
    await t.pump(const Duration(milliseconds: 1100));
    await t.pumpAndSettle();
    expect(find.text(away), findsOneWidget);
    expect(engine.asked.single, ['anna@corp.example']);

    // Ушли из поля, текста нет — подсказка убрана.
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pumpAndSettle();
    expect(find.text(away), findsNothing);

    // Текст набран — подсказка снова видна и без фокуса.
    await t.enterText(find.byType(TextField), 'Добрый день');
    FocusManager.instance.primaryFocus?.unfocus();
    await t.pump();
    expect(find.byType(MailTipsStrip), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1100));
    await t.pumpAndSettle();
    expect(find.text(away), findsOneWidget);
  });

  testWidgets('не Exchange — подсказок нет и запросов нет', (t) async {
    await setUpWith(AccountType.imap);
    await pump(t);
    await t.enterText(find.byType(TextField), 'Добрый день');
    await t.pump();
    expect(find.byType(MailTipsStrip), findsNothing);
    await t.pump(const Duration(milliseconds: 1100));
    await t.pumpAndSettle();
    expect(find.text(away), findsNothing);
    expect(engine.asked, isEmpty);
  });
}

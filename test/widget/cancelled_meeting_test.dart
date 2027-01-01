// Организатор отменил встречу (iMIP CANCEL, B1): в письме — «Удалить из
// календаря», и только если она там ещё стоит.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/widgets/meeting_invite_banner.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/calendar/imip_service.dart';
import 'package:ogneliss/services/mail/dav/ical_parser.dart';
import 'package:ogneliss/services/mail/engine/mail_engine_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _acc = AccountModel(
    id: 'a1', type: AccountType.yandex, email: 'me@yandex.ru', displayName: 'Я', username: 'me', createdAt: DateTime(2027));

ImipInvite _invite({String method = 'CANCEL', String uid = 'u_1%', String extra = ''}) {
  final ics = 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nMETHOD:$method\r\nBEGIN:VEVENT\r\nUID:$uid\r\nSUMMARY:Планёрка\r\n'
      'DTSTART:20270112T070000Z\r\nDTEND:20270112T080000Z\r\nORGANIZER:mailto:boss@corp.ru\r\n'
      'ATTENDEE:mailto:me@yandex.ru\r\n${extra}END:VEVENT\r\nEND:VCALENDAR\r\n';
  final p = ICalITip.parse(ics)!;
  return ImipInvite(ics, p.method, p.event);
}

class _Imip extends ImipService {
  _Imip(super.ref);
  @override
  Future<ImipInvite?> load(AccountModel account, EmailModel email) async => _invite();
}

class _Engine implements MailEngineService {
  final deleted = <String>[];
  @override
  dynamic noSuchMethod(Invocation i) {
    switch (i.memberName) {
      case #deletesSingleOccurrence || #canWriteCalendar:
        return true;
      case #canManageMeetings:
        return false;
      case #deleteEvent:
        deleted.add(i.positionalArguments[1] as String);
        return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

class _Accounts extends AccountsNotifier {
  _Accounts(AppDatabase db) : super(db, SecureStorageService()) {
    state = [_acc];
  }
  @override
  set state(List<AccountModel> v) => super.state = v.isEmpty ? state : v;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;
  late SharedPreferences prefs;
  final engine = _Engine();

  Future<void> add(String id, DateTime at) => db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
      id: id, accountId: 'a1', title: 'Планёрка', startTime: at, endTime: at.add(const Duration(hours: 1)), createdAt: at));

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1', type: _acc.type.index, email: _acc.email, displayName: 'Я', username: 'me', createdAt: DateTime(2027)));
  });
  tearDown(() => db.close());

  final overrides = [
    databaseProvider.overrideWith((ref) => db),
    sharedPrefsProvider.overrideWith((ref) => prefs),
    accountsProvider.overrideWith((ref) => _Accounts(db)),
    mailEngineServiceProvider.overrideWithValue(engine),
    imipServiceProvider.overrideWith(_Imip.new),
  ];

  test('вся серия, одно вхождение, чужой UID и не отмена', () async {
    final c = ProviderContainer(overrides: overrides);
    addTearDown(c.dispose);
    final s = c.read(imipServiceProvider);
    await add('dav_a1_u_1%#20270112', DateTime.utc(2027, 1, 12, 7));
    await add('dav_a1_u_1%#20270113', DateTime.utc(2027, 1, 13, 7));
    await add('dav_a1_uX1zz', DateTime.utc(2027, 1, 12, 7)); // «_» и «%» — не маска
    expect((await s.cancelledEvent(_acc, _invite()))?.id, 'dav_a1_u_1%');
    final one = await s.cancelledEvent(_acc, _invite(extra: 'RECURRENCE-ID:20270113T070000Z\r\n'));
    expect(one?.id, 'dav_a1_u_1%#20270113');
    expect(await s.cancelledEvent(_acc, _invite(extra: 'RECURRENCE-ID:20270120T070000Z\r\n')), isNull);
    expect(await s.cancelledEvent(_acc, _invite(uid: 'другой')), isNull);
    expect(await s.cancelledEvent(_acc, _invite(method: 'REQUEST')), isNull);
  });

  testWidgets('кнопка удаляет встречу и исчезает', (tester) async {
    final l10n = AppLocalizations(const Locale('ru'));
    await tester.runAsync(() => add('dav_a1_u_1%', DateTime.utc(2027, 1, 12, 7)));
    await tester.pumpWidget(ProviderScope(
      overrides: overrides,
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
          body: MeetingInviteBanner(
            account: _acc,
            email: EmailModel(
              id: 'm1',
              accountId: 'a1',
              folderId: 'inbox',
              from: const EmailAddress(email: 'boss@corp.ru'),
              to: const [EmailAddress(email: 'me@yandex.ru')],
              subject: 'Отменено: Планёрка',
              sentAt: DateTime(2027),
              receivedAt: DateTime(2027),
              attachments: const [EmailAttachment(id: '1', name: 'invite.ics', mimeType: 'text/calendar', size: 1)],
            ),
          ),
        ),
      ),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    expect(find.text(l10n.tr('meetingCanceled')), findsOneWidget);
    await tester.tap(find.text(l10n.tr('removeFromCalendar')));
    await settle();
    expect(engine.deleted, ['dav_a1_u_1%']);
    expect(find.text(l10n.tr('removeFromCalendar')), findsNothing);
    expect(await tester.runAsync(() => db.select(db.calendarEvents).get()), isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
  });
}

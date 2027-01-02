// ignore_for_file: invalid_use_of_visible_for_testing_member
// Снимки для README (русские и английские): и данные, и интерфейс — на языке
// страницы. Данные вымышленные.
//   bash tool/shots/readme_shots.sh   → docs/screenshots/{ru,en}/*.webp
// Сам по себе запуск пишет в tool/shots/out/readme_*.png:
//   flutter test --no-pub tool/shots/readme_shots_test.dart --update-goldens
import 'dart:convert';
import 'dart:io' show File;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/appearance.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart' show AccountType;
import 'package:ogneliss/data/models/contact_model.dart' show ContactSource;
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/calendar/screens/calendar_screen.dart';
import 'package:ogneliss/features/contacts/screens/contacts_screen.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart' show MailBarOrderNotifier;
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/mail/screens/mail_detail_screen.dart';
import 'package:ogneliss/features/mail/screens/mail_list_screen.dart';
import 'package:ogneliss/features/my_day/my_day_screen.dart';
import 'package:ogneliss/features/tasks/screens/tasks_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/widgets/common/ui_zoom.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/main_shell.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _phone = Size(393, 852);
const _desktop = Size(1440, 900);

/// Демонстрационная база на языке [lang]: рабочий ящик Exchange и личный IMAP.
Future<AppDatabase> _demo(String lang) async {
  String t(String ru, String en) => lang == 'ru' ? ru : en;
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  final now = DateTime.now();
  final d0 = DateTime(now.year, now.month, now.day);
  final me = t('Иван Петров', 'Alex Carter');
  final mail = t('i.petrov@corp.example', 'a.carter@corp.example');

  Future<void> account(String id, AccountType type, String name, String email, int color, int order) =>
      db.into(db.accounts).insert(AccountsCompanion.insert(
            id: id, type: type.index, email: email, displayName: name, username: email, createdAt: DateTime(2026),
            colorValue: Value(color), sortOrder: Value(order), isPrimary: Value(order == 0),
            lastSyncAt: Value(now.subtract(const Duration(seconds: 20))),
          ));
  await account('a1', AccountType.exchange, me, mail, 0xFF1D4F91, 0);
  await account('a2', AccountType.imap, t('Личный', 'Personal'), t('ivan@home.example', 'alex@home.example'), 0xFFB4501E, 1);

  var order = 0;
  Future<void> folder(String acc, String id, String name, FolderType type) =>
      db.into(db.folders).insert(FoldersCompanion.insert(
            id: id, accountId: acc, displayName: name, type: Value(type.index), sortOrder: Value(order++)));
  for (final acc in const ['a1', 'a2']) {
    await folder(acc, 'inbox', t('Входящие', 'Inbox'), FolderType.inbox);
    await folder(acc, 'drafts', t('Черновики', 'Drafts'), FolderType.drafts);
    await folder(acc, 'sent', t('Отправленные', 'Sent'), FolderType.sent);
    await folder(acc, 'archive', t('Архив', 'Archive'), FolderType.archive);
    await folder(acc, 'junk', t('Спам', 'Junk'), FolderType.junk);
    await folder(acc, 'trash', t('Корзина', 'Trash'), FolderType.trash);
  }
  await folder('a1', 'c1', t('Договоры', 'Contracts'), FolderType.custom);
  await folder('a1', 'c2', t('Новый офис', 'New office'), FolderType.custom);
  await folder('a1', 'c3', t('Поставщики', 'Suppliers'), FolderType.custom);

  Future<void> letter(String id, String name, String from, String subject, String text, Duration ago,
          {String acc = 'a1', String box = 'inbox', bool read = true, bool flag = false, bool replied = false, List<(String, String, int)> files = const []}) =>
      db.into(db.emails).insert(EmailsCompanion.insert(
            id: id, accountId: acc, folderId: box, fromEmail: from, fromName: Value(name),
            toRecipients: jsonEncode([{'email': mail, 'displayName': me}]),
            subject: subject, bodyPlain: Value(text), bodyPreview: Value(text.replaceAll('\n', ' ').replaceAll('  ', ' ')),
            receivedAt: now.subtract(ago), isRead: Value(read), isFlagged: Value(flag), isReplied: Value(replied),
            hasAttachments: Value(files.isNotEmpty),
            attachmentsJson: Value(files.isEmpty ? null : jsonEncode([
              for (final (i, (n, m, s)) in files.indexed) {'id': '$id-$i', 'name': n, 'mimeType': m, 'size': s, 'isInline': false},
            ])),
          ));
  const h = Duration(hours: 1);
  const pdf = 'application/pdf';
  const xls = 'application/vnd.ms-excel';
  await letter('e1', t('Анна Смирнова', 'Emma Wilson'), 'e.wilson@corp.example',
      t('Смета на переезд в новый офис', 'Budget for the new office move'),
      t('Иван, добрый день!\n\nОтправляю смету на переезд и план рассадки. Мебель привезут 18-го, связь подключат за день до этого.\n\nПосмотрите, пожалуйста, до пятницы: в понедельник подписываем договор с перевозчиком.\n\nС уважением,\nАнна Смирнова',
        'Hi Alex,\n\nHere are the moving budget and the seating plan. Furniture arrives on the 18th, and the network will be ready the day before.\n\nCould you take a look by Friday? We sign the contract with the movers on Monday.\n\nBest regards,\nEmma Wilson'),
      const Duration(minutes: 12), read: false,
      files: [(t('Смета.xlsx', 'Budget.xlsx'), xls, 48200), (t('План рассадки.pdf', 'Seating plan.pdf'), pdf, 1258000)]);
  await letter('e2', t('Борис Орлов', 'James Miller'), 'j.miller@corp.example', t('Договор поставки № 15', 'Supply agreement No. 15'),
      t('Исправил пункт о сроках, остальное без изменений.', 'I corrected the delivery clause; the rest is unchanged.'), h * 1, read: false,
      files: [(t('Договор.pdf', 'Agreement.pdf'), pdf, 320000)]);
  await letter('e3', t('Марина', 'Kate'), 'kate@home.example', t('Билеты в театр', 'Theatre tickets'),
      t('Взяла на субботу, начало в 19:00. Встретимся у входа?', 'Got them for Saturday, 7 pm. Meet at the entrance?'), h * 2, acc: 'a2');
  await letter('e4', t('Вера Белова', 'Sofia Brown'), 's.brown@corp.example', t('Планёрка переносится на 11:00', 'Stand-up moved to 11:00'),
      t('Коллеги, встречаемся в той же переговорной.', 'Same meeting room, everyone.'), const Duration(hours: 19), flag: true);
  await letter('e5', t('Служба поддержки', 'IT support'), 'helpdesk@corp.example', t('Заявка № 4821 выполнена', 'Request 4821 is resolved'),
      t('Принтер на третьем этаже снова работает.', 'The printer on the third floor is working again.'), const Duration(hours: 21));
  await letter('e6', t('Олег Кузнецов', 'Daniel Reed'), 'd.reed@corp.example', t('График отпусков на лето', 'Summer vacation schedule'),
      t('Внесите, пожалуйста, даты до конца месяца.', 'Please add your dates by the end of the month.'), const Duration(hours: 46), replied: true);
  await letter('e7', t('Фотостудия «Кадр»', 'Frame Photo Studio'), 'hello@frame.example', t('Ваши фотографии готовы', 'Your photos are ready'),
      t('Альбом можно забрать в любой день с 10 до 20.', 'You can pick up the album any day from 10 to 8.'), const Duration(hours: 50), acc: 'a2');
  await letter('e8', t('Елена Соколова', 'Laura Hughes'), 'l.hughes@corp.example', t('Новый сотрудник с понедельника', 'New colleague starting Monday'),
      t('Знакомьтесь: Павел, дизайнер. Сядет рядом с вами.', 'Meet Paul, our designer. He will sit next to you.'), const Duration(hours: 71));
  await letter('e9', t('Анна Смирнова', 'Emma Wilson'), 'e.wilson@corp.example', t('Итоги встречи с перевозчиком', 'Notes from the movers meeting'),
      t('Коротко: два рейса, упаковка включена.', 'In short: two trips, packing included.'), const Duration(hours: 75));

  Future<void> event(String id, String title, int day, int hh, int mm, int len, int color, String? where) =>
      db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
            id: id, accountId: 'a1', title: title, location: Value(where),
            startTime: d0.add(Duration(days: day, hours: hh, minutes: mm)),
            endTime: d0.add(Duration(days: day, hours: hh, minutes: mm + len)),
            createdAt: now, colorValue: Value(color)));
  const blue = 0xFF4A78B0, green = 0xFF5B8C5A, violet = 0xFF7E5E9E, brown = 0xFFB0703F;
  final room = t('Переговорная 4', 'Room 4');
  await event('c1', t('Планёрка отдела', 'Team stand-up'), 0, 11, 0, 30, blue, room);
  await event('c2', t('Обед с Борисом', 'Lunch with James'), 0, 13, 0, 60, green, t('Кафе «Липа»', 'Linden Café'));
  await event('c3', t('Звонок поставщику', 'Call with the supplier'), 0, 16, 30, 30, violet, null);
  await event('c4', t('Осмотр нового офиса', 'New office walkthrough'), 1, 10, 0, 90, blue, t('Садовая, 12', '12 Garden Street'));
  await event('c5', t('Созвон с дизайнером', 'Design review'), 1, 15, 0, 60, violet, t('Онлайн', 'Online'));
  await event('c6', t('Бюджет на квартал', 'Quarterly budget'), 2, 14, 0, 90, brown, room);
  await event('c7', t('Собеседование', 'Interview'), 3, 12, 0, 60, green, room);

  Future<void> task(String id, String title, DateTime? due, {int priority = 1, bool flag = false}) =>
      db.into(db.tasks).insert(TasksCompanion.insert(
            id: id, accountId: 'a1', title: title, createdAt: now, dueDate: Value(due), priority: Value(priority), isFlagged: Value(flag)));
  await task('t1', t('Проверить смету на переезд', 'Review the moving budget'), d0, priority: 2, flag: true);
  await task('t2', t('Ответить Борису по договору', 'Reply to James about the agreement'), d0);
  await task('t3', t('Заказать пропуска', 'Order access cards'), d0.add(const Duration(days: 1)));
  await task('t4', t('Подготовить слайды к бюджету', 'Prepare budget slides'), d0.add(const Duration(days: 2)), priority: 2);
  await task('t5', t('Внести даты отпуска', 'Add vacation dates'), d0.add(const Duration(days: 4)));
  await task('t6', t('Выбрать кофемашину', 'Choose a coffee machine'), null);

  Future<void> person(String id, String name, String title, String phone, {bool fav = false}) =>
      db.into(db.contacts).insert(ContactsCompanion.insert(
            id: id, accountId: const Value('a1'), email: '$id@corp.example', displayName: name, jobTitle: Value(title),
            phoneWork: Value(phone), source: Value(ContactSource.exchangeGal.index), isFavorite: Value(fav)));
  await person('p1', t('Анна Смирнова', 'Emma Wilson'), t('Офис-менеджер', 'Office manager'), '+1 202 555 0101');
  await person('p2', t('Борис Орлов', 'James Miller'), t('Юрист', 'Lawyer'), '+1 202 555 0102');
  return db;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 14; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Точки «●» у ящиков в шапке ленты: в Roboto приложения знака нет, на
/// устройстве его берут из системного шрифта, а в тесте — из DejaVu.
const _dots = 'ReadmeDots';
ThemeData _theme(bool dark) {
  // Основной вид приложения («Малахит», 02.01.2027).
  const look = Appearance(preset: ThemePreset.malachite);
  final t = dark ? AppTheme.darkTheme(1.0, appearance: look) : AppTheme.lightTheme(1.0, appearance: look);
  return t.copyWith(textTheme: t.textTheme.apply(fontFamilyFallback: const [_dots]));
}

void main() {
  setUpAll(() async {
    final f = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
    if (!f.existsSync()) return;
    await (FontLoader(_dots)..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())))).load();
  });
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  for (final lang in const ['ru', 'en']) {
    for (final (name, path, dark, desktop) in const [
      ('mail', '/mail', false, false),
      ('message', '/message', false, false),
      ('calendar', '/calendar', false, false),
      ('my-day', '/my-day', false, false),
      ('menu', '/mail', false, false),
      ('tasks', '/tasks', false, false),
      ('dark', '/mail', true, false),
      ('desktop', '/mail', false, true),
    ]) {
      testWidgets('README $lang $name', (tester) async {
        SharedPreferences.setMockInitialValues({
          's_active_account': 'a1', 'reading_pane_asked_v1': true, 'drawer_favorites_merged_v1': true,
          'mail_bar_order': [for (final a in MailBarOrderNotifier.leftHand) a.name],
        });
        FlutterSecureStorage.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(() => _demo(lang)))!;
        tester.view.devicePixelRatio = 2;
        tester.view.physicalSize = (desktop ? _desktop : _phone) * 2;
        addTearDown(tester.view.reset);
        AppBottomBar.debugIgnoreDesktopPlatform = !desktop;
        addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
        debugDisableShadows = false;
        final router = GoRouter(initialLocation: path, routes: [
          ShellRoute(
            builder: (_, _, child) => MainShell(child: child),
            routes: [
              GoRoute(path: '/mail', builder: (_, _) => const MailListScreen()),
              GoRoute(path: '/calendar', builder: (_, _) => const CalendarScreen()),
              GoRoute(path: '/contacts', builder: (_, _) => const ContactsScreen()),
              GoRoute(path: '/tasks', builder: (_, _) => const TasksScreen()),
              GoRoute(path: '/my-day', builder: (_, _) => const MyDayScreen()),
            ],
          ),
          GoRoute(path: '/message', builder: (_, _) => const MailDetailScreen(emailId: 'e1', accountId: 'a1')),
        ]);
        await tester.pumpWidget(ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            sharedPrefsProvider.overrideWithValue(prefs),
            // Лента «Все ящики»: рабочий и личный вместе.
            if (path == '/mail') allAccountsModeProvider.overrideWith((ref) => true),
          ],
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: _theme(dark),
            locale: Locale(lang),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            routerConfig: router,
            builder: (context, child) {
              final mq = MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling);
              final zoom = UiZoom.auto(mq.size, 1.0);
              UiZoom.current = zoom;
              return MediaQuery(
                data: mq,
                child: UiZoomBox(zoom: zoom, child: MediaQuery(data: UiZoom.scaleData(mq, zoom), child: child!)),
              );
            },
          ),
        ));
        await _settle(tester);
        if (name == 'menu') {
          ProviderScope.containerOf(tester.element(find.byType(MainShell))).read(mailDrawerRequestProvider.notifier).state++;
          await _settle(tester);
        }
        if (desktop) {
          await tester.tap(find.text(lang == 'ru' ? 'Смета на переезд в новый офис' : 'Budget for the new office move').first);
          final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
          await mouse.addPointer(location: Offset.zero);
          await _settle(tester);
        }
        try {
          await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/readme_${lang}_$name.png'));
        } finally {
          debugDisableShadows = true;
        }
        await tester.pumpWidget(const SizedBox());
        WorkScheduler.instance.releaseHold();
        await tester.pump(const Duration(minutes: 2));
        router.dispose();
        await tester.runAsync(db.close);
      });
    }
  }
}

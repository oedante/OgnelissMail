// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_protected_member
// tool/shots/shots_test.dart
// Снимки экранов в разных темах и языках — чтобы видеть вид без телефона
// (1.8.0: «воздушный» вид, длинные переводы, письмо справа налево).
//   flutter test tool/shots --update-goldens   → tool/shots/out/*.png
// Обычный `flutter test` (папка test/) эти снимки не запускает.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show RenderFittedBox, RenderParagraph;
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:ogneliss/core/navigation/app_router.dart' show appRouterProvider;

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/appearance.dart';
import 'package:ogneliss/core/theme/tokens.dart';
import 'package:ogneliss/core/theme/ui_font_loader.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart' show AccountType;
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/models/contact_model.dart' show ContactSource;
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/archive/screens/archive_screen.dart';
import 'package:ogneliss/features/auth/screens/login_screen.dart';
import 'package:ogneliss/features/settings/screens/appearance_screen.dart';
import 'package:ogneliss/features/settings/screens/notifications_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/mail_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/advanced_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/permissions_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/swipe_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/accessibility_screen.dart';
import 'package:ogneliss/features/settings/screens/experimental_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/sync_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/tasks_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/vip_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/contacts_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/templates_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/accounts_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/calendar_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/data_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/privacy_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/profile_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/widgets_settings_screen.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/features/mail/screens/conversation_screen.dart';
import 'package:ogneliss/features/mail/screens/mail_detail_screen.dart';
import 'package:ogneliss/features/mail/screens/mail_list_screen.dart';
import 'package:ogneliss/features/mail/widgets/email_list_tile.dart';
import 'package:ogneliss/features/mail/widgets/flag_due_sheet.dart' show pickFlagDue;
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/features/settings/screens/settings_screen.dart';
import 'package:ogneliss/features/settings/screens/account_screen.dart';
import 'package:ogneliss/features/my_day/my_day_screen.dart';
import 'package:ogneliss/features/calendar/screens/calendar_screen.dart';
import 'package:ogneliss/features/tasks/screens/tasks_screen.dart';
import 'package:ogneliss/features/contacts/screens/contacts_screen.dart';
import 'package:ogneliss/features/notes/screens/notes_screen.dart';
import 'package:ogneliss/features/assignments/assignments_screen.dart';
import 'package:ogneliss/features/assignments/assignments_summary_screen.dart';
import 'package:ogneliss/features/assignments/assign_sheet.dart' show showAssignSheet;
import 'package:ogneliss/features/assignments/project_editor.dart' show ProjectEditorScreen;
import 'package:ogneliss/features/assignments/assignment_screen.dart';
import 'package:ogneliss/services/assignments/assignment_codec.dart';
import 'package:ogneliss/services/assignments/assignment_store.dart';
import 'package:ogneliss/features/my_day/weather_strip.dart' show weatherShownProvider;
import 'package:ogneliss/features/my_day/weather_view.dart' show showWeatherSheet;
import 'package:ogneliss/services/weather/weather_service.dart';
import 'package:ogneliss/services/weather/weather_symbols.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/l10n/strings_store.dart';
import 'package:ogneliss/services/archive/archive_container.dart';
import 'package:ogneliss/services/archive/archive_db.dart';
import 'package:ogneliss/services/archive/archive_vault.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/widgets/common/hero_email_transition.dart';
import 'package:ogneliss/widgets/common/ui_zoom.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/main_shell.dart';
import 'package:ogneliss/widgets/navigation/system_strip.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart' show MailBarOrderNotifier;
import 'package:ogneliss/widgets/ui/action_sheet.dart';
import 'package:ogneliss/widgets/ui/app_menu_button.dart';
import 'package:ogneliss/widgets/ui/confirm_dialog.dart';
import 'package:ogneliss/widgets/ui/section_band.dart';
import 'package:ogneliss/widgets/ui/settings_group.dart';
import 'package:ogneliss/widgets/ui/wheel_pickers.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ogneliss/features/auth/screens/license_agreement_screen.dart';
import 'package:ogneliss/widgets/ui/theme_quick_switch.dart';
import 'package:ogneliss/features/contacts/phone_actions.dart';
import 'package:ogneliss/services/rules/starter_set.dart';
import 'package:ogneliss/services/speech/dictation.dart';
import 'package:ogneliss/widgets/common/text_scale_cap.dart';

/// Темы снимков: светлая, тёмная, AMOLED, высокий контраст.
final _themes = <String, ThemeData Function()>{
  'light': () => AppTheme.lightTheme(1.0),
  'dark': () => AppTheme.darkTheme(1.0),
  'amoled': () => AppTheme.amoledTheme(1.0),
  'contrast': () => AppTheme.lightTheme(1.0, highContrast: true),
};

/// Телефон 393 × 852 (Pixel 8 / iPhone 15), снимок вдвое плотнее.
const _phone = Size(393, 852);

Future<AppDatabase> _db() async {
  final db = AppDatabase.forTesting(NativeDatabase.memory());
  await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a1',
        type: 7,
        email: 'i.petrov@corp.example',
        displayName: 'Иван Петров',
        username: 'i.petrov',
        createdAt: DateTime(2026),
        // Обычный вид шапки: «Обновлено сейчас».
        lastSyncAt: Value(DateTime.now()),
      ));
  await db.into(db.folders).insert(FoldersCompanion.insert(
        id: 'inbox',
        accountId: 'a1',
        displayName: 'Входящие',
        type: Value(FolderType.inbox.index),
      ));
  return db;
}

/// Встречи на неделю, задачи, контакты организации и заметки — для снимков
/// разделов телефона в презентациях (2.6.8).
Future<void> _demoPim(AppDatabase db) async {
  final now = DateTime.now();
  final d0 = DateTime(now.year, now.month, now.day);
  Future<void> ev(String id, String title, int day, int h, int m, int len, int color, {String? where}) =>
      db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
            id: id,
            accountId: 'a1',
            title: title,
            location: Value(where),
            startTime: d0.add(Duration(days: day, hours: h, minutes: m)),
            endTime: d0.add(Duration(days: day, hours: h, minutes: m + len)),
            createdAt: now,
            colorValue: Value(color),
          ));
  await ev('c1', 'Планёрка отдела', 0, 10, 0, 60, 0xFF4A78B0, where: 'Переговорная 4');
  await ev('c2', 'Звонок поставщику', 0, 15, 0, 30, 0xFF5B8C5A);
  await ev('c3', 'Созвон с ООО «Ромашка»', 1, 11, 0, 60, 0xFF7E5E9E, where: 'Онлайн');
  await ev('c4', 'Обзор проекта «Склад»', 1, 16, 0, 60, 0xFFB0703F, where: 'Переговорная 2');
  await ev('c5', 'Приёмка насосной станции № 3', 2, 9, 30, 120, 0xFF4A78B0, where: 'Насосная станция № 3');
  await ev('c6', 'Совещание по бюджету', 3, 14, 0, 90, 0xFF7E5E9E, where: 'Переговорная 4');
  await ev('c7', 'Обучение по охране труда', 4, 10, 0, 120, 0xFF5B8C5A, where: 'Учебный класс');
  Future<void> task(String id, String title, DateTime? due, {int priority = 1, bool flag = false, int status = 0}) =>
      db.into(db.tasks).insert(TasksCompanion.insert(
            id: id,
            accountId: 'a1',
            title: title,
            createdAt: now,
            dueDate: Value(due),
            priority: Value(priority),
            isFlagged: Value(flag),
            status: Value(status),
          ));
  await task('t1', 'Отчёт за октябрь', d0, priority: 2, flag: true);
  await task('t2', 'Ответить Борису по договору', d0);
  await task('t3', 'Подготовить презентацию для совещания', d0.add(const Duration(days: 1)));
  await task('t4', 'Согласовать смету по ремонту', d0.add(const Duration(days: 2)), priority: 2);
  await task('t5', 'Заказать пропуска для подрядчика', d0.add(const Duration(days: 3)));
  await task('t6', 'Узнать у коллеги про акт', d0.subtract(const Duration(days: 1)));
  await task('t7', 'Проверить график отпусков', null);
  Future<void> person(String id, String name, String email, String title, String dept, String phone) =>
      db.into(db.contacts).insert(ContactsCompanion.insert(
            id: id,
            accountId: const Value('a1'),
            email: email,
            displayName: name,
            jobTitle: Value(title),
            department: Value(dept),
            company: const Value('ООО «Пример»'),
            phoneWork: Value(phone),
            source: Value(ContactSource.exchangeGal.index),
          ));
  await person('p1', 'Анна Смирнова', 'anna.smirnova@corp.example', 'Ведущий инженер', 'Отдел эксплуатации', '+7 495 100-10-01');
  await person('p2', 'Борис Орлов', 'b.orlov@corp.example', 'Юрист', 'Юридический отдел', '+7 495 100-10-02');
  await person('p3', 'Вера Белова', 'v.belova@corp.example', 'Экономист', 'Финансовый отдел', '+7 495 100-10-03');
  await person('p4', 'Дмитрий Кузнецов', 'd.kuznetsov@corp.example', 'Кладовщик', 'Склад', '+7 495 100-10-04');
  await person('p5', 'Елена Соколова', 'e.sokolova@corp.example', 'Специалист по кадрам', 'Отдел кадров', '+7 495 100-10-05');
  await person('p6', 'Олег Кузнецов', 'o.kuznetsov@corp.example', 'Начальник отдела', 'Отдел эксплуатации', '+7 495 100-10-06');
  await person('p7', 'Мария Иванова', 'm.ivanova@corp.example', 'Главный бухгалтер', 'Бухгалтерия', '+7 495 100-10-07');
  await person('p8', 'Сергей Волков', 's.volkov@corp.example', 'Инженер по охране труда', 'Служба охраны труда', '+7 495 100-10-08');
  Future<void> note(String id, String title, String body, int daysAgo) => db.into(db.notes).insert(NotesCompanion.insert(
        id: id,
        accountId: const Value('a1'),
        title: Value(title),
        body: Value(body),
        createdAt: now.subtract(Duration(days: daysAgo)),
        modifiedAt: now.subtract(Duration(days: daysAgo)),
      ));
  await note('n1', 'Вопросы к планёрке', 'Сроки ремонта насосной станции; график отпусков; закупка оборудования.', 0);
  await note('n2', 'Контакты подрядчика', 'ООО «Ромашка», менеджер — Павел, +7 495 200-20-20.', 1);
  await note('n3', 'Список на приёмку', 'Акт, паспорта оборудования, схема подключения, протокол испытаний.', 2);
  await note('n4', 'Идеи по отчёту', 'Добавить сравнение с прошлым годом и график затрат по месяцам.', 4);
  await note('n5', 'Командировка в Казань', 'Билеты, гостиница, программа визита на завод.', 7);
}

/// Письмо для снимков экрана письма и ответа.
Future<void> _letter(AppDatabase db) => db.into(db.emails).insert(EmailsCompanion.insert(
      id: 'e1',
      accountId: 'a1',
      folderId: 'inbox',
      fromEmail: 'anna.smirnova@corp.example',
      fromName: const Value('Анна Смирнова'),
      toRecipients: '[{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]',
      ccJson: const Value('[{"email":"o.kuznetsov@corp.example","displayName":"Олег Кузнецов"}]'),
      subject: 'Смета по ремонту насосной станции',
      bodyPlain: const Value('Иван, добрый день!\n\nНаправляю смету по ремонту насосной станции № 3. '
          'Прошу согласовать до пятницы.\n\nС уважением,\nАнна Смирнова\nОтдел эксплуатации'),
      bodyPreview: const Value('Иван, добрый день! Направляю смету по ремонту насосной станции № 3.'),
      receivedAt: DateTime(2026, 10, 27, 9, 41),
      isRead: const Value(true),
    ));

/// Ещё письма во «Входящих» — для снимка ленты рядом с письмом.
Future<void> _inbox(AppDatabase db) async {
  final now = DateTime.now();
  final rows = [
    ('m1', 'Борис Орлов', 'b.orlov', 'Re: Договор поставки № 15', 'Иван Петрович, направляю исправленную редакцию договора.', 1, false, false),
    ('m2', 'Вера Белова', 'v.belova', 'Совещание в четверг', 'Переносим на 11:00, переговорная 4.', 3, true, true),
    ('m3', 'Сервис-деск', 'helpdesk', 'Заявка № 4821 выполнена', 'Ваша заявка на замену картриджа выполнена.', 26, true, false),
    ('m4', 'Олег Кузнецов', 'o.kuznetsov', 'График отпусков на 2027 год', 'Коллеги, прошу до пятницы внести даты отпусков.', 50, true, false),
  ];
  for (final (id, name, mail, subject, preview, hours, read, flagged) in rows) {
    await db.into(db.emails).insert(EmailsCompanion.insert(
          id: id,
          accountId: 'a1',
          folderId: 'inbox',
          fromEmail: '$mail@corp.example',
          fromName: Value(name),
          toRecipients: '[{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]',
          subject: subject,
          bodyPreview: Value(preview),
          receivedAt: now.subtract(Duration(hours: hours)),
          isRead: Value(read),
          isFlagged: Value(flagged),
        ));
  }
}

/// Своя дата флажка для снимков: послезавтра, 15:30.
DateTime _flagAt() {
  final n = DateTime.now();
  return DateTime(n.year, n.month, n.day + 2, 15, 30);
}

/// Ящик Exchange (EWS) для снимков 4.60: приглашение на встречу, письмо с
/// флажком на своё время и обычные письма.
Future<AppDatabase> _ewsDb() async {
  final db = await _db();
  await (db.update(db.accounts)..where((a) => a.id.equals('a1')))
      .write(AccountsCompanion(type: Value(AccountType.exchange.index)));
  await _inbox(db);
  final now = DateTime.now();
  final start = DateTime(now.year, now.month, now.day + 1, 11);
  await db.into(db.emails).insert(EmailsCompanion.insert(
        id: 'inv',
        accountId: 'a1',
        folderId: 'inbox',
        fromEmail: 'v.belova@corp.example',
        fromName: const Value('Вера Белова'),
        toRecipients: '[{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]',
        subject: 'Планёрка отдела',
        bodyPlain: const Value('Коллеги, обсудим план на январь.'),
        bodyPreview: const Value('Коллеги, обсудим план на январь.'),
        receivedAt: now.subtract(const Duration(minutes: 20)),
        meetingJson: Value(jsonEncode({
          'class': 'IPM.Schedule.Meeting.Request',
          'start': start.toUtc().toIso8601String(),
          'end': start.add(const Duration(hours: 1)).toUtc().toIso8601String(),
          'location': 'Переговорная 4',
          'organizer': 'v.belova@corp.example',
          'responseRequested': true,
          'uid': 'UID-1',
        })),
      ));
  await db.into(db.emails).insert(EmailsCompanion.insert(
        id: 'fl',
        accountId: 'a1',
        folderId: 'inbox',
        fromEmail: 'b.orlov@corp.example',
        fromName: const Value('Борис Орлов'),
        toRecipients: '[{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]',
        subject: 'Протокол совещания',
        bodyPlain: const Value('Иван, проверьте, пожалуйста, протокол.'),
        bodyPreview: const Value('Иван, проверьте, пожалуйста, протокол.'),
        receivedAt: now.subtract(const Duration(minutes: 45)),
        isRead: const Value(true),
        isFlagged: const Value(true),
        followUpAt: Value(_flagAt()),
      ));
  return db;
}

/// Поручения для снимков: свои и полученные, с разными сроками и статусами.
Future<void> _demoAssignments(AppDatabase db) async {
  final now = DateTime.now();
  final d0 = DateTime(now.year, now.month, now.day);
  Future<void> a(String id, String title, String who, String name, DateTime? due, int status,
          {bool mine = true}) =>
      AssignmentStore.insert(db,
          id: id,
          accountId: 'a1',
          title: title,
          ownerEmail: mine ? 'i.petrov@corp.example' : who,
          ownerName: mine ? 'Иван Петров' : name,
          assigneeEmail: mine ? who : 'i.petrov@corp.example',
          assigneeName: mine ? name : 'Иван Петров',
          due: due,
          at: now.subtract(const Duration(days: 1)),
          outgoing: mine).then((_) => AssignmentStore.update(db, id, status: status));
  await a('AAAAAAAAAAAA', 'Согласовать договор поставки № 15', 'b.orlov@corp.example', 'Борис Орлов',
      d0.subtract(const Duration(days: 1)), AssignmentStatus.inProgress);
  await a('BBBBBBBBBBBB', 'Отчёт отдела за октябрь', 'v.belova@corp.example', 'Вера Белова', d0, AssignmentStatus.review);
  await a('CCCCCCCCCCCC', 'Собрать даты отпусков отдела', 'v.belova@corp.example', 'Вера Белова',
      d0.add(const Duration(days: 2)), AssignmentStatus.inProgress);
  await a('DDDDDDDDDDDD', 'Обновить договор аренды', 'e.sokolova@corp.example', 'Елена Соколова',
      d0.add(const Duration(days: 4)), AssignmentStatus.open);
  await a('EEEEEEEEEEEE', 'Инвентаризация склада', 'd.kuznetsov@corp.example', 'Дмитрий Кузнецов', null,
      AssignmentStatus.open);
  await a('FFFFFFFFFFFF', 'Подготовить справку для аудита', 'a.smirnova@corp.example', 'Анна Смирнова',
      d0.add(const Duration(days: 1)), AssignmentStatus.open, mine: false);
  await AssignmentStore.addEvent(db,
      id: 'm1', assignmentId: 'CCCCCCCCCCCC', type: 'message', author: 'v.belova@corp.example',
      at: now.subtract(const Duration(hours: 20)), outgoing: false,
      payload: {'text': 'Принято, сделаю к среде', 'status': AssignmentStatus.inProgress});
}


/// Снимок раздела внутри оболочки телефона (2.6.8, замечания владельца
/// 22.11.2026 к презентации): нижняя панель с «Меню» слева и «Создать» в
/// центре — как на телефоне, а не экран раздела сам по себе (такой без
/// панели выглядел частью планшетного вида).
Future<void> _shellShot(
  WidgetTester tester,
  String name,
  String location, {
  required AppDatabase db,
  required SharedPreferences prefs,
  Future<void> Function(WidgetTester tester)? before,
  ThemeData? theme,
  // Системная полоса снизу (жестовая, 2.7.19): приложение отступает от неё
  // само и красит её, как main.dart, — видно, сливается ли она с панелью.
  double bottomInset = 0,
  Size size = _phone,
  // Крупный шрифт и язык (арабский — справа налево).
  double text = 1,
  Locale locale = const Locale('ru'),
  List<Override> extra = const [],
}) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  // Тест идёт на Linux — без этого оболочка рисует вид компьютера.
  AppBottomBar.debugIgnoreDesktopPlatform = debugDefaultTargetPlatformOverride == null;
  addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
  debugDisableShadows = false;
  final router = GoRouter(initialLocation: location, routes: [
    ShellRoute(
      builder: (_, _, child) => MainShell(child: child),
      routes: [
        GoRoute(path: '/mail', builder: (_, _) => const MailListScreen()),
        GoRoute(path: '/calendar', builder: (_, _) => const CalendarScreen()),
        GoRoute(path: '/contacts', builder: (_, _) => const ContactsScreen()),
        GoRoute(path: '/tasks', builder: (_, _) => const TasksScreen()),
        GoRoute(path: '/notes', builder: (_, _) => const NotesScreen()),
        GoRoute(path: '/my-day', builder: (_, _) => const MyDayScreen()),
        GoRoute(path: '/assignments', builder: (_, _) => const AssignmentsScreen()),
      ],
    ),
    GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
      ...extra,
    ],
    child: MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: theme ?? AppTheme.lightTheme(1.0),
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      routerConfig: router,
      builder: (context, child) {
        final mq = MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text));
        final zoom = UiZoom.auto(mq.size, text);
        UiZoom.current = zoom;
        Widget app = UiZoomBox(zoom: zoom, child: MediaQuery(data: UiZoom.scaleData(mq, zoom), child: child!));
        if (bottomInset > 0) {
          final t = Theme.of(context);
          app = ValueListenableBuilder<Color?>(
            valueListenable: SystemStrip.color,
            builder: (_, strip, safe) => ColoredBox(
              color: strip ?? t.navigationBarTheme.backgroundColor ?? t.scaffoldBackgroundColor,
              child: safe,
            ),
            child: Padding(padding: EdgeInsets.only(bottom: bottomInset), child: app),
          );
        }
        return MediaQuery(data: mq, child: app);
      },
    ),
  ));
  await _settle(tester);
  if (before != null) {
    await before(tester);
    await _settle(tester);
  }
  try {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  } finally {
    debugDisableShadows = true;
  }
  await tester.pumpWidget(const SizedBox());
  WorkScheduler.instance.releaseHold();
  await tester.pump(const Duration(minutes: 2));
  router.dispose();
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _shot(
  WidgetTester tester,
  String name,
  Widget home, {
  required ThemeData theme,
  String lang = 'ru',
  Size size = _phone,
  AppDatabase? db,
  SharedPreferences? prefs,
  Future<void> Function(WidgetTester tester)? before,
  List<Override> extra = const [],
  // Системный шрифт и масштаб интерфейса, как в приложении (main.dart:
  // UiZoom.auto по ширине и шрифту, UiZoomBox) — 1.8.12, проверка экранов
  // на разных размерах. null — без них (прежние снимки).
  double? textScale,
  double dpr = 2,
  // Сгиб складного экрана в логических точках (снимки флипов и фолдов).
  Rect? fold,
}) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = size * dpr;
  tester.view.devicePixelRatio = dpr;
  if (fold != null) {
    tester.view.displayFeatures = [
      ui.DisplayFeature(
        bounds: fold, // FlutterView.displayFeatures — в логических точках
        type: ui.DisplayFeatureType.fold,
        state: ui.DisplayFeatureState.postureHalfOpened,
      ),
    ];
  }
  addTearDown(tester.view.reset);
  // Настоящие тени (2.6.8): по умолчанию тест рисует тень сплошной чёрной
  // обводкой (debugDisableShadows) — на снимках у кнопки «+» и строки
  // ответа была толстая рамка, которой на экране нет. В конце теста —
  // как было: тестовая привязка проверяет флаг до addTearDown, поэтому
  // возвращается сразу после снимка.
  debugDisableShadows = false;
  await tester.pumpWidget(ProviderScope(
    overrides: [
      if (db != null) databaseProvider.overrideWithValue(db),
      if (prefs != null) sharedPrefsProvider.overrideWithValue(prefs),
      ...extra,
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      locale: Locale(lang),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: home,
      builder: textScale == null
          ? null
          : (context, child) {
              final mq = MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale));
              final zoom = UiZoom.auto(mq.size, textScale.clamp(0.8, TextScaleLimits.app));
              UiZoom.current = zoom;
              return MediaQuery(
                data: mq,
                child: UiZoomBox(
                  zoom: zoom,
                  child: MediaQuery(
                      data: UiZoom.scaleData(mq, zoom).copyWith(
                          textScaler: TextScaler.linear(textScale).clamp(maxScaleFactor: TextScaleLimits.app)),
                      child: child!),
                ),
              );
            },
    ),
  ));
  await _settle(tester);
  if (before != null) {
    await before(tester);
    await _settle(tester);
  }
  try {
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  } finally {
    debugDisableShadows = true;
  }
  await tester.pumpWidget(const SizedBox());
  // Пауза фоновой работы на время открытия письма считается по настоящим
  // часам, а таймеры в тесте — поддельные: снять её сразу.
  WorkScheduler.instance.releaseHold();
  // Отложенные таймеры экранов (автосохранение, подсказки) — до конца.
  await tester.pump(const Duration(minutes: 1));
}

/// Образцы: подписи разделов, группа настроек, кружки с буквой, нижняя панель.
class _Components extends StatelessWidget {
  const _Components();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tr('settings'))),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          SettingsSectionTitle(l10n.tr('sectionMail'), help: l10n.tr('greetingSettingDesc')),
          SettingsGroup(children: [
            SettingsItem(icon: AppIcons.mail, title: l10n.tr('emailSettings'), subtitle: l10n.tr('emailSettingsDesc'), onTap: () {}),
            SettingsItem(icon: AppIcons.swipe, title: l10n.tr('swipeSettings'), subtitle: l10n.tr('swipeHint'), onTap: () {}),
            SettingsSwitchItem(icon: AppIcons.draw, title: l10n.tr('autoSignature'), value: true, onChanged: (_) {}),
          ]),
          SettingsSectionTitle(l10n.tr('security')),
          SettingsGroup(children: [
            SettingsItem(icon: AppIcons.lock, title: l10n.tr('pinLock'), subtitle: l10n.tr('pinLockDesc'), onTap: () {}),
          ]),
          const SizedBox(height: 12),
          SectionBand(title: l10n.tr('folders')),
          SectionBand.light(title: l10n.tr('today'), count: 3),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Wrap(spacing: 12, children: [
              for (final (i, n) in const ['Анна Смирнова', 'Борис Орлов', 'Вера Белова', 'Глеб Сафин'].indexed)
                HeroEmailAvatar(
                  emailId: 'a$i',
                  hero: false,
                  initial: n.substring(0, 1),
                  color: HeroEmailAvatar.colorForEmail('$n@corp.example'),
                ),
            ]),
          ),
        ],
      ),
      bottomNavigationBar: AppBottomBar(
        selectedIndex: 0,
        onSelected: (_) {},
        destinations: [
          NavigationDestination(icon: const Icon(AppIcons.mail), label: l10n.mail),
          NavigationDestination(icon: const Icon(AppIcons.calendar_today), label: l10n.tr('calendar')),
          NavigationDestination(icon: const Icon(AppIcons.contacts), label: l10n.tr('contacts')),
          NavigationDestination(icon: const Icon(AppIcons.account_circle), label: l10n.tr('barMenu')),
        ],
        center: PanelAction(icon: AppIcons.edit, label: l10n.tr('compose'), onPressed: () {}),
      ),
    );
  }
}

/// Лента писем: подписи дат и строки (прочитанные, непрочитанные, с флажком).
class _MailRows extends StatelessWidget {
  const _MailRows();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final now = DateTime.now();
    EmailModel m(String id, String name, String subject, String preview,
            {int hours = 1, bool read = true, bool flagged = false, bool att = false}) =>
        EmailModel(
          id: id,
          accountId: 'a1',
          folderId: 'inbox',
          from: EmailAddress(email: '$id@corp.example', displayName: name),
          to: const [EmailAddress(email: 'i.petrov@corp.example', displayName: 'Иван Петров')],
          subject: subject,
          bodyPreview: preview,
          receivedAt: now.subtract(Duration(hours: hours)),
          isRead: read,
          isFlagged: flagged,
          hasAttachments: att,
        );
    final rows = [
      m('m1', 'Анна Смирнова', 'График отпусков на 2027 год', 'Добрый день, коллеги! Прошу до пятницы внести даты…', read: false),
      m('m2', 'Борис Орлов', 'Re: Договор поставки № 15', 'Иван Петрович, направляю исправленную редакцию договора.', att: true),
      m('m3', 'Вера Белова', 'Совещание в четверг', 'Переносим на 11:00, переговорная 4.', flagged: true, hours: 26),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tr('inbox'))),
      body: ListView(children: [
        SectionBand.light(title: l10n.tr('today')),
        EmailListTile(email: rows[0], onTap: () {}),
        EmailListTile(email: rows[1], onTap: () {}),
        SectionBand.light(title: l10n.tr('yesterday')),
        EmailListTile(email: rows[2], onTap: () {}),
      ]),
    );
  }
}

/// Меню кнопки «⋮» (1.8.6) — в стиле карточки по удержанию: значки,
/// выбранный пункт с галочкой, черта между группами, «опасный» пункт.
class _MenuDemo extends StatelessWidget {
  const _MenuDemo();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tr('inbox')), actions: [
        AppMenuButton<String>(
          initialValue: 'all',
          onSelected: (_) {},
          itemBuilder: (_) => [
            AppMenuEntry(value: 'sort', icon: AppIcons.sort, label: l10n.tr('sortBy')),
            AppMenuEntry(value: 'all', icon: AppIcons.select_all, label: l10n.tr('selectAll')),
            AppMenuEntry(value: 'read', icon: AppIcons.done_all, label: l10n.tr('markAllRead')),
            const AppMenuEntry.divider(),
            AppMenuEntry(value: 'sync', icon: AppIcons.sync, label: l10n.tr('sync')),
            AppMenuEntry(value: 'empty', icon: AppIcons.delete_sweep, label: l10n.tr('emptyTrash'), destructive: true),
          ],
        ),
      ]),
      body: const _MailRows(),
    );
  }
}

/// Подтверждение необратимого действия (confirmDestructive) — фон диалога
/// как у карточек и меню (1.8.6).
class _ConfirmDemo extends StatelessWidget {
  const _ConfirmDemo();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(l10n.tr('inbox'))),
      body: Center(
        child: FilledButton(
          onPressed: () => confirmDestructive(context, title: l10n.tr('emptyTrashTitle'), message: l10n.tr('emptyTrashBody')),
          child: Text(l10n.tr('emptyTrash')),
        ),
      ),
    );
  }
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  for (final t in _themes.entries) {
    testWidgets('образцы — ${t.key}', (tester) async {
      await _shot(tester, 'components_${t.key}', const _Components(), theme: t.value());
    });
  }

  for (final lang in const ['de', 'ar', 'ja']) {
    testWidgets('образцы — light $lang', (tester) async {
      await _shot(tester, 'components_light_$lang', const _Components(), theme: AppTheme.lightTheme(1.0), lang: lang);
    });
  }

  for (final t in _themes.entries) {
    testWidgets('лента — ${t.key}', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'mail_${t.key}', const _MailRows(), theme: t.value(), db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
  }

  for (final t in const ['light', 'dark']) {
    testWidgets('меню «⋮» — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'menu_$t', const _MenuDemo(), theme: _themes[t]!(), db: db, prefs: prefs,
          before: (tester) => tester.tap(find.byType(AppMenuButton<String>)));
      await tester.runAsync(db.close);
    });
  }

  for (final t in const ['light', 'dark']) {
    testWidgets('подтверждение — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'confirm_$t', const _ConfirmDemo(), theme: _themes[t]!(), db: db, prefs: prefs,
          before: (tester) => tester.tap(find.byType(FilledButton)));
      await tester.runAsync(db.close);
    });
  }

  // Письмо и ответ на него (28.10.2026: «перепроверь просмотр и создание
  // письма»). На Linux тело — без WebView: шапка, полосы и кнопки — как на
  // телефоне.
  for (final t in const ['light', 'dark']) {
    testWidgets('письмо — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await _shot(tester, 'letter_$t', const MailDetailScreen(emailId: 'e1', accountId: 'a1'),
          theme: _themes[t]!(), db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
    // «Ещё» в письме (1.8.8) — карточка, как по удержанию письма в ленте.
    testWidgets('письмо, ещё — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await _shot(tester, 'letter_more_$t', const MailDetailScreen(emailId: 'e1', accountId: 'a1'),
          theme: _themes[t]!(), db: db, prefs: prefs, before: (tester) async {
        await tester.tap(find.bySemanticsLabel('Ещё').last);
      });
      await tester.runAsync(db.close);
    });
    testWidgets('новое письмо — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'compose_$t', const ComposeScreen(accountId: 'a1'), theme: _themes[t]!(), db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
    testWidgets('шаблоны — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      // Светлая тема — новое письмо, тёмная — ответ.
      await _shot(tester, 'templates_list_$t', ComposeScreen(accountId: 'a1', replyToId: t == 'dark' ? 'e1' : null),
          theme: _themes[t]!(), db: db, prefs: prefs, before: (tester) async {
        await tester.tap(find.byTooltip('Шаблоны'));
      });
      await tester.runAsync(db.close);
    });
    testWidgets('диктовка — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      Dictation.debugSupported = true;
      const channel = MethodChannel('ogneliss/speech');
      final messenger = tester.binding.defaultBinaryMessenger;
      Object? id;
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'start') id = (c.arguments as Map)['id'];
        return c.method == 'support' ? {'available': true, 'onDevice': true} : null;
      });
      await _shot(tester, 'dictation_$t', const ComposeScreen(accountId: 'a1'), theme: _themes[t]!(), db: db, prefs: prefs,
          before: (tester) async {
        await tester.tap(find.byIcon(AppIcons.mic));
        await tester.pump(const Duration(milliseconds: 300));
        Future<void> say(String method, String text) => messenger.handlePlatformMessage(channel.name,
            channel.codec.encodeMethodCall(MethodCall(method, {'id': id, 'text': text})), (_) {});
        // Тёмная тема — шаг «Кому», светлая — текст.
        if (t == 'dark') return say('partial', 'Беловой Вере');
        await tester.tap(find.byKey(const ValueKey('dictation_step_text')));
        await say('phrase', 'Смету посмотрел замечаний нет');
        await say('phrase', 'Когда можно отправлять клиенту');
        await tester.pump(const Duration(milliseconds: 300));
      });
      Dictation.debugSupported = null;
      messenger.setMockMethodCallHandler(channel, null);
      await tester.runAsync(db.close);
    });
    testWidgets('ответ — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await _shot(tester, 'reply_$t', const ComposeScreen(accountId: 'a1', replyToId: 'e1', replyAll: true),
          theme: _themes[t]!(), db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
  }

  // «Мой день» с погодой (02.01.2027, концепция «Малахит», разделы 09, 15 и 12):
  // обзор, доска и шкала на телефоне и компьютере, прогноз по часам, крупный
  // шрифт. Время суток — как на часах машины: TZ='<X>-5:40' сдвигает их.
  // Запуск: flutter test tool/shots --plain-name «малахит-день» --update-goldens
  WeatherForecast fakeWeather(String key, [String symbol = 'lightrainshowers_day']) {
    final now = DateTime.now();
    final own = key.startsWith('55');
    WeatherPoint at(int hours, double temp, String symbol) => WeatherPoint(
          at: DateTime(now.year, now.month, now.day, now.hour + hours),
          temp: temp,
          kind: WeatherApi.kindOf(symbol),
          night: symbol.endsWith('_night'),
          symbol: WeatherSymbols.known(symbol),
        );
    return WeatherForecast(
      now: own ? at(0, symbol.contains('snow') ? -6 : 7.2, symbol) : at(0, -11, 'clearsky_day'),
      min: own ? -1 : -14,
      max: own ? 8 : -9,
      fetchedAt: now.subtract(const Duration(minutes: 4)),
      hours: [
        for (final (i, x) in const [
          'cloudy', 'lightrainshowers_day', 'rainshowersandthunder_day', 'heavyrain', //
          'lightsleet', 'snowshowers_night', 'fair_night', 'clearsky_night',
        ].indexed)
          at(i + 1, 6.0 - i * 1.3, x),
      ],
    );
  }

  Future<AppDatabase> dayDb() async {
    final db = await _db();
    await _inbox(db);
    final now = DateTime.now();
    final d0 = DateTime(now.year, now.month, now.day);
    await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: 'a2',
          type: 7,
          email: 'ivan@home.example',
          displayName: 'Личная почта',
          username: 'ivan',
          createdAt: now,
          colorValue: const Value(0xFF9B7EDE),
        ));
    Future<void> ev(String id, String title, int day, int h, int m, int len, int color, {String? where, String? people}) =>
        db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
              id: id,
              accountId: 'a1',
              title: title,
              location: Value(where),
              startTime: d0.add(Duration(days: day, hours: h, minutes: m)),
              endTime: d0.add(Duration(days: day, hours: h, minutes: m + len)),
              createdAt: now,
              colorValue: Value(color),
              attendeesJson: Value(people),
            ));
    await ev('c1', 'Планёрка', 0, 9, 0, 60, 0xFF4A78B0, where: 'Команда проекта');
    await ev('c2', 'Входная группа', 0, 11, 30, 90, 0xFF0F6B5C, where: 'Переговорная 1');
    await ev('c3', 'Обзор концепции', 0, 15, 0, 90, 0xFF0F6B5C,
        where: 'Переговорная 2',
        people: '[{"email":"a.sokolova@sever.example","displayName":"Анна Соколова"},'
            '{"email":"m.orlov@sever.example","displayName":"Михаил Орлов"},'
            '{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]');
    await ev('c4', 'Английский', 0, 17, 0, 60, 0xFF9B7EDE);
    await ev('c5', 'Совещание по бюджету', 1, 10, 0, 60, 0xFF4A78B0);
    Future<void> task(String id, String account, String title, DateTime due, {bool done = false, bool flag = false}) =>
        db.into(db.tasks).insert(TasksCompanion.insert(
              id: id,
              accountId: account,
              title: title,
              createdAt: now,
              dueDate: Value(due),
              isFlagged: Value(flag),
              status: Value(done ? 2 : 0),
              completedAt: Value(done ? now.subtract(const Duration(minutes: 30)) : null),
            ));
    await task('t0', 'a1', 'Собрать замечания к планам', d0.add(const Duration(hours: 11)), done: true);
    await task('t1', 'a1', 'Проверить смету', d0.add(const Duration(hours: 14)), flag: true);
    await task('t2', 'a1', 'Отправить планы заказчику', d0.add(const Duration(hours: 17)));
    await task('t3', 'a2', 'Забрать заказ', d0.add(const Duration(hours: 20)));
    await task('t4', 'a1', 'Узнать у коллеги про акт', d0.subtract(const Duration(days: 1)));
    return db;
  }

  for (final dark in const [false, true]) {
    final t = dark ? 'dark' : 'light';
    for (final (name, size, view, text, symbol) in const [
      ('phone', Size(412, 884), 'overview', 1.0, 'lightrainshowers_day'),
      ('phone_city', Size(412, 884), 'overview', 1.0, 'clearsky_day'),
      ('phone_compact', Size(360, 800), 'overview', 1.0, 'cloudy'),
      ('phone_sheet', Size(412, 884), 'overview', 1.0, 'lightrainshowers_day'),
      ('phone_board', Size(412, 884), 'board', 1.0, 'snow'),
      ('phone_timeline', Size(412, 884), 'timeline', 1.0, 'clearsky_night'),
      ('phone_large', Size(360, 800), 'overview', 1.8, 'fog'),
      ('tablet', Size(1024, 840), 'overview', 1.0, 'snow'),
      ('desktop', Size(1440, 940), 'overview', 1.0, 'clearsky_day'),
      ('desktop_board', Size(1440, 940), 'board', 1.0, 'clearsky_day'),
      ('desktop_timeline', Size(1440, 940), 'timeline', 1.0, 'rain'),
    ]) {
      testWidgets('малахит-день — $name $t', (tester) async {
        SharedPreferences.setMockInitialValues({
          's_active_account': 'a1',
          'reading_pane_asked_v1': true,
          'my_day_board_hint_day': 'moved',
          'weather_on': true,
          if (name == 'phone_compact') 'myday_weather_look': 'compact',
          'weather_places_v2': '[{"name":"Москва","region":"Россия","lat":55.75,"lon":37.62,"tz":"Europe/Moscow","w":true},'
              '{"name":"Екатеринбург","region":"Россия","lat":56.84,"lon":60.61,"tz":"Asia/Yekaterinburg"}]',
          'myday_view_v2': view,
        });
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(dayDb))!;
        if (size.width == 1440) debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          const look = Appearance(preset: ThemePreset.malachite);
          await _shellShot(tester, 'mald_${name}_$t', '/my-day',
              db: db,
              prefs: prefs,
              size: size,
              text: text,
              theme: dark ? AppTheme.darkTheme(1.0, appearance: look) : AppTheme.lightTheme(1.0, appearance: look),
              extra: [
                weatherApprovedProvider.overrideWithValue(true),
                weatherForProvider.overrideWith((ref, key) async => fakeWeather(key, symbol)),
                if (name == 'phone_city') weatherShownProvider.overrideWith((ref) => '56.84,60.61'),
              ],
              before: (tt) async {
                if (name == 'phone_sheet') {
                  unawaited(showWeatherSheet(tt.element(find.byType(MyDayScreen))));
                  await tt.pump();
                  await tt.pump(const Duration(milliseconds: 600));
                }
                // Рисунки читаются настоящим временем.
                for (final e in find.byType(Image).evaluate().toList()) {
                  await tt.runAsync(() => precacheImage((e.widget as Image).image, e));
                }
              });
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
        await tester.runAsync(db.close);
      });
    }
  }

  // Поручения (2.2.0): список и карточка.
  testWidgets('поручения', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(() async {
      final db = await _db();
      await _demoAssignments(db);
      return db;
    }))!;
    await _shot(tester, 'assignments_list', const AssignmentsScreen(), theme: _themes['light']!(), db: db, prefs: prefs);
    await _shot(tester, 'assignment_card', const AssignmentScreen(id: 'CCCCCCCCCCCC'),
        theme: _themes['light']!(), db: db, prefs: prefs);
    await tester.runAsync(db.close);
  });

  // Проект с этапами (12.11.2026): список, этапы, план (Ганта), этап.
  testWidgets('проект с этапами', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(() async {
      final db = await _db();
      final now = DateTime.now();
      final d0 = DateTime(now.year, now.month, now.day);
      DateTime d(int days) => d0.add(Duration(days: days));
      const me = 'i.petrov@corp.example';
      await AssignmentStore.insert(db,
          id: 'PPPPPPPPPPPP', accountId: 'a1', title: 'Годовой отчёт отдела', ownerEmail: me, ownerName: 'Иван Петров',
          at: d(-6), outgoing: true, isProject: true, start: d(-6), due: d(9),
          description: 'Сводный отчёт для правления: продажи, склад, кадры.',
          others: {'n.zaitseva@corp.example': (role: AssignmentRole.controller, name: 'Наталья Зайцева')});
      Future<void> stage(String id, String title, String who, String name, DateTime start, DateTime due, int status,
          {String? after, int order = 0, List<ChecklistItem> checklist = const [], Map<String, ({int role, String? name})> others = const {}}) async {
        await AssignmentStore.insert(db,
            id: id, accountId: 'a1', title: title, ownerEmail: me, ownerName: 'Иван Петров', assigneeEmail: who,
            assigneeName: name, at: d(-6), outgoing: true, parentId: 'PPPPPPPPPPPP', start: start, due: due,
            afterId: after, order: order, checklist: checklist,
            others: {'n.zaitseva@corp.example': (role: AssignmentRole.controller, name: 'Наталья Зайцева'), ...others});
        await AssignmentStore.update(db, id, status: status, waiting: after != null && status == AssignmentStatus.open);
      }
      await stage('SSSSSSSSSSS1', 'Собрать данные продаж', 'v.belova@corp.example', 'Вера Белова', d(-6), d(-2),
          AssignmentStatus.done,
          checklist: const [ChecklistItem('Розница', done: true), ChecklistItem('Опт', done: true)]);
      await stage('SSSSSSSSSSS2', 'Инвентаризация склада', 'd.kuznetsov@corp.example', 'Дмитрий Кузнецов', d(-5), d(-1),
          AssignmentStatus.inProgress, order: 1,
          checklist: const [ChecklistItem('Сырьё', done: true), ChecklistItem('Готовая продукция'), ChecklistItem('Брак')],
          others: {'b.orlov@corp.example': (role: AssignmentRole.co, name: 'Борис Орлов')});
      await stage('SSSSSSSSSSS3', 'Свести цифры и выводы', 'v.belova@corp.example', 'Вера Белова', d(0), d(4),
          AssignmentStatus.open, after: 'SSSSSSSSSSS2', order: 2);
      await stage('SSSSSSSSSSS4', 'Слайды для правления', 'e.sokolova@corp.example', 'Елена Соколова', d(5), d(9),
          AssignmentStatus.open, after: 'SSSSSSSSSSS3', order: 3);
      return db;
    }))!;
    final theme = _themes['light']!();
    await _shot(tester, 'project_list', const AssignmentsScreen(), theme: theme, db: db, prefs: prefs);
    await _shot(tester, 'project_stages', const AssignmentScreen(id: 'PPPPPPPPPPPP'), theme: theme, db: db, prefs: prefs);
    await _shot(tester, 'project_plan', const AssignmentScreen(id: 'PPPPPPPPPPPP'), theme: theme, db: db, prefs: prefs,
        before: (t) async {
      await t.tap(find.text('План'));
    });
    await _shot(tester, 'project_plan_dark', const AssignmentScreen(id: 'PPPPPPPPPPPP'), theme: _themes['dark']!(),
        db: db, prefs: prefs, before: (t) async {
      await t.tap(find.text('План'));
    });
    await _shot(tester, 'project_stage', const AssignmentScreen(id: 'SSSSSSSSSSS2'), theme: theme, db: db, prefs: prefs);
    await _shot(tester, 'project_list_desktop', const AssignmentsScreen(), theme: theme, db: db, prefs: prefs,
        size: const Size(1280, 800));
    // Планшет и компьютер (просьба владельца 12.11.2026: «интерфейс должен
    // быть корректным не только для телефона»).
    for (final (tag, size) in const [('tablet', Size(1180, 820)), ('desktop', Size(1440, 900))]) {
      await _shot(tester, 'project_stages_$tag', const AssignmentScreen(id: 'PPPPPPPPPPPP'), theme: theme, db: db,
          prefs: prefs, size: size);
      await _shot(tester, 'project_stage_$tag', const AssignmentScreen(id: 'SSSSSSSSSSS2'), theme: theme, db: db,
          prefs: prefs, size: size);
      await _shot(tester, 'project_editor_$tag', const ProjectEditorScreen(title: 'Годовой отчёт отдела'),
          theme: theme, db: db, prefs: prefs, size: size);
    }
    await tester.runAsync(db.close);
  });

  // Сводка, «Результат», ящики и «Важное» (12.11.2026).
  testWidgets('сводка поручений', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(() async {
      final db = await _db();
      await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: 'a2',
            type: 7,
            email: 'ivan.petrov@mail.example',
            displayName: 'Личный',
            username: 'ivan.petrov',
            createdAt: DateTime(2026),
            colorValue: const Value(0xFF2E7D32),
          ));
      final now = DateTime.now();
      final d0 = DateTime(now.year, now.month, now.day);
      DateTime d(int days) => d0.add(Duration(days: days));
      const me = 'i.petrov@corp.example';
      Future<void> a(String id, String title, String who, String name, DateTime created, DateTime? due, int status,
          {String account = 'a1', bool mine = true, int priority = 1, List<AssignmentFile> files = const []}) async {
        await AssignmentStore.insert(db,
            id: id,
            accountId: account,
            title: title,
            ownerEmail: mine ? (account == 'a2' ? 'ivan.petrov@mail.example' : me) : who,
            ownerName: mine ? 'Иван Петров' : name,
            assigneeEmail: mine ? who : me,
            assigneeName: mine ? name : 'Иван Петров',
            due: due,
            priority: priority,
            at: created,
            outgoing: mine,
            files: files);
        await AssignmentStore.update(db, id, status: status);
      }

      await a('AAAAAAAAAAA1', 'Согласовать договор поставки № 15', 'b.orlov@corp.example', 'Борис Орлов', d(-12), d(-2),
          AssignmentStatus.inProgress, priority: 2);
      await a('AAAAAAAAAAA2', 'Отчёт отдела за октябрь', 'v.belova@corp.example', 'Вера Белова', d(-9), d(1),
          AssignmentStatus.review,
          files: const [AssignmentFile(name: 'Отчёт за октябрь.xlsx', size: 48213, mailId: 'm1', attachmentId: '1')]);
      await a('AAAAAAAAAAA3', 'Собрать даты отпусков', 'v.belova@corp.example', 'Вера Белова', d(-20), d(-6),
          AssignmentStatus.done);
      await a('AAAAAAAAAAA4', 'Обновить договор аренды', 'e.sokolova@corp.example', 'Елена Соколова', d(-15), d(-8),
          AssignmentStatus.done);
      await a('AAAAAAAAAAA5', 'Инвентаризация склада', 'd.kuznetsov@corp.example', 'Дмитрий Кузнецов', d(-3), d(4),
          AssignmentStatus.open);
      await a('AAAAAAAAAAA6', 'Проверить счета поставщиков', 'd.kuznetsov@corp.example', 'Дмитрий Кузнецов', d(-30), d(-20),
          AssignmentStatus.done);
      await a('AAAAAAAAAAA7', 'Заказать новые ноутбуки', 'e.sokolova@corp.example', 'Елена Соколова', d(-2), d(6),
          AssignmentStatus.inProgress, account: 'a2');
      await a('AAAAAAAAAAA8', 'Подготовить справку для аудита', 'a.smirnova@corp.example', 'Анна Смирнова', d(-1), d(2),
          AssignmentStatus.open, mine: false);
      // Сводка 16.11.2026: я контролирую чужое поручение; проект с этапами,
      // один этап — мой.
      await AssignmentStore.insert(db,
          id: 'AAAAAAAAAAA9', accountId: 'a1', title: 'Акт сверки с ООО «Ромашка»', ownerEmail: 'a.smirnova@corp.example',
          ownerName: 'Анна Смирнова', assigneeEmail: 'b.orlov@corp.example', assigneeName: 'Борис Орлов',
          due: d(3), at: d(-4), outgoing: false, start: d(-4),
          others: {me: (role: AssignmentRole.controller, name: 'Иван Петров')});
      await AssignmentStore.update(db, 'AAAAAAAAAAA9', status: AssignmentStatus.inProgress);
      await AssignmentStore.insert(db,
          id: 'PPPPPPPPPPPP', accountId: 'a1', title: 'Годовой отчёт отдела', ownerEmail: me, ownerName: 'Иван Петров',
          at: d(-6), outgoing: true, isProject: true, start: d(-6), due: d(9));
      for (final (i, id, title, who, name, from, to, st) in [
        (0, 'SSSSSSSSSSS1', 'Собрать данные продаж', 'v.belova@corp.example', 'Вера Белова', -6, -2, AssignmentStatus.done),
        (1, 'SSSSSSSSSSS2', 'Инвентаризация склада', 'd.kuznetsov@corp.example', 'Дмитрий Кузнецов', -5, -1,
            AssignmentStatus.inProgress),
        (2, 'SSSSSSSSSSS3', 'Свести цифры и выводы', 'v.belova@corp.example', 'Вера Белова', 0, 4, AssignmentStatus.open),
        (3, 'SSSSSSSSSSS4', 'Утвердить у правления', me, 'Иван Петров', 5, 9, AssignmentStatus.open),
      ]) {
        await AssignmentStore.insert(db,
            id: id, accountId: 'a1', title: title, ownerEmail: me, ownerName: 'Иван Петров', assigneeEmail: who,
            assigneeName: name, at: d(-6), outgoing: true, parentId: 'PPPPPPPPPPPP', start: d(from), due: d(to), order: i);
        await AssignmentStore.update(db, id, status: st);
      }
      await AssignmentStore.addEvent(db,
          id: 'r1',
          assignmentId: 'AAAAAAAAAAA2',
          type: 'message',
          author: 'v.belova@corp.example',
          at: now.subtract(const Duration(hours: 3)),
          outgoing: false,
          payload: {
            'text': 'Готово\nОтчёт приложен, цифры сверены с бухгалтерией.',
            'status': AssignmentStatus.review,
            'files': ['Отчёт за октябрь.xlsx'],
          });
      return db;
    }))!;
    final theme = _themes['light']!();
    await _shot(tester, 'assign_summary', const AssignmentsSummaryScreen(), theme: theme, db: db, prefs: prefs,
        size: const Size(393, 1500));
    await _shot(tester, 'assign_summary_dark', const AssignmentsSummaryScreen(), theme: _themes['dark']!(), db: db,
        prefs: prefs, size: const Size(393, 1500));
    await _shot(tester, 'assign_card_result', const AssignmentScreen(id: 'AAAAAAAAAAA2'), theme: theme, db: db,
        prefs: prefs, size: const Size(393, 1100));
    await _shot(tester, 'assign_list_mailboxes', const AssignmentsScreen(), theme: theme, db: db, prefs: prefs);
    for (final (tag, size) in const [('tablet', Size(1180, 820)), ('desktop', Size(1440, 900))]) {
      await _shot(tester, 'assign_summary_$tag', const AssignmentsSummaryScreen(), theme: theme, db: db, prefs: prefs,
          size: size);
      await _shot(tester, 'assign_card_result_$tag', const AssignmentScreen(id: 'AAAAAAAAAAA2'), theme: theme, db: db,
          prefs: prefs, size: size);
      await _shot(tester, 'assign_sheet_$tag', const Scaffold(body: SizedBox.expand()), theme: theme, db: db,
          prefs: prefs, size: size, before: (t) async {
        unawaited(showAssignSheet(t.element(find.byType(Scaffold))));
      });
    }
    await _shot(tester, 'assign_sheet', const Scaffold(body: SizedBox.expand()), theme: theme, db: db, prefs: prefs,
        size: const Size(393, 1000), before: (t) async {
      unawaited(showAssignSheet(t.element(find.byType(Scaffold))));
    });
    await tester.runAsync(db.close);
  });

  // Настройки ящика: переход к другому ящику чипами сверху (16.11.2026).
  testWidgets('настройки ящика — переключатель', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(() async {
      final db = await _db();
      await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: 'a2',
            type: 7,
            email: 'ivan.petrov@mail.example',
            displayName: 'Личный',
            username: 'ivan.petrov',
            createdAt: DateTime(2026),
            colorValue: const Value(0xFF2E7D32),
          ));
      return db;
    }))!;
    await _shot(tester, 'account_switch', const AccountScreen(accountId: 'a1'), theme: _themes['light']!(), db: db,
        prefs: prefs);
    // «Получение» и «Отправка» — отдельными экранами (26.12.2026).
    for (final p in [AccountPage.receiving, AccountPage.sending]) {
      await _shot(tester, 'account_${p.name}', AccountScreen(accountId: 'a1', page: p), theme: _themes['light']!(), db: db,
          prefs: prefs);
    }
    await tester.runAsync(db.close);
  });

  // «Мой день» доской и шкалой (решения владельца 09.11.2026): встречи,
  // задачи со временем и без, просроченная, письмо «Позже».
  for (final view in const ['board', 'timeline']) {
    testWidgets('мой день — $view', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'myday_view_v2': view});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(() async {
        final db = await _db();
        final now = DateTime.now();
        final d0 = DateTime(now.year, now.month, now.day);
        Future<void> ev(String id, String title, int h, int m, int len, int color) =>
            db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
                  id: id,
                  accountId: 'a1',
                  title: title,
                  startTime: d0.add(Duration(hours: h, minutes: m)),
                  endTime: d0.add(Duration(hours: h, minutes: m + len)),
                  createdAt: now,
                  colorValue: Value(color),
                ));
        await ev('e1', 'Планёрка отдела', 10, 0, 90, 0xFF4A78B0);
        await ev('e2', 'Звонок поставщику', 10, 30, 30, 0xFF5B8C5A);
        await ev('e3', 'Созвон с ООО «Ромашка»', 13, 0, 60, 0xFF7E5E9E);
        await ev('e4', 'Обзор проекта «Склад»', 16, 0, 60, 0xFFB0703F);
        Future<void> task(String id, String title, DateTime? due) => db.into(db.tasks).insert(TasksCompanion.insert(
              id: id, accountId: 'a1', title: title, createdAt: now, dueDate: Value(due)));
        await task('t1', 'Отчёт за октябрь', d0);
        await task('t2', 'Ответить Борису по договору', d0);
        await task('t3', 'Подготовить презентацию', d0.add(const Duration(hours: 14, minutes: 30)));
        await task('t4', 'Узнать у коллеги про акт', d0.subtract(const Duration(days: 1)));
        return db;
      }))!;
      await _shot(tester, 'my_day_$view', const MyDayScreen(), theme: _themes['light']!(), db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
  }

  // Лента и письмо рядом на компьютере и планшете (1.10.5, по образцу
  // Outlook): панель папок, лента, письмо с панелью команд.
  for (final (name, size) in const [('desktop', Size(1440, 900)), ('tablet', Size(1194, 834))]) {
    testWidgets('лента и письмо — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await tester.runAsync(() => _inbox(db));
      await _shot(tester, 'split_$name', const MailListScreen(),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, before: (t) async {
        await t.tap(find.text('Смета по ремонту насосной станции').first);
        if (name == 'desktop') {
          // Мышь над строкой — быстрые кнопки, как в Outlook.
          final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
          await mouse.addPointer(location: Offset.zero);
          await mouse.moveTo(t.getCenter(find.text('Совещание в четверг')));
        }
      });
      await tester.runAsync(db.close);
    });
  }

  // Значок закрепления панели папок (2.5.4, замечание владельца 14.11.2026:
  // «перескакивает символ закрепления»): панель откреплена и выдвинута —
  // значок там же, где у закреплённой (снимок split_desktop).
  testWidgets('лента — панель откреплена, desktop', (tester) async {
    SharedPreferences.setMockInitialValues(
        {'s_active_account': 'a1', 'reading_pane_asked_v1': true, 'drawer_pinned': false});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    await tester.runAsync(() => _letter(db));
    await tester.runAsync(() => _inbox(db));
    await _shot(tester, 'split_desktop_unpinned', const MailListScreen(),
        theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: const Size(1440, 900), before: (t) async {
      await t.tap(find.byIcon(AppIcons.menu).first);
    });
    await tester.runAsync(db.close);
  });

  // Складные (07.11.2026, пункт 10 владельца): Galaxy Z Fold — внешний
  // экран (узкий и высокий) и внутренний (почти квадрат, сгиб посередине, в
  // крупном и обычном масштабе), Pixel Fold — внутренний «альбомный»,
  // Z Flip — раскрыт (обычный высокий телефон) и полураскрыт «ноутбуком».
  for (final (name, size, fold) in const [
    ('fold_cover', Size(344, 882), null),
    ('fold_inner', Size(884, 1104), Rect.fromLTRB(442, 0, 442, 1104)),
    ('fold_inner_large', Size(673, 841), Rect.fromLTRB(336, 0, 336, 841)),
    ('pixel_fold', Size(841, 701), Rect.fromLTRB(420, 0, 420, 701)),
    ('flip_open', Size(412, 1006), null),
    ('flip_half', Size(412, 1006), Rect.fromLTRB(0, 503, 412, 503)),
  ]) {
    testWidgets('складные — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await tester.runAsync(() => _inbox(db));
      await _shot(tester, '${name}_inbox', const MailListScreen(),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, fold: fold, textScale: 1.0, before: (t) async {
        if (size.width >= 600) await t.tap(find.text('Смета по ремонту насосной станции').first);
      });
      await _shot(tester, '${name}_letter', const MailDetailScreen(emailId: 'e1', accountId: 'a1'),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, fold: fold, textScale: 1.0);
      await _shot(tester, '${name}_reply', const ComposeScreen(accountId: 'a1', replyToId: 'e1', replyAll: true),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, fold: fold, textScale: 1.0);
      await tester.runAsync(db.close);
    });
  }

  // Телефон в альбомной ориентации (05.12.2026, письмо пользователя: «в
  // горизонтальном режиме ничего не видно»): лента — одной панелью, как на
  // телефоне; в письме тема и адресаты уходят вверх с текстом, верхняя и
  // нижняя панели прячутся прокруткой вниз.
  // Запуск: flutter test tool/shots --plain-name альбомный --update-goldens
  testWidgets('альбомный телефон', (tester) async {
    AppBottomBar.debugIgnoreDesktopPlatform = true;
    addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    await tester.runAsync(() => _letter(db));
    await tester.runAsync(() => _inbox(db));
    final long = [
      for (var i = 1; i <= 40; i++)
        '$i. Показания насосов, давление на входе и выходе, часы наработки и замечания смены за сутки.',
    ];
    await tester.runAsync(() => db.into(db.emails).insert(EmailsCompanion.insert(
          id: 'e9',
          accountId: 'a1',
          folderId: 'inbox',
          fromEmail: 'anna.smirnova@corp.example',
          fromName: const Value('Анна Смирнова'),
          toRecipients: '[{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]',
          ccJson: const Value('[{"email":"o.kuznetsov@corp.example","displayName":"Олег Кузнецов"}]'),
          subject: 'Журнал насосной станции за ноябрь',
          bodyPlain: Value(long.join('\n')),
          bodyPreview: Value(long.first),
          receivedAt: DateTime(2026, 12, 1, 8, 15),
          isRead: const Value(true),
        )));
    const size = Size(852, 393);
    final theme = AppTheme.lightTheme(1.0);
    await _shot(tester, 'landscape_inbox', const MailListScreen(),
        theme: theme, db: db, prefs: prefs, size: size, textScale: 1.0);
    await _shot(tester, 'landscape_letter', const MailDetailScreen(emailId: 'e9', accountId: 'a1'),
        theme: theme, db: db, prefs: prefs, size: size, textScale: 1.0);
    await _shot(tester, 'landscape_letter_scrolled', const MailDetailScreen(emailId: 'e9', accountId: 'a1'),
        theme: theme, db: db, prefs: prefs, size: size, textScale: 1.0, before: (t) async {
      await t.dragFrom(const Offset(426, 200), const Offset(0, -260));
    });
    // 06.12.2026 (владелец: «слева папки и меню, а справа только
    // прокручивание письма»): телефон лёжа шире разделения — лента слева со
    // своей шапкой, письмо справа во всю высоту, тема и отправитель — одной
    // узкой строкой. _owner — телефон владельца 2400×1080 при мелком масштабе.
    for (final (tag, sz) in const [('', Size(852, 393)), ('_owner', Size(1129, 508))]) {
      await _shot(tester, 'landscape_split$tag', const MailListScreen(),
          theme: theme, db: db, prefs: prefs, size: sz, textScale: 1.0, before: (t) async {
        await t.tap(find.text('Договор поставки № 15').first);
      });
    }
    await tester.runAsync(db.close);
  });

  // Поиск по отправителю и получателю (05.12.2026, просьба пользователя):
  // кнопки «Везде / От кого / Кому» над историей и результатами поиска.
  testWidgets('поиск от кого', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    await tester.runAsync(() => _letter(db));
    await tester.runAsync(() => _inbox(db));
    await _shot(tester, 'search_from', const MailListScreen(),
        theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, textScale: 1.0, before: (t) async {
      await t.tap(find.byIcon(AppIcons.search).first);
      await _settle(t);
      await t.tap(find.text('От кого'));
      await _settle(t);
      await t.enterText(find.byType(TextField).first, 'Смирнова');
      await t.testTextInput.receiveAction(TextInputAction.search);
    });
    await tester.runAsync(db.close);
  });

  // Поиск по контакту из карточки письма (05.12.2026, просьба владельца):
  // долгое нажатие на строку — кнопка «От кого», нажатие — лента с поиском.
  testWidgets('карточка письма — от кого', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    await tester.runAsync(() => _inbox(db));
    Future<void> peek(WidgetTester t) async {
      await t.longPress(find.text('Вера Белова'));
      await _settle(t);
    }

    await _shot(tester, 'peek_from', const MailListScreen(),
        theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, textScale: 1.0, before: peek);
    await _shot(tester, 'peek_from_more', const MailListScreen(),
        theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, textScale: 1.0, before: (t) async {
      await peek(t);
      await t.tap(find.text('Ещё'));
      await _settle(t);
      // «От кого» — кнопкой карточки; в «Ещё» без повторов (4.25).
      expect(find.text('Письма отправителя'), findsNothing);
    });
    await _shot(tester, 'peek_from_search', const MailListScreen(),
        theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, textScale: 1.0, before: (t) async {
      await peek(t);
      await t.tap(find.text('От кого'));
      await _settle(t);
      expect(find.widgetWithText(TextField, 'v.belova@corp.example'), findsOneWidget);
      expect(find.text('Борис Орлов'), findsNothing, reason: 'только письма Веры Беловой');
    });
    await tester.runAsync(db.close);
  });

  // Ответ — прямо в панели письма рядом с лентой (1.11.0, как в Outlook).
  // Обзор интерфейса (12.11.2026, план 2026-11: «оценка UI всех экранов —
  // телефон, планшет, компьютер»): разделы приложения на трёх размерах.
  // Запуск: flutter test tool/shots --plain-name обзор --update-goldens
  for (final (size, dims) in const [('phone', _phone), ('tablet', Size(1194, 834)), ('desktop', Size(1440, 900))]) {
    for (final (name, screen) in <(String, Widget)>[
      ('inbox', const MailListScreen()),
      ('calendar', const CalendarScreen()),
      ('tasks', const TasksScreen()),
      ('contacts', const ContactsScreen()),
      ('notes', const NotesScreen()),
      ('settings', const SettingsScreen()),
      ('myday', const MyDayScreen()),
      ('assignments', const AssignmentsScreen()),
    ]) {
      // Лента на планшете и компьютере — снимки split_* выше (там нужен
      // маршрутизатор для панели разделов).
      if (name == 'inbox' && size != 'phone') continue;
      testWidgets('обзор — $name $size', (tester) async {
        SharedPreferences.setMockInitialValues({'reading_pane_asked_v1': true});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(_db))!;
        await tester.runAsync(() async {
          await _letter(db);
          await _inbox(db);
        });
        await _shot(tester, 'review_${name}_$size', screen,
            theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: dims, textScale: 1.0);
        await tester.runAsync(db.close);
      });
    }
  }

  // Крупный системный шрифт (27.12.2026, доступность): 200 % на телефоне.
  // Запуск: flutter test tool/shots --plain-name "крупный шрифт" --update-goldens
  for (final (name, screen) in <(String, Widget)>[
    ('inbox', const MailListScreen()),
    ('letter', const MailDetailScreen(emailId: 'e1', accountId: 'a1')),
    ('compose', const ComposeScreen(accountId: 'a1')),
    ('calendar', const CalendarScreen()),
    ('tasks', const TasksScreen()),
    ('contacts', const ContactsScreen()),
    ('notes', const NotesScreen()),
    ('settings', const SettingsScreen()),
    ('myday', const MyDayScreen()),
    ('assignments', const AssignmentsScreen()),
  ]) {
    testWidgets('крупный шрифт — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() async {
        await _letter(db);
        await _inbox(db);
        await _demoPim(db);
      });
      await _shot(tester, 'big_$name', screen,
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: const Size(393, 852), textScale: 2.0);
      await tester.runAsync(db.close);
    });
  }

  // Презентации 2.6.8 (просьба владельца 22.11.2026: «со скриншотами
  // мобильного интерфейса»): календарь, задачи, контакты и заметки телефона —
  // с демонстрационными данными (в «обзоре» выше эти разделы пустые).
  // Запуск: flutter test tool/shots --plain-name презентация --update-goldens
  for (final (name, screen) in <(String, Widget)>[
    ('calendar', const CalendarScreen()),
    ('tasks', const TasksScreen()),
    ('contacts', const ContactsScreen()),
    ('notes', const NotesScreen()),
  ]) {
    testWidgets('презентация — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(() async {
        final db = await _db();
        await _letter(db);
        await _inbox(db);
        await _demoPim(db);
        return db;
      }))!;
      await _shot(tester, 'pres_${name}_phone', screen, theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs,
          textScale: 1.0);
      await tester.runAsync(db.close);
    });
  }


  // Шторка контакта — действия островом (2.7.22, владелец 15.12.2026: «Давай
  // панель внутри письма и контакта тоже сделаем островом»).
  // Запуск: flutter test tool/shots --plain-name "контакт, остров" --update-goldens
  for (final t in const ['light', 'dark']) {
    testWidgets('контакт, остров — $t', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(() async {
        final db = await _db();
        await _letter(db);
        await _demoPim(db);
        return db;
      }))!;
      await _shot(tester, 'contact_island_$t', const ContactsScreen(), theme: _themes[t]!(), db: db, prefs: prefs,
          textScale: 1.0, before: (tester) async {
        await tester.tap(find.text('Анна Смирнова').first);
      });
      await tester.runAsync(db.close);
    });
  }

  // Презентации 2.6.8, вторая редакция (замечания владельца 22.11.2026):
  // только телефон; разделы — в оболочке телефона (нижняя панель, «Меню»
  // слева — как по умолчанию); кнопки под письмом в привычном порядке
  // («Ответить» слева); лента — «Вся почта».
  // Запуск: flutter test tool/shots --plain-name «презентация телефон» --update-goldens
  for (final (name, location) in const [
    ('mail', '/mail'),
    ('drawer', '/mail'),
    ('calendar', '/calendar'),
    ('contacts', '/contacts'),
    ('tasks', '/tasks'),
    ('notes', '/notes'),
    ('myday', '/my-day'),
    ('assignments', '/assignments'),
  ]) {
    testWidgets('презентация телефон — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(() async {
        final db = await _db();
        await _letter(db);
        await _inbox(db);
        await _demoPim(db);
        await _demoAssignments(db);
        return db;
      }))!;
      await _shellShot(tester, 'pres2_${name}_phone', location, db: db, prefs: prefs, before: name == 'drawer'
          ? (t) async {
              await t.tap(find.text('Меню').last);
            }
          : null);
      await tester.runAsync(db.close);
    });
  }
  // Нижняя панель «островом» (13.12.2026) и во всю ширину — светлая и
  // тёмная темы, с жестовой полосой снизу.
  // Запуск: flutter test tool/shots --plain-name «остров» --update-goldens
  for (final (name, location) in const [
    ('mail', '/mail'),
    ('calendar', '/calendar'),
    ('myday', '/my-day'),
    ('tasks', '/tasks'),
    ('notes', '/notes'),
  ]) {
    for (final t in const ['light', 'dark']) {
      for (final island in const [true, false]) {
        testWidgets('остров — $name $t ${island ? 'остров' : 'край'}', (tester) async {
          SharedPreferences.setMockInitialValues(
              {'s_active_account': 'a1', 'reading_pane_asked_v1': true, 'phone_bar_island': island});
          final prefs = await SharedPreferences.getInstance();
          final db = (await tester.runAsync(() async {
            final db = await _db();
            await _letter(db);
            await _inbox(db);
            await _demoPim(db);
            // Ещё письма — лента доходит до низа и идёт под остров.
            final now = DateTime.now();
            for (var i = 0; i < 8; i++) {
              await db.into(db.emails).insert(EmailsCompanion.insert(
                    id: 'x$i',
                    accountId: 'a1',
                    folderId: 'inbox',
                    fromEmail: 'colleague$i@corp.example',
                    fromName: Value(const ['Анна Смирнова', 'Глеб Сафин', 'Дарья Ким', 'Егор Лосев'][i % 4]),
                    toRecipients: '[{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]',
                    subject: 'Отчёт по проекту, неделя ${i + 1}',
                    bodyPreview: const Value('Коллеги, прикладываю сводку за неделю и план на следующую.'),
                    receivedAt: now.subtract(Duration(hours: 60 + i * 20)),
                  ));
            }
            return db;
          }))!;
          await _shellShot(tester, 'island_${name}_${t}_${island ? 'on' : 'off'}', location,
              db: db, prefs: prefs, theme: _themes[t]!(), bottomInset: 24);
          await tester.runAsync(db.close);
        });
      }
    }
  }
  for (final more in const [false, true]) {
    testWidgets('презентация телефон — письмо${more ? ', ещё' : ''}', (tester) async {
      SharedPreferences.setMockInitialValues({
        'mail_bar_order': [for (final a in MailBarOrderNotifier.leftHand) a.name],
      });
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await _shot(tester, more ? 'pres2_letter_more_phone' : 'pres2_letter_phone',
          const MailDetailScreen(emailId: 'e1', accountId: 'a1'),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, textScale: 1.0, before: more
              ? (t) async {
                  await t.tap(find.bySemanticsLabel('Ещё').last);
                }
              : null);
      await tester.runAsync(db.close);
    });
  }

  // Настройки на компьютере (2.6.4, проход по интерфейсу компьютера,
  // 17.11.2026): телефонные пункты и тексты, ширина колонок. В тесте
  // Platform — Linux, как у компьютера.
  // Запуск: flutter test tool/shots --plain-name «настройки компьютера» --update-goldens
  for (final (name, screen) in <(String, Widget)>[
    ('general', const AppearanceScreen()),
    ('appearance', const AppearanceScreen()),
    ('notifications', const NotificationsSettingsScreen()),
    ('mail_reading', const MailSettingsScreen()),
    ('mail_open', const MailSettingsScreen(part: MailSettingsPart.open)),
    ('mail_compose', const MailSettingsScreen(part: MailSettingsPart.compose)),
    ('mail_files', const MailSettingsScreen(part: MailSettingsPart.files)),
    ('mail_safety', const MailSettingsScreen(part: MailSettingsPart.safety)),
    ('sync', const SyncSettingsScreen()),
    ('privacy', const PrivacySettingsScreen()),
    ('data', const DataSettingsScreen()),
    ('advanced', const AdvancedSettingsScreen()),
    ('permissions', const PermissionsSettingsScreen()),
    ('swipes', const SwipeSettingsScreen()),
    ('accessibility', const AccessibilityScreen()),
    ('experimental', const ExperimentalSettingsScreen()),
  ]) {
    testWidgets('настройки компьютера — $name', (tester) async {
      // Платформа — Windows: пункты только для телефона скрыты, как у
      // пользователя (по умолчанию тест изображает Android).
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(_db))!;
        await _shot(tester, 'desktop_settings_$name', screen,
            theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: const Size(1280, 2000), dpr: 1, textScale: 1.0);
        await tester.runAsync(db.close);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  // Компьютер в двух размерах окна (2.6.4, проход по интерфейсу
  // компьютера): ноутбук 1280×800 и большой экран 1920×1080.
  // Запуск: flutter test tool/shots --plain-name «окно компьютера» --update-goldens
  for (final (tag, size) in const [('1280', Size(1280, 800)), ('1920', Size(1920, 1080))]) {
    for (final (name, screen) in <(String, Widget)>[
      ('inbox', const MailListScreen()),
      ('calendar', const CalendarScreen()),
      ('contacts', const ContactsScreen()),
      ('myday', const MyDayScreen()),
      ('settings', const SettingsScreen()),
      ('assignments', const AssignmentsScreen()),
    ]) {
      testWidgets('окно компьютера — $name $tag', (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
          final prefs = await SharedPreferences.getInstance();
          final db = (await tester.runAsync(_db))!;
          await tester.runAsync(() async {
            await _letter(db);
            await _inbox(db);
          });
          await _shot(tester, 'desktop_${name}_$tag', screen,
              theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, dpr: 1, textScale: 1.0,
              before: name != 'inbox'
                  ? null
                  : (t) async => t.tap(find.text('Смета по ремонту насосной станции').first));
          await tester.runAsync(db.close);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      });
    }
  }

  // 2.6.8 (владелец 21.11.2026: «закончим с видом для десктопа и
  // планшета»): «Исходящие» папкой в ленте, экран беседы и письмо длинной
  // беседы с блоком «Беседа» (окно вокруг текущего письма) на планшете и
  // компьютере.
  // Запуск: flutter test tool/shots --plain-name «2.6.8» --update-goldens
  Future<void> conversation(AppDatabase db, int n) async {
    final base = DateTime.now().subtract(Duration(hours: n * 3));
    for (var i = 0; i < n; i++) {
      final mine = i.isOdd;
      await db.into(db.emails).insert(EmailsCompanion.insert(
            id: 'c$i',
            accountId: 'a1',
            folderId: 'inbox',
            conversationId: const Value('conv1'),
            fromEmail: mine ? 'i.petrov@corp.example' : 'v.belova@corp.example',
            fromName: Value(mine ? 'Иван Петров' : 'Вера Белова'),
            toRecipients: '[{"email":"i.petrov@corp.example","displayName":"Иван Петров"}]',
            subject: i == 0 ? 'Поставка насосов' : 'Re: Поставка насосов',
            bodyPlain: Value(mine ? 'Вера, спасибо, принято. Уточню у склада.' : 'Иван, по поставке: письмо $i, сроки и объёмы во вложении.'),
            bodyPreview: Value(mine ? 'Вера, спасибо, принято. Уточню у склада.' : 'Иван, по поставке: письмо $i, сроки и объёмы во вложении.'),
            receivedAt: base.add(Duration(hours: i * 3)),
            isRead: const Value(true),
          ));
    }
  }

  // «Малахит» — основной вид (02.01.2027): те же экраны, что в концепции
  // владельца (docs/design/MALACHITE.md), — сравнивать с её картинками.
  // Запуск: flutter test tool/shots --plain-name «малахит» --update-goldens
  for (final (name, location, size, dark) in const [
    ('01_inbox', '/mail', Size(412, 884), false),
    // Ящик с названием, узкий телефон: шапка со значками поиска и фильтра.
    ('02_named', '/mail', Size(412, 884), false),
    ('03_narrow', '/mail', Size(340, 720), true),
    ('05_settings', '/settings', Size(412, 884), false),
    ('06_menu', '/mail', Size(412, 884), false),
    ('07_schedule', '/calendar', Size(412, 884), false),
    ('08_people', '/contacts', Size(412, 884), false),
    ('09_day', '/my-day', Size(412, 884), true),
    ('11_tablet', '/mail', Size(1024, 840), false),
    ('12_desktop', '/mail', Size(1440, 940), false),
    ('13_calendar', '/calendar', Size(1440, 940), false),
    ('14_contacts', '/contacts', Size(1080, 860), false),
    ('15_day', '/my-day', Size(1440, 940), true),
  ]) {
    testWidgets('малахит — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true, if (name == '02_named') 'account_label_a1': 'Работа'});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(() async {
        final db = await _db();
        await _letter(db);
        await _inbox(db);
        await _demoPim(db);
        return db;
      }))!;
      final desktop = size.width == 1440;
      if (desktop) debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        const look = Appearance(preset: ThemePreset.malachite);
        await _shellShot(tester, 'mal_$name', location,
            db: db,
            prefs: prefs,
            size: size,
            theme: dark ? AppTheme.darkTheme(1.0, appearance: look) : AppTheme.lightTheme(1.0, appearance: look),
            before: switch (name) {
              '06_menu' => (t) async => t.tap(find.text('Меню').last),
              '12_desktop' => (t) async => t.tap(find.text('Смета по ремонту насосной станции').first),
              _ => null,
            });
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
      await tester.runAsync(db.close);
    });
  }

  // «Малахит» в остальных режимах: тёмный, чёрный, «Чтение», высокий
  // контраст, крупный шрифт, справа налево.
  // Запуск: flutter test tool/shots --plain-name «малахит-режим» --update-goldens
  for (final mode in const ['dark', 'amoled', 'reading', 'contrast', 'large', 'rtl']) {
    testWidgets('малахит-режим — $mode', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      const look = Appearance(preset: ThemePreset.malachite);
      final theme = switch (mode) {
        'dark' => AppTheme.darkTheme(1.0, appearance: look),
        'amoled' => AppTheme.amoledTheme(1.0, appearance: look),
        'reading' => AppTheme.readingTheme(1.0, appearance: look),
        'contrast' => AppTheme.lightTheme(1.0, highContrast: true, appearance: look),
        _ => AppTheme.lightTheme(1.0, appearance: look),
      };
      for (final (name, location) in const [('inbox', '/mail'), ('schedule', '/calendar'), ('day', '/my-day')]) {
        final db = (await tester.runAsync(() async {
          final db = await _db();
          await _inbox(db);
          await _demoPim(db);
          return db;
        }))!;
        await _shellShot(tester, 'malm_${mode}_$name', location,
            db: db,
            prefs: prefs,
            size: const Size(412, 884),
            theme: theme,
            text: mode == 'large' ? 1.6 : 1,
            locale: mode == 'rtl' ? const Locale('ar') : const Locale('ru'));
        await tester.runAsync(db.close);
      }
    });
  }

  // «Малахит»: ответ, редактор, диктовка, задачи и поиск — разделы 02, 03, 10
  // и 04 концепции.
  // Запуск: flutter test tool/shots --plain-name «малахит-ввод» --update-goldens
  for (final dark in const [false, true]) {
    final t = dark ? 'dark' : 'light';
    testWidgets('малахит-ввод — $t', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      const look = Appearance(preset: ThemePreset.malachite);
      final theme = dark ? AppTheme.darkTheme(1.0, appearance: look) : AppTheme.lightTheme(1.0, appearance: look);
      Future<AppDatabase> data() async => (await tester.runAsync(() async {
            final db = await _db();
            await _letter(db);
            await _inbox(db);
            await _demoPim(db);
            return db;
          }))!;
      Dictation.debugSupported = true;
      const channel = MethodChannel('ogneliss/speech');
      final messenger = tester.binding.defaultBinaryMessenger;
      Object? id;
      messenger.setMockMethodCallHandler(channel, (c) async {
        if (c.method == 'start') id = (c.arguments as Map)['id'];
        return c.method == 'support' ? {'available': true, 'onDevice': true} : null;
      });
      Future<void> say(String method, String text) => messenger.handlePlatformMessage(channel.name,
          channel.codec.encodeMethodCall(MethodCall(method, {'id': id, 'text': text})), (_) {});

      var db = await data();
      await _shot(tester, 'mal_${t}_reply', const MailDetailScreen(emailId: 'e1', accountId: 'a1'),
          theme: theme, db: db, prefs: prefs, before: (tester) async {
        await tester.enterText(find.byType(TextField).last, 'Смету посмотрел, замечаний нет.');
      });
      await tester.runAsync(db.close);
      db = await data();
      await _shot(tester, 'mal_${t}_compose', const ComposeScreen(accountId: 'a1'), theme: theme, db: db, prefs: prefs);
      await tester.runAsync(db.close);
      db = await data();
      await _shellShot(tester, 'mal_${t}_tasks', '/tasks',
          db: db, prefs: prefs, size: const Size(412, 884), theme: theme);
      await tester.runAsync(db.close);
      db = await data();
      // Меню ленты: поиск и фильтр — в нём (02.01.2027).
      await _shellShot(tester, 'mal_${t}_menu', '/mail',
          db: db, prefs: prefs, size: const Size(412, 884), theme: theme, before: (t) async {
        await t.tap(find.byIcon(AppIcons.more_vert).first);
        await t.pump(const Duration(milliseconds: 400));
      });
      await tester.runAsync(db.close);
      db = await data();
      await _shellShot(tester, 'mal_${t}_search', '/mail',
          db: db, prefs: prefs, size: const Size(412, 884), theme: theme, before: (t) async {
        await t.tap(find.byIcon(AppIcons.more_vert).first);
        await t.pump(const Duration(milliseconds: 400));
        await t.tap(find.text('Поиск'));
        await t.pump(const Duration(milliseconds: 400));
        await t.enterText(find.byType(TextField).first, 'смет');
        await t.pump(const Duration(seconds: 1));
      });
      await tester.runAsync(db.close);
      db = await data();
      await _shot(tester, 'mal_${t}_dictation', const ComposeScreen(accountId: 'a1'), theme: theme, db: db, prefs: prefs,
          before: (tester) async {
        await tester.tap(find.byIcon(AppIcons.mic));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.byKey(const ValueKey('dictation_step_text')));
        await say('phrase', 'Смету посмотрел замечаний нет');
        await say('partial', 'когда можно отправлять');
        await tester.pump(const Duration(milliseconds: 300));
      });
      Dictation.debugSupported = null;
      messenger.setMockMethodCallHandler(channel, null);
      await tester.runAsync(db.close);
    });
  }

  // Замечания владельца 02.01.2027: фон беседы и углы «Отправить» на острове —
  // при каждом скруглении «Оформления».
  // Запуск: flutter test tool/shots --plain-name «углы и фон» --update-goldens
  for (final corners in CornerSize.values) {
    testWidgets('углы и фон: ${corners.name}, разделы', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final look = Appearance(corners: corners);
      Radii.scale = look.radiusScale;
      addTearDown(() => Radii.scale = 1);
      final db = (await tester.runAsync(() async {
        final db = await _db();
        await _letter(db);
        await _inbox(db);
        await _demoPim(db);
        return db;
      }))!;
      for (final (name, screen) in <(String, Widget)>[
        ('inbox', const MailListScreen()),
        ('calendar', const CalendarScreen()),
        ('tasks', const TasksScreen()),
        ('myday', const MyDayScreen()),
        ('letter', const MailDetailScreen(emailId: 'e1', accountId: 'a1')),
      ]) {
        await _shot(tester, 'corners_${name}_${corners.name}', screen,
            theme: AppTheme.lightTheme(1.0, appearance: look), db: db, prefs: prefs);
      }
      await tester.runAsync(db.close);
    });
    for (final lang in const ['ru', 'de']) {
      testWidgets('углы и фон: ${corners.name}, $lang', (tester) async {
        SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
        final prefs = await SharedPreferences.getInstance();
        final look = Appearance(preset: ThemePreset.graphite, tint: ListTint.subtle, corners: corners);
        Radii.scale = look.radiusScale;
        addTearDown(() => Radii.scale = 1);
        final db = (await tester.runAsync(_db))!;
        await tester.runAsync(() => conversation(db, 3));
        await _shot(tester, 'corners_thread_${corners.name}_$lang', const ConversationScreen(conversationId: 'conv1', accountId: 'a1'),
            theme: AppTheme.lightTheme(1.0, appearance: look), db: db, prefs: prefs, lang: lang);
        await _shot(tester, 'corners_compose_${corners.name}_$lang', const ComposeScreen(accountId: 'a1'),
            theme: AppTheme.lightTheme(1.0, appearance: look), db: db, prefs: prefs, lang: lang, size: const Size(412, 760));
        await tester.runAsync(db.close);
      });
    }
  }

  for (final (name, size) in const [('desktop', Size(1440, 900)), ('tablet', Size(1194, 834))]) {
    testWidgets('2.6.8 исходящие — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() async {
        await _letter(db);
        await _inbox(db);
        await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
              accountId: 'a1',
              operationType: 'send_email',
              targetId: 'q1',
              payloadJson: jsonEncode({
                'to': [{'email': 'b.orlov@corp.example', 'displayName': 'Борис Орлов'}],
                'subject': 'Re: Договор поставки № 15',
                'bodyHtml': '<p>Борис, договор согласован, подписанный экземпляр — во вложении.</p>',
                'scheduledAt': DateTime.now().add(const Duration(seconds: 4)).toIso8601String(),
              }),
              createdAt: DateTime.now(),
            ));
        await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
              accountId: 'a1',
              operationType: 'send_failed',
              targetId: 'q2',
              payloadJson: jsonEncode({
                'to': [{'email': 'helpdesk@corp.example'}],
                'subject': 'Заявка: замена картриджа',
                'bodyHtml': '<p>Прошу заменить картридж в 412 кабинете.</p>',
              }),
              createdAt: DateTime.now().subtract(const Duration(minutes: 12)),
              errorMessage: const Value('Сервер не принял письмо: ящик получателя переполнен'),
            ));
        await db.into(db.syncQueue).insert(SyncQueueCompanion.insert(
              accountId: 'a1',
              operationType: 'send_email',
              targetId: 'scheduled_1',
              payloadJson: jsonEncode({
                'to': [{'email': 'a.smirnova@corp.example', 'displayName': 'Анна Смирнова'}],
                'subject': 'Смета на ремонт',
                'bodyHtml': '<p>Анна, добрый день! Смета во вложении, жду замечаний до пятницы.</p>',
                'scheduledAt': DateTime.now().add(const Duration(days: 1)).toIso8601String(),
              }),
              createdAt: DateTime.now().add(const Duration(seconds: 1)),
            ));
      });
      await _shot(tester, 'v268_outbox_$name', const MailListScreen(),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, before: (t) async {
        await t.tap(find.text('Исходящие').first);
      });
      await tester.runAsync(db.close);
    });

    testWidgets('2.6.8 беседа — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => conversation(db, 9));
      await _shot(tester, 'v268_conversation_$name', const ConversationScreen(conversationId: 'conv1', accountId: 'a1'),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size);
      await tester.runAsync(db.close);
    });

    testWidgets('2.6.8 письмо длинной беседы — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => conversation(db, 40));
      await _shot(tester, 'v268_long_thread_$name', const MailDetailScreen(emailId: 'c20', accountId: 'a1'),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, before: (t) async {
        await t.scrollUntilVisible(find.byKey(const ValueKey('thread_older')), 300,
            scrollable: find.byType(Scrollable).first);
      });
      await tester.runAsync(db.close);
    });
  }

  testWidgets('лента и ответ в панели — desktop', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_db))!;
    await tester.runAsync(() => _letter(db));
    await tester.runAsync(() => _inbox(db));
    await _shot(tester, 'split_reply_desktop', const MailListScreen(),
        theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: const Size(1440, 900), before: (t) async {
      await t.tap(find.text('Смета по ремонту насосной станции').first);
      await _settle(t);
      await t.tap(find.text('Ответить').first);
    });
    await tester.runAsync(db.close);
  });

  // Письмо и ответ на планшете, компьютере и телефоне боком (1.8.13):
  // текст письма — одной колонкой с шапкой, строка ответа и кнопки — не
  // через весь экран.
  for (final (name, size) in const [('tablet', Size(1194, 834)), ('desktop', Size(1280, 800)), ('phoneland', Size(852, 393))]) {
    testWidgets('письмо — $name', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await _shot(tester, 'letter_$name', const MailDetailScreen(emailId: 'e1', accountId: 'a1'),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size);
      await tester.runAsync(db.close);
    });
    testWidgets('ответ — $name', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() => _letter(db));
      await _shot(tester, 'reply_$name', const ComposeScreen(accountId: 'a1', replyToId: 'e1', replyAll: true),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size);
      await tester.runAsync(db.close);
    });
  }

  // Архив Ogneliss (28.10.2026): кнопки на виду, ящики в архиве (один — с
  // другого устройства), «Другие устройства и облако».
  for (final (t, scroll) in const [('light', 0.0), ('light', 1100.0), ('light', 2400.0), ('dark', 0.0)]) {
    testWidgets('архив — $t $scroll', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      final adb = ArchiveDb(NativeDatabase.memory());
      await tester.runAsync(() async {
        await adb.upsertAccount('a1', 'i.petrov@corp.example', 'Иван Петров', 'exchange', 0);
        await adb.upsertAccount('d2', 'i.petrov@home.example', '', 'imap', 0);
        for (final (acc, n) in [('a1', 3), ('d2', 1)]) {
          for (var i = 0; i < n; i++) {
            await adb.addMessage(ArchiveMessageInput(
              accountId: acc,
              folderChain: const [(name: 'Входящие', type: 'inbox')],
              sourceId: '$acc$i',
              subject: 'Отчёт $i',
              fromName: 'Анна',
              fromEmail: 'anna@corp.example',
              date: DateTime(2025, 3, 1 + i),
              searchText: 'Отчёт',
            ));
          }
        }
      });
      await _shot(tester, 'archive_${t}_${scroll.round()}', const ArchiveScreen(),
          theme: _themes[t]!(), db: db, prefs: prefs, extra: [
        archiveVaultProvider.overrideWith(() => _ShotVault(adb)),
      ], before: scroll == 0
          ? null
          : (tester) async {
              // Ниже — расписание, ящики, «Другие устройства и облако».
              await tester.drag(find.byType(ListView), Offset(0, -scroll));
            });
      await tester.runAsync(adb.close);
      await tester.runAsync(db.close);
    });
  }

  // Вход (1.8.8): плитки способов входа; шаг 2 с переключателем
  // «Exchange | IMAP»; «Общие» со шрифтом Medeo Sans.
  for (final t in const ['light', 'dark']) {
    testWidgets('вход — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await _shot(tester, 'login_$t', const LoginScreen(), theme: _themes[t]!(), db: db, prefs: prefs);
      await _shot(tester, 'login_exchange_$t', const LoginScreen(), theme: _themes[t]!(), db: db, prefs: prefs,
          before: (tester) async {
        await tester.enterText(find.byType(TextField).first, 'i.petrov@corp.example');
        await tester.ensureVisible(find.text('Exchange'));
        await tester.tap(find.text('Exchange'));
      });
      await tester.runAsync(db.close);
    });
  }

  // Первый запуск (27.12.2026): условия с одной фразой о приложении, пароль
  // Gmail в три шага, тема шторкой.
  for (final (tag, theme, ts) in const [('light', 'light', 1.0), ('dark_x13', 'dark', 1.3)]) {
    testWidgets('первый запуск — $tag', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      await _shot(tester, 'first_terms_$tag', const LicenseAgreementScreen(), theme: _themes[theme]!(), db: db,
          prefs: prefs, textScale: ts);
      await _shot(tester, 'first_gmail_$tag', const LoginScreen(), theme: _themes[theme]!(), db: db, prefs: prefs,
          textScale: ts, before: (tester) async {
        await tester.enterText(find.byType(TextField).first, 'ivan@gmail.com');
        await tester.tap(find.text('Далее'));
      });
      await _shot(tester, 'theme_sheet_$tag',
          Scaffold(body: Builder(builder: (c) => TextButton(onPressed: () => showThemeQuickSheet(c), child: const Text('тема')))),
          theme: _themes[theme]!(), db: db, prefs: prefs, textScale: ts, before: (tester) => tester.tap(find.text('тема')));
      await tester.runAsync(db.close);
    });
  }

  // Шторки действий и выбор значения (1.8.8) — карточкой, как меню «⋮».
  for (final t in const ['light', 'dark']) {
    testWidgets('карточка действий — $t', (tester) async {
      await _shot(tester, 'action_card_$t', const _CardHost(choice: false), theme: _themes[t]!(),
          before: (tester) async => tester.tap(find.text('open')));
    });
    testWidgets('карточка выбора — $t', (tester) async {
      await _shot(tester, 'choice_card_$t', const _CardHost(choice: true), theme: _themes[t]!(),
          before: (tester) async => tester.tap(find.text('open')));
    });
  }

  // Телефоны разной ширины и плотности, обычный и крупный шрифт — с
  // масштабом интерфейса, как в приложении (1.8.12).
  for (final (dev, size, dpr) in const [
    ('320', Size(320, 568), 2.0),
    ('360', Size(360, 780), 3.0),
    ('412', Size(412, 915), 2.625),
  ]) {
    for (final ts in const [1.0, 1.3, 1.6]) {
      final tag = '${dev}_x${(ts * 10).round()}';
      testWidgets('размеры — лента $tag', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(_db))!;
        await _shot(tester, 'size_mail_$tag', const _MailRows(), theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs,
            size: size, dpr: dpr, textScale: ts);
        await tester.runAsync(db.close);
      });
      testWidgets('размеры — письмо $tag', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(_db))!;
        await tester.runAsync(() => _letter(db));
        await _shot(tester, 'size_letter_$tag', const MailDetailScreen(emailId: 'e1', accountId: 'a1'),
            theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, dpr: dpr, textScale: ts);
        await tester.runAsync(db.close);
      });
      testWidgets('размеры — новое письмо $tag', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(_db))!;
        await _shot(tester, 'size_compose_$tag', const ComposeScreen(accountId: 'a1'),
            theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, dpr: dpr, textScale: ts);
        await tester.runAsync(db.close);
      });
      testWidgets('размеры — настройки $tag', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(_db))!;
        await _shot(tester, 'size_settings_$tag', const SettingsScreen(), theme: AppTheme.lightTheme(1.0), db: db,
            prefs: prefs, size: size, dpr: dpr, textScale: ts);
        await tester.runAsync(db.close);
      });
      testWidgets('размеры — барабаны $tag', (tester) async {
        await _shot(tester, 'size_wheels_$tag', const _WheelHost(), theme: AppTheme.lightTheme(1.0),
            size: size, dpr: dpr, textScale: ts, before: (tester) async => tester.tap(find.text('open')));
      });
    }
  }

  // Меню с семью ящиками на узком экране (1.8.12, замечание 31.10.2026:
  // при пяти и больше ящиках выбор ящиков уходил за край панели).
  for (final (tag, size, ts) in const [('360', Size(360, 780), 1.0), ('320_x13', Size(320, 568), 1.3)]) {
    testWidgets('меню, семь ящиков — $tag', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await tester.runAsync(() async {
        for (var i = 2; i <= 7; i++) {
          await db.into(db.accounts).insert(AccountsCompanion.insert(
                id: 'a$i',
                type: 7,
                email: 'user$i@corp$i.example',
                displayName: 'Ящик $i',
                username: 'user$i',
                createdAt: DateTime(2026),
              ));
        }
      });
      await _shot(tester, 'drawer_7_$tag', const Scaffold(body: MailDrawer()), theme: AppTheme.lightTheme(1.0),
          db: db, prefs: prefs, size: size, textScale: ts);
      await tester.runAsync(db.close);
    });
  }

  // Барабаны даты и времени (1.8.12): одна полоса выбора, изгиб, затухание.
  for (final t in const ['light', 'dark']) {
    testWidgets('барабаны — $t', (tester) async {
      await _shot(tester, 'wheels_$t', const _WheelHost(), theme: _themes[t]!(),
          before: (tester) async => tester.tap(find.text('open')));
    });
  }

  // «Оформление» (1.9.x, просьба владельца 31.10.2026): экран целиком
  // (светлая и тёмная, узкий экран с крупным шрифтом), цветовые темы,
  // плотность ленты.
  for (final (t, scroll) in const [('light', 0.0), ('light', 1000.0), ('dark', 0.0), ('dark', 1000.0)]) {
    testWidgets('оформление — $t $scroll', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'appearance_${t}_${scroll.round()}', const AppearanceScreen(),
          theme: _themes[t]!(), db: db, prefs: prefs, before: scroll == 0
              ? null
              : (tester) async => tester.drag(find.byType(ListView).first, Offset(0, -scroll)));
      await tester.runAsync(db.close);
    });
  }
  for (final (dev, size, dpr, ts) in const [('320_x13', Size(320, 568), 2.0, 1.3), ('412', Size(412, 915), 2.625, 1.0)]) {
    testWidgets('оформление — размер $dev', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'appearance_size_$dev', const AppearanceScreen(),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, dpr: dpr, textScale: ts);
      await _shot(tester, 'appearance_size_${dev}_lower', const AppearanceScreen(),
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: size, dpr: dpr, textScale: ts,
          before: (tester) async => tester.drag(find.byType(ListView).first, const Offset(0, -700)));
      await tester.runAsync(db.close);
    });
  }
  for (final (name, prefsMap, dark) in const [
    ('forest_light', {'s_theme_preset': 'forest'}, false),
    ('sunset_tint_light', {'s_theme_preset': 'sunset', 's_list_tint': 2}, false),
    ('sky_large_dark', {'s_theme_preset': 'sky', 's_corners': 2}, true),
    ('midnight_dark', {'s_theme_preset': 'midnight'}, true),
    ('accent_custom_light', {'s_theme_preset': 'classic', 's_accent': 0xFFC2185B, 's_corners': 0}, false),
  ]) {
    testWidgets('цветовая тема — $name', (tester) async {
      SharedPreferences.setMockInitialValues(prefsMap);
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      final a = SettingsNotifier(prefs).state.appearance();
      Radii.scale = a.radiusScale;
      addTearDown(() => Radii.scale = 1.0);
      final theme = !dark
          ? AppTheme.lightTheme(1.0, appearance: a)
          : (PresetSpec.of(a.preset).blackDark
              ? AppTheme.amoledTheme(1.0, appearance: a)
              : AppTheme.darkTheme(1.0, appearance: a));
      await _shot(tester, 'preset_${name}_appearance', const AppearanceScreen(), theme: theme, db: db, prefs: prefs);
      await _shot(tester, 'preset_${name}_mail', const _MailRows(), theme: theme, db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
  }
  for (final d in ListDensity.values) {
    for (final (dev, size, dpr, ts) in const [
      ('320_x13', Size(320, 568), 2.0, 1.3),
      ('360', Size(360, 780), 3.0, 1.0),
      ('412', Size(412, 915), 2.625, 1.0),
    ]) {
      testWidgets('плотность ${d.name} — $dev', (tester) async {
        SharedPreferences.setMockInitialValues({});
        final prefs = await SharedPreferences.getInstance();
        final db = (await tester.runAsync(_db))!;
        await _shot(tester, 'density_${d.name}_$dev', const _MailRows(),
            theme: AppTheme.lightTheme(1.0, appearance: Appearance(density: d)),
            db: db, prefs: prefs, size: size, dpr: dpr, textScale: ts);
        await tester.runAsync(db.close);
      });
    }
  }

  for (final font in const ['roboto', 'medeo']) {
    testWidgets('общие — шрифт $font', (tester) async {
      SharedPreferences.setMockInitialValues({'s_ui_font': font});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      AppTheme.fontFamily = AppTheme.familyFor(font);
      addTearDown(() => AppTheme.fontFamily = AppTheme.robotoFamily);
      await _shot(tester, 'general_$font', const AppearanceScreen(), theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs,
          before: (tester) async {
        await tester.drag(find.byType(ListView), const Offset(0, -500));
      });
      await tester.runAsync(db.close);
    });
  }

  // Все экраны настроек на телефоне во всю длину (05.12.2026, разбор
  // «многим пользователям экран настроек кажется сложным»; новое дерево —
  // docs/plan/SETTINGS_REVIEW_2026-12.md): что где лежит.
  // Запуск: flutter test tool/shots --plain-name «настройки телефона» --update-goldens
  for (final (name, screen) in <(String, Widget)>[
    ('main', const SettingsScreen()),
    ('accounts', const AccountsSettingsScreen()),
    ('appearance', const AppearanceScreen()),
    ('general', const AppearanceScreen()),
    ('notifications', const NotificationsSettingsScreen()),
    ('widgets', const WidgetsSettingsScreen()),
    ('accessibility', const AccessibilityScreen()),
    ('mail_reading', const MailSettingsScreen()),
    ('mail_open', const MailSettingsScreen(part: MailSettingsPart.open)),
    ('mail_compose', const MailSettingsScreen(part: MailSettingsPart.compose)),
    ('mail_files', const MailSettingsScreen(part: MailSettingsPart.files)),
    ('mail_translate', const MailSettingsScreen(part: MailSettingsPart.translate)),
    ('mail_safety', const MailSettingsScreen(part: MailSettingsPart.safety)),
    ('swipes', const SwipeSettingsScreen()),
    ('templates', const TemplatesSettingsScreen()),
    ('vip', const VipSettingsScreen()),
    ('sections', const ProfileSettingsScreen()),
    ('calendar', const CalendarSettingsScreen()),
    ('contacts', const ContactsSettingsScreen()),
    ('tasks', const TasksSettingsScreen()),
    ('sync', const SyncSettingsScreen()),
    ('permissions', const PermissionsSettingsScreen()),
    ('privacy', const PrivacySettingsScreen()),
    ('data', const DataSettingsScreen()),
    ('advanced', const AdvancedSettingsScreen()),
    ('experimental', const ExperimentalSettingsScreen()),
  ]) {
    testWidgets('настройки телефона — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'phone_settings_$name', screen,
          theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: const Size(393, 3200), dpr: 1, textScale: 1.0);
      await tester.runAsync(db.close);
    });
  }

  // Предложения с форума (26.12.2026, HANDOFF 4.60): приглашение ящика
  // Exchange, флажок со своей датой и временем, перо над строкой, поиск
  // настроек, шрифт из файла.
  // Запуск: flutter test tool/shots --plain-name «форум» --update-goldens
  for (final t in const ['light', 'dark']) {
    testWidgets('форум: приглашение — $t', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_ewsDb))!;
      await _shot(tester, 'forum_invite_$t', const MailDetailScreen(emailId: 'inv', accountId: 'a1'),
          theme: _themes[t]!(), db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
    testWidgets('форум: флажок — $t', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_ewsDb))!;
      final mail = EmailModel(
        id: 'fl',
        accountId: 'a1',
        folderId: 'inbox',
        from: const EmailAddress(email: 'v.belova@corp.example', displayName: 'Вера Белова'),
        to: const [EmailAddress(email: 'i.petrov@corp.example', displayName: 'Иван Петров')],
        subject: 'Протокол совещания',
        receivedAt: DateTime.now(),
        isFlagged: true,
        followUpAt: _flagAt(),
      );
      await _shot(tester, 'forum_flag_sheet_$t', const _MailRows(), theme: _themes[t]!(), db: db, prefs: prefs,
          before: (tt) async => unawaited(pickFlagDue(tt.element(find.byType(ListView)), mail)));
      await _shot(tester, 'forum_flag_pick_$t', const _MailRows(), theme: _themes[t]!(), db: db, prefs: prefs,
          before: (tt) async {
        unawaited(pickFlagDue(tt.element(find.byType(ListView)), mail));
        await _settle(tt);
        await tt.tap(find.byIcon(AppIcons.edit_calendar));
      });
      await tester.runAsync(db.close);
    });
    testWidgets('форум: лента — $t', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_ewsDb))!;
      await _shellShot(tester, 'forum_list_$t', '/mail', db: db, prefs: prefs, theme: _themes[t]!());
      await tester.runAsync(db.close);
    });
  }
  testWidgets('форум: письмо с флажком', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_ewsDb))!;
    await _shot(tester, 'forum_flag_letter', const MailDetailScreen(emailId: 'fl', accountId: 'a1'),
        theme: _themes['light']!(), db: db, prefs: prefs);
    await tester.runAsync(db.close);
  });
  for (final (name, kind) in const [('mouse', PointerDeviceKind.mouse), ('pen', PointerDeviceKind.stylus)]) {
    testWidgets('форум: над строкой $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 'reading_pane_asked_v1': true});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_ewsDb))!;
      await _shellShot(tester, 'forum_hover_$name', '/mail', db: db, prefs: prefs, before: (t) async {
        final g = await t.createGesture(kind: kind);
        await g.addPointer(location: Offset.zero);
        await g.moveTo(t.getCenter(find.text('Протокол совещания')));
        addTearDown(g.removePointer);
      });
      await tester.runAsync(db.close);
    });
  }
  for (final (name, query) in const [('contacts', 'контакты на'), ('font', 'шрифт')]) {
    testWidgets('форум: поиск настроек — $name', (tester) async {
      SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shellShot(tester, 'forum_search_$name', '/settings', db: db, prefs: prefs, before: (t) async {
        await t.tap(find.byKey(const ValueKey('settings_search_field')));
        await _settle(t);
        await t.enterText(find.byType(TextField).first, query);
      });
      await tester.runAsync(db.close);
    });
  }
  testWidgets('форум: шрифт из файла', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1', 's_ui_font': 'custom'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_ewsDb))!;
    final dir = Directory.systemTemp.createTempSync('shot_font');
    UiFontLoader.debugDir = dir;
    addTearDown(() {
      dir.deleteSync(recursive: true);
      UiFontLoader.reset();
      AppTheme.fontFamily = AppTheme.robotoFamily;
    });
    await tester.runAsync(() async {
      final f = await UiFontLoader.addOwn(
          prefs, 'MyFont.otf', await File('assets/fonts/OpenDyslexic-Regular.otf').readAsBytes());
      await UiFontLoader.selectOwn(prefs, f!);
    });
    AppTheme.fontFamily = AppTheme.familyFor('custom');
    await _shot(tester, 'forum_font_settings', const AppearanceScreen(),
        theme: AppTheme.lightTheme(1.0), db: db, prefs: prefs, size: const Size(393, 3200), dpr: 1, textScale: 1.0);
    await _shellShot(tester, 'forum_font_list', '/mail', db: db, prefs: prefs, theme: AppTheme.lightTheme(1.0));
    await tester.runAsync(db.close);
  });

  // Свои шрифты — в интерфейсе и в письмах, «Чем позвонить» (27.12.2026).
  testWidgets('шрифты письма и звонок', (tester) async {
    SharedPreferences.setMockInitialValues({'s_active_account': 'a1'});
    final prefs = await SharedPreferences.getInstance();
    final db = (await tester.runAsync(_ewsDb))!;
    final dir = Directory.systemTemp.createTempSync('shot_fonts');
    UiFontLoader.debugDir = dir;
    addTearDown(() {
      dir.deleteSync(recursive: true);
      UiFontLoader.reset();
      PhoneActions.debugApps = null;
    });
    await tester.runAsync(() async {
      for (final f in const ['Regular', 'Bold']) {
        await UiFontLoader.addOwn(prefs, '$f.otf', await File('assets/fonts/OpenDyslexic-$f.otf').readAsBytes());
      }
    });
    await _shot(tester, 'fonts_ui', const AppearanceScreen(),
        theme: _themes['light']!(), db: db, prefs: prefs, size: const Size(393, 3400), dpr: 1);
    await _shot(tester, 'fonts_letter', const AccountScreen(accountId: 'a1', page: AccountPage.sending),
        theme: _themes['light']!(), db: db, prefs: prefs, before: (t) async {
      await t.tap(find.text('Стиль текста'));
      await _settle(t);
      await t.tap(find.text('OpenDyslexic'));
      await _settle(t);
    });
    PhoneActions.debugApps = (_) => const [
          PhoneApp(id: 1, mime: 'x.com.whatsapp.voip.call', label: 'Голосовой звонок +7 912 345-67-89', app: 'WhatsApp'),
          PhoneApp(id: 2, mime: 'x.com.whatsapp.video.call', label: 'Видеозвонок +7 912 345-67-89', app: 'WhatsApp'),
          PhoneApp(id: 3, mime: 'x.telegram.messenger.android.call', label: 'Аудиозвонок +7 912 345-67-89', app: 'Telegram'),
          PhoneApp(id: 4, mime: 'x.viber_number_call', label: 'Бесплатный звонок +7 912 345-67-89', app: 'Viber'),
        ];
    for (final theme in const ['light', 'dark']) {
      await _shot(
          tester,
          'call_via_$theme',
          Builder(
              builder: (c) => Scaffold(
                    appBar: AppBar(title: const Text('Контакт')),
                    body: ListTile(
                        title: const Text('+7 912 345-67-89'),
                        onTap: () => PhoneActions.call('+7 912 345-67-89', AppLocalizations.of(c), context: c)),
                  )),
          theme: _themes[theme]!(),
          db: db,
          prefs: prefs, before: (t) async {
        await t.tap(find.text('+7 912 345-67-89'));
        await _settle(t);
      });
    }
    await tester.runAsync(db.close);
  });

  for (final t in const ['light', 'dark', 'contrast']) {
    testWidgets('настройки — $t', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final db = (await tester.runAsync(_db))!;
      await _shot(tester, 'settings_$t', const SettingsScreen(), theme: _themes[t]!(), db: db, prefs: prefs);
      await tester.runAsync(db.close);
    });
  }

  // Обход всех маршрутов настоящего роутера (01.01.2027, просьба владельца:
  // «пройдёмся по всему интерфейсу»): снимок каждого экрана и проверка —
  // не влезло, мелкий текст, мелкие и безымянные кнопки, контраст.
  // Отчёт — out/audit.txt. Запуск:
  //   flutter test tool/shots/shots_test.dart --plain-name "обход —" --update-goldens
  final report = File('tool/shots/out/audit_${Platform.environment['AUDIT'] ?? 'all'}.txt');
  final only = Platform.environment['AUDIT']?.split(',');
  for (final (tag, size, scale, lang, dark, shot) in [
    ('phone', const Size(393, 852), 1.0, 'ru', false, true),
    ('dark', const Size(393, 852), 1.0, 'ru', true, true),
    ('small', const Size(320, 640), 2.0, 'ru', false, true),
    ('de', const Size(360, 780), 1.3, 'de', false, false),
    ('ar', const Size(360, 780), 1.0, 'ar', false, false),
    ('tablet', const Size(1194, 834), 1.0, 'ru', false, true),
    // Основные языки на узком телефоне (01.01.2027, просьба владельца:
    // «подписи не прыгают, не съезжают и не ломают интерфейс»):
    //   AUDIT=l-de,l-fr flutter test … --plain-name "обход —"
    for (final l in ['ru', 'en', 'de', 'fr', 'es', 'pt', 'it', 'pl', 'tr', 'zh', 'ja', 'ko', 'ar'])
      ('l-$l', const Size(360, 780), 1.0, l, false, true),
  ]) {
    if (only != null ? !only.contains(tag) : tag.startsWith('l-')) continue;
    for (final route in _auditRoutes) {
      testWidgets('обход — $tag $route', (tester) async {
        SharedPreferences.setMockInitialValues(
            {'s_active_account': 'a1', 's_locale': lang, 'reading_pane_asked_v1': true});
        FlutterSecureStorage.setMockInitialValues({});
        final dir = Directory.systemTemp.createTempSync('audit');
        addTearDown(() => dir.deleteSync(recursive: true));
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), (_) async => dir.path);
        final prefs = await SharedPreferences.getInstance();
        // Как у новой установки на этом языке.
        await tester.runAsync(() async => StarterSet.write(prefs, await AppLocalizations.load(lang)));
        final db = (await tester.runAsync(() async {
          final db = await _db();
          await _letter(db);
          await _inbox(db);
          await _demoPim(db);
          return db;
        }))!;
        final long = route.startsWith('/settings') && size.width < 600 && shot;
        final real = long ? Size(size.width, 1900) : size;
        tester.view.physicalSize = real * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        AppBottomBar.debugIgnoreDesktopPlatform = true;
        addTearDown(() => AppBottomBar.debugIgnoreDesktopPlatform = false);
        debugDisableShadows = false;
        final found = <String>{};
        final old = FlutterError.onError;
        FlutterError.onError = (d) {
          final m = d.exceptionAsString().split('\n').take(Platform.environment['AUDIT_FULL'] == null ? 1 : 12).join(' | ');
          final where = RegExp(r'lib/[\w/]+\.dart:\d+').firstMatch(d.toString())?.group(0) ?? '';
          found.add('ОШИБКА $m $where');
        };
        final c = ProviderContainer(overrides: [
          databaseProvider.overrideWithValue(db),
          sharedPrefsProvider.overrideWithValue(prefs),
          certPinningProvider.overrideWithValue(CertificatePinningService(prefs)),
        ]);
        final router = c.read(appRouterProvider);
        router.go(route.startsWith('/mail') || route.startsWith('/login') ? route.split('#').first : '/mail');
        await tester.pumpWidget(UncontrolledProviderScope(
          container: c,
          child: MaterialApp.router(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.darkTheme(1.0) : AppTheme.lightTheme(1.0),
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
              final mq = MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale));
              final zoom = UiZoom.auto(mq.size, scale.clamp(0.8, TextScaleLimits.app));
              UiZoom.current = zoom;
              return MediaQuery(
                data: mq,
                child: UiZoomBox(
                  zoom: zoom,
                  child: MediaQuery(
                      data: UiZoom.scaleData(mq, zoom)
                          .copyWith(textScaler: TextScaler.linear(scale).clamp(maxScaleFactor: TextScaleLimits.app)),
                      child: child!),
                ),
              );
            },
          ),
        ));
        await _settle(tester);
        final [path, ...steps] = route.split('#');
        if (!path.startsWith('/mail') && !path.startsWith('/login')) {
          unawaited(router.push(path, extra: path == '/notes/edit' ? 'n1' : null));
          await _settle(tester);
        }
        for (final ru in steps) {
          final step = lang == 'ru' ? ru : _inLanguage(ru, lang);
          final f = switch (step[0]) {
            '@' => find.byTooltip(step.substring(1)),
            '~' => find.text(step.substring(1)),
            _ => find.text(step),
          }
              .hitTestable();
          if (f.evaluate().isEmpty) {
            found.add('НЕТ «$step»');
            continue;
          }
          step[0] == '~' ? await tester.longPress(f.first) : await tester.tap(f.first);
          await _settle(tester);
        }
        for (final (where, f) in [
          ('ЗАГОЛОВОК', find.descendant(of: find.byType(AppBar), matching: find.byType(RichText))),
          ('КНОПКА', find.descendant(of: find.bySubtype<ButtonStyleButton>(), matching: find.byType(RichText))),
        ]) {
          for (final t in tester.renderObjectList<RenderParagraph>(f)) {
            if (t.didExceedMaxLines) found.add('ОБРЕЗАН $where «${t.text.toPlainText()}»');
          }
        }
        if (tag.startsWith('l-')) found.addAll(_labelFaults(tester, lang));
        if (tag == 'phone' || tag == 'dark') {
          final h = tester.ensureSemantics();
          await tester.pump();
          for (final (name, g) in [
            if (tag == 'phone') ('МАЛО', iOSTapTargetGuideline),
            if (tag == 'phone') ('БЕЗ ИМЕНИ', labeledTapTargetGuideline),
            ('КОНТРАСТ', textContrastGuideline),
          ]) {
            final r = await g.evaluate(tester);
            if (!r.passed) {
              for (final l in r.reason!.split('\n').where((l) => l.trim().isNotEmpty)) {
                found.add('$name ${l.trim()}');
              }
            }
          }
          h.dispose();
          if (tag == 'phone') {
            for (final t in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
              t.text.visitChildren((s) {
                final f = s is TextSpan && (s.text ?? '').trim().isNotEmpty ? s.style?.fontSize : null;
                if (f != null && f < 11) found.add('МЕЛКО ${f.toStringAsFixed(1)} «${(s as TextSpan).text}»');
                return true;
              });
            }
          }
        }
        final file = route.toLowerCase().replaceAll('~', 'z').replaceAll(RegExp(r'[^a-zа-яё0-9]+'), '_');
        if (shot) await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/audit/${tag}_$file.png'));
        await tester.pumpWidget(const SizedBox());
        // До закрытия базы: её потоки останавливаются по таймеру.
        c.dispose();
        WorkScheduler.instance.releaseHold();
        await tester.pump(const Duration(minutes: 2));
        FlutterError.onError = old;
        debugDisableShadows = true;
        for (Object? e = tester.takeException(); e != null; e = tester.takeException()) {
          found.add('ИСКЛЮЧЕНИЕ ${'$e'.split('\n').first}');
        }
        await tester.runAsync(db.close);
        report.writeAsStringSync('== $tag $route\n${found.map((f) => '  $f\n').join()}', mode: FileMode.append);
      });
    }
  }
}

/// Действие обхода («@Фильтр») словами языка [lang]; содержимое писем и имён
/// остаётся по-русски.
String _inLanguage(String step, String lang) {
  final mark = step[0] == '@' || step[0] == '~' ? step[0] : '';
  final text = step.substring(mark.length);
  final l10n = AppLocalizations(Locale(lang));
  // «Ещё», «День» — у нескольких строк: берётся та, что есть на экране.
  for (final e in StringsStore.parse(File('assets/l10n/ru.xml').readAsStringSync()).strings.entries) {
    if (e.value != text) continue;
    final v = l10n.tr(e.key);
    final f = mark == '@' ? find.byTooltip(v) : find.text(v);
    if (f.hitTestable().evaluate().isNotEmpty) return '$mark$v';
  }
  return step;
}

/// Русские строки приложения: нашлись на другом языке — забыт перевод.
final _russian = StringsStore.parse(File('assets/l10n/ru.xml').readAsStringSync()).strings.values.toSet();

/// Подписи, которым тесно: обрезаны, разорваны посреди слова, кнопка в
/// несколько строк, сильно ужаты. Письма и имена в демонстрационной базе —
/// по-русски, поэтому на других языках кириллица — содержимое, не подпись.
Iterable<String> _labelFaults(WidgetTester tester, String lang) sync* {
  final cyrillic = RegExp('[а-яё]', caseSensitive: false);
  final letter = RegExp(r'\p{L}', unicode: true);
  final cjk = const {'zh', 'ja', 'ko'}.contains(lang);
  final inButton = tester
      .renderObjectList<RenderParagraph>(
          find.descendant(of: find.bySubtype<ButtonStyleButton>(), matching: find.byType(RichText)))
      .toSet();
  for (final t in tester.renderObjectList<RenderParagraph>(find.byType(RichText))) {
    if (!t.hasSize || t.size.isEmpty) continue;
    final text = t.text.toPlainText();
    // Значок — один знак шрифта символов; U+FFFC — виджет внутри текста.
    if (text.trim().length < 2 || text.contains('\uFFFC')) continue;
    if (lang != 'ru' && cyrillic.hasMatch(text)) {
      if (_russian.contains(text) && !const {'Входящие', 'Русский'}.contains(text)) yield 'ПО-РУССКИ «$text»';
      continue;
    }
    if (t.didExceedMaxLines) yield 'ОБРЕЗАНО «$text»';
    final p = TextPainter(
      text: t.text,
      textAlign: t.textAlign,
      textDirection: t.textDirection,
      textScaler: t.textScaler,
      strutStyle: t.strutStyle,
      maxLines: t.maxLines,
    )..layout(maxWidth: t.constraints.maxWidth);
    final lines = p.computeLineMetrics().length;
    if (lines > 1 && inButton.contains(t)) yield 'КНОПКА, СТРОК $lines «$text»';
    if (lines > 1 && !cjk) {
      for (var at = 0;;) {
        final end = p.getLineBoundary(TextPosition(offset: at)).end;
        if (end <= at || end >= text.length) break;
        if (letter.hasMatch(text[end - 1]) && letter.hasMatch(text[end])) {
          yield 'РАЗРЫВ СЛОВА «${text.substring(0, end)}|${text.substring(end)}»';
          break;
        }
        at = end;
      }
    }
    p.dispose();
  }
  for (final f in tester.renderObjectList<RenderFittedBox>(find.byType(FittedBox))) {
    final c = f.child;
    if (c == null || !c.hasSize || !f.hasSize || c.size.width <= 0 || f.size.width <= 0) continue;
    final k = f.size.width / c.size.width;
    if (k >= 0.8) continue;
    final texts = <String>[];
    void walk(RenderObject o) {
      if (o is RenderParagraph && o.text.toPlainText().trim().length > 1) texts.add(o.text.toPlainText());
      o.visitChildren(walk);
    }

    walk(c);
    if (texts.isNotEmpty && (lang == 'ru' || !texts.any(cyrillic.hasMatch))) {
      yield 'УЖАТО ${(k * 100).round()} % «${texts.join(' ')}»';
    }
  }
}

/// Открытый архив для снимка: база в памяти, без ключей и файлов.
class _ShotVault extends ArchiveVault {
  _ShotVault(this._fake);
  final ArchiveDb _fake;

  @override
  ArchiveDb? get db => _fake;

  @override
  Future<ArchiveVaultState> build() async => ArchiveVaultState(
        ArchiveStatus.open,
        header: ArchiveHeader(id: 'shot', name: '', created: DateTime(2026, 10, 1), app: '1.8.7', keys: const {}),
      );
}

/// Экран для снимков карточек действий и выбора: кнопка «open».
class _CardHost extends StatelessWidget {
  final bool choice;
  const _CardHost({required this.choice});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Ogneliss Mail')),
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () => choice
                  ? showChoiceSheet<int>(
                      context,
                      title: 'Сортировка',
                      selected: 1,
                      entries: const [
                        AppMenuEntry(value: 0, label: 'Сначала новые'),
                        AppMenuEntry(value: 1, label: 'Сначала старые'),
                        AppMenuEntry(value: 2, label: 'По отправителю'),
                        AppMenuEntry(value: 3, label: 'По теме'),
                      ],
                    )
                  : showActionSheet<int>(
                      context,
                      title: 'Анна Смирнова',
                      subtitle: 'anna.smirnova@corp.example',
                      leading: const CircleAvatar(child: Text('А')),
                      items: const [
                        ActionSheetItem(icon: AppIcons.person, label: 'В «Кому»', value: 0),
                        ActionSheetItem(icon: AppIcons.group, label: 'В «Копию»', value: 1),
                        ActionSheetItem(icon: AppIcons.content_copy, label: 'Скопировать адрес', value: 2),
                        ActionSheetItem(icon: AppIcons.close, label: 'Убрать', value: 3, destructive: true),
                      ],
                      footer: const Padding(
                        padding: EdgeInsets.fromLTRB(Space.l, Space.xs, Space.l, Space.s),
                        child: Text('Адрес можно перетащить в другое поле'),
                      ),
                    ),
              child: const Text('open'),
            ),
          ),
        ),
      );
}

class _WheelHost extends StatelessWidget {
  const _WheelHost();

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Создать встречу')),
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () => showWheelDateTimePicker(context, initial: DateTime(2026, 10, 30, 21, 30)),
              child: const Text('open'),
            ),
          ),
        ),
      );
}

const _auditRoutes = [
  // Действия на экранах: «#текст» — нажать, «#@подсказка», «#~удержать».
  '/mail#Меню', '/mail#~Договор поставки № 15', '/mail#@Фильтр', '/mail#@Поиск', '/mail/detail/e1?accountId=a1#Ещё',
  '/mail/detail/e1?accountId=a1#Переслать', '/calendar#День', '/calendar#3 дня', '/calendar#Неделя', '/calendar#Месяц',
  '/contacts#Анна Смирнова', '/tasks#Отчёт за октябрь', '/tasks#~Отчёт за октябрь',
  '/tasks#@Новая задача', '/notes#~Идеи по отчёту', '/compose?accountId=a1#@Ещё', '/assignments#@Поручение',
  '/settings/rules#Новое правило', '/settings/categories#Добавить', '/settings/mail/files#Размер фото при отправке',
  '/settings/account/a1#Цвет ящика', '/settings/account/a1/receiving#Проверка почты', '/create-event#Начало',
  '/create-event#Нет',
  '/mail', '/mail/detail/e1?accountId=a1', '/mail/conversation/c1?accountId=a1', '/login', '/login?mode=add', '/license', //
  '/calendar', '/contacts', '/tasks', '/notes', '/my-day', '/accounts', '/assignments', '/files', '/triage', '/outbox',
  '/compose?accountId=a1', '/compose?accountId=a1&replyToId=e1', '/vip-settings', '/create-event',
  '/event/c1?accountId=a1', '/notes/edit', '/subscriptions', '/archive', '/contacts/duplicates', '/contacts/me',
  '/setup/mailbox', '/settings', '/settings/trackers', '/settings/advanced', '/settings/sync', '/settings/rules',
  '/settings/accessibility', '/settings/dlp', '/settings/experimental', '/settings/server-rules?accountId=a1',
  '/settings/recover-deleted?accountId=a1', '/settings/sieve?accountId=a1', '/settings/delivery-schedule',
  '/settings/profile', '/settings/general', '/settings/appearance', '/settings/mail', '/settings/mail/open',
  '/settings/mail/compose', '/settings/mail/files', '/settings/mail/translate', '/settings/mail/safety',
  '/settings/calendar', '/settings/contacts', '/settings/tasks', '/settings/notes', '/settings/categories',
  '/settings/templates', '/settings/privacy', '/settings/data', '/settings/widgets', '/settings/storage',
  '/settings/backup', '/settings/archive', '/settings/folder-sync?accountId=a1', '/settings/conflicts', '/settings/logs',
  '/settings/auto-reply?accountId=a1', '/settings/signatures?accountId=a1', '/settings/accounts', '/settings/account/a1',
  '/settings/account/a1/receiving', '/settings/account/a1/sending', '/settings/security', '/settings/permissions',
  '/settings/aliases', '/settings/notifications', '/settings/automation', '/settings/about', '/settings/faq',
  '/settings/swipes', '/settings/peek-buttons', '/settings/groups', '/settings/shared-mailbox?parent=a1',
];

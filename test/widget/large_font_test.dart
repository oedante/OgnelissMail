// Крупный системный шрифт, 200 % (27.12.2026, доступность): на узком телефоне
// ничего не вылезает за края. Каждый экран прокручивается до конца — строки
// ниже первого экрана тоже строятся. Предел — TextScaleLimits.app, масштаб —
// UiZoom.auto, как в main.dart.
//
// Там же (01.01.2027, ревью 2.11.1, пункт 13) — и при обычном шрифте на экране
// 412: всё, что нажимается, не меньше 44 точек экрана.
import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/providers/database_provider.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/archive/screens/archive_screen.dart';
import 'package:ogneliss/features/assignments/assignments_screen.dart';
import 'package:ogneliss/features/assignments/assignments_summary_screen.dart';
import 'package:ogneliss/features/auth/screens/license_agreement_screen.dart';
import 'package:ogneliss/features/auth/screens/login_screen.dart';
import 'package:ogneliss/features/calendar/screens/calendar_screen.dart';
import 'package:ogneliss/features/calendar/screens/create_event_screen.dart';
import 'package:ogneliss/features/compose/screens/compose_screen.dart';
import 'package:ogneliss/features/contacts/screens/contact_groups_screen.dart';
import 'package:ogneliss/features/contacts/screens/contacts_screen.dart';
import 'package:ogneliss/features/help/faq_screen.dart';
import 'package:ogneliss/features/mail/screens/accounts_board_screen.dart';
import 'package:ogneliss/features/mail/screens/attachment_hub_screen.dart';
import 'package:ogneliss/features/mail/screens/mail_detail_screen.dart';
import 'package:ogneliss/features/mail/screens/outbox_screen.dart';
import 'package:ogneliss/features/mail/screens/smart_folders_screen.dart';
import 'package:ogneliss/features/mail/screens/subscriptions_screen.dart';
import 'package:ogneliss/features/mail/screens/triage_screen.dart';
import 'package:ogneliss/features/mail/widgets/later_sheet.dart';
import 'package:ogneliss/features/mail/widgets/mail_drawer.dart';
import 'package:ogneliss/features/my_day/my_day_screen.dart';
import 'package:ogneliss/features/notes/screens/note_edit_screen.dart';
import 'package:ogneliss/features/notes/screens/notes_screen.dart';
import 'package:ogneliss/features/settings/screens/about_screen.dart';
import 'package:ogneliss/features/settings/screens/accessibility_screen.dart';
import 'package:ogneliss/features/settings/screens/account_screen.dart';
import 'package:ogneliss/features/settings/screens/accounts_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/advanced_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/appearance_screen.dart';
import 'package:ogneliss/features/settings/screens/automation_screen.dart';
import 'package:ogneliss/features/settings/screens/backup_screen.dart';
import 'package:ogneliss/features/settings/screens/calendar_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/category_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/contacts_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/data_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/delivery_schedule_screen.dart';
import 'package:ogneliss/features/settings/screens/folder_sync_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/general_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/mail_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/notifications_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/peek_buttons_screen.dart';
import 'package:ogneliss/features/settings/screens/privacy_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/security_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/settings_screen.dart';
import 'package:ogneliss/features/settings/screens/signatures_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/swipe_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/sync_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/tasks_settings_screen.dart';
import 'package:ogneliss/features/settings/screens/widgets_settings_screen.dart';
import 'package:ogneliss/features/tasks/screens/tasks_screen.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/background/work_scheduler.dart';
import 'package:ogneliss/widgets/common/text_scale_cap.dart';
import 'package:ogneliss/widgets/common/ui_zoom.dart';

import '../support/tap_targets.dart';
import '../support/menu_harness.dart' show prefsOf, pumpShell, openMenu, done, seed, settle;

const _size = Size(360, 780);

Future<AppDatabase> _data() async {
  final db = await seed(accounts: 2, unread: [3]);
  // Локальный ящик: экраны не должны ходить в сеть.
  await db.update(db.accounts).write(const AccountsCompanion(type: Value(7)));
  final now = DateTime.now();
  final d0 = DateTime(now.year, now.month, now.day);
  var i = 0;
  for (final (title, day, hour, len) in const [
    ('Планёрка отдела', 0, 23, 30), ('Созвон с подрядчиком по смете', 1, 11, 60), ('Приёмка станции', 1, 16, 60),
  ]) {
    await db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
          id: 'c${i++}', accountId: 'a1', title: title, location: const Value('Переговорная 4'),
          startTime: d0.add(Duration(days: day, hours: hour)),
          endTime: d0.add(Duration(days: day, hours: hour, minutes: len)), createdAt: now,
        ));
  }
  for (final (title, day) in const [('Отчёт за октябрь', 0), ('Подготовить презентацию для совещания', 1), ('Узнать про акт', -1)]) {
    await db.into(db.tasks).insert(TasksCompanion.insert(
          id: 't${i++}', accountId: 'a1', title: title, createdAt: now, dueDate: Value(d0.add(Duration(days: day)))));
  }
  for (final name in const ['Анна Смирнова', 'Борис Орлов', 'Константин Константинопольский']) {
    await db.into(db.contacts).insert(ContactsCompanion.insert(
          id: 'p${i++}', accountId: const Value('a1'), email: 'p$i@corp.example', displayName: name,
          jobTitle: const Value('Ведущий инженер'), phoneWork: const Value('+7 495 100-10-01')));
  }
  await db.into(db.notes).insert(NotesCompanion.insert(
        id: 'n1', accountId: const Value('a1'), title: const Value('Вопросы к планёрке'),
        body: const Value('Сроки ремонта; график отпусков.'), createdAt: now, modifiedAt: now));
  return db;
}

Future<void> _pump(WidgetTester t, Widget home, AppDatabase db, {double scale = 2, Size size = _size}) async {
  FlutterSecureStorage.setMockInitialValues({});
  t.view.physicalSize = size * 2;
  t.view.devicePixelRatio = 2;
  addTearDown(t.view.reset);
  final prefs = await prefsOf();
  await t.pumpWidget(ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      sharedPrefsProvider.overrideWithValue(prefs),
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
      home: home,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final zoom = UiZoom.auto(mq.size, scale);
        return UiZoomBox(
          zoom: zoom,
          child: MediaQuery(
            data: UiZoom.scaleData(mq, zoom)
                .copyWith(textScaler: TextScaler.linear(scale).clamp(maxScaleFactor: TextScaleLimits.app)),
            child: child!,
          ),
        );
      },
    ),
  ));
  await settle(t, 6);
}

/// До конца самого высокого прокручиваемого списка.
Future<void> _scrollThrough(WidgetTester t, [void Function()? onStep]) async {
  onStep?.call();
  final lists = [
    for (final e in find.byType(Scrollable).evaluate())
      if ((e.widget as Scrollable).axisDirection == AxisDirection.down) (e as StatefulElement).state as ScrollableState,
  ]..sort((a, b) => (b.context.size?.height ?? 0).compareTo(a.context.size?.height ?? 0));
  if (lists.isEmpty) return;
  final p = lists.first.position;
  for (var i = 0; i < 40 && p.hasContentDimensions && p.pixels < p.maxScrollExtent - 1; i++) {
    p.jumpTo((p.pixels + 450).clamp(0, p.maxScrollExtent));
    await t.pump(const Duration(milliseconds: 50));
    onStep?.call();
  }
}

/// Меньше 44 нарочно: рядом есть другой способ или размер задан системой.
bool _mayBeSmall(String target) =>
    target.startsWith('[поле]') || // выделяемый текст, поле ввода внутри строки
    RegExp(r'^[А-ЯЁ#] \d').hasMatch(target) || // буква указателя контактов: есть поиск и прокрутка
    target.contains('· свободно ') || // свободные дни расписания: встреча — кнопкой «+»
    target.startsWith('Закрыть 4'); // ручка шторки: закрывается жестом и нажатием мимо

/// Кнопка, открывающая шторку [open].
class _Host extends StatelessWidget {
  final void Function(BuildContext context) open;
  const _Host(this.open);

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: Center(child: TextButton(onPressed: () => open(context), child: const Text('open'))));
}

/// Выполняет [body] и возвращает, где не поместилось: «файл:строка — на
/// сколько». Обработчик ошибок возвращается до конца теста — так требует
/// тестовая привязка.
Future<Set<String>> _overflows(Future<void> Function() body) async {
  final out = <String>{};
  final old = FlutterError.onError;
  FlutterError.onError = (d) {
    final s = d.exceptionAsString();
    if (!s.contains('overflowed')) return old?.call(d);
    final info = [
      for (final n in debugTransformDebugCreator(d.informationCollector?.call() ?? const []))
        n.toStringDeep(minLevel: DiagnosticLevel.info),
    ].join(' ');
    final where = RegExp(r'(lib/[\w/]+\.dart:\d+)').firstMatch(info);
    out.add('${where?.group(1) ?? info} — $s');
  };
  try {
    await body();
  } finally {
    FlutterError.onError = old;
  }
  return out;
}

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  for (final (name, screen) in <(String, Widget)>[
    ('письмо', const MailDetailScreen(emailId: 'e0-0', accountId: 'a1')),
    ('новое письмо', const ComposeScreen(accountId: 'a1')),
    ('календарь', const CalendarScreen()),
    ('встреча', const CreateEventScreen()),
    ('задачи', const TasksScreen()),
    ('контакты', const ContactsScreen()),
    ('группы контактов', const ContactGroupsScreen()),
    ('заметки', const NotesScreen()),
    ('заметка', const NoteEditScreen()),
    ('мой день', const MyDayScreen()),
    ('поручения', const AssignmentsScreen()),
    ('сводка поручений', const AssignmentsSummaryScreen()),
    ('сводка ящиков', const AccountsBoardScreen()),
    ('исходящие', const OutboxScreen()),
    ('избранное', const SmartFoldersScreen()),
    ('рассылки', const SubscriptionsScreen()),
    ('разбор', const TriageScreen()),
    ('вложения', const AttachmentHubScreen()),
    ('архив', const ArchiveScreen()),
    ('вход', const LoginScreen()),
    ('условия', const LicenseAgreementScreen()),
    ('справка', const FaqScreen()),
    ('настройки', const SettingsScreen()),
    ('ящик', const AccountScreen(accountId: 'a1')),
    ('ящики', const AccountsSettingsScreen()),
    ('оформление', const AppearanceScreen()),
    ('общие', const GeneralSettingsScreen()),
    ('почта', const MailSettingsScreen()),
    ('подписи', const SignaturesSettingsScreen()),
    ('уведомления', const NotificationsSettingsScreen()),
    ('синхронизация', const SyncSettingsScreen()),
    ('папки', const FolderSyncSettingsScreen()),
    ('настройки календаря', const CalendarSettingsScreen()),
    ('настройки задач', const TasksSettingsScreen()),
    ('настройки контактов', const ContactsSettingsScreen()),
    ('свайпы', const SwipeSettingsScreen()),
    ('кнопки письма', const PeekButtonsScreen()),
    ('категории', const CategorySettingsScreen()),
    ('автоматизация', const AutomationScreen()),
    ('доставка', const DeliveryScheduleScreen()),
    ('безопасность', const SecuritySettingsScreen()),
    ('приватность', const PrivacySettingsScreen()),
    ('виджеты', const WidgetsSettingsScreen()),
    ('спец. возможности', const AccessibilityScreen()),
    ('данные', const DataSettingsScreen()),
    ('копия', const BackupScreen()),
    ('дополнительно', const AdvancedSettingsScreen()),
    ('о приложении', const AboutScreen()),
    ('шторка задачи', _Host((c) => showTaskEditor(c, accountId: 'a1'))),
    ('шторка «Позже»', _Host((c) => showLaterSheet(c))),
  ]) {
    for (final (size, scale) in const [(_size, 2.0), (Size(412, 860), 1.0)]) {
    testWidgets('${(scale * 100).round()} % — $name', (t) async {
      final handle = t.ensureSemantics();
      final small = <String>{};
      final db = (await t.runAsync(_data))!;
      final bad = await _overflows(() async {
        await _pump(t, screen, db, scale: scale, size: size);
        if (screen is _Host) {
          await t.tap(find.text('open'));
          await settle(t, 6);
        }
        await _scrollThrough(t, () => small.addAll(smallTapTargets(t, min: 44)));
        handle.dispose();
        await t.pumpWidget(const SizedBox());
        WorkScheduler.instance.releaseHold();
        await t.pump(const Duration(minutes: 2));
      });
      await t.runAsync(db.close);
      expect(bad, isEmpty);
      expect(small.where((x) => !_mayBeSmall(x)), isEmpty, reason: 'кнопки меньше 44 точек');
    });
    }
  }

  testWidgets('200 % — лента, боковое меню, карточка письма', (t) async {
    final db = (await t.runAsync(_data))!;
    final prefs = await prefsOf();
    final bad = await _overflows(() async {
      await pumpShell(t, db: db, prefs: prefs, size: _size, textScale: 2);
      await _scrollThrough(t);
      await openMenu(t);
      expect(find.byType(MailDrawer), findsOneWidget);
      await _scrollThrough(t);
      await done(t, db);
    });
    expect(bad, isEmpty);
  });

  test('200 % в системе — почти 200 % на экране', () {
    for (final s in const [Size(360, 780), Size(393, 852), Size(412, 915)]) {
      final z = UiZoom.auto(s, 2);
      expect(2 * z, greaterThan(1.7), reason: '$s');
    }
    expect(UiZoom.auto(const Size(393, 852), 2), 0.95);
    // Не скачет на границе 130 %.
    expect(UiZoom.auto(const Size(412, 915), 1.3), closeTo(UiZoom.auto(const Size(412, 915), 1.31), 0.011));
  });
}

// Поручения доходят целиком (замечание владельца 06.12.2026: «Не всегда
// срабатывает изменение статусов и не передаётся чек-лист из задачи»):
// - очистка HTML у ящиков EWS вырезала скрытые отметки поручений — при
//   отправке и при записи письма в базу;
// - письмо беседы поручения без текста (IMAP и EWS: сначала заголовки)
//   привязывалось к поручению пустым и больше не разбиралось;
// - без скрытой отметки чек-лист берётся из текста письма.

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:html/parser.dart' as html_parser;
import 'package:ogneliss/core/security/html_sanitizer.dart';
import 'package:ogneliss/core/security/security_utils.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/folder_model.dart';
import 'package:ogneliss/services/assignments/assignment_codec.dart';
import 'package:ogneliss/services/assignments/assignment_service.dart';
import 'package:ogneliss/services/assignments/assignment_store.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  const id = 'ABCDEFGHJKMN';
  const boss = 'boss@corp.ru';
  const vera = 'vera@corp.ru';
  const checklist = ['Собрать заявки', 'Свести в таблицу; отправить'];

  String taskBody({bool withMarker = true}) {
    final html = AssignmentCodec.body(
      id: id,
      greeting: 'Вера, добрый день!',
      whatLabel: 'Поручение:',
      what: 'Отчёт по заявкам',
      description: 'Только за ноябрь',
      dueLabel: 'Срок:',
      dueLine: '12 декабря',
      footer: 'Поручение из Ogneliss Mail',
      extraHtml: '<p><b>Чек-лист:</b></p><ul>${checklist.map((c) => '<li>${assignmentEsc(c)}</li>').join()}</ul>',
      marker: AssignmentCodec.taskMarker(
          id: id,
          due: DateTime(2026, 12, 12),
          to: vera,
          title: 'Отчёт по заявкам',
          ev: 'created:$id',
          desc: 'Только за ноябрь',
          checklist: checklist),
    );
    return withMarker ? html : html.replaceAll(RegExp(r'<span data-ogneliss-task[^>]*></span>'), '');
  }

  group('очистка HTML и скрытые отметки', () {
    test('EWS: отметка поручения переживает отправку и запись в базу', () {
      final body = taskBody();
      for (final clean in [SecurityUtils.sanitizeHtmlKeepingMarkers(body), HtmlSanitizer.sanitizeForStore(body)]) {
        final t = AssignmentCodec.parseTask(clean)!;
        expect(t.id, id);
        expect(t.checklist, checklist);
        expect(t.desc, 'Только за ноябрь');
        expect(t.due, DateTime(2026, 12, 12));
        expect(t.to, vera);
        expect(t.title, 'Отчёт по заявкам');
      }
      final note = assignmentNoteHtml(
          'Готово',
          AssignmentCodec.statusMarker(id, AssignmentStatus.review,
              ev: 'ev:1', items: [(text: 'Собрать заявки', done: true), (text: 'Пункт & «кавычки»', done: false)]),
          id,
          act: AssignmentAct.review);
      final st = AssignmentCodec.parseStatus(HtmlSanitizer.sanitizeForStore(note))!;
      expect(st.status, AssignmentStatus.review);
      expect(st.ev, 'ev:1');
      expect(st.items!.map((i) => i.text), ['Собрать заявки', 'Пункт & «кавычки»']);
      final pm = AssignmentCodec.parsePeople(SecurityUtils.sanitizeHtmlKeepingMarkers(
          AssignmentCodec.peopleMarker(id, 'dmitry@corp.ru', 3, name: 'Дмитрий', ev: 'ev:2')))!;
      expect(pm.email, 'dmitry@corp.ru');
      expect(pm.name, 'Дмитрий');
    });

    test('окно письма и цитата в ответе — без отметок, как раньше', () {
      final body = taskBody();
      expect(AssignmentCodec.parseTask(HtmlSanitizer.sanitize(body)), isNull);
      expect(AssignmentCodec.parseTask(HtmlSanitizer.sanitizeKeepingStyles(body)), isNull,
          reason: 'цитата в ответе: старая отметка не должна уйти дальше');
      expect(AssignmentCodec.parseTask(SecurityUtils.sanitizeHtml(body)), isNull);
    });

    test('остаются только атрибуты отметок и только у span', () {
      final out = HtmlSanitizer.sanitizeKeepingMarkers(
          '<span data-ogneliss-task="v=1;id=$id" data-x="1" onclick="alert(1)" style="display:none"></span>'
          '<a href="javascript:alert(1)" data-ogneliss-status="v=1;id=$id;s=R">ссылка</a>'
          '<script>alert(1)</script>');
      expect(out, contains('data-ogneliss-task="v=1;id=$id"'));
      expect(out, isNot(contains('data-x')));
      expect(out, isNot(contains('onclick')));
      expect(out, isNot(contains('javascript')));
      expect(out, isNot(contains('data-ogneliss-status')));
      expect(out, isNot(contains('<script')));
    });
  });

  group('видимый чек-лист', () {
    List<String> ck(String html) => visibleChecklist(html_parser.parse(html).body!);

    test('список под заголовком жирным; в цитате и без заголовка — нет', () {
      expect(ck(taskBody(withMarker: false)), checklist);
      expect(ck('<p><strong>Checklist:</strong></p><ol><li>One</li><li> </li><li>Two</li></ol>'), ['One', 'Two']);
      expect(ck('<blockquote><p><b>Чек-лист:</b></p><ul><li>Старое</li></ul></blockquote>'), isEmpty);
      expect(ck('<p>Купить:</p><ul><li>Хлеб</li></ul>'), isEmpty);
      expect(ck('<p><b>Важно</b> — прочитать до конца:</p><ul><li>Пункт</li></ul>'), isEmpty);
      expect(ck('<ul><li>Пункт</li></ul>'), isEmpty);
    });
  });

  group('разбор писем', () {
    late AppDatabase db;
    final t0 = DateTime.now().subtract(const Duration(days: 1));

    setUp(() async {
      db = AppDatabase.forTesting(NativeDatabase.memory());
      for (final (acc, email) in [('a1', boss), ('a2', vera)]) {
        await db.into(db.accounts).insert(AccountsCompanion.insert(
            id: acc, type: 7, email: email, displayName: email, username: email, createdAt: DateTime(2026)));
        await db.into(db.folders).insert(FoldersCompanion.insert(
            id: 'in$acc', accountId: acc, displayName: 'Входящие', type: Value(FolderType.inbox.index)));
      }
    });
    tearDown(() => db.close());

    var n = 0;
    Future<String> mail(String account, String from, String subject, String? html, DateTime at,
        {String to = '[]', String? messageId, String? references}) async {
      final mid = 'm${n++}';
      await db.into(db.emails).insert(EmailsCompanion.insert(
            id: mid,
            accountId: account,
            folderId: 'in$account',
            fromEmail: from,
            toRecipients: to,
            subject: subject,
            bodyHtml: Value(html),
            receivedAt: at,
            internetMessageId: Value(messageId),
            referencesStr: Value(references),
          ));
      return mid;
    }

    Future<void> setBody(String mailId, String html) =>
        (db.update(db.emails)..where((e) => e.id.equals(mailId))).write(EmailsCompanion(bodyHtml: Value(html)));

    Future<void> outgoing() async {
      await AssignmentStore.insert(db,
          id: id, accountId: 'a1', title: 'Отчёт по заявкам', ownerEmail: boss, assigneeEmail: vera,
          at: t0, outgoing: true, eventId: 'created:$id');
      await mail('a1', boss, 'Поручение: Отчёт по заявкам', taskBody(), t0.add(const Duration(minutes: 1)),
          messageId: '<orig@corp.ru>');
    }

    String done() => assignmentNoteHtml(
        'Готово', AssignmentCodec.statusMarker(id, AssignmentStatus.review, ev: 'ev:done'), id,
        act: AssignmentAct.review);

    test('ответ без текста не привязывается пустым: статус — когда текст пришёл', () async {
      final mine = {'a1': {boss}};
      await outgoing();
      expect(await AssignmentStore.scan(db, mine, since: t0.subtract(const Duration(days: 1))), 0);

      // Синхронизация IMAP/EWS принесла только заголовки ответа.
      final reply = await mail('a1', vera, 'RE: Поручение: Отчёт по заявкам', null, t0.add(const Duration(hours: 1)),
          references: '<orig@corp.ru>');
      final wait = <Email>[];
      expect(await AssignmentStore.scan(db, mine, since: t0.subtract(const Duration(days: 1)), needBody: wait), 0);
      expect(wait.map((e) => e.id), [reply]);
      expect(await AssignmentStore.events(db, id), hasLength(1), reason: 'в истории — только создание');

      // Текст пришёл — статус применяется.
      await setBody(reply, done());
      expect(await AssignmentStore.scan(db, mine, since: t0.subtract(const Duration(days: 1))), 1);
      expect((await AssignmentStore.byId(db, id))!.status, AssignmentStatus.review);
    });

    test('статус по коду у номера, если отметку всё же вырезали', () async {
      final mine = {'a1': {boss}};
      await outgoing();
      await mail('a1', vera, 'RE: Поручение: Отчёт по заявкам',
          done().replaceAll(RegExp(r'<span data-ogneliss-status[^>]*></span>'), ''), t0.add(const Duration(hours: 1)),
          references: '<orig@corp.ru>');
      await AssignmentStore.scan(db, mine, since: t0.subtract(const Duration(days: 1)));
      expect((await AssignmentStore.byId(db, id))!.status, AssignmentStatus.review);
    });

    test('у исполнителя: чек-лист — из отметки, а без неё — из текста письма', () async {
      final mineVera = {'a2': {vera}};
      await mail('a2', boss, 'Поручение: Отчёт по заявкам', taskBody(withMarker: false), t0,
          to: '[{"email":"$vera","displayName":"Вера"}]');
      expect(await AssignmentStore.scan(db, mineVera, since: t0.subtract(const Duration(days: 1))), 1);
      final v = (await AssignmentStore.all(db, mineVera)).single;
      expect(v.id, id);
      expect(v.outgoing, isFalse);
      expect(v.checklist.map((c) => c.text), checklist);

      // С отметкой (через EWS теперь доходит) — и пояснение, и срок.
      await AssignmentStore.delete(db, id);
      await db.delete(db.assignmentEvents).go();
      await mail('a2', boss, 'Поручение: Отчёт по заявкам', HtmlSanitizer.sanitizeForStore(taskBody()), t0,
          to: '[{"email":"$vera","displayName":"Вера"}]');
      expect(await AssignmentStore.scan(db, mineVera, since: t0.subtract(const Duration(days: 1))), 1);
      final w = (await AssignmentStore.all(db, mineVera)).single;
      expect(w.checklist.map((c) => c.text), checklist);
      expect(w.row.description, 'Только за ноябрь');
      expect(w.due, DateTime(2026, 12, 12));
    });

    test('scanAfterSync: текст письма беседы докачивается и разбирается сразу', () async {
      await outgoing();
      // Своё письмо поручения уже привязано (пришло в «Отправленные» раньше).
      await AssignmentStore.scan(db, {'a1': {boss}}, since: t0.subtract(const Duration(days: 1)));
      final reply = await mail('a1', vera, 'RE: Поручение: Отчёт по заявкам', null, t0.add(const Duration(hours: 1)),
          references: '<orig@corp.ru>');
      final asked = <String>[];
      final changes = await AssignmentService.scanAfterSync(
        db,
        [AccountModel(id: 'a1', type: AccountType.imap, email: boss, displayName: 'Шеф', username: boss, createdAt: DateTime(2026))],
        fetchBodies: (rows) async {
          for (final r in rows) {
            asked.add(r.id);
            await setBody(r.id, done());
          }
          return rows.length;
        },
      );
      expect(asked, [reply]);
      expect(changes, 1);
      expect((await AssignmentStore.byId(db, id))!.status, AssignmentStatus.review);
    });
  });
}

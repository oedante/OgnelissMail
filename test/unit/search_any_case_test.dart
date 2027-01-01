// Поиск без учёта регистра: lower() и LIKE базы знают только латиницу, поэтому
// «Отчёт» по слову «отчёт» не находился (02.01.2027).
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/database/app_database.dart';

void main() {
  test('встречи находятся в любом регистре, по словам, с «ё» и без', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    for (final id in ['a1', 'a2']) {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          id: id, type: 0, email: '$id@my.example', displayName: id, username: id, createdAt: DateTime(2027)));
    }
    Future<void> add(String id, String title, {String? place, String? people, String account = 'a1'}) =>
        db.into(db.calendarEvents).insert(CalendarEventsCompanion.insert(
            id: id,
            accountId: account,
            title: title,
            location: Value(place),
            attendeesJson: Value(people),
            startTime: DateTime(2027, 1, int.parse(id)),
            endTime: DateTime(2027, 1, int.parse(id), 1),
            createdAt: DateTime(2027)));
    await add('1', 'Отчёт за квартал', place: 'Переговорная «Байкал»');
    await add('2', 'ПЛАНЁРКА', people: '[{"name":"Иванов Пётр","email":"ivanov@my.example"}]');
    await add('3', 'Budget Review 50%');
    await add('4', 'Отчёт чужого ящика', account: 'a2');
    Future<List<String>> find(String q) async => [for (final e in await db.searchEvents(q, ['a1'])) e.id];

    expect(await find('отчёт'), ['1']);
    expect(await find('ОТЧЕТ'), ['1']);
    expect(await find('квартал отчёт'), ['1']);
    expect(await find('байкал'), ['1']);
    expect(await find('отчёт байкал'), ['1']);
    expect(await find('планерка'), ['2']);
    expect(await find('иванов'), ['2']);
    expect(await find('budget'), ['3']);
    expect(await find('50%'), ['3']);
    expect(await find('отчёт планерка'), isEmpty);
    expect(await db.searchEvents('отчёт', ['a1', 'a2'], limit: 1), hasLength(1));
  });

  test('текст не ищется через lower() базы', () {
    // Адреса — латиница, остальное — AppDatabase.containsFold.
    final bad = <String>[];
    final text = RegExp(r'\b(subject|title|displayName|fromName|lastName|firstName|location|description|bodyPreview|bodyPlain|company)\.lower\(\)');
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart') || f.path.endsWith('.g.dart')) continue;
      for (final (i, l) in f.readAsLinesSync().indexed) {
        if (text.hasMatch(l)) bad.add('${f.path}:${i + 1}');
      }
    }
    expect(bad, isEmpty);
  });
}

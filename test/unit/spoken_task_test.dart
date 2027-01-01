// Продиктованная задача (01.01.2027): сказанное → строка → срок и название.

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/task_model.dart';
import 'package:ogneliss/features/tasks/task_quick_parser.dart';
import 'package:ogneliss/services/speech/dictation_doc.dart';
import 'package:ogneliss/services/speech/spoken_task.dart';

// Пятница, полдень.
final _now = DateTime(2027, 1, 1, 12);

String _ru(String s) => SpokenTask.line(s, lang: 'ru');
ParsedTask _task(String s, {String lang = 'ru'}) =>
    TaskQuickParser.parse(SpokenTask.line(s, lang: lang), now: _now);

void main() {
  group('Время и дата словами', () {
    for (final (said, line) in [
      ('отчёт завтра в пятнадцать тридцать', 'Отчёт завтра в 15:30'),
      ('отчёт завтра в 15 30', 'Отчёт завтра в 15:30'),
      ('отчёт в 9 часов 30 минут', 'Отчёт в 9:30'),
      ('отчёт в девять ноль ноль', 'Отчёт в 9:00'),
      ('отчёт в девять ноль пять', 'Отчёт в 9:05'),
      ('отчёт в 3 часа 15 минут дня', 'Отчёт в 15:15'),
      ('созвон в двадцать один сорок пять', 'Созвон в 21:45'),
      ('созвон в девятнадцать часов', 'Созвон в 19:00'),
      ('обед в час дня', 'Обед в 13:00'),
      ('оплатить счёт пятнадцатого января', 'Оплатить счёт 15 января'),
      ('оплатить счёт двадцать первого марта', 'Оплатить счёт 21 марта'),
      ('проверить договор через две недели', 'Проверить договор через 2 недели'),
      ('позвонить через двадцать пять минут', 'Позвонить через 25 минут'),
      ('позвонить через полтора часа', 'Позвонить через 90 минут'),
      ('Позвонить Анне. Завтра в 15:00.', 'Позвонить Анне завтра в 15:00'),
    ]) {
      test(said, () => expect(_ru(said), line));
    }
  });

  group('Числа о другом остаются', () {
    for (final said in [
      'Купить двадцать пять тетрадей',
      'Проверить пятнадцать договоров',
      'Отправить письмо в пять адресов',
      'Заказать пропуск на 12 человек',
      'Собрать людей на 10 20 человек',
    ]) {
      test(said, () => expect(_ru(said), said));
    }
  });

  group('Важная', () {
    for (final (said, line) in [
      ('важная задача сдать отчёт', 'Сдать отчёт !'),
      ('сдать отчёт завтра это важно', 'Сдать отчёт завтра !'),
      ('важно: сдать отчёт', 'Сдать отчёт !'),
      // Слова о деле, а не отметка.
      ('важно понять причину', 'Важно понять причину'),
      ('подготовить важные документы', 'Подготовить важные документы'),
    ]) {
      test(said, () => expect(_ru(said), line));
    }
  });

  test('Сказано — и готовая задача', () {
    final a = _task('напомни мне завтра в десять утра позвонить Анне');
    expect((a.title, a.due, a.reminder), ('Позвонить Анне', DateTime(2027, 1, 2, 10), DateTime(2027, 1, 2, 10)));
    final b = _task('каждый понедельник планёрка в 10');
    expect((b.title, b.due, b.repeat), ('Планёрка', DateTime(2027, 1, 4, 10), TaskRepeat.weekly));
    final c = _task('по пятницам отправлять сводку');
    expect((c.title, c.repeat), ('Отправлять сводку', TaskRepeat.weekly));
    expect(c.due!.weekday, DateTime.friday);
    final d = _task('сдать отчёт до среды');
    expect((d.title, d.due), ('Сдать отчёт', DateTime(2027, 1, 6)));
    final e = _task('подготовить смету к пятнадцатому'); // без месяца — не дата
    expect(e.title, 'Подготовить смету к пятнадцатому');
    final f = _task('Позвонить Анне, завтра, в 15:00.');
    expect((f.title, f.due), ('Позвонить Анне', DateTime(2027, 1, 2, 15)));
    final g = _task('важная задача до завтра сдать отчёт');
    expect((g.title, g.important, g.due), ('Сдать отчёт', true, DateTime(2027, 1, 2)));
    final h = _task('Call Anna tomorrow at 3:30 p.m.', lang: 'en');
    expect((h.title, h.due), ('Call Anna', DateTime(2027, 1, 2, 15, 30)));
    final i = _task('every Monday team meeting at 10 am', lang: 'en');
    expect((i.title, i.repeat), ('Team meeting', TaskRepeat.weekly));
  });

  test('«В три» — днём, как в календаре; «в 3 утра» — утром', () {
    expect(_task('встреча завтра в три').due, DateTime(2027, 1, 2, 15));
    expect(_task('выезд завтра в 3 утра').due, DateTime(2027, 1, 2, 3));
    expect(_task('выезд завтра утром в 6').due, DateTime(2027, 1, 2, 6));
  });

  test('Фразы — одной строкой; правки голосом работают', () {
    final d = DictationDoc(lang: 'ru', task: true)
      ..add('Позвонить Анне')
      ..add('Завтра в пятнадцать ноль ноль');
    expect(d.text, 'Позвонить Анне завтра в 15:00');
    expect(d.finished, d.text, reason: 'точки в конце нет');
    d.add('замени Анне на Ольге');
    expect(d.text, 'Позвонить Ольге завтра в 15:00');
    d.add('удали последнюю фразу');
    expect(d.text, 'Позвонить Ольге');
    d.add('удали всё');
    expect(d.text, '');
  });

  test('Дописывают к набранному — со строчной и через пробел', () {
    final d = DictationDoc(lang: 'ru', task: true, before: 'Отчёт')..add('завтра в 10');
    expect(d.text, ' завтра в 10');
  });
}

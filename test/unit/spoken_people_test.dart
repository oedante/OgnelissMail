// Получатели голосом (28.12.2026): имена в любом падеже и порядке.
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/speech/spoken_people.dart';

void main() {
  bool fits(String name, String spoken) => SpokenPeople.fits(name, spoken.split(' '));

  test('имя подходит в любом падеже и порядке', () {
    expect(fits('Ветров Антон Павлович', 'Ветрову Антону'), isTrue);
    expect(fits('Антон Ветров', 'Ветрову'), isTrue);
    expect(fits('Петрова Анна', 'Анне Петровой'), isTrue);
    expect(fits('Королёв Пётр', 'Королеву Петру'), isTrue);
    expect(fits('Павел Лесков', 'Павлу'), isTrue);
    expect(fits('Мария Орлова', 'Марии'), isTrue);
    expect(fits('Белинский Олег', 'Белинскому'), isTrue);
  });

  test('краткое имя — и полное', () {
    expect(fits('Александр Орлов', 'Саше'), isTrue);
    expect(fits('Екатерина Орлова', 'Кате'), isTrue);
    expect(fits('Саша', 'Саше'), isTrue);
    expect(SpokenPeople.queries(['Саше']), containsAll(['саш', 'александр']));
  });

  test('чужие не подходят', () {
    expect(fits('Ветрова Мария', 'Ветрову Антону'), isFalse);
    expect(fits('Петренко Анна', 'Петровой Анне'), isFalse);
    expect(fits('', 'Анне'), isFalse);
  });

  test('ищем по фамилии, без неё — по имени', () {
    expect(SpokenPeople.queries(['Антону', 'Ветрову']), ['ветров']);
    expect(SpokenPeople.queries(['Анне', 'Сергеевне']), ['анн']);
    expect(SpokenPeople.queries(['Павлу']), ['пав']);
  });

  test('несколько человек', () {
    expect(SpokenPeople.split('Иванову Петру и Сидоровой Анне, Орлову'), [
      ['Иванову', 'Петру'],
      ['Сидоровой', 'Анне'],
      ['Орлову'],
    ]);
  });

  test('похоже на людей или нет', () {
    expect(SpokenPeople.looksLike('Петровой Анне'), isTrue);
    expect(SpokenPeople.looksLike('нужны документы'), isFalse);
    expect(SpokenPeople.looksLike('договора у меня'), isFalse);
  });

  test('адрес словами', () {
    expect(SpokenPeople.address('ivan точка petrov собака corp точка example'), 'ivan.petrov@corp.example');
    expect(SpokenPeople.address('sales-team@corp.example'), 'sales-team@corp.example');
    expect(SpokenPeople.address('Анне Петровой'), isNull);
  });
}

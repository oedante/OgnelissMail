// Диктовка (27.12.2026): фраза распознавателя → текст письма.
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/speech/dictation_text.dart';

String ru(String s, {String before = ''}) => DictationText.format(s, lang: 'ru', before: before);
String en(String s, {String before = ''}) => DictationText.format(s, lang: 'en', before: before);

void main() {
  test('пример из обещания владельцу', () {
    expect(ru('ну короче смету посмотрел точка э-э замечаний нет запятая можно отправлять точка'),
        'Смету посмотрел. Замечаний нет, можно отправлять.');
  });

  test('абзацы и новые строки', () {
    expect(ru('первое точка новый абзац второе точка с новой строки третье'), 'Первое.\n\nВторое.\nТретье');
    // Абзац посреди диктовки: дальше — с заглавной.
    expect(ru('новый абзац спасибо', before: 'Готово.'), '\n\nСпасибо');
    expect(ru('новый абзац', before: 'Готово.'), '\n\n');
    // В пустом письме отступать не от чего… но строка остаётся строкой.
    expect(ru('точка привет'), 'Привет');
  });

  test('слова, которые знаками не были', () {
    expect(ru('моя точка зрения другая'), 'Моя точка зрения другая');
    expect(ru('это торговая точка на Лесной'), 'Это торговая точка на Лесной');
    expect(ru('сделайте отчёт короче'), 'Сделайте отчёт короче');
    expect(ru('это значит, что срок прошёл'), 'Это значит, что срок прошёл');
    expect(ru('в общем зале тихо'), 'В общем зале тихо');
    expect(ru('это самое важное'), 'Это самое важное');
    expect(ru('труба 20 мм'), 'Труба 20 мм');
    expect(ru('нужно двоеточие'), 'Нужно:');
    expect(ru('в пунктах 2 и 3'), 'В пунктах 2 и 3');
  });

  test('вводные слова — только в начале предложения', () {
    expect(ru('короче, договор готов'), 'Договор готов');
    expect(ru('договор готов точка значит можно подписывать'), 'Договор готов. Можно подписывать');
    expect(ru('ну хорошо'), 'Хорошо');
    // Одно слово — ответ, а не паразит.
    expect(ru('короче'), 'Короче');
  });

  test('повторы и междометия', () {
    expect(ru('я я посмотрел смету'), 'Я посмотрел смету');
    expect(ru('это очень очень важно'), 'Это очень очень важно');
    expect(ru('эм договор э-э-э готов ммм завтра'), 'Договор готов завтра');
    expect(ru('100 100 рублей'), '100 100 рублей');
    expect(ru('код два два семь'), 'Код два два семь');
  });

  test('знаки распознавателя и слова вместе не двоятся', () {
    expect(ru('Готово. точка'), 'Готово.');
    expect(ru('Привет, запятая Анна'), 'Привет, Анна');
    expect(ru('точка', before: 'Готово'), '.');
    expect(ru('точка', before: 'Готово.'), '');
    expect(ru('запятая но позже', before: 'Готово'), ', но позже');
    expect(ru('подождите многоточие'), 'Подождите…');
    expect(ru('в 10.30 на mail.ru вопросительный знак'), 'В 10.30 на mail.ru?');
  });

  test('скобки и кавычки', () {
    expect(ru('договор открыть кавычки Ромашка закрыть кавычки подписан'), 'Договор «Ромашка» подписан');
    expect(ru('смета открыть скобку новая закрыть скобку готова'), 'Смета (новая) готова');
  });

  test('продолжение фразы после паузы', () {
    expect(ru('И отправил клиенту', before: 'Я посмотрел смету'), ' и отправил клиенту');
    // Имя со строчной не пишем.
    expect(ru('Анна согласна', before: 'Думаю,'), ' Анна согласна');
    expect(ru('замечаний нет', before: 'Посмотрел.'), ' Замечаний нет');
    expect(ru('замечаний нет', before: 'Посмотрел. '), 'Замечаний нет');
  });

  test('английский', () {
    expect(en('um the report is ready full stop new paragraph thank you'), 'The report is ready.\n\nThank you');
    expect(en('the trial period ends tomorrow period'), 'The trial period ends tomorrow.');
    expect(en('hello comma Anna'), 'Hello, Anna');
  });

  test('язык без правил: знаки распознавателя, заглавная, повторы', () {
    expect(DictationText.format('el informe está listo. gracias', lang: 'es'), 'El informe está listo. Gracias');
    expect(DictationText.format('  ', lang: 'es'), '');
    expect(DictationText.format('資料を確認しました。', lang: 'ja'), '資料を確認しました。');
  });

  test('«ä», «ß» и немецкие команды', () {
    expect(DictationText.format('der Bericht ist fertig Punkt', lang: 'de'), 'Der Bericht ist fertig.');
    expect(DictationText.format('wir treffen uns um 10 Uhr', lang: 'de'), 'Wir treffen uns um 10 Uhr');
    expect(DictationText.format('nous nous voyons demain', lang: 'fr'), 'Nous nous voyons demain');
    expect(DictationText.format('preciso de um relatório', lang: 'pt'), 'Preciso de um relatório');
  });
}

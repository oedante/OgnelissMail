import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/mail/one_time_code.dart';

void main() {
  group('OneTimeCode.find — код находится', () {
    final cases = <(String, String?, String)>[
      ('Код подтверждения', 'Ваш код: 482913. Никому не сообщайте его.', '482913'),
      ('482913 — ваш код для входа', null, '482913'),
      ('G-123456 is your Google verification code', null, '123456'),
      ('Your verification code', 'Use this code to sign in:\n\n739201\n\nThe code expires in 10 minutes.', '739201'),
      ('Вход в личный кабинет', 'Для входа введите одноразовый пароль 5521. Он действует 5 минут.', '5521'),
      ('Security code', 'Your security code is 123 456', '123456'),
      ('Код', 'Код: 2026', '2026'),
      ('Ihr Bestätigungscode', 'Ihr Bestätigungscode lautet 834201.', '834201'),
      ('Tu código', 'Tu código de verificación es 662190', '662190'),
      ('验证码', '您的验证码是 402913，5分钟内有效。', '402913'),
      ('Код пользователя', 'Код для пользователя: 771204', '771204'),
      // В теме «код», в тексте одно число без слова «код».
      ('Код подтверждения', 'Введите его на сайте:\n\n660231\n\nС уважением, служба поддержки', '660231'),
    ];
    for (final (subject, text, code) in cases) {
      test('$subject → $code', () => expect(OneTimeCode.find(subject, text), code));
    }
  });

  group('OneTimeCode.find — кода нет', () {
    final cases = <(String, String?)>[
      ('Заказ 12345678 оформлен', 'Код получения придёт позже. Сумма 4500 ₽.'),
      ('Ваш промокод', 'Промокод 2026SALE и скидка 15000 руб.'),
      ('Счёт', 'Код ошибки 5003, номер счёта 40817810'),
      ('Встреча', 'Созвонимся 19.12.2026 в 12:30, код города 495, телефон 8 800 555 35 35'),
      ('Новости', '© 2026 Компания. Код региона 89.'),
      ('Привет', 'Как дела? Увидимся в 2027 году.'),
      ('Ссылка', 'Подтвердите адрес: https://example.com/verify?code=123456'),
      ('Zip code', 'Our zip code is 10001'),
      ('Подтверждение заказа', 'Заказ №482913 подтверждён, трек 12345678, итог 2 500 ₽'),
      ('Код подтверждения', 'Пришлём его позже. Билет 123456 и рейс 7788.'),
    ];
    for (final (subject, text) in cases) {
      test(subject, () => expect(OneTimeCode.find(subject, text), isNull));
    }
  });

  test('текст длиннее предела не мешает и не ищется дальше начала', () {
    final text = '${'Новости компании. ' * 200}Ваш код: 123456';
    expect(OneTimeCode.find('Рассылка', text), isNull);
    expect(OneTimeCode.find(null, 'Ваш код: 123456${' и ещё' * 500}'), '123456');
  });
}

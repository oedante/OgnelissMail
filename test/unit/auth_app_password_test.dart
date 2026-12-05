// Диагностика 03.12.2026: вход в Gmail обычным паролем — сервер ответил
// «[ALERT] Application-specific password required: https://support.google.com/…»,
// а пользователь видел этот английский текст. Теперь — понятный текст и
// кнопка «Создать пароль приложения», даже если служба заранее не известна.
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/auth/providers/auth_provider.dart';

void main() {
  const gmail = '[ALERT] Application-specific password required: '
      'https://support.google.com/accounts/answer/185833 (Failure)';

  test('Ответ «нужен пароль приложения» — вид ошибки appPassword', () {
    expect(serverWantsAppPassword(gmail), isTrue);
    expect(authErrorKindOf(gmail), AuthErrorKind.appPassword);
    expect(authErrorKindOf(gmail, appPassword: true), AuthErrorKind.appPassword);
  });

  test('Обычный отказ во входе — как раньше', () {
    expect(serverWantsAppPassword('AUTHENTICATIONFAILED Invalid credentials'), isFalse);
    expect(authErrorKindOf('AUTHENTICATIONFAILED Invalid credentials'), AuthErrorKind.password);
    expect(authErrorKindOf('SocketException: Failed host lookup'), AuthErrorKind.network);
  });
}

// Категории при написании письма (29.11.2026): копия в «Отправленных»
// узнаётся по теме, первому адресату и времени — и получает категории.
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/services/mail/sent_categories.dart';
import 'package:shared_preferences/shared_preferences.dart';

EmailModel _sent(String id, String subject, String to, DateTime at) => EmailModel(
      id: id,
      accountId: 'a1',
      folderId: 'sent',
      from: const EmailAddress(email: 'me@corp.example'),
      to: [EmailAddress(email: to)],
      subject: subject,
      receivedAt: at,
    );

void main() {
  test('копия в «Отправленных» получает категории один раз; чужое письмо — нет', () async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    await SentCategories.addPending(
        accountId: 'a1', subject: 'Статусы  договоров', firstTo: 'Ganiev@corp.example', categories: ['Работа', ' ']);
    final found = await SentCategories.matchSent('a1', [
      _sent('s0', 'Другое письмо', 'ganiev@corp.example', now),
      _sent('s1', 'статусы договоров', 'ganiev@corp.example', now),
    ]);
    expect(found.map((f) => f.email.id), ['s1']);
    expect(found.single.categories, ['Работа']);
    expect(await SentCategories.matchSent('a1', [_sent('s2', 'Статусы договоров', 'ganiev@corp.example', now)]),
        isEmpty, reason: 'уже применено');
  });

  test('отправка по расписанию: копия раньше срока — не она', () async {
    SharedPreferences.setMockInitialValues({});
    final at = DateTime.now().add(const Duration(hours: 2));
    await SentCategories.addPending(
        accountId: 'a1', subject: 'Отчёт', firstTo: 'boss@corp.example', categories: ['Важное'], notBefore: at);
    expect(await SentCategories.matchSent('a1', [_sent('s1', 'Отчёт', 'boss@corp.example', DateTime.now())]), isEmpty);
    expect(await SentCategories.matchSent('a1', [_sent('s2', 'Отчёт', 'boss@corp.example', at)]), hasLength(1));
  });
}

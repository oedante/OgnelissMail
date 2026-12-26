// Обзор интерфейса 26.12.2026: срок задачи, отсчёт отправки, порядок чипов
// над письмом, короткий текст ошибки.

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/errors/error_text.dart';
import 'package:ogneliss/data/models/task_model.dart';
import 'package:ogneliss/features/mail/widgets/mail_notice_bar.dart';
import 'package:ogneliss/features/mail/widgets/pending_send_strip.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final ru = AppLocalizations(const Locale('ru'));

  test('Задача на сегодня без времени не просрочена до полуночи', () {
    final now = DateTime(2026, 12, 26, 15, 30);
    expect(TaskModel.dueOverdue(DateTime(2026, 12, 26), now), isFalse);
    expect(TaskModel.dueOverdue(DateTime(2026, 12, 25), now), isTrue);
    expect(TaskModel.dueOverdue(DateTime(2026, 12, 26, 15), now), isTrue);
    expect(TaskModel.dueOverdue(DateTime(2026, 12, 26, 16), now), isFalse);
    expect(TaskModel.dueOverdue(null, now), isFalse);
  });

  test('Отсчёт отправки: дольше полутора минут — минутами', () {
    expect(sendingInText(ru, 12), 'Отправка через 12 с');
    expect(sendingInText(ru, 90), 'Отправка через 90 с');
    expect(sendingInText(ru, 1740), 'Отправка через 29 мин');
    expect(sendingInText(ru, 1741), 'Отправка через 30 мин');
  });

  test('Чипы над письмом: предупреждения первыми, категории последними и по порядку', () {
    MailNotice n(String id) => MailNotice(id: id, label: id);
    final got = MailNotice.byImportance([
      n('scale'), n('unsubscribe'), n('cat:Б'), n('images'), n('cat:А'), n('delivery'), n('safety'), n('smime'), //
    ]);
    expect(got.map((x) => x.id),
        ['safety', 'smime', 'delivery', 'images', 'unsubscribe', 'scale', 'cat:Б', 'cat:А']);
  });

  test('Ошибка на экране — без имени исключения и служебных слов', () {
    expect(shownErrorText(StateError('папка не найдена'), ru), 'папка не найдена');
    expect(shownErrorText(Exception('TimeoutException after 0:00:30'), ru), ru.tr('syncErrTimeout'));
  });
}

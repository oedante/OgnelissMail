// 1.7.3: кнопки под письмом; с 2.6.9 по умолчанию — стандартно («Ответить»
// слева, решение владельца 22.11.2026), под правую руку — зеркально, свой
// порядок и сохранённый выбор запоминаются; вопрос перед удалением включён.
// 2.7.22 (владелец 16.12.2026): набор кнопок свой — до шести вместе с «Ещё»,
// любое действие из «Ещё» можно поставить на панель, «Ещё» не убрать.
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/drawer_prefs.dart';
import 'package:ogneliss/features/mail/providers/peek_buttons.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<ProviderContainer> make(Map<String, Object> values) async {
    SharedPreferences.setMockInitialValues(values);
    final prefs = await SharedPreferences.getInstance();
    final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
    addTearDown(c.dispose);
    return c;
  }

  test('по умолчанию — стандартно: «Ответить» слева', () async {
    final c = await make({});
    final order = c.read(mailBarOrderProvider);
    expect(order.first, MailMoreAction.reply);
    expect(order.last, MailMoreAction.more);
    expect(MailBarOrderNotifier.same(order, MailBarOrderNotifier.leftHand), isTrue);
    expect(c.read(confirmMailDeleteProvider), isTrue);
  });

  test('сохранённый выбор «под правую руку» остаётся', () async {
    final c = await make({
      'mail_bar_order': [for (final a in MailBarOrderNotifier.rightHand) a.name],
    });
    final order = c.read(mailBarOrderProvider);
    expect(order.last, MailMoreAction.reply);
    expect(MailBarOrderNotifier.same(order, MailBarOrderNotifier.rightHand), isTrue);
  });

  test('под правую руку — зеркально', () {
    expect(MailBarOrderNotifier.leftHand, MailBarOrderNotifier.rightHand.reversed.toList());
  });

  test('свой порядок запоминается; лишние имена пропускаются, «Ещё» — всегда', () async {
    final c = await make({
      'mail_bar_order': ['delete', 'reply', 'bogus'],
    });
    final order = c.read(mailBarOrderProvider);
    expect(order, [MailMoreAction.delete, MailMoreAction.reply, MailMoreAction.more]);
    // Перетаскивание: «Удалить» — после «Ответить».
    await c.read(mailBarOrderProvider.notifier).move(0, 2);
    expect(c.read(mailBarOrderProvider).take(2).toList(), [MailMoreAction.reply, MailMoreAction.delete]);
    expect(c.read(sharedPrefsProvider).getStringList('mail_bar_order')!.first, 'reply');
  });

  test('сохранённый список старых версий (все шесть кнопок) читается как был', () async {
    final c = await make({
      'mail_bar_order': ['forward', 'reply', 'replyAll', 'later', 'delete', 'more'],
    });
    expect(c.read(mailBarOrderProvider), [
      MailMoreAction.forward,
      MailMoreAction.reply,
      MailMoreAction.replyAll,
      MailMoreAction.later,
      MailMoreAction.delete,
      MailMoreAction.more,
    ]);
  });

  test('кнопку можно убрать и поставить другую; «Ещё» не убирается', () async {
    final c = await make({});
    final n = c.read(mailBarOrderProvider.notifier);
    await n.remove(MailMoreAction.forward);
    expect(c.read(mailBarOrderProvider), isNot(contains(MailMoreAction.forward)));
    await n.remove(MailMoreAction.more);
    expect(c.read(mailBarOrderProvider).last, MailMoreAction.more);
    // Новая — перед «Ещё», когда «Ещё» справа.
    await n.add(MailMoreAction.archive);
    expect(c.read(mailBarOrderProvider), [
      MailMoreAction.reply,
      MailMoreAction.replyAll,
      MailMoreAction.later,
      MailMoreAction.delete,
      MailMoreAction.archive,
      MailMoreAction.more,
    ]);
    expect(c.read(sharedPrefsProvider).getStringList('mail_bar_order'),
        ['reply', 'replyAll', 'later', 'delete', 'archive', 'more']);
    // Уже шесть — седьмая не встаёт.
    await n.add(MailMoreAction.flag);
    expect(c.read(mailBarOrderProvider).length, MailBarOrderNotifier.maxBar);
    expect(c.read(mailBarOrderProvider), isNot(contains(MailMoreAction.flag)));
    // Повтор не добавляется.
    await n.remove(MailMoreAction.archive);
    await n.add(MailMoreAction.reply);
    expect(c.read(mailBarOrderProvider).where((a) => a == MailMoreAction.reply).length, 1);
  });

  test('под правую руку новая кнопка встаёт сразу после «Ещё»', () async {
    final c = await make({});
    final n = c.read(mailBarOrderProvider.notifier);
    await n.set(MailBarOrderNotifier.rightHand);
    await n.remove(MailMoreAction.later);
    await n.add(MailMoreAction.move);
    expect(c.read(mailBarOrderProvider).take(2).toList(), [MailMoreAction.more, MailMoreAction.move]);
  });

  test('сохранённое без «Ещё» и больше шести — «Ещё» в конец, лишнее отрезается', () async {
    final c = await make({
      'mail_bar_order': ['reply', 'reply', 'archive', 'move', 'flag', 'read', 'delete', 'forward'],
    });
    final order = c.read(mailBarOrderProvider);
    expect(order.length, MailBarOrderNotifier.maxBar);
    expect(order.last, MailMoreAction.more);
    expect(order.take(5).toList(), [
      MailMoreAction.reply,
      MailMoreAction.archive,
      MailMoreAction.move,
      MailMoreAction.flag,
      MailMoreAction.read,
    ]);
  });

  test('вопрос перед удалением выключается', () async {
    final c = await make({});
    await c.read(confirmMailDeleteProvider.notifier).set(false);
    expect(c.read(confirmMailDeleteProvider), isFalse);
    expect(c.read(sharedPrefsProvider).getBool('mail_confirm_delete'), isFalse);
  });
}

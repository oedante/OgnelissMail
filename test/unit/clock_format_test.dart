// Время в формате телефона — 24 часа или 12 (решение владельца 27.12.2026).
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:ogneliss/core/utils/clock_format.dart';
import 'package:ogneliss/core/utils/quote_people.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/backup/backup_service.dart';
import 'package:ogneliss/services/mail/reply_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _nb = '\u202f'; // узкий неразрывный пробел перед AM / PM

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const channel = MethodChannel('ogneliss/time_zone');
  final at = DateTime(2026, 12, 27, 14, 5);

  setUpAll(() => initializeDateFormatting());
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() {
    ClockFormat.phone = null;
    messenger.setMockMethodCallHandler(channel, null);
  });

  String plain(String s) => s.replaceAll(RegExp('[\u00a0\u202f]'), ' ');
  String t(String locale) => ClockFormat.time(locale).format(at);

  test('телефон не ответил — как принято в языке', () {
    expect(t('ru'), '14:05');
    expect(t('en'), '2:05${_nb}PM');
  });

  test('24 часа в телефоне — и в английском интерфейсе', () {
    ClockFormat.phone = true;
    expect(t('en'), '14:05');
    expect(ClockFormat.at('d MMM', 'en').format(at), '27 Dec, 14:05');
    expect(ClockFormat.at('d MMMM yyyy', 'en', seconds: true).format(at), '27 December 2026, 14:05:00');
    expect(ClockFormat.hour(8, 'en'), '08:00');
    expect(ClockFormat.minutes(24 * 60, 'en'), '24:00');
    expect(ClockFormat.stored('09:30', 'en'), '09:30');
  });

  test('12 часов в телефоне — и в русском интерфейсе', () {
    ClockFormat.phone = false;
    expect(t('ru'), '2:05${_nb}PM');
    expect(ClockFormat.at('d MMMM', 'ru', seconds: true).format(at), '27 декабря, 2:05:00${_nb}PM');
    expect(ClockFormat.hour(0, 'en'), '12${_nb}AM');
    expect(ClockFormat.hour(12, 'en'), '12${_nb}PM');
    expect(ClockFormat.minutes(24 * 60, 'en'), '12:00${_nb}AM');
    expect(ClockFormat.stored('18:00', 'en'), '6:00${_nb}PM');
    expect(ClockFormat.stored('позже', 'en'), 'позже');
  });

  test('шаблоны языков — как в данных intl', () {
    for (final l in AppLocalizations.supportedCodes) {
      final hm = DateFormat.Hm(l).pattern!.replaceAll(' น.', '');
      expect(ClockFormat.pattern(l, clock24: true), hm, reason: l);
      // Пробел перед AM / PM у нас всегда неразрывный.
      final jm = DateFormat.jm(l).pattern!.replaceAll(' น.', '').replaceAll('mm a', 'mm${_nb}a');
      final own = jm.contains('a');
      expect(ClockFormat.use24(l), !own, reason: '$l: формат, принятый в языке');
      if (own) expect(ClockFormat.pattern(l, clock24: false), jm, reason: l);
      // Время с буквами — на каждом языке, без ошибок.
      ClockFormat.phone = false;
      expect(ClockFormat.hour(15, l), isNotEmpty);
      expect(t(l), contains('05'), reason: l);
      ClockFormat.phone = null;
    }
  });

  test('язык без загруженных данных — часы и минуты всё равно верные', () {
    ClockFormat.phone = true;
    expect(ClockFormat.time('xx').format(at), '14:05');
  });

  test('ответ системы запоминается; смена видна один раз', () async {
    var phone24 = true;
    messenger.setMockMethodCallHandler(channel, (c) async => c.method == 'clock24' ? phone24 : null);
    final first = await ClockFormat.refresh();
    expect((first.changed, first.before), (true, null));
    expect((await SharedPreferences.getInstance()).getBool(ClockFormat.prefKey), isTrue);
    expect((await ClockFormat.refresh()).changed, isFalse);

    phone24 = false;
    final second = await ClockFormat.refresh();
    expect((second.changed, second.before), (true, true));
    expect(t('en'), '2:05${_nb}PM');
  });

  test('фон берёт сохранённое; в копию настроек формат не входит', () async {
    SharedPreferences.setMockInitialValues({ClockFormat.prefKey: true});
    ClockFormat.restore(await SharedPreferences.getInstance());
    expect(t('en'), '14:05');
    expect(BackupService.isServiceKey(ClockFormat.prefKey), isTrue);
  });

  test('шапки цитат: ответ — в формате телефона, чужая шапка — явным выбором', () {
    ClockFormat.phone = true;
    expect(ReplyBuilder.sentDate(at, 'en'), 'Sunday, December 27, 2026 14:05');
    ClockFormat.phone = false;
    expect(plain(ReplyBuilder.sentDate(at, 'ru')), 'воскресенье, 27 декабря 2026 г. 2:05 PM');
    // Разбор письма идёт в рабочем изоляте — там выбора телефона нет.
    ClockFormat.phone = null;
    final d = (at: at, weekday: false, time: true, rest: '');
    expect(plain(QuotePeople.formatHeaderDate(d, 'ru', clock24: false)!), '27 декабря 2026 г. 2:05 PM');
    expect(plain(QuotePeople.formatHeaderDate(d, 'ru')!), '27 декабря 2026 г. 14:05');
  });
}

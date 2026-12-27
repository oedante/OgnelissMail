// Кнопки карточки письма по удержанию (12.12.2026). Пользователи: «Порядок
// изменить и/или отключить ненужные (много места занимают)»; владелец:
// «Оптимизирует значки и дадим возможность пользователям настроить значки».
// По умолчанию ряд — как раньше; в «Ещё» кнопки ряда не повторяются; письмо
// лично мне — «Ответить» вместо «Ответить всем», без «Контроля» — флаг;
// выбор пользователя сохраняется.
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/mail/providers/peek_buttons.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/common/peek_card.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _l10n = AppLocalizations(const Locale('ru'));

/// Действие для раскладки: подпись — имя действия; «+срок» — вариант флага
/// для «Ещё», когда флаг уже в ряду. [missing] — у письма нет.
MailCardBuild _build({Set<MailCardAction> missing = const {}}) =>
    (a, {required inRow, alsoInRow = false}) => missing.contains(a)
        ? null
        : PeekAction(icon: Icons.circle, label: '${a.name}${alsoInRow ? '+срок' : ''}', onTap: () {});

List<String> _row(({List<PeekAction> row, List<PeekGroup> more}) l) => [for (final a in l.row) a.label];
List<String> _more(({List<PeekAction> row, List<PeekGroup> more}) l) => [
      for (final g in l.more)
        for (final a in g.items) a.label,
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('раскладка', () {
    test('по умолчанию — ряд как раньше, в «Ещё» без повторов', () {
      final l = mailCardLayout(PeekButtons.defaults, _build(), _l10n);
      expect(_row(l), ['replyAll', 'forward', 'read', 'control', 'sender']);
      final more = _more(l);
      for (final a in _row(l)) {
        expect(more, isNot(contains(a)), reason: 'повтор $a');
      }
      // Остальные действия — все, по группам: без подписи, «Отметки»,
      // «Переместить».
      expect(more, [
        'reply', 'replyFiles', 'createEvent', 'createTask', //
        'flag', 'later', 'categories', 'pin', 'mute',
        'select', 'move', 'archive', 'ognaArchive', 'junk', 'block', 'sweep', 'delete',
      ]);
      expect([for (final g in l.more) g.title], [null, _l10n.tr('peekGroupMark'), _l10n.tr('peekGroupMove')]);
    });

    test('письмо лично мне — «Ответить», «Ответить всем» нет нигде', () {
      final l = mailCardLayout(PeekButtons.defaults, _build(missing: {MailCardAction.replyAll}), _l10n);
      expect(_row(l).first, 'reply');
      expect(_more(l), isNot(contains('reply')));
      expect(_more(l), isNot(contains('replyAll')));
    });

    test('без «Контроля» — флаг в ряду, в «Ещё» — его срок', () {
      final l = mailCardLayout(PeekButtons.defaults, _build(missing: {MailCardAction.control}), _l10n);
      expect(_row(l), ['replyAll', 'forward', 'read', 'flag', 'sender']);
      expect(_more(l), contains('flag+срок'));
      expect(_more(l), isNot(contains('flag')));
    });

    test('свой ряд и скрытое в «Ещё»', () {
      const cfg = PeekButtons(
        row: [MailCardAction.archive, MailCardAction.delete, MailCardAction.later],
        hidden: {MailCardAction.sweep, MailCardAction.ognaArchive, MailCardAction.pin},
      );
      final l = mailCardLayout(cfg, _build(), _l10n);
      expect(_row(l), ['archive', 'delete', 'later']);
      final more = _more(l);
      for (final a in ['archive', 'delete', 'later', 'sweep', 'ognaArchive', 'pin']) {
        expect(more, isNot(contains(a)), reason: a);
      }
      expect(more, containsAll(['replyAll', 'forward', 'read', 'control', 'sender', 'flag']));
    });

    test('кнопки, которой у письма нет, нет и в ряду; пустая группа не показывается', () {
      const cfg = PeekButtons(
        row: [MailCardAction.mute, MailCardAction.reply],
        hidden: {
          MailCardAction.select, MailCardAction.move, MailCardAction.archive, MailCardAction.ognaArchive,
          MailCardAction.junk, MailCardAction.block, MailCardAction.sweep, MailCardAction.delete,
        },
      );
      final l = mailCardLayout(cfg, _build(missing: {MailCardAction.mute}), _l10n);
      expect(_row(l), ['reply']);
      expect([for (final g in l.more) g.title], isNot(contains(_l10n.tr('peekGroupMove'))));
    });

    test('ряд с «Ответить» и «Ответить всем» в письме лично мне — одна кнопка', () {
      const cfg = PeekButtons(row: [MailCardAction.replyAll, MailCardAction.reply, MailCardAction.forward]);
      final l = mailCardLayout(cfg, _build(missing: {MailCardAction.replyAll}), _l10n);
      expect(_row(l), ['reply', 'forward']);
    });

    test('ряд, как его видно в настройке: без «Контроля» — флаг', () {
      bool noControl(MailCardAction a) => a != MailCardAction.control;
      expect(PeekButtons.defaults.shownRow(noControl), [
        MailCardAction.replyAll, MailCardAction.forward, MailCardAction.read, MailCardAction.flag, MailCardAction.sender,
      ]);
      // Флаг уже в ряду — «На контроль» просто не показывается.
      const cfg = PeekButtons(row: [MailCardAction.flag, MailCardAction.control]);
      expect(cfg.shownRow(noControl), [MailCardAction.flag]);
      expect(cfg.shownRow((_) => true), [MailCardAction.flag, MailCardAction.control]);
    });

    test('у каждого действия — значок, подпись и место в «Ещё»', () {
      final inGroups = {
        for (final (_, items) in mailCardGroups) ...items,
      };
      for (final a in MailCardAction.values) {
        expect(inGroups, contains(a), reason: a.name);
        expect(mailCardLabel(a, _l10n).trim(), isNotEmpty, reason: a.name);
        expect(mailCardIcon(a), isNotNull);
      }
      expect(PeekButtons.defaultRow.length, lessThanOrEqualTo(PeekButtons.maxRow));
    });
  });

  // «Ещё» в открытом письме (2.7.21, отзыв пользователя на форуме
  // 15.12.2026: «если внутри письма на нижней панели нажать „ещё“ —
  // остаётся полный набор иконок»).
  group('«Ещё» открытого письма', () {
    PeekAction? build(MailMoreAction a, {Set<MailMoreAction> missing = const {}}) =>
        missing.contains(a) ? null : PeekAction(icon: Icons.circle, label: a.name, onTap: () {});
    List<String> labels(List<PeekGroup> g) => [for (final x in g) for (final a in x.items) a.label];

    test('кнопок панели нет; «PDF» и «Печать» — одна кнопка; частые — сразу, редкие — по группам', () {
      // 2.7.22: кнопки панели — любые; в «Ещё» не повторяются те, что на ней
      // (сюда — набор панели по умолчанию). Самой «Ещё» в меню нет никогда.
      final bar = {
        MailMoreAction.reply, MailMoreAction.replyAll, MailMoreAction.forward,
        MailMoreAction.later, MailMoreAction.delete,
      };
      final g = mailMoreLayout(bar, build, _l10n);
      final all = labels(g);
      for (final a in [...bar, MailMoreAction.more]) {
        expect(all, isNot(contains(a.name)), reason: a.name);
      }
      final names = {for (final a in MailMoreAction.values) a.name};
      for (final gone in ['print', 'saveAsPdf']) {
        expect(names, isNot(contains(gone)), reason: gone);
      }
      expect(all.where((n) => n == 'pdf'), hasLength(1));
      expect(all.toSet(), hasLength(all.length), reason: 'повторы');
      expect(all, hasLength(MailMoreAction.values.length - bar.length - 1));
      // Частые (26.12.2026) — первой группой без подписи, не больше трёх
      // рядов по пять; остальные — за «Все действия».
      expect(g.first.rare, isFalse);
      expect(g.first.items.length, lessThanOrEqualTo(15));
      expect([for (final a in g.first.items) a.label], containsAll(['archive', 'move', 'read', 'flag', 'junk']));
      expect(g.skip(1).every((x) => x.rare), isTrue);
      expect([for (final x in g) x.title], [
        null, _l10n.tr('actionsRespond'), _l10n.tr('actionsOrganize'), _l10n.tr('actionsCreate'),
        _l10n.tr('actionsSave'), _l10n.tr('actionsMore'),
      ]);
    });

    test('убранная с панели кнопка — в «Ещё» на своём месте', () {
      // На панели: «Ответить», «Архив», «Ещё».
      final g = mailMoreLayout({MailMoreAction.reply, MailMoreAction.archive}, build, _l10n);
      // «Отозвать» — только у своих отправленных, тогда первой.
      final main = [for (final a in g.first.items) a.label];
      expect(main.take(4).toList(), ['recall', 'replyAll', 'forward', 'later']);
      expect(main.last, 'delete');
      expect(labels(g), isNot(contains('archive')));
    });

    test('скрытое и то, чего у письма нет, пропускается; пустая группа — тоже', () {
      final g = mailMoreLayout(
        {MailMoreAction.ognaArchive, MailMoreAction.share, MailMoreAction.sweep},
        (a) => build(a, missing: {MailMoreAction.pdf, MailMoreAction.recall}),
        _l10n,
      );
      final all = labels(g);
      for (final n in ['ognaArchive', 'share', 'sweep', 'pdf', 'recall']) {
        expect(all, isNot(contains(n)), reason: n);
      }
      expect([for (final x in g) x.title], isNot(contains(_l10n.tr('actionsSave'))));
      expect(all, containsAll(['archive', 'move', 'find', 'details']));
    });

    test('у каждого действия — значок, подпись и группа', () {
      final inGroups = [for (final (_, items) in mailMoreGroups) ...items];
      expect(inGroups.toSet(), hasLength(inGroups.length));
      // «Ещё» — только кнопка панели, в самом меню её нет.
      expect(inGroups, isNot(contains(MailMoreAction.more)));
      for (final a in MailMoreAction.values) {
        expect(mailMoreIcon(a), isNotNull);
        if (a == MailMoreAction.more) continue;
        expect(inGroups, contains(a), reason: a.name);
        final label = mailMoreLabel(a, _l10n).trim();
        expect(label, isNotEmpty, reason: a.name);
        expect(label, isNot(a.name), reason: 'нет строки у ${a.name}');
        expect(mailMoreIcon(a), isNotNull);
      }
      expect(mailMoreLabel(MailMoreAction.pdf, _l10n), 'PDF и печать');
    });
  });

  group('сохранение', () {
    Future<ProviderContainer> make(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      final prefs = await SharedPreferences.getInstance();
      final c = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs)]);
      addTearDown(c.dispose);
      return c;
    }

    test('по умолчанию — как раньше', () async {
      final c = await make({});
      expect(c.read(peekButtonsProvider).row, PeekButtons.defaultRow);
      expect(c.read(peekButtonsProvider).hidden, isEmpty);
      expect(c.read(peekButtonsProvider).isDefault, isTrue);
    });

    test('сохранённое: неизвестные и повторы — мимо, не больше пяти', () async {
      final c = await make({
        PeekButtonsNotifier.rowKey: ['delete', 'старое', 'archive', 'delete', 'later', 'read', 'flag', 'move', 'pin'],
        PeekButtonsNotifier.hiddenKey: ['sweep', 'нет такого'],
      });
      final b = c.read(peekButtonsProvider);
      expect(b.row, [MailCardAction.delete, MailCardAction.archive, MailCardAction.later, MailCardAction.read, MailCardAction.flag]);
      expect(b.hidden, {MailCardAction.sweep});
      expect(b.isDefault, isFalse);
    });

    test('добавить, убрать, переставить, скрыть, вернуть как было', () async {
      final c = await make({});
      final n = c.read(peekButtonsProvider.notifier);
      await n.remove(MailCardAction.sender);
      await n.add(MailCardAction.archive);
      expect(c.read(peekButtonsProvider).row.last, MailCardAction.archive);
      // Шестую не добавить.
      await n.add(MailCardAction.delete);
      expect(c.read(peekButtonsProvider).row, isNot(contains(MailCardAction.delete)));
      // «Архив» — в начало (ReorderableListView: to — до удаления from).
      await n.move(4, 0);
      expect(c.read(peekButtonsProvider).row.first, MailCardAction.archive);
      await n.setShown(MailCardAction.sweep, false);
      expect(c.read(peekButtonsProvider).hidden, {MailCardAction.sweep});

      // Новый запуск — то же самое.
      final again = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance())]);
      addTearDown(again.dispose);
      expect(again.read(peekButtonsProvider).row, c.read(peekButtonsProvider).row);
      expect(again.read(peekButtonsProvider).hidden, {MailCardAction.sweep});

      await n.setShown(MailCardAction.sweep, true);
      expect(c.read(peekButtonsProvider).hidden, isEmpty);
      await n.reset();
      expect(c.read(peekButtonsProvider).isDefault, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getStringList(PeekButtonsNotifier.rowKey), isNull);
      expect(prefs.getStringList(PeekButtonsNotifier.hiddenKey), isNull);
    });

    test('«Ещё» открытого письма: скрыть, сохранить, вернуть как было', () async {
      final c = await make({
        PeekButtonsNotifier.mailHiddenKey: ['share', 'нет такого', 'print'],
      });
      expect(c.read(peekButtonsProvider).mailHidden, {MailMoreAction.share});
      expect(c.read(peekButtonsProvider).isDefault, isFalse);
      final n = c.read(peekButtonsProvider.notifier);
      await n.setMailShown(MailMoreAction.sweep, false);
      await n.setMailShown(MailMoreAction.share, true);
      expect(c.read(peekButtonsProvider).mailHidden, {MailMoreAction.sweep});
      // Ряд карточки и её «Ещё» не тронуты.
      expect(c.read(peekButtonsProvider).row, PeekButtons.defaultRow);
      expect(c.read(peekButtonsProvider).hidden, isEmpty);
      // Правка ряда карточки не сбрасывает «Ещё» письма.
      await n.remove(MailCardAction.sender);
      await n.setShown(MailCardAction.pin, false);
      expect(c.read(peekButtonsProvider).mailHidden, {MailMoreAction.sweep});

      final again = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance())]);
      addTearDown(again.dispose);
      expect(again.read(peekButtonsProvider).mailHidden, {MailMoreAction.sweep});

      await n.reset();
      expect(c.read(peekButtonsProvider).mailHidden, isEmpty);
      expect(c.read(peekButtonsProvider).isDefault, isTrue);
      expect((await SharedPreferences.getInstance()).getStringList(PeekButtonsNotifier.mailHiddenKey), isNull);
    });
  });
}

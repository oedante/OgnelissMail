// Настройки ящика открываются только с названным ящиком (02.01.2027,
// docs/plan/SETTINGS_MALACHITE.md): раньше «Подписи» без ящика в адресе
// молча открывали основной, а с удалённым — первый попавшийся.

import 'dart:async';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/l10n/app_localizations.dart';

import '../support/settings_harness.dart';

final _ru = AppLocalizations(const Locale('ru'));

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  final two = [
    box('a', 'ivan@example.com', name: 'Иван', primary: true),
    box('b', 'ivan@example.org', name: 'Иван'),
  ];

  testWidgets('ящик не назван: выбор, одинаковые имена различает адрес', (t) async {
    final app = await pumpSettings(t, two, location: '/settings/signatures');
    expect(find.text(_ru.tr('boxChoose')), findsOneWidget);
    expect(find.text('ivan@example.com'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('box_choice_b')));
    await settleSettings(t);
    final header = find.byKey(const ValueKey('box_header'));
    expect(find.descendant(of: header, matching: find.text('ivan@example.org')), findsOneWidget);
    await doneSettings(t, app);
  });

  testWidgets('один ящик — без вопроса', (t) async {
    final app = await pumpSettings(t, [two.first], location: '/settings/signatures');
    expect(find.text(_ru.tr('boxChoose')), findsNothing);
    expect(find.byKey(const ValueKey('box_header')), findsOneWidget);
    await doneSettings(t, app);
  });

  testWidgets('удалённый ящик в ссылке: «недоступен», а не чужие настройки', (t) async {
    final app = await pumpSettings(t, two, location: '/settings/auto-reply?accountId=gone');
    expect(find.text(_ru.tr('boxGone')), findsOneWidget);
    expect(find.byKey(const ValueKey('box_header')), findsNothing);
    await t.tap(find.text(_ru.tr('boxChooseOther')));
    await settleSettings(t);
    expect(find.byKey(const ValueKey('box_choice_a')), findsOneWidget);
    await doneSettings(t, app);
  });

  testWidgets('ящик удалили при открытой странице — она не переходит к другому', (t) async {
    final app = await pumpSettings(t, two, location: '/settings/signatures?accountId=b');
    expect(find.byKey(const ValueKey('box_header')), findsOneWidget);
    app.accounts.drop('b');
    await settleSettings(t);
    expect(find.text(_ru.tr('boxGone')), findsOneWidget);
    await doneSettings(t, app);
  });

  testWidgets('смена ящика в шапке: та же задача, другой ящик', (t) async {
    final app = await pumpSettings(t, two);
    unawaited(app.router.push('/settings/signatures?accountId=a'));
    await settleSettings(t);
    await t.tap(find.byKey(const ValueKey('box_header')));
    await settleSettings(t);
    await t.tap(find.text('ivan@example.org').last);
    await settleSettings(t);
    expect(find.text(_ru.tr('signatures')), findsWidgets);
    expect(find.descendant(of: find.byKey(const ValueKey('box_header')), matching: find.text('ivan@example.org')), findsOneWidget);
    await doneSettings(t, app);
  });

  testWidgets('главный экран: ящиков больше двух — основной, следующий и «Все N»', (t) async {
    final app = await pumpSettings(t, [
      box('x', 'x@example.com'), box('y', 'y@example.com', primary: true), box('z', 'z@example.com'),
    ]);
    expect(find.byKey(const ValueKey('settings_box_y')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings_box_x')), findsOneWidget);
    expect(find.byKey(const ValueKey('settings_box_z')), findsNothing);
    expect(find.text(_ru.tr('boxesAll').replaceAll('{n}', '3')), findsOneWidget);
    await doneSettings(t, app);
  });
}

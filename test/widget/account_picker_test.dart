// Выбор ящика с портретами (1.10.3, замечание владельца 02.11.2026: «не
// только цвета, но и аватары»): в поле — портрет выбранного ящика, в меню —
// портрет, имя и адрес у каждого ящика.

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/accounts/account_labels.dart';
import 'package:ogneliss/widgets/common/account_avatar.dart';
import 'package:ogneliss/widgets/common/person_photo.dart';
import 'package:ogneliss/widgets/ui/app_menu_button.dart';

final _work = AccountModel(
    id: 'w', type: AccountType.exchange, email: 'o.ryabinin@northlng.example', displayName: 'Рябинин Олег Андреевич',
    username: 'o.ryabinin', colorValue: 0xFF1D4F91, createdAt: DateTime(2026));
final _home = AccountModel(
    id: 'h', type: AccountType.google, email: 'home.user@gmail.com', displayName: 'home.user',
    username: 'home.user', colorValue: 0xFFE07B39, createdAt: DateTime(2026));

void main() {
  testWidgets('поле и меню выбора ящика — с портретами', (tester) async {
    String value = 'w';
    await tester.pumpWidget(ProviderScope(
      overrides: [personPhotosProvider.overrideWith((ref) => const Stream<Map<String, String>>.empty())],
      child: MaterialApp(
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => AppSelectField<String>(
              value: value,
              entries: [accountMenuEntry(_work), accountMenuEntry(_home)],
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    // В поле — портрет выбранного ящика и его имя.
    expect(find.byType(AccountAvatar), findsOneWidget);
    expect(find.text('Рябинин Олег Андреевич'), findsOneWidget);

    await tester.tap(find.byType(AppSelectField<String>));
    await tester.pumpAndSettle();
    // В меню — у каждого ящика портрет; имя совпадает с логином — только адрес.
    expect(find.byType(AccountAvatar), findsNWidgets(3));
    expect(find.text('o.ryabinin@northlng.example'), findsOneWidget);
    expect(find.text('home.user@gmail.com'), findsOneWidget);
    expect(find.text('home.user'), findsNothing);

    await tester.tap(find.text('home.user@gmail.com'));
    await tester.pumpAndSettle();
    expect(value, 'h');
  });

  test('название ящика («Работа») — вместо имени отправителя, адрес — под ним (18.11.2026)', () {
    AccountLabels.current = {'w': 'Работа'};
    addTearDown(() => AccountLabels.current = const {});
    final work = accountMenuEntry(_work);
    expect(work.label, 'Работа');
    expect(work.subtitle, 'o.ryabinin@northlng.example');
    final home = accountMenuEntry(_home);
    expect(home.label, 'home.user@gmail.com', reason: 'без названия — как раньше');
    expect(home.subtitle, isNull);
  });
}

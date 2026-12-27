// С какого ящика уходит новое письмо (26.12.2026): открытый; «Все ящики» —
// основной; группа — основной, если он в ней, иначе её первый. Раньше во
// «Всех ящиках» и в группе — последний открытый, то есть случайный.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/features/mail/providers/mail_providers.dart';
import 'package:ogneliss/features/settings/providers/account_groups_provider.dart';

AccountModel _acc(String id, {bool primary = false}) => AccountModel(
      id: id,
      type: AccountType.imap,
      email: '$id@example.com',
      displayName: id,
      username: id,
      isPrimary: primary,
      createdAt: DateTime(2026),
    );

class _Accounts extends StateNotifier<List<AccountModel>> implements AccountsNotifier {
  _Accounts() : super([_acc('home'), _acc('work', primary: true), _acc('club')]);
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  ProviderContainer make({required String active, List<String> group = const [], bool all = false}) {
    final c = ProviderContainer(overrides: [
      accountsProvider.overrideWith((_) => _Accounts()),
      activeAccountProvider.overrideWith((ref) => ref.watch(accountsProvider).firstWhere((a) => a.id == active)),
      activeGroupAccountIdsProvider.overrideWithValue(group),
      allAccountsModeProvider.overrideWith((_) => all),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  test('открыт один ящик — он', () {
    expect(make(active: 'club').read(newMailAccountProvider)?.id, 'club');
  });

  test('«Все ящики» — основной', () {
    expect(make(active: 'club', all: true).read(newMailAccountProvider)?.id, 'work');
  });

  test('группа: основной, если он в ней, иначе первый', () {
    expect(make(active: 'club', group: ['club', 'work']).read(newMailAccountProvider)?.id, 'work');
    expect(make(active: 'work', group: ['club', 'home']).read(newMailAccountProvider)?.id, 'home');
  });
}

// Нужна ли постоянная служба (push). С 2.7.10 тот же признак пишется в
// настройки для нативной части: система закрыла приложение — будильник или
// сигнал сервера по нему поднимает службу и приложение без окна
// (SyncHeartbeat.needsRestore), и push возвращается.

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/background/foreground_sync_controller.dart';

AccountModel acc(SyncInterval interval, {bool active = true, DateTime? authFailedAt}) => AccountModel(
  id: 'a',
  type: AccountType.imap,
  email: 'a@example.com',
  displayName: 'a',
  username: 'a@example.com',
  syncInterval: interval,
  isActive: active,
  authFailedAt: authFailedAt,
  createdAt: DateTime(2026),
);

void main() {
  bool need(List<AccountModel> a, {bool setting = true, int global = 15}) =>
      keepAliveNeeded(keepAliveSetting: setting, globalInterval: global, accounts: a);

  test('служба нужна: «Мгновенно» или «По расписанию»', () {
    expect(need([acc(SyncInterval.push)]), isTrue);
    expect(need([acc(SyncInterval.scheduled)]), isTrue);
  });

  test('не нужна: интервалы, «Никогда», выключена в настройках, ящик выключен или без входа', () {
    expect(need([acc(SyncInterval.minutes15), acc(SyncInterval.hour1)]), isFalse);
    expect(need([acc(SyncInterval.push)], global: -1), isFalse);
    expect(need([acc(SyncInterval.push)], setting: false), isFalse);
    expect(need([acc(SyncInterval.push, active: false)]), isFalse);
    expect(need([acc(SyncInterval.push, authFailedAt: DateTime(2026, 12, 1))]), isFalse);
  });
}

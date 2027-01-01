// A6: требования организации к письмам рабочих ящиков — к каким ящикам
// относятся и что обязательная «Защита данных» не даёт смягчить.

import 'dart:convert';
import 'dart:ui' show Locale;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/data/models/email_model.dart';
import 'package:ogneliss/data/providers/shared_prefs_provider.dart';
import 'package:ogneliss/features/compose/widgets/dlp_check.dart';
import 'package:ogneliss/features/settings/providers/settings_provider.dart';
import 'package:ogneliss/features/settings/screens/dlp_settings_screen.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/services/security/dlp_service.dart';
import 'package:ogneliss/services/security/managed_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

AccountModel _box(String email, {AccountType type = AccountType.imap, String? kind}) => AccountModel(
    id: email, type: type, email: email, displayName: '', username: email, createdAt: DateTime(2027), accountKind: kind);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ключи разбираются и переживают копию в настройках', () {
    final p = ManagedPolicy.fromMap(const {
      'account_email': 'I@Corp.ru',
      'require_smime_sign': 'true',
      'require_smime_encrypt': 1,
      'require_dlp': true,
      'internal_domains': 'corp.ru; @partner.ru',
      'wipe_account': true,
    });
    expect((p.requireSmimeSign, p.requireSmimeEncrypt, p.requireDlp, p.wipeAccount), (true, true, true, true));
    expect(p.internalDomains, ['corp.ru', 'partner.ru']);
    expect(ManagedPolicy.fromMap(jsonDecode(jsonEncode(p.toJson())) as Map<String, Object?>), p);
    expect(p.revoked('i@corp.ru'), isTrue);
    expect(p.revoked('other@corp.ru'), isFalse);
  });

  test('к каким ящикам относятся требования', () {
    bool g(Map<String, Object?> m, String email, {bool work = false}) =>
        ManagedPolicy.fromMap(m).governs(email, work: work);
    const acc = {'account_email': 'ivanov@corp.ru'};
    expect(g(acc, 'ivanov@corp.ru'), isTrue);
    expect(g(acc, 'help@msk.corp.ru'), isTrue);
    expect(g(acc, 'me@example.com', work: true), isFalse);
    expect(g(acc, 'x@notcorp.ru'), isFalse);
    // Ящик организации на общей почте: личные ящики там же — не её.
    const pub = {'account_email': 'romashka@gmail.com'};
    expect(g(pub, 'romashka@gmail.com'), isTrue);
    expect(g(pub, 'me@gmail.com', work: true), isFalse);
    expect(g(const {'allowed_domains': 'corp.ru'}, 'a@corp.ru'), isTrue);
    // Ничего не задано — рабочие ящики.
    expect(g(const {}, 'a@any.ru', work: true), isTrue);
    expect(g(const {}, 'a@any.ru'), isFalse);
  });

  group('«Защита данных»', () {
    final l10n = AppLocalizations(const Locale('ru'));

    Future<ProviderContainer> start([Map<String, Object?> policy = const {}]) async {
      SharedPreferences.setMockInitialValues({if (policy.isNotEmpty) ManagedPolicy.prefKey: jsonEncode(policy)});
      final c = ProviderContainer(
          overrides: [sharedPrefsProvider.overrideWithValue(await SharedPreferences.getInstance())]);
      addTearDown(c.dispose);
      return c;
    }

    DlpCheckResult? check(ProviderContainer c, AccountModel a, {String to = 'x@partner.ru'}) => checkDlp(c.read,
        l10n: l10n, account: a, recipients: [EmailAddress(email: to)], subject: 'Отчёт', body: 'Конфиденциально');

    test('ящик IMAP, отмеченный рабочим, проверяется; личный — нет', () async {
      final c = await start();
      expect(check(c, _box('a@corp.ru', kind: 'work'))?.blocked, isTrue);
      expect(check(c, _box('a@corp.ru')), isNull);
      await c.read(settingsProvider.notifier).setDlpEnabled(false);
      expect(check(c, _box('a@corp.ru', kind: 'work')), isNull);
    });

    test('обязательная: выключить, снять правило или добавить «свой» домен нельзя', () async {
      final c = await start({'account_email': 'a@corp.ru', 'require_dlp': true});
      final n = c.read(dlpSettingsProvider.notifier);
      n.setEnabled(false);
      n.setBlockClassified(false);
      n.addInternalDomain('partner.ru');
      // Отметка «личный» тоже не помогает: ящик — на домене организации.
      expect(check(c, _box('a@corp.ru', kind: 'personal'))?.blocked, isTrue);
      expect(check(c, _box('me@example.com')), isNull);
    });

    test('свои домены — из списка организации', () async {
      final c = await start({'account_email': 'a@corp.ru', 'require_dlp': true, 'internal_domains': 'partner.ru'});
      expect(check(c, _box('a@corp.ru')), isNull);
      expect(check(c, _box('a@corp.ru'), to: 'x@other.ru')?.blocked, isTrue);
    });
  });
}

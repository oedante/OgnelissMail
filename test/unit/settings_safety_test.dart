// Настройки, где ошибка стоит данных или безопасности (проверка 26.12.2026).

import 'dart:convert';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/certificate_pinning_service.dart';
import 'package:ogneliss/data/database/app_database.dart';
import 'package:ogneliss/data/models/folder_model.dart' show FolderType;
import 'package:ogneliss/features/auth/providers/auth_provider.dart';
import 'package:ogneliss/features/settings/widgets/domain_dialog.dart';
import 'package:ogneliss/services/mail/signature_service.dart';
import 'package:ogneliss/services/security/tracker_blocker.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);

  test('отпечаток: base64 и AB:CD — одно и то же, непохожее — отказ', () {
    final bytes = List.generate(32, (i) => i * 7 % 256);
    final b64 = base64Encode(bytes);
    final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0').toUpperCase()];
    expect(normalizeFingerprint(b64), b64);
    expect(normalizeFingerprint(hex.join(':')), b64);
    expect(normalizeFingerprint(hex.join().toLowerCase()), b64);
    expect(normalizeFingerprint('SHA256: ${hex.join(' ')}'), b64);
    for (final bad in ['', 'AB:CD', 'привет', base64Encode([1, 2, 3])]) {
      expect(normalizeFingerprint(bad), isNull, reason: bad);
    }
  });

  test('домен: без «@», адреса и пути; без точки — не домен', () {
    expect(cleanDomain(' @Example.com '), 'example.com');
    expect(cleanDomain('https://mail.example.com/owa'), 'mail.example.com');
    expect(cleanDomain('user@example.com'), 'example.com');
    expect(cleanDomain('192.0.2.10'), '192.0.2.10');
    for (final bad in ['', 'partner', '.', 'a..b']) {
      expect(cleanDomain(bad), isNull, reason: bad);
    }
  });

  test('неверный пароль IMAP узнаётся по ответу сервера', () {
    expect(authErrorKindOf('[AUTHENTICATIONFAILED] Invalid credentials (Failure)'), AuthErrorKind.password);
  });

  test('очистка хранилища: корзина, черновики и письма с флажком не попадают', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    await db.into(db.accounts).insert(AccountsCompanion.insert(
        id: 'a', type: 8, email: 'me@example.com', displayName: 'Я', username: 'me', createdAt: DateTime(2026)));
    for (final (id, t) in [
      ('INBOX', FolderType.inbox),
      ('Trash', FolderType.trash),
      ('Drafts', FolderType.drafts),
      ('Archive', FolderType.archive),
    ]) {
      await db.into(db.folders).insert(FoldersCompanion.insert(id: id, accountId: 'a', displayName: id, type: Value(t.index)));
      for (final flag in [false, true]) {
        await db.into(db.emails).insert(EmailsCompanion.insert(
              id: '$id-$flag',
              accountId: 'a',
              folderId: id,
              fromEmail: 'sender@example.com',
              toRecipients: '[]',
              subject: 'Письмо',
              receivedAt: DateTime(2020),
              isFlagged: Value(flag),
            ));
      }
    }
    final till = DateTime(2025).millisecondsSinceEpoch ~/ 1000;
    final got = await db.cleanupCandidates('a', olderThanEpochSec: till);
    expect({for (final r in got) r.id}, {'INBOX-false', 'Archive-false'});
    expect((await db.cleanupStats('a', olderThanEpochSec: till)).count, 2);
  });

  test('трекеры и картинки — разные настройки', () async {
    const html = '<img src="https://mailtrack.io/p.gif" width="1" height="1"><img src="https://example.com/logo.png" width="200">';
    String run({required bool trackers, required bool images}) =>
        TrackerBlockerNotifier.block(html, TrackerBlockOptions(enabled: trackers, blockExternal: images)).html;
    expect(run(trackers: false, images: false), html);
    expect(run(trackers: false, images: true), isNot(contains('src="https://example.com/logo.png"')),
        reason: 'выключенная блокировка трекеров картинки не включает');
    final t = run(trackers: true, images: false);
    expect(t, contains('logo.png'));
    expect(t, isNot(contains('mailtrack.io')));

    // Кто раньше выключил блокировку трекеров, видел картинки — и видит.
    SharedPreferences.setMockInitialValues({'tracker_blocker': jsonEncode({'isEnabled': false, 'blockExternalImages': true})});
    final n = TrackerBlockerNotifier(await SharedPreferences.getInstance());
    expect(n.state.blockExternalImages, isFalse);
    // Выбрано уже после разделения — как выбрано.
    SharedPreferences.setMockInitialValues(
        {'tracker_blocker': jsonEncode({'isEnabled': false, 'blockExternalImages': true, 'split': true})});
    expect(TrackerBlockerNotifier(await SharedPreferences.getInstance()).state.blockExternalImages, isTrue);
  });

  test('«Сделать основной» — только среди подписей того же ящика', () async {
    SharedPreferences.setMockInitialValues({});
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    SignatureModel sig(String id, String? acc, {bool main = false}) =>
        SignatureModel(id: id, name: id, htmlContent: id, plainContent: id, accountId: acc, isDefault: main);
    final n = SignaturesNotifier(db, await SharedPreferences.getInstance());
    await Future<void>.delayed(const Duration(milliseconds: 50));
    for (final s in [sig('a1', 'a', main: true), sig('a2', 'a'), sig('b1', 'b', main: true), sig('c1', null, main: true)]) {
      await n.addSignature(s);
    }
    await n.setDefault('a2');
    expect({for (final s in n.state) if (s.isDefault) s.id}.intersection({'a1', 'a2', 'b1', 'c1'}), {'a2', 'b1', 'c1'});
  });
}

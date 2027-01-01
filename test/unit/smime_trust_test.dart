// Доверие к сертификатам собеседников (S/MIME): удостоверяющий центр не
// проверяется, поэтому чужое письмо не должно подменить ключ, которым
// шифруются письма, — только сам человек.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/security/secure_storage_service.dart';
import 'package:ogneliss/data/models/account_model.dart';
import 'package:ogneliss/services/security/smime_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _peer = 'peer@corp.test';
AccountModel _box(String id) => AccountModel(
    id: id, type: AccountType.imap, email: '$id@my.test', displayName: '', username: id, createdAt: DateTime(2027));
final _a1 = _box('a1'), _a2 = _box('a2');
SmimeCert _cert(String name) => SmimeCert.parse(File('test/fixtures/smime/$name.der').readAsBytesSync());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final first = _cert('peer'), renewed = _cert('peer_renewed');
  final other = _cert('peer_new_key'), older = _cert('peer_older_key');
  late SharedPreferences prefs;
  late SmimeService s;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    s = SmimeService(SecureStorageService(), prefs);
  });

  Future<void> see(SmimeCert c, {String from = _peer}) => s.rememberPeer(_a1, c, from: from);

  test('первый сертификат отправителя запоминается — только у этого ящика', () async {
    await see(first, from: 'Peer@Corp.Test');
    expect(s.peer(_a1, _peer)!.sameKey(first), isTrue);
    expect(s.missingPeers(_a1, [_peer]), isEmpty);
    expect(s.missingPeers(_a2, [_peer]), [_peer]);
  });

  test('подписал не отправитель — сертификат не запоминается', () async {
    await see(first, from: 'boss@corp.test');
    expect(s.peer(_a1, _peer), isNull);
    expect(s.peer(_a1, 'boss@corp.test'), isNull);
  });

  test('другой ключ не вытесняет известный, пока человек его не принял', () async {
    await see(first);
    await see(other);
    expect(s.peer(_a1, _peer)!.sameKey(first), isTrue);
    expect(s.changedPeer(_a1, _peer)!.sameKey(other), isTrue);
    await s.acceptPeer('a1', _peer, other);
    expect(s.peer(_a1, _peer)!.sameKey(other), isTrue);
    expect(s.changedPeer(_a1, _peer), isNull);
    // Старые письма прежним ключом больше не беспокоят и ничего не меняют.
    await see(first);
    expect(s.changedPeer(_a1, _peer), isNull);
    expect(s.peer(_a1, _peer)!.sameKey(other), isTrue);
  });

  test('продление с тем же ключом — без вопросов; прежний срок не возвращается', () async {
    await see(first);
    await see(renewed);
    expect(s.peer(_a1, _peer)!.notAfter, renewed.notAfter);
    await see(first);
    expect(s.peer(_a1, _peer)!.notAfter, renewed.notAfter);
    expect(s.changedPeer(_a1, _peer), isNull);
  });

  test('ключ из старого письма вместо нынешнего не предлагается', () async {
    await see(first);
    await see(older);
    expect(s.changedPeer(_a1, _peer), isNull);
  });

  test('записи прежних версий действуют, но новый ключ тоже ждёт согласия', () async {
    await prefs.setString('smime_peer_$_peer', base64.encode(first.der));
    expect(s.missingPeers(_a1, [_peer]), isEmpty);
    await see(other);
    expect(s.peer(_a1, _peer)!.sameKey(first), isTrue);
    expect(s.changedPeer(_a1, _peer), isNotNull);
    expect(s.peer(_a2, _peer)!.sameKey(first), isTrue);
  });

  test('отпечаток — SHA-256 через двоеточие', () {
    expect(first.fingerprintHex, matches(RegExp(r'^([0-9A-F]{2}:){31}[0-9A-F]{2}$')));
  });
}

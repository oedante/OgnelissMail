// Диагностика 03.12.2026: размещённый Exchange на каждую отметку
// «прочитано» (UpdateItem с AutoResolve, без ChangeKey) отвечал
// ErrorChangeKeyRequiredForWriteOperations — отметка не доходила до сервера,
// пользователь получал «Изменение не применено на сервере». Теперь отметки —
// AlwaysOverwrite, а если сервер всё равно требует ChangeKey — GetItem за
// ним и один повтор; дальше для ящика ChangeKey берётся сразу.
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/services/mail/ews/ews_service.dart';
import 'package:ogneliss/services/mail/ews/ews_xml_builder.dart';
import 'package:ogneliss/services/mail/ews/ews_xml_parser.dart';

const _needKey = '''<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>
<m:UpdateItemResponse xmlns:m="http://schemas.microsoft.com/exchange/services/2006/messages">
<m:ResponseMessages><m:UpdateItemResponseMessage ResponseClass="Error">
<m:MessageText>ChangeKey is required for this operation.</m:MessageText>
<m:ResponseCode>ErrorChangeKeyRequiredForWriteOperations</m:ResponseCode>
</m:UpdateItemResponseMessage></m:ResponseMessages></m:UpdateItemResponse></s:Body></s:Envelope>''';

const _ok = '''<?xml version="1.0" encoding="utf-8"?>
<s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>
<m:UpdateItemResponse xmlns:m="http://schemas.microsoft.com/exchange/services/2006/messages">
<m:ResponseMessages><m:UpdateItemResponseMessage ResponseClass="Success">
<m:ResponseCode>NoError</m:ResponseCode>
</m:UpdateItemResponseMessage></m:ResponseMessages></m:UpdateItemResponse></s:Body></s:Envelope>''';

void main() {
  test('Отметки — AlwaysOverwrite; ChangeKey — в ItemId, когда он есть', () {
    final bodies = [
      EwsXmlBuilder.buildUpdateItemReadState('AAMk+id=', true),
      EwsXmlBuilder.buildUpdateItemFlag('AAMk+id=', true),
      EwsXmlBuilder.buildUpdateItemImportance('AAMk+id=', 'High'),
      EwsXmlBuilder.buildSetCategories('AAMk+id=', const ['Проект']),
      EwsXmlBuilder.buildSetCategories('AAMk+id=', const []),
    ];
    for (final b in bodies) {
      expect(b, contains('ConflictResolution="AlwaysOverwrite"'));
      expect(b, isNot(contains('AutoResolve')));
      expect(b, contains('<t:ItemId Id="AAMk+id="/>'));
    }
    expect(EwsXmlBuilder.buildUpdateItemReadState('A1', false, changeKey: 'CQAA&1'),
        contains('<t:ItemId Id="A1" ChangeKey="CQAA&amp;1"/>'));
    expect(EwsXmlBuilder.buildUpdateItemFlag('A1', false, changeKey: 'CK'), contains('ChangeKey="CK"'));
    expect(EwsXmlBuilder.buildSetCategories('A1', const ['x'], changeKey: 'CK'), contains('ChangeKey="CK"'));
    expect(EwsXmlBuilder.buildUpdateItemImportance('A1', 'Low', changeKey: 'CK'), contains('ChangeKey="CK"'));
  });

  test('Сервер требует ChangeKey — GetItem и один повтор с ним', () async {
    final sent = <String>[];
    var asked = 0;
    var flagged = 0;
    final doc = await EwsService.updateWithChangeKey(
      (ck) => EwsXmlBuilder.buildUpdateItemReadState('A1', true, changeKey: ck),
      send: (body) async {
        sent.add(body);
        return EwsXmlParser.parseResponse(body.contains('ChangeKey=') ? _ok : _needKey);
      },
      changeKey: () async {
        asked++;
        return 'CK1';
      },
      onRequired: () => flagged++,
    );
    expect(sent, hasLength(2));
    expect(sent.first, isNot(contains('ChangeKey=')));
    expect(sent.last, contains('<t:ItemId Id="A1" ChangeKey="CK1"/>'));
    expect(asked, 1);
    expect(flagged, 1);
    expect(EwsService.needsChangeKey(doc), isFalse);
    expect(EwsXmlParser.parseResponseSuccess(doc), isTrue);
  });

  test('Ящик уже известен — ChangeKey сразу, без неудачной попытки', () async {
    final sent = <String>[];
    await EwsService.updateWithChangeKey(
      (ck) => EwsXmlBuilder.buildUpdateItemFlag('A1', true, changeKey: ck),
      send: (body) async {
        sent.add(body);
        return EwsXmlParser.parseResponse(_ok);
      },
      changeKey: () async => 'CK2',
      required: true,
    );
    expect(sent, hasLength(1));
    expect(sent.single, contains('ChangeKey="CK2"'));
  });

  test('Обычный сервер — один запрос, ChangeKey не запрашивается', () async {
    var asked = 0;
    final sent = <String>[];
    await EwsService.updateWithChangeKey(
      (ck) => EwsXmlBuilder.buildUpdateItemReadState('A1', true, changeKey: ck),
      send: (body) async {
        sent.add(body);
        return EwsXmlParser.parseResponse(_ok);
      },
      changeKey: () async {
        asked++;
        return 'CK';
      },
    );
    expect(sent, hasLength(1));
    expect(asked, 0);
  });

  test('ChangeKey не получен — возвращается исходный ответ с ошибкой', () async {
    final doc = await EwsService.updateWithChangeKey(
      (ck) => EwsXmlBuilder.buildUpdateItemReadState('A1', true, changeKey: ck),
      send: (body) async => EwsXmlParser.parseResponse(_needKey),
      changeKey: () async => null,
    );
    expect(EwsService.needsChangeKey(doc), isTrue);
  });
}

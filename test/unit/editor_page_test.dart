// test/unit/editor_page_test.dart
// Страница редактора письма (1.6.19): хэш скрипта для CSP считается один
// раз (в изоляте) и передаётся готовым — при каждом открытии «Нового
// сообщения» он не пересчитывается; без готового — считается как раньше.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/compose/widgets/mail_editor.dart';
import 'package:ogneliss/services/mail/letter_fonts.dart';

void main() {
  test('готовый хэш попадает в CSP как есть', () {
    final page = buildMailEditorPage(script: 'console.log(1);', skinCss: '', config: const {}, scriptHash: 'HASH');
    expect(page, contains("script-src 'sha256-HASH'"));
  });

  test('без готового хэша — тот же, что считает editorScriptHash', () {
    const script = 'console.log(2);';
    final page = buildMailEditorPage(script: script, skinCss: '', config: const {});
    expect(page, contains("script-src 'sha256-${editorScriptHash(script)}'"));
  });

  test('картинки в редакторе не запрещены, сеть и скрипты окон — запрещены', () {
    // Вставленная картинка в редакторе — ссылка blob: (кэш HugeRTE); с
    // blockNetworkImage Android её не показывал (замечание 12.11.2026).
    final s = mailEditorSettingsForTest();
    expect(s.blockNetworkImage, isFalse);
    expect(s.blockNetworkLoads, isTrue);
    expect(s.allowFileAccess, isFalse);
    expect(s.javaScriptCanOpenWindowsAutomatically, isFalse);
    final page = buildMailEditorPage(script: '', skinCss: '', config: const {}, scriptHash: 'H');
    expect(page, contains('img-src data: blob:'));
    expect(page, contains("connect-src 'none'"));
  });

  test('шрифты (27.12.2026): список панели и свой файл — только data:', () {
    final page = buildMailEditorPage(script: '', skinCss: '', config: {'fonts': LetterFonts.formats}, scriptHash: 'H');
    expect(page, contains('font-src data:;'));
    expect(page, contains('Georgia=Georgia'));
    final bridge = File('assets/editor/bridge.js').readAsStringSync();
    expect(bridge, contains('font_family_formats: cfg.fonts'));
    expect(bridge, contains('| fontfamily | fontsize |'));
  });

  test('шрифт из панели — и приветствию в начале письма (28.12.2026)', () {
    // Само поведение — integration_test/mail_editor_test.dart (эмулятор).
    final bridge = File('assets/editor/bridge.js').readAsStringSync();
    expect(bridge, contains("editor.on('ExecCommand', fontPicked)"));
    expect(bridge, contains("fontname: 'font-family', fontsize: 'font-size'"));
  });
}

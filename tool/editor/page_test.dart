// Страница редактора письма для проверки в браузере (tool/editor/check.js):
//   flutter test --no-pub tool/editor/page_test.dart
//   node tool/editor/check.js        (нужны Node и Playwright с Chromium)
// ignore_for_file: invalid_use_of_visible_for_testing_member

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/features/compose/widgets/mail_editor.dart';
import 'package:ogneliss/services/mail/letter_fonts.dart';

void main() => test('страницы редактора', () {
      String read(String f) => File('assets/editor/$f').readAsStringSync();
      final out = Directory('build/editor')..createSync(recursive: true);
      for (final dark in [false, true]) {
        final page = buildMailEditorPage(
          script: '${read('hugerte.bundle.js')}\n${read('bridge.js')}',
          skinCss: read(dark ? 'skin-dark.css' : 'skin.css'),
          config: {
            'lang': 'ru',
            'dark': dark,
            'placeholder': 'Текст письма',
            'contentCss': read(dark ? 'content-dark.css' : 'content.css'),
            'extraCss': '',
            'imageTooltip': 'Картинка',
            'bodyStyle': 'font-family:Arial;font-size:11pt',
            'toolbarHidden': false,
            'fonts': LetterFonts.formats,
          },
        );
        File('${out.path}/${dark ? 'dark' : 'light'}.html').writeAsStringSync(page);
      }
    });

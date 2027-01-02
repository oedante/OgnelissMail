// Единый вид приложения (правило владельца 26.12.2026: «UI и правила
// интерфейса должны быть едиными для всего приложения. Иначе это будет
// выглядеть как куски из разных приложений»).
//
// Проверяется исходный код: экран, который заведёт своё поле, меню, шторку,
// окно выбора времени или пустой экран вместо общих, не пройдёт сборку.
// Что чем заменить — в тексте ошибки и в docs/design/PLATFORM_GUIDELINES.md.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Файлы lib/ с путями от корня, без комментариев и строк импорта.
final Map<String, String> _code = {
  for (final f in Directory('lib').listSync(recursive: true).whereType<File>())
    if (f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'))
      f.path.replaceAll(r'\', '/'): [
        for (final l in f.readAsLinesSync())
          if (!l.trimLeft().startsWith('//') && !l.startsWith('import ')) l,
      ].join('\n'),
};

List<String> _where(Pattern p, {Set<String> except = const {}}) => [
      for (final e in _code.entries)
        if (!except.contains(e.key))
          for (final m in p.allMatches(e.value))
            '${e.key}: ${m.group(0)!.replaceAll(RegExp(r'\s+'), ' ')}',
    ];

void main() {
  void only(String name, Pattern p, String instead, {Set<String> except = const {}}) =>
      test(name, () => expect(_where(p, except: except), isEmpty, reason: 'Вместо этого — $instead'));

  only('шторки — общие', RegExp(r'\bshow(Modal|Cupertino\w*)?BottomSheet\b|\bshowCupertinoModalPopup\b'), 'showAppSheet',
      except: {'lib/widgets/common/app_sheet.dart'});

  only('дата и время — барабанами',
      RegExp(r'\bshow(Date|Time|DateRange)Picker\s*\(|\bCupertino(Date|Timer)Picker\b'),
      'showWheelDatePicker / showWheelTimePicker / showWheelDateTimePicker / showWheelRangePicker');

  only('меню — общие', RegExp(r'\bPopupMenuButton\b|\bPopupMenuItem\b|\bDropdownButton\w*\b|\bshowMenu\s*[<(]'),
      'AppMenuButton с AppMenuEntry, AppSelectField, showChoiceSheet или showAnchoredMenu',
      except: {'lib/widgets/ui/app_menu_button.dart'});

  only('поля ввода — рамка из темы', RegExp(r'\bborder:\s*(const\s+)?OutlineInputBorder\(\s*\)'),
      'InputDecoration без border: вид полей задаёт app_theme.dart');

  only('кнопки — FilledButton, OutlinedButton, TextButton', RegExp(r'\bElevatedButton\b(?!Theme)'), 'FilledButton',
      except: {'lib/core/theme/app_theme.dart'});

  only('плавающие кнопки — общие, стекло', RegExp(r'\bFloatingActionButton\b'), 'AppFab, AppFab.small, AppFab.extended');

  only('стекло — общее', RegExp(r'\bBackdropFilter\b'), 'GlassSurface',
      except: {'lib/widgets/common/glass_surface.dart', 'lib/widgets/common/peek_card.dart'});

  // Тема письма и имя файла — данные, у них свой вид (обзор 01.01.2027).
  only('название экрана — уменьшается, а не обрезается', RegExp(r'\bAppBar\(\s*title:\s*Text\('), 'BarTitle', except: {
    'lib/features/mail/message_window.dart',
    'lib/features/mail/screens/conversation_screen.dart',
    'lib/widgets/common/pdf_viewer_screen.dart',
  });

  // Под сеткой месяца — строка в списке дня, а не пустой экран.
  only('пустой экран — общий', RegExp(r"Center\(\s*child:\s*Text\(\s*l10n\.tr\('(no|empty)(?!EventsThisDay)\w*"), 'EmptyState');

  only('сообщения — не всплывающие', RegExp(r'\bSnackBar\('), 'showInlineError, showActionError, showInlineNotice (docs/guides/ERRORS.md)',
      except: {'lib/widgets/common/quiet_scaffold_messenger.dart'});

  only('ошибка — словами, а не текстом исключения', RegExp(r"showInline(?:Error|Notice)\((?:(?!log:)[^;])*'[^';]*\$\{?(?:e|err|error)\b"),
      'showActionError или shownErrorText (docs/guides/ERRORS.md)');

  // Решение владельца 27.12.2026: везде — формат из настроек телефона.
  only(
      'время — в формате телефона',
      RegExp(r'\bDateFormat\.(Hms?|jms?|H|j)\(|\.add_(Hms?|jms?|H|j)\(|\bDateFormat\([^;\n]*[Hh]:mm'
          r'|\bformatTimeOfDay\(|\balwaysUse24HourFormat\b'),
      'ClockFormat.time / at / hour / minutes или AppDateFormat.time',
      except: {
        'lib/core/utils/clock_format.dart',
        // Журнал: служебные отметки времени.
        'lib/core/logging/app_logger.dart',
      });

  // Единый стиль анимаций (владелец 01.01.2027): длительность умножается на
  // «Скорость анимаций», поэтому число в анимации — только через Motion.
  only(
      'анимации — длительность из Motion',
      RegExp(r'(?:AnimationController|Animated\w+|TweenAnimationBuilder(?:<[^>]*>)?|animateTo\w*|ensureVisible|showOnScreen)'
          r'\((?:(?!\n\n)[\s\S]){0,400}?\b(?:reverseD|d)uration: *(?:const )?Duration\('
          r'|\b(?:transition|reverseTransition|themeAnimation|dismissal|resize)Duration(?: =>|:) *(?:const )?Duration\('),
      'Motion.ms(context, Motion.…) или Motion.time(Motion.…) — docs/design/MOTION.md',
      except: {
        // Отметка «готово» гаснет две секунды — это время показа.
        'lib/widgets/common/sync_progress_indicator.dart',
        // Отсрочка круга ожидания.
        'lib/widgets/ui/motion_widgets.dart',
      });

  only('анимации — кривые из Motion', RegExp(r'\b(?:switchInCurve|switchOutCurve|curve|reverseCurve): *Curves\.\w+'),
      'Motion.enter, Motion.exit, Motion.move', except: {
    'lib/core/utils/motion.dart',
    // Выключенный перелёт портрета: части одного движения.
    'lib/widgets/common/mail_open_motion.dart',
  });

  only('окно с вопросом — showAppDialog', RegExp(r'(?<![\w.])showDialog(?:<[^()]*>)?\('),
      'showAppDialog (lib/widgets/ui/app_dialog.dart)', except: {'lib/widgets/ui/app_dialog.dart'});

  // «Скругление» из «Оформления» меняет только то, что взято из Radii
  // (владелец 02.01.2027: «про радиусы — это ко всему приложению»). Полоски и
  // точки тоньше 4 — не в счёт.
  only('скругления — из Radii', RegExp(r'Radius\.circular\(\s*(?:[4-9]|\d{2,})(?:\.\d+)?\s*\)|\bStadiumBorder\('),
      'Radii.tinyAll / smallAll / chipAll / fieldAll / cardAll, Radii.capsuleShape', except: {
    'lib/core/theme/app_theme.dart',
    'lib/core/theme/tokens.dart',
  });

  // «Человек нажал — приложение отвечает всегда» (владелец 02.01.2027 — ещё и
  // движением на самой кнопке): голая запись в буфер молчит.
  only('копирование отвечает', RegExp(r'(?:onPressed|onTap|onLongPress): \(\) => (?:unawaited\()?Clipboard\.setData'),
      'TickButton.copy — на кнопке, copyText — в меню и по удержанию');

  only('загрузка экрана — общая', RegExp(r'Center\(child: CircularProgressIndicator\(\)\)'), 'LoadingCenter');

  test('одно действие — один значок', () {
    const icons = {
      'moveToJunk': {'report'},
      'createTask': {'check_box'},
      'createEvent': {'event'},
      'controlSet': {'task_alt'},
      'markAllRead': {'done_all'},
      'archiveLbl': {'archive'},
    };
    final bad = <String>[];
    for (final e in _code.entries) {
      for (final i in icons.entries) {
        final p = RegExp(r'icon:\s*(?:const Icon\()?AppIcons\.(\w+)[^\n]{0,24}?,\s*'
            r"(?:label|title|tooltip):\s*(?:Text\()?l10n\.tr\('" '${i.key}' r"'\)");
        for (final m in p.allMatches(e.value)) {
          if (!i.value.contains(m.group(1))) bad.add('${e.key}: ${i.key} — ${m.group(1)}, нужен ${i.value.first}');
        }
      }
    }
    expect(bad, isEmpty);
  });

  // Доступность (27.12.2026): Semantics с excludeSemantics прячет нажатие
  // внутреннего виджета. Без своего onTap кнопка только называется — голосом
  // и переключателем её не нажать (так молчала панель под письмом).
  test('кнопка с excludeSemantics отдаёт своё нажатие', () {
    final bad = <String>[];
    for (final e in _code.entries) {
      for (final m in RegExp(r'\bSemantics\(').allMatches(e.value)) {
        final own = StringBuffer();
        var depth = 1;
        for (var i = m.end; i < e.value.length && depth > 0; i++) {
          final c = e.value[i];
          if ('([{'.contains(c)) depth++;
          if (depth == 1) own.write(c);
          if (')]}'.contains(c)) depth--;
        }
        final args = own.toString();
        if (args.contains('excludeSemantics: true') && args.contains('button:') && !args.contains('onTap:')) {
          bad.add('${e.key}: ${args.replaceAll(RegExp(r'\s+'), ' ').trim()}');
        }
      }
    }
    expect(bad, isEmpty, reason: 'Добавьте в Semantics onTap (и onLongPress)');
  });
}

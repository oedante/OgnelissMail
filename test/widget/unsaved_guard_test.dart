// «Выйти без сохранения?» (26.12.2026): жест «Назад» и касание мимо шторки
// закрывали редактор молча, и набранное пропадало. Кнопки экрана («Отмена»,
// «Сохранить») закрывают без вопроса.

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/ui/unsaved_guard.dart';

class _Editor extends StatefulWidget {
  const _Editor();

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  final _c = TextEditingController();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => UnsavedGuard(
        listenable: _c,
        isDirty: () => _c.text.isNotEmpty,
        child: Material(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: _c),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Отмена экрана')),
          ]),
        ),
      );
}

Future<void> _pump(WidgetTester t, {required bool sheet}) async {
  await t.pumpWidget(MaterialApp(
    theme: AppTheme.lightTheme(1.0),
    locale: const Locale('ru'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => sheet
              ? showModalBottomSheet<void>(context: context, builder: (_) => const _Editor())
              : Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const _Editor())),
          child: const Text('Открыть'),
        ),
      ),
    ),
  ));
  await t.pumpAndSettle(); // строки языка загружаются не сразу
  await t.tap(find.text('Открыть'));
  await t.pumpAndSettle();
  expect(find.byType(_Editor), findsOneWidget);
}

Future<void> _back(WidgetTester t) async {
  await t.binding.handlePopRoute();
  await t.pumpAndSettle();
}

void main() {
  testWidgets('Пусто — «Назад» закрывает сразу', (t) async {
    await _pump(t, sheet: false);
    await _back(t);
    expect(find.byType(_Editor), findsNothing);
  });

  testWidgets('Набрано — «Назад» спрашивает; «Отмена» возвращает к тексту', (t) async {
    await _pump(t, sheet: false);
    await t.enterText(find.byType(TextField), 'Планёрка');
    await t.pump();
    await _back(t);
    expect(find.text('Выйти без сохранения?'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(find.text('Планёрка'), findsOneWidget);

    await _back(t);
    await t.tap(find.text('Не сохранять'));
    await t.pumpAndSettle();
    expect(find.byType(_Editor), findsNothing);
  });

  testWidgets('Шторка: касание мимо тоже спрашивает', (t) async {
    await _pump(t, sheet: true);
    await t.enterText(find.byType(TextField), 'Задача');
    await t.pump();
    await t.tapAt(const Offset(20, 20));
    await t.pumpAndSettle();
    expect(find.text('Выйти без сохранения?'), findsOneWidget);
    await t.tap(find.text('Не сохранять'));
    await t.pumpAndSettle();
    expect(find.byType(_Editor), findsNothing);
  });

  testWidgets('Кнопка экрана закрывает без вопроса', (t) async {
    await _pump(t, sheet: false);
    await t.enterText(find.byType(TextField), 'Планёрка');
    await t.pump();
    await t.tap(find.text('Отмена экрана'));
    await t.pumpAndSettle();
    expect(find.text('Выйти без сохранения?'), findsNothing);
    expect(find.byType(_Editor), findsNothing);
  });
}

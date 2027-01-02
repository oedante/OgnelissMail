// Движение кнопок покадрово: по 30 кадров в секунду в tool/shots/out/film —
// чтобы показать или проверить анимацию без телефона.
//
//   flutter test --no-pub tool/shots/motion_film_test.dart
//   ffmpeg -framerate 30 -i tool/shots/out/film/light_%03d.png -pix_fmt yuv420p film.mp4

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/tokens.dart';
import 'package:ogneliss/features/tasks/widgets/task_editor_sheet.dart' show TaskRoundCheck;
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/ui/motion_widgets.dart';

class _Board extends StatefulWidget {
  const _Board();
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  bool _task = false, _star = false, _open = false, _shownPassword = false;
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Widget row(String title, Widget button, {Widget? lead}) => SizedBox(
          height: 60,
          child: Row(children: [
            ?lead,
            Expanded(child: Text(title, style: Theme.of(context).textTheme.bodyLarge)),
            button,
          ]),
        );
    return Scaffold(
      extendBody: true,
      body: Padding(
        padding: const EdgeInsets.fromLTRB(Space.l, Space.l, Space.l, 0),
        child: Column(children: [
          row(
            'Подготовить отчёт',
            lead: TaskRoundCheck(
                key: const ValueKey('task'), value: _task, onChanged: () => setState(() => _task = !_task), color: scheme.primary),
            IconButton(
              key: const ValueKey('star'),
              icon: FillIcon(AppIcons.star, on: _star, color: AppColors.brandAmber, offColor: Theme.of(context).hintColor),
              onPressed: () => setState(() => _star = !_star),
            ),
          ),
          row('Отпечаток сертификата',
              TickButton.text(key: const ValueKey('copy'), icon: AppIcons.content_copy, label: 'Копировать', done: 'Скопировано', onPressed: () => true)),
          row(
              'Договор № 15.pdf',
              TickButton.tonal(
                key: const ValueKey('save'),
                icon: AppIcons.download,
                label: 'Скачать',
                onPressed: () => Future.delayed(const Duration(milliseconds: 700), () => true),
              )),
          row(
              'Пароль',
              IconButton(
                key: const ValueKey('eye'),
                icon: SwapIcon(_shownPassword ? AppIcons.visibility_off : AppIcons.visibility),
                onPressed: () => setState(() => _shownPassword = !_shownPassword),
              )),
          row(
              'Дополнительно',
              IconButton(
                key: const ValueKey('open'),
                icon: TurnIcon(open: _open),
                onPressed: () => setState(() => _open = !_open),
              )),
        ]),
      ),
      bottomNavigationBar: AppBottomBar(
        island: true,
        selectedIndex: _tab,
        onSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(AppIcons.mail), selectedIcon: Icon(AppIcons.mail, fill: 1), label: 'Почта'),
          NavigationDestination(icon: Icon(AppIcons.calendar_today), label: 'Календарь'),
          NavigationDestination(icon: Icon(AppIcons.contacts), label: 'Контакты'),
          NavigationDestination(icon: Icon(AppIcons.menu), label: 'Меню'),
        ],
        center: PanelAction(icon: AppIcons.edit, label: 'Написать', onPressed: () {}),
      ),
    );
  }
}

void main() {
  for (final name in const ['light', 'dark']) {
    testWidgets('кадры — $name', (tester) async {
      tester.view.physicalSize = const Size(824, 900);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final page = GlobalKey();
      await tester.pumpWidget(RepaintBoundary(
        key: page,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: name == 'light' ? AppTheme.lightTheme(1.0) : AppTheme.darkTheme(1.0),
          localizationsDelegates: const [AppLocalizations.delegate],
          home: const _Board(),
        ),
      ));
      await tester.pumpAndSettle();
      final dir = Directory('tool/shots/out/film')..createSync(recursive: true);
      var n = 0;
      Future<void> film(int frames) async {
        for (var i = 0; i < frames; i++) {
          await tester.pump(const Duration(microseconds: 33333));
          final boundary = page.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            File('${dir.path}/${name}_${'${n++}'.padLeft(3, '0')}.png').writeAsBytesSync(png!.buffer.asUint8List());
            image.dispose();
          });
        }
      }

      await film(8);
      for (final (key, frames) in const [('task', 20), ('star', 20), ('copy', 30), ('save', 50), ('eye', 18), ('open', 18)]) {
        await tester.tap(find.byKey(ValueKey(key)));
        await film(frames);
      }
      for (final tab in const ['Календарь', 'Меню', 'Почта']) {
        await tester.tap(find.text(tab));
        await film(18);
      }
      await tester.pumpAndSettle(const Duration(milliseconds: 200));
      await tester.pump(const Duration(seconds: 2));
    });
  }
}

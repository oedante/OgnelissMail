// Живые списки и раскрытие панелей покадрово (02.01.2027): отметка задачи,
// новая задача, свайп, папки, строка «Копия», поиск. Кадры — в
// tool/shots/out/film/list_*.png, сборка ролика — как в motion_film_test.dart.
//
//   flutter test --no-pub tool/shots/list_film_test.dart

import 'dart:io';
import 'dart:ui' as ui;

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter/rendering.dart';
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ogneliss/core/theme/app_icons.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/tokens.dart';
import 'package:ogneliss/core/utils/just_added.dart';
import 'package:ogneliss/data/models/task_model.dart';
import 'package:ogneliss/features/tasks/widgets/task_tile.dart';
import 'package:ogneliss/l10n/app_localizations.dart';
import 'package:ogneliss/widgets/ui/live_rows.dart';
import 'package:ogneliss/widgets/ui/motion_widgets.dart';
import 'package:ogneliss/widgets/ui/section_band.dart';

class _Board extends StatefulWidget {
  const _Board();
  @override
  State<_Board> createState() => _BoardState();
}

class _BoardState extends State<_Board> {
  final _tasks = [
    for (final (id, title) in const [
      ('1', 'Подготовить отчёт за декабрь'),
      ('2', 'Согласовать договор № 15'),
      ('3', 'Позвонить в бухгалтерию'),
    ])
      (id, title),
  ];
  String? _ticked;
  bool _folders = false, _search = false;

  TaskModel _model(String id, String title) => TaskModel(
      id: id, accountId: 'a', title: title, createdAt: DateTime(2027), dueDate: DateTime.now().add(const Duration(days: 1)));

  void add() {
    JustAdded.mark(Added.task, 'a|4');
    setState(() => _tasks.insert(1, ('4', 'Отправить приглашения')));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(
        title: FadeOnChange(
            value: _search,
            child: _search
                ? const TextField(decoration: InputDecoration(hintText: 'Поиск', border: InputBorder.none, filled: false))
                : const Text('Задачи')),
        actions: [
          IconButton(
            key: const ValueKey('search'),
            icon: SwapIcon(_search ? AppIcons.close : AppIcons.search),
            onPressed: () => setState(() => _search = !_search),
          ),
        ],
      ),
      body: LiveRows(
        rows: [
          LiveRow('band', SectionBand(title: 'Завтра', count: _tasks.length)),
          for (final (id, title) in _tasks)
            LiveRow(
              id,
              TaskTile(
                key: ValueKey('task$id'),
                task: _model(id, title),
                l10n: l10n,
                done: _ticked == id,
                onToggle: () {
                  setState(() => _ticked = id);
                  // База отвечает чуть позже.
                  WidgetsBinding.instance.addPostFrameCallback(
                      (_) => setState(() => _tasks.removeWhere((t) => t.$1 == id)));
                },
                onStar: () {},
                onTap: () {},
                onDelete: () => setState(() => _tasks.removeWhere((t) => t.$1 == id)),
              ),
            ),
        ],
        builder: (_, rows) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...rows,
          InkWell(
            key: const ValueKey('folders'),
            onTap: () => setState(() => _folders = !_folders),
            child: SectionBand(title: 'Папки', trailing: TurnIcon(open: _folders, size: 20)),
          ),
          Unfold(
            open: _folders,
            builder: (_) => Column(children: [
              for (final f in const ['Договоры', 'Проекты', 'Счета'])
                ListTile(dense: true, leading: const Icon(AppIcons.folder, size: 20), title: Text(f)),
            ]),
          ),
          const Divider(height: 1),
          const ListTile(title: Text('Под папками')),
        ]),
      ),
    );
  }
}

void main() {
  testWidgets('кадры — списки', (tester) async {
    await initializeDateFormatting('ru');
    tester.view.physicalSize = const Size(824, 1100);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final page = GlobalKey();
    await tester.pumpWidget(RepaintBoundary(
      key: page,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.lightTheme(1.0),
        locale: const Locale('ru'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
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
          File('${dir.path}/list_${'${n++}'.padLeft(3, '0')}.png').writeAsBytesSync(png!.buffer.asUint8List());
          image.dispose();
        });
      }
    }

    await film(10);
    final box = tester.getTopLeft(find.byKey(const ValueKey('task2')));
    await tester.tapAt(box + const Offset(Space.xl, Space.xl));
    await film(30);
    tester.state<_BoardState>(find.byType(_Board)).add();
    await film(45);
    await tester.tap(find.byKey(const ValueKey('folders')));
    await film(18);
    await tester.tap(find.byKey(const ValueKey('folders')));
    await film(18);
    await tester.tap(find.byKey(const ValueKey('search')));
    await film(15);
    await tester.tap(find.byKey(const ValueKey('search')));
    await film(15);
    final drag = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('task3'))));
    for (var i = 0; i < 16; i++) {
      await drag.moveBy(const Offset(-16, 0));
      await film(1);
    }
    await film(5);
    await drag.up();
    await film(25);
    await tester.pumpAndSettle();
  });
}

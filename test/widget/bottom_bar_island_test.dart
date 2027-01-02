// Нижняя панель «островом» (13.12.2026, просьба владельца — как в Telegram):
// скруглённая, с полями; поля прозрачные — экран уходит под панель, по краям
// острова видно ленту («то что за панелью видно по краям»), а списки
// прибавляют снизу высоту острова. Системная полоса под приложением — фон
// экрана. Во всю ширину — как раньше: линия сверху, полоса цвета панели.
// Стекло (13.12.2026, как у Ogneliss Dialer): подложка полупрозрачная, под ней
// размытая лента, без тени; высокий контраст — плотная, без размытия. Остров
// чуть выше полосы во всю ширину. Отклик нажатия вкладки — по форме пилюли
// (14.12.2026).

import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ogneliss/core/theme/app_theme.dart';
import 'package:ogneliss/core/theme/appearance.dart' show AccentFit;
import 'package:ogneliss/core/theme/tokens.dart';
import 'package:ogneliss/widgets/navigation/app_bottom_bar.dart';
import 'package:ogneliss/widgets/navigation/system_strip.dart';

Widget _bar({bool island = false}) => AppBottomBar(
      selectedIndex: 0,
      onSelected: (_) {},
      island: island,
      destinations: const [
        NavigationDestination(icon: Icon(Icons.mail), label: 'Почта'),
        NavigationDestination(icon: Icon(Icons.event), label: 'Календарь'),
      ],
      center: PanelAction(icon: Icons.edit, label: 'Написать', onPressed: () {}),
    );

Material _barMaterial(WidgetTester tester) => tester.widget<Material>(find
    .descendant(of: find.byType(AppBottomBar), matching: find.byType(Material))
    .first);

/// Место значка вкладки — 56×32.
Finder _pill(IconData icon) => find.ancestor(
    of: find.byIcon(icon),
    matching: find.byWidgetPredicate((w) => w is SizedBox && w.width == Sizes.panelPillWidth));

void main() {
  tearDown(() => SystemStrip.color.value = null);

  testWidgets('остров: поля, скругление; поля прозрачные, касание доходит до экрана', (tester) async {
    var behind = 0;
    double? listEnd;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme(1.0),
      home: Scaffold(
        extendBody: true,
        body: Builder(builder: (context) {
          listEnd = AppBottomBar.scrollEnd(context, 20);
          return GestureDetector(
              behavior: HitTestBehavior.opaque, onTap: () => behind++, child: const SizedBox.expand());
        }),
        bottomNavigationBar: _bar(island: true),
      ),
    ));
    final material = _barMaterial(tester);
    expect(material.shape, isA<RoundedRectangleBorder>());
    expect(material.clipBehavior, Clip.antiAlias);
    final box = tester.getRect(find.byWidget(material));
    final screen = tester.getRect(find.byType(Scaffold));
    expect(box.left, AppBottomBar.islandMargin.left);
    expect(screen.right - box.right, AppBottomBar.islandMargin.right);
    expect(screen.bottom - box.bottom, AppBottomBar.islandMargin.bottom);
    expect(find.descendant(of: find.byType(AppBottomBar), matching: find.byType(ColoredBox)), findsNothing,
        reason: 'вокруг острова нет заливки — виден экран');
    // Касание в поле слева от острова — экрану под ним.
    await tester.tapAt(Offset(AppBottomBar.islandMargin.left / 2, box.center.dy));
    expect(behind, 1);
    // Список прокручивается выше острова: отступ — высота панели с полями.
    final barHeight = tester.getSize(find.byType(AppBottomBar)).height;
    expect(listEnd, barHeight + Space.s);
  });

  // Новое дерево на каждую тему: MaterialApp переходит к новой теме плавно,
  // и цвета сразу после смены — промежуточные.
  Future<void> island(WidgetTester tester, ThemeData theme) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(MaterialApp(
      theme: theme,
      home: Scaffold(extendBody: true, body: const SizedBox.expand(), bottomNavigationBar: _bar(island: true)),
    ));
  }

  Finder inBar(Type type) => find.descendant(of: find.byType(AppBottomBar), matching: find.byType(type));

  bool hasShadow(WidgetTester tester) => tester
      .widgetList<DecoratedBox>(inBar(DecoratedBox))
      .any((b) => b.decoration is BoxDecoration && ((b.decoration as BoxDecoration).boxShadow?.isNotEmpty ?? false));

  testWidgets('остров — матовое стекло: полупрозрачная подложка, размытие, без тени', (tester) async {
    for (final theme in [AppTheme.lightTheme(1.0), AppTheme.darkTheme(1.0)]) {
      await island(tester, theme);
      final color = _barMaterial(tester).color!;
      final base = theme.navigationBarTheme.backgroundColor ?? theme.colorScheme.surfaceContainer;
      expect(color.a, closeTo(base.a * AppBottomBar.glassAlpha, 0.01), reason: theme.brightness.name);
      expect(color.withValues(alpha: 1), base.withValues(alpha: 1), reason: 'цвет панели темы, только прозрачнее');
      final blur = tester.widget<BackdropFilter>(inBar(BackdropFilter));
      expect(blur.filter, ImageFilter.blur(sigmaX: AppBottomBar.glassBlur, sigmaY: AppBottomBar.glassBlur));
      // Размытие — в пределах острова, не всего экрана под панелью.
      expect(find.ancestor(of: find.byWidget(blur), matching: find.byType(ClipRRect)), findsOneWidget);
      expect(hasShadow(tester), isFalse, reason: 'тень просвечивала бы сквозь стекло');
      final shape = _barMaterial(tester).shape! as RoundedRectangleBorder;
      expect(shape.side.width, 1, reason: 'край — линия 1 dp');
    }
  });

  testWidgets('высокий контраст: подложка плотная, без размытия', (tester) async {
    await island(tester, AppTheme.lightTheme(1.0, highContrast: true));
    expect(_barMaterial(tester).color!.a, 1);
    expect(inBar(BackdropFilter), findsNothing);
    expect(hasShadow(tester), isFalse);
  });

  testWidgets('остров выше полосы во всю ширину', (tester) async {
    await island(tester, AppTheme.lightTheme(1.0));
    final islandHeight = tester.getSize(find.byWidget(_barMaterial(tester))).height;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme(1.0),
      home: Scaffold(body: const SizedBox.expand(), bottomNavigationBar: _bar()),
    ));
    final fullHeight = tester.getSize(find.byWidget(_barMaterial(tester))).height;
    // Поля по 12 сверху и снизу против 12 и 6; высоту содержимого задаёт
    // круглая кнопка в середине.
    expect(islandHeight, fullHeight + 6);
  });

  // Замечание владельца 14.12.2026: прямоугольное затемнение при нажатии не
  // подходит скруглённым кнопкам. Отклик — по форме пилюли, как у
  // NavigationBar Material 3; касание принимает вся вкладка.
  testWidgets('нажатие вкладки: затемнение — по форме пилюли, не прямоугольник', (tester) async {
    for (final isIsland in [true, false]) {
      var taps = 0;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.lightTheme(1.0),
        home: Scaffold(
          extendBody: isIsland,
          body: const SizedBox.expand(),
          bottomNavigationBar: AppBottomBar(
            selectedIndex: 0,
            onSelected: (_) => taps++,
            island: isIsland,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.mail), label: 'Почта'),
              NavigationDestination(icon: Icon(Icons.event), label: 'Календарь'),
            ],
          ),
        ),
      ));
      final why = isIsland ? 'остров' : 'во всю ширину';
      for (final (icon, label) in [(Icons.mail, 'Почта'), (Icons.event, 'Календарь')]) {
        final inkFinder = find.ancestor(of: find.text(label), matching: find.byWidgetPredicate((w) => w is InkResponse));
        final ink = tester.widget<InkResponse>(inkFinder);
        expect(ink.customBorder, isA<StadiumBorder>(), reason: why);
        expect(ink.containedInkWell, isTrue);
        expect(ink.highlightShape, BoxShape.rectangle);
        // Затемнение и волна — ровно на пилюле над подписью.
        final box = tester.renderObject<RenderBox>(inkFinder);
        final rect = ink.getRectCallback(box)!();
        final pill = _pill(icon);
        expect(box.localToGlobal(rect.topLeft) & rect.size, tester.getRect(pill), reason: '$why, $label');
        expect(rect.size, const Size(Sizes.panelPillWidth, Sizes.panelPillHeight));
        // Непрозрачной коробки над откликом нет.
        expect(
            find.descendant(of: inkFinder, matching: find.byType(DecoratedBox)), findsNothing, reason: why);
      }
      // Нажатие на подпись — затемнение на пилюле: прямоугольник пилюли,
      // обрезанный по её скруглённой форме (не прямоугольник всей вкладки).
      final label = tester.getCenter(find.text('Календарь'));
      final gesture = await tester.startGesture(label);
      await tester.pump(const Duration(milliseconds: 200));
      final inkFeatures = tester.renderObject<RenderBox>(find
          .descendant(of: find.byType(AppBottomBar), matching: find.byType(Material))
          .first);
      final pillGlobal = tester.getRect(_pill(Icons.event));
      final pill = inkFeatures.globalToLocal(pillGlobal.topLeft) & pillGlobal.size;
      expect(
        inkFeatures,
        paints
          ..something((method, args) =>
              method == #clipPath &&
              (args[0] as Path).contains(pill.center) &&
              !(args[0] as Path).contains(pill.topLeft + const Offset(1, 1)) &&
              !(args[0] as Path).contains(pill.bottomRight - const Offset(1, 1)))
          ..something((method, args) => method == #drawRect && args[0] == pill),
        reason: why,
      );
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1, reason: 'вкладку нажимают и по подписи');
    }
  });

  // 02.01.2027, владелец по ролику с вариантами меню: «Второй вариант вроде
  // неплох» — край панели над выбранной вкладкой светится, свет переезжает.
  group('свет выбранной вкладки', () {
    const icons = [Icons.mail, Icons.event, Icons.people, Icons.menu];
    Widget bar(int selected, {bool island = true, bool center = true, TextDirection dir = TextDirection.ltr, ThemeData? theme}) =>
        MaterialApp(
          theme: theme ?? AppTheme.lightTheme(1.0),
          home: Directionality(
            textDirection: dir,
            child: Scaffold(
              extendBody: true,
              body: const SizedBox.expand(),
              bottomNavigationBar: AppBottomBar(
                selectedIndex: selected,
                onSelected: (_) {},
                island: island,
                destinations: [for (final i in icons) NavigationDestination(icon: Icon(i), label: '${i.codePoint}')],
                center: center ? PanelAction(icon: Icons.edit, label: 'Написать', onPressed: () {}) : null,
              ),
            ),
          ),
        );

    /// Середина света по горизонтали на экране: края полосы у верха панели.
    double lightAt(WidgetTester tester) {
      final rim = find.byWidgetPredicate((w) => w is CustomPaint && '${w.foregroundPainter.runtimeType}' == '_TabGlow');
      final box = tester.renderObject<RenderBox>(rim);
      late Rect zone;
      expect(box, paints..something((method, args) {
        if (method != #clipRect) return false;
        zone = args[0] as Rect;
        return true;
      }));
      return box.localToGlobal(zone.center).dx;
    }

    testWidgets('над выбранной вкладкой — островом и полосой, с кнопкой в середине и без, справа налево', (tester) async {
      for (final island in [true, false]) {
        for (final center in [true, false]) {
          for (final dir in TextDirection.values) {
            for (var i = 0; i < icons.length; i++) {
              await tester.pumpWidget(const SizedBox());
              await tester.pumpWidget(bar(i, island: island, center: center, dir: dir));
              expect(lightAt(tester), closeTo(tester.getCenter(find.byIcon(icons[i])).dx, 0.5),
                  reason: 'остров $island, кнопка $center, $dir, вкладка $i');
            }
          }
        }
      }
    });

    testWidgets('сменили раздел — свет едет к новой вкладке', (tester) async {
      await tester.pumpWidget(bar(0));
      final from = lightAt(tester);
      await tester.pumpWidget(bar(3));
      await tester.pump(const Duration(milliseconds: 60));
      final middle = lightAt(tester);
      await tester.pumpAndSettle();
      final to = lightAt(tester);
      expect(middle, allOf(greaterThan(from), lessThan(to)));
      expect(to, closeTo(tester.getCenter(find.byIcon(Icons.menu)).dx, 0.5));
    });

    testWidgets('значок и подпись выбранной вкладки читаются на панели', (tester) async {
      for (final theme in [AppTheme.lightTheme(1.0), AppTheme.darkTheme(1.0), AppTheme.lightTheme(1.0, highContrast: true)]) {
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(bar(0, theme: theme));
        final text = tester.widget<Text>(find.text('${Icons.mail.codePoint}')).style!;
        expect(text.color, theme.colorScheme.primary);
        expect(text.fontWeight, FontWeight.w700, reason: 'выбор виден не только цветом');
        // Под значком — пятно света, самое плотное место.
        final bg = BarIsland.background(tester.element(find.byIcon(Icons.mail)));
        final spot = Color.alphaBlend(theme.colorScheme.primary.withValues(alpha: 0.20), bg);
        expect(AccentFit.contrast(text.color!, spot), greaterThan(4.5), reason: '${theme.brightness}');
      }
    });
  });

  testWidgets('без острова отступ списка — прежний', (tester) async {
    double? listEnd;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(builder: (context) {
          listEnd = AppBottomBar.scrollEnd(context, 96);
          return const SizedBox.expand();
        }),
        bottomNavigationBar: _bar(),
      ),
    ));
    expect(listEnd, 96);
  });

  testWidgets('во всю ширину — как раньше: от края до края, линия сверху', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.lightTheme(1.0),
      home: Scaffold(body: const SizedBox.expand(), bottomNavigationBar: _bar()),
    ));
    final material = _barMaterial(tester);
    expect(material.shape, isA<Border>());
    final box = tester.getRect(find.byWidget(material));
    expect(box.left, 0);
    expect(box.bottom, tester.getRect(find.byType(Scaffold)).bottom);
  });

  testWidgets('полоса под приложением: цвет острова, пока экран виден', (tester) async {
    const page = Color(0xFF123456);
    final nav = GlobalKey<NavigatorState>();
    final show = ValueNotifier(true);
    await tester.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: ValueListenableBuilder<bool>(
        valueListenable: show,
        builder: (_, on, _) => on ? const SystemStripColor(color: page, child: SizedBox()) : const SizedBox(),
      ),
    ));
    await tester.pump();
    expect(SystemStrip.color.value, page);

    // Экран закрыт другим (новое письмо, настройки) — полоса по теме.
    nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold()));
    await tester.pumpAndSettle();
    expect(SystemStrip.color.value, isNull);

    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(SystemStrip.color.value, page);

    // Панель убрана (письмо внутри оболочки) — полоса по теме.
    show.value = false;
    await tester.pump();
    await tester.pump();
    expect(SystemStrip.color.value, isNull);
  });
}

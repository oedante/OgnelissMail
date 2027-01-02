// lib/widgets/navigation/app_bottom_bar.dart
// Нижняя панель по образцу Ogneliss Dialer (решение владельца 08.10.2026):
// «Почта · Календарь · [Создать] · Контакты · Меню» (с 1.6.40 вместо «Ещё» —
// портрет ящика, открывает меню ящиков, папок и избранного). Плавающих кнопок нет —
// они перекрывали последнюю строку списка; главное действие раздела —
// крупная кнопка в центре панели («Написать» в почте, «Встреча» в
// календаре и т. д.).
//
// Вкладка — значок и подпись под ним. Высота определяется содержимым
// (крупный шрифт не обрезается); системный отступ снизу задаёт SafeArea
// приложения (main.dart).
//
// Выбранная вкладка — свет от верхнего края панели (02.01.2027, владелец по
// ролику с вариантами меню: «Второй вариант вроде неплох»): край над вкладкой
// светится цветом темы, под значком — мягкое пятно, значок и подпись — цветом
// темы. При смене раздела свет переезжает к новой вкладке ([_TabGlow]).
// Раньше под значком была залитая пилюля.
//
// «Остров» (13.12.2026, просьба владельца — как в Telegram): панель не от
// края до края, а скруглённая, с полями по бокам и снизу ([AppBottomBar.island]).
// Экран раздела уходит под неё (Scaffold.extendBody в MainShell): по краям
// острова видно ленту («то что за панелью видно по краям», владелец
// 13.12.2026). Чтобы последняя строка не пряталась под панелью навсегда,
// списки разделов добавляют снизу её высоту ([AppBottomBar.scrollEnd]).
//
// Стекло (13.12.2026, просьба владельца — «полупрозрачный фон как у Ogneliss
// Dialer», PanelIsland.kt): подложка острова полупрозрачная ([glassAlpha]),
// под ней — размытая лента ([glassBlur]), «матовое стекло». Тени нет: под
// полупрозрачной подложкой она просвечивала бы и делала её грязной; край —
// линия 1 dp. Высококонтрастная тема — плотная подложка без размытия: там
// граница важнее вида. Остров чуть выше полосы во всю ширину: поля сверху и
// снизу по 12, между значком и подписью 4 (как у Dialer).
//
// Отклик нажатия (14.12.2026, замечание владельца: «прямоугольное затемнение,
// что не подходит закруглённым кнопкам») — по форме пилюли 56×32, как у
// NavigationBar Material 3 ([_PillInkResponse]): нажимается вся вкладка, а
// затемнение и волна — только на пилюле вокруг значка.
//
// Сам остров — [BarIsland] (2.7.22): тем же островом владелец попросил
// сделать панель под открытым письмом и действия карточки контакта
// (15.12.2026: «Давай панель внутри письма и контакта тоже сделаем
// островом»).

import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import '../common/quick_long_press.dart';
import 'package:flutter/services.dart';

import '../../core/theme/ogneliss_look.dart';
import '../../core/theme/tokens.dart';
import '../common/ui_zoom.dart';
import '../common/adaptive_layout.dart' show Breakpoints;
import '../common/glass_surface.dart';
import '../common/text_scale_cap.dart';
import '../../core/utils/motion.dart';

/// Центральное действие панели.
class PanelAction {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  /// Удержание кнопки (1.6.47: меню «Письмо / Встреча / Задача»); получает
  /// context самой кнопки — меню показывается над ней.
  final void Function(BuildContext button)? onLongPress;

  /// Число на кнопке (2.7.18: свёрнутые письма у «Написать»); 0 — без него.
  final int badge;

  const PanelAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.onLongPress,
    this.badge = 0,
  });
}

class AppBottomBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final List<NavigationDestination> destinations;

  /// Кнопка в центре (между первой и второй половинами вкладок).
  final PanelAction? center;

  /// Долгое нажатие на вкладку (у «Почты» — выбор ящика под пальцем).
  final ValueChanged<int>? onLongPressed;

  /// Слот слева от вкладок постоянной ширины (аватар ящика — открывает
  /// меню ящиков и папок).
  final Widget? leading;

  /// Панель «островом»: скруглённая, с полями; поля прозрачные — за ними
  /// виден экран. false — панель во всю ширину, как раньше.
  final bool island;

  const AppBottomBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.destinations,
    this.center,
    this.onLongPressed,
    this.leading,
    this.island = false,
  });

  /// Поля острова: по бокам, сверху и снизу.
  static const islandMargin = EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.s);

  /// Стекло острова — общее для приложения ([GlassSurface]).
  static const glassAlpha = GlassSurface.alpha;
  static const glassBlur = GlassSurface.blur;

  /// Непрозрачность острова над письмом и редактором (2.7.22, владелец
  /// 16.12.2026: «Прозрачность нижней панели иногда не позволяет разглядеть
  /// обозначение кнопок»). Письмо и редактор — WebView, а его размыть нельзя:
  /// BackdropFilter не видит содержимого встроенного окна Android и iOS, и
  /// под островом с [glassAlpha] читались строки и картинки письма. Почти
  /// плотная подложка — остров с полями и скруглением, письмо видно рядом.
  static const glassAlphaOverWeb = GlassSurface.alphaOverWeb;

  /// Нижний отступ прокручиваемого списка корневого экрана. Под островом
  /// экран уходит под панель, и её высоту оболочка передаёт отступом снизу
  /// (MediaQuery.padding.bottom, Scaffold.extendBody): последняя строка
  /// прокручивается выше острова. Без острова — [min], как было.
  static double scrollEnd(BuildContext context, [double min = 0]) {
    final island = MediaQuery.paddingOf(context).bottom;
    return island > 0 ? math.max(min, island + Space.s) : min;
  }

  /// Снимки экранов (tool/shots, 2.6.8): тест идёт на Linux, и приложение
  /// считало себя компьютером — нижней панели телефона на снимках не было.
  /// true — вид по ширине окна, как на телефоне (и в оболочке MainShell).
  /// Только для снимков и тестов.
  static bool debugIgnoreDesktopPlatform = false;

  /// Компьютер (Windows, macOS, Linux): окно любой формы — вид по ширине,
  /// низкое окно — по высоте ([Breakpoints.low]). Не на снимках и в тестах
  /// с [debugIgnoreDesktopPlatform].
  static bool get desktopPlatform =>
      !kIsWeb && !debugIgnoreDesktopPlatform && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  /// Нижняя панель используется (телефон). На планшете и компьютере —
  /// боковая навигация, и экранам нужны свои кнопки «Создать».
  /// Телефон в альбомной ориентации ([Breakpoints.low] — по соотношению
  /// сторон, 06.12.2026): шире [Breakpoints.split] — лента и письмо рядом
  /// (просьба владельца: «слева папки и меню, а справа только прокручивание
  /// письма»), уже — вид телефона. Раньше решала высота ниже 480 точек, и
  /// один и тот же телефон при разном масштабе экрана получал то вид
  /// телефона, то вид планшета. Окно компьютера — по ширине.
  static bool inUse(BuildContext context) {
    if (desktopPlatform) return false;
    final s = MediaQuery.sizeOf(context);
    return s.width < Breakpoints.phone || (Breakpoints.low(context) && s.width < Breakpoints.split);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final half = (destinations.length / 2).ceil();
    Widget tab(int i) => Expanded(
          child: _Item(
            destination: destinations[i],
            selected: i == selectedIndex,
            labelGap: island ? Space.xs : Space.xxs,
            onTap: () {
              HapticFeedback.selectionClick();
              onSelected(i);
            },
            onLongPress: onLongPressed == null
                ? null
                : () {
                    HapticFeedback.mediumImpact();
                    onLongPressed!(i);
                  },
          ),
        );
    // Подписи вкладок растут с системным шрифтом умеренно: при ×2 пять
    // подписей не помещаются и наезжают на соседние.
    final side = island ? Space.s : 0.0;
    final content = Padding(
      // Сверху — место для значка с числом непрочитанных: раньше он
      // выходил за верх панели (замечание 09.10.2026). У острова — поровну
      // сверху и снизу (чуть выше, 13.12.2026) и поле по бокам: подписи
      // крайних вкладок не заходят на скругление.
      padding: island
          ? EdgeInsets.symmetric(horizontal: side, vertical: Space.m)
          : const EdgeInsets.only(top: Space.m, bottom: Space.s - 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (leading != null) SizedBox(width: Sizes.bottomLeadingWidth, child: leading),
          for (var i = 0; i < half; i++) tab(i),
          if (center != null) Expanded(child: _Center(action: center!)),
          for (var i = half; i < destinations.length; i++) tab(i),
        ],
      ),
    );
    // Место выбранной вкладки в ряду — долей ширины: центральная кнопка
    // занимает такое же место и в режиме выбора писем исчезает.
    final places = destinations.length + (center == null ? 0 : 1);
    final place = selectedIndex + (center != null && selectedIndex >= half ? 1 : 0);
    final start = side + (leading == null ? 0 : Sizes.bottomLeadingWidth);
    return TextScaleCap(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: (place + 0.5) / places),
        duration: Motion.ms(context, Motion.expand),
        curve: Motion.move,
        child: content,
        builder: (context, at, child) {
          _TabGlow glow({required bool rim}) => _TabGlow(
                rim: rim,
                at: at,
                places: places,
                start: start,
                end: side,
                color: scheme.primary,
                radius: island ? Radii.of(Radii.panel) : 0,
                solid: OgnelissLook.of(context).outlined,
                direction: Directionality.of(context),
              );
          final body = selectedIndex < 0 ? child! : CustomPaint(painter: glow(rim: false), child: child);
          final rim = selectedIndex < 0 ? null : glow(rim: true);
          if (island) return BarIsland(rim: rim, child: body);
          return CustomPaint(
            foregroundPainter: rim,
            child: Material(
              color: BarIsland.background(context),
              // Тонкая линия сверху — граница с лентой и в светлой, и в
              // тёмной теме (1.8.0, «воздушный» вид: 1 dp, панель плоская,
              // без тени).
              shape: Border(top: BorderSide(color: scheme.outlineVariant, width: 1)),
              child: body,
            ),
          );
        },
      ),
    );
  }
}

/// Свет выбранной вкладки: [rim] — светящийся край панели над ней (поверх
/// линии края, по её скруглению у крайних вкладок), иначе — пятно под
/// значком (внутри панели, под содержимым). Высокий контраст ([solid]) —
/// сплошная полоса без пятна и растушёвки.
class _TabGlow extends CustomPainter {
  static const _rimWidth = 3.0;
  static const _spot = 34.0;

  final bool rim;

  /// Середина вкладки — доля ширины ряда из [places] мест; ряд начинается в
  /// [start] от начала панели и кончается в [end] от её конца.
  final double at;
  final int places;
  final double start;
  final double end;
  final Color color;
  final double radius;
  final bool solid;
  final TextDirection direction;

  const _TabGlow({
    required this.rim,
    required this.at,
    required this.places,
    required this.start,
    required this.end,
    required this.color,
    required this.radius,
    required this.solid,
    required this.direction,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final row = size.width - start - end;
    final fromStart = start + row * at;
    final x = direction == TextDirection.rtl ? size.width - fromStart : fromStart;
    if (!rim) {
      if (solid) return;
      final c = Offset(x, Space.m + Sizes.panelPillHeight / 2);
      canvas.drawCircle(
        c,
        _spot,
        Paint()
          ..shader = RadialGradient(colors: [color.withValues(alpha: 0.20), color.withValues(alpha: 0)])
              .createShader(Rect.fromCircle(center: c, radius: _spot)),
      );
      return;
    }
    final width = solid ? Sizes.panelPillWidth : math.min(row / places, 2 * Sizes.panelPillWidth);
    final zone = Rect.fromLTWH(x - width / 2, -_rimWidth, width, size.height / 2);
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _rimWidth
      ..color = color;
    if (!solid) {
      final off = color.withValues(alpha: 0);
      line.shader = LinearGradient(colors: [off, color, color, off], stops: const [0, 0.3, 0.7, 1]).createShader(zone);
    }
    canvas
      ..save()
      ..clipRect(zone)
      ..drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(_rimWidth / 2),
        line,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_TabGlow old) =>
      old.at != at ||
      old.places != places ||
      old.start != start ||
      old.end != end ||
      old.color != color ||
      old.radius != radius ||
      old.solid != solid ||
      old.direction != direction;
}

/// Остров нижней панели (13.12.2026; отдельным виджетом — 2.7.22): поля
/// [AppBottomBar.islandMargin], скругление «Скругления» из «Оформления»
/// (`Radii.panel`), линия 1 dp, матовое стекло — подложка с прозрачностью
/// [AppBottomBar.glassAlpha] и размытый экран под ней
/// ([AppBottomBar.glassBlur]). Высокий контраст — плотная подложка без
/// размытия. Поля прозрачные: за ними виден экран, касание поля доходит до
/// него. Главная панель ([AppBottomBar]), панель под открытым письмом и
/// действия карточки контакта; над письмом и редактором — почти плотный
/// ([overWeb]).
class BarIsland extends StatelessWidget {
  final Widget child;

  /// Остров над WebView (письмо, редактор): почти плотный
  /// ([AppBottomBar.glassAlphaOverWeb]) — размыть встроенное окно нельзя.
  final bool overWeb;

  /// Поверх края острова — свет выбранной вкладки ([_TabGlow]).
  final CustomPainter? rim;

  const BarIsland({super.key, required this.child, this.overWeb = false, this.rim});

  /// Скругление кнопки внутри острова в [gap] точках от его края: дуги
  /// кнопки и острова — с общим центром, зазор вдоль угла одинаковый.
  /// Раньше у «Отправить» был свой радиус, вдвое меньше, и углы не совпадали
  /// (замечание владельца 02.01.2027).
  static double innerRadius(double gap) => Radii.inside(Radii.panel, gap);

  /// Цвет нижней панели темы — подложка острова по умолчанию.
  static Color background(BuildContext context) {
    final theme = Theme.of(context);
    return theme.navigationBarTheme.backgroundColor ?? theme.colorScheme.surfaceContainer;
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: AppBottomBar.islandMargin,
        child: CustomPaint(
          foregroundPainter: rim,
          child: GlassSurface(
            color: background(context),
            radius: BorderRadius.circular(Radii.of(Radii.panel)),
            overWeb: overWeb,
            child: child,
          ),
        ),
      );
}

class _Center extends StatelessWidget {
  final PanelAction action;
  const _Center({required this.action});

  /// Плотный круг цвета темы (концепция «Малахит», 02.01.2027): главное
  /// действие экрана видно сразу и не похоже на выбранную вкладку.
  Widget _surface(BuildContext context, {required Widget child}) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.primary,
      shape: Radii.capsuleShape,
      clipBehavior: Clip.antiAlias,
      // Без тени (1.8.0, «воздушный» вид), тень — в высоком контрасте.
      elevation: OgnelissLook.of(context).outlined ? 1 : 0,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hold = action.onLongPress;
    return Semantics(
      button: true,
      label: action.label,
      value: action.badge > 0 ? '${action.badge}' : null,
      excludeSemantics: true,
      onTap: action.onPressed,
      onLongPress: hold == null ? null : () => hold(context),
      // Align с heightFactor: 1 — по высоте кнопки. Center растягивался на
      // всю доступную высоту, и панель занимала весь экран (1.4.0+22).
      child: Align(
        heightFactor: 1,
        child: Tooltip(
          message: action.label,
          // Удержание — меню над кнопкой (1.6.47); палец можно довести до
          // пункта и отпустить.
          child: Builder(builder: (button) => QuickLongPress(
          onLongPress: hold == null
              ? null
              : () {
                  HapticFeedback.mediumImpact();
                  hold(button);
                },
          tracker: HoldPointer.instance,
          child: _surface(
            context,
            child: InkWell(
              customBorder: Radii.capsuleShape,
              onTap: () {
                HapticFeedback.lightImpact();
                action.onPressed();
              },
              child: SizedBox(
                width: UiZoom.tap(context, Sizes.composeButton),
                height: UiZoom.tap(context, Sizes.composeButton),
                // Свёрнутые письма (2.7.18) — число у значка.
                child: Center(
                  child: Badge(
                    isLabelVisible: action.badge > 0,
                    label: Text('${action.badge}'),
                    child: Icon(action.icon, color: scheme.onPrimary, size: Sizes.icon),
                  ),
                ),
              ),
            ),
          ),
          )),
        ),
      ),
    );
  }
}

/// Отклик вкладки по форме пилюли — как `_IndicatorInkWell` у NavigationBar
/// Material 3: касание принимает вся вкладка (пилюля и подпись), а
/// затемнение, волна, наведение и фокус рисуются только на пилюле 56×32
/// вверху по центру.
class _PillInkResponse extends InkResponse {
  const _PillInkResponse({
    super.child,
    super.onTap,
    super.onLongPress,
    super.onSecondaryTapUp,
    required ShapeBorder shape,
  }) : super(
          containedInkWell: true,
          // Прямоугольник пилюли, обрезанный по её форме, — ровно пилюля.
          highlightShape: BoxShape.rectangle,
          customBorder: shape,
        );

  @override
  RectCallback? getRectCallback(RenderBox referenceBox) => () => Rect.fromLTWH(
        (referenceBox.size.width - Sizes.panelPillWidth) / 2,
        0,
        Sizes.panelPillWidth,
        Sizes.panelPillHeight,
      );
}

class _Item extends StatelessWidget {
  final NavigationDestination destination;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Между пилюлей и подписью: у острова 4, во всю ширину 2.
  final double labelGap;

  const _Item({
    required this.destination,
    required this.selected,
    required this.onTap,
    required this.labelGap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected ? scheme.primary : scheme.onSurfaceVariant;
    return Semantics(
      selected: selected,
      button: true,
      label: destination.label,
      excludeSemantics: true,
      // Действие — и для управления переключателем и голосом: внутри всё
      // скрыто от них, и пункт не нажимался.
      onTap: onTap,
      onLongPress: onLongPress,
      child: _PillInkResponse(
        shape: Radii.capsuleShape,
        onTap: onTap,
        onLongPress: onLongPress,
        // Правая кнопка мыши — то же, что удержание (14.11.2026).
        onSecondaryTapUp: secondaryAsHold(onLongPress),
        child: ConstrainedBox(
          // Подпись мельче — вкладка всё равно не ниже кнопки.
          constraints: BoxConstraints(minHeight: UiZoom.tap(context)),
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: Sizes.panelPillWidth,
              height: Sizes.panelPillHeight,
              child: Center(
                child: IconTheme.merge(
                  data: IconThemeData(color: fg, size: Sizes.icon),
                  child: selected ? (destination.selectedIcon ?? destination.icon) : destination.icon,
                ),
              ),
            ),
            SizedBox(height: labelGap),
            // Крупный или широкий шрифт (свой файл шрифта): подпись мельче, а
            // не «Календ…» (проверка экранов 26.12.2026).
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.xxs),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  destination.label,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        )),
      ),
    );
  }
}

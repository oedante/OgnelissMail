// lib/widgets/navigation/app_bottom_bar.dart
// Нижняя панель по образцу Ogneliss Dialer (решение владельца 08.10.2026):
// «Почта · Календарь · [Создать] · Контакты · Меню» (с 1.6.40 вместо «Ещё» —
// портрет ящика, открывает меню ящиков, папок и избранного). Плавающих кнопок нет —
// они перекрывали последнюю строку списка; главное действие раздела —
// крупная кнопка в центре панели («Написать» в почте, «Встреча» в
// календаре и т. д.).
//
// Вкладка — пилюля 56×32 со значком, под ней подпись. Высота определяется
// содержимым (крупный шрифт не обрезается); системный отступ снизу задаёт
// SafeArea приложения (main.dart).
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
// что не подходит закруглённым кнопкам») — по форме пилюли, как у
// NavigationBar Material 3 ([_PillInkResponse]): нажимается вся вкладка, а
// затемнение и волна — только на пилюле. Заливка выбранной пилюли — через
// Ink: на слое Material, и отклик виден поверх неё.
//
// Сам остров — [BarIsland] (2.7.22): тем же островом владелец попросил
// сделать панель под открытым письмом и действия карточки контакта
// (15.12.2026: «Давай панель внутри письма и контакта тоже сделаем
// островом»).

import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';
import '../common/quick_long_press.dart';
import 'package:flutter/services.dart';

import '../../core/theme/ogneliss_look.dart';
import '../../core/theme/tokens.dart';
import '../../features/mail/providers/account_look.dart' show BarLook;
import '../common/adaptive_layout.dart' show Breakpoints;
import '../common/text_scale_cap.dart';
import '../../core/platform/reduce_transparency.dart';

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

  /// Окраска цветом ящика (в почте одного ящика, 1.6.2): фон, полоса,
  /// градиент или заливка — по стилю из «Цвета аккаунта».
  final BarLook? look;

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
    this.look,
    this.island = false,
  });

  /// Поля острова: по бокам, сверху и снизу.
  static const islandMargin = EdgeInsets.fromLTRB(Space.m, Space.xs, Space.m, Space.s);

  /// Высота острова с полями, без системного отступа снизу: строка поверх
  /// экранов ([UndoNoticeHost]) встаёт над ним. Подпись — labelMedium с
  /// ограничением крупного шрифта ([TextScaleCap]).
  static double islandHeight(BuildContext context) {
    final label = Theme.of(context).textTheme.labelMedium;
    final line = (label?.fontSize ?? 12) * (label?.height ?? 1.34);
    final scaled = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: TextScaleLimits.chrome).scale(line);
    return islandMargin.vertical + Space.m * 2 + Sizes.panelPillHeight + Space.xs + scaled;
  }

  /// Непрозрачность подложки острова (Dialer: GLASS_ALPHA): сквозь неё видна
  /// размытая лента.
  static const glassAlpha = 0.72;

  /// Размытие ленты под островом. Dialer — радиус 24 dp; у Android радиус
  /// переводится в сигму как 0,577 × радиус + 0,5 — около 14.
  static const glassBlur = 14.0;

  /// Непрозрачность острова над письмом и редактором (2.7.22, владелец
  /// 16.12.2026: «Прозрачность нижней панели иногда не позволяет разглядеть
  /// обозначение кнопок»). Письмо и редактор — WebView, а его размыть нельзя:
  /// BackdropFilter не видит содержимого встроенного окна Android и iOS, и
  /// под островом с [glassAlpha] читались строки и картинки письма. Почти
  /// плотная подложка — остров с полями и скруглением, письмо видно рядом.
  static const glassAlphaOverWeb = 0.94;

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
    final look = this.look;
    final bg = look?.background ?? theme.navigationBarTheme.backgroundColor ?? scheme.surfaceContainer;
    // Заливка: текст и значки — белые или чёрные по яркости цвета ящика.
    final fg = look?.foreground;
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
    Widget content = Padding(
      // Сверху — место для значка с числом непрочитанных: раньше он
      // выходил за верх панели (замечание 09.10.2026). У острова — поровну
      // сверху и снизу (чуть выше, 13.12.2026) и поле по бокам: подписи
      // крайних вкладок не заходят на скругление.
      padding: island
          ? const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.m)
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
    if (fg != null) {
      content = Theme(
        data: theme.copyWith(
          colorScheme: scheme.copyWith(
            onSurface: fg,
            onSurfaceVariant: fg.withValues(alpha: 0.8),
            secondaryContainer: fg.withValues(alpha: 0.18),
            onSecondaryContainer: fg,
          ),
        ),
        child: content,
      );
    }
    // Градиент — через Ink: рисуется на слое Material, отклик касания
    // остаётся виден поверх него.
    if (look?.gradient case final g?) {
      content = Ink(decoration: BoxDecoration(gradient: g), child: content);
    }
    if (island) return TextScaleCap(child: BarIsland(color: bg, child: content));
    return TextScaleCap(
      child: Material(
        color: bg,
        // Тонкая линия сверху — граница с лентой и в светлой, и в тёмной
        // теме (1.8.0, «воздушный» вид: 1 dp, панель плоская, без тени);
        // у стиля «Полоса» — полоса цвета ящика.
        shape: look?.shape ?? Border(top: BorderSide(color: scheme.outlineVariant, width: 1)),
        child: content,
      ),
    );
  }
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

  /// Подложка; null — цвет нижней панели темы ([background]).
  final Color? color;

  /// Остров над WebView (письмо, редактор): почти плотный
  /// ([AppBottomBar.glassAlphaOverWeb]) — размыть встроенное окно нельзя.
  final bool overWeb;

  const BarIsland({super.key, required this.child, this.color, this.overWeb = false});

  /// Цвет нижней панели темы — подложка острова по умолчанию.
  static Color background(BuildContext context) {
    final theme = Theme.of(context);
    return theme.navigationBarTheme.backgroundColor ?? theme.colorScheme.surfaceContainer;
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: ReduceTransparency.on,
        builder: (context, solid, _) => _build(context, solid: solid),
      );

  Widget _build(BuildContext context, {required bool solid}) {
    final bg = color ?? background(context);
    final radius = BorderRadius.circular(Radii.of(Radii.panel));
    final glass = !solid && !OgnelissLook.of(context).outlined;
    Widget body = Material(
      color: glass
          ? bg.withValues(alpha: bg.a * (overWeb ? AppBottomBar.glassAlphaOverWeb : AppBottomBar.glassAlpha))
          : bg,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
    if (glass) {
      // Размытие — только в пределах острова: BackdropFilter размывает всё
      // под собой до ближайшего клипа.
      body = ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: AppBottomBar.glassBlur, sigmaY: AppBottomBar.glassBlur),
          child: body,
        ),
      );
    }
    return Padding(padding: AppBottomBar.islandMargin, child: body);
  }
}

class _Center extends StatelessWidget {
  final PanelAction action;
  const _Center({required this.action});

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
          child: Material(
            color: scheme.primaryContainer,
            shape: const StadiumBorder(),
            // Без тени (1.8.0, «воздушный» вид), тень — в высоком контрасте.
            elevation: OgnelissLook.of(context).outlined ? 1 : 0,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: () {
                HapticFeedback.lightImpact();
                action.onPressed();
              },
              child: SizedBox(
                width: Sizes.composeButton,
                height: Sizes.tapTarget,
                // Свёрнутые письма (2.7.18) — число у значка.
                child: Center(
                  child: Badge(
                    isLabelVisible: action.badge > 0,
                    label: Text('${action.badge}'),
                    child: Icon(action.icon, color: scheme.onPrimaryContainer, size: Sizes.icon),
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
  }) : super(
          containedInkWell: true,
          // Прямоугольник пилюли, обрезанный по её форме, — ровно пилюля.
          highlightShape: BoxShape.rectangle,
          customBorder: const StadiumBorder(),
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
    final fg = selected ? scheme.onSecondaryContainer : scheme.onSurfaceVariant;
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
        onTap: onTap,
        onLongPress: onLongPress,
        // Правая кнопка мыши — то же, что удержание (14.11.2026).
        onSecondaryTapUp: secondaryAsHold(onLongPress),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Прозрачный цвет — тот же оттенок с нулевой прозрачностью:
            // переход без серого промежуточного цвета.
            TweenAnimationBuilder<Color?>(
              tween: ColorTween(
                end: selected ? scheme.secondaryContainer : scheme.secondaryContainer.withValues(alpha: 0),
              ),
              duration: const Duration(milliseconds: 180),
              curve: Curves.easeOut,
              builder: (context, color, child) => Ink(
                width: Sizes.panelPillWidth,
                height: Sizes.panelPillHeight,
                decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
                child: child,
              ),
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
                    color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

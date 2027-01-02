// lib/features/settings/widgets/settings_spot.dart
// Переход прямо к строке настройки (02.01.2027, «Настройки «Малахит»»,
// раздел 4): поиск открывал экран, а нужную строку на длинной странице
// человек искал сам. Теперь страница прокручивается к строке, ставит на неё
// фокус и коротко подсвечивает.
//
// Строка задана ключом перевода её названия — он один на всех языках и не
// меняется вместе с текстом. Размечать сотни строк не нужно: страница ищет
// у себя текст с этим названием.

import 'package:flutter/rendering.dart' show FocusSemanticEvent;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/tokens.dart';
import '../../../core/utils/motion.dart';
import '../../../l10n/app_localizations.dart';

abstract final class SettingsSpot {
  /// Куда перейти: путь страницы и названия строки, по порядку: первой нет на
  /// странице — показать следующую.
  static final request = ValueNotifier<({String path, List<String> titles})?>(null);

  /// Страница [route] при открытии найдёт строку с одним из названий [titles].
  static void aim(String route, List<String> titles) =>
      request.value = (path: Uri.parse(route).path, titles: titles);
}

/// Открыть страницу [route] поверх текущей и показать на ней строку с
/// названием [key] (ключ перевода).
void openSettingsAt(BuildContext context, String route, String key) {
  SettingsSpot.aim(route, [AppLocalizations.of(context).tr(key)]);
  context.push(route);
}

/// Страница настроек, которая умеет показать свою строку.
class SettingsSpotScope extends StatefulWidget {
  const SettingsSpotScope({super.key, required this.path, required this.child});

  /// Путь страницы без параметров.
  final String path;
  final Widget child;

  @override
  State<SettingsSpotScope> createState() => _SettingsSpotScopeState();
}

class _SettingsSpotScopeState extends State<SettingsSpotScope> with SingleTickerProviderStateMixin {
  late final AnimationController _glow = AnimationController(vsync: this);
  Rect? _rect;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    SettingsSpot.request.addListener(_check);
    _check();
  }

  @override
  void dispose() {
    SettingsSpot.request.removeListener(_check);
    _glow.dispose();
    super.dispose();
  }

  void _check() {
    if (_busy || SettingsSpot.request.value?.path != widget.path) return;
    _busy = true;
    SchedulerBinding.instance.addPostFrameCallback((_) => _run());
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  Future<void> _run() async {
    try {
      // Одна и та же страница бывает открыта дважды — показывает верхняя.
      if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
      final want = SettingsSpot.request.value;
      if (want == null || want.path != widget.path) return;
      SettingsSpot.request.value = null;
      final found = await _find(want.titles);
      if (found != null && mounted) await _show(found);
    } finally {
      _busy = false;
    }
  }

  /// Строка с первым из [titles], которое есть на странице. Длинный список
  /// строится по частям — листаем его, пока строка не появится.
  Future<Element?> _find(List<String> titles) async {
    for (final title in titles) {
      var extent = -1.0;
      while (true) {
        final hit = await _scan(title);
        if (hit != null || !mounted) return hit;
        // Часть страниц дочитывает данные: стала длиннее — ещё раз.
        for (var i = 0; i < 6; i++) {
          SchedulerBinding.instance.scheduleFrame();
          await SchedulerBinding.instance.endOfFrame;
        }
        final now = _list()?.position.maxScrollExtent ?? 0;
        if (now == extent) break;
        extent = now;
      }
    }
    return null;
  }

  Future<Element?> _scan(String title) async {
    for (var step = 0; step < 40; step++) {
      if (!mounted) return null;
      final hit = _look(title);
      if (hit != null) return hit;
      final position = _list()?.position;
      if (position == null || !position.hasContentDimensions || position.pixels >= position.maxScrollExtent - 1) break;
      position.jumpTo((position.pixels + position.viewportDimension * 0.8).clamp(0, position.maxScrollExtent));
      await SchedulerBinding.instance.endOfFrame;
    }
    if (mounted) _list()?.position.jumpTo(0);
    return null;
  }

  Element? _look(String title) {
    Element? hit;
    void visit(Element e) {
      if (hit != null) return;
      final w = e.widget;
      // Название экрана в шапке — не строка.
      if (w is AppBar) return;
      if (w is Text && (w.data == title || (w.data?.startsWith('$title · ') ?? false))) {
        hit = e;
        return;
      }
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return hit;
  }

  ScrollableState? _list() {
    ScrollableState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is ScrollableState) {
        final s = e.state as ScrollableState;
        if (axisDirectionToAxis(s.axisDirection) == Axis.vertical && s.position.hasPixels) {
          found = s;
          return;
        }
      }
      e.visitChildren(visit);
    }

    context.visitChildElements(visit);
    return found;
  }

  Future<void> _show(Element text) async {
    final duration = Motion.ms(context, Motion.scroll);
    await Scrollable.ensureVisible(text, alignment: 0.3, duration: duration, curve: Motion.enter);
    if (!mounted || !text.mounted) return;

    // Строка целиком, а не одна надпись.
    Element row = text;
    text.visitAncestorElements((e) {
      if (e == context) return false;
      final w = e.widget;
      if (w is ListTile || w is SwitchListTile) {
        row = e;
        return false;
      }
      return true;
    });
    final box = row.renderObject, here = context.findRenderObject();
    if (box is! RenderBox || here is! RenderBox || !box.hasSize) return;

    // Клавиатура и диктор — на той же строке.
    final focus = Focus.maybeOf(text);
    if (focus != null && focus is! FocusScopeNode && focus.canRequestFocus && !focus.skipTraversal) {
      focus.requestFocus();
    }
    box.sendSemanticsEvent(const FocusSemanticEvent());

    setState(() => _rect = MatrixUtils.transformRect(box.getTransformTo(here), Offset.zero & box.size).inflate(row == text ? Space.s : 0));
    _glow.duration = const Duration(milliseconds: Motion.spot);
    await _glow.forward(from: 0).orCancel.then((_) {}, onError: (_) {});
    if (mounted) setState(() => _rect = null);
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final rect = _rect;
    return NotificationListener<UserScrollNotification>(
      // Повели список — подсветка осталась бы на пустом месте.
      onNotification: (_) {
        if (_rect != null) setState(() => _rect = null);
        return false;
      },
      child: Stack(fit: StackFit.passthrough, children: [
        widget.child,
        if (rect != null)
          Positioned.fromRect(
            key: const ValueKey('settings_spot'),
            rect: rect,
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _glow,
                builder: (_, _) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.18 * (1 - Motion.exit.transform(_glow.value))),
                    borderRadius: Radii.smallAll,
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

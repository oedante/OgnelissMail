// lib/features/mail/widgets/feed_strips.dart
// Плашки над лентой: «Не удаётся войти», «Автоответ включён», «Запланировано»…
//
// С 26.12.2026 (решение владельца) видна одна, самая важная, остальные —
// по кнопке «+N» рядом: раньше их бывало до пяти сразу, и письма начинались
// с середины экрана. Вид у всех один ([FeedStrip]).

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/tokens.dart';
import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/ui_zoom.dart';
import '../../../widgets/ui/live_rows.dart';

/// Одна плашка: значок, текст, кнопка действия и крестик «Скрыть».
class FeedStrip extends StatelessWidget {
  final IconData icon;

  /// Цвет значка; null — акцент темы.
  final Color? iconColor;
  final String text;
  final Color? textColor;
  final int maxLines;

  /// Нужны действия человека (не удаётся войти) — цвет ошибки.
  final bool error;
  final VoidCallback? onTap;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// Действие выполняется — вместо кнопки крутится кружок.
  final bool busy;
  final VoidCallback? onClose;
  final String? closeTooltip;

  const FeedStrip({
    super.key,
    required this.icon,
    required this.text,
    this.iconColor,
    this.textColor,
    this.maxLines = 2,
    this.error = false,
    this.onTap,
    this.actionLabel,
    this.onAction,
    this.busy = false,
    this.onClose,
    this.closeTooltip,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = error ? scheme.onErrorContainer : textColor ?? AppColors.mutedText(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
      child: Material(
        color: error ? scheme.errorContainer : scheme.surfaceContainerHigh,
        borderRadius: Radii.chipAll,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap ?? onAction,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: UiZoom.tap(context)),
            child: Padding(
              padding: EdgeInsetsDirectional.only(start: Space.m, end: onClose == null ? Space.xs : 0),
              child: Row(children: [
                Icon(icon, size: Sizes.iconInline, color: error ? fg : iconColor ?? scheme.primary),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: Space.s),
                    child: Text(
                      text,
                      maxLines: maxLines,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(color: fg),
                    ),
                  ),
                ),
                if (busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: Space.l),
                    child: SizedBox.square(
                      dimension: Sizes.iconInline,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                else if (actionLabel != null)
                  // Длинная подпись или крупный шрифт — в две строки, а не
                  // за край плашки.
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: TextButton(
                      style: error ? TextButton.styleFrom(foregroundColor: fg) : null,
                      onPressed: onAction,
                      child: Text(actionLabel!, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
                    ),
                  )
                else if (onTap != null && onClose == null)
                  Icon(AppIcons.chevron_right, size: Sizes.iconInline, color: fg),
                if (onClose != null)
                  IconButton(
                    tooltip: closeTooltip ?? l10n.tr('close'),
                    icon: Icon(AppIcons.close, size: Sizes.iconInline, color: fg),
                    onPressed: onClose,
                  ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Плашки [strips] по важности: видна первая непустая, справа — «+N»;
/// раскрыто — все, под ними «Свернуть». Пустая плашка — нулевой высоты:
/// сколько их видно, решает вёрстка, без отдельных условий на каждую.
class FeedStrips extends StatefulWidget {
  final List<Widget> strips;
  const FeedStrips({super.key, required this.strips});

  @override
  State<FeedStrips> createState() => _FeedStripsState();
}

class _FeedStripsState extends State<FeedStrips> {
  bool _open = false;

  /// Какие плашки сейчас не пустые — из последней вёрстки.
  List<bool> _filled = const [];

  int get _count => _filled.where((v) => v).length;

  void _onFilled(List<bool> filled) => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() {
          _filled = filled;
          // Осталась одна — раскрывать больше нечего.
          if (_count < 2) _open = false;
        });
      });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final first = _filled.indexOf(true);
    final more = _count - 1;
    return SmoothSize(child: _StripsLayout(
      open: _open,
      rtl: Directionality.of(context) == TextDirection.rtl,
      onFilled: _onFilled,
      children: [
        for (final (i, s) in widget.strips.indexed)
          // Скрытая плашка не получает и фокус клавиатуры.
          ExcludeFocus(excluding: !_open && first >= 0 && i != first, child: s),
        if (more < 1)
          const SizedBox.shrink()
        else if (_open)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: Space.l),
            child: TextButton.icon(
              onPressed: () => setState(() => _open = false),
              icon: const Icon(AppIcons.expand_less, size: Sizes.iconInline),
              label: Text(l10n.tr('collapse')),
            ),
          )
        else
          Padding(
            padding: const EdgeInsetsDirectional.only(top: Space.s, end: Space.l),
            child: Tooltip(
              message: l10n.tr('moreN').replaceAll('{n}', '$more'),
              child: Material(
                color: Theme.of(context).colorScheme.surfaceContainerHigh,
                borderRadius: Radii.chipAll,
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: const ValueKey('feed_strips_more'),
                  onTap: () => setState(() => _open = true),
                  child: SizedBox(
                    width: UiZoom.tap(context),
                    child: Center(
                      child: Text('+$more',
                          semanticsLabel: l10n.tr('moreN').replaceAll('{n}', '$more'),
                          style: Theme.of(context)
                              .textTheme
                              .labelLarge
                              ?.copyWith(color: Theme.of(context).colorScheme.primary)),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    ));
  }
}

class _StripsLayout extends MultiChildRenderObjectWidget {
  final bool open;
  final bool rtl;
  final ValueChanged<List<bool>> onFilled;
  const _StripsLayout({required this.open, required this.rtl, required this.onFilled, required super.children});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderStrips(open, rtl, onFilled);

  @override
  void updateRenderObject(BuildContext context, _RenderStrips renderObject) => renderObject.update(open, rtl, onFilled);
}

class _StripData extends ContainerBoxParentData<RenderBox> {
  bool visible = false;
}

/// Последний ребёнок — кнопка «+N» или «Свернуть», остальные — плашки.
class _RenderStrips extends RenderBox
    with ContainerRenderObjectMixin<RenderBox, _StripData>, RenderBoxContainerDefaultsMixin<RenderBox, _StripData> {
  _RenderStrips(this._open, this._rtl, this._onFilled);

  bool _open;
  bool _rtl;
  ValueChanged<List<bool>> _onFilled;
  List<bool> _filled = const [];

  void update(bool open, bool rtl, ValueChanged<List<bool>> onFilled) {
    _onFilled = onFilled;
    if (open == _open && rtl == _rtl) return;
    _open = open;
    _rtl = rtl;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _StripData) child.parentData = _StripData();
  }

  @override
  void performLayout() {
    final w = constraints.maxWidth;
    final all = getChildrenAsList();
    final button = all.removeLast();
    final full = BoxConstraints.tightFor(width: w);
    final shown = <RenderBox>[];
    final filled = <bool>[];
    for (final c in all) {
      c.layout(full, parentUsesSize: true);
      final has = c.size.height > 0;
      (c.parentData! as _StripData).visible = false;
      filled.add(has);
      if (has) shown.add(c);
    }
    final buttonData = button.parentData! as _StripData;
    var y = 0.0;
    void place(RenderBox c, double x) {
      final d = c.parentData! as _StripData;
      d.visible = true;
      d.offset = Offset(x, y);
      y += c.size.height;
    }

    if (_open || shown.length < 2) {
      for (final c in shown) {
        place(c, 0);
      }
      button.layout(BoxConstraints(maxWidth: w), parentUsesSize: true);
      buttonData.visible = shown.length > 1 && button.size.width > 0;
      if (buttonData.visible) {
        buttonData.offset = Offset(_rtl ? 0 : w - button.size.width, y);
        y += button.size.height;
      }
    } else {
      final first = shown.first;
      // Кнопка — высотой с плашку, рядом с ней: поле плашки у её края
      // (Space.l) частью отходит кнопке.
      final bw = button.getMaxIntrinsicWidth(double.infinity);
      final take = bw > 0 ? bw - (Space.l - Space.s) : 0.0;
      if (take > 0) first.layout(BoxConstraints.tightFor(width: w - take), parentUsesSize: true);
      button.layout(BoxConstraints.tightFor(width: bw, height: first.size.height), parentUsesSize: true);
      buttonData.visible = bw > 0;
      buttonData.offset = Offset(_rtl ? 0 : w - bw, 0);
      place(first, _rtl ? take : 0);
    }
    size = constraints.constrain(Size(w, y));
    if (filled.length != _filled.length || [for (var i = 0; i < filled.length; i++) filled[i] != _filled[i]].contains(true)) {
      _filled = filled;
      _onFilled(filled);
    }
  }

  Iterable<RenderBox> get _visible => getChildrenAsList().where((c) => (c.parentData! as _StripData).visible);

  @override
  void paint(PaintingContext context, Offset offset) {
    for (final c in _visible) {
      context.paintChild(c, offset + (c.parentData! as _StripData).offset);
    }
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    for (final c in _visible.toList().reversed) {
      final hit = result.addWithPaintOffset(
        offset: (c.parentData! as _StripData).offset,
        position: position,
        hitTest: (r, p) => c.hitTest(r, position: p),
      );
      if (hit) return true;
    }
    return false;
  }

  /// Экранный диктор читает только то, что видно.
  @override
  void visitChildrenForSemantics(RenderObjectVisitor visitor) => _visible.forEach(visitor);
}

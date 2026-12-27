// lib/widgets/common/bottom_notices.dart
// Все всплывающие строки — внизу и в одном виде (27.12.2026, замечание
// владельца: «Часть уведомлений сверху, а часть снизу. Лучше показывать все в
// одном стиле снизу»). Раньше «Вернуть» и отсчёт отправки были внизу, а
// ошибки и сведения — плашкой под строкой состояния, поверх шапки.
//
// Строка встаёт над тем, что занимает низ экрана: островом разделов, кнопками
// под письмом, строкой ответа, клавиатурой, отсчётом отправки. Чтобы панель
// учитывалась, её оборачивают в [BottomObstacle].

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import 'inline_notice.dart';
import 'undo_manager.dart';
import 'undo_strip.dart';

/// Панель у нижнего края: всплывающие строки встают над ней, а не поверх.
class BottomObstacle extends SingleChildRenderObjectWidget {
  const BottomObstacle({super.key, required Widget super.child});

  static final _boxes = <_ObstacleBox>{};

  /// Панель появилась, исчезла или сменила высоту.
  static final _changed = ValueNotifier<int>(0);
  static bool _notifying = false;

  static void _notify() {
    // Раскладка ещё идёт — пересчитать место строки после кадра.
    if (_notifying) return;
    _notifying = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _notifying = false;
      _changed.value++;
    });
  }

  /// Насколько выше нижнего края [host] заканчиваются видимые панели.
  static double heightAbove(RenderBox host) {
    var lift = 0.0;
    for (final b in _boxes) {
      if (!b.attached || !b.hasSize || b.size.height < 1 || !b.shown) continue;
      final top = host.globalToLocal(b.localToGlobal(Offset.zero)).dy;
      final h = host.size.height - top;
      // Уехавшая за край или растянутая на весь экран — не помеха.
      if (h.isFinite && h < 600) lift = math.max(lift, h);
    }
    return lift;
  }

  // Экран под другим экраном не рисуется (TickerMode выключен) — его панели
  // не считаются.
  @override
  RenderObject createRenderObject(BuildContext context) => _ObstacleBox(TickerMode.valuesOf(context).enabled);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _ObstacleBox).shown = TickerMode.valuesOf(context).enabled;
}

class _ObstacleBox extends RenderProxyBox {
  _ObstacleBox(this._shown);

  bool _shown;
  bool get shown => _shown;
  set shown(bool v) {
    if (v == _shown) return;
    _shown = v;
    BottomObstacle._notify();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    BottomObstacle._boxes.add(this);
  }

  @override
  void detach() {
    BottomObstacle._boxes.remove(this);
    BottomObstacle._notify();
    super.detach();
  }

  Size? _last;

  @override
  void performLayout() {
    super.performLayout();
    if (_last == size) return;
    _last = size;
    BottomObstacle._notify();
  }
}

/// Место всплывающих строк над всеми экранами: ошибки и сведения
/// ([appNotice]), под ними — «Задача удалена · Вернуть» ([undoNotice]).
class BottomNoticeHost extends StatefulWidget {
  const BottomNoticeHost({super.key});

  @override
  State<BottomNoticeHost> createState() => _BottomNoticeHostState();
}

class _BottomNoticeHostState extends State<BottomNoticeHost> {
  late final Listenable _source = Listenable.merge([appNotice, undoNotice, BottomObstacle._changed]);
  double _lift = 0;

  bool get _visible => appNotice.value != null || undoNotice.value != null;

  @override
  void initState() {
    super.initState();
    _source.addListener(_update);
  }

  @override
  void dispose() {
    _source.removeListener(_update);
    super.dispose();
  }

  void _update() {
    if (mounted) setState(_measure);
  }

  void _measure() {
    // Уходящая строка остаётся на своём месте.
    if (!_visible) return;
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) _lift = BottomObstacle.heightAbove(box);
  }

  /// После кадра панели могли сдвинуться (клавиатура, новый экран).
  void _recheck(Duration _) {
    if (!mounted || !_visible) return;
    final before = _lift;
    _measure();
    if ((before - _lift).abs() > 0.5) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    if (_visible) WidgetsBinding.instance.addPostFrameCallback(_recheck);
    final edge = math.max(media.viewInsets.bottom, media.viewPadding.bottom);
    final notice = appNotice.value;
    final undo = undoNotice.value;
    return Padding(
      padding: EdgeInsets.only(bottom: math.max(edge, _lift) + Space.s),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          // На планшете и компьютере — не во всю ширину окна.
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            FloatingStripSwitcher(child: notice == null ? null : _NoticeBar(key: ValueKey(notice.id), notice: notice)),
            FloatingStripSwitcher(
              child: undo == null
                  ? null
                  : UndoBar(
                      key: ObjectKey(undo),
                      text: undo.text,
                      deadline: undo.deadline,
                      total: EmailUndoManager.delay,
                      onUndo: () {
                        hideUndoNotice();
                        unawaited(HapticFeedback.selectionClick());
                        undo.onUndo();
                      },
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Ошибка или сведения: значок, текст, кнопка. Убирается нажатием или
/// движением вниз; у ошибки, которая видна дольше, — ещё и крестик.
class _NoticeBar extends StatelessWidget {
  final AppNotice notice;
  const _NoticeBar({super.key, required this.notice});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final error = notice.kind == AppNoticeKind.error;
    final fg = error ? scheme.onErrorContainer : scheme.onSurface;
    return GestureDetector(
      onVerticalDragEnd: (d) {
        if ((d.primaryVelocity ?? 0) > 100) hideInlineNotice();
      },
      child: FloatingStripSurface(
        color: error ? scheme.errorContainer : null,
        child: InkWell(
          onTap: hideInlineNotice,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Row(children: [
              SizedBox.square(
                dimension: Sizes.icon,
                child: Icon(error ? AppIcons.error : AppIcons.info, size: 20, color: error ? fg : scheme.primary),
              ),
              const SizedBox(width: Space.m),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: Space.s),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(notice.text,
                        maxLines: 4,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(color: fg)),
                  ),
                ),
              ),
              if (notice.actionLabel != null)
                TextButton(
                  onPressed: () {
                    final act = notice.onAction;
                    hideInlineNotice();
                    act?.call();
                  },
                  child: Text(notice.actionLabel!),
                ),
              if (error)
                IconButton(
                  // Строка — над навигатором, слоя для подсказки там нет:
                  // название кнопки — только для экранного чтения.
                  icon: Icon(AppIcons.close,
                      size: 20, color: fg, semanticLabel: MaterialLocalizations.of(context).closeButtonTooltip),
                  onPressed: hideInlineNotice,
                )
              else
                const SizedBox(width: Space.m),
            ]),
          ),
        ),
      ),
    );
  }
}

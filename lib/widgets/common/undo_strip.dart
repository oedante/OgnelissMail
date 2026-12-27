// lib/widgets/common/undo_strip.dart
// «Письмо удалено · Вернуть» (1.6.49+95, как «Чат удалён · Отмена» в
// Telegram): пока удаление или перенос ждут выполнения (7 секунд), их можно
// отменить. Раньше «Отменить» была в плашке, а плашки в приложении скрыты —
// вернуть письмо было нельзя.
//
// С 1.7.2+106 строка — поверх ленты внизу, над нижней панелью (замечание
// владельца 24.10.2026: строка вставлялась над лентой, и при её появлении и
// исчезновении вся лента вздрагивала). Под большим пальцем, как в Telegram и
// Nine; ленту не сдвигает.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import '../../l10n/app_localizations.dart';
import '../navigation/app_bottom_bar.dart';
import 'undo_manager.dart';

/// Подложка строки поверх ленты: непрозрачная (письма под ней не
/// просвечивают), спокойного оттенка акцента, с лёгкой тенью.
class FloatingStripSurface extends StatelessWidget {
  final Widget child;
  const FloatingStripSurface({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(Space.l, Space.s, Space.l, 0),
      child: Material(
        color: Color.alphaBlend(scheme.primary.withValues(alpha: 0.10), scheme.surfaceContainerHigh),
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: 0.35),
        borderRadius: Radii.chipAll,
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: const EdgeInsets.only(left: Space.m), child: child),
      ),
    );
  }
}

/// Появление и исчезновение строки поверх ленты: снизу вверх с
/// проявлением; при «уменьшении движения» — сразу.
class FloatingStripSwitcher extends StatelessWidget {
  final Widget? child;
  const FloatingStripSwitcher({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.of(context).disableAnimations;
    return AnimatedSwitcher(
      duration: reduce ? Duration.zero : const Duration(milliseconds: 200),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, anim) => FadeTransition(
        opacity: anim,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.6), end: Offset.zero).animate(anim),
          child: child,
        ),
      ),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.bottomCenter,
        children: [...previous, ?current],
      ),
      child: child ?? const SizedBox(key: ValueKey('none'), width: double.infinity),
    );
  }
}

/// Строка «… · Вернуть» с отсчётом: кольцо с секундами (как в Telegram),
/// текст и кнопка. Одна для писем ([UndoStrip]) и для задач и заметок
/// ([UndoNoticeHost]). Перерисовывается сама, пока видна.
class UndoBar extends StatefulWidget {
  final String text;

  /// Когда вернуть будет уже нельзя.
  final DateTime? deadline;

  /// Сколько всего было времени — для кольца.
  final Duration total;
  final VoidCallback onUndo;

  const UndoBar({super.key, required this.text, required this.deadline, required this.total, required this.onUndo});

  @override
  State<UndoBar> createState() => _UndoBarState();
}

class _UndoBarState extends State<UndoBar> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = widget.total.inMilliseconds;
    final leftMs = widget.deadline?.difference(DateTime.now()).inMilliseconds.clamp(0, total).toInt() ?? 0;
    final secs = (leftMs / 1000).ceil();
    return FloatingStripSurface(
      child: Row(children: [
        // Секунды для чтения с экрана не нужны: каждая озвучивалась бы.
        ExcludeSemantics(
          child: SizedBox.square(
            dimension: Sizes.icon,
            child: Stack(alignment: Alignment.center, children: [
              CircularProgressIndicator(
                value: total == 0 ? 0 : leftMs / total,
                strokeWidth: 2,
                color: scheme.primary,
                backgroundColor: scheme.primary.withValues(alpha: 0.15),
              ),
              Text('$secs', style: theme.textTheme.labelSmall?.copyWith(color: scheme.primary)),
            ]),
          ),
        ),
        const SizedBox(width: Space.m),
        Expanded(
          child: Semantics(
            liveRegion: true,
            child: Text(widget.text,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
          ),
        ),
        TextButton.icon(
          onPressed: widget.onUndo,
          icon: const Icon(AppIcons.undo, size: Sizes.iconInline),
          label: Text(l10n.tr('undoReturn')),
        ),
      ]),
    );
  }
}

/// «Письмо удалено · Вернуть» — пока действие ждёт выполнения.
class UndoStrip extends StatelessWidget {
  const UndoStrip({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<UndoableAction?>(
        valueListenable: EmailUndoManager.pending,
        builder: (context, action, _) => FloatingStripSwitcher(
          child: action == null
              ? null
              : UndoBar(
                  key: const ValueKey('undo'),
                  text: action.description,
                  deadline: EmailUndoManager.deadline,
                  total: EmailUndoManager.pendingFor,
                  onUndo: () {
                    if (EmailUndoManager.undoPending()) unawaited(HapticFeedback.selectionClick());
                  },
                ),
        ),
      );
}

/// Уже выполненное удаление, которое можно вернуть (задача, заметка).
class UndoNotice {
  final String text;
  final VoidCallback onUndo;
  final DateTime deadline;
  const UndoNotice(this.text, this.onUndo, this.deadline);
}

/// Текущая строка «… · Вернуть» (null — нет). Доступно откуда угодно: экран,
/// с которого удалили, мог уже закрыться.
final ValueNotifier<UndoNotice?> undoNotice = ValueNotifier<UndoNotice?>(null);
Timer? _undoNoticeTimer;

/// Показать внизу экрана «[text] · Вернуть». Новая строка сменяет прежнюю.
void showUndoNotice(String text, VoidCallback onUndo) {
  final notice = UndoNotice(text, onUndo, DateTime.now().add(EmailUndoManager.delay));
  _undoNoticeTimer?.cancel();
  undoNotice.value = notice;
  _undoNoticeTimer = Timer(notice.deadline.difference(DateTime.now()), () {
    if (undoNotice.value == notice) undoNotice.value = null;
  });
}

/// Убрать строку.
void hideUndoNotice() {
  _undoNoticeTimer?.cancel();
  undoNotice.value = null;
}

/// Место строки «… · Вернуть» над всеми экранами: внизу, над островом нижней
/// панели или клавиатурой; на планшете и компьютере — не во всю ширину.
class UndoNoticeHost extends StatelessWidget {
  const UndoNoticeHost({super.key});

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bar = AppBottomBar.inUse(context) ? AppBottomBar.islandHeight(context) : 0.0;
    final bottom = media.viewInsets.bottom > 0 ? media.viewInsets.bottom : media.viewPadding.bottom + bar;
    return Padding(
      padding: EdgeInsets.only(bottom: bottom + Space.s),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ValueListenableBuilder<UndoNotice?>(
            valueListenable: undoNotice,
            builder: (context, notice, _) => FloatingStripSwitcher(
              child: notice == null
                  ? null
                  : UndoBar(
                      key: ObjectKey(notice),
                      text: notice.text,
                      deadline: notice.deadline,
                      total: EmailUndoManager.delay,
                      onUndo: () {
                        hideUndoNotice();
                        unawaited(HapticFeedback.selectionClick());
                        notice.onUndo();
                      },
                    ),
            ),
          ),
        ),
      ),
    );
  }
}

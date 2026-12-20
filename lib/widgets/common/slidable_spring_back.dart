// lib/widgets/common/slidable_spring_back.dart
// Строка ленты с одним действием на стороне свайпа не остаётся полуоткрытой
// (1.14.0, замечание владельца 05.11.2026: «Свайпы зависают на середине. И
// так у нескольких писем.»).
//
// Почему зависали. У стороны с одним действием панель занимает 28 % ширины
// строки, а действие срабатывает, если отпустить дальше 40 %. flutter_slidable
// в обоих промежуточных случаях ОТКРЫВАЕТ панель и оставляет её открытой:
//  · отпустили между 28 % и 40 % — DismissiblePane не дотянули до порога, и он
//    вызывает openCurrentActionPane();
//  · отпустили до 28 %, но пальцем «вперёд» или дальше половины панели —
//    ActionPane открывает панель по своим порогам;
//  · протянули за порог и вернули пальцем назад — снова открытие (с 4.0.3 и в
//    5.x хуже: действие выполняется; это ловит [SafeDismissiblePane] ниже).
// Строка застывала со значком сбоку; групповое автозакрытие в ленте не было
// подключено, поэтому так оставалось сразу несколько писем.
//
// Что делает этот виджет: стоит внутри панели с одним действием и, когда палец
// отпущен и действие не сработает, возвращает строку на место. Кнопку в
// открытой панели нажимать не нужно — при одном действии весь смысл свайпа в
// том, чтобы протянуть до порога. Две кнопки (выбор действия) открываются, как
// раньше, — их закрывает SlidableAutoCloseBehavior ленты.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
// Вид последнего жеста библиотека не выносит в публичный API, а без него не
// отличить «протянул и отпустил» от «протянул и повёл назад» (SafeDismissiblePane).
// ignore: implementation_imports
import 'package:flutter_slidable/src/controller.dart' show ClosingGesture;

class SlidableSpringBack extends StatefulWidget {
  /// Порог полного свайпа (DismissiblePane.dismissThreshold): дальше него
  /// действие выполняется — строку здесь не трогаем.
  final double dismissThreshold;
  final Widget child;

  /// Где строка сейчас (доля ширины) — для выбора действия по месту, где
  /// её отпустили (2.2.0: короткий свайп — первое действие, длинный —
  /// второе). Последнее значение до конца жеста — место отпускания.
  final SwipeStage? stage;

  const SlidableSpringBack({super.key, required this.dismissThreshold, required this.child, this.stage});

  @override
  State<SlidableSpringBack> createState() => _SlidableSpringBackState();
}

class _SlidableSpringBackState extends State<SlidableSpringBack> {
  SlidableController? _controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = Slidable.of(context);
    if (identical(c, _controller)) return;
    _detach();
    _controller = c;
    // Слушатели панели (ActionPane, DismissiblePane) добавлены раньше — наш
    // вызывается после них и отменяет начатое ими открытие.
    c?.endGesture.addListener(_onEndGesture);
    c?.animation.addStatusListener(_onStatus);
    c?.animation.addListener(_onMove);
  }

  void _detach() {
    _controller?.endGesture.removeListener(_onEndGesture);
    _controller?.animation.removeStatusListener(_onStatus);
    _controller?.animation.removeListener(_onMove);
  }

  /// Где строка сейчас. DismissiblePane спрашивает confirmDismiss сразу при
  /// отпускании, до следующего кадра, — тогда здесь место отпускания.
  void _onMove() {
    final c = _controller;
    if (c != null) widget.stage?.position = c.animation.value;
  }

  @override
  void dispose() {
    _detach();
    super.dispose();
  }

  /// Палец отпущен до порога: DismissiblePane действие не выполнит (ему
  /// нужен порог), а библиотека откроет панель — возвращаем строку сразу.
  /// За порогом решает DismissiblePane: выполнить действие, увести строку или
  /// (палец шёл назад) открыть панель — последний случай ловит [_onStatus].
  void _onEndGesture() {
    final c = _controller;
    if (c == null || c.endGesture.value == null) return;
    if (springsBackAt(c.animation.value, widget.dismissThreshold)) c.close();
  }

  /// Страховка: панель всё-таки доехала до открытого положения (быстрый
  /// жест, повтор жеста библиотекой) — закрыть. Полный уход строки (1.0) —
  /// это выполнение действия, его не трогаем.
  void _onStatus(AnimationStatus status) {
    final c = _controller;
    if (c == null || status != AnimationStatus.completed) return;
    final v = c.animation.value;
    if (v > 0 && v < widget.dismissThreshold) c.close();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Положение строки для выбора действия свайпа (см. [SlidableSpringBack.stage]).
class SwipeStage {
  /// Доля ширины строки сейчас (при отпускании — место отпускания).
  double position = 0;

  /// Действие, выбранное при отпускании (для onDismissed после ухода строки).
  Object? chosen;
}

/// Вернётся ли строка на место сразу, если отпустить её в положении
/// [position] (доля ширины строки).
@visibleForTesting
bool springsBackAt(double position, double dismissThreshold) => position > 0 && position < dismissThreshold;

/// [DismissiblePane], который не выполняет действие, если строку протянули
/// за порог и повели назад (палец ещё в движении к закрытию).
///
/// flutter_slidable до 4.0.2 в этом случае открывал панель, с 4.0.3 и в 5.x
/// выполняет действие при любом жесте за порогом — человек передумал, а
/// письмо уже в архиве (2.7.7 держались за 4.0.2; с 20.12.2026 — 5.x и эта
/// обёртка, HANDOFF 4.51). Как в 4.0.2: панель открывается, а при
/// [closeOnCancel] строка возвращается на место.
class SafeDismissiblePane extends StatelessWidget {
  final VoidCallback onDismissed;
  final double dismissThreshold;
  final Duration dismissalDuration;
  final Duration resizeDuration;
  final Future<bool> Function()? confirmDismiss;
  final bool closeOnCancel;

  const SafeDismissiblePane({
    super.key,
    required this.onDismissed,
    this.dismissThreshold = 0.75,
    this.dismissalDuration = const Duration(milliseconds: 300),
    this.resizeDuration = const Duration(milliseconds: 300),
    this.confirmDismiss,
    this.closeOnCancel = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = Slidable.of(context);
    return DismissiblePane(
      onDismissed: onDismissed,
      dismissThreshold: dismissThreshold,
      dismissalDuration: dismissalDuration,
      resizeDuration: resizeDuration,
      closeOnCancel: closeOnCancel,
      // Панель спрашивает сразу при отпускании: вид жеста — этого отпускания.
      confirmDismiss: () async {
        if (c != null && c.endGesture.value is ClosingGesture) {
          unawaited(c.openCurrentActionPane());
          return false;
        }
        return confirmDismiss?.call() ?? true;
      },
    );
  }
}

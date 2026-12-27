// lib/widgets/common/clock_format_watch.dart
// Формат времени в настройках телефона сменили (24 часа ↔ 12) — приложение
// показывает время по-новому, как только пользователь к нему вернулся.
// Сам формат и откуда он известен — core/utils/clock_format.dart.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../core/utils/clock_format.dart';

class ClockFormatWatch extends StatefulWidget {
  final Widget child;

  /// Формат сменился: обновить то, что готовится заранее, — виджеты рабочего
  /// стола и тексты напоминаний.
  final VoidCallback? onChanged;

  const ClockFormatWatch({super.key, this.onChanged, required this.child});

  @override
  State<ClockFormatWatch> createState() => _ClockFormatWatchState();
}

class _ClockFormatWatchState extends State<ClockFormatWatch> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_check());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_check());
  }

  @override
  void didChangeMetrics() {
    // Окно появилось позже запуска: только теперь Flutter знает настройку.
    // На Android ответ даёт сама система — там хватает возврата в приложение.
    if (defaultTargetPlatform != TargetPlatform.android && !ClockFormat.confirmed) unawaited(_check());
  }

  Future<void> _check() async {
    final r = await ClockFormat.refresh();
    if (!r.changed || !mounted) return;
    // Время стоит на многих экранах, и ни один не подписан на эту настройку:
    // перестраиваем всё дерево. Такое бывает раз в жизни телефона.
    void visit(Element e) {
      e.markNeedsBuild();
      e.visitChildren(visit);
    }

    (context as Element).visitChildren(visit);
    // Первое известное значение — не смена: заранее готовить нечего.
    if (r.before != null) widget.onChanged?.call();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

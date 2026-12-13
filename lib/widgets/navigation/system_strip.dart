// lib/widgets/navigation/system_strip.dart
// Цвет системной полосы под приложением (жестовая полоса и кнопки навигации
// Android, полоса «Домой» iPhone). Её красит main.dart — ColoredBox вокруг
// SafeArea приложения: по умолчанию цветом нижней панели, чтобы панель и
// полоса были одним целым. Нижняя панель «островом» (13.12.2026) до края не
// доходит — под ней фон экрана, и полоса должна быть того же цвета, иначе
// внизу видна лишняя полоса другого тона.

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

abstract final class SystemStrip {
  /// Цвет полосы сейчас; null — по теме (цвет нижней панели).
  static final color = ValueNotifier<Color?>(null);
}

/// Пока виджет на экране, полоса под приложением — цвета [color]. Экран
/// закрыт другим маршрутом (новое письмо, настройки) или виджет убран —
/// полоса снова по теме.
///
/// Цвет меняется после кадра: полосу рисует предок (main.dart), и менять её
/// во время построения нельзя.
class SystemStripColor extends StatefulWidget {
  final Color color;
  final Widget child;

  const SystemStripColor({super.key, required this.color, required this.child});

  @override
  State<SystemStripColor> createState() => _SystemStripColorState();
}

class _SystemStripColorState extends State<SystemStripColor> {
  /// Кто задал цвет сейчас: снимает его только он сам.
  static _SystemStripColorState? _owner;

  /// Маршрут виден: под непрозрачным маршрутом сверху Overlay выключает
  /// TickerMode.
  bool _onstage = true;
  bool _scheduled = false;

  void _schedule() {
    if (_scheduled) return;
    _scheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted) return;
      if (_onstage) {
        _owner = this;
        SystemStrip.color.value = widget.color;
      } else if (identical(_owner, this)) {
        _owner = null;
        SystemStrip.color.value = null;
      }
    });
  }

  @override
  void dispose() {
    if (identical(_owner, this)) {
      _owner = null;
      // Во время разборки дерева предка перестраивать нельзя — после кадра,
      // если цвет никто не перехватил.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (_owner == null) SystemStrip.color.value = null;
      });
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _onstage = TickerMode.valuesOf(context).enabled;
    _schedule();
    return widget.child;
  }
}

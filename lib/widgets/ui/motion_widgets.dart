// lib/widgets/ui/motion_widgets.dart
// Общие движения интерфейса (01.01.2027): занятая кнопка, загрузка экрана и
// подсветка изменённого места. Длительности — core/utils/motion.dart.
//
// Отклик кнопок (02.01.2027, просьба владельца: «на кнопки добавим
// microinteractions»): [TickButton] — ход и итог работы на самой кнопке,
// [FillIcon] — отметка звёздочкой, [SwapIcon] и [TurnIcon] — значок с двумя
// состояниями. Каждое движение говорит, что изменилось; украшений нет.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show Clipboard, ClipboardData, HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/motion.dart';

/// Прежний значок гаснет, новый проявляется на его месте.
Widget _swap(Widget child, Animation<double> a) => FadeTransition(
      opacity: a,
      child: ScaleTransition(scale: Tween(begin: 0.8, end: 1.0).animate(a), child: child),
    );

/// Значок, который на время работы сменяется кругом ожидания на том же
/// месте и того же размера: кнопка не меняет ширину, подпись не прыгает.
class BusyIcon extends StatelessWidget {
  final bool busy;

  /// Что показано, пока ничего не выполняется. null — пусто.
  final Widget? icon;
  /// Размер места; null — как у значка в этой кнопке.
  final double? size;

  /// Цвет круга; null — из темы.
  final Color? color;

  const BusyIcon({super.key, required this.busy, this.icon, this.size, this.color});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: size ?? IconTheme.of(context).size ?? Sizes.icon,
        child: AnimatedSwitcher(
          duration: Motion.ms(context, Motion.swap),
          switchInCurve: Motion.enter,
          switchOutCurve: Motion.exit,
          transitionBuilder: _swap,
          child: busy
              ? Padding(
                  key: const ValueKey('busy'),
                  padding: const EdgeInsets.all(1),
                  child: CircularProgressIndicator(strokeWidth: 2, color: color),
                )
              : KeyedSubtree(
                  key: const ValueKey('icon'),
                  child: Center(child: icon ?? const SizedBox.shrink()),
                ),
        ),
      );
}

/// Подпись кнопки без значка: на время работы — круг посередине, а место
/// подписи остаётся, поэтому кнопка не сужается и соседние не прыгают.
class BusyLabel extends StatelessWidget {
  final bool busy;
  final Widget child;

  /// Цвет круга; null — из темы.
  final Color? color;

  const BusyLabel({super.key, required this.busy, required this.child, this.color});

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, children: [
        AnimatedOpacity(
          opacity: busy ? 0 : 1,
          // Диктор читает подпись и во время работы.
          alwaysIncludeSemantics: true,
          duration: Motion.ms(context, Motion.swap),
          curve: Motion.enter,
          child: child,
        ),
        if (busy)
          SizedBox.square(
            dimension: Sizes.iconInline,
            child: CircularProgressIndicator(strokeWidth: 2, color: color),
          ),
      ]);
}

/// Загрузка экрана или списка: круг проявляется, только если ждать пришлось
/// заметно, — быстрая загрузка проходит без мелькания.
class LoadingCenter extends StatelessWidget {
  const LoadingCenter({super.key});

  /// Сколько ждать до появления, мс (не движение — от скорости не зависит).
  static const _wait = 200;

  @override
  Widget build(BuildContext context) => Center(
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: const Duration(milliseconds: _wait + Motion.swap),
          curve: const Interval(_wait / (_wait + Motion.swap), 1, curve: Motion.enter),
          child: const CircularProgressIndicator(),
          builder: (_, v, child) => Opacity(opacity: v, child: child),
        ),
      );
}

/// Короткая подсветка места, которое только что изменилось: сменились
/// адресаты, вернулось письмо. Один проход к обычному фону; размеров не
/// меняет. Без анимаций её нет — само изменение видно и так.
class ChangeGlow extends StatefulWidget {
  /// Сменилось значение — подсветить. Первое показанное не подсвечивается.
  final Object? value;

  /// Подсветить сразу при появлении (возвращённое письмо).
  final bool play;

  /// Гореть, пока уезжает окно поверх, и гаснуть дольше — новое на экране, к
  /// которому ещё только вернулись (JustAddedGlow).
  final bool long;
  final BorderRadius? borderRadius;
  final Widget child;

  const ChangeGlow(
      {super.key, this.value, this.play = false, this.long = false, this.borderRadius, required this.child});

  @override
  State<ChangeGlow> createState() => _ChangeGlowState();
}

class _ChangeGlowState extends State<ChangeGlow> with SingleTickerProviderStateMixin {
  /// Заводится при первой подсветке: в ленте такие обёртки — у каждой строки.
  AnimationController? _glow;
  bool _played = false;

  void _run() {
    if (Motion.off(context)) return;
    (_glow ??= AnimationController(vsync: this))
      ..duration = Motion.time(widget.long ? Motion.screenBack + Motion.spot : Motion.glow)
      ..forward(from: 0).ignore();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_played) return;
    _played = true;
    if (widget.play) _run();
  }

  @override
  void didUpdateWidget(ChangeGlow old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) setState(_run);
  }

  @override
  void dispose() {
    _glow?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    final glow = _glow ?? kAlwaysCompleteAnimation;
    const wait = Motion.screenBack / (Motion.screenBack + Motion.spot);
    final fade = widget.long ? const Interval(wait, 1, curve: Motion.enter) : Motion.enter;
    return AnimatedBuilder(
      animation: glow,
      child: widget.child,
      // Поверх содержимого и прозрачно: у строк ленты свой непрозрачный фон.
      builder: (_, child) => DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.18 * (1 - fade.transform(glow.value))),
          borderRadius: widget.borderRadius,
        ),
        child: child,
      ),
    );
  }
}

/// Круг ожидания в строке (справа, на месте значка или переключателя):
/// проявляется, а не выскакивает.
class BusyDot extends StatelessWidget {
  final double size;
  const BusyDot({super.key, this.size = 20});

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: Motion.ms(context, Motion.swap),
        curve: Motion.enter,
        builder: (_, v, child) => Opacity(opacity: v, child: child),
        child: SizedBox.square(dimension: size, child: const CircularProgressIndicator(strokeWidth: 2)),
      );
}

/// Значок с двумя состояниями (глаз у пароля, колокольчик папки, лупа и
/// крестик): при смене один мягко заменяет другой.
class SwapIcon extends StatelessWidget {
  final IconData icon;
  final double? size;
  final double? fill;
  final Color? color;

  const SwapIcon(this.icon, {super.key, this.size, this.fill, this.color});

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: Motion.ms(context, Motion.swap),
        switchInCurve: Motion.enter,
        switchOutCurve: Motion.exit,
        transitionBuilder: _swap,
        child: Icon(icon, key: ValueKey(icon), size: size, fill: fill, color: color),
      );
}

/// Содержимое на том же месте сменилось ([value] стал другим) — новое
/// проявляется: поиск вместо названия, отметка вместо портрета, другая запись
/// в правой части широкого окна. Первое показанное стоит сразу.
class FadeOnChange extends StatefulWidget {
  final Object? value;

  /// Чуть вырастает, проявляясь: для маленького — отметки, значка.
  final bool grow;
  final Widget child;
  const FadeOnChange({super.key, required this.value, this.grow = false, required this.child});

  @override
  State<FadeOnChange> createState() => _FadeOnChangeState();
}

class _FadeOnChangeState extends State<FadeOnChange> with SingleTickerProviderStateMixin {
  /// Заводится при первой смене: в ленте такие обёртки — у каждой строки.
  AnimationController? _c;

  @override
  void didUpdateWidget(FadeOnChange old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value || Motion.off(context)) return;
    (_c ??= AnimationController(vsync: this))
      ..duration = Motion.time(Motion.swap)
      ..forward(from: 0).ignore();
  }

  @override
  void dispose() {
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final a = _c ?? kAlwaysCompleteAnimation;
    return FadeTransition(
      opacity: a.drive(CurveTween(curve: Motion.enter)),
      child: ScaleTransition(
        scale: a.drive(Tween(begin: widget.grow ? 0.7 : 1.0, end: 1.0).chain(CurveTween(curve: Motion.enter))),
        child: widget.child,
      ),
    );
  }
}

/// Стрелка «развернуть»: раскрыто — повёрнута вверх. [icon] смотрит вниз.
class TurnIcon extends StatelessWidget {
  final bool open;
  final IconData icon;
  final double? size;
  final Color? color;

  const TurnIcon({super.key, required this.open, this.icon = AppIcons.expand_more, this.size, this.color});

  @override
  Widget build(BuildContext context) => AnimatedRotation(
        turns: open ? 0.5 : 0,
        duration: Motion.ms(context, Motion.expand),
        curve: Motion.move,
        child: Icon(icon, size: size, color: color),
      );
}

/// Отметка значком (звёздочка): включили — наливается цветом и на мгновение
/// подрастает, сняли — просто гаснет. При появлении строки движения нет.
class FillIcon extends StatelessWidget {
  final IconData icon;
  final bool on;

  /// Цвет отмеченного и неотмеченного; null — цвет значков.
  final Color? color;
  final Color? offColor;
  final double? size;

  const FillIcon(this.icon, {super.key, required this.on, this.color, this.offColor, this.size});

  @override
  Widget build(BuildContext context) {
    final plain = IconTheme.of(context).color;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: on ? 1 : 0),
      duration: Motion.ms(context, on ? Motion.glow : Motion.swap),
      curve: Motion.enter,
      builder: (_, v, _) => Transform.scale(
        scale: on ? 1 + 0.2 * math.sin(math.pi * v) : 1,
        child: Icon(icon, size: size, fill: v, color: Color.lerp(offColor ?? plain, color ?? plain, v)),
      ),
    );
  }
}

/// Галочка, которая прорисовывается слева направо; [shown] — видимая доля.
class DrawnTick extends StatelessWidget {
  final double shown;
  final double? size;
  final Color? color;

  const DrawnTick({super.key, required this.shown, this.size, this.color});

  @override
  Widget build(BuildContext context) {
    final side = size ?? IconTheme.of(context).size ?? Sizes.icon;
    return SizedBox.square(
      dimension: side,
      child: Align(
        alignment: Alignment.centerLeft,
        child: ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: shown.clamp(0, 1),
            child: Icon(AppIcons.check, size: side, color: color),
          ),
        ),
      ),
    );
  }
}

enum _TickLook { icon, tonal, text, outlined }

/// Кнопка, которая сама показывает ход и итог: пока [onPressed] работает —
/// круг (и второе нажатие не начнёт то же ещё раз), получилось — галочка и
/// [done] вместо подписи, через полторы секунды — как было. Сообщение об
/// ошибке показывает тот, кто работу делал.
class TickButton extends StatefulWidget {
  final IconData icon;

  /// Подпись кнопки, у кнопки-значка — подсказка.
  final String label;

  /// Что говорит кнопка, когда получилось: «Скопировано». null — итог словами
  /// сообщает тот, кто работу делал.
  final String? done;

  /// true — получилось.
  final FutureOr<bool> Function() onPressed;
  final double? size;
  final Color? color;
  final _TickLook _look;

  const TickButton({
    super.key,
    required this.icon,
    required this.label,
    this.done,
    required this.onPressed,
    this.size,
    this.color,
  }) : _look = _TickLook.icon;

  /// Значок на подложке.
  const TickButton.tonal({super.key, required this.icon, required this.label, this.done, required this.onPressed})
      : _look = _TickLook.tonal,
        size = null,
        color = null;

  /// Значок и подпись: «Скопировать» в окне или на листе.
  const TickButton.text({super.key, required this.icon, required this.label, required this.done, required this.onPressed})
      : _look = _TickLook.text,
        size = 18,
        color = null;

  const TickButton.outlined({super.key, required this.icon, required this.label, required this.done, required this.onPressed})
      : _look = _TickLook.outlined,
        size = 18,
        color = null;

  /// Копирование [text] в буфер: [text] считается в момент нажатия.
  static FutureOr<bool> Function() copy(String Function() text) => () async {
        await Clipboard.setData(ClipboardData(text: text()));
        return true;
      };

  @override
  State<TickButton> createState() => _TickButtonState();
}

class _TickButtonState extends State<TickButton> {
  /// Сколько держится галочка (время показа, не движение).
  static const _hold = Duration(milliseconds: 1500);

  bool _busy = false;
  bool _done = false;
  Timer? _back;

  Future<void> _press() async {
    if (_busy) return;
    final work = widget.onPressed();
    var ok = false;
    if (work is Future<bool>) {
      setState(() => _busy = true);
      try {
        ok = await work;
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    } else {
      ok = work;
    }
    if (!mounted || !ok) return;
    HapticFeedback.selectionClick().ignore();
    _back?.cancel();
    setState(() => _done = true);
    _back = Timer(_hold, () => setState(() => _done = false));
  }

  @override
  void dispose() {
    _back?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final text = _done ? w.done ?? w.label : w.label;
    final icon = BusyIcon(
      busy: _busy,
      size: w.size,
      color: w.color,
      icon: AnimatedSwitcher(
        duration: Motion.ms(context, Motion.swap),
        switchInCurve: Motion.enter,
        switchOutCurve: Motion.exit,
        transitionBuilder: _swap,
        child: _done
            ? TweenAnimationBuilder<double>(
                key: const ValueKey('done'),
                tween: Tween(begin: 0, end: 1),
                duration: Motion.ms(context, Motion.glow),
                curve: Motion.enter,
                builder: (_, v, _) => DrawnTick(shown: v, size: w.size, color: w.color),
              )
            : Icon(w.icon, key: const ValueKey('idle'), size: w.size, color: w.color),
      ),
    );
    void press() => unawaited(_press());
    return Semantics(
      // Диктор сам говорит «Скопировано»: подпись сменилась.
      liveRegion: _done && w.done != null,
      child: switch (w._look) {
        _TickLook.icon => IconButton(tooltip: text, icon: icon, onPressed: press),
        _TickLook.tonal => IconButton.filledTonal(
            style: IconButton.styleFrom(shape: Radii.buttonShape),
            tooltip: text,
            icon: icon,
            onPressed: press,
          ),
        _TickLook.text => TextButton.icon(icon: icon, label: _label(), onPressed: press),
        _TickLook.outlined => OutlinedButton.icon(icon: icon, label: _label(), onPressed: press),
      },
    );
  }

  /// Место — по более длинной из двух подписей: кнопка не меняет ширину.
  Widget _label() => Stack(alignment: AlignmentDirectional.centerStart, children: [
        for (final (text, on) in [(widget.label, !_done), (widget.done!, _done)])
          AnimatedOpacity(
            opacity: on ? 1 : 0,
            duration: Motion.ms(context, Motion.glow),
            // Сначала гаснет прежнее слово, потом появляется новое: вместе
            // они читались кашей.
            curve: on ? const Interval(0.4, 1, curve: Motion.enter) : const Interval(0, 0.4, curve: Motion.exit),
            child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ]);
}

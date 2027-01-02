// lib/features/my_day/weather_strip.dart
// Погода в «Моём дне» одной полосой (02.01.2027, «Малахит», решение
// владельца): сразу под заголовком и датой, панорама — во всю полосу, слева
// на затемнении — температура, город, его время и что на улице. Картинка
// неподвижна и только украшает: всё сказано словами.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ogneliss_look.dart';
import '../../core/theme/tokens.dart';
import '../../core/utils/clock_format.dart';
import '../../core/utils/motion.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/weather/weather_service.dart';
import '../../widgets/common/inline_notice.dart';
import '../../widgets/common/text_scale_cap.dart';
import '../../widgets/common/work_surface.dart' show CanvasCard;
import '../../widgets/ui/app_menu_button.dart';
import '../../widgets/ui/motion_widgets.dart';
import 'weather_look.dart';
import 'weather_view.dart';

/// Город на полосе (ключ; null — свой, первый).
final weatherShownProvider = StateProvider<String?>((ref) => null);

/// Полоса погоды. Нажатие — прогноз по часам; несколько городов — стрелка или
/// смахивание по всей полосе. Город, время, температура, фон и прогноз — всегда
/// одного города. Погода выключена, запрещена или спрятана — ничего.
class WeatherStrip extends ConsumerStatefulWidget {
  /// Не выше узкой — над шкалой на телефоне, где важна высота.
  final bool low;

  /// Полоса в окне прогноза: свой выбор города, нажатие ничего не открывает,
  /// «Не показывать» на неё не действует.
  final String? place;
  final ValueChanged<String>? onPlace;
  const WeatherStrip({super.key, this.low = false, this.place, this.onPlace});

  /// Показывать ли полосу в «Моём дне».
  static bool on(WidgetRef ref) {
    final s = ref.watch(weatherSettingsProvider);
    return s.active && weatherAllowed(ref) && s.place != null && ref.watch(weatherLookProvider) != WeatherLook.hidden;
  }

  @override
  ConsumerState<WeatherStrip> createState() => _WeatherStripState();
}

class _WeatherStripState extends ConsumerState<WeatherStrip> {
  /// Пояса городов, выбранных до 2.7.2, — один раз за запуск.
  static bool _tzAsked = false;
  bool _asking = false;

  /// Прогноз старше — рядом с погодой сказано, на какой он час.
  static const _old = Duration(hours: 3);

  void _fillTimeZones(WeatherSettings s) {
    if (_tzAsked || s.places.every((p) => p.tz != null)) return;
    _tzAsked = true;
    final lang = AppLocalizations.of(context).localeCode;
    final client = ref.read(weatherHttpProvider);
    final prefs = ref.read(sharedPrefsProvider);
    unawaited(() async {
      try {
        final ends = await WeatherEndpoints.load(prefs, client);
        if (ends.geocoder.isEmpty) return;
        await ref
            .read(weatherSettingsProvider.notifier)
            .fillTimeZones((name) => WeatherApi.search(client, name, lang, url: ends.geocoder));
      } catch (_) {}
    }());
  }

  void _show(String key) {
    final own = widget.onPlace;
    own != null ? own(key) : ref.read(weatherShownProvider.notifier).state = key;
  }

  void _swipe(WeatherSettings s, String shown, double velocity) {
    if (velocity.abs() < 120) return;
    final next = (velocity < 0) == (Directionality.of(context) == TextDirection.ltr);
    final i = s.places.indexWhere((p) => p.key == shown) + (next ? 1 : -1);
    if (i < 0 || i >= s.places.length) return;
    _show(s.places[i].key);
  }

  /// «Повторить»: ответ — прогноз или та же строка «недоступен» сообщением.
  Future<void> _retry(String key) async {
    if (_asking) return;
    setState(() => _asking = true);
    WeatherForecast? f;
    try {
      ref.invalidate(weatherForProvider(key));
      f = await ref.read(weatherForProvider(key).future);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _asking = false);
    if (f == null) showInlineNotice(AppLocalizations.of(context).tr('weatherUnavailable'), log: 'погода: нет прогноза');
  }

  @override
  Widget build(BuildContext context) {
    final inSheet = widget.onPlace != null;
    final s = ref.watch(weatherSettingsProvider);
    if (inSheet ? s.place == null : !WeatherStrip.on(ref)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    // Прогнозы городов виджетов — свежими, даже если их не листали (виджет
    // берёт сохранённый прогноз).
    for (final k in s.widgetKeys) {
      ref.watch(weatherForProvider(k));
    }
    final several = s.places.length > 1;
    if (several) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fillTimeZones(s);
      });
    }
    final shown = inSheet ? widget.place : ref.watch(weatherShownProvider);
    final place = (shown == null ? null : s.byKey(shown)) ?? s.place!;
    // Прогноз — по ключу города: чужой температуры под новым названием не
    // бывает, пока грузится — прочерк.
    final async = ref.watch(weatherForProvider(place.key));
    final f = async.value;
    final failed = f == null && !async.isLoading;

    // Пояс неизвестен: у единственного города — время телефона, у одного из
    // нескольких — без времени.
    final now = DateTime.now();
    final there = cityNow(place, now);
    final otherDay = there != null && there.day != now.day;
    final clock = there == null && several
        ? ''
        : (otherDay ? ClockFormat.at('E', l10n.localeCode) : ClockFormat.time(l10n.localeCode)).format(there ?? now);
    final city = [place.name, clock].where((x) => x.isNotEmpty).join(' • ');
    final old = f?.fetchedAt != null && now.difference(f!.fetchedAt!) > _old;
    final state = [
      if (f != null) weatherStateLabel(f.now, l10n) else if (failed) l10n.tr('weatherUnavailable'),
      if (old) weatherFetchedText(f.fetchedAt!, l10n),
    ].join(' · ');
    final temp = f == null ? (failed ? '' : '—') : temperatureText(f.now.temp);

    final chosen = ref.watch(weatherLookProvider);
    final look = inSheet && chosen == WeatherLook.hidden ? WeatherLook.normal : chosen;
    final low = widget.low || look == WeatherLook.compact;
    final narrow = MediaQuery.sizeOf(context).width < 390;
    final minHeight = low ? 60.0 : (narrow ? 72.0 : 84.0);
    final pad = narrow ? Space.m : Space.l;
    final gap = narrow ? Space.s + Space.xxs : Space.l;

    // Высокий контраст — обычная карточка с рамкой, без картинки и
    // затемнения; крупный шрифт — ровный фон: полоса растёт, и текст занимает
    // её целиком.
    final contrast = OgnelissLook.of(context).outlined || MediaQuery.highContrastOf(context);
    final drop = f == null || look == WeatherLook.plain ? WeatherBackdrop.plain : WeatherBackdrop.of(f.now);
    final asset = contrast || look == WeatherLook.plain || context.textScale > 1.5 ? null : drop.asset;
    final ink = contrast ? theme.colorScheme.onSurface : Colors.white;
    final small = narrow || low;
    const digits = [FontFeature.tabularFigures()];
    final base = theme.textTheme.bodyLarge ?? const TextStyle();
    final tempStyle = base.copyWith(
        fontSize: low ? (narrow ? 27 : 29) : (narrow ? 29 : 36),
        height: 1.1,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.5,
        color: ink,
        fontFeatures: digits);
    final cityStyle = base.copyWith(
        fontSize: small ? 13 : 15, height: 1.3, fontWeight: FontWeight.w600, letterSpacing: 0, color: ink, fontFeatures: digits);
    final stateStyle = base.copyWith(
        fontSize: small ? 13 : 14, height: 1.3, fontWeight: FontWeight.w400, letterSpacing: 0, color: ink, fontFeatures: digits);

    void open() => unawaited(showWeatherSheet(context, placeKey: place.key));
    final phrase = '${l10n.tr('weather')}. ${[city.replaceAll(' • ', ', '), temp == '—' ? '' : temp, state].where((x) => x.isNotEmpty).join(', ')}';
    final shape = RoundedRectangleBorder(
      borderRadius: Radii.cardAll,
      side: contrast ? BorderSide(color: AppColors.cardEdge(context)) : BorderSide.none,
    );

    return LayoutBuilder(builder: (context, c) {
      final width = c.maxWidth;
      final trailing = several || failed ? Sizes.tapTarget : 0.0;
      final number = temp.isNotEmpty
          ? Text(temp, key: const ValueKey('weather_temp'), style: tempStyle)
          : Icon(AppIcons.cloud, size: Sizes.icon, color: ink);
      final words = Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        // Длинное название или перевод — второй строкой: полоса подрастёт, а не
        // обрежет.
        Text(city,
            key: const ValueKey('weather_city'),
            maxLines: context.textLines(2),
            overflow: TextOverflow.ellipsis,
            style: cityStyle),
        if (state.isNotEmpty)
          Text(state,
              key: const ValueKey('weather_state'),
              maxLines: context.textLines(2),
              overflow: TextOverflow.ellipsis,
              style: stateStyle),
      ]);
      // Крупный шрифт — температура над подписью: рядом им тесно.
      final text = context.textScale > 1.5
          ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [number, words])
          : Row(mainAxisSize: MainAxisSize.min, children: [number, SizedBox(width: gap), Flexible(child: words)]);

      final said = Semantics(
        button: !inSheet,
        label: phrase,
        onTap: inSheet ? null : open,
        onTapHint: inSheet ? null : l10n.tr('weatherOpenForecast'),
        child: ExcludeSemantics(
          child: Padding(
            padding: EdgeInsetsDirectional.only(start: pad, top: Space.s, bottom: Space.s, end: trailing > 0 ? 0 : pad),
            child: text,
          ),
        ),
      );

      final side = failed
          ? IconButton(
              key: const ValueKey('weather_retry'),
              tooltip: l10n.tr('retry'),
              color: ink,
              icon: BusyIcon(busy: _asking, icon: const Icon(AppIcons.refresh), color: ink),
              onPressed: () => unawaited(_retry(place.key)),
            )
          : several
              ? AppMenuButton<String>(
                  key: const ValueKey('weather_city_menu'),
                  tooltip: l10n.tr('weatherChangePlace'),
                  initialValue: place.key,
                  onSelected: _show,
                  itemBuilder: (_) => [
                    for (final p in s.places)
                      AppMenuEntry(
                        value: p.key,
                        label: p.name,
                        subtitle: p.tz == null ? null : ClockFormat.time(l10n.localeCode).format(cityNow(p) ?? now),
                      ),
                  ],
                  child: SizedBox(
                    width: Sizes.tapTarget,
                    height: math.max(Sizes.tapTarget, minHeight),
                    child: Icon(AppIcons.keyboard_arrow_down, size: Sizes.icon, color: ink),
                  ),
                )
              : null;

      final strip = Material(
        color: contrast ? CanvasCard.fill(context) : drop.color,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Stack(children: [
          if (asset != null) ...[
            // Фон — отдельным слоем: минуты меняют текст, а картинка не
            // рисуется и не читается заново.
            Positioned.fill(
              child: RepaintBoundary(
                child: AnimatedSwitcher(
                  duration: Motion.ms(context, Motion.swap),
                  layoutBuilder: (child, before) => Stack(fit: StackFit.expand, children: [...before, ?child]),
                  child: _Panorama(key: ValueKey(asset), asset: asset, width: width, low: low),
                ),
              ),
            ),
            Positioned.fill(
              child: _shade(context, width, [
                pad,
                _wide(context, temp, tempStyle, width),
                gap,
                math.max(_wide(context, city, cityStyle, width), _wide(context, state, stateStyle, width)),
                trailing > 0 ? trailing * 0.75 : Space.s,
              ]),
            ),
          ],
          Material(
            type: MaterialType.transparency,
            child: InkWell(
              excludeFromSemantics: true,
              onTap: inSheet ? null : open,
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: minHeight, minWidth: width),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: Row(mainAxisSize: MainAxisSize.min, children: [Flexible(child: said), ?side]),
                ),
              ),
            ),
          ),
        ]),
      );
      if (!several) return strip;
      return GestureDetector(
        key: const ValueKey('weather_swipe'),
        onHorizontalDragEnd: (d) => _swipe(s, place.key, d.primaryVelocity ?? 0),
        child: strip,
      );
    });
  }

  static double _wide(BuildContext context, String text, TextStyle style, double max) {
    if (text.isEmpty) return 0;
    final p = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final w = p.width;
    p.dispose();
    return math.min(w, max);
  }

  Widget _shade(BuildContext context, double width, List<double> parts) {
    final shade = WeatherShade(parts.fold(0.0, (a, b) => a + b) / width);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.centerStart,
          end: AlignmentDirectional.centerEnd,
          stops: shade.stops,
          colors: shade.colors,
        ),
      ),
    );
  }
}

class _Panorama extends StatelessWidget {
  final String asset;
  final double width;
  final bool low;
  const _Panorama({super.key, required this.asset, required this.width, required this.low});

  @override
  Widget build(BuildContext context) => Image.asset(
        asset,
        excludeFromSemantics: true,
        fit: BoxFit.cover,
        // Самое выразительное — справа; текст справа налево — картинка с другой
        // стороны. В узкой полосе остаются луна, молния и деревья, вода уходит
        // за край.
        alignment: AlignmentDirectional(1, low ? -0.35 : 0),
        matchTextDirection: true,
        // Декодируется в размер показа, а не целиком.
        cacheWidth: (width * MediaQuery.devicePixelRatioOf(context)).round().clamp(1, 1254),
        filterQuality: FilterQuality.medium,
        // Файл не прочитался — остаётся ровный фон.
        errorBuilder: (_, _, _) => const SizedBox.expand(),
      );
}

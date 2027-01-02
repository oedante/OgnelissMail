// lib/features/my_day/weather_view.dart
// Погода в «Моём дне» (1.15.1, просьба владельца 07.11.2026): карточка города —
// температура, время там и рисунок справа ([WeatherCard]), по нажатию — прогноз
// по часам, источник данных, смена города и выключение. Город — поиском (GeoNames на сервере Ogneliss), без
// местоположения телефона. Данные — services/weather/weather_service.dart.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/ogneliss_look.dart';
import '../../core/theme/tokens.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/security/managed_config.dart';
import '../../services/weather/weather_service.dart';
import '../../widgets/common/app_sheet.dart';
import '../../widgets/common/work_surface.dart' show CanvasCard;
import 'weather_art.dart';
import '../../widgets/ui/app_menu_button.dart';
import '../../core/utils/clock_format.dart';
import '../../core/utils/motion.dart';
import '../../widgets/common/text_scale_cap.dart';
import '../../widgets/ui/motion_widgets.dart';

IconData weatherIcon(WeatherKind? k, {bool night = false}) => switch (k) {
      WeatherKind.clear => night ? AppIcons.clear_night : AppIcons.clear_day,
      WeatherKind.fair || WeatherKind.partlyCloudy => night ? AppIcons.partly_cloudy_night : AppIcons.partly_cloudy_day,
      WeatherKind.cloudy => AppIcons.cloud,
      WeatherKind.fog => AppIcons.foggy,
      WeatherKind.lightRain => AppIcons.rainy_light,
      WeatherKind.rain => AppIcons.rainy,
      WeatherKind.heavyRain => AppIcons.rainy_heavy,
      WeatherKind.sleet => AppIcons.weather_mix,
      WeatherKind.snow => AppIcons.weather_snowy,
      WeatherKind.thunder => AppIcons.thunderstorm,
      null => AppIcons.cloud,
    };

String weatherLabel(WeatherKind? k, AppLocalizations l10n) => k == null
    ? ''
    : l10n.tr(switch (k) {
        WeatherKind.clear => 'weatherClear',
        WeatherKind.fair => 'weatherFair',
        WeatherKind.partlyCloudy => 'weatherPartlyCloudy',
        WeatherKind.cloudy => 'weatherCloudy',
        WeatherKind.fog => 'weatherFog',
        WeatherKind.lightRain => 'weatherLightRain',
        WeatherKind.rain => 'weatherRain',
        WeatherKind.heavyRain => 'weatherHeavyRain',
        WeatherKind.sleet => 'weatherSleet',
        WeatherKind.snow => 'weatherSnow',
        WeatherKind.thunder => 'weatherThunder',
      });

/// «+3°», «−2°», «0°» — со знаком, как в прогнозах.
String temperatureText(double t) {
  final r = t.round();
  if (r == 0) return '0°';
  return r > 0 ? '+$r°' : '−${-r}°';
}

/// Можно ли показывать погоду (не запрещена организацией).
bool weatherAllowed(WidgetRef ref) =>
    ref.watch(weatherApprovedProvider) && !ref.watch(managedPolicyProvider).blockWeather;

/// «17:22» сегодня, «6 нояб., 17:22» — в другой день.
String _when(DateTime at, AppLocalizations l10n) {
  final now = DateTime.now();
  final today = at.year == now.year && at.month == now.month && at.day == now.day;
  return today ? ClockFormat.time(l10n.localeCode).format(at) : ClockFormat.at('d MMM', l10n.localeCode).format(at);
}

/// Подпись источника со ссылкой на условия (CC BY 4.0 — «provide a link to
/// the license»; GeoNames — CC BY 4.0, ссылка на сайт).
class _SourceLink extends StatelessWidget {
  final String text;
  final String url;
  const _SourceLink(this.text, this.url);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => unawaited(launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.xs),
          child: Text(text,
              style: theme.textTheme.labelSmall?.copyWith(
                color: AppColors.mutedText(context),
                decoration: TextDecoration.underline,
                decorationColor: AppColors.mutedText(context),
              )),
        ),
      ),
    );
  }
}

/// Время в городе (2.7.2): «настенные» часы его пояса; null — пояс
/// неизвестен.
DateTime? cityNow(WeatherPlace p, [DateTime? at]) => WeatherApi.inZone(p.tz, at ?? DateTime.now());

/// «сегодня −1°…+8°» — за сутки города; пояс второго и следующих городов
/// неизвестен — чьи это сутки, не сказать, диапазона нет.
String _range(WeatherForecast f, WeatherPlace p, WeatherSettings s, AppLocalizations l10n, {bool short = false}) {
  if (p.tz == null && p.key != s.place?.key) return '';
  final min = temperatureText(f.min), max = temperatureText(f.max);
  return short ? '$min…$max' : l10n.tr('weatherTodayRange').replaceAll('{min}', min).replaceAll('{max}', max);
}

/// Подпись погоды; код незнаком — «Без описания»: пропуск не значит «ясно».
String _state(WeatherPoint p, AppLocalizations l10n) =>
    p.kind == null ? l10n.tr('weatherNoDescription') : weatherLabel(p.kind, l10n);

/// Город в карточке погоды (ключ; null — свой, первый).
final weatherShownProvider = StateProvider<String?>((ref) => null);

/// Погода в «Моём дне»: город, температура, что на улице, время там и за
/// сегодня; рисунок — в своей правой части, текст под него не заходит.
/// Несколько городов — стрелка у названия или смахивание по всей карточке.
/// Нажатие — прогноз по часам. Погода выключена или запрещена — ничего:
/// место занимает ближайшая встреча.
class WeatherCard extends ConsumerStatefulWidget {
  /// Ширина карточки: по ней — рисунок (узко или крупный шрифт — без него).
  final double width;

  /// Одной строкой — над шкалой на телефоне, где важна высота.
  final bool line;
  const WeatherCard({super.key, required this.width, this.line = false});

  /// Показывать ли погоду вообще.
  static bool on(WidgetRef ref) {
    final s = ref.watch(weatherSettingsProvider);
    return s.active && weatherAllowed(ref) && s.place != null;
  }

  @override
  ConsumerState<WeatherCard> createState() => _WeatherCardState();
}

class _WeatherCardState extends ConsumerState<WeatherCard> {
  /// Пояса городов, выбранных до 2.7.2, — один раз за запуск.
  static bool _tzAsked = false;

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

  void _swipe(WeatherSettings s, String shown, double velocity) {
    if (velocity.abs() < 120) return;
    final next = (velocity < 0) == (Directionality.of(context) == TextDirection.ltr);
    final i = s.places.indexWhere((p) => p.key == shown) + (next ? 1 : -1);
    if (i < 0 || i >= s.places.length) return;
    ref.read(weatherShownProvider.notifier).state = s.places[i].key;
  }

  @override
  Widget build(BuildContext context) {
    if (!WeatherCard.on(ref)) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final s = ref.watch(weatherSettingsProvider);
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
    final shown = ref.watch(weatherShownProvider);
    final place = (shown == null ? null : s.byKey(shown)) ?? s.place!;
    // Прогноз — по ключу города: чужой температуры под новым названием не
    // бывает, пока грузится — прочерк.
    final async = ref.watch(weatherForProvider(place.key));
    final f = async.value;
    final hm = ClockFormat.time(l10n.localeCode);
    final clock = hm.format(cityNow(place) ?? DateTime.now());
    final state = f == null
        ? (async.isLoading ? '' : l10n.tr('weatherUnavailable'))
        : _state(f.now, l10n);
    String whenLine(bool short) => [
          if (place.tz != null || !several) clock,
          if (f != null) _range(f, place, s, l10n, short: short),
        ].where((x) => x.isNotEmpty).join(' · ');
    final when = whenLine(true);
    final temp = f == null ? '—' : temperatureText(f.now.temp);
    void open() => unawaited(showWeatherSheet(context, placeKey: place.key));
    final phrase = '${l10n.tr('weather')}. ${[place.name, if (f != null) temp, state, whenLine(false)].where((x) => x.isNotEmpty).join(', ')}';
    const digits = [FontFeature.tabularFigures()];
    // Чуть подкрашена цветом темы — отличается от карточки встречи рядом.
    final fill = Color.lerp(CanvasCard.fill(context), theme.colorScheme.secondaryContainer, 0.4)!;
    final border = OgnelissLook.of(context).cardBorder ? BorderSide(color: AppColors.cardEdge(context)) : BorderSide.none;
    final shape = RoundedRectangleBorder(borderRadius: Radii.cardAll, side: border);

    if (widget.line) {
      return Semantics(
        button: true,
        label: phrase,
        excludeSemantics: true,
        onTap: open,
        child: Material(
          color: fill,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: open,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.l, vertical: Space.s),
              child: Row(children: [
                Icon(weatherIcon(f?.now.kind, night: f?.now.night ?? false), size: Sizes.icon, color: theme.colorScheme.primary),
                const SizedBox(width: Space.m),
                Text(temp, style: theme.textTheme.titleMedium?.copyWith(fontFeatures: digits)),
                const SizedBox(width: Space.s),
                Expanded(
                  child: Text([place.name, state].where((x) => x.isNotEmpty).join(' · '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    // Рисунок — не шире трети карточки; узкая карточка или крупный шрифт —
    // место отдано тексту.
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final art = widget.width < 250 || scale > 1.5 ? 0.0 : (widget.width * 0.36).clamp(84.0, 136.0);
    final city = Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(AppIcons.location_on, size: Sizes.iconInline, color: muted),
      const SizedBox(width: Space.xs),
      Flexible(
        child: Text(place.name,
            key: const ValueKey('weather_city'),
            maxLines: context.textLines(1),
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
      ),
      if (several) Icon(AppIcons.keyboard_arrow_down, size: Sizes.iconInline, color: muted),
    ]);
    // Узкая карточка: название — во всю ширину, длинное не теснится рядом с
    // рисунком.
    final roomy = widget.width >= 340;
    // Пункт меню городов — строка; один город — просто название.
    final title = several
        ? AppMenuButton<String>(
            key: const ValueKey('weather_city_menu'),
            tooltip: l10n.tr('weatherChangePlace'),
            initialValue: place.key,
            onSelected: (k) => ref.read(weatherShownProvider.notifier).state = k,
            itemBuilder: (_) => [
              for (final p in s.places)
                AppMenuEntry(
                  value: p.key,
                  label: p.name,
                  subtitle: p.tz == null ? null : hm.format(cityNow(p) ?? DateTime.now()),
                ),
            ],
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: Sizes.tapTarget),
              child: Align(widthFactor: 1, alignment: AlignmentDirectional.centerStart, child: city),
            ),
          )
        : ExcludeSemantics(child: Padding(padding: const EdgeInsets.only(top: Space.m, bottom: Space.s), child: city));
    final info = Semantics(
      button: true,
      label: phrase,
      onTap: open,
      child: ExcludeSemantics(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(temp,
              key: const ValueKey('weather_temp'),
              style: theme.textTheme.headlineLarge
                  ?.copyWith(fontSize: 40, height: 1.1, fontWeight: FontWeight.w600, fontFeatures: digits)),
          if (state.isNotEmpty)
            Text(state,
                maxLines: context.textLines(2),
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15, height: 20 / 15)),
          if (when.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: Space.xxs),
              child: Text(when,
                  maxLines: context.textLines(2),
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontSize: 13, height: 18 / 13, color: muted, fontFeatures: digits)),
            ),
        ]),
      ),
    );
    // Погода сменилась — рисунок проявляется; другой город — сразу.
    final picture = f == null || art == 0
        ? null
        : AnimatedSwitcher(
            key: ValueKey(place.key),
            duration: Motion.ms(context, Motion.press),
            child: WeatherArt(
                key: ValueKey('${f.now.symbol}|${f.now.kind}|${f.now.night}'), point: f.now, width: art),
          );
    final card = Material(
      color: fill,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.l + Space.xs, Space.xs, Space.l, Space.l),
          child: !roomy
              ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  title,
                  Row(children: [Expanded(child: info), ?picture]),
                ])
              : Row(children: [
                  Expanded(
                    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                      title,
                      info,
                    ]),
                  ),
                  ?picture,
                ]),
        ),
      ),
    );
    if (!several) return card;
    return GestureDetector(
      key: const ValueKey('weather_swipe'),
      onHorizontalDragEnd: (d) => _swipe(s, place.key, d.primaryVelocity ?? 0),
      child: card,
    );
  }
}

/// Окно погоды: сейчас, сегодня, по часам, источник; сменить город,
/// выключить. Погода не включена — сразу выбор города. [placeKey] — город,
/// который показать сверху (2.7.5: раньше — всегда первый).
Future<void> showWeatherSheet(BuildContext context, {String? placeKey}) async {
  final container = ProviderScope.containerOf(context);
  if (!container.read(weatherSettingsProvider).active) {
    await showWeatherPlacePicker(context);
    return;
  }
  await showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _WeatherSheet(initial: placeKey),
  );
}

class _WeatherSheet extends ConsumerStatefulWidget {
  final String? initial;
  const _WeatherSheet({this.initial});

  @override
  ConsumerState<_WeatherSheet> createState() => _WeatherSheetState();
}

class _WeatherSheetState extends ConsumerState<_WeatherSheet> {
  /// Город сверху (прогноз по часам); нажатие на город в списке — он.
  late String? _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final settings = ref.watch(weatherSettingsProvider);
    final place = (_selected == null ? null : settings.byKey(_selected!)) ?? settings.place;
    final async = place == null ? ref.watch(weatherProvider) : ref.watch(weatherForProvider(place.key));
    final f = async.value;
    final muted = AppColors.mutedText(context);
    // С прокруткой: несколько городов или крупный шрифт — выше экрана.
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(place == null ? l10n.tr('weather') : place.name, style: theme.textTheme.titleLarge),
        if (place != null && place.region.isNotEmpty)
          Text(place.region, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        const SizedBox(height: Space.m),
        if (f == null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.l),
            child: async.isLoading
                ? const LoadingCenter()
                : Text(l10n.tr('weatherUnavailable'), style: TextStyle(color: muted)),
          )
        else ...[
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(temperatureText(f.now.temp), style: theme.textTheme.headlineMedium),
                Text(
                  [
                    _state(f.now, l10n),
                    if (place != null) _range(f, place, settings, l10n),
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ]),
            ),
            const SizedBox(width: Space.m),
            WeatherArt(point: f.now, width: 104),
          ]),
          if (f.hours.isNotEmpty) ...[
            const SizedBox(height: Space.m),
            SizedBox(
              height: context.textExtent(44, fixed: 56),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: f.hours.length,
                separatorBuilder: (_, _) => const SizedBox(width: Space.xs),
                itemBuilder: (_, i) {
                  final h = f.hours[i];
                  // Часы — того города, чей прогноз.
                  final at = ClockFormat.time(l10n.localeCode).format((place == null ? null : cityNow(place, h.at)) ?? h.at);
                  return Semantics(
                    label: '$at, ${temperatureText(h.temp)}, ${_state(h, l10n)}',
                    excludeSemantics: true,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(at, style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                      const SizedBox(height: Space.xxs),
                      WeatherArt(point: h, width: 56),
                      const SizedBox(height: Space.xxs),
                      Text(temperatureText(h.temp), style: theme.textTheme.labelLarge),
                    ]),
                  );
                },
              ),
            ),
          ],
        ],
        // Города (2.7.2): сейчас и сегодня, «в виджетах», добавить, убрать.
        const SizedBox(height: Space.m),
        _Cities(
          selected: place?.key,
          onSelect: (k) => setState(() => _selected = k),
        ),
        const SizedBox(height: Space.s),
        if (f?.fetchedAt case final at?)
          Text(l10n.tr('weatherFetchedAt').replaceAll('{time}', _when(at, l10n)),
              style: theme.textTheme.labelSmall?.copyWith(color: muted)),
        _SourceLink(l10n.tr('weatherMetAttribution'), 'https://api.met.no/doc/License'),
        const SizedBox(height: Space.m),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              icon: const Icon(AppIcons.location_on, size: 18),
              label: Text(l10n.tr('weatherChangePlace')),
              onPressed: () {
                Navigator.of(context).pop();
                unawaited(showWeatherPlacePicker(context));
              },
            ),
          ),
          const SizedBox(width: Space.s),
          Expanded(
            child: TextButton(
              onPressed: () {
                unawaited(ref.read(weatherSettingsProvider.notifier).turnOff());
                Navigator.of(context).pop();
              },
              child: Text(l10n.tr('weatherTurnOff')),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Города в окне погоды (2.7.2): у каждого — сейчас и сегодня, «в
/// виджетах» (не больше двух) и меню «Сделать первым», «Убрать»; внизу —
/// «Добавить город» (до пяти).
class _Cities extends ConsumerWidget {
  /// Город сверху окна — строка выделена; нажатие на строку — этот город.
  final String? selected;
  final ValueChanged<String> onSelect;
  const _Cities({this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final s = ref.watch(weatherSettingsProvider);
    final n = ref.read(weatherSettingsProvider.notifier);
    final full = s.widgetKeys.length >= WeatherSettingsNotifier.maxWidget;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      for (final (i, p) in s.places.indexed)
        Builder(builder: (context) {
          final f = ref.watch(weatherForProvider(p.key)).value;
          final inWidgets = s.widgetKeys.contains(p.key);
          final time = cityNow(p);
          final isSel = p.key == selected;
          return Material(
            key: ValueKey('weather_place_${p.key}'),
            color: isSel ? theme.colorScheme.secondaryContainer.withValues(alpha: 0.6) : Colors.transparent,
            borderRadius: Radii.chipAll,
            child: InkWell(
            borderRadius: Radii.chipAll,
            onTap: () => onSelect(p.key),
            child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.xs, horizontal: Space.xs),
            child: Row(children: [
              Icon(f == null ? AppIcons.cloud : weatherIcon(f.now.kind, night: f.now.night),
                  size: 28, color: f == null ? muted : theme.colorScheme.primary),
              const SizedBox(width: Space.m),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(f == null ? p.name : '${temperatureText(f.now.temp)} · ${p.name}',
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium),
                  Text(
                    [
                      if (i > 0 && time != null) ClockFormat.time(l10n.localeCode).format(time),
                      if (f != null) ...[
                        _state(f.now, l10n),
                        _range(f, p, s, l10n),
                      ] else
                        p.region.isEmpty ? l10n.tr('weatherUnavailable') : p.region,
                    ].where((x) => x.isNotEmpty).join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ]),
              ),
              // «В виджетах» — залитой кнопкой, не в виджетах — контуром
              // (2.7.5: в монохромной теме цвет значка почти не отличался).
              if (inWidgets)
                IconButton.filledTonal(
                  style: IconButton.styleFrom(shape: Radii.buttonShape),
                  key: ValueKey('weather_widget_${p.key}'),
                  tooltip: l10n.tr('weatherInWidgets'),
                  isSelected: true,
                  icon: const Icon(AppIcons.widgets, fill: 1),
                  onPressed: () => unawaited(n.setInWidgets(p.key, false)),
                )
              else
                IconButton(
                  key: ValueKey('weather_widget_${p.key}'),
                  tooltip: l10n.tr(full ? 'weatherWidgetLimit' : 'weatherShowInWidgets'),
                  isSelected: false,
                  icon: Icon(AppIcons.widgets, fill: 0, color: muted.withValues(alpha: full ? 0.4 : 1)),
                  onPressed: full ? null : () => unawaited(n.setInWidgets(p.key, true)),
                ),
              AppMenuButton<String>(
                key: ValueKey('weather_menu_${p.key}'),
                icon: Icon(AppIcons.more_vert, color: muted),
                onSelected: (v) => unawaited(v == 'first' ? n.makeFirst(p.key) : n.removePlace(p.key)),
                itemBuilder: (_) => [
                  if (i > 0) AppMenuEntry(value: 'first', icon: AppIcons.arrow_upward, label: l10n.tr('weatherMakeFirst')),
                  AppMenuEntry(value: 'remove', icon: AppIcons.delete, label: l10n.tr('weatherRemoveSecond'), destructive: true),
                ],
              ),
            ]),
            ),
            ),
          );
        }),
      if (full)
        Text(l10n.tr('weatherWidgetLimit'), style: theme.textTheme.bodySmall?.copyWith(color: muted)),
      if (s.places.length < WeatherSettingsNotifier.maxPlaces)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('weather_add_city'),
            icon: const Icon(AppIcons.add_location_alt, size: 18),
            label: Text(l10n.tr('weatherAddCity')),
            onPressed: () {
              Navigator.of(context).pop();
              unawaited(showWeatherPlacePicker(context, add: true));
            },
          ),
        ),
    ]);
  }
}

/// Выбор города: поиск по нажатию «Найти» (как было с OpenStreetMap — не
/// подсказки на каждую букву), список найденного. [add] — ещё один город
/// (2.7.2, до пяти), иначе — свой (первый).
Future<void> showWeatherPlacePicker(BuildContext context, {bool add = false}) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PlacePicker(add: add),
    );

class _PlacePicker extends ConsumerStatefulWidget {
  final bool add;
  const _PlacePicker({this.add = false});

  @override
  ConsumerState<_PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends ConsumerState<_PlacePicker> {
  final _query = TextEditingController();
  List<WeatherPlace>? _found;
  bool _busy = false;
  bool _failed = false;
  bool _off = false;
  DateTime? _last;

  /// Найденное за время работы приложения: тот же запрос — без сети.
  static final _memo = <String, List<WeatherPlace>>{};

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final q = _query.text.trim();
    if (q.isEmpty || _busy) return;
    // Не чаще раза в секунду (бережём сервер Ogneliss).
    final last = _last;
    if (last != null && DateTime.now().difference(last) < const Duration(seconds: 1)) return;
    _last = DateTime.now();
    final lang = AppLocalizations.of(context).localeCode;
    final memoKey = '$lang\u0000${q.toLowerCase()}';
    final known = _memo[memoKey];
    if (known != null) {
      setState(() {
        _found = known;
        _failed = _off = false;
      });
      return;
    }
    setState(() {
      _busy = true;
      _failed = _off = false;
    });
    try {
      final client = ref.read(weatherHttpProvider);
      final ends = await WeatherEndpoints.load(ref.read(sharedPrefsProvider), client);
      if (ends.geocoder.isEmpty) {
        if (mounted) setState(() => _off = true);
        return;
      }
      final found = await WeatherApi.search(client, q, lang, url: ends.geocoder);
      if (_memo.length >= 30) _memo.remove(_memo.keys.first);
      _memo[memoKey] = found;
      if (!mounted) return;
      setState(() => _found = found);
    } catch (_) {
      if (!mounted) return;
      setState(() => _failed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final found = _found;
    return Padding(
      padding: EdgeInsets.fromLTRB(Space.l, 0, Space.l, Space.l + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(l10n.tr('weatherSearchTitle'), style: theme.textTheme.titleLarge),
        const SizedBox(height: Space.xs),
        Text(l10n.tr('weatherSearchNote'), style: theme.textTheme.bodySmall?.copyWith(color: muted)),
        const SizedBox(height: Space.m),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _query,
              autofocus: true,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => unawaited(_search()),
              decoration: InputDecoration(hintText: l10n.tr('weatherSearchHint'), isDense: true),
            ),
          ),
          const SizedBox(width: Space.s),
          FilledButton(
            onPressed: _busy ? null : () => unawaited(_search()),
            child: BusyLabel(busy: _busy, child: Text(l10n.tr('weatherSearch'))),
          ),
        ]),
        if (_off)
          Padding(
            padding: const EdgeInsets.only(top: Space.m),
            child: Text(l10n.tr('weatherSearchOff'), style: TextStyle(color: muted)),
          )
        else if (_failed)
          Padding(
            padding: const EdgeInsets.only(top: Space.m),
            child: Text(l10n.tr('weatherSearchFailed'), style: TextStyle(color: AppColors.errorText(context))),
          )
        else if (found != null && found.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: Space.m),
            child: Text(l10n.tr('weatherNotFound'), style: TextStyle(color: muted)),
          )
        else if (found != null)
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final p in found)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(AppIcons.location_on),
                    title: Text(p.name),
                    subtitle: p.region.isEmpty ? null : Text(p.region),
                    onTap: () async {
                      final n = ref.read(weatherSettingsProvider.notifier);
                      if (widget.add) {
                        await n.addPlace(p);
                      } else {
                        await n.setPlace(p);
                      }
                      if (context.mounted) Navigator.of(context).pop();
                    },
                  ),
              ],
            ),
          ),
        const SizedBox(height: Space.s),
        _SourceLink(l10n.tr('weatherCitiesAttribution'), 'https://www.geonames.org/'),
      ]),
    );
  }
}

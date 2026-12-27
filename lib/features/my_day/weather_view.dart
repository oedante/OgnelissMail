// lib/features/my_day/weather_view.dart
// Погода в «Моём дне» (1.15.1, просьба владельца 07.11.2026): значок и
// температура в карточке «Сейчас», по нажатию — прогноз по часам, источник
// данных, смена города и выключение. Город — поиском (GeoNames на сервере Ogneliss), без
// местоположения телефона. Данные — services/weather/weather_service.dart.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/security/managed_config.dart';
import '../../services/weather/weather_service.dart';
import '../../widgets/common/app_sheet.dart';
import '../settings/providers/settings_provider.dart';
import 'flip_clock.dart';
import 'weather_scene.dart' show nowCardPlaceProvider, nowCardSwipeProvider;
import '../../widgets/ui/app_menu_button.dart';
import '../../core/utils/clock_format.dart';
import '../../core/utils/motion.dart';
import '../../widgets/common/text_scale_cap.dart';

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
DateTime? cityNow(WeatherPlace p, [DateTime? at]) {
  final zone = p.tz;
  if (zone == null) return null;
  try {
    if (tz.timeZoneDatabase.locations.isEmpty) tzdata.initializeTimeZones();
    final t = tz.TZDateTime.from(at ?? DateTime.now(), tz.getLocation(zone));
    return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
  } catch (_) {
    return null;
  }
}

/// Разница с часами телефона: «+2:00», «−1:30», '' — то же время.
String cityShift(WeatherPlace p, [DateTime? at]) {
  final now = at ?? DateTime.now();
  final there = cityNow(p, now);
  if (there == null) return '';
  final local = DateTime(now.year, now.month, now.day, now.hour, now.minute, now.second);
  final m = (there.difference(local).inSeconds / 60).round();
  if (m == 0) return '';
  final a = m.abs();
  return '${m > 0 ? '+' : '−'}${a ~/ 60}:${(a % 60).toString().padLeft(2, '0')}';
}

/// Значок, температура и город для карточки «Сейчас» (2.7.2, просьба
/// пользователей 23.11.2026: «название города у значка погоды»). [placeKey]
/// — город ([WeatherPlace.key]); null — свой (первый). Нажатие — окно
/// погоды. Погода выключена — ничего.
class WeatherChip extends ConsumerWidget {
  final String? placeKey;
  const WeatherChip({super.key, this.placeKey});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(weatherSettingsProvider);
    if (!settings.active || !weatherAllowed(ref)) return const SizedBox.shrink();
    final place = placeKey == null ? settings.place : settings.byKey(placeKey!);
    if (place == null) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final f = ref.watch(weatherForProvider(place.key)).value;
    final label = f == null
        ? '${l10n.tr('weather')}: ${place.name}'
        : '${place.name}: ${temperatureText(f.now.temp)}, ${weatherLabel(f.now.kind, l10n)}';
    // Температура крупнее, под ней — мягкая подложка цвета карточки
    // (29.11.2026, замечание владельца: «значок температуры небольшой и
    // теряется на фоне рисунка погоды»).
    final halo = theme.colorScheme.surface;
    final dark = theme.brightness == Brightness.dark;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      onTap: () => showWeatherSheet(context, placeKey: place.key),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: RadialGradient(
            radius: 0.85,
            colors: [halo.withValues(alpha: dark ? 0.6 : 0.75), halo.withValues(alpha: 0)],
          ),
        ),
        child: InkWell(
          borderRadius: Radii.chipAll,
          onTap: () => showWeatherSheet(context, placeKey: place.key),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.s, vertical: Space.xs),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                if (f == null)
                  Icon(AppIcons.cloud, size: 26, color: muted)
                else
                  Row(mainAxisSize: MainAxisSize.min, children: [
                    Icon(weatherIcon(f.now.kind, night: f.now.night), size: 32, color: theme.colorScheme.primary),
                    const SizedBox(width: Space.xs),
                    Text(temperatureText(f.now.temp),
                        key: const ValueKey('weather_temp'),
                        style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600, height: 1.1)),
                  ]),
                Text(place.name,
                    key: ValueKey(placeKey == null ? 'weather_city' : 'weather_city_${place.key}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: muted)),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Часы и погода в карточке «Сейчас» (2.7.2, просьба владельца 24.11.2026:
/// «часы и погоду для нескольких городов — перелистывать»). Первая
/// страница — часы телефона и свой город, следующие — часы и погода
/// каждого города в его поясе; точки внизу. Один город или погода
/// выключена — как раньше: часы и значок погоды.
class CityClocks extends ConsumerStatefulWidget {
  final bool reduceMotion;
  const CityClocks({super.key, this.reduceMotion = false});

  @override
  ConsumerState<CityClocks> createState() => _CityClocksState();
}

class _CityClocksState extends ConsumerState<CityClocks> {
  final _pages = PageController();
  int _page = 0;

  /// Пояса городов, выбранных до 2.7.2, — один раз за запуск.
  static bool _tzAsked = false;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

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

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(weatherSettingsProvider);
    final clock = FlipClock(height: 40, reduceMotion: widget.reduceMotion);
    final on = s.active && weatherAllowed(ref);
    // Прогнозы городов виджетов — свежими, даже если их страницу не листали
    // (виджет берёт сохранённый прогноз).
    if (on) {
      for (final k in s.widgetKeys) {
        ref.watch(weatherForProvider(k));
      }
    }
    if (!on || s.places.length < 2) {
      return Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        clock,
        const Spacer(),
        const WeatherChip(),
      ]);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _fillTimeZones(s);
    });
    // Жест по всей карточке «Сейчас» — к соседнему городу.
    ref.listen(nowCardSwipeProvider, (_, sw) {
      if (sw.dir == 0 || !_pages.hasClients) return;
      final target = (_page + sw.dir).clamp(0, s.places.length - 1);
      if (target != _page) {
        Motion.toPage(context, _pages, target);
      }
    });
    final theme = Theme.of(context);
    final muted = AppColors.mutedText(context);
    final pages = <Widget>[
      Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
        clock,
        const Expanded(child: Align(alignment: Alignment.centerRight, child: WeatherChip())),
      ]),
      for (final p in s.places.skip(1))
        Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (cityNow(p) != null)
                FlipClock(height: 30, reduceMotion: widget.reduceMotion, clock: () => cityNow(p) ?? DateTime.now()),
              Text(
                [p.name, cityShift(p)].where((x) => x.isNotEmpty).join(' · '),
                key: ValueKey('city_clock_${p.key}'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: cityNow(p) == null
                    ? theme.textTheme.titleMedium
                    : theme.textTheme.labelMedium?.copyWith(color: muted),
              ),
            ]),
          ),
          WeatherChip(placeKey: p.key),
        ]),
    ];
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        height: context.textExtent(24, fixed: 40),
        child: PageView(
          key: const ValueKey('city_pages'),
          controller: _pages,
          onPageChanged: (i) {
            setState(() => _page = i);
            // Город пролистанной страницы — для рисунка погоды фоном (2.7.5).
            ref.read(nowCardPlaceProvider.notifier).state = i == 0 ? null : s.places[i].key;
          },
          children: pages,
        ),
      ),
      const SizedBox(height: Space.xs),
      Row(mainAxisAlignment: MainAxisAlignment.center, children: [
        for (var i = 0; i < pages.length; i++)
          Container(
            width: 6,
            height: 6,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: i == _page ? theme.colorScheme.primary : muted.withValues(alpha: 0.35),
            ),
          ),
      ]),
    ]);
  }
}

/// Часы и погода в «Моём дне» — с настройкой «уменьшить движение».
class MyDayCityClocks extends ConsumerWidget {
  const MyDayCityClocks({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      CityClocks(reduceMotion: ref.watch(settingsProvider.select((s) => s.reduceMotion)));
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
                ? const Center(child: CircularProgressIndicator())
                : Text(l10n.tr('weatherUnavailable'), style: TextStyle(color: muted)),
          )
        else ...[
          Row(children: [
            Icon(weatherIcon(f.now.kind, night: f.now.night), size: 44, color: theme.colorScheme.primary),
            const SizedBox(width: Space.m),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(temperatureText(f.now.temp), style: theme.textTheme.headlineMedium),
                Text(
                  [
                    weatherLabel(f.now.kind, l10n),
                    l10n
                        .tr('weatherTodayRange')
                        .replaceAll('{min}', temperatureText(f.min))
                        .replaceAll('{max}', temperatureText(f.max)),
                  ].where((s) => s.isNotEmpty).join(' · '),
                  style: theme.textTheme.bodyMedium?.copyWith(color: muted),
                ),
              ]),
            ),
          ]),
          if (f.hours.isNotEmpty) ...[
            const SizedBox(height: Space.m),
            SizedBox(
              height: context.textExtent(44, fixed: 40),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: f.hours.length,
                separatorBuilder: (_, _) => const SizedBox(width: Space.m),
                itemBuilder: (_, i) {
                  final h = f.hours[i];
                  return Semantics(
                    label: '${ClockFormat.time(l10n.localeCode).format(h.at)}, ${temperatureText(h.temp)}, ${weatherLabel(h.kind, l10n)}',
                    excludeSemantics: true,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(ClockFormat.time(l10n.localeCode).format(h.at), style: theme.textTheme.labelMedium?.copyWith(color: muted)),
                      const SizedBox(height: Space.xs),
                      Icon(weatherIcon(h.kind, night: h.night), size: 24, color: theme.colorScheme.primary),
                      const SizedBox(height: Space.xs),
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
                        weatherLabel(f.now.kind, l10n),
                        l10n
                            .tr('weatherTodayRange')
                            .replaceAll('{min}', temperatureText(f.min))
                            .replaceAll('{max}', temperatureText(f.max)),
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
            child: _busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Text(l10n.tr('weatherSearch')),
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

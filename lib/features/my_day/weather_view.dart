// lib/features/my_day/weather_view.dart
// Погода в «Моём дне» (1.15.1, просьба владельца 07.11.2026): полоса города
// ([WeatherStrip], weather_strip.dart), по нажатию — прогноз по часам, источник
// данных, смена города, вид полосы и выключение. Город — поиском (GeoNames на сервере Ogneliss), без
// местоположения телефона. Данные — services/weather/weather_service.dart.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme/app_icons.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/tokens.dart';
import '../../data/providers/shared_prefs_provider.dart';
import '../../l10n/app_localizations.dart';
import '../../services/security/managed_config.dart';
import '../../services/weather/weather_service.dart';
import '../../widgets/common/app_sheet.dart';
import '../../widgets/ui/action_sheet.dart';
import 'weather_art.dart';
import 'weather_look.dart';
import 'weather_strip.dart';
import '../../widgets/ui/app_menu_button.dart';
import '../../core/utils/clock_format.dart';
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

/// «Получено в 14:20» — когда прогноз пришёл с сервиса.
String weatherFetchedText(DateTime at, AppLocalizations l10n) =>
    l10n.tr('weatherFetchedAt').replaceAll('{time}', _when(at, l10n));

/// Подпись погоды; код незнаком — «Без описания»: пропуск не значит «ясно».
String weatherStateLabel(WeatherPoint p, AppLocalizations l10n) =>
    p.kind == null ? l10n.tr('weatherNoDescription') : weatherLabel(p.kind, l10n);

/// Окно погоды: та же полоса, ближайшие часы, города, источник; вид полосы,
/// сменить город, выключить. Погода не включена — сразу выбор города. [placeKey] — город,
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
        if (place != null) ...[
          WeatherStrip(place: place.key, onPlace: (k) => setState(() => _selected = k)),
          const SizedBox(height: Space.m),
        ],
        if (f == null)
          async.isLoading
              ? const Padding(padding: EdgeInsets.symmetric(vertical: Space.l), child: LoadingCenter())
              : const SizedBox.shrink()
        else if (f.hours.isNotEmpty) ...[
          Semantics(
            header: true,
            child: Text(l10n.tr('weatherNextHours'),
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: Space.xs),
          for (final (i, h) in f.hours.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1),
            _HourRow(
              // Часы — того города, чей прогноз.
              time: ClockFormat.time(l10n.localeCode).format((place == null ? null : cityNow(place, h.at)) ?? h.at),
              point: h,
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
          Text(weatherFetchedText(at, l10n), style: theme.textTheme.labelSmall?.copyWith(color: muted)),
        _SourceLink(l10n.tr('weatherMetAttribution'), 'https://api.met.no/doc/License'),
        const SizedBox(height: Space.s),
        // Тот же выбор — в меню вида «Моего дня» и в настройках.
        ListTile(
          key: const ValueKey('weather_look'),
          contentPadding: EdgeInsets.zero,
          title: Text(l10n.tr('weatherLook')),
          subtitle: Text(weatherLookLabel(ref.watch(weatherLookProvider), l10n)),
          trailing: const Icon(AppIcons.tune),
          onTap: () => unawaited(showWeatherLook(context)),
        ),
        const SizedBox(height: Space.s),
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
        Text(l10n.tr('weatherTurnOffHint'),
            textAlign: TextAlign.center, style: theme.textTheme.bodySmall?.copyWith(color: muted)),
      ]),
    );
  }
}

/// Час прогноза строкой: время, рисунок, что на улице, температура.
class _HourRow extends StatelessWidget {
  final String time;
  final WeatherPoint point;
  const _HourRow({required this.time, required this.point});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final state = weatherStateLabel(point, l10n), temp = temperatureText(point.temp);
    final strong = theme.textTheme.titleSmall?.copyWith(fontFeatures: const [FontFeature.tabularFigures()]);
    return Semantics(
      label: '$time, $state, $temp',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Row(children: [
          SizedBox(width: context.textExtent(56, max: TextScaleLimits.app), child: Text(time, style: strong)),
          WeatherArt(point: point, width: 36),
          const SizedBox(width: Space.m),
          Expanded(
            child: Text(state,
                maxLines: context.textLines(2),
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(color: AppColors.mutedText(context))),
          ),
          const SizedBox(width: Space.s),
          Text(temp, style: strong),
        ]),
      ),
    );
  }
}

String weatherLookLabel(WeatherLook v, AppLocalizations l10n) => l10n.tr(switch (v) {
      WeatherLook.normal => 'weatherLookNormal',
      WeatherLook.compact => 'weatherLookCompact',
      WeatherLook.plain => 'weatherLookPlain',
      WeatherLook.hidden => 'weatherLookHidden',
    });

/// Выбор вида полосы — один и тот же из «Моего дня», окна погоды и настроек.
Future<void> showWeatherLook(BuildContext context) async {
  final l10n = AppLocalizations.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final picked = await showChoiceSheet<WeatherLook>(
    context,
    title: l10n.tr('weatherLook'),
    selected: container.read(weatherLookProvider),
    entries: [
      for (final v in WeatherLook.values)
        AppMenuEntry(
          value: v,
          label: weatherLookLabel(v, l10n),
          subtitle: switch (v) {
            WeatherLook.hidden => l10n.tr('weatherLookHiddenHint'),
            _ => null,
          },
        ),
    ],
  );
  if (picked != null) await container.read(weatherLookProvider.notifier).set(picked);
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
                        weatherStateLabel(f.now, l10n),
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

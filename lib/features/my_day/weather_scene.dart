// lib/features/my_day/weather_scene.dart
// Рисунок погоды фоном карточки «Сейчас» в «Моём дне».
//
// 2.7.5: рисунок кодом (солнце, облака, капли, снежинки). 29.11.2026, просьба
// владельца («мне не нравится погода»): картинки, нарисованные владельцем, —
// нарезка с прозрачным фоном, assets/weather/*.webp: солнце (и зимнее —
// голубое), луна, облака, месяц с тучами, туман, капли,
// дождь, ливень, снег, мелкий снег, гроза. Ясно с облаками — солнце (ночью —
// луна) и облако вместе, мокрый снег — капли и мелкий снег.
//
// 2.7.7 (замечание владельца 29.11.2026: «изображения не совсем чёткие»):
// прежние картинки были 200–500 пикселей и растягивались на карточке в 2,5–3
// раза. Набор нарисован заново кодом в крупном размере (облака 1800×760,
// солнце и луна 768×768) — tool/dev/weather_art/gen.py, в той же холодной
// пастели; снежинки, капли, струи, молния, диски солнца и луны — чёткие.
// Снег, струи и туман — с сине-серым краем: видны и на светлой карточке.
// Ясно с облаками — отдельное облачко (cloud_small), а не уменьшенная
// облачность.
//
// Картинка — во всю карточку справа и бледнеет к левому краю: часы и текст
// слева остаются чистыми. Город — тот, что пролистан в карточке («Сейчас»,
// города в других поясах).

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../services/weather/weather_service.dart';
import 'weather_view.dart' show weatherAllowed;

/// Город, пролистанный в карточке «Сейчас» (ключ; null — свой, первый).
final nowCardPlaceProvider = StateProvider<String?>((ref) => null);

/// Жест листания городов по всей карточке «Сейчас» (29.11.2026, замечание
/// владельца: «зона пролистывания очень узкая — не всегда попадаешь»):
/// [dir] +1 — следующий город, −1 — предыдущий; [seq] различает два
/// одинаковых жеста подряд.
final nowCardSwipeProvider = StateProvider<({int seq, int dir})>((ref) => (seq: 0, dir: 0));

/// Слой рисунка: картинка, где она в карточке и какой величины.
@visibleForTesting
class WeatherLayer {
  /// Имя файла в assets/weather/ без расширения.
  final String asset;

  /// Место в области рисунка (−1…1, как у [Alignment]).
  final Alignment align;

  /// Доля высоты карточки.
  final double height;
  final double opacity;
  const WeatherLayer(this.asset, {this.align = Alignment.centerRight, this.height = 1.0, this.opacity = 1.0});
}

/// Слои рисунка для погоды [kind]: ночью — луна вместо солнца; ясный морозный
/// день ([temp] не выше −5°) — зимнее голубое солнце.
@visibleForTesting
List<WeatherLayer> weatherLayers(WeatherKind kind, {bool night = false, double? temp}) {
  final sun = night
      ? const WeatherLayer('moon', align: Alignment(0.82, -0.6), height: 0.8)
      : WeatherLayer(temp != null && temp <= -5 ? 'sun_cold' : 'sun', align: const Alignment(0.85, -0.6), height: 0.9);
  return switch (kind) {
    WeatherKind.clear => [sun],
    WeatherKind.fair => [sun, const WeatherLayer('cloud_small', align: Alignment(0.3, 0.95), height: 0.5)],
    WeatherKind.partlyCloudy => [sun, const WeatherLayer('cloud_small', align: Alignment(0.55, 0.9), height: 0.72)],
    WeatherKind.cloudy => night
        ? const [WeatherLayer('crescent_clouds', height: 1.0)]
        : const [WeatherLayer('clouds', height: 1.0)],
    WeatherKind.fog => const [WeatherLayer('fog', height: 1.0)],
    WeatherKind.lightRain => const [WeatherLayer('drops', height: 1.0)],
    WeatherKind.rain => const [WeatherLayer('rain', height: 1.0)],
    WeatherKind.heavyRain => const [WeatherLayer('rain_heavy', height: 1.0)],
    WeatherKind.sleet => const [
        WeatherLayer('drops', height: 1.0, opacity: 0.8),
        WeatherLayer('snow_light', height: 0.9, opacity: 0.8),
      ],
    WeatherKind.snow => const [WeatherLayer('snow_big', height: 1.0)],
    WeatherKind.thunder => const [WeatherLayer('thunder', height: 1.0)],
  };
}

/// Рисунок погоды пролистанного города; погоды нет — ничего.
class MyDayWeatherBackdrop extends ConsumerWidget {
  const MyDayWeatherBackdrop({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(weatherSettingsProvider);
    if (!s.active || !weatherAllowed(ref)) return const SizedBox.shrink();
    final key = ref.watch(nowCardPlaceProvider) ?? s.place?.key;
    if (key == null || s.byKey(key) == null) return const SizedBox.shrink();
    final f = ref.watch(weatherForProvider(key)).value;
    final kind = f?.now.kind;
    if (f == null || kind == null) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IgnorePointer(
      child: WeatherScene(
        key: ValueKey('weather_scene_${kind.name}${f.now.night ? '_night' : ''}'),
        layers: weatherLayers(kind, night: f.now.night, temp: f.now.temp),
        // Рисунок — фоном, не главным (29.11.2026, замечание владельца:
        // «температура теряется на фоне подложки — подложку тусклее»): на
        // тёмной теме рисунок светлее фона — бледнее.
        opacity: dark ? 0.45 : 0.55,
      ),
    );
  }
}

/// Сцена из слоёв: справа во всю высоту, к левому краю — прозрачнее.
class WeatherScene extends StatelessWidget {
  final List<WeatherLayer> layers;
  final double opacity;
  const WeatherScene({super.key, required this.layers, this.opacity = 0.8});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final h = c.maxHeight.isFinite ? c.maxHeight : 180.0;
      return ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (rect) => const LinearGradient(
          colors: [Color(0x00000000), Color(0x00000000), Color(0xFF000000)],
          stops: [0.0, 0.25, 0.62],
        ).createShader(rect),
        child: Opacity(
          opacity: opacity,
          child: Stack(fit: StackFit.expand, children: [
            for (final l in layers)
              Align(
                alignment: l.align,
                child: Opacity(
                  opacity: l.opacity,
                  child: Image.asset(
                    'assets/weather/${l.asset}.webp',
                    height: h * l.height,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.medium,
                    gaplessPlayback: true,
                    // Картинки нет (сборка без assets/weather) — без рисунка.
                    errorBuilder: (_, _, _) => const SizedBox.shrink(),
                  ),
                ),
              ),
          ]),
        ),
      );
    });
  }
}

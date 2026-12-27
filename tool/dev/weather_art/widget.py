#!/usr/bin/env python3
"""Фон карточек погоды в виджете календаря Android (27.12.2026).

Те же рисунки, что за карточкой «Сейчас» в «Моём дне» (assets/weather), и та же
раскладка — weatherLayers в lib/features/my_day/weather_scene.dart. Виджет
рисует лаунчер, слои и маску он не умеет, поэтому сцены готовые: справа рисунок,
к левому краю — прозрачно, там текст. Углы скруглены, как у карточки.

    python3 tool/dev/weather_art/widget.py   (нужен Pillow)
"""
import os

from PIL import Image, ImageChops, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
SRC = os.path.join(ROOT, 'assets/weather')
OUT = os.path.join(ROOT, 'android/app/src/main/res/drawable-nodpi')
W, H, R = 384, 192, 48  # карточка 64 dp при 3x: рисунок 128 × 64 dp, угол 16 dp


def sun(name):
    return (name, 0.85, -0.6, 0.9, 1) if name != 'moon' else (name, 0.82, -0.6, 0.8, 1)


SCENES = {}
for suffix, disc in (('', 'sun'), ('_cold', 'sun_cold'), ('_night', 'moon')):
    SCENES['clear' + suffix] = [sun(disc)]
    SCENES['fair' + suffix] = [sun(disc), ('cloud_small', 0.3, 0.95, 0.5, 1)]
    SCENES['partly' + suffix] = [sun(disc), ('cloud_small', 0.55, 0.9, 0.72, 1)]
SCENES.update({
    'cloudy': [('clouds', 1, 0, 1, 1)],
    'cloudy_night': [('crescent_clouds', 1, 0, 1, 1)],
    'fog': [('fog', 1, 0, 1, 1)],
    'drizzle': [('drops', 1, 0, 1, 1)],
    'rain': [('rain', 1, 0, 1, 1)],
    'heavy_rain': [('rain_heavy', 1, 0, 1, 1)],
    'sleet': [('drops', 1, 0, 1, 0.8), ('snow_light', 1, 0, 0.9, 0.8)],
    'snow': [('snow_big', 1, 0, 1, 1)],
    'thunder': [('thunder', 1, 0, 1, 1)],
})


def scene(layers):
    out = Image.new('RGBA', (W, H))
    for name, ax, ay, share, alpha in layers:
        im = Image.open(os.path.join(SRC, f'{name}.webp')).convert('RGBA')
        k = min(W / im.width, H * share / im.height)
        im = im.resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS)
        if alpha < 1:
            im.putalpha(im.getchannel('A').point(lambda v, a=alpha: round(v * a)))
        layer = Image.new('RGBA', (W, H))
        layer.paste(im, (round((W - im.width) * (ax + 1) / 2), round((H - im.height) * (ay + 1) / 2)))
        out = Image.alpha_composite(out, layer)
    fade = Image.new('L', (W, 1))
    fade.putdata([round(255 * min(1, max(0, (x / W - 0.2) / 0.5))) for x in range(W)])
    corners = Image.new('L', (W * 4, H * 4))
    ImageDraw.Draw(corners).rounded_rectangle((0, 0, W * 4 - 1, H * 4 - 1), R * 4, fill=255)
    mask = ImageChops.multiply(fade.resize((W, H)), corners.resize((W, H), Image.LANCZOS))
    out.putalpha(ImageChops.multiply(out.getchannel('A'), mask))
    return out


def main():
    os.makedirs(OUT, exist_ok=True)
    total = 0
    for name, layers in SCENES.items():
        path = os.path.join(OUT, f'widget_sky_{name}.webp')
        scene(layers).save(path, quality=82, method=6)
        total += os.path.getsize(path)
    print(f'сцен: {len(SCENES)}, всего {total // 1024} КБ')


if __name__ == '__main__':
    main()

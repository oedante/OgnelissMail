#!/usr/bin/env python3
"""Пейзажи погоды для полосы «Моего дня» и виджета календаря (02.01.2027).

Исходник — 24 панорамы владельца (12 состояний, день и ночь, 1254 × 300), на
каждой справа Москва-Сити. Приложение международное, поэтому города на фоне нет
ни у кого (решение владельца 02.01.2027: «Может город не показывать?»): небо —
до первых домов, горизонт — деревья и река из левой части того же кадра.

    python3 -I tool/dev/weather_art/panorama.py OGNELISS_WEATHER_24.html
    (Pillow, numpy)

  assets/weather/panorama/<сцена>_<day|night>.webp — 1254 × 300;
  android/…/drawable-nodpi/widget_sky_<сцена>_<day|night>.webp — правая, самая
      выразительная часть, 540 × 192.

При морозе у малооблачной, переменной и пасмурной погоды небо своё, а берег — из
зимнего кадра: зелёных деревьев при −10° не бывает. Сами панорамы в репозиторий
не кладутся. Список сцен — WeatherBackdrop.scenes, следит weather_strip_test.
"""
import base64
import io
import json
import os
import re
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
ASSETS = os.path.join(ROOT, 'assets/weather/panorama')
RES = os.path.join(ROOT, 'android/app/src/main/res/drawable-nodpi')
W, H = 1254, 300

SKY_END = 908  # правый край неба: дальше — башни
TREES = 182  # берег без домов
WATER = 0.85  # линия воды, доля высоты
JOIN = (0.625, 0.665)  # стык неба и берега — над верхушками

# Сцена → (чьё небо, чей берег, во сколько раз ближе берег у правого края).
SCENES = {
    'clear': ('clear', 'clear', 1.6),
    'clear_cold': ('clear_cold', 'clear_cold', 1.6),
    'fair': ('fair', 'fair', 1.6),
    'fair_cold': ('fair', 'clear_cold', 1.6),
    'partly_cloudy': ('partly_cloudy', 'partly_cloudy', 1.5),
    'partly_cloudy_cold': ('partly_cloudy', 'clear_cold', 1.5),
    'cloudy': ('cloudy', 'cloudy', 1.6),
    'cloudy_cold': ('cloudy', 'clear_cold', 1.6),
    'fog': ('fog', 'fog', 1.6),
    'light_rain': ('light_rain', 'light_rain', 1.6),
    'rain': ('rain', 'rain', 1.6),
    'heavy_rain': ('heavy_rain', 'heavy_rain', 1.6),
    'sleet': ('sleet', 'sleet', 1.6),
    'snow': ('snow', 'snow', 1.6),
    # Молния доходит до самых деревьев — берег не приближается.
    'thunder': ('thunder', 'thunder', 1.0),
}

# Осадки идут в одну сторону, молния одна: недостающее небо — соседним куском,
# а не отражением. Сдвиг куска слева и справа.
SHIFTED = {'light_rain': 150, 'rain': 150, 'heavy_rain': 150, 'sleet': 150, 'snow': 150, 'thunder': 262}


def read(path):
    """Панорамы из страницы владельца: {'clear_day': массив}."""
    html = open(path, encoding='utf-8').read()
    at = html.index('const skies=') + len('const skies=')
    out = {}
    for s in json.JSONDecoder().raw_decode(html[at:])[0]:
        name = os.path.basename(s['file'])
        m = re.fullmatch(r'moscow_([a-z_]+_(?:day|night))\.webp', name)
        if not m:
            raise SystemExit(f'чужое имя: {name!r}')
        im = Image.open(io.BytesIO(base64.b64decode(s['image'].split(',', 1)[1])))
        if im.format != 'WEBP' or im.size != (W, H):
            raise SystemExit(f'{name}: {im.format} {im.size}')
        out[m.group(1)] = np.asarray(im.convert('RGB'), dtype=np.float32)
    return out


def sample(a, x, y):
    """Точки кадра с дробными координатами."""
    x, y = np.clip(x, 0, a.shape[1] - 1.001), np.clip(y, 0, a.shape[0] - 1.001)
    x0, y0 = x.astype(int), y.astype(int)
    fx, fy = (x - x0)[..., None], (y - y0)[..., None]
    return ((a[y0, x0] * (1 - fx) + a[y0, x0 + 1] * fx) * (1 - fy)
            + (a[y0 + 1, x0] * (1 - fx) + a[y0 + 1, x0 + 1] * fx) * fy)


def smooth(a, b, v):
    t = np.clip((v - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def blur(a, r):
    """Размытие по горизонтали с отражением краёв."""
    k = np.exp(-0.5 * (np.arange(-3 * r, 3 * r + 1) / r) ** 2)
    k /= k.sum()
    p = np.pad(a, ((3 * r, 3 * r), (0, 0)), mode='reflect')
    return np.stack([np.convolve(p[:, c], k, 'valid') for c in range(a.shape[1])], axis=1)


def tone(a, at, there):
    """Во сколько раз небо у столбца [at] светлее, чем у [there] (по строкам)."""
    here, other = (blur(a[:, c:c + 14].mean(axis=1), 12) for c in (at, there))
    return np.clip(here / np.maximum(other, 1), 0.6, 1.3)[:, None]


def sky(a, shift):
    """Небо во всю ширину: слева достроено (там текст), справа — до башен."""
    yy, xx = np.mgrid[0:H, 0:W].astype(np.float32)
    s = xx - (W - SKY_END)

    def until(limit):
        if not shift:
            return sample(a, np.where(s > limit, 2 * limit - s, np.abs(s)), yy)
        own = sample(a, np.maximum(s, 0), yy)
        # Справа — кусок левее, слева — кусок правее.
        t = smooth(limit - 34, limit, s)[..., None]
        own = own * (1 - t) + sample(a, s - shift, yy) * tone(a, limit - 16, limit - 16 - shift) * t
        t = smooth(0, 90, s)[..., None]
        return own * t + sample(a, s + 430, yy) * tone(a, 20, 450) * (1 - t)

    # Чем ниже, тем раньше начинаются башни.
    t, low = smooth(0.18, 0.26, yy / H)[..., None], smooth(0.53, 0.58, yy / H)[..., None]
    out = until(SKY_END) * (1 - t) + (until(872) * (1 - low) + until(846) * low) * t
    # Шпиль вдали — небом рядом с ним.
    spire = smooth(742, 750, s) * (1 - smooth(792, 800, s)) * smooth(0.52, 0.55, yy / H)
    near = sample(a, s - 62, yy) * tone(a, 734, 672)
    out = out * (1 - spire[..., None]) + near * spire[..., None]
    # Ниже — уже свои деревья и крыши: небо у горизонта растянуто вниз.
    y = np.arange(H, dtype=np.float32) / H
    y = np.where(y < 0.45, y, 0.45 + (y - 0.45) * (0.195 / 0.4))[:, None] * H
    return sample(out, xx, np.broadcast_to(y, (H, W)))


def shore(a, near):
    """Берег и вода: кусок левой части туда-обратно разной длины, к правому
    краю — ближе. Возвращает картинку и высоту в координатах исходника."""
    k = 1 + (near - 1) * smooth(W * 0.35, W, np.arange(W, dtype=np.float32))
    turns, at, step = [0, TREES, 40, 170, 8, TREES, 60, 150, 0, TREES], 0.0, []
    way = np.cumsum(1 / k)
    for p, q in zip(turns, turns[1:]):
        step.append((at, at + abs(q - p), p, q))
        at += abs(q - p)
    x = np.zeros(W, dtype=np.float32)
    for f, t, p, q in step:
        m = (way >= f) & (way <= t)
        x[m] = p + (way[m] - f) * np.sign(q - p)
    yy = np.arange(H, dtype=np.float32)[:, None] / H
    v = WATER + (yy - WATER) / k[None, :]
    # Крыша между деревьями — соседними ветками.
    a = a.copy()
    t = np.clip(np.minimum(np.arange(16), 15 - np.arange(16)) / 3, 0, 1)[None, :, None]
    a[212:229, 111:127] = a[212:229, 111:127] * (1 - t) + a[212:229, 93:109] * t
    return sample(a, np.broadcast_to(x[None, :], (H, W)), v * H), v


def compose(src, top, land, near, phase):
    up = sky(src[f'{top}_{phase}'], SHIFTED.get(top, 0))
    down, v = shore(src[f'{land}_{phase}'], near)
    if land == top:
        # Полоска неба над деревьями — в тон небу, к которому она приставлена,
        # сам берег — только светлее или темнее: цвет у него свой.
        band = ((v > JOIN[0] - 0.01) & (v < JOIN[1]))[..., None]
        n = band.sum(axis=0)
        gain = blur((up * band).sum(axis=0) / n, 30) / np.maximum(blur((down * band).sum(axis=0) / n, 30), 1)
        t = smooth(0.665, 0.73, v)[..., None]
        down = down * (np.clip(gain, 0.3, 3)[None] * (1 - t) + np.clip(gain.mean(axis=1, keepdims=True), 0.7, 1.3)[None] * t)
        t = smooth(*JOIN, v)[..., None]
    else:
        # Иней из солнечного кадра под чужим небом: деревья вырезаны по своему
        # небу (они светлее его), розовый отсвет солнца убран.
        band = ((v > 0.59) & (v < 0.635))[..., None]
        own = blur((down * band).sum(axis=0) / band.sum(axis=0), 12)
        t = smooth(12, 40, np.abs(down - own[None]).max(axis=2)) * smooth(0.635, 0.65, v)
        t = np.maximum(np.maximum.accumulate(t, axis=0), smooth(0.72, 0.74, v))[..., None]
        gray = down.mean(axis=2, keepdims=True)
        down = gray + (down - gray) * (0.45 if top == 'cloudy' else 0.75)
        down = down * (0.84 if top == 'cloudy' else 1)
    return Image.fromarray((up * (1 - t) + down * t).clip(0, 255).round().astype(np.uint8))


def main(path, assets=ASSETS, res=RES):
    src = read(path)
    os.makedirs(assets, exist_ok=True)

    def make(job):
        (name, (top, land, near)), phase = job
        im = compose(src, top, land, near, phase)
        file = os.path.join(assets, f'{name}_{phase}.webp')
        im.save(file, quality=74, method=6)
        part = im.crop((W - 844, 0, W, H)).resize((540, 192), Image.LANCZOS)
        small = os.path.join(res, f'widget_sky_{name}_{phase}.webp')
        part.save(small, quality=70, method=6)
        return os.path.getsize(file), os.path.getsize(small)

    with ThreadPoolExecutor(4) as pool:
        sizes = list(pool.map(make, [(s, p) for s in SCENES.items() for p in ('day', 'night')]))
    print(len(sizes), 'сцен;', *(f'{sum(s) // 1024} КБ' for s in zip(*sizes)))


if __name__ == '__main__':
    main(*sys.argv[1:])

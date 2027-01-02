#!/usr/bin/env python3
"""Рисунки погоды «Малахита» (02.01.2027, комплект Weather Office владельца).

Контурные знаки с матовой заливкой: один рисунок на каждый код погоды MET
Norway (83), отдельно для светлой и тёмной темы. Из галереи WEATHER_OFFICE.html
(рисунки 800 × 640) делает то, что нужно приложению:

  assets/weather/light, assets/weather/dark — 480 × 384, все 83 кода и три
      морозных дня (<код>_cold): то же солнце, но холодное и со снежинкой;
  android/…/drawable-nodpi/widget_sky_*.webp — 18 фонов карточки погоды в
      виджете календаря, как есть.

    python3 -I tool/dev/weather_art/office.py WEATHER_OFFICE.html   (Pillow, numpy)

Список кодов — lib/services/weather/weather_symbols.dart; расхождение ловит
test/unit/weather_symbols_test.dart.
"""
import base64
import io
import json
import math
import os
import re
import sys

import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
ASSETS = os.path.join(ROOT, 'assets/weather')
RES = os.path.join(ROOT, 'android/app/src/main/res/drawable-nodpi')
SIZE = (480, 384)
NAME = re.compile(r'^[a-z_]+$')
COLD_DAYS = ('clearsky_day', 'fair_day', 'partlycloudy_day')


def images(html, name):
    at = html.index(name + '={') + len(name) + 1
    out = {}
    for key, url in json.JSONDecoder().raw_decode(html[at:])[0].items():
        if not NAME.match(key):
            raise SystemExit(f'чужое имя: {key!r}')
        im = Image.open(io.BytesIO(base64.b64decode(url.split(',', 1)[1])))
        if im.format != 'WEBP':
            raise SystemExit(f'{key}: не WebP')
        out[key] = im.convert('RGBA')
    return out


def dominant(a, mask):
    px = a[mask][:, :3]
    vals, n = np.unique(px // 4, axis=0, return_counts=True)
    c = vals[n.argmax()] * 4
    near = np.abs(px.astype(int) - c).max(axis=1) < 8
    return px[near].mean(axis=0)


def warm(a):
    """Точки солнца: красного заметно больше, чем синего."""
    r, b = a[..., 0].astype(int), a[..., 2].astype(int)
    return (a[..., 3] > 0) & (r - b > 24)


def snowflake(size, center, radius, width):
    k = 4
    im = Image.new('L', (size[0] * k, size[1] * k))
    d = ImageDraw.Draw(im)
    cx, cy, r, w = center[0] * k, center[1] * k, radius * k, width * k

    def line(x0, y0, x1, y1):
        d.line((x0, y0, x1, y1), fill=255, width=round(w))
        for x, y in ((x0, y0), (x1, y1)):
            d.ellipse((x - w / 2, y - w / 2, x + w / 2, y + w / 2), fill=255)

    for i in range(6):
        a = math.radians(60 * i + 90)
        ex, ey = cx + r * math.cos(a), cy + r * math.sin(a)
        line(cx, cy, ex, ey)
        bx, by = cx + r * 0.58 * math.cos(a), cy + r * 0.58 * math.sin(a)
        for s in (-1, 1):
            b = a + math.radians(45 * s)
            line(bx, by, bx + r * 0.3 * math.cos(b), by + r * 0.3 * math.sin(b))
    return np.asarray(im.resize(size, Image.LANCZOS), dtype=float) / 255


def sun_colors(a):
    """Заливка диска (её больше всего) и линия солнца."""
    m = warm(a)
    fill = dominant(a, m)
    line = dominant(a, m & (np.abs(a[..., :3].astype(int) - fill).max(axis=2) > 40))
    return fill, line


def circle(a, fill):
    """Центр и радиус диска: окружность по верхнему и правому краю заливки —
    снизу слева её закрывает облако."""
    ys, xs = np.nonzero(warm(a) & (np.abs(a[..., :3].astype(int) - fill).max(axis=2) < 10))
    p = np.array([(xs[ys == y].max(), y) for y in np.unique(ys)] + [(x, ys[xs == x].min()) for x in np.unique(xs)], float)
    for _ in range(6):
        s, *_ = np.linalg.lstsq(np.c_[2 * p, np.ones(len(p))], (p ** 2).sum(axis=1), rcond=None)
        c, r = s[:2], math.sqrt(s[2] + s[0] ** 2 + s[1] ** 2)
        err = np.abs(np.hypot(*(p - c).T) - r)
        keep = err < max(2.0, np.percentile(err, 80))
        if keep.all():
            break
        p = p[keep]
    return c[0], c[1], r


def cold(im, fill_to, line_to):
    """Морозный день: солнце тех же линий, но холодное и со снежинкой."""
    a = np.asarray(im).copy()
    fill, line = sun_colors(a)
    cx, cy, r = circle(a, fill)
    sun = warm(a)
    rgb = a[..., :3].astype(float)
    axis = fill - line
    t = np.clip(((rgb - line) @ axis) / (axis @ axis), 0, 1)[..., None]
    fill_to, line_to = np.array(fill_to), np.array(line_to)
    flake = (snowflake(im.size, (cx, cy), r * 0.62, im.size[0] * 0.012) * (sun & (t[..., 0] > 0.8)))[..., None]
    t = t * (1 - flake)
    a[..., :3] = np.where(sun[..., None], t * fill_to + (1 - t) * line_to, rgb).round()
    return Image.fromarray(a, 'RGBA')


def main(path):
    html = open(path, encoding='utf-8').read()
    for theme, name, fill_to, line_to in (
        ('light', ',pics', (220, 236, 244), (74, 134, 160)),
        ('dark', ',darkpics', (50, 92, 118), (163, 210, 231)),
    ):
        out = os.path.join(ASSETS, theme)
        os.makedirs(out, exist_ok=True)
        pics = images(html, name)
        for code in COLD_DAYS:
            pics[code + '_cold'] = cold(pics[code], fill_to, line_to)
        for code, im in pics.items():
            im.resize(SIZE, Image.LANCZOS).save(
                os.path.join(out, f'{code}.webp'), quality=75, alpha_quality=70, method=6)
        print(theme, len(pics), sum(os.path.getsize(os.path.join(out, f)) for f in os.listdir(out)) // 1024, 'КБ')
    for key, im in images(html, ',next').items():
        if im.size != (384, 192):
            raise SystemExit(f'{key}: {im.size}')
        im.save(os.path.join(RES, f'widget_sky_{key}.webp'), quality=90, alpha_quality=95, method=6)


if __name__ == '__main__':
    main(sys.argv[1])

#!/usr/bin/env python3
"""Панорамы погоды для полосы «Моего дня» (02.01.2027).

Исходник — лист владельца 1254 × 1254: четыре полосы сверху вниз (день, дождь,
снег, ночь), Москва-Сити справа. Лист в репозиторий не кладётся; сюда — по
одному файлу на сцену, без соседних полос и без метаданных исходника.

  python3 -I tool/dev/weather_art/panorama.py ЛИСТ.png assets/weather/panorama

  <сцена>.webp        — Москва (только для Москвы: чужому городу не показываем);
  <сцена>_any.webp    — река, деревья и небо из левой части листа, без зданий
                        и моста, — для остальных городов.

Недостающие сцены — те же кадры в другом тоне: пасмурно и туман из дневной,
дождь и снег ночью — из дневных, пасмурная ночь — ночь без звёзд. Осадков,
которых в кадре не было, не дорисовываем.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

BOUNDS = [0, 313, 627, 940, 1254]
NAMES = ["day", "rain", "snow", "night"]
# Чистая часть слева: деревья, вода, небо — до первых домов.
CLEAN = 286


def grade(img, tint, amount, gain=1.0, gray=0.0, lift=0.0):
    """Тон: к серому на [gray], смешать с [tint] на [amount], яркость [gain]."""
    a = np.asarray(img, dtype=np.float32)
    lum = (a @ np.array([0.2126, 0.7152, 0.0722], dtype=np.float32))[..., None]
    a = a * (1 - gray) + lum * gray
    a = a * (1 - amount) + np.array(tint, dtype=np.float32) * amount
    a = a * gain + lift
    return Image.fromarray(a.clip(0, 255).astype(np.uint8))


def haze(img, color, top, bottom):
    """Дымка: у горизонта гуще ([bottom]), вверху — реже ([top])."""
    a = np.asarray(img, dtype=np.float32)
    h = a.shape[0]
    y = np.linspace(0, 1, h, dtype=np.float32)[:, None, None]
    k = np.where(y < 0.8, top + (bottom - top) * (y / 0.8), bottom * (1 - (y - 0.8) * 1.6))
    a = a * (1 - k) + np.array(color, dtype=np.float32) * k
    return Image.fromarray(a.clip(0, 255).astype(np.uint8))


def no_stars(img):
    """Убрать звёзды: точка ярче своего окружения — по нему."""
    a = np.asarray(img).copy()
    m = np.asarray(img.filter(ImageFilter.MedianFilter(9)))
    sky = int(a.shape[0] * 0.55)
    bright = (a[:sky].astype(int) - m[:sky].astype(int)).max(axis=2) > 6
    bright = np.asarray(Image.fromarray((bright * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(3))) > 0
    # Огни башен — не звёзды: только там, где вокруг ровное небо.
    flat = np.asarray(img.filter(ImageFilter.GaussianBlur(7)).convert("L"))[:sky] < 62
    keep = bright & flat & (np.arange(a.shape[1]) < a.shape[1] * 0.69)[None, :]
    a[:sky][keep] = m[:sky][keep]
    return Image.fromarray(a)


def scenes(strips):
    day, rain, snow, night = strips
    return {
        "day": day,
        "night": night,
        "cloudy": haze(grade(day, (98, 128, 132), 0.34, gain=0.84, gray=0.62), (112, 136, 140), 0.24, 0.26),
        "cloudy_night": grade(no_stars(night), (30, 44, 52), 0.30, gray=0.25),
        "fog": haze(grade(day, (128, 150, 162), 0.40, gain=0.84, gray=0.80), (132, 154, 166), 0.42, 0.76),
        "rain": rain,
        "rain_night": grade(rain, (14, 30, 38), 0.45, gain=0.72, gray=0.2),
        "snow": snow,
        "snow_night": grade(snow, (24, 42, 56), 0.48, gain=0.74, gray=0.15),
    }


def anywhere(strip):
    """Вид без зданий: чистая левая часть, отражённая встык до ширины полосы."""
    part = strip.crop((0, 0, CLEAN, strip.height))
    flip = part.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    # Низ кадра: деревья и вода крупнее, пустого неба меньше.
    out = Image.new("RGB", (CLEAN * 4, strip.height))
    for i in range(4):
        out.paste(flip if i % 2 else part, (CLEAN * i, 0))
    return out.crop((0, 84, out.width, strip.height))


def main():
    sheet, out = Image.open(sys.argv[1]).convert("RGB"), Path(sys.argv[2])
    out.mkdir(parents=True, exist_ok=True)
    strips = [sheet.crop((0, BOUNDS[i] + 3, sheet.width, BOUNDS[i + 1] - 3)) for i in range(4)]
    for suffix, source in (("", strips), ("_any", [anywhere(s) for s in strips])):
        for name, img in scenes(source).items():
            # Новое изображение — без метаданных исходника.
            clean = Image.fromarray(np.asarray(img))
            clean.save(out / f"{name}{suffix}.webp", quality=76, method=6)


if __name__ == "__main__":
    main()

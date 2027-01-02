#!/usr/bin/env python3
"""Иконка Ogneliss Mail, редакция 7 (02.01.2027): цвета «Малахита».

Просьба владельца 02.01.2027: «Можно и логотип тогда изменить. Точнее
цветовую схему логотипа». Рисунок прежний — конверт с пламенем и лисой из
макета владельца; меняются фон (малахит, сверху вниз темнее) и конверт
(белый). Пламя — то же золото: на малахите оно заметнее, чем зелёное.
Фон приглушён в тот же день: «Фон иконки слишком яркий, давай сделаем
тусклее» — было #0B6F66 → #064943, стало #15554F → #0D3B37.

    python3 tool/branding/make_icon_v7.py preview   # только лист просмотра
    python3 tool/branding/make_icon_v7.py build     # все значки приложения

Исходник — макет со сланцевым фоном: assets/branding/app-icon-source-slate.png.
Что и куда пишется — список в make_icon_v5.py (редакция 5 остаётся основой:
размеры, раскладка по папкам, настольные значки). Вернуть прежние цвета:

    python3 tool/branding/make_icon_v5.py build assets/branding/app-icon-source-slate.png
"""
import sys

import numpy as np
from PIL import Image, ImageFilter

import make_icon_v5 as v5

ROOT, SS = v5.ROOT, v5.SS
SOURCE = ROOT / 'assets/branding/app-icon-source-slate.png'
TOP, BOTTOM = (0x15, 0x55, 0x4F), (0x0D, 0x3B, 0x37)


def ground():
    """Фон: малахит, сверху слева светлее."""
    y = np.linspace(0, 1, SS)[:, None]
    x = np.linspace(0, 1, SS)[None, :]
    t = (y * 0.75 + x * 0.25)[..., None]
    c = np.array(TOP, float) * (1 - t) + np.array(BOTTOM, float) * t
    return Image.fromarray(c.round().astype('uint8')).convert('RGBA')


def marks():
    """Знак без фона: прежних цветов (для одноцветного слоя) и новых."""
    src = v5.load_source(SOURCE)
    bg = np.array(v5.background_of(src), float)
    p = np.asarray(src, float)
    d = np.sqrt(((p - bg) ** 2).sum(2))
    a = np.clip(d / 90, 0, 1)
    a[d < 12] = 0
    k = np.maximum(a[..., None], 1e-6)
    c = np.where(a[..., None] > 0, (p - (1 - a[..., None]) * bg) / k, 0).clip(0, 255)
    # Насыщенное — пламя, серое — конверт и лиса.
    warm = np.clip((c.max(2) - c.min(2) - 35) / 50, 0, 1)[..., None]
    paper = 255 * np.clip(c.mean(2, keepdims=True) / 255 / 0.90, 0, 1)
    out = paper * (1 - warm) + c * warm

    def image(rgb):
        im = Image.fromarray(np.dstack([rgb, a * 255]).round().astype('uint8'), 'RGBA')
        return im.crop(im.getbbox())

    return image(c), image(out)


def masters():
    old, mark = marks()
    back = ground()
    src_w = mark.size[0] / SS

    def on(width, shape=None, frac=1.0):
        """Знак на малахите в нужной форме (как v5.place, но фон — с переходом)."""
        mask = v5.place(SS, mark, width, bg=(0, 0, 0), shape=shape, shape_frac=frac).getchannel('A')
        c = Image.new('RGBA', (SS, SS), (0, 0, 0, 0))
        size = round(SS * frac)
        plate = back.resize((size, size), Image.LANCZOS)
        full = Image.new('RGBA', (SS, SS), (*BOTTOM, 255))
        full.paste(plate, ((SS - size) // 2, (SS - size) // 2))
        c.paste(full, (0, 0), mask)
        c.alpha_composite(v5.place(SS, mark, width))
        return c

    tile = on(src_w * v5.MAC_TILE, 'rounded', v5.MAC_TILE)
    k = SS / 1024
    mac = Image.new('RGBA', (SS, SS), (0, 0, 0, 0))
    mac.paste(Image.new('RGBA', (SS, SS), (0, 0, 0, 255)), (0, round(10 * k)),
              tile.getchannel('A').point(lambda v: v * 0.30))
    mac = mac.filter(ImageFilter.GaussianBlur(10 * k))
    mac.alpha_composite(tile)
    return {
        'bgc': tuple((t + b) // 2 for t, b in zip(TOP, BOTTOM)),
        'full_sq': on(src_w),
        'tile': on(src_w, 'rounded'),
        'legacy': on(src_w * (1 - 2 * v5.LEGACY_PAD), 'rounded', 1 - 2 * v5.LEGACY_PAD),
        'round': on(v5.ROUND_W, 'circle', 0.92),
        'bg': back,
        'fg': v5.place(SS, mark, v5.ADAPTIVE_W),
        'mono': v5.place(SS, v5.mono_of(old), v5.ADAPTIVE_W),
        'splash': on(v5.SPLASH_W, 'circle', v5.SPLASH_CIRCLE),
        'mac': mac,
        'mark': mark,
    }


if __name__ == '__main__':
    cmd = sys.argv[1] if len(sys.argv) > 1 else 'preview'
    ms = masters()
    if cmd == 'build':
        for path in v5.build(ms):
            print(path)
    v5.preview(ms, ROOT / 'tool/branding/preview_v7.png')

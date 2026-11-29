# Рисунки погоды кодом — общие кирпичики (numpy + Pillow).
import numpy as np
from PIL import Image

def gblur(a, sigma):
    """Гауссово размытие через FFT с запасом по краям."""
    if sigma <= 0: return a
    pad = int(3 * sigma) + 1
    p = np.pad(a, pad, mode='edge')
    h, w = p.shape
    fy = np.fft.fftfreq(h)[:, None]; fx = np.fft.fftfreq(w)[None, :]
    k = np.exp(-2 * (np.pi ** 2) * (sigma ** 2) * (fx ** 2 + fy ** 2))
    out = np.real(np.fft.ifft2(np.fft.fft2(p) * k))
    return out[pad:-pad, pad:-pad]

def fbm(h, w, rng, octaves=((4, 1.0), (8, 0.5), (16, 0.25), (32, 0.12), (64, 0.06)), stretch=(1, 1)):
    """Плавный шум 0..1: сумма увеличенных случайных сеток."""
    out = np.zeros((h, w))
    tot = 0
    for cells, amp in octaves:
        gh = max(2, int(cells * stretch[1])); gw = max(2, int(cells * w / h * stretch[0]))
        g = rng.random((gh, gw)).astype(np.float32)
        im = Image.fromarray(g, mode='F').resize((w, h), Image.BICUBIC)
        out += amp * np.asarray(im); tot += amp
    out /= tot
    out -= out.min(); out /= max(out.max(), 1e-6)
    return out

def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)

def lerp(a, b, t):
    return a + (b - a) * t

def col(c):
    return np.array(c, dtype=np.float64) / 255.0

def to_image(rgb, alpha):
    a = np.clip(alpha, 0, 1)
    out = np.dstack([np.clip(rgb, 0, 1), a])
    return Image.fromarray((out * 255 + 0.5).astype(np.uint8), 'RGBA')

def grid(h, w):
    y, x = np.mgrid[0:h, 0:w].astype(np.float64)
    return y, x

def puff_cluster(main, rng, per=7):
    """Главные шапки + мелкие «кудри» по их верхнему краю."""
    out = list(main)
    for cx, cy, r in main:
        for _ in range(per):
            ang = rng.uniform(np.pi * 1.05, np.pi * 1.95)  # верхняя половина
            rr = r * rng.uniform(0.28, 0.45)
            dist = r * rng.uniform(0.72, 0.92)
            out.append((cx + np.cos(ang) * dist, cy + np.sin(ang) * dist, rr))
    return out

def cloud(W, H, puffs, rng, lit=(252, 253, 255), mid=(224, 231, 242), shade=(166, 179, 200),
          deep=(132, 147, 172), base=None, soft=2.5, edge_noise=0.06, light=(-0.5, -0.8, 0.9),
          fluff=0.06):
    """Кучевое облако: шапки — круги (cx, cy, r в пикселях); base — y низа
    (мягко). Освещение сверху слева, холодная тень снизу."""
    y, x = grid(H, W)
    field = np.full((H, W), -10.0); dome = np.zeros((H, W))
    for cx, cy, r in puffs:
        d2 = ((x - cx) ** 2 + (y - cy) ** 2) / (r * r)
        field = np.maximum(field, 1 - d2)
        dome = np.maximum(dome, np.sqrt(np.clip(1 - d2, 0, 1)) * r)
    nl = fbm(H, W, rng)
    nf = fbm(H, W, rng, octaves=((30, 1.0), (60, 0.6), (120, 0.35)))
    f = field + (nf - 0.5) * edge_noise + (nl - 0.5) * edge_noise * 0.5
    mask = smoothstep(-0.03, 0.05, f)
    if base is not None:
        mask *= smoothstep(base + H * 0.06, base - H * 0.05, y + (nl - 0.5) * H * 0.06)
    mask = gblur(mask, soft)
    hf = gblur(dome, 12) + gblur((nl - 0.5) * 14, 3)
    gy, gx = np.gradient(hf)
    nz = np.full_like(hf, 1.0)
    norm = np.sqrt(gx ** 2 + gy ** 2 + nz ** 2)
    L = np.array(light, dtype=float); L /= np.linalg.norm(L)
    sh = np.clip((-gx * L[0] - gy * L[1] + nz * L[2]) / norm, 0, 1)
    sh = gblur(sh, 2)
    rows = np.where(mask.max(axis=1) > 0.3)[0]
    top, bot = (rows.min(), rows.max()) if len(rows) else (0, H)
    v = np.clip((y - top) / max(bot - top, 1), 0, 1)
    t = np.clip(sh * 1.1 - v * 0.30 + (nf - 0.5) * fluff, 0, 1)
    rgb = np.where(t[..., None] > 0.5,
                   lerp(col(mid), col(lit), ((t - 0.5) * 2)[..., None]),
                   lerp(col(deep), col(mid), (t * 2)[..., None]))
    rgb = lerp(rgb, col(shade), (v ** 2 * 0.3)[..., None])
    alpha = mask * (0.85 + 0.15 * smoothstep(0.0, 0.4, f))
    return rgb, alpha

# ── Слои и векторные элементы ──

def over(dst, src):
    """Наложение src (rgb, a) поверх dst (rgb, a), неумноженные цвета."""
    dr, da = dst; sr, sa = src
    oa = sa + da * (1 - sa)
    orgb = (sr * sa[..., None] + dr * (da * (1 - sa))[..., None]) / np.maximum(oa, 1e-6)[..., None]
    return orgb, oa

def empty(W, H):
    return np.zeros((H, W, 3)), np.zeros((H, W))

def solid(W, H, c, a):
    rgb = np.zeros((H, W, 3)); rgb[:] = col(c)
    return rgb, a

def ss_mask(W, H, draw_fn, ss=3):
    """Маска, нарисованная с запасом разрешения (сглаживание)."""
    from PIL import ImageDraw
    im = Image.new('L', (W * ss, H * ss), 0)
    draw_fn(ImageDraw.Draw(im), ss)
    im = im.resize((W, H), Image.LANCZOS)
    return np.asarray(im).astype(np.float64) / 255.0

def snowflake_lines(cx, cy, r, rot, rng, branches=3):
    """Отрезки шестилучевой снежинки (в пикселях)."""
    segs = []
    blen = [rng.uniform(0.25, 0.42) for _ in range(branches)]
    bpos = sorted(rng.uniform(0.3, 0.85, branches))
    for k in range(6):
        a = rot + k * np.pi / 3
        ex, ey = cx + np.cos(a) * r, cy + np.sin(a) * r
        segs.append(((cx, cy), (ex, ey), 1.0))
        for p, L in zip(bpos, blen):
            px, py = cx + np.cos(a) * r * p, cy + np.sin(a) * r * p
            for s in (-1, 1):
                b = a + s * np.pi / 3
                segs.append(((px, py), (px + np.cos(b) * r * L * (1 - p * 0.5), py + np.sin(b) * r * L * (1 - p * 0.5)), 0.75))
    return segs

# Рисунки погоды «Моего дня» (assets/weather/*.webp) — рисуются кодом
# (2.7.7, замечание владельца 29.11.2026: прежние картинки были мелкими и
# мылились на карточке).
#
# Запуск из корня проекта (numpy и Pillow — инструменты разработчика, в
# приложение не входят):
#   python3 tool/dev/weather_art/gen.py            # все 13 картинок, ~5 минут
#   python3 tool/dev/weather_art/gen.py fog rain   # только эти
# PNG — в tool/dev/weather_art/out/ (не в git), WebP — сразу в assets/weather/.
# Случайность с постоянным зерном: повторный запуск даёт те же картинки.
#
# Белые снежинки и струи на светлой карточке теряются, поэтому у них
# сине-серый край, а туман книзу темнее: рисунок читается на обеих темах.
import sys, os
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from lib import *
OUT = os.path.join(HERE, 'out')
ASSETS = os.path.normpath(os.path.join(HERE, '..', '..', '..', 'assets', 'weather'))
W, H = 1800, 760          # широкие: облака, осадки, туман
S = 768                   # солнце, луна
only = set(sys.argv[1:])
# Мелкие частые штрихи сжимаются хуже — им качество пониже (на вид без разницы).
DENSE = {'rain', 'rain_heavy', 'snow_big', 'snow_light', 'thunder'}

def save(name, layer):
    if only and name not in only: return
    rgb, a = layer
    os.makedirs(OUT, exist_ok=True)
    im = to_image(rgb, a)
    im.save(os.path.join(OUT, name + '.png'))
    q, aq = (80, 80) if name in DENSE else (88, 90)
    im.save(os.path.join(ASSETS, name + '.webp'), 'WEBP', quality=q, method=6, alpha_quality=aq)
    print('ok', name)

# ── Облака ──
def bank(rng, w=W, h=H, clusters=((700, 0.75), (1250, 1.0)), base=650, **kw):
    main = []
    for cx, s in clusters:
        main += [(cx - 300 * s, base - 110 * s, 110 * s), (cx - 130 * s, base - 200 * s, 175 * s),
                 (cx + 90 * s, base - 250 * s, 220 * s), (cx + 300 * s, base - 190 * s, 170 * s),
                 (cx + 450 * s, base - 110 * s, 110 * s), (cx - 20 * s, base - 90 * s, 150 * s),
                 (cx + 220 * s, base - 80 * s, 140 * s)]
    return cloud(w, h, puff_cluster(main, rng), rng, base=base, **kw)

STORM = dict(lit=(190, 200, 216), mid=(150, 163, 184), shade=(112, 126, 150), deep=(88, 101, 126))
NIGHT = dict(lit=(178, 190, 210), mid=(132, 147, 172), shade=(98, 113, 140), deep=(76, 90, 118))

if not only or 'clouds' in only:
    save('clouds', bank(np.random.default_rng(11), clusters=((640, 0.72), (1180, 0.92)), soft=3.5))

if not only or 'cloud_small' in only:
    rng = np.random.default_rng(5)
    w, h = 1200, 640
    main = [(330, 470, 110), (500, 380, 175), (720, 330, 210), (920, 410, 160), (1060, 480, 100), (620, 500, 140)]
    save('cloud_small', cloud(w, h, puff_cluster(main, rng), rng, base=560, soft=3.5))

# ── Осадки: косые струи ──
def streaks(rng, n, w=W, h=H, length=(90, 220), width=(2.2, 4.0), angle=0.32, x0=0.25, alpha=(0.45, 0.9),
            top=0.0, bottom=1.0, color=(226, 236, 252), rim=(104, 132, 178)):
    # Струя — светлая середина и сине-серый край: видна и на тёмной, и на
    # светлой карточке (белая струя на светлой теряется).
    core = np.zeros((h, w)); edge = np.zeros((h, w))
    for i in range(n):
        # Гуще справа: x — по квадратному корню.
        fx = x0 + (1 - x0) * np.sqrt(rng.random())
        cx, cy = fx * w, rng.uniform(top, bottom) * h
        L = rng.uniform(*length); wd = rng.uniform(*width); al = rng.uniform(*alpha)
        dx, dy = -np.sin(angle) * L, np.cos(angle) * L
        def draw(d, ss, k_w, cx=cx, cy=cy, dx=dx, dy=dy, wd=wd, al=al):
            steps = 14
            for k in range(steps):  # хвост прозрачнее головы
                t0, t1 = k / steps, (k + 1) / steps
                d.line([((cx + dx * t0) * ss, (cy + dy * t0) * ss), ((cx + dx * t1) * ss, (cy + dy * t1) * ss)],
                       fill=int(255 * al * (0.15 + 0.85 * t1)), width=max(1, int(wd * k_w * ss * (0.6 + 0.4 * t1))))
        edge = np.maximum(edge, ss_mask(w, h, lambda d, ss: draw(d, ss, 1.5)))
        core = np.maximum(core, ss_mask(w, h, lambda d, ss: draw(d, ss, 0.6)))
    # Мягче к левому краю и к низу.
    y, x = grid(h, w)
    fade = smoothstep(0, 0.35 * w, x) * smoothstep(h, h * 0.88, y)
    lay = (np.zeros((h, w, 3)) + col(rim), edge * fade)
    return over(lay, (np.zeros((h, w, 3)) + col(color), core * fade))

def glow(layer, sigma, strength, color):
    rgb, a = layer
    g = np.clip(gblur(a, sigma) * strength, 0, 1)
    grgb = np.zeros_like(rgb); grgb[:] = col(color)
    return over((grgb, g * 0.6), layer)

if not only or 'rain' in only:
    rng = np.random.default_rng(21)
    save('rain', glow(streaks(rng, 120), 3, 0.6, (150, 178, 222)))

if not only or 'rain_heavy' in only:
    rng = np.random.default_rng(22)
    lay = glow(streaks(rng, 260, length=(130, 300), width=(2.5, 4.5), angle=0.36, top=0.25, alpha=(0.5, 0.95)), 3, 0.6, (150, 178, 222))
    cl = bank(rng, clusters=((780, 0.5), (1260, 0.62)), base=360, soft=4, **STORM)
    save('rain_heavy', over(lay, cl))

# ── Капли ──
def drops(rng, n, w=W, h=H):
    rgb = np.zeros((h, w, 3)); a = np.zeros((h, w))
    body = np.zeros((h, w)); hl = np.zeros((h, w)); trail = np.zeros((h, w))
    ang = 0.18
    for i in range(n):
        fx = 0.28 + 0.72 * np.sqrt(rng.random())
        cx, cy = fx * w, rng.uniform(0.08, 0.9) * h
        r = rng.uniform(10, 20)
        def d_body(d, ss, cx=cx, cy=cy, r=r):
            # Капля: круг снизу и острый верх, чуть наклонена.
            pts = []
            for k in range(48):
                t = k / 48 * 2 * np.pi
                px = np.sin(t) * r
                py = -np.cos(t) * r
                if py < 0:  # верх вытянут в острие
                    py *= 1 + 1.4 * (abs(np.cos(t)) ** 3)
                    px *= (abs(np.cos(t)) < 0.98) and (1 - 0.55 * abs(np.cos(t)) ** 2) or 0.2
                rx = px * np.cos(ang) - py * np.sin(ang); ry = px * np.sin(ang) + py * np.cos(ang)
                pts.append(((cx + rx) * ss, (cy + ry) * ss))
            d.polygon(pts, fill=255)
        def d_hl(d, ss, cx=cx, cy=cy, r=r):
            d.ellipse([(cx - r * 0.45) * ss, (cy - r * 0.35) * ss, (cx - r * 0.05) * ss, (cy + r * 0.25) * ss], fill=255)
        L = rng.uniform(40, 110) if rng.random() < 0.6 else 0
        def d_trail(d, ss, cx=cx, cy=cy, r=r, L=L):
            if not L: return
            for k in range(10):
                t0, t1 = k / 10, (k + 1) / 10
                sx, sy = np.sin(ang), -np.cos(ang)
                d.line([((cx + sx * (r * 2.2 + L * t0)) * ss, (cy + sy * (r * 2.2 + L * t0)) * ss),
                        ((cx + sx * (r * 2.2 + L * t1)) * ss, (cy + sy * (r * 2.2 + L * t1)) * ss)],
                       fill=int(150 * (1 - t1)), width=max(1, int(r * 0.35 * ss * (1 - t1 * 0.6))))
        body = np.maximum(body, ss_mask(w, h, d_body)); hl = np.maximum(hl, ss_mask(w, h, d_hl))
        trail = np.maximum(trail, ss_mask(w, h, d_trail))
    y, x = grid(h, w)
    body_rgb = np.zeros((h, w, 3)); body_rgb[:] = col((150, 190, 236))
    # Объём капли: светлее к краю (преломление), блик — белый.
    lay = (np.zeros((h, w, 3)) + col((200, 220, 246)), trail * 0.8)
    lay = over(lay, (body_rgb, body * 0.92))
    edge = np.clip(body - gblur(body, 2.5), 0, 1) * 2.5
    lay = over(lay, (np.zeros((h, w, 3)) + col((228, 240, 255)), np.clip(edge, 0, 1) * body))
    lay = over(lay, (np.ones((h, w, 3)), hl * 0.95))
    fade = smoothstep(0, 0.3 * w, x)
    return lay[0], lay[1] * fade

if not only or 'drops' in only:
    rng = np.random.default_rng(31)
    save('drops', glow(drops(rng, 34), 4, 0.8, (190, 215, 248)))

# ── Снег ──
def flakes(rng, n, sizes, w=W, h=H, branches=3, dots=0, dot_r=(3, 7)):
    m = np.zeros((h, w)); core = np.zeros((h, w))
    for i in range(n):
        fx = 0.25 + 0.75 * np.sqrt(rng.random())
        cx, cy = fx * w, rng.uniform(0.08, 0.92) * h
        r = rng.uniform(*sizes) * (0.6 + 0.4 * fx)
        rot = rng.uniform(0, np.pi / 3)
        segs = snowflake_lines(cx, cy, r, rot, rng, branches)
        wd = max(2.0, r * 0.09)
        def d_out(d, ss, segs=segs, wd=wd):
            for (a0, a1, k) in segs:
                d.line([(a0[0] * ss, a0[1] * ss), (a1[0] * ss, a1[1] * ss)], fill=255, width=int(wd * k * 1.9 * ss))
            for (a0, a1, k) in segs:
                for p in (a1,):
                    rr = wd * k * 0.95 * ss
                    d.ellipse([p[0] * ss - rr, p[1] * ss - rr, p[0] * ss + rr, p[1] * ss + rr], fill=255)
        def d_core(d, ss, segs=segs, wd=wd):
            for (a0, a1, k) in segs:
                d.line([(a0[0] * ss, a0[1] * ss), (a1[0] * ss, a1[1] * ss)], fill=255, width=max(1, int(wd * k * 0.9 * ss)))
        m = np.maximum(m, ss_mask(w, h, d_out)); core = np.maximum(core, ss_mask(w, h, d_core))
    for i in range(dots):
        fx = 0.25 + 0.75 * np.sqrt(rng.random())
        cx, cy = fx * w, rng.uniform(0.05, 0.95) * h
        r = rng.uniform(*dot_r)
        def d_dot(d, ss, cx=cx, cy=cy, r=r):
            d.ellipse([(cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss], fill=255)
        def d_dot_core(d, ss, cx=cx, cy=cy, r=r * 0.55):
            d.ellipse([(cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss], fill=255)
        m = np.maximum(m, gblur(ss_mask(w, h, d_dot), r * 0.15) * 0.9)
        core = np.maximum(core, gblur(ss_mask(w, h, d_dot_core), r * 0.12))
    y, x = grid(h, w)
    fade = smoothstep(0, 0.3 * w, x)
    # Сине-серый край и тень: снежинка видна и на светлой карточке.
    lay = (np.zeros((h, w, 3)) + col((140, 166, 206)), np.clip(gblur(m, 6) * 0.9, 0, 1) * 0.35 * fade)  # свечение
    lay = over(lay, (np.zeros((h, w, 3)) + col((116, 146, 192)), m * fade))        # край
    lay = over(lay, (np.ones((h, w, 3)), core * fade))                                 # белая середина
    return lay

if not only or 'snow_big' in only:
    rng = np.random.default_rng(41)
    save('snow_big', flakes(rng, 26, (22, 62), dots=40, dot_r=(4, 8)))

if not only or 'snow_light' in only:
    rng = np.random.default_rng(42)
    save('snow_light', flakes(rng, 8, (12, 22), branches=2, dots=150, dot_r=(3.5, 8)))

# ── Туман ──
if not only or 'fog' in only:
    rng = np.random.default_rng(51)
    y, x = grid(H, W)
    a = np.zeros((H, W))
    for cy, th, x0, amp in [(0.34, 0.10, 0.30, 0.45), (0.52, 0.12, 0.16, 0.6), (0.70, 0.12, 0.24, 0.7), (0.86, 0.08, 0.10, 0.55)]:
        n = fbm(H, W, rng, octaves=((2, 1.0), (4, 0.6), (8, 0.3)), stretch=(0.6, 1.2))
        wob = (fbm(H, W, rng, octaves=((2, 1.0), (3, 0.5)), stretch=(0.6, 1)) - 0.5) * 0.12
        band = np.exp(-((y / H - cy - wob) / th) ** 2)
        env = smoothstep(x0 * W, (x0 + 0.3) * W, x) * smoothstep(W * 1.0, W * 0.88, x)
        a = 1 - (1 - a) * (1 - np.clip(band * env * amp * 1.2 * (0.35 + 0.65 * n), 0, 1))
    a = gblur(a, 6)
    # Холодный серо-голубой, книзу темнее: виден на светлой и тёмной карточке.
    rgb = np.zeros((H, W, 3)); rgb[:] = col((196, 207, 224))
    rgb = lerp(rgb, col((132, 148, 176)), (y / H)[..., None] * 0.8)
    save('fog', (rgb, a))

# ── Солнце ──
def sun(core, mid, glowc, rays=0, size=S, seed=1):
    y, x = grid(size, size)
    c = size / 2; d = np.hypot(x - c, y - c) / (size / 2)
    R = 0.40
    disc = smoothstep(R + 0.004, R - 0.004, d)
    ang = np.arctan2(y - c, x - c)
    halo = np.exp(-((d - R) / 0.16) ** 2) * (d > R) * 0.75 + np.exp(-(d / 0.7) ** 2) * 0.35
    if rays:  # тонкие лучики-искры (морозное солнце)
        rng = np.random.default_rng(seed)
        r = np.zeros_like(d)
        for k in range(rays):
            a0 = k * 2 * np.pi / rays + rng.uniform(-0.08, 0.08)
            da = np.angle(np.exp(1j * (ang - a0)))
            ln = rng.uniform(0.75, 0.95)
            r = np.maximum(r, np.exp(-(da / 0.022) ** 2) * smoothstep(ln, R, d) * (d > R * 0.9))
        halo = np.maximum(halo, r * 0.9)
    halo *= smoothstep(1.0, 0.85, d)
    grad = np.clip(d / R, 0, 1)
    disc_rgb = lerp(np.zeros((size, size, 3)) + col(core), np.zeros((size, size, 3)) + col(mid), (grad ** 3)[..., None])
    lay = (np.zeros((size, size, 3)) + col(glowc), np.clip(halo, 0, 1))
    return over(lay, (disc_rgb, disc))

if not only or 'sun' in only:
    save('sun', sun((255, 252, 236), (255, 226, 150), (255, 196, 110)))
if not only or 'sun_cold' in only:
    save('sun_cold', sun((255, 255, 255), (226, 238, 255), (164, 200, 245), rays=12))

# ── Луна ──
def moon_disc(size, R, rng, cx=None, cy=None, cut=None):
    y, x = grid(size, size)
    cx = size / 2 if cx is None else cx; cy = size / 2 if cy is None else cy
    d = np.hypot(x - cx, y - cy) / R
    disc = smoothstep(1.0 + 1.5 / R, 1.0 - 1.5 / R, d)
    nz = np.sqrt(np.clip(1 - d ** 2, 0, 1))
    maria = fbm(size, size, rng, octaves=((3, 1.0), (6, 0.6), (12, 0.3)))
    fine = fbm(size, size, rng, octaves=((40, 1.0), (80, 0.6), (160, 0.4)))
    tone = 0.78 + 0.18 * nz - 0.50 * gblur(smoothstep(0.36, 0.70, maria), 6) + (fine - 0.5) * 0.10
    # Кратеры: светлый вал, тень внутри (свет сверху слева).
    cr = np.zeros((size, size))
    for _ in range(22):
        a = rng.uniform(0, 2 * np.pi); rr = np.sqrt(rng.random()) * 0.85 * R
        px, py = cx + np.cos(a) * rr, cy + np.sin(a) * rr
        s = R * rng.uniform(0.04, 0.12)
        dd = np.hypot(x - px, y - py) / s
        rim = np.exp(-((dd - 1) / 0.18) ** 2)
        inside = smoothstep(1.0, 0.6, dd)
        sh = ((x - px) + (y - py)) / s  # к нижнему правому — тень
        cr += rim * 0.05 - inside * 0.035 * (1 + 0.6 * np.clip(-sh, -1, 1))
    tone = np.clip(tone + cr, 0, 1)
    base = lerp(np.zeros((size, size, 3)) + col((150, 164, 190)), np.zeros((size, size, 3)) + col((236, 241, 250)), tone[..., None])
    if cut is not None:  # серп: вычесть сдвинутый круг
        ox, oy, orr = cut
        dc = np.hypot(x - ox, y - oy) / orr
        disc *= smoothstep(1.0 - 1.5 / orr, 1.0 + 1.5 / orr, dc)
    return base, disc, d

if not only or 'moon' in only:
    rng = np.random.default_rng(61)
    R = S * 0.26
    base, disc, d = moon_disc(S, R, rng)
    halo = (np.exp(-((d - 1) / 0.30) ** 2) * (d > 1) * 0.40 + np.exp(-(d / 1.6) ** 2) * 0.12) * smoothstep(1.9, 1.5, d)
    lay = (np.zeros((S, S, 3)) + col((190, 208, 236)), np.clip(halo, 0, 1))
    save('moon', over(lay, (base, disc)))

# ── Ночь, облачно: месяц за облаками ──
def stars(rng, n, w, h, x0=0.35):
    m = np.zeros((h, w))
    for i in range(n):
        fx = x0 + (1 - x0) * rng.random()
        cx, cy = fx * w, rng.uniform(0.05, 0.6) * h
        r = rng.uniform(1.2, 2.8)
        def d(dr, ss, cx=cx, cy=cy, r=r):
            dr.ellipse([(cx - r) * ss, (cy - r) * ss, (cx + r) * ss, (cy + r) * ss], fill=255)
        mm = ss_mask(w, h, d)
        m = np.maximum(m, mm + gblur(mm, r * 2) * 1.5)
    return np.clip(m, 0, 1)

if not only or 'crescent_clouds' in only:
    rng = np.random.default_rng(71)
    R = 92; cx, cy = 1480, 200
    big = np.zeros((H, W, 3)); bd = np.zeros((H, W))
    mb, md, dd = moon_disc(max(W, H), R, rng, cx=cx, cy=cy, cut=(cx + R * 0.55, cy - R * 0.35, R * 0.92))
    mb = mb[:H, :W]; md = md[:H, :W]; dd = dd[:H, :W]
    halo = np.clip(gblur(md, 28) * 0.9 + gblur(md, 70) * 0.5, 0, 1) * 0.6
    lay = (np.zeros((H, W, 3)) + col((236, 242, 252)), stars(rng, 22, W, H) * 0.9)
    lay = over(lay, (np.zeros((H, W, 3)) + col((190, 208, 236)), np.clip(halo, 0, 1)))
    lay = over(lay, (mb, md))
    cl = bank(rng, clusters=((760, 0.7), (1250, 0.85)), base=640, soft=4, **NIGHT)
    save('crescent_clouds', over(lay, cl))

# ── Гроза ──
def bolt(rng, x0, y0, length, w=W, h=H):
    pts = [(x0, y0)]; x, y = x0, y0; branches = []
    steps = 9
    for i in range(steps):
        x += rng.uniform(-55, 42); y += length / steps
        pts.append((x, y))
        if i in (2, 4) :
            bx, by = x, y; bp = [(bx, by)]
            for j in range(3):
                bx += rng.uniform(25, 55) * (1 if i == 2 else -1); by += length / steps * 0.8
                bp.append((bx, by))
            branches.append(bp)
    def d_core(d, ss):
        d.line([(px * ss, py * ss) for px, py in pts], fill=255, width=int(11 * ss), joint='curve')
        for bp in branches:
            d.line([(px * ss, py * ss) for px, py in bp], fill=255, width=int(5 * ss), joint='curve')
    return ss_mask(w, h, d_core)

if not only or 'thunder' in only:
    rng = np.random.default_rng(81)
    lay = streaks(rng, 70, top=0.35, alpha=(0.3, 0.6), length=(70, 160))
    b = bolt(rng, 1330, 360, 390)
    lay = over(lay, (np.zeros((H, W, 3)) + col((255, 226, 130)), np.clip(gblur(b, 18) * 2.6, 0, 1) * 0.85))
    lay = over(lay, (np.zeros((H, W, 3)) + col((255, 250, 222)), b))
    cl = bank(rng, clusters=((780, 0.6), (1260, 0.78)), base=400, soft=4, **STORM)
    save('thunder', over(lay, cl))

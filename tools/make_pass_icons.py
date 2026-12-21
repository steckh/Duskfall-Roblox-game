import math, random, sys, os
from PIL import Image, ImageDraw, ImageFilter, ImageChops

S = 1024
OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)
C = S / 2


def lerp(a, b, t):
    return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))


def lighten(c, t):
    return lerp(c, (255, 255, 255), t)


def darken(c, t):
    return lerp(c, (0, 0, 0), t)


def background(col):
    im = Image.new("RGB", (S, S), darken(col, 0.93))
    d = ImageDraw.Draw(im)
    steps = 60
    for i in range(steps):
        t = i / steps
        r = S * 0.75 * (1 - t)
        c = lerp(darken(col, 0.93), darken(col, 0.45), t ** 1.6)
        d.ellipse([C - r, C - r * 0.95 - 20, C + r, C + r * 0.95 - 20], fill=c)
    im = im.filter(ImageFilter.GaussianBlur(30))
    # faint dust
    rnd = random.Random(hash(col) & 0xffff)
    dust = Image.new("L", (S, S), 0)
    dd = ImageDraw.Draw(dust)
    for _ in range(70):
        x, y = rnd.uniform(90, S - 90), rnd.uniform(90, S - 90)
        rr = rnd.uniform(2, 6)
        dd.ellipse([x - rr, y - rr, x + rr, y + rr], fill=rnd.randint(40, 120))
    dust = dust.filter(ImageFilter.GaussianBlur(2))
    im.paste(Image.new("RGB", (S, S), lighten(col, 0.4)), mask=dust)
    return im


def frame(im, col):
    gold = (222, 178, 96)
    d = ImageDraw.Draw(im)
    # outer vignette edge
    edge = Image.new("L", (S, S), 255)
    ImageDraw.Draw(edge).rounded_rectangle([40, 40, S - 40, S - 40], 90, fill=0)
    edge = edge.filter(ImageFilter.GaussianBlur(40))
    im.paste((0, 0, 0), mask=edge)
    d.rounded_rectangle([28, 28, S - 28, S - 28], 96, outline=darken(gold, 0.55), width=22)
    d.rounded_rectangle([32, 32, S - 32, S - 32], 92, outline=gold, width=10)
    d.rounded_rectangle([58, 58, S - 58, S - 58], 72, outline=darken(gold, 0.35), width=4)
    # corner gems
    for (x, y) in [(C, 36), (C, S - 36), (36, C), (S - 36, C)]:
        r = 22
        d.polygon([(x, y - r), (x + r, y), (x, y + r), (x - r, y)], fill=gold, outline=darken(gold, 0.6))
        r = 10
        d.polygon([(x, y - r), (x + r, y), (x, y + r), (x - r, y)], fill=lighten(col, 0.3))
    return im


def mask_of(draw_fn):
    m = Image.new("L", (S, S), 0)
    draw_fn(ImageDraw.Draw(m))
    return m


def vgrad(top, bottom, y0=150, y1=870):
    g = Image.new("RGB", (1, 256))
    for i in range(256):
        g.putpixel((0, i), lerp(top, bottom, i / 255))
    g = g.resize((S, y1 - y0))
    full = Image.new("RGB", (S, S), bottom)
    full.paste(Image.new("RGB", (S, y0), top), (0, 0))
    full.paste(g, (0, y0))
    return full


def emblem(im, mask, top, bottom, glow, glow_r=38, glow_k=1.0, outline=True):
    # glow
    gm = mask.filter(ImageFilter.GaussianBlur(glow_r))
    if glow_k != 1.0:
        gm = gm.point(lambda v: min(255, int(v * glow_k)))
    im.paste(glow, mask=gm)
    if outline:
        om = mask.filter(ImageFilter.MaxFilter(13))
        im.paste((12, 8, 14), mask=om)
    im.paste(vgrad(top, bottom), mask=mask)
    return im


def rim(im, mask, col, dx=-6, dy=-8, strength=150):
    # thin highlight on the upper-left edges
    shifted = ImageChops.offset(mask, dx, dy)
    edge = ImageChops.subtract(mask, shifted).filter(ImageFilter.GaussianBlur(1.5))
    edge = edge.point(lambda v: min(255, v * strength // 100))
    im.paste(col, mask=edge)


def xf(pts, ang=0, sc=1, tx=C, ty=C):
    ca, sa = math.cos(ang), math.sin(ang)
    return [(tx + (x * ca - y * sa) * sc, ty + (x * sa + y * ca) * sc) for x, y in pts]


def crescent(cx, cy, r, a0, a1, width, n=80, taper=1.0):
    outer, inner = [], []
    for i in range(n + 1):
        t = i / n
        a = a0 + (a1 - a0) * t
        w = width * (math.sin(math.pi * t) ** taper)
        outer.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        inner.append((cx + math.cos(a) * (r - w), cy + math.sin(a) * (r - w)))
    return outer + inner[::-1]


def sparkles(im, col, n, seed, area=(170, 170, 854, 854), big=False):
    rnd = random.Random(seed)
    lay = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(lay)
    for _ in range(n):
        x, y = rnd.uniform(area[0], area[2]), rnd.uniform(area[1], area[3])
        r = rnd.uniform(10, 30 if big else 20)
        w = r * 0.18
        d.polygon([(x, y - r), (x + w, y - w), (x + r, y), (x + w, y + w), (x, y + r), (x - w, y + w), (x - r, y), (x - w, y - w)], fill=255)
    glow = lay.filter(ImageFilter.GaussianBlur(8))
    im.paste(col, mask=glow)
    im.paste(lighten(col, 0.7), mask=lay)


def motes(im, col, pts, rmin=8, rmax=18, seed=1):
    rnd = random.Random(seed)
    lay = Image.new("L", (S, S), 0)
    d = ImageDraw.Draw(lay)
    for x, y in pts:
        r = rnd.uniform(rmin, rmax)
        d.ellipse([x - r, y - r, x + r, y + r], fill=255)
    im.paste(col, mask=lay.filter(ImageFilter.GaussianBlur(14)))
    im.paste(col, mask=lay.filter(ImageFilter.GaussianBlur(5)))
    core = lay.filter(ImageFilter.MinFilter(7))
    im.paste(lighten(col, 0.75), mask=core)


def finish(im, name):
    im = im.resize((512, 512), Image.LANCZOS)
    im.save(os.path.join(OUT, name + ".png"))


# ---------------- emblems ----------------

def hero_bust(d, cx=C, cy=C + 90, s=1.0):
    d.ellipse([cx - 95 * s, cy - 300 * s, cx + 95 * s, cy - 110 * s], fill=255)
    d.chord([cx - 230 * s, cy - 110 * s, cx + 230 * s, cy + 330 * s], 180, 360, fill=255)
    d.rectangle([cx - 230 * s, cy + 108 * s, cx + 230 * s, cy + 170 * s], fill=255)


def reaper():
    col = (150, 110, 220)
    im = background(col)
    tx, ty = C + 130, C - 310
    cx, cy, r = tx, ty + 290, 290
    outer, inner = [], []
    n = 80
    for k in range(n + 1):
        t = k / n
        a = math.radians(-90 - 105 * t)
        w = 8 + 120 * (1 - t) ** 0.9
        outer.append((cx + math.cos(a) * r, cy + math.sin(a) * r))
        inner.append((cx + math.cos(a) * (r - w), cy + math.sin(a) * (r - w)))
    blade = outer + inner[::-1]
    bm = mask_of(lambda d: d.polygon(blade, fill=255))
    sm = mask_of(lambda d: d.line([(tx + 10, ty - 30), (C - 170, C + 370)], fill=255, width=38))
    cap = mask_of(lambda d: d.ellipse([tx - 40, ty - 40, tx + 40, ty + 40], fill=255))
    full = ImageChops.lighter(ImageChops.lighter(bm, sm), cap)
    emblem(im, full, (235, 230, 245), (120, 100, 140), (130, 255, 170), 44, 1.2)
    im.paste(vgrad((235, 255, 240), (80, 130, 105)), mask=bm)
    edge = ImageChops.subtract(bm, ImageChops.offset(bm, 0, -12)).filter(ImageFilter.GaussianBlur(2))
    im.paste((200, 255, 215), mask=edge)
    rim(im, bm, (255, 255, 255))
    im.paste(vgrad((120, 90, 160), (45, 30, 65)), mask=sm)
    rim(im, sm, (200, 170, 255))
    im.paste(vgrad((255, 225, 150), (140, 95, 40)), mask=cap)
    motes(im, (130, 255, 170), [(250, 760), (760, 300), (680, 760), (260, 300), (790, 600), (420, 560)], 6, 14, 3)
    return frame(im, col)


def tempest():
    col = (70, 170, 255)
    im = background(col)
    bolt = [(0, -330), (-150, 20), (-30, 20), (-110, 330), (160, -60), (30, -60), (130, -330)]
    bm = mask_of(lambda d: d.polygon(xf(bolt, math.radians(8), 1, C, C), fill=255))
    # swirl rings
    sw = mask_of(lambda d: [d.polygon(crescent(C, C, r, math.radians(a), math.radians(a + 200), 26), fill=255)
                            for r, a in [(360, 150), (300, -30)]])
    im.paste((90, 200, 255), mask=sw.filter(ImageFilter.GaussianBlur(10)))
    im.paste((180, 235, 255), mask=sw)
    emblem(im, bm, (255, 255, 255), (110, 200, 255), (110, 210, 255), 45, 1.3)
    rim(im, bm, (255, 255, 255))
    sparkles(im, (150, 220, 255), 7, 4)
    return frame(im, col)


def gunslinger():
    col = (230, 160, 70)
    im = background(col)
    parts = [
        [(-300, -95), (120, -95), (120, -35), (-300, -35)],          # barrel
        [(-300, -120), (-270, -120), (-270, -95), (-300, -95)],       # front sight
        [(40, -130), (230, -130), (250, -20), (40, -20)],             # frame/cylinder block
        [(150, -40), (250, -40), (330, 230), (210, 250), (150, 60)],  # grip
        [(230, -150), (290, -190), (300, -165), (250, -120)],         # hammer
    ]
    m = mask_of(lambda d: [d.polygon(xf(p, math.radians(-12), 1.05, C - 20, C + 10), fill=255) for p in parts])
    guard = mask_of(lambda d: d.arc([C + 0, C - 40, C + 150, C + 120], 10, 190, fill=255, width=22))
    m = ImageChops.lighter(m, guard.rotate(12, center=(C, C)))
    emblem(im, m, (240, 225, 200), (110, 95, 85), (255, 170, 70), 36)
    # cylinder
    cyl = mask_of(lambda d: d.ellipse([C + 20, C - 110, C + 160, C + 30], fill=255))
    im.paste(vgrad((255, 220, 150), (150, 100, 40)), mask=cyl)
    rim(im, m, (255, 255, 255))
    # grip wood
    gm = mask_of(lambda d: d.polygon(xf(parts[3], math.radians(-12), 1.05, C - 20, C + 10), fill=255)).filter(ImageFilter.MinFilter(9))
    im.paste(vgrad((170, 100, 50), (80, 40, 20)), mask=gm)
    # muzzle flash
    fl = mask_of(lambda d: d.polygon(xf([(-330, -65), (-430, -140), (-380, -70), (-470, -60), (-380, -45), (-420, 20)], math.radians(-12), 1.05, C - 20, C + 10), fill=255))
    emblem(im, fl, (255, 250, 200), (255, 150, 40), (255, 180, 60), 30, 1.4, outline=False)
    return frame(im, col)


def grimoire():
    col = (190, 120, 255)
    im = background(col)
    L = [(-20, -40), (-330, -110), (-330, 240), (-20, 300)]
    R = [(20, -40), (330, -110), (330, 240), (20, 300)]
    cover = mask_of(lambda d: d.polygon([(-350 + C, -80 + C + 40), (C, 0 + C + 40), (350 + C, -80 + C + 40), (350 + C, 280 + C + 40), (C, 350 + C + 40), (-350 + C, 280 + C + 40)], fill=255))
    emblem(im, cover, (120, 60, 160), (50, 20, 70), (190, 120, 255), 40)
    pages = mask_of(lambda d: [d.polygon(xf(p, 0, 1, C, C + 40), fill=255) for p in (L, R)])
    im.paste(vgrad((255, 245, 225), (200, 180, 150)), mask=pages)
    # lines on pages
    d = ImageDraw.Draw(im)
    for side in (-1, 1):
        for i in range(5):
            y = C + 40 + 10 + i * 45
            d.line([(C + side * 60, y + 0), (C + side * 280, y - 50)], fill=(170, 140, 190), width=7)
    # rune
    rune = mask_of(lambda d: (
        d.ellipse([C - 150, C - 380, C + 150, C - 80], outline=255, width=16),
        d.ellipse([C - 105, C - 335, C + 105, C - 125], outline=255, width=8),
        d.polygon([(C, C - 370), (C + 26, C - 256), (C + 140, C - 230), (C + 26, C - 204), (C, C - 90), (C - 26, C - 204), (C - 140, C - 230), (C - 26, C - 256)], fill=255),
    ))
    emblem(im, rune, (255, 240, 255), (220, 160, 255), (200, 120, 255), 34, 1.6, outline=False)
    sparkles(im, (210, 160, 255), 6, 5)
    return frame(im, col)


def sword_shape():
    return [
        [(-26, -380), (0, -430), (26, -380), (26, 120), (-26, 120)],  # blade
        [(-120, 120), (120, 120), (130, 155), (-130, 155)],          # guard
        [(-18, 155), (18, 155), (18, 300), (-18, 300)],              # grip
    ]


def armory():
    col = (255, 200, 100)
    im = background(col)
    m = Image.new("L", (S, S), 0)
    for ang in (-40, 40):
        mm = mask_of(lambda d: [d.polygon(xf(p, math.radians(ang), 1.0, C, C + 30), fill=255) for p in sword_shape()])
        pom = mask_of(lambda d: d.ellipse([C - 34, C + 300 - 34, C + 34, C + 300 + 34], fill=255)).rotate(-ang, center=(C, C + 30))
        m = ImageChops.lighter(m, ImageChops.lighter(mm, pom))
    emblem(im, m, (255, 250, 235), (150, 150, 170), (255, 200, 100), 40, 1.2)
    rim(im, m, (255, 255, 255))
    # shield behind? a small crest gem in the middle
    gem = mask_of(lambda d: d.polygon([(C, C - 30), (C + 50, C + 30), (C, C + 90), (C - 50, C + 30)], fill=255))
    emblem(im, gem, (255, 160, 160), (170, 20, 40), (255, 90, 90), 20, 1.2)
    sparkles(im, (255, 220, 140), 6, 6)
    return frame(im, col)


def lantern():
    col = (190, 150, 255)
    im = background(col)
    body = mask_of(lambda d: (
        d.ellipse([C - 50, C - 390, C + 50, C - 290], outline=255, width=22),
        d.polygon([(C - 120, C - 220), (C - 60, C - 300), (C + 60, C - 300), (C + 120, C - 220)], fill=255),
        d.rectangle([C - 150, C - 230, C + 150, C - 195], fill=255),
        d.rectangle([C - 150, C + 230, C + 150, C + 270], fill=255),
        d.polygon([(C - 110, C + 270), (C + 110, C + 270), (C + 70, C + 320), (C - 70, C + 320)], fill=255),
        [d.rectangle([C + x - 14, C - 200, C + x + 14, C + 235], fill=255) for x in (-135, 135)],
    ))
    glass = mask_of(lambda d: d.rectangle([C - 120, C - 195, C + 120, C + 230], fill=255))
    im.paste((150, 110, 230), mask=glass.filter(ImageFilter.GaussianBlur(60)))
    im.paste(vgrad((120, 90, 200), (60, 40, 110)), mask=glass)
    flame = mask_of(lambda d: d.polygon(
        [(C + 90 * math.sin(math.pi * u) * (1 - u) ** 0.3 * (1 if s > 0 else -1), C + 160 - 330 * u)
         for s, rng in ((1, range(0, 41)), (-1, range(40, -1, -1))) for u in [i / 40 for i in rng]], fill=255))
    emblem(im, flame, (255, 255, 240), (200, 140, 255), (220, 170, 255), 50, 1.8, outline=False)
    core = flame.filter(ImageFilter.MinFilter(41)).filter(ImageFilter.GaussianBlur(10))
    im.paste((255, 255, 255), mask=core)
    emblem(im, body, (255, 225, 150), (140, 95, 40), (190, 150, 255), 20, 0.5)
    rim(im, body, (255, 245, 210))
    motes(im, (210, 180, 255), [(270, 300), (760, 380), (300, 700), (740, 720), (230, 520)], 5, 12, 7)
    return frame(im, col)


def heart_pts(cx, cy, s):
    pts = []
    for i in range(120):
        t = i / 120 * 2 * math.pi
        x = 16 * math.sin(t) ** 3
        y = 13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t)
        pts.append((cx + x * s, cy - y * s))
    return pts


def supporter():
    col = (255, 140, 60)
    im = background(col)
    # flames behind
    fl = mask_of(lambda d: [d.polygon([(C + dx - 60, C - 40), (C + dx, C - 40 - h), (C + dx + 60, C - 40)], fill=255)
                            for dx, h in [(-170, 250), (-80, 330), (0, 380), (80, 330), (170, 250)]])
    fl = fl.filter(ImageFilter.GaussianBlur(12))
    im.paste((255, 120, 40), mask=fl)
    hm = mask_of(lambda d: d.polygon(heart_pts(C, C + 60, 19), fill=255))
    emblem(im, hm, (255, 200, 120), (190, 50, 30), (255, 130, 50), 45, 1.3)
    inner = mask_of(lambda d: d.polygon(heart_pts(C, C + 40, 10), fill=255)).filter(ImageFilter.GaussianBlur(12))
    im.paste((255, 240, 190), mask=inner)
    rim(im, hm, (255, 245, 210))
    sparkles(im, (255, 200, 120), 7, 8)
    return frame(im, col)


def slash(col, top, bottom, glow, seed, prism=False, extra=None):
    im = background(col)
    arcs = [(C + 140, C + 160, 420, 190, 300, 95), (C + 200, C + 230, 330, 200, 290, 50)]
    m = Image.new("L", (S, S), 0)
    for cx, cy, r, a0, a1, w in arcs:
        mm = mask_of(lambda d: d.polygon(crescent(cx, cy, r, math.radians(a0), math.radians(a1), w, taper=1.2), fill=255))
        m = ImageChops.lighter(m, mm)
    if prism:
        gm = m.filter(ImageFilter.GaussianBlur(40))
        hues = [(255, 80, 80), (255, 200, 60), (90, 255, 120), (70, 170, 255), (190, 90, 255)]
        band = Image.new("RGB", (S, S))
        bd = ImageDraw.Draw(band)
        for i in range(S):
            t = i / S * (len(hues) - 1)
            k = int(t)
            c = lerp(hues[k], hues[min(k + 1, len(hues) - 1)], t - k)
            bd.line([(i, 0), (i - S, S)], fill=c, width=3)
            bd.line([(i + S, 0), (i, S)], fill=c, width=3)
        im.paste(band, mask=gm)
        im.paste((10, 8, 12), mask=m.filter(ImageFilter.MaxFilter(11)))
        im.paste(band.point(lambda v: min(255, v + 60)), mask=m)
    else:
        emblem(im, m, top, bottom, glow, 45, 1.5)
    core = m.filter(ImageFilter.MinFilter(31)).filter(ImageFilter.GaussianBlur(6))
    im.paste((255, 255, 255), mask=core)
    if extra:
        extra(im)
    sparkles(im, glow if not prism else (255, 255, 255), 6, seed)
    return frame(im, col)


def aura(col, ringfn, seed):
    im = background(col)
    behind = Image.new("RGB", (S, S))
    ringfn(im, "behind")
    hm = mask_of(lambda d: hero_bust(d, C, C + 170, 1.0))
    emblem(im, hm, (60, 55, 75), (20, 18, 28), lighten(col, 0.1), 30, 1.0, outline=False)
    rim(im, hm, lighten(col, 0.4), -8, -10, 200)
    ringfn(im, "front")
    return frame(im, col)


def wisps(im, layer):
    col = (150, 90, 230)
    if layer == "behind":
        m = mask_of(lambda d: [d.polygon(crescent(C + dx, C + dy, r, math.radians(a), math.radians(a + 120), 40), fill=255)
                               for dx, dy, r, a in [(0, 0, 330, 200), (0, 40, 300, 20), (0, -20, 360, 100), (0, 10, 280, 280)]])
        im.paste((40, 20, 70), mask=m.filter(ImageFilter.MaxFilter(15)))
        im.paste(col, mask=m.filter(ImageFilter.GaussianBlur(18)))
        im.paste((90, 50, 150), mask=m)
    else:
        motes(im, (190, 140, 255), [(250, 300), (780, 350), (220, 620), (800, 640), (520, 170)], 8, 16, 9)


def ember_crown(im, layer):
    if layer == "behind":
        return
    cx, cy, rx, ry = C, C - 280, 170, 50
    m = mask_of(lambda d: d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], outline=255, width=22))
    fl = mask_of(lambda d: [d.polygon([(cx + rx * math.cos(a) - 28, cy + ry * math.sin(a)),
                                       (cx + rx * math.cos(a), cy + ry * math.sin(a) - 120 - 40 * math.sin(a)),
                                       (cx + rx * math.cos(a) + 28, cy + ry * math.sin(a))], fill=255)
                            for a in [i * 2 * math.pi / 9 for i in range(9)]])
    emblem(im, fl, (255, 250, 200), (255, 100, 30), (255, 130, 40), 30, 1.6, outline=False)
    emblem(im, m, (255, 230, 140), (220, 110, 30), (255, 150, 50), 25, 1.3, outline=False)
    motes(im, (255, 150, 60), [(300, 260), (720, 240), (260, 480), (770, 500), (420, 150), (610, 130)], 5, 11, 10)


def soul_motes(im, layer):
    col = (120, 240, 230)
    pts = []
    for i in range(12):
        a = i / 12 * 2 * math.pi
        pts.append((C + 330 * math.cos(a), C + 40 + 130 * math.sin(a)))
    front = [p for p in pts if p[1] > C + 40]
    back = [p for p in pts if p[1] <= C + 40]
    if layer == "behind":
        orbit = mask_of(lambda d: d.ellipse([C - 330, C - 90, C + 330, C + 170], outline=255, width=6))
        im.paste((60, 160, 160), mask=orbit.filter(ImageFilter.GaussianBlur(4)))
        motes(im, col, back, 14, 22, 11)
    else:
        motes(im, col, front, 18, 28, 12)


def trail(col, kind, seed):
    im = background(col)
    path = [(220 + t * 560, 780 - t * 560 + 140 * math.sin(t * math.pi)) for t in [i / 60 for i in range(61)]]

    def ribbon(width_fn):
        up, dn = [], []
        for i in range(len(path) - 1):
            (x0, y0), (x1, y1) = path[i], path[i + 1]
            dx, dy = x1 - x0, y1 - y0
            L = math.hypot(dx, dy)
            nx, ny = -dy / L, dx / L
            w = width_fn(i / (len(path) - 1))
            up.append((x0 + nx * w, y0 + ny * w))
            dn.append((x0 - nx * w, y0 - ny * w))
        return up + dn[::-1]

    rib = mask_of(lambda d: d.polygon(ribbon(lambda t: 8 + 70 * t ** 1.3), fill=255))
    head = path[-1]
    if kind == "prism":
        hues = [(255, 80, 80), (255, 190, 60), (100, 255, 120), (70, 170, 255), (190, 90, 255)]
        for k, h in enumerate(hues):
            off = (k - 2) * 26
            bm = mask_of(lambda d: d.polygon(ribbon(lambda t: (8 + 22 * t)), fill=255))
            bm = ImageChops.offset(bm, int(off * 0.7), int(off * 0.7))
            im.paste(h, mask=bm.filter(ImageFilter.GaussianBlur(16)))
            im.paste(lighten(h, 0.25), mask=bm)
        motes(im, (255, 255, 255), [head], 40, 40, 1)
        sparkles(im, (255, 255, 255), 6, seed)
    elif kind == "star":
        emblem(im, rib.point(lambda v: v * 3 // 4), (230, 245, 255), (90, 140, 255), (120, 170, 255), 40, 1.3, outline=False)
        star = mask_of(lambda d: d.polygon([(head[0] + (90 if i % 2 == 0 else 36) * math.cos(-math.pi / 2 + i * math.pi / 5),
                                             head[1] + (90 if i % 2 == 0 else 36) * math.sin(-math.pi / 2 + i * math.pi / 5)) for i in range(10)], fill=255))
        emblem(im, star, (255, 255, 255), (170, 210, 255), (160, 200, 255), 40, 2.0)
        sparkles(im, (190, 215, 255), 12, seed, big=True)
    elif kind == "comet":
        emblem(im, rib, (255, 240, 180), (230, 80, 20), (255, 120, 40), 45, 1.5, outline=False)
        hm = mask_of(lambda d: d.ellipse([head[0] - 85, head[1] - 85, head[0] + 85, head[1] + 85], fill=255))
        emblem(im, hm, (255, 255, 230), (255, 170, 60), (255, 150, 50), 60, 2.2, outline=False)
        motes(im, (255, 160, 60), [(path[i][0] + random.Random(i).uniform(-60, 60), path[i][1] + random.Random(i * 7).uniform(-60, 60)) for i in range(5, 50, 6)], 5, 12, 13)
    elif kind == "shadow":
        for k, t in enumerate([0.25, 0.5, 0.75, 1.0]):
            px, py = path[int(t * 60)]
            sm = mask_of(lambda d: hero_bust(d, px, py + 150, 0.62))
            a = int(70 + 185 * t)
            sm = sm.point(lambda v: v * a // 255)
            im.paste((150, 90, 230), mask=sm.filter(ImageFilter.GaussianBlur(20)))
            im.paste(lerp((40, 25, 70), (30, 25, 45), t), mask=sm)
            if t == 1.0:
                rim(im, sm, (190, 140, 255), -6, -8, 220)
        motes(im, (170, 110, 255), [(260, 720), (380, 640), (520, 520)], 5, 10, 14)
    return frame(im, col)


ICONS = {
    "Reaper": reaper,
    "Tempest": tempest,
    "Gunslinger": gunslinger,
    "Grimoire": grimoire,
    "Armory": armory,
    "EchoBoost": lantern,
    "Supporter": supporter,
    "SlashGilded": lambda: slash((240, 190, 90), (255, 250, 210), (220, 150, 40), (255, 200, 90), 21),
    "SlashPrism": lambda: slash((200, 140, 255), None, None, None, 22, prism=True),
    "SlashSoulfire": lambda: slash((80, 170, 255), (230, 250, 255), (60, 140, 255), (90, 180, 255), 23),
    "SlashAbyss": lambda: slash((140, 60, 200), (220, 170, 255), (70, 20, 120), (160, 70, 255), 24),
    "AuraShadow": lambda: aura((140, 80, 220), wisps, 31),
    "AuraCrown": lambda: aura((255, 140, 50), ember_crown, 32),
    "AuraSouls": lambda: aura((90, 220, 210), soul_motes, 33),
    "TrailStar": lambda: trail((110, 150, 255), "star", 41),
    "TrailRainbow": lambda: trail((190, 120, 255), "prism", 42),
    "TrailComet": lambda: trail((255, 130, 50), "comet", 43),
    "TrailShadow": lambda: trail((130, 80, 210), "shadow", 44),
}

only = sys.argv[2:] or list(ICONS)
for k in only:
    finish(ICONS[k](), k)
    print("ok", k)

# contact sheet
files = [k for k in ICONS if os.path.exists(os.path.join(OUT, k + ".png"))]
cols = 6
rows = (len(files) + cols - 1) // cols
sheet = Image.new("RGB", (cols * 256, rows * 256), (10, 10, 12))
for i, k in enumerate(files):
    sheet.paste(Image.open(os.path.join(OUT, k + ".png")).resize((256, 256), Image.LANCZOS), ((i % cols) * 256, (i // cols) * 256))
sheet.save(os.path.join(OUT, "_sheet.png"))

#!/usr/bin/env python3
"""The Hollow Theater's pictures (T-639): six portraits whose faces someone has cut out, the stage's night sky and
three playbills. Painted here with numpy and PIL: our own work.

    python3 tools/make_theater_pictures.py [out folder]
"""
import math
import os
import sys

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "assets", "ours", "textures", "th_pictures", "textures")
FONT = sys.argv[2] if len(sys.argv) > 2 else None


def fbm(rng, w, h, cells=4, octaves=5):
    out = np.zeros((h, w), np.float32); a = 1.0; t = 0.0
    for o in range(octaves):
        c = cells * 2 ** o
        g = rng.random((max(2, c * h // w) + 2, c + 2)).astype(np.float32)
        out += a * cv2.resize(g, (w, h), interpolation=cv2.INTER_CUBIC); t += a; a *= 0.55
    return np.clip(out / t, 0, 1)


def strokes(img, rng, n, size, jitter=10):
    """Lays the picture down again in brush dabs that follow its forms."""
    h, w = img.shape[:2]
    g = cv2.GaussianBlur(cv2.cvtColor(img, cv2.COLOR_RGB2GRAY), (0, 0), 6)
    gx, gy = cv2.Sobel(g, cv2.CV_32F, 1, 0), cv2.Sobel(g, cv2.CV_32F, 0, 1)
    out = img.copy()
    for _ in range(n):
        x, y = int(rng.integers(0, w)), int(rng.integers(0, h))
        a = math.degrees(math.atan2(gy[y, x], gx[y, x])) + 90 + rng.normal(0, 14) if abs(gx[y, x]) + abs(gy[y, x]) > 2 else rng.uniform(60, 120)
        c = np.clip(img[y, x].astype(np.float32) + rng.normal(0, jitter, 3) + rng.normal(0, jitter), 0, 255)
        cv2.ellipse(out, (x, y), (int(size * rng.uniform(1.4, 3.4)), max(1, int(size * rng.uniform(0.3, 0.6)))), a, 0, 360, [float(v) for v in c], -1, cv2.LINE_AA)
    return out


def age(img, rng, varnish=0.55, cut=None):
    h, w = img.shape[:2]
    f = img.astype(np.float32) / 255.0
    f *= np.array([1.0, 0.86, 0.62], np.float32) * (1 - varnish) + varnish * np.array([0.72, 0.52, 0.3], np.float32)
    crack = np.abs(fbm(rng, w, h, 14, 4) - 0.5)
    f *= (1 - 0.45 * np.clip(1 - crack / 0.008, 0, 1))[..., None]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    edge = np.minimum(np.minimum(xx, w - xx) / w, np.minimum(yy, h - yy) / h)
    f *= (0.4 + 0.6 * np.clip(edge / 0.14, 0, 1))[..., None]
    damp = np.clip((yy / h - 0.55 + 0.5 * (fbm(rng, w, h, 3, 4) - 0.5)) * 2.4, 0, 1)
    f = f * (1 - 0.5 * damp[..., None]) + np.array([0.05, 0.055, 0.04], np.float32) * 0.5 * damp[..., None]
    lost = fbm(rng, w, h, 7, 5) > 0.74
    f[lost] = f[lost] * 0.2 + np.array([0.42, 0.36, 0.27], np.float32) * 0.5
    if cut is not None:   # the face, cut out with a knife: black behind, a pale torn edge of canvas
        cx, cy, rx, ry = cut
        ang = np.arctan2((yy - cy) / ry, (xx - cx) / rx)
        rad = np.hypot((xx - cx) / rx, (yy - cy) / ry) + 0.10 * np.sin(ang * 5 + cx) + 0.06 * np.sin(ang * 11)
        hole = rad < 1.0
        rim = (rad >= 1.0) & (rad < 1.09)
        f[hole] = 0.012
        f[rim] = np.array([0.58, 0.5, 0.38], np.float32) * (0.7 + 0.3 * np.sin(ang[rim] * 40)[:, None])
        for k in range(3):   # the slashes that began it
            a = rng.uniform(0, math.pi)
            p0 = (int(cx - math.cos(a) * rx * 1.7), int(cy - math.sin(a) * ry * 1.7)); p1 = (int(cx + math.cos(a) * rx * 1.6), int(cy + math.sin(a) * ry * 1.6))
            cv2.line(f, p0, p1, (0.02, 0.02, 0.02), 4, cv2.LINE_AA); cv2.line(f, (p0[0] + 3, p0[1]), (p1[0] + 3, p1[1]), (0.5, 0.43, 0.32), 1, cv2.LINE_AA)
    return (np.clip(f * 1.55, 0, 1) * 255).astype(np.uint8)


def ell(d, c, rx, ry, col):
    d.ellipse([c[0] - rx, c[1] - ry, c[0] + rx, c[1] + ry], fill=col)


def portrait(k):
    w, h = 512, 960
    rng = np.random.default_rng(700 + k)
    base = [(44, 38, 30), (34, 40, 38), (46, 32, 28), (30, 30, 40), (42, 40, 28), (36, 28, 30)][k]
    n = fbm(rng, w, h, 3, 4)[..., None]
    bg = (np.array(base, np.float32) * (0.5 + 1.5 * n)).clip(0, 255).astype(np.uint8)
    im = Image.fromarray(bg); d = ImageDraw.Draw(im)
    cx, head = 256, 290
    skin, hair = (196, 158, 126), [(54, 36, 24), (96, 58, 30), (150, 146, 138), (30, 26, 26), (70, 44, 26), (24, 20, 20)][k]
    if k in (0, 2):   # a director in tails; a conductor with his baton
        d.polygon([(40, 960), (96, 560), (190, 450), (322, 450), (416, 560), (474, 960)], fill=(24, 22, 24))
        d.polygon([(206, 450), (306, 450), (274, 760), (238, 760)], fill=(214, 206, 188))
        d.polygon([(228, 452), (284, 452), (262, 486), (250, 486)], fill=(232, 226, 210))
        d.polygon([(186, 452), (232, 760), (200, 800), (130, 520)], fill=(38, 34, 36)); d.polygon([(326, 452), (280, 760), (312, 800), (382, 520)], fill=(38, 34, 36))
        for y in (560, 620, 680): ell(d, (256, y), 5, 5, (190, 160, 90))
        if k == 0:
            d.rectangle([180, 112, 332, 232], fill=(22, 20, 22)); d.rectangle([146, 226, 366, 246], fill=(26, 24, 26)); d.rectangle([180, 204, 332, 226], fill=(90, 24, 26))
            ell(d, (96, 786), 40, 30, skin); d.line([(96, 760), (70, 960)], fill=(112, 76, 40), width=14); ell(d, (98, 752), 20, 18, (190, 160, 90))
        else:
            ell(d, (418, 618), 34, 30, skin); d.line([(430, 616), (300, 520)], fill=(232, 224, 200), width=6)
    elif k == 1:   # the soprano, white silk and a fan
        d.polygon([(30, 960), (150, 640), (186, 500), (326, 500), (362, 640), (488, 960)], fill=(206, 200, 190))
        for x in range(60, 460, 34): d.line([(256 + (x - 256) * 0.42, 640), (x, 960)], fill=(160, 152, 148), width=7)
        d.polygon([(196, 440), (316, 440), (336, 520), (176, 520)], fill=skin); d.polygon([(176, 500), (336, 500), (300, 640), (212, 640)], fill=(184, 176, 166))
        for i in range(9): ell(d, (196 + i * 15, 452 + int(20 * math.sin(i / 8 * math.pi))), 6, 6, (236, 228, 208))
        for i in range(12):
            a = math.radians(200 + i * 12); d.polygon([(330, 760), (330 + math.cos(a) * 150, 760 + math.sin(a) * 150), (330 + math.cos(a + 0.16) * 150, 760 + math.sin(a + 0.16) * 150)], fill=(120 + (i % 2) * 40, 34, 38))
        ell(d, (256, 236), 104, 96, hair); ell(d, (300, 166), 54, 46, hair)
    elif k == 3:   # a harlequin
        d.polygon([(70, 960), (110, 560), (196, 470), (316, 470), (402, 560), (442, 960)], fill=(90, 26, 28))
        for r in range(9):
            for c in range(8):
                x, y = 92 + c * 46 + (r % 2) * 23, 500 + r * 54
                if abs(x - 256) < 150 + r * 5: d.polygon([(x, y - 27), (x + 23, y), (x, y + 27), (x - 23, y)], fill=[(184, 150, 72), (34, 62, 58), (26, 24, 26)][(r + c) % 3])
        for i in range(-5, 6): ell(d, (256 + i * 24, 470 + abs(i) * 5), 22, 34, (214, 208, 194))
        d.polygon([(170, 220), (120, 130), (210, 176), (256, 96), (302, 176), (392, 130), (342, 220)], fill=(26, 24, 26))
        for x, y in ((120, 130), (256, 96), (392, 130)): ell(d, (x, y), 13, 13, (200, 166, 84))
    elif k == 4:   # two sisters at one piano
        for s, c in ((-1, (72, 82, 92)), (1, (110, 78, 60))):
            x = 256 + s * 92
            d.polygon([(x - 120, 960), (x - 70, 560), (x - 42, 480), (x + 42, 480), (x + 70, 560), (x + 120, 960)], fill=c)
            d.rectangle([x - 20, 420, x + 20, 490], fill=skin); ell(d, (x, 346), 74, 86, hair); ell(d, (x, 360), 52, 66, skin)
        d.rectangle([0, 800, 512, 960], fill=(26, 20, 18)); d.rectangle([0, 800, 512, 826], fill=(210, 200, 178))
        for i in range(22): d.rectangle([i * 24 + 14, 800, i * 24 + 26, 816], fill=(20, 18, 18))
    else:   # the empty chair
        d.rectangle([150, 250, 362, 620], fill=(104, 26, 30)); d.rectangle([136, 230, 156, 900], fill=(160, 122, 56)); d.rectangle([356, 230, 376, 900], fill=(160, 122, 56))
        d.polygon([(136, 236), (256, 150), (376, 236)], fill=(170, 130, 60)); d.polygon([(120, 620), (392, 620), (420, 700), (92, 700)], fill=(122, 30, 34))
        d.rectangle([92, 700, 420, 724], fill=(150, 114, 52)); d.rectangle([96, 724, 118, 930], fill=(140, 106, 50)); d.rectangle([394, 724, 416, 930], fill=(140, 106, 50))
        d.polygon([(200, 622), (330, 622), (300, 760), (226, 800)], fill=(206, 200, 190))
    if k < 4:
        d.rectangle([232, 380, 280, 462], fill=skin)
        if k != 1 and k != 3: ell(d, (cx, head - 26), 88, 104, hair)
        ell(d, (cx, head + 6), 72, 96, skin)
        if k == 0: d.rectangle([180, 120, 332, 232], fill=(22, 20, 22)); d.rectangle([146, 226, 366, 246], fill=(26, 24, 26))
    a = np.asarray(im)
    sh = np.clip(1.25 - 0.9 * np.mgrid[0:h, 0:w][1] / w, 0.35, 1.2)[..., None]
    a = np.clip(a * sh, 0, 255).astype(np.uint8)
    a = strokes(a, rng, 9000, 7); a = strokes(a, rng, 5000, 4, 7)
    cuts = {0: (256, 310, 74, 92), 1: (256, 296, 72, 92), 2: (256, 296, 74, 96), 3: (256, 296, 74, 92), 5: None}
    a = age(a, rng, 0.42, cuts.get(k))
    if k == 4:
        b = age(np.asarray(im), rng, 0.42, None)  # noqa: F841
        f = a.copy()
        yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
        for s in (-1, 1):
            cx2 = 256 + s * 92
            ang = np.arctan2((yy - 360) / 66, (xx - cx2) / 54); rad = np.hypot((xx - cx2) / 54, (yy - 360) / 66) + 0.1 * np.sin(ang * 5 + s) + 0.05 * np.sin(ang * 9)
            f[(rad >= 1) & (rad < 1.1)] = (140, 120, 92); f[rad < 1] = (3, 3, 3)
        a = f
    return a


def sky():
    w, h = 1536, 640
    rng = np.random.default_rng(31)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32); v = yy / h
    top, low = np.array([20, 30, 66], np.float32), np.array([88, 108, 142], np.float32)
    f = top + (low - top) * (v ** 1.5)[..., None]
    cl = np.clip((fbm(rng, w, h, 5, 5) - 0.5) * 3.2, 0, 1) * np.clip(1 - np.abs(v - 0.5) * 2.4, 0, 1)
    f = f * (1 - 0.5 * cl[..., None]) + np.array([150, 158, 176], np.float32) * 0.5 * cl[..., None]
    im = Image.fromarray(f.clip(0, 255).astype(np.uint8)); d = ImageDraw.Draw(im)
    for _ in range(190):
        x, y, r = rng.integers(0, w), int(rng.random() ** 1.5 * h * 0.62), rng.choice([2, 2, 3, 5])
        d.polygon([(x, y - r * 2), (x + r * 0.5, y - r * 0.5), (x + r * 2, y), (x + r * 0.5, y + r * 0.5), (x, y + r * 2), (x - r * 0.5, y + r * 0.5), (x - r * 2, y), (x - r * 0.5, y - r * 0.5)], fill=(236, 220, 168))
    for base, c, amp in ((470, (40, 52, 78), 60), (530, (28, 38, 52), 42), (590, (20, 26, 32), 26)):
        p = [(x, base + amp * (math.sin(x * 0.006 + base) + 0.5 * math.sin(x * 0.017 + base * 2))) for x in range(0, w + 16, 16)]
        d.polygon(p + [(w, h), (0, h)], fill=c)
    for i in range(16):   # the town on the hill, and its theatre
        x = 560 + i * 26; y = 540 - int(16 * math.sin(i * 1.7)); hh = 22 + (i * 7) % 20
        d.rectangle([x, y - hh, x + 22, y + 30], fill=(16, 20, 26)); d.polygon([(x - 3, y - hh), (x + 11, y - hh - 16), (x + 25, y - hh)], fill=(14, 16, 22))
        if i % 3 != 1: d.rectangle([x + 7, y - hh + 8, x + 13, y - hh + 15], fill=(224, 176, 84))
    a = strokes(np.asarray(im), rng, 15000, 5, 7)
    f = a.astype(np.float32) / 255
    f *= (0.72 + 0.28 * np.sin(xx * 0.09 + 2 * fbm(rng, w, h, 3, 3)))[..., None] * 0.35 + 0.65
    for c in range(1, 6):   # the cloth's seams
        f[:, int(w * c / 6) - 1:int(w * c / 6) + 2] *= 0.72
    tide = np.clip((v - 0.5 + 0.35 * (fbm(rng, w, h, 4, 4) - 0.5)) * 3, 0, 1)
    f = f * (1 - 0.4 * tide[..., None]) + np.array([0.2, 0.16, 0.1], np.float32) * 0.25 * tide[..., None]
    return (f.clip(0, 1) * 255).astype(np.uint8)


BILLS = [
    ("TONIGHT", "THE HOLLOW\nTHEATER", "presents", "THE WINTER\nKING", "a tragedy in three acts\nwith machines, snow and a falling star", "14 DECEMBER 1926", (196, 178, 138), (112, 26, 26)),
    ("LAST WEEK", "MADAME\nORLOWA", "sings", "THE LAMP\nAND THE MOTH", "the house will be dark\nfor the whole of the second act", "AT EIGHT O'CLOCK", (184, 170, 140), (30, 50, 62)),
    ("WANTED", "STAGE HANDS", "for the trap room", "NIGHT\nWORK", "strong backs, steady nerves\nno questions about the well", "ASK FOR PROSPER", (200, 190, 160), (28, 26, 24)),
]


def bill(k, serif, bold):
    w, h = 512, 768
    rng = np.random.default_rng(90 + k)
    t0, t1, t2, t3, t4, t5, paper, ink = BILLS[k]
    im = Image.new("RGB", (w, h), paper); d = ImageDraw.Draw(im)
    d.rectangle([18, 18, w - 19, h - 19], outline=ink, width=6); d.rectangle([30, 30, w - 31, h - 31], outline=ink, width=2)

    def put(txt, y, size, font, width=430):
        f = ImageFont.truetype(font, size)
        while d.multiline_textbbox((0, 0), txt, font=f, spacing=2, align="center")[2] > width:
            size -= 2; f = ImageFont.truetype(font, size)
        b = d.multiline_textbbox((0, 0), txt, font=f, spacing=2, align="center")
        d.multiline_text(((w - b[2] + b[0]) / 2 - b[0], y), txt, font=f, fill=ink, spacing=2, align="center")
        return y + b[3] + 12
    y = put(t0, 48, 40, serif); y = put(t1, y + 2, 74, bold); y = put(t2, y, 28, serif)
    d.line([(90, y + 6), (w - 90, y + 6)], fill=ink, width=3); d.polygon([(256, y - 6), (268, y + 6), (256, y + 18), (244, y + 6)], fill=ink)
    y = put(t3, y + 24, 84, bold); y = put(t4, y + 2, 26, serif)
    put(t5, max(y + 14, 690), 40, bold)
    f = np.asarray(im).astype(np.float32) / 255
    n = fbm(rng, w, h, 5, 5)
    f *= (0.62 + 0.5 * n)[..., None]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    tide = np.clip((yy / h - 0.6 + 0.6 * (fbm(rng, w, h, 3, 4) - 0.5)) * 3, 0, 1)
    f = f * (1 - 0.45 * tide[..., None]) + np.array([0.24, 0.17, 0.09], np.float32) * 0.3 * tide[..., None]
    for c in (0.33, 0.66): f[int(h * c) - 1:int(h * c) + 1] *= 0.75
    edge = np.minimum(np.minimum(xx, w - 1 - xx), np.minimum(yy, h - 1 - yy)) / 40 + (fbm(rng, w, h, 9, 4) - 0.55) * 1.6
    alpha = np.clip(edge * 6, 0, 1)
    if k == 1: alpha *= np.clip(((xx / w) + (1 - yy / h) * 1.2 - 0.34 + 0.1 * (n - 0.5)) * 30, 0, 1)
    return np.dstack([(f.clip(0, 1) * 255).astype(np.uint8), (alpha * 255).astype(np.uint8)])


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for k in range(6):
        Image.fromarray(portrait(k)).save(os.path.join(OUT, "th_portrait_%d.png" % k), optimize=True)
    Image.fromarray(sky()).save(os.path.join(OUT, "th_backcloth.png"), optimize=True)
    fonts = FONT or os.path.join(ROOT, "assets", "third_party", "google_fonts", "old-standard-tt")
    serif, bold = os.path.join(fonts, "OldStandard-Regular.ttf"), os.path.join(fonts, "OldStandard-Bold.ttf")
    for k in range(3):
        Image.fromarray(bill(k, serif, bold)).save(os.path.join(OUT, "th_bill_%d.png" % k), optimize=True)

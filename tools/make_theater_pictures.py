#!/usr/bin/env python3
"""The Hollow Theater's pictures (T-639): six portraits whose faces someone has cut out, the stage's night sky and
three playbills.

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


def age(img, rng, varnish=0.55):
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
    lost = fbm(rng, w, h, 7, 5) > 0.79
    f[lost] = f[lost] * 0.2 + np.array([0.42, 0.36, 0.27], np.float32) * 0.5
    return (np.clip(f * 1.25, 0, 1) * 255).astype(np.uint8)


# the oil paintings themselves were generated for this game (Higgsfield, Nano Banana 3, 1 January 2027: see SOURCE.txt);
# here they get their forty years of damp, and the knife
PAINTINGS = os.path.join(ROOT, "tools_src", "blender", "world", "theater_paintings")
FACES = {0: [(0.513, 0.236, 0.118, 0.080)], 1: [(0.545, 0.225, 0.112, 0.084)], 2: [(0.519, 0.244, 0.120, 0.084)], 3: [(0.455, 0.240, 0.108, 0.074)], 4: [(0.305, 0.282, 0.098, 0.066), (0.707, 0.282, 0.098, 0.066)], 5: []}


def portrait(k):
    a = np.asarray(Image.open(os.path.join(PAINTINGS, "portrait_%d.jpg" % k)).convert("RGB").resize((640, 1200), Image.LANCZOS))
    rng = np.random.default_rng(700 + k)
    a = age(a, rng, 0.14)
    for cx, cy, rx, ry in FACES[k]:
        a = cut_out(a, rng, cx * 640, cy * 1200, rx * 640, ry * 1200)
    return a


def cut_out(img, rng, cx, cy, rx, ry):
    """The face, cut out with a knife: the dark wall behind, a pale torn edge of canvas, the slashes that began it."""
    f = img.astype(np.float32) / 255
    h, w = f.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    ang = np.arctan2((yy - cy) / ry, (xx - cx) / rx)
    wob = 0.07 * np.sin(ang * 5 + cx) + 0.045 * np.sin(ang * 9 + cy) + 0.16 * (fbm(rng, w, h, 14, 4) - 0.5)
    rad = np.hypot((xx - cx) / rx, (yy - cy) / ry) + wob
    for k in range(3):
        a = rng.uniform(0.15, math.pi - 0.15)
        p0 = (int(cx - math.cos(a) * rx * 1.55), int(cy - math.sin(a) * ry * 1.55)); p1 = (int(cx + math.cos(a) * rx * 1.45), int(cy + math.sin(a) * ry * 1.45))
        cv2.line(f, p0, p1, (0.02, 0.017, 0.015), 5, cv2.LINE_AA); cv2.line(f, (p0[0] + 4, p0[1]), (p1[0] + 4, p1[1]), (0.62, 0.54, 0.42), 1, cv2.LINE_AA)
    shade = np.clip((rad - 1.0) / 0.35, 0, 1)
    f *= (0.55 + 0.45 * shade)[..., None]
    rim = np.clip(1 - np.abs(rad - 1.035) / 0.045, 0, 1) ** 0.6
    f = f * (1 - rim[..., None]) + np.array([0.66, 0.58, 0.45], np.float32) * (0.75 + 0.25 * np.sin(yy * 1.9) * np.sin(xx * 1.9))[..., None] * rim[..., None]
    hole = np.clip((1.0 - rad) / 0.02, 0, 1)[..., None]
    f = f * (1 - hole) + np.array([0.016, 0.013, 0.012], np.float32) * hole
    return (np.clip(f, 0, 1) * 255).astype(np.uint8)


def sky():
    a = np.asarray(Image.open(os.path.join(PAINTINGS, "backcloth.jpg")).convert("RGB")).astype(np.float32) / 255
    h, w = a.shape[:2]
    rng = np.random.default_rng(31)
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32); v = yy / h
    for c in range(1, 6):   # the cloth's seams, and the tide of old water along its foot
        a[:, int(w * c / 6) - 1:int(w * c / 6) + 2] *= 0.72
    tide = np.clip((v - 0.62 + 0.35 * (fbm(rng, w, h, 4, 4) - 0.5)) * 3, 0, 1)
    a = a * (1 - 0.3 * tide[..., None]) + np.array([0.2, 0.16, 0.1], np.float32) * 0.2 * tide[..., None]
    return (a.clip(0, 1) * 255).astype(np.uint8)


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

"""UPDATE 22 section 2 (T-301): the Player Card art, drawn from data by our own code (no source images, no fonts).

Reads data/gravelight/cosmetics/cards.json and writes, under assets/ours/cards/:
  bg/<id>.jpg          every calling card background, 1000 x 200 (PlayerCard's unit layout), static frame
  bg/<id>_anim.jpg     animated cards: FRAMES frames of 1000 x 200 stacked top to bottom (a seamless loop)
  emblem/<id>.png      every emblem, 256 x 256 RGBA
  portrait/<s>.png     the four survivors' card portraits, 256 x 256, cropped from our own T-267 menu renders
                       (docs/captures/t267/after/04_solo_character_<s>.jpg)
plus LICENSE.txt / SOURCE.txt in assets/ours/cards/. A row's "art" spec (scene, sky colours, ground / shape / kind, fx,
anim) picks what is drawn; see the scene functions below. Deterministic: the same spec gives the same picture.

Rows in the other cosmetics tables (e.g. section 4's challenge_rewards.json) that carry no "art" get a deterministic
spec from their id and name (auto_spec: a palette, an icon picked by keyword; Sealed Orders in violet).

Usage: python -I tools/gen_card_art.py [--only <id>] [--missing] [--check]   (repo root; numpy + Pillow)
"""
import json
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CARDS = os.path.join(ROOT, "data", "gravelight", "cosmetics", "cards.json")
OUT = os.path.join(ROOT, "assets", "ours", "cards")
W, H = 1000, 200
SS = 2                  # supersampling for the shapes
FRAMES = 8
EMBLEM = 256

LICENSE = """GRAVELIGHT Player Card art (calling card backgrounds, emblems, survivor portraits).
License: Ours (original work, in-house). Drawn by our own generator, tools/gen_card_art.py, from the specs in
data/gravelight/cosmetics/cards.json: procedural shapes, gradients and noise; no source images, no fonts, nothing
from any commercial game. The portraits are crops of our own in-engine renders of our own character models
(docs/captures/t267/after). Free to use in this project.
"""
SOURCE = """Title: GRAVELIGHT Player Card art (UPDATE 22 section 2, T-301)
Author: GRAVELIGHT project (generated in-house by tools/gen_card_art.py)
Source: this repository (tools/gen_card_art.py; specs in data/gravelight/cosmetics/cards.json)
License: Ours (original work, in-house)
Credit line: none needed
Format: bg/<id>.jpg 1000x200 (animated: bg/<id>_anim.jpg, 8 frames stacked), emblem/<id>.png 256x256 RGBA, portrait/<survivor>.png 256x256
Downloaded: n/a (generated 2026-11-29)
Files used: every file under assets/ours/cards/
Game use: the Player Card (gravelight/ui/player_card.gd, PlayerCard): backgrounds, emblems, the favourite survivor's portrait
Notes: portraits cropped from our own T-267 menu renders (docs/captures/t267/after/04_solo_character_<s>.jpg)
"""


# ============================================================ colour helpers

def rgb(h):
    h = h.lstrip("#")
    return np.array([int(h[i:i + 2], 16) for i in (0, 2, 4)], dtype=np.float32) / 255.0


def tup(c, a=1.0):
    return tuple(int(max(0, min(1, v)) * 255) for v in c) + (int(a * 255),)


def seed_of(s):
    v = 2166136261
    for ch in s:
        v = ((v ^ ord(ch)) * 16777619) & 0xFFFFFFFF
    return v


def vgrad(w, h, c1, c2, curve=1.0):
    t = np.linspace(0.0, 1.0, h, dtype=np.float32) ** curve
    col = c1[None, :] * (1 - t[:, None]) + c2[None, :] * t[:, None]
    return np.repeat(col[:, None, :], w, axis=1)


def radial(w, h, cx, cy, r):
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt((xs - cx) ** 2 + ((ys - cy) * 1.0) ** 2) / max(1.0, r)
    return np.clip(1.0 - d, 0.0, 1.0)


def over(base, layer_rgba):
    """base float RGB (h, w, 3); layer PIL RGBA same size -> composited float RGB."""
    a = np.asarray(layer_rgba, dtype=np.float32) / 255.0
    return base * (1 - a[..., 3:4]) + a[..., :3] * a[..., 3:4]


def add_glow(base, cx, cy, r, col, k):
    g = radial(base.shape[1], base.shape[0], cx, cy, r) ** 2 * k
    return base + g[..., None] * col[None, None, :]


def layer(w, h):
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


# ============================================================ the icon library (shared by card objects and emblems)
# Each icon draws centred on (x, y) with half-size s in colour col on an ImageDraw (RGBA). P(u, v) maps [-1, 1].

def _P(x, y, s):
    return lambda u, v: (x + u * s, y + v * s)


def icon(d, name, x, y, s, col, extra=None):
    extra = extra or {}
    P = _P(x, y, s)
    dark = (0, 0, 0, 160)
    lw = max(1, int(s * 0.08))

    def poly(pts, c=col):
        d.polygon([P(u, v) for u, v in pts], fill=c)

    def ell(u0, v0, u1, v1, c=col, w=0, o=None):
        a, b = P(u0, v0), P(u1, v1)
        d.ellipse([min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])], fill=c if w == 0 else None,
                  outline=o if o else (c if w else None), width=w)

    def rect(u0, v0, u1, v1, c=col):
        a, b = P(u0, v0), P(u1, v1)
        d.rectangle([min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])], fill=c)

    def line(pts, w=lw, c=col):
        d.line([P(u, v) for u, v in pts], fill=c, width=max(1, int(w)), joint="curve")

    def arc(u0, v0, u1, v1, a0, a1, w=lw, c=col):
        a, b = P(u0, v0), P(u1, v1)
        d.arc([min(a[0], b[0]), min(a[1], b[1]), max(a[0], b[0]), max(a[1], b[1])], a0, a1, fill=c, width=max(1, int(w)))

    if name in ("bell", "bell_cracked"):
        poly([(-0.15, -0.85), (0.15, -0.85), (0.2, -0.7), (0.45, -0.4), (0.55, 0.3), (0.8, 0.6), (-0.8, 0.6), (-0.55, 0.3), (-0.45, -0.4), (-0.2, -0.7)])
        ell(-0.14, 0.55, 0.14, 0.85)
        rect(-0.06, -1.0, 0.06, -0.82)
        if name == "bell_cracked":
            line([(0.1, -0.6), (-0.05, -0.3), (0.12, -0.05), (-0.04, 0.25), (0.1, 0.55)], lw * 1.3, dark)
    elif name == "lantern":
        arc(-0.3, -1.0, 0.3, -0.55, 180, 360, lw * 1.2)
        poly([(-0.4, -0.7), (0.4, -0.7), (0.3, -0.55), (-0.3, -0.55)])
        rect(-0.32, -0.55, 0.32, 0.55, (col[0], col[1], col[2], 90))
        for u in (-0.32, 0.32):
            rect(u - 0.05, -0.55, u + 0.05, 0.55)
        ell(-0.16, -0.25, 0.16, 0.3, (255, 240, 200, 255))
        poly([(-0.45, 0.55), (0.45, 0.55), (0.38, 0.75), (-0.38, 0.75)])
    elif name == "lamp":
        poly([(-0.25, -0.9), (0.25, -0.9), (0.35, -0.5), (-0.35, -0.5)])
        rect(-0.4, -0.5, 0.4, 0.4)
        rect(-0.3, -0.35, 0.3, 0.25, (255, 240, 190, 255))
        poly([(-0.5, 0.4), (0.5, 0.4), (0.4, 0.75), (-0.4, 0.75)])
        arc(-0.35, -1.25, 0.35, -0.7, 180, 360, lw * 1.2)
    elif name == "torch":
        poly([(-0.1, 0.95), (0.1, 0.95), (0.18, -0.2), (-0.18, -0.2)])
        rect(-0.26, -0.32, 0.26, -0.18)
        poly([(0, -1.0), (0.28, -0.6), (0.2, -0.32), (-0.2, -0.32), (-0.28, -0.6)], (255, 220, 150, 255))
        poly([(0, -0.8), (0.12, -0.55), (0, -0.38), (-0.12, -0.55)], (255, 255, 230, 255))
    elif name == "flame":
        poly([(0, -1.0), (0.3, -0.55), (0.55, -0.1), (0.5, 0.45), (0.2, 0.85), (-0.2, 0.85), (-0.5, 0.45), (-0.55, -0.1), (-0.2, -0.35), (-0.1, -0.7)])
        poly([(0, -0.4), (0.25, 0.1), (0.2, 0.6), (-0.2, 0.6), (-0.25, 0.1)], (255, 255, 255, 200))
    elif name == "magnet":
        arc(-0.7, -0.9, 0.7, 0.5, 180, 360, s * 0.38)
        rect(-0.7, -0.2, -0.32, 0.55)
        rect(0.32, -0.2, 0.7, 0.55)
        rect(-0.7, 0.55, -0.32, 0.9, (220, 220, 230, 255))
        rect(0.32, 0.55, 0.7, 0.9, (220, 220, 230, 255))
    elif name == "wave":
        pts = []
        for i in range(25):
            a = i / 24.0 * math.pi * 1.6
            r = 0.9 - i / 24.0 * 0.62
            pts.append((0.15 + math.cos(a + 1.6) * r, -0.05 - math.sin(a + 1.6) * r * 0.9))
        line(pts, s * 0.16)
        poly([(-1.0, 0.95), (-1.0, 0.45), (-0.5, 0.25), (0.2, 0.45), (0.9, 0.35), (1.0, 0.95)])
    elif name == "gear":
        n = 10
        pts = []
        for i in range(n * 2):
            a = i / (n * 2) * math.tau
            r = 0.95 if (i // 1) % 2 == 0 else 0.72
            for k in (-0.12, 0.12):
                pts.append((math.cos(a + k / 2) * r, math.sin(a + k / 2) * r))
        poly(pts)
        ell(-0.32, -0.32, 0.32, 0.32, dark)
    elif name == "spike":
        poly([(-0.5, -0.9), (0.5, -0.9), (0.5, -0.65), (0.14, -0.6), (0.14, 0.6), (0, 0.98), (-0.14, 0.6), (-0.14, -0.6), (-0.5, -0.65)])
    elif name == "tin":
        rect(-0.55, -0.6, 0.55, 0.7)
        ell(-0.55, -0.78, 0.55, -0.42)
        ell(-0.55, 0.52, 0.55, 0.88)
        rect(-0.55, -0.15, 0.55, 0.15, dark)
    elif name == "radio":
        rect(-0.85, -0.45, 0.85, 0.75)
        rect(-0.7, -0.3, 0.05, 0.6, dark)
        for i in range(4):
            line([(-0.65, -0.18 + i * 0.2), (0.0, -0.18 + i * 0.2)], lw, (0, 0, 0, 90))
        ell(0.2, -0.25, 0.5, 0.05, dark)
        ell(0.55, -0.25, 0.75, -0.05, dark)
        ell(0.2, 0.2, 0.5, 0.5, dark)
        line([(0.6, -0.45), (0.85, -1.0)], lw * 1.2)
    elif name == "radar":
        ell(-0.95, -0.95, 0.95, 0.95, None, int(lw * 1.4), col)
        for r in (0.66, 0.36):
            ell(-r, -r, r, r, None, max(1, lw // 2), col)
        line([(-0.95, 0), (0.95, 0)], max(1, lw // 2))
        line([(0, -0.95), (0, 0.95)], max(1, lw // 2))
    elif name == "turbine":
        ang = extra.get("angle", 0.0)
        for b in range(6):
            a = math.radians(ang) + b * math.tau / 6
            c, sn = math.cos(a), math.sin(a)
            ca, sa = math.cos(a + 0.35), math.sin(a + 0.35)
            poly([(c * 0.18, sn * 0.18), (c * 0.95, sn * 0.95), (ca * 0.85, sa * 0.85), (ca * 0.2, sa * 0.2)])
        ell(-0.98, -0.98, 0.98, 0.98, None, max(1, lw), col)
        ell(-0.2, -0.2, 0.2, 0.2)
    elif name == "tankard":
        rect(-0.5, -0.55, 0.35, 0.85)
        arc(0.15, -0.35, 0.85, 0.55, 270, 90, s * 0.14)
        ell(-0.6, -0.85, 0.45, -0.4, (240, 236, 220, 255))
        for u in (-0.3, 0.0):
            rect(u, -0.4, u + 0.1, 0.7, dark)
    elif name == "clock":
        ell(-0.9, -0.9, 0.9, 0.9)
        ell(-0.78, -0.78, 0.78, 0.78, dark)
        for i in range(12):
            a = i / 12 * math.tau
            line([(math.cos(a) * 0.62, math.sin(a) * 0.62), (math.cos(a) * 0.72, math.sin(a) * 0.72)], lw)
        line([(0, 0), (0.0, -0.58)], lw * 1.3)
        line([(0, 0), (-0.12, -0.4)], lw * 1.6)
    elif name == "crosshair":
        ell(-0.8, -0.8, 0.8, 0.8, None, max(1, int(lw * 1.1)), col)
        for a, b in (((-1, 0), (-0.3, 0)), ((0.3, 0), (1, 0)), ((0, -1), (0, -0.3)), ((0, 0.3), (0, 1))):
            line([a, b], lw)
        ell(-0.06, -0.06, 0.06, 0.06)
    elif name == "bottle":
        rect(-0.12, -0.95, 0.12, -0.5)
        poly([(-0.12, -0.5), (0.12, -0.5), (0.4, -0.15), (0.4, 0.9), (-0.4, 0.9), (-0.4, -0.15)])
        rect(-0.4, 0.05, 0.4, 0.45, dark)
    elif name == "anvil":
        poly([(-0.95, -0.4), (0.6, -0.4), (0.95, -0.25), (0.6, -0.1), (0.35, 0.1), (0.35, 0.4), (0.6, 0.75), (-0.6, 0.75), (-0.35, 0.4), (-0.35, 0.1), (-0.6, -0.1)])
    elif name == "crate":
        rect(-0.85, -0.65, 0.85, 0.75)
        for u in (-0.85, 0.75):
            rect(u, -0.65, u + 0.1, 0.75, dark)
        line([(-0.75, -0.55), (0.75, 0.65)], lw * 1.4, dark)
        line([(-0.75, 0.65), (0.75, -0.55)], lw * 1.4, dark)
    elif name == "grenade":
        ell(-0.55, -0.45, 0.55, 0.95)
        rect(-0.18, -0.7, 0.18, -0.4)
        poly([(0.18, -0.68), (0.62, -0.5), (0.55, -0.38), (0.18, -0.48)])
        arc(-0.5, -1.0, -0.1, -0.6, 0, 360, lw)
        for v in (0.05, 0.45):
            line([(-0.52, v), (0.52, v)], lw, dark)
    elif name == "hearth":
        rect(-1.0, -0.9, 1.0, -0.7)
        rect(-0.9, -0.7, -0.6, 0.9)
        rect(0.6, -0.7, 0.9, 0.9)
        poly([(-0.45, 0.85), (-0.25, 0.1), (-0.1, 0.45), (0.05, -0.2), (0.2, 0.4), (0.35, 0.05), (0.48, 0.85)], (255, 170, 60, 255))
        poly([(-0.25, 0.85), (-0.1, 0.4), (0.05, 0.15), (0.2, 0.5), (0.3, 0.85)], (255, 235, 160, 255))
    elif name == "headframe":
        line([(-0.8, 0.9), (-0.2, -0.75)], lw * 1.4)
        line([(0.8, 0.9), (0.2, -0.75)], lw * 1.4)
        line([(-0.6, 0.35), (0.6, 0.35)], lw)
        line([(-0.45, -0.1), (0.45, -0.1)], lw)
        line([(-0.6, 0.35), (0.45, -0.1)], lw)
        ell(-0.35, -1.0, 0.35, -0.4, None, max(1, lw), col)
        rect(-1.0, 0.85, 1.0, 1.0)
    elif name == "anchor":
        ell(-0.18, -0.98, 0.18, -0.62, None, max(1, lw), col)
        rect(-0.08, -0.65, 0.08, 0.75)
        rect(-0.5, -0.5, 0.5, -0.36)
        arc(-0.8, -0.2, 0.8, 0.9, 20, 160, s * 0.14)
        poly([(-0.85, 0.15), (-0.62, 0.32), (-0.92, 0.42)])
        poly([(0.85, 0.15), (0.62, 0.32), (0.92, 0.42)])
    elif name == "wing":
        poly([(-1.0, 0.2), (-0.2, -0.45), (0.3, -0.5), (1.0, -0.2), (0.3, 0.05), (0.15, 0.35), (-0.1, 0.1)])
        for i in range(4):
            line([(-0.55 + i * 0.25, 0.0 - i * 0.04), (-0.3 + i * 0.3, -0.3 - i * 0.02)], max(1, lw // 2), dark)
    elif name == "dish":
        arc(-0.9, -0.95, 0.9, 0.55, 200, 340, s * 0.18)
        line([(0, -0.35), (0, 0.6)], lw * 1.3)
        line([(0, -0.35), (0, -0.85)], lw)
        poly([(-0.5, 0.95), (0.5, 0.95), (0.15, 0.55), (-0.15, 0.55)])
    elif name == "crescent":
        pts = [(math.cos(math.radians(a)) * 0.85, math.sin(math.radians(a)) * 0.85) for a in range(50, 311, 10)]
        pts += [(0.38 + math.cos(math.radians(a)) * 0.7, -0.08 + math.sin(math.radians(a)) * 0.7) for a in range(290, 69, -10)]
        poly(pts)
    elif name == "chevrons":
        for i in range(3):
            v = -0.55 + i * 0.42
            poly([(-0.85, v + 0.25), (0, v - 0.2), (0.85, v + 0.25), (0.85, v + 0.5), (0, v + 0.05), (-0.85, v + 0.5)])
    elif name == "airship":
        # T-369: a long envelope, a gondola under its bow third, cruciform fins at the tail (no markings)
        ell(-0.98, -0.42, 0.9, 0.22)
        poly([(0.62, -0.12), (1.0, -0.5), (1.0, -0.38), (0.82, -0.1)])
        poly([(0.62, -0.08), (1.0, 0.3), (1.0, 0.18), (0.82, -0.06)])
        rect(-0.5, 0.22, -0.12, 0.36)
        for i in range(5):
            line([(-0.7 + i * 0.32, -0.38), (-0.7 + i * 0.32, 0.18)], max(1, lw // 2), dark)
        for u in (-0.42, -0.2):
            line([(u, 0.18), (u, 0.24)], max(1, lw // 2))
    elif name == "parachute":
        poly([(-0.95, -0.15), (-0.8, -0.6), (-0.4, -0.92), (0.4, -0.92), (0.8, -0.6), (0.95, -0.15)])
        for u in (-0.95, -0.32, 0.32, 0.95):
            line([(u, -0.15), (0, 0.55)], max(1, lw // 2))
        rect(-0.12, 0.5, 0.12, 0.95)
    elif name == "wrench":
        line([(-0.55, 0.65), (0.4, -0.3)], s * 0.22)
        ell(0.15, -0.95, 0.95, -0.15)
        poly([(0.45, -1.0), (0.75, -0.75), (0.6, -0.6), (0.4, -0.75)], extra.get("bg", dark))
        ell(-0.85, 0.35, -0.3, 0.9)
    elif name == "poppy":
        for i in range(5):
            a = i / 5 * math.tau
            ell(math.cos(a) * 0.38 - 0.4, math.sin(a) * 0.38 - 0.4, math.cos(a) * 0.38 + 0.4, math.sin(a) * 0.38 + 0.4)
        ell(-0.2, -0.2, 0.2, 0.2, (20, 10, 10, 255))
    elif name == "star":
        pts = []
        for i in range(10):
            a = -math.pi / 2 + i * math.pi / 5
            r = 0.95 if i % 2 == 0 else 0.4
            pts.append((math.cos(a) * r, math.sin(a) * r))
        poly(pts)
    elif name == "stars":
        n = int(extra.get("count", 1))
        rows = [n] if n <= 5 else [math.ceil(n / 2), n // 2]
        for ri, k in enumerate(rows):
            for i in range(k):
                u = (i - (k - 1) / 2) * min(0.42, 1.6 / max(1, k))
                v = (ri - (len(rows) - 1) / 2) * 0.55
                sub = []
                for j in range(10):
                    a = -math.pi / 2 + j * math.pi / 5
                    r = (0.22 if j % 2 == 0 else 0.09) * (1.0 if n <= 5 else 0.9)
                    sub.append((u + math.cos(a) * r, v + math.sin(a) * r))
                poly(sub)
    elif name == "dogtag":
        d.rounded_rectangle([P(-0.45, -0.85), P(0.45, 0.85)], radius=s * 0.3, fill=col)
        ell(-0.1, -0.72, 0.1, -0.52, dark)
        for i in range(3):
            rect(-0.28, -0.25 + i * 0.25, 0.28 - i * 0.08, -0.15 + i * 0.25, dark)
        line([(0, -0.62), (0.3, -1.0)], max(1, lw // 2))
    elif name == "shovel_pick":
        line([(-0.7, 0.8), (0.55, -0.55)], lw * 1.3)
        poly([(0.45, -0.7), (0.8, -0.95), (0.95, -0.8), (0.7, -0.45)])
        line([(0.7, 0.8), (-0.45, -0.45)], lw * 1.3)
        arc(-0.95, -0.95, 0.05, -0.15, 160, 300, s * 0.12)
    elif name == "tally":
        for i in range(4):
            line([(-0.6 + i * 0.3, -0.7), (-0.6 + i * 0.3, 0.7)], lw * 1.4)
        line([(-0.85, 0.55), (0.55, -0.55)], lw * 1.4)
    elif name == "lens":
        ell(-0.8, -0.8, 0.8, 0.8, None, max(1, int(lw * 1.6)), col)
        ell(-0.65, -0.65, 0.65, 0.65, (col[0], col[1], col[2], 70))
        line([(-0.3, -0.6), (0.05, -0.1), (-0.15, 0.3), (0.2, 0.6)], max(1, lw // 2), dark)
    elif name == "ledger":
        rect(-0.7, -0.85, 0.7, 0.85)
        rect(-0.7, -0.85, -0.5, 0.85, dark)
        for i in range(6):
            line([(-0.35, -0.55 + i * 0.22), (0.55, -0.55 + i * 0.22)], max(1, lw // 2), dark)
    elif name == "pylon":
        line([(-0.6, 1.0), (-0.12, -0.9)], lw)
        line([(0.6, 1.0), (0.12, -0.9)], lw)
        for v in (-0.6, -0.1, 0.4):
            line([(-0.9, v), (0.9, v)], lw)
        for v0, v1 in ((-0.9, -0.1), (-0.1, 0.6)):
            line([(-0.3, v0), (0.35, v1)], max(1, lw // 2))
            line([(0.3, v0), (-0.35, v1)], max(1, lw // 2))
    else:
        ell(-0.6, -0.6, 0.6, 0.6)


# ============================================================ grounds (the skyline silhouettes)

def ground(d, kind, w, h, col, warm, rng, extra):
    """Silhouettes along the bottom of a w x h (supersampled) canvas."""
    def hill(base, amp, freq, phase=0.0):
        pts = [(0, h)]
        for i in range(0, 41):
            x = i / 40 * w
            pts.append((x, base + amp * math.sin(i / 40 * freq + phase) + amp * 0.5 * math.sin(i / 40 * freq * 2.7 + phase * 1.3)))
        pts.append((w, h))
        d.polygon(pts, fill=col)

    def pine(x, base, ht, c=col, snow=None):
        for k in range(3):
            y0 = base - ht * (0.35 + k * 0.28)
            hw = ht * (0.32 - k * 0.07)
            d.polygon([(x - hw, y0 + ht * 0.3), (x, y0 - ht * 0.12), (x + hw, y0 + ht * 0.3)], fill=c)
            if snow:
                d.polygon([(x - hw * 0.5, y0 + ht * 0.08), (x, y0 - ht * 0.1), (x + hw * 0.5, y0 + ht * 0.08)], fill=snow)
        d.rectangle([x - ht * 0.03, base - ht * 0.36, x + ht * 0.03, base], fill=c)

    def window(x0, y0, x1, y1):
        d.rectangle([x0, y0, x1, y1], fill=warm)

    if kind in ("inn", "inn_sign", "inn_doors", "signpost"):
        hill(h * 0.86, h * 0.03, 5.0)
        for i in range(9):
            x = rng.uniform(0, w)
            if 0.45 * w < x < 0.85 * w and kind != "signpost":
                continue
            pine(x, h * 0.88, rng.uniform(0.35, 0.6) * h)
    if kind == "inn":
        x0, x1, base = 0.52 * w, 0.8 * w, h * 0.88
        d.rectangle([x0, base - h * 0.32, x1, base], fill=col)
        d.polygon([(x0 - h * 0.04, base - h * 0.32), ((x0 + x1) / 2, base - h * 0.56), (x1 + h * 0.04, base - h * 0.32)], fill=col)
        d.rectangle([x1 - h * 0.12, base - h * 0.62, x1 - h * 0.07, base - h * 0.4], fill=col)
        for i in range(4):
            wx = x0 + h * 0.06 + i * (x1 - x0 - h * 0.12) / 3.4
            window(wx, base - h * 0.24, wx + h * 0.05, base - h * 0.16)
        window((x0 + x1) / 2 - h * 0.035, base - h * 0.14, (x0 + x1) / 2 + h * 0.035, base)
    elif kind == "inn_doors":
        x0, x1, base = 0.3 * w, 0.85 * w, h * 0.95
        d.rectangle([x0, h * 0.08, x1, base], fill=col)
        cx = (x0 + x1) / 2
        d.rectangle([cx - h * 0.3, h * 0.3, cx + h * 0.3, base], fill=warm)
        d.polygon([(cx - h * 0.3, h * 0.3), (cx - h * 0.55, h * 0.24), (cx - h * 0.55, base + h * 0.05), (cx - h * 0.3, base)], fill=col)
        d.polygon([(cx + h * 0.3, h * 0.3), (cx + h * 0.55, h * 0.24), (cx + h * 0.55, base + h * 0.05), (cx + h * 0.3, base)], fill=col)
    elif kind == "inn_sign":
        d.rectangle([0.68 * w, 0, w, h], fill=col)
        d.rectangle([0.5 * w, h * 0.18, 0.68 * w, h * 0.22], fill=col)
        d.line([(0.53 * w, h * 0.22), (0.53 * w, h * 0.3)], fill=col, width=int(h * 0.01) + 1)
        d.line([(0.62 * w, h * 0.22), (0.62 * w, h * 0.3)], fill=col, width=int(h * 0.01) + 1)
        d.rectangle([0.51 * w, h * 0.3, 0.64 * w, h * 0.62], fill=warm)
        d.rectangle([0.52 * w, h * 0.32, 0.63 * w, h * 0.6], fill=col)
        icon(d, "tankard", 0.575 * w, h * 0.46, h * 0.11, warm)
    elif kind == "signpost":
        x = 0.6 * w
        d.rectangle([x - h * 0.02, h * 0.2, x + h * 0.02, h * 0.9], fill=col)
        for k, (a, ln) in enumerate(((-12, 0.3), (8, 0.26), (-4, 0.22))):
            y = h * (0.25 + k * 0.14)
            dx = ln * h * (1 if k % 2 == 0 else -1)
            d.polygon([(x, y), (x + dx, y + a * 0.2), (x + dx * 1.15, y + h * 0.04 + a * 0.2), (x + dx, y + h * 0.08 + a * 0.2), (x, y + h * 0.08)], fill=col)
    elif kind == "mine":
        hill(h * 0.9, h * 0.02, 4.0, 1.0)
        bx = 0.62 * w
        icon(d, "headframe", bx, h * 0.55, h * 0.36, col)
        d.rectangle([bx + h * 0.4, h * 0.6, bx + h * 1.2, h * 0.92], fill=col)
        d.rectangle([bx - h * 1.1, h * 0.68, bx - h * 0.45, h * 0.92], fill=col)
        d.rectangle([bx + h * 1.3, h * 0.25, bx + h * 1.38, h * 0.92], fill=col)
        for i in range(5):
            window(bx + h * (0.48 + i * 0.14), h * 0.7, bx + h * (0.54 + i * 0.14), h * 0.76)
    elif kind == "pylon":
        hill(h * 0.9, h * 0.03, 3.0)
        for x, s in ((0.35 * w, 0.42), (0.68 * w, 0.5), (0.95 * w, 0.36)):
            icon(d, "pylon", x, h * (0.92 - s), h * s, col)
        for k in range(3):
            pts = [(0, h * (0.32 + k * 0.05))]
            for i in range(1, 21):
                x = i / 20 * w
                pts.append((x, h * (0.32 + k * 0.05) + math.sin(i / 20 * math.pi * 3) * h * 0.05))
            d.line(pts, fill=col, width=max(1, int(h * 0.006)))
    elif kind in ("harbour", "flood", "uboat"):
        wl = h * (0.8 if kind != "flood" else 0.62)
        if kind == "harbour":
            for x in (0.5 * w, 0.72 * w):
                d.line([(x, wl), (x, h * 0.2)], fill=col, width=int(h * 0.025))
                d.line([(x - h * 0.15, h * 0.24), (x + h * 0.55, h * 0.18)], fill=col, width=int(h * 0.02))
                d.line([(x + h * 0.45, h * 0.19), (x + h * 0.45, h * 0.45)], fill=col, width=max(1, int(h * 0.006)))
            d.rectangle([0.2 * w, wl - h * 0.18, 0.42 * w, wl], fill=col)
            d.polygon([(0.2 * w, wl - h * 0.18), (0.31 * w, wl - h * 0.3), (0.42 * w, wl - h * 0.18)], fill=col)
            for i in range(6):
                window(0.22 * w + i * h * 0.12, wl - h * 0.1, 0.22 * w + i * h * 0.12 + h * 0.04, wl - h * 0.05)
        if kind == "flood":
            for x0, x1, rt in ((0.15, 0.3, 0.2), (0.45, 0.62, 0.3), (0.75, 0.9, 0.24)):
                d.rectangle([x0 * w, wl - h * rt * 0.5, x1 * w, wl + h * 0.1], fill=col)
                d.polygon([(x0 * w, wl - h * rt * 0.5), ((x0 + x1) / 2 * w, wl - h * rt), (x1 * w, wl - h * rt * 0.5)], fill=col)
        if kind == "uboat":
            cx = 0.6 * w
            d.polygon([(cx - h * 1.6, wl), (cx + h * 1.4, wl), (cx + h * 1.6, wl - h * 0.05), (cx - h * 1.5, wl - h * 0.06)], fill=col)
            d.polygon([(cx - h * 0.2, wl - h * 0.05), (cx - h * 0.12, wl - h * 0.3), (cx + h * 0.22, wl - h * 0.3), (cx + h * 0.3, wl - h * 0.05)], fill=col)
            d.line([(cx + h * 0.05, wl - h * 0.3), (cx + h * 0.05, wl - h * 0.45)], fill=col, width=max(1, int(h * 0.012)))
        water = tuple(int(c * 0.8) for c in col[:3]) + (235,)
        d.rectangle([0, wl, w, h], fill=water)
        for i in range(30):
            y = rng.uniform(wl + 2, h)
            x = rng.uniform(0, w)
            d.line([(x, y), (x + rng.uniform(10, 60) * SS, y)], fill=(warm[0], warm[1], warm[2], 40), width=max(1, SS))
    elif kind == "factory":
        hill(h * 0.92, h * 0.01, 3.0)
        for i in range(7):
            x0 = 0.25 * w + i * h * 0.38
            d.polygon([(x0, h * 0.92), (x0, h * 0.6), (x0 + h * 0.3, h * 0.48), (x0 + h * 0.3, h * 0.92)], fill=col)
            window(x0 + h * 0.06, h * 0.68, x0 + h * 0.22, h * 0.74)
        for x in (0.4 * w, 0.55 * w, 0.82 * w):
            d.rectangle([x, h * 0.1, x + h * 0.07, h * 0.92], fill=col)
            d.ellipse([x - h * 0.02, h * 0.04, x + h * 0.09, h * 0.12], fill=(warm[0], warm[1], warm[2], 120))
    elif kind == "wing":
        d.polygon([(0.25 * w, h), (0.55 * w, h * 0.35), (0.62 * w, h * 0.32), (w, h * 0.55), (w, h)], fill=col)
        d.line([(0.56 * w, h * 0.36), (w, h * 0.6)], fill=(warm[0], warm[1], warm[2], 70), width=max(1, int(h * 0.01)))
    elif kind == "clouds":
        pass
    elif kind == "desert":
        d.polygon([(0, h), (0, h * 0.7), (0.1 * w, h * 0.68), (0.14 * w, h * 0.5), (0.26 * w, h * 0.5), (0.3 * w, h * 0.72), (0.7 * w, h * 0.74),
                   (0.76 * w, h * 0.56), (0.92 * w, h * 0.56), (0.95 * w, h * 0.75), (w, h * 0.76), (w, h)], fill=col)
        cx = 0.58 * w
        for i in range(9):
            x = cx + i * h * 0.12
            d.line([(x, h * 0.92), (x, h * 0.55)], fill=col, width=max(1, int(h * 0.01)))
        for v in (0.56, 0.74):
            d.line([(cx, h * v), (cx + h * 0.96, h * v)], fill=col, width=max(1, int(h * 0.008)))
        for i in range(30):
            x = cx + rng.uniform(0, h * 0.96)
            y = rng.uniform(h * 0.56, h * 0.9)
            d.line([(x - 6, y - 6), (x + 6, y + 6)], fill=(0, 0, 0, 120), width=1)
        icon(d, "dish", 0.2 * w, h * 0.38, h * 0.14, col)
        d.rectangle([0, h * 0.92, w, h], fill=col)
    elif kind in ("moon", "moon_ring"):
        grey = (int(col[0] * 0.6 + 70), int(col[1] * 0.6 + 70), int(col[2] * 0.6 + 72), 255)
        pts = [(0, h)]
        for i in range(41):
            pts.append((i / 40 * w, h * 0.78 + h * 0.03 * math.sin(i * 0.7) + h * 0.02 * math.sin(i * 2.3)))
        pts.append((w, h))
        d.polygon(pts, fill=grey)
        for i in range(14):
            x = rng.uniform(0, w)
            y = rng.uniform(h * 0.84, h * 0.98)
            r = rng.uniform(8, 30) * SS
            d.ellipse([x - r, y - r * 0.3, x + r, y + r * 0.3], fill=(grey[0] - 30, grey[1] - 30, grey[2] - 30, 255))
        if kind == "moon_ring":   # T-626: nine stones in a ring seen from the ground, each with its mark lit
            d.ellipse([w * 0.27, h * 0.8, w * 0.73, h * 1.04], fill=(58, 38, 84, 255))
            d.ellipse([w * 0.45, h * 0.86, w * 0.55, h * 0.94], fill=(196, 140, 255, 255))
            stones = []
            for i in range(9):
                a = (i + 0.5) / 9 * math.tau - math.pi / 2
                stones.append((math.sin(a), math.cos(a)))
            for sa, ca in sorted(stones, key=lambda s: s[0]):   # the far ones first
                x = w * 0.5 + ca * w * 0.25
                y = h * 0.92 + sa * h * 0.11
                ht = h * (0.4 + 0.16 * sa)
                b = ht * 0.17
                d.polygon([(x - b, y), (x - b * 0.8, y - ht * 0.86), (x + b * 0.1, y - ht), (x + b * 0.8, y - ht * 0.8), (x + b, y)], fill=(30, 22, 44, 255), outline=(108, 72, 160, 255))
                r = b * 0.55
                d.ellipse([x - r, y - ht * 0.58 - r, x + r, y - ht * 0.58 + r], fill=(214, 168, 255, 255))
    elif kind == "hangar":
        d.pieslice([0.35 * w, h * 0.35, 0.9 * w, h * 1.65], 180, 360, fill=col)
        d.rectangle([0, h * 0.95, w, h], fill=col)
        icon(d, "wing", 0.3 * w, h * 0.3, h * 0.22, col)
    elif kind in ("forest_snow", "fence_snow"):
        snow = (232, 238, 244, 255)
        hill(h * 0.8, h * 0.04, 4.0, 0.5)
        for i in range(16 if kind == "forest_snow" else 7):
            x = rng.uniform(0, w)
            pine(x, h * 0.84, rng.uniform(0.4, 0.75) * h, col, snow)
        pts = [(0, h)]
        for i in range(41):
            pts.append((i / 40 * w, h * 0.86 + h * 0.03 * math.sin(i * 0.9)))
        pts.append((w, h))
        d.polygon(pts, fill=snow)
        if kind == "fence_snow":
            for i in range(28):
                x = 0.2 * w + i * h * 0.15
                d.rectangle([x, h * 0.6 + (i % 2) * h * 0.03, x + h * 0.06, h * 0.9], fill=col)
            d.line([(0.2 * w, h * 0.68), (w, h * 0.7)], fill=col, width=max(1, int(h * 0.01)))


# ============================================================ effects (t in [0, 1) for animated ones)

def fx_layer(name, base, spec, t, rng_seed, anim):
    h, w = base.shape[0], base.shape[1]
    ink = rgb(spec.get("ink", "#ffd27a"))
    r = np.random.default_rng(rng_seed)
    moving = (anim == name)
    tt = t if moving else 0.0
    if name in ("snow", "snow_still"):
        im, d = layer(w, h)
        for i in range(260):
            x0, y0 = r.uniform(0, w), r.uniform(0, h)
            sz = r.uniform(0.6, 2.4) * SS
            y = (y0 + tt * h * (0.5 + sz / (2.4 * SS))) % h
            x = x0 + math.sin(tt * math.tau + i) * 4 * SS
            d.ellipse([x - sz, y - sz, x + sz, y + sz], fill=(240, 244, 250, int(120 + sz * 40)))
        return over(base, im)
    if name == "rain":
        im, d = layer(w, h)
        for i in range(180):
            x0, y0 = r.uniform(0, w), r.uniform(0, h)
            y = (y0 + tt * h * 2) % h
            x = (x0 - tt * h * 0.5) % w
            d.line([(x, y), (x - 6 * SS, y + 22 * SS)], fill=(170, 190, 210, 60), width=SS)
        return over(base, im)
    if name == "embers":
        im, d = layer(w, h)
        for i in range(140):
            x0, y0 = r.uniform(0.2 * w, w), r.uniform(0, h)
            sp = r.uniform(0.6, 1.4)
            y = (y0 - tt * h * sp) % h
            x = x0 + math.sin(tt * math.tau * 2 + i) * 6 * SS
            a = int(255 * (y / h) ** 0.7)
            sz = r.uniform(0.8, 2.2) * SS
            d.ellipse([x - sz, y - sz, x + sz, y + sz], fill=(255, int(150 + 80 * r.random()), 60, a))
        return over(base, im.filter(ImageFilter.GaussianBlur(SS * 0.6)))
    if name == "fog":
        n = r.random((8, 40)).astype(np.float32)
        fog = np.asarray(Image.fromarray((n * 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), dtype=np.float32) / 255.0
        band = np.clip((np.linspace(0, 1, h)[:, None] - 0.45) * 2.0, 0, 1)
        return base + (fog * band * 0.18)[..., None]
    if name in ("rays", "rays_soft"):
        sun = spec.get("sun", spec.get("moon", [0.62, 0.4]))
        cx, cy = sun[0] * w, sun[1] * h
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
        ang = np.arctan2(ys - cy, xs - cx)
        rays = (0.5 + 0.5 * np.sin(ang * 18.0)) ** 6
        fall = radial(w, h, cx, cy, w * 0.55)
        k = 0.22 if name == "rays" else 0.12
        return base + (rays * fall * k)[..., None] * ink[None, None, :]
    if name == "grain":
        g = np.random.default_rng(rng_seed + 7).normal(0, 0.025, (h, w, 1)).astype(np.float32)
        return base + g
    if name == "glow_pulse":
        k = 0.55 + 0.45 * math.sin(tt * math.tau) if moving else 0.8
        return add_glow(base, 0.62 * w, 0.5 * h, h * 1.4, ink, 0.55 * k)
    if name == "lightning":
        frame = int(round(tt * FRAMES)) % FRAMES if moving else 2
        if frame in (2, 3):
            b = base + (0.28 if frame == 2 else 0.12)
            im, d = layer(w, h)
            x = 0.45 * w
            pts = [(x, 0)]
            yy = 0
            rr = np.random.default_rng(rng_seed + 3)
            while yy < h * 0.8:
                yy += rr.uniform(8, 20) * SS
                x += rr.uniform(-14, 14) * SS
                pts.append((x, yy))
            d.line(pts, fill=(230, 235, 255, 255 if frame == 2 else 120), width=2 * SS)
            return over(b, im.filter(ImageFilter.GaussianBlur(SS * 0.5)))
        return base
    if name == "waves":
        im, d = layer(w, h)
        for k in range(7):
            y0 = h * (0.66 + k * 0.05)
            pts = []
            for i in range(81):
                x = i / 80 * w
                pts.append((x, y0 + math.sin(i / 80 * math.tau * (3 + k) - tt * math.tau * (1 if k % 2 else -1)) * h * 0.012))
            d.line(pts, fill=(int(ink[0] * 255), int(ink[1] * 255), int(ink[2] * 255), 70 + k * 12), width=max(1, SS))
        return over(base, im)
    if name == "searchlight":
        ang = math.radians(-90 + (math.sin(tt * math.tau) * 38 if moving else 18))
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
        cx, cy = 0.62 * w, h * 0.95
        a = np.arctan2(ys - cy, xs - cx)
        diff = np.abs(np.angle(np.exp(1j * (a - ang))))
        beam = np.clip(1.0 - diff / 0.09, 0, 1) ** 1.5 * np.clip(1.0 - np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2) / (w * 0.7), 0, 1)
        return base + (beam * 0.45)[..., None] * np.array([0.9, 0.92, 0.85], np.float32)[None, None, :]
    if name in ("clouds", "clouds_drift"):
        im, d = layer(w, h)
        for i in range(26):
            x0, y0 = r.uniform(0, w), r.uniform(h * 0.55, h * 1.0)
            rw, rh = r.uniform(60, 160) * SS, r.uniform(16, 40) * SS
            x = (x0 + tt * w) % w if moving else x0
            for dx in (-w, 0, w):
                d.ellipse([x + dx - rw, y0 - rh, x + dx + rw, y0 + rh], fill=(200, 210, 225, 60))
        return over(base, im.filter(ImageFilter.GaussianBlur(10 * SS)))
    if name == "radar":
        cx, cy, rad = 0.62 * w, 0.5 * h, 0.44 * h
        ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
        ang = np.arctan2(ys - cy, xs - cx)
        sweep = (tt if moving else 0.3) * math.tau
        behind = np.mod(sweep - ang, math.tau)
        trail = np.clip(1.0 - behind / 1.8, 0, 1) ** 2
        inside = (np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2) < rad).astype(np.float32)
        out = base + (trail * inside * 0.5)[..., None] * ink[None, None, :]
        im, d = layer(w, h)
        rr = np.random.default_rng(rng_seed + 11)
        for i in range(6):
            a = rr.uniform(0, math.tau)
            dist = rr.uniform(0.2, 0.9) * rad
            pa = np.mod(sweep - a, math.tau)
            alpha = int(255 * max(0.0, 1.0 - pa / 3.0))
            x, y = cx + math.cos(a) * dist, cy + math.sin(a) * dist
            d.ellipse([x - 3 * SS, y - 3 * SS, x + 3 * SS, y + 3 * SS], fill=(160, 255, 180, alpha))
        return over(out, im)
    if name == "heat":
        return base + (np.linspace(0, 1, h)[:, None, None] ** 3 * 0.08) * ink[None, None, :]
    if name in ("stars", "star_streaks"):
        im, d = layer(w, h)
        for i in range(300):
            x0, y0 = r.uniform(0, w), r.uniform(0, h * 0.8)
            br = int(r.uniform(90, 255))
            if name == "star_streaks":
                sp = r.uniform(0.5, 1.5)
                x = (x0 - tt * w * sp) % w
                d.line([(x, y0), (x + sp * 30 * SS, y0)], fill=(220, 225, 255, br // 2), width=max(1, SS // 2 + 1))
            else:
                s = r.uniform(0.4, 1.4) * SS
                d.ellipse([x0 - s, y0 - s, x0 + s, y0 + s], fill=(235, 238, 255, br))
        return over(base, im)
    if name == "field_lines":
        im, d = layer(w, h)
        cx, cy = 0.62 * w, 0.5 * h
        for k in range(1, 7):
            rx, ry = h * 0.25 * k, h * 0.12 * k
            d.ellipse([cx - rx, cy - h * 0.38 - ry, cx + rx, cy - h * 0.38 + ry], outline=(int(ink[0] * 255), int(ink[1] * 255), int(ink[2] * 255), 60), width=SS)
        return over(base, im)
    if name == "waves_radio":
        im, d = layer(w, h)
        cx, cy = 0.62 * w + 0.85 * 0.4 * h, 0.5 * h - 1.0 * 0.4 * h
        for k in range(1, 6):
            rr2 = h * 0.1 * k
            d.arc([cx - rr2, cy - rr2, cx + rr2, cy + rr2], 200, 340, fill=(int(ink[0] * 255), int(ink[1] * 255), int(ink[2] * 255), 140 - k * 22), width=SS * 2)
        return over(base, im)
    if name == "flicker":
        return base   # handled by the object / sign brightness (flicker_level)
    return base


FLICKER = [1.0, 1.0, 0.35, 1.0, 0.85, 0.2, 1.0, 0.95]


def flicker_level(spec, t):
    if spec.get("anim") != "flicker":
        return 1.0
    return FLICKER[int(round(t * FRAMES)) % FRAMES]


# ============================================================ scenes

def scene_frame(cid, spec, t):
    w, h = W * SS, H * SS
    seed = seed_of(cid)
    rng = np.random.default_rng(seed)
    c1, c2 = rgb(spec["sky"][0]), rgb(spec["sky"][1])
    scene = spec.get("scene", "skyline")
    anim = spec.get("anim", "")
    fl = flicker_level(spec, t)
    if scene == "paper":
        base = vgrad(w, h, c1, c2, 1.4)
        fib = np.random.default_rng(seed).normal(0, 1, (h // 4, w // 4)).astype(np.float32)
        fib = np.asarray(Image.fromarray(np.clip(fib * 40 + 128, 0, 255).astype(np.uint8)).resize((w, h), Image.BICUBIC), np.float32) / 255.0 - 0.5
        base = base + fib[..., None] * 0.06
        base = base * (0.75 + 0.25 * radial(w, h, w * 0.5, h * 0.5, w * 0.7))[..., None]
        im, d = layer(w, h)
        ink = (60, 52, 40, 70)
        if spec.get("lines"):
            for i in range(9):
                y = h * (0.12 + i * 0.1)
                d.line([(0, y), (w, y)], fill=(70, 90, 140, 55), width=SS)
            d.line([(w * 0.18, 0), (w * 0.18, h)], fill=(160, 40, 40, 70), width=SS)
            for i in range(26):
                x = rng.uniform(w * 0.2, w * 0.95)
                y = h * (0.12 + rng.integers(0, 8) * 0.1) - 4 * SS
                d.line([(x, y), (x + rng.uniform(30, 120) * SS, y)], fill=ink, width=2 * SS)
        if spec.get("map"):
            for k in range(7):
                pts = []
                cx, cy = w * rng.uniform(0.3, 0.8), h * rng.uniform(0.3, 0.7)
                for i in range(41):
                    a = i / 40 * math.tau
                    rr = (20 + k * 18) * SS * (1 + 0.25 * math.sin(a * 3 + k))
                    pts.append((cx + math.cos(a) * rr * 2.2, cy + math.sin(a) * rr))
                d.line(pts, fill=(110, 90, 60, 70), width=SS)
            route = [(w * 0.25, h * 0.8), (w * 0.4, h * 0.55), (w * 0.52, h * 0.62), (w * 0.66, h * 0.3)]
            for i in range(len(route) - 1):
                (x0, y0), (x1, y1) = route[i], route[i + 1]
                for k in range(12):
                    if k % 2 == 0:
                        a, b = k / 12, (k + 1) / 12
                        d.line([(x0 + (x1 - x0) * a, y0 + (y1 - y0) * a), (x0 + (x1 - x0) * b, y0 + (y1 - y0) * b)], fill=(150, 30, 30, 200), width=2 * SS)
            x, y = route[-1]
            d.line([(x - 12 * SS, y - 12 * SS), (x + 12 * SS, y + 12 * SS)], fill=(150, 30, 30, 230), width=3 * SS)
            d.line([(x - 12 * SS, y + 12 * SS), (x + 12 * SS, y - 12 * SS)], fill=(150, 30, 30, 230), width=3 * SS)
        if spec.get("pass_"):
            d.rectangle([w * 0.3, h * 0.12, w * 0.92, h * 0.88], outline=(60, 50, 30, 150), width=3 * SS)
            d.rectangle([w * 0.33, h * 0.22, w * 0.43, h * 0.75], outline=(60, 50, 30, 120), width=2 * SS)
            for i in range(5):
                d.line([(w * 0.47, h * (0.28 + i * 0.11)), (w * rng.uniform(0.65, 0.88), h * (0.28 + i * 0.11))], fill=ink, width=2 * SS)
        if spec.get("stamp"):
            sc = rgb(spec["stamp"])
            col = tup(sc, 0.75)
            cx, cy, rr = w * 0.7, h * 0.5, h * 0.36
            d.ellipse([cx - rr, cy - rr, cx + rr, cy + rr], outline=col, width=4 * SS)
            d.ellipse([cx - rr * 0.78, cy - rr * 0.78, cx + rr * 0.78, cy + rr * 0.78], outline=col, width=2 * SS)
            icon(d, "star", cx, cy, rr * 0.5, col)
            im = im.rotate(-14, center=(cx, cy))
        base = over(base, im)
    elif scene == "pattern":
        base = vgrad(w, h, c1, c2, 1.0)
        ink = rgb(spec.get("ink", "#888888"))
        im, d = layer(w, h)
        col = tup(ink, 0.5)
        kind = spec.get("kind", "stripes")
        if kind == "stripes":
            for i in range(-10, 40):
                x = i * 60 * SS
                d.polygon([(x, h), (x + 28 * SS, h), (x + 28 * SS + h, 0), (x + h, 0)], fill=tup(ink, 0.22))
            for i in range(3):
                y = h * (0.15 + i * 0.08)
                d.rectangle([w * 0.55, y, w * 0.98, y + h * 0.04], fill=tup(ink, 0.6))
        elif kind == "chevrons":
            for i in range(9):
                icon(d, "chevrons", w * (0.1 + i * 0.12), h * 0.5, h * 0.42, tup(ink, 0.18 + 0.04 * (i % 3)))
        elif kind == "hooks":
            for i in range(16):
                x = w * (0.04 + i * 0.065)
                d.line([(x, 0), (x, h * 0.5 + (i % 3) * h * 0.06)], fill=col, width=2 * SS)
                y = h * 0.5 + (i % 3) * h * 0.06
                d.arc([x - 10 * SS, y, x + 10 * SS, y + 22 * SS], 0, 200, fill=col, width=3 * SS)
                if i % 2 == 0:
                    d.rectangle([x - 18 * SS, y + 18 * SS, x + 18 * SS, y + 60 * SS], fill=tup(ink, 0.28))
        elif kind == "wire":
            for k in range(3):
                y0 = h * (0.3 + k * 0.22)
                pts = [(i / 60 * w, y0 + math.sin(i * 0.5 + k) * 6 * SS) for i in range(61)]
                d.line(pts, fill=col, width=2 * SS)
                for i in range(0, 60, 3):
                    x, y = pts[i]
                    d.line([(x - 8 * SS, y - 8 * SS), (x + 8 * SS, y + 8 * SS)], fill=col, width=2 * SS)
                    d.line([(x - 8 * SS, y + 8 * SS), (x + 8 * SS, y - 8 * SS)], fill=col, width=2 * SS)
        elif kind == "planks":
            for i in range(6):
                y = i * h / 5
                d.line([(0, y), (w, y)], fill=(0, 0, 0, 160), width=3 * SS)
                for k in range(12):
                    yy = y + rng.uniform(4, h / 5 - 4)
                    x0 = rng.uniform(0, w)
                    d.line([(x0, yy), (x0 + rng.uniform(80, 300) * SS, yy)], fill=tup(ink, 0.3), width=SS)
                for x in (rng.uniform(0, w), rng.uniform(0, w)):
                    d.ellipse([x - 3 * SS, y + h * 0.1 - 3 * SS, x + 3 * SS, y + h * 0.1 + 3 * SS], fill=(20, 16, 12, 255))
        elif kind == "hazard":
            for i in range(-10, 50):
                x = i * 70 * SS
                d.polygon([(x, h), (x + 35 * SS, h), (x + 35 * SS + h * 0.6, 0), (x + h * 0.6, 0)], fill=tup(ink, 0.3))
        elif kind == "casings":
            for i in range(90):
                x, y = rng.uniform(0, w), rng.uniform(0, h)
                a = rng.uniform(0, math.pi)
                ln = rng.uniform(10, 18) * SS
                d.line([(x, y), (x + math.cos(a) * ln, y + math.sin(a) * ln)], fill=tup(ink, rng.uniform(0.4, 0.9)), width=int(5 * SS))
        base = over(base, im)
        base = base * (0.7 + 0.3 * radial(w, h, w * 0.6, h * 0.5, w * 0.6))[..., None]
    else:
        base = vgrad(w, h, c1, c2, 1.3)
        if "moon" in spec:
            mx, my = spec["moon"][0] * w, spec["moon"][1] * h
            base = add_glow(base, mx, my, h * 0.9, np.array([0.7, 0.75, 0.85], np.float32), 0.35)
        if "sun" in spec:
            sx, sy = spec["sun"][0] * w, spec["sun"][1] * h
            base = add_glow(base, sx, sy, h * 1.4, np.array([1.0, 0.75, 0.45], np.float32), 0.6)
        if scene == "object":
            ink = rgb(spec.get("ink", "#ffffff"))
            base = add_glow(base, 0.62 * w, 0.5 * h, h * 1.2, ink, 0.35 * fl)
        im, d = layer(w, h)
        if "moon" in spec:
            mx, my = spec["moon"][0] * w, spec["moon"][1] * h
            rr = h * 0.1
            d.ellipse([mx - rr, my - rr, mx + rr, my + rr], fill=(232, 234, 240, 255))
            if spec.get("ground") == "moon" and cid.endswith("smile"):
                d.arc([mx - rr * 0.55, my - rr * 0.4, mx + rr * 0.55, my + rr * 0.6], 20, 160, fill=(60, 60, 70, 255), width=2 * SS)
                for ex in (-0.3, 0.3):
                    d.ellipse([mx + ex * rr - 4 * SS, my - rr * 0.3 - 4 * SS, mx + ex * rr + 4 * SS, my - rr * 0.3 + 4 * SS], fill=(60, 60, 70, 255))
        if "earth" in spec:
            ex, ey = spec["earth"][0] * w, spec["earth"][1] * h
            rr = h * 0.22
            d.ellipse([ex - rr, ey - rr, ex + rr, ey + rr], fill=(60, 110, 190, 255))
            for i in range(9):
                a = rng.uniform(0, math.tau)
                dd = rng.uniform(0, rr * 0.7)
                bx, by = ex + math.cos(a) * dd, ey + math.sin(a) * dd
                br = rng.uniform(0.15, 0.35) * rr
                d.ellipse([bx - br, by - br * 0.6, bx + br, by + br * 0.6], fill=(70, 140, 80, 255) if i % 2 else (235, 240, 245, 220))
            d.pieslice([ex - rr, ey - rr, ex + rr, ey + rr], 100, 280, fill=(0, 0, 0, 170))
        base = over(base, im)
        sil = tuple(int(v * 255) for v in c1 * 0.35) + (255,)
        warm = (255, 200, 110, int(255 * fl))
        if scene == "skyline":
            im, d = layer(w, h)
            ground(d, spec.get("ground", "inn"), w, h, sil, warm, np.random.default_rng(seed + 1), spec)
            base = over(base, im)
        else:
            ink = rgb(spec.get("ink", "#ffffff"))
            shape = spec.get("shape", "bell")
            im, d = layer(w, h)
            extra = {}
            if anim == "spin":
                extra["angle"] = t * 60.0
            col = tup(ink * fl, 1.0)
            icon(d, shape, 0.62 * w, 0.5 * h, h * 0.4, col, extra)
            if anim == "swing":
                im = im.rotate(math.sin(t * math.tau) * 16, center=(0.62 * w, 0.5 * h - h * 0.55), resample=Image.BICUBIC)
            shadow = Image.new("RGBA", im.size, (0, 0, 0, 0))
            shadow.putalpha(im.getchannel("A").point(lambda v: v * 0.6))
            base = over(base, shadow.filter(ImageFilter.GaussianBlur(8 * SS)).transform(im.size, Image.AFFINE, (1, 0, -6 * SS, 0, 1, -8 * SS)))
            base = over(base, im)
    for f in spec.get("fx", []):
        base = fx_layer(f, base, spec, t, seed + seed_of(f), anim)
    # vignette and a slight darkening at the left, where the card's emblem and name sit
    vig = 0.55 + 0.45 * radial(w, h, w * 0.55, h * 0.5, w * 0.62) ** 0.6
    base = base * vig[..., None]
    img = Image.fromarray((np.clip(base, 0, 1) * 255).astype(np.uint8), "RGB")
    return img.resize((W, H), Image.LANCZOS)


# ============================================================ emblems

def emblem(eid, spec):
    s = EMBLEM * 4
    im, d = layer(s, s)
    fill, rim, ink = tup(rgb(spec["fill"])), tup(rgb(spec["rim"])), tup(rgb(spec["ink"]))
    c = s / 2
    badge = spec.get("badge", "circle")
    rw = int(s * 0.04)
    if badge == "circle":
        d.ellipse([s * 0.06, s * 0.06, s * 0.94, s * 0.94], fill=rim)
        d.ellipse([s * 0.06 + rw, s * 0.06 + rw, s * 0.94 - rw, s * 0.94 - rw], fill=fill)
        d.ellipse([s * 0.14, s * 0.14, s * 0.86, s * 0.86], outline=rim, width=max(1, rw // 3))
    elif badge == "shield":
        pts = [(0.1, 0.08), (0.9, 0.08), (0.9, 0.5), (0.5, 0.95), (0.1, 0.5)]
        d.polygon([(x * s, y * s) for x, y in pts], fill=rim)
        inner = [(0.15, 0.13), (0.85, 0.13), (0.85, 0.49), (0.5, 0.88), (0.15, 0.49)]
        d.polygon([(x * s, y * s) for x, y in inner], fill=fill)
    elif badge == "diamond":
        d.polygon([(c, s * 0.04), (s * 0.96, c), (c, s * 0.96), (s * 0.04, c)], fill=rim)
        d.polygon([(c, s * 0.04 + rw * 1.4), (s * 0.96 - rw * 1.4, c), (c, s * 0.96 - rw * 1.4), (s * 0.04 + rw * 1.4, c)], fill=fill)
    elif badge == "wreath":
        d.ellipse([s * 0.18, s * 0.18, s * 0.82, s * 0.82], fill=fill, outline=rim, width=rw)
        for side in (-1, 1):
            for i in range(9):
                a = math.radians(110 + i * 17) if side < 0 else math.radians(70 - i * 17)
                x, y = c + math.cos(a) * s * 0.4, c + math.sin(a) * s * 0.4
                lr = s * 0.055
                d.ellipse([x - lr, y - lr * 0.55, x + lr, y + lr * 0.55], fill=rim)
    icon(d, spec["icon"], c, c * (0.94 if badge == "shield" else 1.0), s * 0.27, ink, dict(spec, bg=fill))
    sh = Image.new("RGBA", im.size, (0, 0, 0, 0))
    sh.putalpha(im.getchannel("A").point(lambda v: v * 0.5))
    out = Image.alpha_composite(sh.filter(ImageFilter.GaussianBlur(s * 0.012)), im)
    return out.resize((EMBLEM, EMBLEM), Image.LANCZOS)


# ============================================================ portraits

def portrait(survivor):
    src = os.path.join(ROOT, "docs", "captures", "t267", "after", "04_solo_character_%s.jpg" % survivor)
    im = Image.open(src).convert("RGB")
    view = im.crop((882, 158, 1226, 540))   # the 3D view panel of the T-267 Solo page
    a = np.asarray(view, np.float32)
    lum = a.mean(axis=2)
    ys, xs = np.where(lum > 40)
    if len(xs) == 0:
        return view.resize((EMBLEM, EMBLEM))
    x0, x1, y0, y1 = xs.min(), xs.max(), ys.min(), ys.max()
    fh = y1 - y0
    cx = (x0 + x1) / 2
    side = fh * 0.34
    box = (int(cx - side / 2), int(y0 - side * 0.08), int(cx + side / 2), int(y0 - side * 0.08 + side))
    crop = view.crop(box).resize((EMBLEM, EMBLEM), Image.LANCZOS)
    arr = np.asarray(crop, np.float32) / 255.0
    bg = vgrad(EMBLEM, EMBLEM, rgb("#1a1814"), rgb("#3a3226"))
    mask = np.clip((arr.mean(axis=2, keepdims=True) - 0.05) * 6, 0, 1)
    out = arr * mask + bg * (1 - mask)
    return Image.fromarray((np.clip(out, 0, 1) * 255).astype(np.uint8))


# ============================================================ rows without an art spec (other sections' tables)

COSMETICS_DIR = os.path.join(ROOT, "data", "gravelight", "cosmetics")
PALETTES = [("#0b0d14", "#2c3550", "#d9c38a"), ("#120806", "#4a2210", "#ffb35a"), ("#06100a", "#1c3a26", "#9ae0a8"),
            ("#0e0a14", "#34204a", "#c8a0ff"), ("#0a1016", "#2a4656", "#a8d8f0"), ("#14120c", "#3e3622", "#e0c878"),
            ("#100a0a", "#3a1818", "#ff8a6a"), ("#0c0c0c", "#30302c", "#d8d8d0")]
SEALED_PALETTE = ("#05040a", "#1a1028", "#b090e0")
KEYWORDS = [("plank", "crate"), ("hammer", "anvil"), ("tally", "tally"), ("target", "crosshair"), ("key", "lantern"),
            ("lever", "pylon"), ("dice", "crate"), ("purse", "tin"), ("whetstone", "spike"), ("bandage", "lens"),
            ("pip", "star"), ("lamp", "lamp"), ("lantern", "lantern"), ("bell", "bell"), ("radio", "radio"), ("gear", "gear"),
            ("wrench", "wrench"), ("anchor", "anchor"), ("wing", "wing"), ("moon", "crescent"), ("star", "star"),
            ("roll", "ledger"), ("ledger", "ledger"), ("clock", "clock"), ("bottle", "bottle"), ("grenade", "grenade"),
            ("boom", "grenade"), ("fire", "flame"), ("flame", "flame"), ("wave", "wave"), ("magnet", "magnet"), ("torch", "torch"),
            ("medic", "poppy"), ("revive", "poppy"), ("crown", "star"), ("skull", "poppy"), ("shield", "chevrons"), ("tag", "dogtag")]
SHAPES = ["bell", "lantern", "lamp", "gear", "clock", "crate", "star", "ledger", "crosshair", "tally", "anchor", "torch"]
BADGES = ["circle", "shield", "diamond"]


def _shape_for(rid, name, pool):
    key = (rid + " " + name).lower()
    for word, shape in KEYWORDS:
        if word in key and shape in pool:
            return shape
    return pool[seed_of(rid) % len(pool)]


def auto_spec(kind, row):
    """A deterministic art spec for a row that has none (e.g. section 4's challenge rewards)."""
    rid = row["id"]
    sealed = bool(row.get("sealed", False))
    c1, c2, ink = SEALED_PALETTE if sealed else PALETTES[seed_of(rid) % len(PALETTES)]
    grounds = {"_inn": "inn", "_mine": "mine", "_harbour": "harbour", "_works": "factory", "_crane": "wing",
               "_hangar": "hangar", "_moon": "moon"}
    if kind == "calling_card":
        for word, g in grounds.items():
            if rid.endswith(word):
                spec = {"scene": "skyline", "sky": [c1, c2], "ground": g, "fx": ["fog", "grain"] if g not in ("moon", "wing") else ["stars", "grain"]}
                if g in ("inn", "mine", "harbour"):
                    spec["moon"] = [0.78, 0.28]
                if g == "moon":
                    spec["earth"] = [0.7, 0.32]
                return spec
        return {"scene": "object", "sky": [c1, c2], "shape": _shape_for(rid, row.get("name", ""), SHAPES + ["wave", "flame", "radio", "anvil"]),
                "ink": ink, "fx": (["stars", "grain"] if sealed else ["rays_soft", "grain"]) if seed_of(rid + "fx") % 2 else ["grain"]}
    icons = SHAPES + ["poppy", "chevrons", "dogtag", "wrench", "crescent", "wing", "magnet", "wave", "flame"]
    return {"badge": BADGES[seed_of(rid) % len(BADGES)], "fill": c1, "rim": ink, "icon": _shape_for(rid, row.get("name", ""), icons), "ink": ink}


def other_rows():
    """calling_card / emblem rows from every cosmetics table but cards.json that carry no art spec."""
    cards, ems = {}, {}
    for fn in sorted(os.listdir(COSMETICS_DIR)):
        if not fn.endswith(".json") or fn == "cards.json":
            continue
        d = json.load(open(os.path.join(COSMETICS_DIR, fn), encoding="utf-8"))
        for r in d.get("calling_card", []):
            if isinstance(r, dict) and "id" in r:
                cards[r["id"]] = r.get("art") or auto_spec("calling_card", r)
        for r in d.get("emblem", []):
            if isinstance(r, dict) and "id" in r:
                ems[r["id"]] = r.get("art") or auto_spec("emblem", r)
    return cards, ems


# ============================================================ main

def write_meta(folder):
    os.makedirs(folder, exist_ok=True)
    for name, text in (("LICENSE.txt", LICENSE), ("SOURCE.txt", SOURCE)):
        with open(os.path.join(folder, name), "w", encoding="utf-8", newline="\n") as f:
            f.write(text)


def main():
    only = None
    check = "--check" in sys.argv
    if "--only" in sys.argv:
        only = sys.argv[sys.argv.index("--only") + 1]
    missing_only = "--missing" in sys.argv
    data = json.load(open(CARDS, encoding="utf-8"))
    cards = {}
    for r in data.get("calling_card", []):
        if "art" in r:
            cards[r["id"]] = r["art"] if "sky" in r["art"] else auto_spec("calling_card", r)   # T-299 rows carry only a set tag
    cards.update(data.get("legacy_art", {}))
    ems = {}
    for r in data.get("emblem", []):
        if "art" in r:
            ems[r["id"]] = r["art"] if "badge" in r["art"] else auto_spec("emblem", r)
    ems.update(data.get("legacy_emblem_art", {}))
    oc, oe = other_rows()
    for k, v in oc.items():
        cards.setdefault(k, v)
    for k, v in oe.items():
        ems.setdefault(k, v)
    bg_dir, em_dir, po_dir = (os.path.join(OUT, k) for k in ("bg", "emblem", "portrait"))
    missing = []
    for cid in cards:
        if not os.path.exists(os.path.join(bg_dir, cid + ".jpg")):
            missing.append(cid)
        if cards[cid].get("anim") and not os.path.exists(os.path.join(bg_dir, cid + "_anim.jpg")):
            missing.append(cid + "_anim")
    for eid in ems:
        if not os.path.exists(os.path.join(em_dir, eid + ".png")):
            missing.append(eid)
    if check:
        print("missing:", missing if missing else "none")
        return 1 if missing else 0
    write_meta(OUT)
    for folder in (bg_dir, em_dir, po_dir):
        os.makedirs(folder, exist_ok=True)
    for cid, spec in cards.items():
        if only and cid != only:
            continue
        if missing_only and cid not in missing and cid + "_anim" not in missing:
            continue
        if spec.get("anim"):
            frames = [scene_frame(cid, spec, i / FRAMES) for i in range(FRAMES)]
            strip = Image.new("RGB", (W, H * FRAMES))
            for i, f in enumerate(frames):
                strip.paste(f, (0, i * H))
            strip.save(os.path.join(bg_dir, cid + "_anim.jpg"), quality=86, optimize=True)
            frames[0].save(os.path.join(bg_dir, cid + ".jpg"), quality=88, optimize=True)
        else:
            scene_frame(cid, spec, 0.0).save(os.path.join(bg_dir, cid + ".jpg"), quality=88, optimize=True)
        print("card", cid)
    for eid, spec in ems.items():
        if only and eid != only:
            continue
        if missing_only and eid not in missing:
            continue
        emblem(eid, spec).save(os.path.join(em_dir, eid + ".png"), optimize=True)
        print("emblem", eid)
    if not only and not missing_only:
        for s in ("dutch", "peg", "deacon", "wren"):
            portrait(s).save(os.path.join(po_dir, s + ".png"), optimize=True)
            print("portrait", s)
    return 0


if __name__ == "__main__":
    sys.exit(main())

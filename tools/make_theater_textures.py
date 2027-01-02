#!/usr/bin/env python3
"""The Hollow Theater's surface sets (T-639), all painted here with numpy: our own work, nothing traced.

    python3 tools/make_theater_textures.py [out folder] [set,set]

Writes <out>/<set>/textures/<set>_{albedo,normal,orm}.png, 1024 or 2048 square and tileable, for MaterialLibrary
(materials.json "set": "res://assets/ours/textures/<set>"). ORM: occlusion, roughness, metal.
  th_marble   a chequer of cream and green-black marble, veined, cracked and dusty (1 m slabs, 2 m a repeat)
  th_damask   ox-blood wallpaper with a gold leaf-and-plume repeat, stained from the top and split at the seams
  th_carpet   a worn red runner's field: a lozenge with a star, threadbare along the walk
  th_gilt     gold leaf over red bole on moulded plaster, rubbed through and flaking
  th_velvet   crushed velvet, moth-eaten and bleached in streaks
  th_fresco   the ceilings' ochre plaster: cracks, tide marks of old water, patches fallen to the lath
"""
import os
import sys

import cv2
import numpy as np

N = 1024
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "ours", "textures")
yy, xx = np.mgrid[0:N, 0:N].astype(np.float32) / N


def res(n):
    global N, yy, xx
    N = n; yy, xx = np.mgrid[0:N, 0:N].astype(np.float32) / N


def noise(rng, cells):
    """Smooth tileable value noise, 0..1, `cells` across."""
    g = rng.random((cells, cells)).astype(np.float32)
    g = np.pad(g, ((2, 3), (2, 3)), mode="wrap")
    s = N / cells
    u = (np.arange(N) + 0.5) / s + 1.5
    mx, my = np.meshgrid(u.astype(np.float32), u.astype(np.float32))
    return cv2.remap(g, mx, my, cv2.INTER_CUBIC)


def fbm(seed, cells=4, octaves=6, gain=0.5):
    rng = np.random.default_rng(seed)
    out = np.zeros((N, N), np.float32); a = 1.0; t = 0.0
    for o in range(octaves):
        c = cells * 2 ** o
        if c > N // 2:
            break
        out += a * noise(rng, c); t += a; a *= gain
    out /= t
    return (out - out.min()) / (out.max() - out.min())


def warp(img, dx, dy, k):
    mx = (xx + k * (dx - 0.5)) % 1.0 * N; my = (yy + k * (dy - 0.5)) % 1.0 * N
    p = np.pad(img, [(0, 2), (0, 2)] + [(0, 0)] * (img.ndim - 2), mode="wrap")
    return cv2.remap(p, mx.astype(np.float32), my.astype(np.float32), cv2.INTER_LINEAR)


def ridge(seed, cells, width, k=0.12):
    """Thin tileable cracks or veins: 1 on the line, 0 away from it."""
    a = warp(fbm(seed, cells, 5), fbm(seed + 1, cells, 4), fbm(seed + 2, cells, 4), k)
    return np.clip(1.0 - np.abs(a - 0.5) / width, 0, 1)


def blur(a, s):
    p = int(s * 4) + 1
    b = np.pad(a, [(p, p), (p, p)] + [(0, 0)] * (a.ndim - 2), mode="wrap")
    return cv2.GaussianBlur(b, (0, 0), s)[p:-p, p:-p]


def lin(a, b, k):
    k = np.clip(k, 0, 1)
    return a + (np.asarray(b, np.float32) - a) * (k[..., None] if np.ndim(a) == 3 or np.ndim(b) == 1 else k)


def col(rgb):
    return np.ones((N, N, 3), np.float32) * np.array(rgb, np.float32)


def save(name, alb, height, rough, metal=None, ao=None, bump=3.0):
    d = os.path.join(OUT, name, "textures"); os.makedirs(d, exist_ok=True)
    gx = (np.roll(height, -1, 1) - np.roll(height, 1, 1)) * bump * 8
    gy = (np.roll(height, -1, 0) - np.roll(height, 1, 0)) * bump * 8
    n = np.dstack([-gx, gy, np.ones_like(gx)]); n /= np.linalg.norm(n, axis=2, keepdims=True)   # +Y up (OpenGL), as the other sets
    if ao is None:
        ao = np.clip(1.0 - 2.2 * np.clip(blur(height, 9) - height, 0, 1), 0.35, 1)
    orm = np.dstack([ao, np.clip(rough, 0.04, 1), np.zeros_like(rough) if metal is None else metal])
    for m, a in (("albedo", alb), ("normal", n * 0.5 + 0.5), ("orm", orm)):
        cv2.imwrite(os.path.join(d, f"{name}_{m}.png"), (np.clip(a, 0, 1)[..., ::-1] * 255 + 0.5).astype(np.uint8), [cv2.IMWRITE_PNG_COMPRESSION, 9])
    print(name)


# ---------------------------------------------------------------- motif drawing (supersampled polygons, wrapped)
def stamp(shapes, blur_px=1.2):
    S = 2; im = np.zeros((N * S, N * S), np.uint8)
    for pts in shapes:
        pts = np.asarray(pts, np.float32)
        for ox in (-1, 0, 1):
            for oy in (-1, 0, 1):
                cv2.fillPoly(im, [((pts + (ox, oy)) * N * S).astype(np.int32)], 255, cv2.LINE_AA)
    im = cv2.resize(im, (N, N), interpolation=cv2.INTER_AREA).astype(np.float32) / 255
    return blur(im, blur_px) if blur_px else im


def leaf(cx, cy, a, l, w, curl=0.0, n=18):
    """A plume from (cx, cy) at angle a (0 = up), l long, w wide, curling."""
    L, R = [], []
    for i in range(n + 1):
        t = i / n; b = a + curl * t * t
        x = cx + l * t * np.sin(a + curl * t * t * 0.5); y = cy - l * t * np.cos(a + curl * t * t * 0.5)
        ww = w * np.sin(np.pi * min(1, t * 0.93 + 0.07)) ** 0.8 * (1 - 0.25 * t)
        L.append((x - ww * np.cos(b), y - ww * np.sin(b))); R.append((x + ww * np.cos(b), y + ww * np.sin(b)))
    return L + R[::-1]


def disc(cx, cy, r, n=28):
    return [(cx + r * np.cos(2 * np.pi * i / n), cy + r * np.sin(2 * np.pi * i / n)) for i in range(n)]


def motif(cx, cy, s):
    o = [leaf(cx, cy + .05 * s, 0, .46 * s, .065 * s)]
    for m in (-1, 1):
        o += [leaf(cx, cy + .02 * s, m * .55, .40 * s, .05 * s, m * .9), leaf(cx, cy + .06 * s, m * 1.15, .36 * s, .045 * s, m * 1.3),
              leaf(cx, cy + .09 * s, m * 1.9, .30 * s, .042 * s, -m * 1.4), leaf(cx, cy + .1 * s, m * 2.6, .30 * s, .035 * s, m * 1.0),
              disc(cx + m * .21 * s, cy - .30 * s, .022 * s), disc(cx + m * .31 * s, cy + .02 * s, .018 * s)]
    o += [leaf(cx, cy + .08 * s, np.pi, .34 * s, .035 * s), disc(cx, cy + .07 * s, .052 * s), disc(cx, cy - .46 * s, .022 * s)]
    return o


# ---------------------------------------------------------------- the sets
def marble():
    tx = (xx * 2).astype(int); ty = (yy * 2).astype(int); dark = ((tx + ty) % 2).astype(np.float32)
    v = [ridge(11 + 20 * i, 3, .035, .35) for i in range(2)]; fine = ridge(70, 6, .03, .3); cloud = fbm(5, 4)
    light = lin(col((.70, .655, .56)), (.55, .49, .40), cloud * .8); light = lin(light, (.36, .30, .25), v[0] ** 1.6 * .7); light = lin(light, (.46, .36, .26), fine ** 2 * .45)
    drk = lin(col((.060, .082, .070)), (.105, .135, .115), fbm(8, 5)); drk = lin(drk, (.52, .50, .42), v[1] ** 2.2 * .75); drk = lin(drk, (.30, .31, .26), ridge(91, 7, .02, .3) ** 2 * .5)
    a = light * (1 - dark[..., None]) + drk * dark[..., None]
    jx = np.minimum(xx * 2 % 1, 1 - xx * 2 % 1); jy = np.minimum(yy * 2 % 1, 1 - yy * 2 % 1); joint = np.clip(1 - np.minimum(jx, jy) / .006, 0, 1)
    crack = np.clip(ridge(33, 2, .010, .25) * (fbm(34, 2, 3) > .52), 0, 1); dust = np.clip((fbm(40, 3, 7) - .42) * 2.2, 0, 1)
    a = lin(a, (.10, .08, .06), np.maximum(joint * .85, crack * .9)); a = lin(a, (.34, .29, .23), dust * .62)
    chip = (fbm(51, 24, 3) > .83) * np.clip(1 - np.minimum(jx, jy) / .03, 0, 1)
    a = lin(a, (.22, .19, .16), chip * .8)
    h = .5 - .25 * joint - .22 * crack - .15 * chip + .02 * fbm(60, 64, 2); r = .22 + .55 * dust + .25 * joint + .2 * crack + .06 * cloud
    save("th_marble", a, blur(h, .8), r, bump=2.2)


def damask():
    """2.4 m a repeat: an ogee trellis with a plume in each mesh and a small star where the ribbons cross."""
    res(2048)
    sh = []
    for cx in (.125, .375, .625, .875):
        for cy in (.135, .635) if int(cx * 4) % 2 == 0 else (.385, .885):
            sh += motif(cx, cy, .215)
    lat = np.abs(np.cos(xx * 4 * np.pi) + .92 * np.cos(yy * 4 * np.pi)); lat2 = np.clip(1 - np.abs(lat - .22) / .045, 0, 1) + np.clip(1 - np.abs(lat - .05) / .03, 0, 1) * .8
    g = np.clip(stamp(sh) + lat2, 0, 1); edge = np.clip(g - blur(g, 5), 0, 1)
    sm = []
    for cx, cy in [(x, y) for x in (.125, .625) for y in (.385, .885)] + [(x, y) for x in (.375, .875) for y in (.135, .635)]:
        sm += [disc(cx, cy, .010)] + [leaf(cx, cy, k * np.pi / 2, .040, .009) for k in range(4)] + [leaf(cx, cy, np.pi / 4 + k * np.pi / 2, .026, .006) for k in range(4)]
    s = stamp(sm, .9); weave = .5 + .5 * np.sin(xx * 2 * np.pi * 512); paper = lin(col((.34, .062, .058)), (.24, .042, .046), fbm(3, 4) * 1.0)
    paper *= (1 + .05 * (weave[..., None] - .5)); wear = fbm(9, 6, 6)
    gold = lin(col((.58, .42, .18)), (.40, .27, .11), fbm(13, 8)); m = np.clip(g + s, 0, 1) * np.clip(1.35 - 1.2 * (wear > .62) * wear, .12, 1)
    a = paper * (1 - m[..., None]) + gold * m[..., None]; a = lin(a, (.62, .47, .22), edge * .7 * m)
    tide = np.clip((fbm(21, 2, 6) - .55) * 4, 0, 1); ring = np.clip(1 - np.abs(fbm(21, 2, 6) - .56) / .018, 0, 1)
    a = lin(a, (.16, .105, .07), tide * .55); a = lin(a, (.07, .045, .03), ring * .6)
    mould = np.clip((fbm(27, 10, 6) - .66) * 6, 0, 1) * tide; a = lin(a, (.055, .06, .045), mould * .8)
    bare = (warp(fbm(30, 3, 7), fbm(31, 8), fbm(32, 8), .03) > .865).astype(np.float32); be = np.clip(blur(bare, 3) - bare, 0, 1)
    a = lin(a, (.44, .39, .31), bare * .95); a = lin(a, (.55, .47, .36), be * 1.2)
    h = .5 + .035 * m + .012 * weave - .12 * bare + .05 * be; save("th_damask", a, blur(h, .6), .82 - .30 * m + .1 * bare, .55 * m * (1 - bare), bump=2.0)


def carpet():
    u = xx * 2 % 1 - .5; v = yy * 2 % 1 - .5; d = np.abs(u) + np.abs(v); loz = (np.abs(d - .44) < .020) | (np.abs(d - .385) < .007)
    ang = np.arctan2(v, u); rad = np.hypot(u, v); star = rad < .16 * (1 + .45 * np.cos(8 * ang)) * .72; core = rad < .05
    cu = (xx * 2 + .5) % 1 - .5; cv = (yy * 2 + .5) % 1 - .5; ros = np.hypot(cu, cv) < .085 * (1 + .25 * np.cos(6 * np.arctan2(cv, cu))); rc = np.hypot(cu, cv) < .03
    pile = np.random.default_rng(2).random((N, N)).astype(np.float32); pile = blur(pile, .9); pile = (pile - pile.min()) / (pile.max() - pile.min())
    a = lin(col((.235, .030, .034)), (.165, .018, .026), fbm(3, 4)); a = lin(a, (.42, .285, .11), loz * 1.0); a = lin(a, (.075, .022, .030), star * 1.0); a = lin(a, (.45, .31, .13), core * 1.0); a = lin(a, (.07, .075, .09), ros * 1.0); a = lin(a, (.42, .30, .13), rc * 1.0)
    bare = np.clip((fbm(18, 3, 7) - .50) * 2.6, 0, 1) * (.55 + .45 * (np.sin(yy * 2 * np.pi * 128) * .5 + .5)); a *= (.72 + .5 * pile[..., None]); a = lin(a, (.24, .185, .13), bare * .72)
    dirt = np.clip((fbm(24, 4, 7) - .55) * 3, 0, 1); a = lin(a, (.07, .055, .042), dirt * .6)
    save("th_carpet", a, .5 + .09 * pile * (1 - bare * .7) - .05 * bare, .94 - .04 * bare, bump=2.4)


def gilt():
    leafy = fbm(4, 5, 7); hand = fbm(7, 24, 4); sq = np.clip(1 - np.minimum(np.minimum(xx * 8 % 1, 1 - xx * 8 % 1), np.minimum((yy * 8 + .5 * ((xx * 8).astype(int) % 2)) % 1, 1 - (yy * 8 + .5 * ((xx * 8).astype(int) % 2)) % 1)) / .03, 0, 1)
    gold = lin(col((.60, .43, .175)), (.42, .275, .095), leafy); gold = lin(gold, (.78, .60, .28), np.clip((hand - .6) * 3, 0, 1) * .6); gold = lin(gold, (.36, .22, .08), sq * .35)
    w1 = np.clip((warp(fbm(12, 5, 7), fbm(13, 9), fbm(14, 9), .05) - .55) * 7, 0, 1); w2 = np.clip((warp(fbm(15, 6, 7), fbm(13, 9), fbm(14, 9), .05) - .70) * 9, 0, 1)
    a = lin(gold, (.33, .085, .045), w1 * .9); a = lin(a, (.56, .50, .41), w2 * .95); soot = np.clip((fbm(19, 3, 6) - .38) * 1.9, 0, 1); a = lin(a, (.085, .062, .042), soot * .62)
    m = (1 - w1) * (1 - w2); h = .5 + .03 * hand - .05 * w1 - .11 * w2; save("th_gilt", a, blur(h, .7), .30 + .35 * w1 + .5 * w2 + .28 * soot, np.clip(m - .35 * soot, 0, 1), bump=2.6)


def velvet():
    f = fbm(3, 3, 6); cr = warp(fbm(4, 7, 5), fbm(5, 4), fbm(6, 4), .18); nap = blur(np.random.default_rng(1).random((N, N)).astype(np.float32), .7); nap = (nap - nap.min()) / (nap.max() - nap.min())
    a = lin(col((.245, .020, .026)), (.105, .008, .014), cr); a = lin(a, (.42, .070, .065), np.clip((cr - .62) * 3, 0, 1) * .6)
    a = lin(a, (.33, .145, .10), np.clip((f - .58) * 3, 0, 1) * .5); a *= (.8 + .4 * nap[..., None]); moth = (fbm(9, 40, 3) > .80).astype(np.float32); a = lin(a, (.13, .10, .075), blur(moth, 1) * .8)
    dust = np.clip((fbm(14, 5, 7) - .5) * 2, 0, 1); a = lin(a, (.27, .22, .18), dust * .33)
    save("th_velvet", a, .5 + .10 * cr + .03 * nap - .1 * blur(moth, 1.2), .78 + .14 * dust + .1 * moth, bump=2.4)


def fresco():
    res(2048)
    b = fbm(2, 4, 7); a = lin(col((.60, .505, .37)), (.40, .315, .215), b); a = lin(a, (.60, .53, .42), np.clip((fbm(6, 7, 6) - .6) * 3, 0, 1) * .6)
    t = fbm(11, 2, 7); a = lin(a, (.30, .205, .125), np.clip((t - .55) * 3.2, 0, 1) * .6)
    for k, w in ((.60, .012), (.69, .008)):
        a = lin(a, (.24, .155, .09), np.clip(1 - np.abs(t - k) / w, 0, 1) * .34)
    c1 = np.clip(ridge(21, 3, .0045, .10), 0, 1) * np.clip((fbm(28, 3, 3) - .40) * 6, 0, 1); c2 = np.clip(ridge(25, 8, .006, .2), 0, 1) * (fbm(27, 3, 4) > .48)
    gone = (warp(fbm(31, 3, 7), fbm(32, 9), fbm(33, 9), .04) > .865).astype(np.float32); lath = (np.sin(yy * 2 * np.pi * 88) > -.72).astype(np.float32)
    a = lin(a, (.13, .095, .065), np.maximum(c1 * .85, c2 * .6)); wood = lin(col((.205, .145, .095)), (.13, .09, .06), fbm(35, 12)) * (.25 + .75 * lath[..., None]); a = a * (1 - gone[..., None]) + wood * gone[..., None]
    rim = np.clip(blur(gone, 3) - gone, 0, 1); a = lin(a, (.68, .61, .50), rim)
    h = .55 + .03 * b - .10 * c1 - .06 * c2 - gone * (.24 + .12 * (1 - lath)); save("th_fresco", a, blur(h, .8), .88 + .06 * gone, bump=2.6)


if __name__ == "__main__":
    for f in (marble, damask, carpet, gilt, velvet, fresco):
        if len(sys.argv) < 3 or f.__name__ in sys.argv[2].split(","):
            res(1024); f()

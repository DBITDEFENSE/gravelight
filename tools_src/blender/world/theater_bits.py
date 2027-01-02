"""The Hollow Theater's small stuff that repeats (T-639): the chairs, the house breaker, the fly lines and what the quest hangs in the house.

    blender -b -P tools_src/blender/world/theater_bits.py

Writes assets/ours/world/theater_bits/model.glb. Chairs: origin on the floor under the seat, the back toward +Z, the
sitter looks along -Z (the stage is at +Z: the placer turns them). Seat_Up / Seat_Down / Seat_Torn / Seat_Fallen.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wo_lib as W  # noqa: E402
from th_kit import *  # noqa: E402,F403


def cushion(p, c, w, d, t, pitch, m, crown=0.03):
    """A buttoned pad: w wide, d long, t thick, pitched round x."""
    a = math.radians(pitch); ca, sa = math.cos(a), math.sin(a)

    def q(u, v, n):
        y = n * ca + v * sa; z = -n * sa + v * ca
        return (c[0] + u, c[1] + y, c[2] + z)
    def top(u, v):
        e = (1 - (2 * u - 1) ** 4) * (1 - (2 * v - 1) ** 4)
        return q((u - 0.5) * w, (v - 0.5) * d, t * 0.5 + crown * e)
    surf(p, top, 6, 5, m, flip=True)
    surf(p, lambda u, v: q((u - 0.5) * w, (v - 0.5) * d, -t * 0.5), 1, 1, "lib_furniture", flip=False, smooth=False)
    r = [(-0.5, -0.5), (0.5, -0.5), (0.5, 0.5), (-0.5, 0.5)]
    for i in range(4):
        a0, b0 = r[i], r[(i + 1) % 4]
        quad(p, [q(a0[0] * w, a0[1] * d, t * 0.5), q(b0[0] * w, b0[1] * d, t * 0.5), q(b0[0] * w, b0[1] * d, -t * 0.5), q(a0[0] * w, a0[1] * d, -t * 0.5)], m)


def chair(name, seat, torn=False, lean=0.0):
    p = W.Part(name)
    w = 0.5
    # the iron standard on one side (the next chair brings the other)
    x = -0.28
    for pts in ([(x, 0.0, 0.17), (x, 0.28, 0.06), (x, 0.46, 0.08), (x, 0.64, 0.19)], [(x, 0.0, -0.17), (x, 0.2, -0.03), (x, 0.3, 0.05)]):
        W.tube(p, pts, 0.019, "mats_char", 6)
    W.obox(p, (x, 0.012, 0.0), (0.05, 0.024, 0.42), "mats_char", None, 0.004)
    W.obox(p, (x, 0.655, 0.0), (0.055, 0.035, 0.36), "lib_furniture", (-4, 0, 0), 0.01)      # the arm
    # the back: an oak shell with a round head, a velvet pad on it
    a = math.radians(13 + lean); ca, sa = math.cos(a), math.sin(a)
    def b(u, v, n):
        return (u, 0.40 + v * ca - n * sa * 0, 0.20 + v * sa - n)
    def head(u):
        return 0.62 + 0.035 * (1 - (2 * u - 1) ** 2)
    surf(p, lambda u, v: b((u - 0.5) * 0.52, v * head(u), -0.02), 6, 1, "lib_furniture", flip=False, smooth=False)
    surf(p, lambda u, v: b((u - 0.5) * 0.52, v * head(u), 0.02), 6, 1, "lib_furniture", flip=True, smooth=False)
    surf(p, lambda u, v: b((u - 0.5) * 0.52, head(u), 0.02 - 0.04 * v), 6, 1, "lib_furniture", flip=True, smooth=False)
    for s, f in ((0.0, False), (1.0, True)):
        surf(p, lambda u, v: b((s - 0.5) * 0.52, u * head(s), 0.02 - 0.04 * v), 1, 1, "lib_furniture", flip=f, smooth=False)
    def pad(u, v):
        e = (1 - (2 * u - 1) ** 4) * (1 - (2 * v - 1) ** 4)
        if torn and 0.25 < u < 0.7 and v > 0.45:
            e *= 0.2
        return b((u - 0.5) * 0.45, 0.07 + v * 0.47, 0.022 + 0.045 * e)
    surf(p, pad, 6, 6, "lib_th_velvet", flip=True, skip=(lambda u, v: 0.3 < u < 0.66 and 0.5 < v < 0.84) if torn else None)
    if torn:
        surf(p, lambda u, v: b((u - 0.5) * 0.2 - 0.01, 0.3 + v * 0.17, 0.03 + 0.02 * math.sin(u * 9) * math.sin(v * 7)), 3, 3, "lib_burlap", flip=True)
    if seat == "down":
        cushion(p, (0, 0.43, 0.0), w, 0.42, 0.08, -4, "lib_th_velvet")
    elif seat == "up":
        cushion(p, (0, 0.60, 0.13), w, 0.42, 0.08, -104 + 8, "lib_th_velvet")
    p.build(uv_seed="seat")
    return p


if __name__ == "__main__":
    W.reset()
    n = 0
    for a in (("Seat_Up", "up"), ("Seat_Down", "down"), ("Seat_Torn", "down", True), ("Seat_Bare", "none", True, 14.0)):
        chair(*a)
    # a can of film, the quest's reels: a tin with a number plate
    p = W.Part("Reel")
    W.cyl(p, (0, 0.025, 0), 0.19, 0.05, "mats_steel", segs=28, bevel=0.006)
    W.cyl(p, (0, 0.056, 0), 0.196, 0.022, "mats_steel", segs=28, bevel=0.005)
    W.box(p, (-0.06, 0.066, -0.035), (0.06, 0.071, 0.035), "mats_brass", 0.002)
    p.build()
    # the star that falls in the third act: gilt ribs over a lantern of pale glass
    p = W.Part("Star")
    for k in range(5):
        a = math.tau * k / 5 + math.pi / 2; b = a + math.tau / 10; c = a - math.tau / 10
        t = (math.cos(a) * 0.72, math.sin(a) * 0.72, 0); u = (math.cos(b) * 0.3, math.sin(b) * 0.3, 0); v = (math.cos(c) * 0.3, math.sin(c) * 0.3, 0)
        for z, f in ((0.17, False), (-0.17, True)):
            o = (0, 0, z)
            quad(p, [o, t, u], "th_star", flip=f != False and True or False)
            quad(p, [o, v, t], "th_star", flip=f != False and True or False)
            W.strut(p, o, t, 0.02, "lib_th_gilt")
        W.strut(p, t, u, 0.026, "lib_th_gilt"); W.strut(p, t, v, 0.026, "lib_th_gilt")
    p.build()
    # the house breaker: a slate on an iron stand, two copper jaws and the long handle that closes them
    p = W.Part("LeverStand")
    W.box(p, (-0.42, 0.0, 0.02), (0.42, 0.1, 0.34), "lib_iron", 0.01)
    for x in (-0.34, 0.34):
        W.box(p, (x - 0.035, 0.0, 0.1), (x + 0.035, 1.75, 0.17), "lib_iron", 0.006)
    W.box(p, (-0.4, 0.72, 0.04), (0.4, 1.72, 0.1), "lib_th_marble__5a625c", 0.012)
    for x in (-0.18, 0.18):
        for y in (0.95, 1.42):
            W.box(p, (x - 0.05, y - 0.05, -0.02), (x + 0.05, y + 0.05, 0.04), "mats_copper", 0.006)
            for s in (-1, 1):
                W.box(p, (x + s * 0.03 - 0.008, y - 0.05, -0.1), (x + s * 0.03 + 0.008, y + 0.05, 0.0), "mats_copper", 0.002)
    W.box(p, (-0.3, 1.52, 0.02), (0.3, 1.66, 0.042), "mats_brass", 0.004)
    for x in (-0.32, 0.32):
        W.cyl(p, (x, 1.6, 0.02), 0.045, 0.05, "th_lamp_%s" % ("red" if x < 0 else "green"), "z", segs=16)
    p.build()
    p = W.Part("LeverArm", pivot=(0.0, 0.95, -0.05))
    for x in (-0.18, 0.18):
        W.box(p, (x - 0.02, 0.93, -0.075), (x + 0.02, 1.46, -0.03), "mats_copper", 0.003)
    W.box(p, (-0.24, 1.44, -0.085), (0.24, 1.5, -0.02), "lib_furniture", 0.012)
    W.tube(p, [(0.0, 1.47, -0.06), (0.0, 1.5, -0.3)], 0.022, "mats_steel", 10)
    W.sphere(p, (0.0, 1.5, -0.33), (0.1, 0.1, 0.16), "lib_furniture", 14, 8)
    p.build()
    # the fly rail: one line with its cleat, its sandbag and a brass number plate
    p = W.Part("RopeSet")
    W.box(p, (-0.3, 0.82, -0.05), (0.3, 0.96, 0.05), "lib_furniture", 0.014)
    W.cyl(p, (0.0, 0.9, -0.1), 0.028, 0.42, "mats_steel", "y", segs=12)
    for x in (-0.24, 0.24):
        W.box(p, (x - 0.04, 0.0, -0.03), (x + 0.04, 0.84, 0.03), "lib_furniture", 0.008)
    for k in range(4):
        W.torus(p, (0.0, 0.78 + 0.06 * k, -0.1), 0.055, 0.02, "lib_burlap", "y", rot=(8 - 5 * k, 0, 6 * (k % 2) - 3), segs=16, rsegs=6)
    for k in range(3):
        W.torus(p, (0.03, 0.56 - 0.02 * k, -0.12), 0.15 - 0.01 * k, 0.019, "lib_burlap", "z", segs=22, rsegs=6)
    p.build()
    p = W.Part("RopeLine", pivot=(0.0, 1.1, -0.1))
    W.tube(p, [(0.0, 0.95, -0.1), (0.0, 4.4, -0.06), (0.0, 7.6, 0.0)], 0.019, "lib_burlap", 7)
    W.lathe(p, [(0.0, 0.0), (0.16, 0.03), (0.19, 0.16), (0.15, 0.42), (0.06, 0.52), (0.07, 0.58), (0.0, 0.58)], "lib_burlap", (0.0, 2.9, -0.08), 14)
    p.build()
    W.export("theater_bits", "The Hollow Theater, small things", "auditorium chairs in four states, a can of film, the stage's falling star, the house breaker and its arm, a fly line with its rail", "theater_bits.py")

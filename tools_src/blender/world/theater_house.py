"""The Hollow Theater, the whole house (T-639): docs/theater/LAYOUT.md has the plan.

    blender -b -P tools_src/blender/world/theater_house.py [-- --only=Foyer,Lobby]

Writes assets/ours/world/theater_house/model.glb: each room in a few parts (Foyer_Walls, Foyer_Trim ...) and its
collision, Col_<Room>. The chairs, the small stuff that repeats and everything that moves are other files.
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wo_lib as W  # noqa: E402
from th_kit import *  # noqa: E402,F403
from th_kit import rng  # noqa: E402

FL = -13.6          # the house's ground floor
UP = -9.2           # balcony, upper gallery, booth
UNDER = -18.0
PIT = -14.8         # the auditorium's floor before the stage
G = 0.3             # a floor slab


def aud(z):
    """The auditorium's floor."""
    return FL + (PIT - FL) * min(1.0, max(0.0, (z + 24.0) / 32.0))


def front(x):
    """The balcony's front edge."""
    return -15.0 + 3.0 * (abs(x) / 18.0) ** 2


# --------------------------------------------------------------------------------------------- lobby
def lobby():
    r = Room("Lobby")
    y1 = -8.2
    block(r, "Floor", (-12, FL - G, -62), (12, FL, -50), MARBLE, 0.0)
    W.box(r["Floor"], (-2.0, FL, -61.6), (2.0, FL + 0.014, -50.2), CARPET, 0.0)
    doors = [(-7.0, -4.4, FL, -10.6), (-1.3, 1.3, FL, -10.6), (4.4, 7.0, FL, -10.6)]
    inner = [(-8.0, -5.4, FL, -10.2), (-1.6, 1.6, FL, -10.2), (5.4, 8.0, FL, -10.2)]
    wall(r, "x", -62.0, -12, 12, FL, y1, doors, pos=DAMASK)
    wall(r, "z", -12.0, -62, -50, FL, y1, (), pos=DAMASK)
    wall(r, "z", 12.0, -62, -50, FL, y1, (), neg=DAMASK)
    dado(r, "x", -62.0, 1, -11.8, 11.8, FL, doors)
    dado(r, "x", -50.0, -1, -11.8, 11.8, FL, inner)
    for c, s in ((-12.0, 1), (12.0, -1)):
        dado(r, "z", c, s, -61.8, -50.2, FL)
        crown(r, "z", c, s, -61.8, -50.2, y1)
    crown(r, "x", -62.0, 1, -11.8, 11.8, y1)
    crown(r, "x", -50.0, -1, -11.8, 11.8, y1)
    for h in doors:
        casing(r, "x", -62.0, 1, *h)
    for h in inner:
        casing(r, "x", -50.0, -1, *h)
    for a in (-9.6, -3.0, 3.0, 9.6):
        pilaster(r, "x", -62.0, 1, a, FL, y1 - 0.6, m=MARBLE)
    for a in (-10.4, -3.4, 3.4, 10.4):
        pilaster(r, "x", -50.0, -1, a, FL, y1 - 0.6, m=MARBLE)
    coffers(r, -12, 12, -62, -50, y1, 6, 3, gone={(1, 2), (4, 0), (5, 1)})
    block(r, "Ceiling", (-12.2, y1, -62.2), (12.2, y1 + 0.3, -49.8), ROCK, 0.0)
    for x in (-6.2, 6.2):
        for z in (-58.4, -53.6):
            column(r, x, z, FL, y1, 0.3)
    # the ground that came down against the front doors, glass and all
    for h in doors:
        mid = (h[0] + h[1]) / 2
        block(r, "Rubble", (h[0], FL - 0.1, -63.4), (h[1], -10.5, -62.35), DIRT, 0.05)
        rubble(r, (mid, FL, -61.7), 1.9 if mid else 2.3, 1.5, 46, [DIRT, ROCK, DIRT, STONE], big=0.62, timber=2)
        p = r["Props"]
        for s in (-1, 1):   # a leaf of each door, burst inward
            hx = mid + s * 1.25
            ang = s * rng.uniform(40, 78)
            dx, dz = math.sin(math.radians(ang)) * 0.0, 0.0
            W.obox(p, (hx - s * 0.5 * math.cos(math.radians(ang)), FL + 1.42, -61.6 + 0.6 * math.sin(math.radians(abs(ang)))), (1.2, 2.8, 0.07), OAK, (rng.uniform(-3, 3), -ang if s > 0 else -ang, rng.uniform(-4, 4)), 0.01)
            for k in range(14):
                W.obox(p, (mid + rng.uniform(-1.6, 1.6), FL + 0.03, -60.4 + rng.uniform(-0.7, 1.4)), (rng.uniform(0.05, 0.22), 0.008, rng.uniform(0.04, 0.18)), GLASS, (0, rng.uniform(0, 360), 0), 0.0)
    # two ticket boxes: a counter, a brass grille, a little roof
    for s in (-1, 1):
        x0, x1 = (-11.8, -9.2) if s < 0 else (9.2, 11.8)
        z0, z1 = -57.6, -54.2
        fx = x1 if s < 0 else x0
        block(r, "Booths", (x0, FL, z0), (x1, FL + 1.15, z1), OAK, 0.015)
        solid(r, (x0, FL, z0), (x1, FL + 1.2, z1))
        solid(r, (x0 if s < 0 else x0 + 0.5, FL + 1.2, z0), (x1 - 0.5 if s < 0 else x1, FL + 3.1, z1))
        p = r["Booths"]
        W.box(p, (x0, FL + 1.12, z0 - 0.1), (x1 + (0.16 if s < 0 else 0.0) - (0.0 if s < 0 else 0.0), FL + 1.2, z1 + 0.1), MARBLE, 0.02)
        for z in (z0, (z0 + z1) / 2, z1):
            W.box(p, (fx - 0.09, FL + 1.15, z - 0.09), (fx + 0.09, FL + 2.75, z + 0.09), OAK, 0.02)
        W.box(p, (x0, FL + 2.7, z0 - 0.15), (x1 + 0.15 * (1 if s < 0 else 0), FL + 2.95, z1 + 0.15), OAK, 0.02)
        W.box(p, (x0 - (0.15 if s > 0 else 0), FL + 2.95, z0 - 0.22), (x1 + (0.25 if s < 0 else 0), FL + 3.08, z1 + 0.22), GILT, 0.03)
        for k in range(22):
            z = z0 + 0.14 + k * (z1 - z0 - 0.28) / 21
            if 8 <= k <= 11 or (s > 0 and k in (3, 4, 16)):
                continue
            W.strut(p, (fx, FL + 1.2, z), (fx, FL + 2.7, z), 0.022, BRASS)
        for zz in ((z0 * 3 + z1) / 4, (z0 + z1 * 3) / 4):
            W.torus(p, (fx, FL + 1.95, zz), 0.28, 0.018, BRASS, "x", segs=20, rsegs=6)
        W.box(p, (x0 + 0.05, FL + 1.2, z0 + 0.05), (x0 + 0.12, FL + 2.7, z1 - 0.05), DARK, 0.0) if s < 0 else W.box(p, (x1 - 0.12, FL + 1.2, z0 + 0.05), (x1 - 0.05, FL + 2.7, z1 - 0.05), DARK, 0.0)
    chandelier(r["Lights"], (0, y1 - 0.05, -56), 1.25, 12, 1.5, lost={(0, 3), (0, 4), (1, 1)}, bulbs=r["Bulbs"])
    for a in (-4.4, 4.4):
        sconce(r["Lights"], "x", -50.0, -1, a * 1.0, FL + 2.5, bulbs=r["Bulbs"])
    # luggage nobody came back for
    for x, z, sx, sy, sz, yaw in ((-3.4, -52.6, 0.9, 0.5, 0.45, 20), (-3.0, -51.9, 0.7, 0.42, 0.4, -35), (-3.45, -52.55, 0.62, 0.3, 0.38, 8), (3.9, -60.1, 0.95, 0.55, 0.5, 65), (4.6, -52.0, 0.6, 0.7, 0.24, 15), (8.2, -59.6, 0.8, 0.45, 0.42, -18)):
        y = FL + (0.5 if (x, z) == (-3.45, -52.55) else 0.0)
        p = r["Props"]
        W.obox(p, (x, y + sy / 2, z), (sx, sy, sz), "lib_leather__6b4a2e", (0, yaw, 0), 0.03)
        for k in (-0.28, 0.28):
            a = math.radians(yaw)
            W.obox(p, (x + math.cos(a) * sx * k, y + sy / 2, z - math.sin(a) * sx * k), (0.05, sy + 0.012, sz + 0.012), "lib_leather__2f2017", (0, yaw, 0), 0.0)
        if y == FL:
            W.obox(r.col, (x, y + sy / 2, z), (sx, sy, sz), "col", (0, yaw, 0), 0.0)
    return r


# --------------------------------------------------------------------------------------------- foyer
def foyer():
    r = Room("Foyer")
    y1 = -4.2
    block(r, "Floor", (-18, FL - G, -50), (18, FL, -26), MARBLE, 0.0)
    W.box(r["Floor"], (-2.0, FL, -49.8), (2.0, FL + 0.014, -41.0), CARPET, 0.0)
    for s in (-1, 1):
        W.box(r["Floor"], (s * 9.0, FL, -33.5), (s * 11.0, FL + 0.014, -26.2), CARPET, 0.0)
    lob = [(-8.0, -5.4, FL, -10.2), (-1.6, 1.6, FL, -10.2), (5.4, 8.0, FL, -10.2)]
    side = [(-33.0, -29.6, FL, -10.4)]
    low = [(-11.2, -8.8, FL, -10.9), (-1.3, 1.3, FL, -10.9), (8.8, 11.2, FL, -10.9)]
    high = [(-12.2, -10.0, UP, -6.6), (-0.65, 0.65, UP, -7.0), (10.0, 12.2, UP, -6.6)]
    wall(r, "x", -50.0, -18, 18, FL, y1, lob, neg=DAMASK, pos=DAMASK)
    wall(r, "z", -18.0, -50, -26, FL, y1, side, pos=DAMASK, neg=DAMASK)
    wall(r, "z", 18.0, -50, -26, FL, y1, side, neg=DAMASK, pos=PLASTER)
    wall(r, "x", -26.0, -18, 18, FL - 0.2, y1, low + high, neg=DAMASK, pos=DAMASK)
    dado(r, "x", -50.0, 1, -17.8, 17.8, FL, lob)
    dado(r, "x", -26.0, -1, -17.8, 17.8, FL, low)
    dado(r, "x", -26.0, -1, -17.8, 17.8, UP, high, piece="TrimUp")
    for c, s in ((-18.0, 1), (18.0, -1)):
        dado(r, "z", c, s, -49.8, -26.2, FL, side)
        dado(r, "z", c, s, -33.9, -26.2, UP, piece="TrimUp")
        crown(r, "z", c, s, -49.8, -26.2, y1, piece="TrimUp")
        casing(r, "z", c, s, *side[0])
        for a in (-47.6, -43.0, -38.4, -34.6):
            pilaster(r, "z", c, s, a, FL, y1 - 0.6, m=MARBLE, w=0.72)
        for k, a in enumerate((-45.3, -40.7, -36.6)):   # tall frames between: portraits of the house's players, gone dark
            p = r["Frames"]
            f = c + s * T / 2
            for a0, a1, b0, b1 in ((a - 0.95, a + 0.95, 2.0, 2.16), (a - 0.95, a + 0.95, 5.0, 5.16), (a - 0.95, a - 0.79, 2.0, 5.16), (a + 0.79, a + 0.95, 2.0, 5.16)):
                wbox(p, "z", f, 0.0, s * 0.10, a0, a1, FL + b0, FL + b1, GILT, 0.03)
            picture(p, "z", f + s * 0.03, s, a - 0.8, a + 0.8, FL + 2.1, FL + 5.1, "th_portrait_%d" % (k + (0 if s < 0 else 3)))
    crown(r, "x", -50.0, 1, -17.8, 17.8, y1, piece="TrimUp")
    crown(r, "x", -26.0, -1, -17.8, 17.8, y1, piece="TrimUp")
    for h in lob:
        casing(r, "x", -50.0, 1, *h)
    for h in low:
        casing(r, "x", -26.0, -1, *h)
    for h in high:
        casing(r, "x", -26.0, -1, *h, piece="TrimUp", w=0.16)
    for a in (-15.0, -3.6, 3.6, 15.0):
        pilaster(r, "x", -50.0, 1, a, FL, y1 - 0.6, m=MARBLE, w=0.72)
    for a in (-15.2, -6.0, 6.0, 15.2):
        pilaster(r, "x", -26.0, -1, a, UP, y1 - 0.6, m=MARBLE, w=0.6, piece="TrimUp")
    # ceiling: coffers round a long oval lantern of painted glass
    coffers(r, -18, 18, -50, -26, y1, 9, 6, d=0.28, gone={(4, 2), (4, 3), (3, 2), (3, 3), (5, 2), (5, 3), (1, 4), (7, 1), (8, 5)})
    block(r, "Ceiling", (-18.2, y1, -50.2), (18.2, y1 + 0.3, -25.8), ROCK, 0.0)
    surf(r["Ceiling"], lambda u, v: (math.cos(u * math.tau) * 5.2 * (1 - v * 0.999), y1 - 0.30 + 0.28 * math.sin(v * math.pi / 2), -38.0 + math.sin(u * math.tau) * 3.2 * (1 - v * 0.999)), 40, 6, "th_glass", closed_u=True)
    W.torus(r["Ceiling"], (0, y1 - 0.28, -38.0), 1.0, 0.03, GILT, "y", segs=8, rsegs=6)
    sweep(r["Ceiling"], [(0.0, 0.0), (0.0, -0.14), (0.14, -0.22), (0.30, -0.10), (0.34, 0.0)], [(math.cos(-k * math.tau / 40) * 5.1, y1 - 0.26 + 0.02, -38.0 + math.sin(-k * math.tau / 40) * 3.1) for k in range(40)], GILT, closed=True, side=1.0)
    for k in range(12):
        a = math.tau * k / 12
        W.strut(r["Ceiling"], (math.cos(a) * 5.1, y1 - 0.32, -38 + math.sin(a) * 3.1), (math.cos(a) * 0.5, y1 - 0.06, -38 + math.sin(a) * 0.4), 0.05, GILT)
    chandelier(r["Lights"], (0, y1 - 0.02, -38.0), 2.1, 18, 2.7, tiers=3, lost={(0, 5), (0, 6), (0, 7), (1, 9), (2, 1)}, bulbs=r["Bulbs"])
    # the grand stair: a broad flight, a landing, two arms to the upper gallery
    flight(r, (0, FL, -41.0), (0, -11.4, -34.0), 5.0, 11, MARBLE, runner=CARPET)
    block(r, "Stair", (-4.5, FL, -34.0), (4.5, -11.4, -30.5), MARBLE, 0.0)
    W.box(r["Stair"], (-1.65, -11.4, -34.0), (1.65, -11.386, -31.9), CARPET, 0.0)
    W.box(r["Stair"], (-4.5, -11.4, -33.4), (4.5, -11.385, -31.1), CARPET, 0.0)
    for s in (-1, 1):
        flight(r, (s * 4.5, -11.4, -32.25), (s * 9.5, UP, -32.25), 3.5, 11, MARBLE, runner=CARPET, base=FL)
        solid(r, (s * 4.5, FL, -34.0), (s * 9.5, -11.9, -30.5))
        balusters(r, (s * 2.55, FL, -40.9), (s * 2.55, -11.4, -34.0), m=GILT)
        balusters(r, (s * 2.6, -11.4, -33.95), (s * 4.5, -11.4, -33.95), m=GILT)
        balusters(r, (s * 4.5, -11.4, -33.95), (s * 9.5, UP, -33.95), m=GILT)
        balusters(r, (s * 4.5, -11.4, -30.55), (s * 9.5, UP, -30.55), m=GILT)
        balusters(r, (s * 9.5, UP, -33.95), (s * 17.7, UP, -33.95), m=GILT, piece="RailUp")
        balusters(r, (s * 9.5, UP, -30.55), (s * 0.3, UP, -30.55), m=GILT, piece="RailUp")
        W.sphere(r["Stair"], (s * 2.55, FL + 1.45, -41.0), (0.55, 0.6, 0.55), "th_shade", 16, 10)
        W.box(r["Stair"], (s * 2.55 - 0.22, FL, -41.22), (s * 2.55 + 0.22, FL + 1.15, -40.78), MARBLE, 0.02)
        for x in (10.2, 15.6):
            column(r, s * x, -33.6, FL, UP - G, 0.26)
        for x in (1.9, 6.8):
            column(r, s * x, -30.2, FL, UP - G, 0.2, col=True)
        block(r, "Gallery", (min(s * 9.5, s * 18), UP - G, -34.0), (max(s * 9.5, s * 18), UP, -26.0), BOARDS, 0.0)
        W.box(r["Gallery"], (min(s * 10.0, s * 17.4), UP, -33.3), (max(s * 10.0, s * 17.4), UP + 0.014, -26.6), CARPET, 0.0)
        moulding(r["Gallery"], [(0, -0.42), (0.06, -0.42), (0.10, -0.30), (0.16, -0.24), (0.16, -0.1), (0.2, -0.04), (0.2, 0.0), (0, 0.0)], "x", -34.0, -1, min(s * 9.5, s * 17.8), max(s * 9.5, s * 17.8), UP, GILT)
        for z in (-43.4,):   # (clear of the mystery box at 12.6, -49)
            # marble benches and big dead palms in brass tubs
            block(r, "Props", (s * 13.2 - 1.1, FL + 0.42, z - 0.28), (s * 13.2 + 1.1, FL + 0.52, z + 0.28), MARBLE, 0.02)
            for k in (-0.85, 0.85):
                W.box(r["Props"], (s * 13.2 + k - 0.12, FL, z - 0.22), (s * 13.2 + k + 0.12, FL + 0.43, z + 0.22), MARBLE, 0.02)
        for x, z in ((s * 15.9, -48.2), (s * 6.4, -43.6)):
            p = r["Props"]
            W.lathe(p, [(0.24, 0.0), (0.34, 0.06), (0.30, 0.2), (0.42, 0.55), (0.46, 0.6), (0.40, 0.62)], BRASS, (x, FL, z), 16)
            solid(r, (x - 0.36, FL, z - 0.36), (x + 0.36, FL + 0.6, z + 0.36))
            W.tube(p, [(x, FL + 0.5, z), (x + 0.05, FL + 1.2, z), (x - 0.03, FL + 1.75, z + 0.03)], 0.06, "lib_bark", 8)
            for k in range(11):
                a = math.tau * k / 11 + 0.3 * x
                ln = 0.85 + 0.25 * ((k * 7) % 3)
                pts = [(x + math.cos(a) * ln * u, FL + 1.72 + 1.0 * u - 1.9 * u * u * (1.0 + 0.25 * (k % 3)), z + math.sin(a) * ln * u) for u in (0.0, 0.2, 0.4, 0.6, 0.8, 1.0)]
                W.tube(p, pts, 0.012, "lib_straw_floor", 4)
                for q0, q1 in zip(pts[1:], pts[2:] + [pts[-1]]):
                    for w in (-1, 1):
                        e = (q0[0] - math.sin(a) * w * 0.24 + math.cos(a) * 0.1, q0[1] - 0.2, q0[2] + math.cos(a) * w * 0.24 + math.sin(a) * 0.1)
                        f = (q0[0] + math.cos(a) * 0.05, q0[1], q0[2] + math.sin(a) * 0.05)
                        quad(p, [q0, f, e], "lib_straw_floor__6e6238")
                        quad(p, [e, f, q0], "lib_straw_floor__6e6238")
    block(r, "Gallery", (-9.5, UP - G, -30.5), (9.5, UP, -26.0), BOARDS, 0.0)
    W.box(r["Gallery"], (-9.5, UP, -29.6), (9.5, UP + 0.014, -26.7), CARPET, 0.0)
    moulding(r["Gallery"], [(0, -0.42), (0.06, -0.42), (0.10, -0.30), (0.16, -0.24), (0.16, -0.1), (0.2, -0.04), (0.2, 0.0), (0, 0.0)], "x", -30.5, -1, -9.5, 9.5, UP, GILT)
    # the landing's wall: a great mirror, cracked
    p = r["Frames"]
    W.box(p, (-1.7, -11.2, -30.62), (1.7, UP - G - 0.05, -30.52), GILT, 0.04)
    rubble(r, (-12.6, FL, -37.6), 1.7, 0.75, 34, [PLASTER, GILT, PLANKS, PLASTER], big=0.5)
    sofa(r, (-17.0, FL, -40.7), 90, 2.1, seed=3)
    sofa(r, (17.0, FL, -40.7), -90, 2.1, seed=5)
    sofa(r, (17.0, FL, -45.3), -90, 1.7, seed=8)
    return r


# --------------------------------------------------------------------------------------------- auditorium
DOME = (0.0, -5.0, 12.6, 11.4)     # centre x, z, radii


def house():
    r = Room("House")
    y1 = -4.6
    # the floor, sloping to the stage
    f = r["Floor"]
    for z0, z1 in ((-26, -24), (-24, 8), (8, 14)):
        quad(f, [(-18, aud(z0), z0), (-18, aud(z1), z1), (18, aud(z1), z1), (18, aud(z0), z0)], BOARDS)
    ramp(r, (0, FL, -24), (0, PIT, 8), 36.4)
    solid(r, (-18.2, FL - 0.5, -26), (18.2, FL, -24))
    solid(r, (-18.2, PIT - 0.5, 8), (18.2, PIT, 14.2))
    def strip(x0, x1, z0, z1, e=0.014):
        n = max(1, int((z1 - z0) / 4))
        for i in range(n):
            a, b = z0 + (z1 - z0) * i / n, z0 + (z1 - z0) * (i + 1) / n
            quad(f, [(x0, aud(a) + e, a), (x0, aud(b) + e, b), (x1, aud(b) + e, b), (x1, aud(a) + e, a)], CARPET)
    for s in (-1, 1):
        strip(min(s * 3.5, s * 4.9), max(s * 3.5, s * 4.9), -25.6, 8.0)
        strip(min(s * 14.2, s * 16.6), max(s * 14.2, s * 16.6), -25.6, 8.0)
    strip(-14.2, 14.2, -9.3, -6.3, 0.012)
    low_w = [(-21.2, -18.8, FL - 0.2, -10.9), (-3.2, -0.8, FL, -10.9)]
    up = [(-24.2, -21.8, UP, -6.7)]
    wall(r, "z", -18.0, -26, 14, PIT - 0.3, y1 + 0.6, low_w + up, pos=DAMASK, neg=DAMASK)
    wall(r, "z", 18.0, -26, 14, PIT - 0.3, y1 + 0.6, low_w + up, neg=DAMASK, pos=PLASTER)
    for c, s in ((-18.0, 1), (18.0, -1)):
        dado(r, "z", c, s, -25.8, 13.8, aud(-6) - 0.25, [(h[0], h[1], -99, 0) for h in low_w], h=1.5)
        wbox(r["Trim"], "z", c + s * T / 2, 0, s * 0.04, -25.8, 13.8, PIT - 0.1, aud(-6) - 0.2, OAK, 0.0)
        for h in low_w + up:
            casing(r, "z", c, s, *h)
        crown(r, "z", c, s, -25.8, 13.8, y1 + 0.02, piece="TrimUp")
        for a in (-15.6, -11.4, -7.2, 1.6, 5.6):
            pilaster(r, "z", c, s, a, aud(-6) - 0.2, y1 - 0.58, m=GILT, w=0.8, d=0.2, flutes=5)
        for a in (-13.5, -9.3, 3.6):   # a roundel and swags between the pilasters
            p = r["TrimUp"]
            fa = c + s * T / 2
            W.torus(p, (fa + s * 0.04, -7.4, a), 0.95, 0.10, GILT, "x", segs=32, rsegs=8)
            W.sphere(p, (fa + s * 0.02, -7.4, a), (0.12, 1.6, 1.6), FRESCO, 20, 10)
            for k in range(13):
                u = k / 12
                W.sphere(p, (fa + s * 0.08, -9.1 - 0.5 * 4 * u * (1 - u), a - 1.3 + 2.6 * u), (0.16, 0.24, 0.24), GILT, 7, 5)
        # two boxes a side, close to the stage, one over the other
        for yb in (-11.2, -8.0):
            bowed(r, c, s, 7.4, 12.4, yb)
        # the steps down from the side door at z -2
        zc = -2.0
        base = aud(zc)
        for k in range(4):
            W.box(r["Floor"], (c + s * (0.2 + 0.34 * k), base - 0.1, zc - 1.3), (c + s * (0.2 + 0.34 * (k + 1)), FL - 0.2 * k, zc + 1.3), MARBLE, 0.01)
        ramp(r, (c + s * 1.56, base, zc), (c + s * 0.2, FL, zc), 2.6, 0.9)
    # the ceiling: fresco, a great saucer dome with ribs, and the hole the hollow made in it
    p = r["Ceiling"]
    cx, cz, rx, rz = DOME
    def rim(u, k=1.0):
        a = u * math.tau
        return (cx + math.cos(a) * rx * k, cz + math.sin(a) * rz * k)
    def flat(u, v):
        x, z = rim(u)
        a = u * math.tau
        k = min(18.2 / max(1e-6, abs(math.cos(a))), (19.2 if math.sin(a) > 0 else 21.2) / max(1e-6, abs(math.sin(a))))
        ex, ez = cx + math.cos(a) * k, cz + math.sin(a) * k
        return (x + (ex - x) * v, y1, z + (ez - z) * v)
    surf(p, flat, 72, 2, FRESCO, closed_u=True, smooth=False, flip=True)
    hole = lambda u, v: v > 0.30 and v < 0.80 and abs(((u - 0.93 + 0.5) % 1.0) - 0.5) < 0.065 + 0.05 * math.sin(v * 9) * v
    def dome(u, v):
        x, z = rim(u, math.cos(v * math.pi / 2 * 0.985))
        return (x, y1 + 0.35 + 1.55 * math.sin(v * math.pi / 2), z)
    surf(p, dome, 96, 18, FRESCO, closed_u=True, skip=hole)
    sweep(p, [(0.0, 0.40), (0.05, 0.1), (0.2, 0.0), (0.32, -0.1), (0.42, -0.26), (0.62, -0.30), (0.78, -0.16), (0.9, -0.05), (0.9, 0.0)], [(rim(-k / 72)[0], y1, rim(-k / 72)[1]) for k in range(72)], GILT, closed=True, side=-1.0, smooth=True)
    for k in range(24):
        u = k / 24
        pts = [dome(u, v / 12) for v in range(12) if not hole(u, v / 12)]
        pts = [(x, y - 0.05, z) for x, y, z in pts]
        if len(pts) > 3:
            W.tube(p, pts, 0.07, GILT, 6)
    for v, rr in ((0.33, 0.06), (0.66, 0.05)):
        for k in range(96):
            a, b = dome(k / 96, v), dome((k + 1) / 96, v)
            if not hole((k + 0.5) / 96, v):
                W.strut(p, (a[0], a[1] - 0.04, a[2]), (b[0], b[1] - 0.04, b[2]), rr * 2, GILT, True, 6)
    W.lathe(p, [(0.0, -0.55), (0.18, -0.5), (0.3, -0.3), (0.7, -0.18), (1.1, -0.1), (1.5, 0.05)], GILT, (cx, y1 + 1.88, cz), 28)
    solid(r, (-18.2, y1 + 0.0, -26.2), (18.2, y1 + 0.5, -17.0))
    solid(r, (-18.2, y1 + 0.0, 7.0), (18.2, y1 + 0.5, 14.2))
    solid(r, (-18.2, y1 + 2.2, -17.0), (18.2, y1 + 2.5, 7.0))
    # the shaft above the hole, up through brick and earth
    hx, hz = rim(0.93, math.cos(0.55 * math.pi / 2))
    surf(r["Shaft"], lambda u, v: (hx + math.cos(u * math.tau) * (2.5 + 0.5 * math.sin(u * 19) + 0.3 * v), y1 + 1.0 + v * 7.0, hz + math.sin(u * math.tau) * (2.1 + 0.4 * math.sin(u * 23 + 1) + 0.3 * v)), 28, 8, ROCK, closed_u=True, smooth=False)
    quad(r["Shaft"], [(hx - 3.2, y1 + 8.0, hz - 3.0), (hx + 3.2, y1 + 8.0, hz - 3.0), (hx + 3.2, y1 + 8.0, hz + 3.0), (hx - 3.2, y1 + 8.0, hz + 3.0)], "th_sky")
    for k in range(7):
        a = k * 2.1
        W.strut(r["Shaft"], (hx + math.cos(a) * 2.7, y1 + 1.9 + 0.3 * (k % 3), hz + math.sin(a) * 2.3), (hx + math.cos(a) * 0.9, y1 + 0.9 - 0.4 * (k % 2), hz + math.sin(a) * 0.8), 0.13, PLANKS if k % 2 else IRON, False)
    # what came down with it: the crushed block on the south-east
    gx, gz = 8.6, 0.2
    rubble(r, (gx + 0.9, aud(gz), gz - 2.6), 2.5, 1.3, 90, [PLASTER, GILT, PLANKS, ROCK, PLASTER], big=0.85, timber=8)
    for k in range(26):
        a = rng.uniform(0, math.tau); d = rng.uniform(2.6, 5.2)
        x, z = gx + math.cos(a) * d * 0.9, gz + math.sin(a) * d
        W.obox(r["Rubble"], (x, aud(z) + 0.05, z), (rng.uniform(0.15, 0.45), rng.uniform(0.05, 0.14), rng.uniform(0.12, 0.4)), (PLASTER, GILT, PLANKS)[k % 3], (rng.uniform(-9, 9), rng.uniform(0, 360), rng.uniform(-9, 9)), 0.01)
    chandelier(r["Lights"], (cx, y1 + 1.4, cz), 2.6, 22, 3.0, tiers=3, lost={(0, 2), (0, 3), (0, 4), (0, 11), (1, 7), (2, 2)}, bulbs=r["Bulbs"])
    for c, s in ((-18.0, 1), (18.0, -1)):
        for a in (-15.6, -7.2, 1.6):
            sconce(r["Lights"], "z", c + s * 0.2, s, a, -11.0, bulbs=r["Bulbs"])
    return r


def bowed(r, c, s, z0, z1, y):
    """A stage box: a bowed gilt front on brackets, a velvet rail, a dark alcove and its curtains."""
    p = r["Boxes"]
    f = c + s * T / 2
    zc, hw = (z0 + z1) / 2, (z1 - z0) / 2
    wbox(p, "z", f, 0.0, s * 0.02, z0 + 0.3, z1 - 0.3, y, y + 2.5, DARK, 0.0)
    def bow(t, k=1.0):
        a = math.pi * t
        return (f + s * 1.15 * math.sin(a) ** 0.7 * k, zc - math.cos(a) * hw * k)
    path = [bow(i / 18) for i in range(19)]
    fl = [(f, y, z0)] + [(x, y, z) for x, z in path[1:-1]] + [(f, y, z1)]
    quad(p, fl if s < 0 else fl[::-1], BOARDS)
    quad(p, [(x, yy - 0.16, z) for x, yy, z in (fl[::-1] if s < 0 else fl)], FRESCO)
    sweep(p, [(0.0, -0.75), (0.02, -0.55), (0.10, -0.32), (0.20, -0.2), (0.20, -0.05), (0.14, 0.06), (0.10, 0.14), (0.20, 0.34), (0.22, 0.52), (0.14, 0.74), (0.16, 0.84), (0.24, 0.90)], [(x - s * 0.0, y, z) for x, z in path], GILT, smooth=True, side=-1.0 if s > 0 else 1.0)
    sweep(p, [(0.26, 0.90), (0.24, 0.98), (0.06, 1.0), (-0.06, 0.98), (-0.06, 0.0)], [(x, y, z) for x, z in path], VELVET, smooth=True, side=-1.0 if s > 0 else 1.0)
    for i in range(2, 17, 2):
        x, z = bow(i / 18, 1.06)
        W.sphere(p, (x + s * 0.13, y + 0.42, z), (0.22, 0.34, 0.3), GILT, 8, 6)
    for z in (z0 + 0.25, z1 - 0.25):
        W.lathe(p, [(0.13, 0.0), (0.13, 0.1), (0.085, 0.16), (0.075, 2.2), (0.14, 2.35), (0.16, 2.5)], GILT, (f + s * 0.28, y, z), 12)
    wbox(p, "z", f, 0.0, s * 0.6, z0, z1, y + 2.48, y + 2.66, GILT, 0.03)
    drape(p, z0 + 0.35, z0 + 1.25, f + s * 0.34, y + 2.45, y + 0.15, folds=3, depth=0.08, torn=0.5, gather=0.35, seed=int(abs(z0 * 7 + y)), axis="z")
    drape(p, z1 - 0.35, z1 - 1.25, f + s * 0.34, y + 2.45, y + 0.15, folds=3, depth=0.08, torn=0.7, gather=0.35, seed=int(abs(z1 * 7 + y)) + 1, axis="z")
    solid(r, (min(f, f + s * 1.1), y - 0.6, z0), (max(f, f + s * 1.1), y + 0.95, z1))


def balcony():
    r = Room("Balcony")
    n = 36
    xs = [-18 + 36 * i / n for i in range(n + 1)]
    edge = [(x, UP, front(x)) for x in xs]
    for a, b in zip(edge, edge[1:]):
        quad(r["Floor"], [(a[0], UP, -26), (a[0], UP, a[2]), (b[0], UP, b[2]), (b[0], UP, -26)], BOARDS)
        quad(r["Under"], [(a[0], UP - 0.5, -26), (b[0], UP - 0.5, -26), (b[0], UP - 0.5, b[2]), (a[0], UP - 0.5, a[2])], FRESCO)
        solid(r, (a[0], UP - 0.5, -26), (b[0], UP, max(a[2], b[2])))
        solid(r, (a[0], UP, max(a[2], b[2]) - 0.12), (b[0], UP + 1.0, max(a[2], b[2]) + 0.1))
    prof = [(-0.05, -0.5), (0.05, -0.62), (0.16, -0.60), (0.20, -0.46), (0.30, -0.36), (0.36, -0.12), (0.30, 0.1), (0.22, 0.2), (0.30, 0.34), (0.38, 0.52), (0.32, 0.72), (0.22, 0.82), (0.26, 0.90)]
    sweep(r["Front"], prof, [(x, UP, z) for x, _, z in edge], GILT, smooth=True, side=-1.0)
    sweep(r["Front"], [(0.28, 0.90), (0.26, 1.0), (0.05, 1.03), (-0.10, 1.0), (-0.10, 0.0)], [(x, UP, z) for x, _, z in edge], VELVET, smooth=True, side=-1.0)
    for i in range(1, 30):   # masks, shells and swags along the front
        x = -17.4 + 34.8 * i / 30
        z = front(x)
        if i % 5 == 0:
            p = r["Front"]
            W.sphere(p, (x, UP + 0.16, z + 0.36), (0.5, 0.66, 0.2), GILT, 14, 10)
            for k in (-0.11, 0.11):
                W.sphere(p, (x + k, UP + 0.25, z + 0.45), (0.12, 0.08, 0.06), DARK, 8, 5)
            W.sphere(p, (x, UP + 0.02, z + 0.45), (0.2, 0.11 if i % 10 else 0.05, 0.06), DARK, 8, 5)
        else:
            for k in range(7):
                u = k / 6
                W.sphere(r["Front"], (x - 0.5 + u, UP + 0.30 - 0.9 * u * (1 - u), front(x - 0.5 + u) + 0.37), (0.15, 0.2, 0.12), GILT, 6, 4)
    for x in (-12.0, -6.0, 6.0, 12.0):   # slim iron columns carry it
        z = front(x) - 1.3
        y0 = aud(z)
        W.lathe(r["Under"], [(0.24, 0.0), (0.24, 0.2), (0.14, 0.3), (0.11, 0.5), (0.10, UP - 0.5 - y0 - 0.5), (0.2, UP - 0.5 - y0 - 0.2), (0.28, UP - 0.5 - y0)], IRON, (x, y0, z), 14)
        solid(r, (x - 0.16, y0 - 0.1, z - 0.16), (x + 0.16, UP - 0.5, z + 0.16))
    for x in (-16, -8, 0, 8, 16):
        W.lathe(r["Under"], [(0.0, -0.35), (0.2, -0.3), (0.26, -0.18), (0.14, -0.06), (0.3, 0.0)], "th_shade", (x, UP - 0.5, -21.5), 14)
    return r


def booth():
    """The projection booth, a lined steel box at the back of the balcony."""
    r = Room("Booth")
    y1 = -6.2
    door = [(-24.6, -23.2, UP, UP + 2.15)]
    ports = [(-3.3, -2.5, UP + 1.15, UP + 1.75), (-0.5, 0.5, UP + 1.05, UP + 1.75), (2.0, 3.6, UP + 0.95, UP + 2.0)]
    wall(r, "z", -5.0, -25.8, -20.5, UP, y1, door, neg=OAK, pos=PLASTER, t=0.24)
    wall(r, "z", 5.0, -25.8, -20.5, UP, y1, door, neg=PLASTER, pos=OAK, t=0.24)
    wall(r, "x", -20.5, -5.12, 5.12, UP, y1, ports, neg=PLASTER, pos=OAK, t=0.24)
    for a0, a1 in ((-4.88, -3.4), (-2.4, -0.6), (0.6, 1.9), (3.7, 4.88)):   # painted tongue and groove to the ports' sills
        W.box(r["Walls"], (a0, UP, -20.66), (a1, UP + 0.9, -20.61), "paint_3c4a42", 0.006)
    block(r, "Walls", (-5.15, y1, -26), (5.15, y1 + 0.2, -20.35), OAK, 0.02)
    W.box(r["Walls"], (-5.0, y1 - 0.02, -25.8), (5.0, y1, -20.6), PLASTER, 0.0)
    W.box(r["Walls"], (-4.9, UP, -25.8), (4.9, UP + 0.012, -20.6), BOARDS, 0.0)
    for k in range(3):
        W.box(r["Walls"], (-2.9 + 2.85 * k - 0.7, UP + 0.012, -23.0), (-2.9 + 2.85 * k + 0.7, UP + 0.018, -21.2), "lib_m2_tread", 0.0)
    p = r["Props"]
    for x0, x1, a, b in ports:   # iron shutters hanging over the ports
        W.box(p, (x0 - 0.06, a - 0.05, -20.36), (x1 + 0.06, a, -20.24), IRON, 0.01)
        W.box(p, (x0 - 0.02, b + 0.1, -20.37), (x1 + 0.02, b + 0.1 + (b - a) * 0.7, -20.33), IRON, 0.01)
    for k, x in enumerate((-2.9, 2.8)):
        projector(r, (x, UP, -22.0), broken=k == 1)
    # the rewind bench, the film safe, racks of cans
    block(r, "Props", (-4.8, UP + 0.84, -25.6), (-1.1, UP + 0.9, -24.95), OAK, 0.01)
    for x in (-4.7, -1.2):
        W.box(p, (x - 0.05, UP, -25.55), (x + 0.05, UP + 0.84, -25.0), OAK, 0.01)
    for x in (-4.1, -2.9):
        reel(p, (x, UP + 1.32, -25.25), 0.36, "z")
        W.strut(p, (x, UP + 0.9, -25.25), (x, UP + 1.32, -25.25), 0.04, IRON)
    for k in range(5):
        W.cyl(p, (-1.55, UP + 0.94 + 0.045 * k, -25.3), 0.19, 0.04, "mats_steel", segs=20)
    solid(r, (1.5, UP, -25.75), (4.7, UP + 2.0, -25.2))
    for x in (1.55, 3.1, 4.65):   # the film rack: cans flat in stacks, a few on edge
        W.box(p, (x - 0.03, UP, -25.72), (x + 0.03, UP + 1.95, -25.24), OAK, 0.006)
    for y in (0.12, 0.58, 1.04, 1.5, 1.93):
        W.box(p, (1.5, UP + y, -25.74), (4.7, UP + y + 0.03, -25.22), OAK, 0.006)
    W.box(p, (1.5, UP + 0.1, -25.77), (4.7, UP + 1.95, -25.74), PLANKS, 0.0)
    for i in range(4):
        for j in range(8):
            x, y = 1.78 + j * 0.38 + (0.02 if j > 3 else 0), UP + 0.15 + 0.46 * i
            n = (3 * i + 5 * j) % 8
            if n == 2:
                continue
            tin = ("mats_steel", "paint_6f6a58", "mats_steel", "paint_5a3b2c")[(i + 2 * j) % 4]
            if n in (5, 7):
                for q in range(4):
                    W.cyl(p, (x - 0.13 + 0.07 * q, y + 0.165, -25.46), 0.16, 0.045, tin, "x", segs=20, bevel=0.006)
            else:
                for q in range(2 + n % 5):
                    W.cyl(p, (x + 0.008 * ((q * 5 + j) % 3 - 1), y + 0.026 + 0.05 * q, -25.47 + 0.008 * ((q * 3 + i) % 3 - 1)), 0.165, 0.044, tin, segs=20, bevel=0.006)
    W.tube(p, [(-4.85, UP + 0.2, -24.9), (-4.85, UP + 2.4, -24.9), (-4.85, UP + 2.5, -21.0), (-2.9, UP + 2.55, -21.0), (-2.9, UP + 1.9, -22.3)], 0.03, IRON, 6)
    for k in range(9):   # film spilled over the floor
        a = k * 0.7
        pts = [(1.0 + math.cos(a + t * 0.5) * (0.25 + 0.08 * t) * (1 + 0.1 * k), UP + 0.02 + 0.05 * abs(math.sin(t * 1.7 + k)), -23.3 + math.sin(a + t * 0.5) * (0.25 + 0.08 * t)) for t in range(12)]
        W.tube(p, pts, 0.011, DARK, 4, smooth=False)
    return r


def reel(p, c, rad, axis):
    for d in (-0.035, 0.035):
        o = (c[0], c[1], c[2] + d) if axis == "z" else (c[0] + d, c[1], c[2])
        W.torus(p, o, rad, 0.012, STEEL, axis, segs=28, rsegs=5)
        for k in range(5):
            a = math.tau * k / 5
            q = (o[0] + math.cos(a) * rad, o[1] + math.sin(a) * rad, o[2]) if axis == "z" else (o[0], o[1] + math.sin(a) * rad, o[2] + math.cos(a) * rad)
            W.strut(p, o, q, 0.02, STEEL)
    W.cyl(p, c, rad * 0.72, 0.055, DARK, axis, segs=28)
    W.cyl(p, c, 0.05, 0.09, STEEL, axis, segs=12)


def projector(r, c, broken=False):
    """A carbon-arc projector on its pedestal, aimed at the stage (+Z)."""
    p = r["Props"]
    x, y, z = c
    tilt = 11.0
    W.lathe(p, [(0.36, 0.0), (0.36, 0.05), (0.2, 0.12), (0.13, 0.25), (0.11, 0.78), (0.17, 0.86)], IRON, c, 18)
    solid(r, (x - 0.4, y, z - 0.75), (x + 0.4, y + 1.9, z + 0.6))
    def o(dx, dy, dz, size, m, b=0.02):
        a = math.radians(tilt)
        W.obox(p, (x + dx, y + 1.0 + dy * math.cos(a) - dz * math.sin(a), z + dz * math.cos(a) + dy * math.sin(a)), size, m, (tilt, 0, 0), b)
    o(0, -0.06, 0.0, (0.34, 0.1, 1.3), IRON)
    o(0, 0.34, -0.38, (0.52, 0.62, 0.68), "mats_steel", 0.05)       # the lamphouse
    o(0, 0.72, -0.38, (0.3, 0.16, 0.34), "mats_steel", 0.03)
    o(0.27, 0.34, -0.38, (0.02, 0.24, 0.24), "glass_6b2f16", 0.0)
    o(0, 0.30, 0.26, (0.26, 0.5, 0.36), IRON, 0.03)
    a = math.radians(tilt)
    def q(dy, dz):
        return (x, y + 1.0 + dy * math.cos(a) - dz * math.sin(a), z + dz * math.cos(a) + dy * math.sin(a))
    W.tube(p, [q(0.30, 0.44), q(0.30, 0.74)], 0.075, BRASS, 16)
    W.tube(p, [q(0.30, 0.73), q(0.30, 0.755)], 0.06, "glass_9fb2ac", 16)
    W.tube(p, [q(0.55, -0.02), q(0.95, 0.02)], 0.022, IRON, 6)
    if not broken:
        u = q(0.98, 0.06)
        reel(p, (u[0], u[1], u[2]), 0.34, "x")
    l = q(-0.25, 0.3)
    reel(p, (l[0], l[1] - 0.05, l[2]), 0.3, "x")
    for k in range(6):
        W.dot(p, (x + 0.15, y + 1.18 + 0.05 * k, z + 0.28), 0.018, BRASS, 6)


# --------------------------------------------------------------------------------------------- stage
def stage():
    r = Room("Stage")
    y1 = -3.6
    # the boards, with the trap and the stair well cut out
    holes = [(-1.2, 1.2, 18.0, 20.4), (9.0, 12.0, 21.5, 28.4)]
    for p0, p1, z0, z1 in rects(-18, 18, 14, 30, holes):
        block(r, "Floor", (p0, FL - 0.5, z0), (p1, FL, z1), BOARDS, 0.0)
    # the front wall of the house: proscenium arch, two pass doors
    passd = [(-12.3, -9.7, FL, -11.0), (9.7, 12.3, FL, -11.0)]
    arch_y = -6.1
    openm = [(-8.5, 8.5, FL, arch_y)]
    wall(r, "x", 14.0, -18, 18, PIT - 0.4, -4.1, passd + openm, neg=DAMASK, pos=BRICK)
    p = r["Arch"]
    # a shallow arch hung in the square opening
    def head(u, v):
        x = -8.5 + 17 * u
        y = arch_y - 1.5 + 1.5 * (1 - (2 * u - 1) ** 4) ** 0.5
        return (x, y + (arch_y - y) * v, 13.8)
    surf(p, head, 40, 2, GILT, flip=False, smooth=False)
    surf(p, lambda u, v: (head(u, v)[0], head(u, v)[1], 14.2), 40, 2, GILT, flip=True, smooth=False)
    arc = [(-8.5, FL, 13.8)] + [(-8.5 + 17 * k / 40, arch_y - 1.5 + 1.5 * (1 - (2 * k / 40 - 1) ** 4) ** 0.5, 13.8) for k in range(41)] + [(8.5, FL, 13.8)]
    frame(p, arc, [(0.0, 0.0), (0.05, 0.16), (0.18, 0.24), (0.34, 0.16), (0.42, 0.22), (0.62, 0.34), (0.86, 0.30), (0.96, 0.14), (1.12, 0.10), (1.2, 0.0)], GILT)
    for k in range(3, 39, 2):   # a garland inside the frame
        x, y, z = arc[k]
        W.sphere(p, (x * 1.045, y + 0.52, 13.44), (0.34, 0.3, 0.16), GILT, 8, 6)
    for s in (-1, 1):
        for k in range(14):
            W.sphere(p, (s * 9.02, FL + 0.6 + k * 0.46, 13.44), (0.26, 0.34, 0.16), GILT, 8, 6)
    # the cartouche: two masks, one laughing, one not, under a broken crown of rays
    W.sphere(p, (0, -4.95, 13.55), (3.6, 1.5, 0.4), GILT, 28, 14)
    for s in (-1, 1):
        W.sphere(p, (s * 0.72, -5.0, 13.34), (0.92, 1.2, 0.42), GILT, 20, 14)
        for k in (-0.19, 0.19):
            W.obox(p, (s * 0.72 + k, -4.84, 13.14), (0.2, 0.09, 0.06), DARK, (0, 0, s * (14 if k > 0 else -14)), 0.02)
        for k in range(7):
            u = (k - 3) / 3
            W.sphere(p, (s * 0.72 + u * 0.24, -5.3 + s * 0.10 * (u * u - 0.5), 13.15), (0.1, 0.07, 0.05), DARK, 6, 4)
    for k in range(11):
        a = math.pi * (k + 0.5) / 11
        if k != 7:
            W.strut(p, (math.cos(a) * 1.0, -4.9 + math.sin(a) * 0.5, 13.6), (math.cos(a) * 2.2, -4.9 + math.sin(a) * 1.0, 13.62), 0.07, GILT, False)
    for h in passd:
        casing(r, "x", 14.0, -1, *h)
    # the stage front, footlights, and the three ways up
    for x0, x1 in ((-8.5, -7.6), (-4.4, 8.5)):
        W.box(p, (x0, PIT, 13.55), (x1, FL - 0.06, 13.8), OAK, 0.01)
    solid(r, (-8.5, PIT - 0.4, 13.5), (8.5, FL, 14.3))
    W.box(p, (-8.6, FL - 0.07, 13.3), (8.6, FL + 0.005, 14.2), BOARDS, 0.01)
    for k in range(17):
        x = -7.9 + k * 0.98
        if k in (1, 2, 3, 9):
            continue
        W.lathe(p, [(0.16, 0.0), (0.17, 0.05), (0.13, 0.18), (0.0, 0.2)], BRASS, (x, FL, 13.55), 10, arc=180.0, rot=(0, 180, 0))
        W.sphere(r["Bulbs"], (x, FL + 0.08, 13.62), (0.09, 0.13, 0.09), "th_bulb", 8, 6)
    flight(r, (-11.0, PIT, 11.2), (-11.0, FL, 13.8), 2.5, 6, MARBLE, runner=CARPET)
    flight(r, (11.0, PIT, 11.2), (11.0, FL, 13.8), 2.5, 6, MARBLE, runner=CARPET)
    ramp(r, (-6.0, PIT, 10.4), (-6.0, FL, 13.6), 2.8, 0.9)   # the boards that fell in and made a slope
    for k in range(13):
        x = -7.3 + k * 0.22 + rng.uniform(-0.03, 0.03)
        W.strut(p, (x, PIT + 0.02 + rng.uniform(0, 0.03), 10.35 + rng.uniform(-0.2, 0.25)), (x + rng.uniform(-0.12, 0.12), FL + 0.0, 13.75), 0.07, PLANKS, False)
        W.strut(p, (x + 0.1, PIT + 0.01, 10.5 + rng.uniform(-0.2, 0.25)), (x + 0.12, FL - 0.02, 13.7), 0.07, BOARDS, False)
    # brick box and fly tower
    wl = [(18.0, 21.0, FL, -10.6)]
    we = [(16.0, 18.4, FL, -11.0)]
    wall(r, "z", -18.0, 14, 30, FL - 0.5, y1, wl, neg=BRICK, pos=BRICK)
    wall(r, "z", 18.0, 14, 30, FL - 0.5, y1, we, neg=BRICK, pos=BRICK)
    wall(r, "x", 30.0, -18.2, 18.2, FL - 0.5, y1, (), neg=BRICK)
    block(r, "Ceiling", (-18.2, y1, 13.8), (18.2, y1 + 0.3, 30.2), ROCK, 0.0)
    for s, h in ((-1, wl[0]), (1, we[0])):
        for a in h[:2]:
            W.box(r["Trim"], (s * 18 - 0.26, FL, a - 0.13), (s * 18 + 0.26, h[3] + 0.1, a + 0.13), PLANKS, 0.02)
        W.box(r["Trim"], (s * 18 - 0.27, h[3], h[0] - 0.2), (s * 18 + 0.27, h[3] + 0.28, h[1] + 0.2), PLANKS, 0.02)
    g = r["Rigging"]
    for s in (-1, 1):   # fly galleries and their rails
        W.box(g, (s * 14.6, -8.5, 15.0), (s * 17.8, -8.38, 29.8), PLANKS, 0.01)
        solid(r, (min(s * 14.6, s * 17.8), -8.5, 15.0), (max(s * 14.6, s * 17.8), -8.38, 29.8))
        for z in range(15, 31, 3):
            W.strut(g, (s * 14.65, -8.4, z), (s * 14.65, -7.3, z), 0.06, IRON)
            W.strut(g, (s * 17.7, -9.8, z), (s * 14.8, -8.5, z), 0.1, PLANKS, False)
        for y in (-7.85, -7.32):
            W.strut(g, (s * 14.65, y, 15), (s * 14.65, y, 29.8), 0.05, IRON)
        for k in range(16):   # belayed ropes
            z = 15.6 + k * 0.85
            W.tube(g, [(s * 14.6, -7.4, z), (s * 14.58, -5.6, z), (s * 13.6, -3.7, z)], 0.018, "lib_burlap", 5)
            if k % 3 == 0:
                W.sphere(g, (s * 14.45, -7.75, z), (0.24, 0.5, 0.2), "lib_burlap", 8, 6)
    for k, z in enumerate((16.0, 18.2, 20.6, 23.0, 25.4)):   # battens, two fallen at one end
        drop = (0.0, 0.0, 2.6, 0.0, 1.4)[k]
        a, b = (-12.5, -6.6, z), (12.5, -6.6 - drop, z + 0.2)
        W.strut(g, a, b, 0.07, STEEL)
        for t in (0.02, 0.35, 0.65, 0.98):
            x = a[0] + (b[0] - a[0]) * t; y = a[1] + (b[1] - a[1]) * t
            W.tube(g, [(x, y, z), (x, -3.65, z)], 0.012, STEEL, 4)
        if k in (0, 2, 3):
            for t in range(7):
                u = (t + 0.5) / 7
                if (k * 3 + t) % 5 == 1:
                    continue
                x = a[0] + (b[0] - a[0]) * u; y = a[1] + (b[1] - a[1]) * u
                lamp(g, (x, y - 0.12, z), 18 + 8 * ((t * 3) % 4) - 10, (t * 47) % 60 - 30)
    # curtains: the house tabs torn back, legs, a border, and the backcloth hanging by a corner
    c = r["Curtains"]
    drape(c, -8.9, -4.4, 15.0, -5.6, FL + 0.05, folds=12, depth=0.2, torn=1.3, gather=0.45, seed=3)
    drape(c, 8.9, 5.6, 15.0, -5.6, FL + 0.05, folds=10, depth=0.2, torn=2.6, gather=0.35, seed=8)
    drape(c, -9.0, 9.0, 14.75, -5.4, -7.3, folds=26, depth=0.14, torn=0.9, seed=5)
    for s in (-1, 1):
        for k, z in enumerate((18.6, 22.4, 26.0)):
            if s < 0 and k == 0:
                continue
            drape(c, s * 14.2, s * (10.6 + 0.3 * k), z, -6.2, FL + 0.1, CANVAS + "__3a2f33", folds=7, depth=0.13, torn=0.8 + k * 0.5, seed=20 + k + 5 * s)
    def cloth(u, v):
        x = -9.5 + 19 * u
        sag = 1.9 * max(0, u - 0.55) ** 1.3 * 2.2
        return (x, -5.2 - sag * (1 - 0.3 * v) - (7.6 - 0.6 * math.sin(u * 7)) * v, 28.3 + 0.16 * math.sin(u * 11 + v * 2) + 0.25 * v * u)
    surf(c, cloth, 40, 16, "th_backcloth")
    def paint(q):
        u = (q.x + 9.5) / 19.0
        sag = 1.9 * max(0, u - 0.55) ** 1.3 * 2.2
        return (1 - u, 1 - (-5.2 - sag - q.y) / (7.6 - 0.6 * math.sin(u * 7) - 0.3 * sag))
    c.pics["th_backcloth"] = paint
    surf(c, lambda u, v: (cloth(u, v)[0], cloth(u, v)[1], cloth(u, v)[2] + 0.012), 40, 16, CANVAS, flip=True)
    W.strut(c, (-9.6, -5.15, 28.3), (9.6, -7.0, 28.3), 0.08, PLANKS, False)
    props_stage(r)
    # the stage stair, going under
    flight(r, (10.5, UNDER, 21.5), (10.5, FL, 28.4), 3.0, 22, PLANKS, under=False, piece="Under")
    for x in (9.0, 12.0):
        W.strut(r["Under"], (x, UNDER, 21.5), (x, FL - 0.05, 28.4), 0.16, PLANKS, False)
    balusters(r, (9.0, FL, 21.5), (9.0, FL, 28.3), m=PLANKS, rail=PLANKS, piece="Props")
    balusters(r, (12.0, FL, 21.5), (12.0, FL, 28.3), m=PLANKS, rail=PLANKS, piece="Props")
    balusters(r, (9.0, FL, 21.5), (12.0, FL, 21.5), m=PLANKS, rail=PLANKS, piece="Props")
    for k in range(18):   # the burst edge of the trap
        a = math.tau * k / 18
        x, z = math.cos(a) * 1.35, 19.2 + math.sin(a) * 1.35
        W.obox(r["Floor"], (x * 0.92, FL - 0.12 - 0.1 * (k % 3), 19.2 + (z - 19.2) * 0.92), (0.16, 0.05, 0.7), BOARDS, (18 + 9 * (k % 4), math.degrees(-a) + 90, 0), 0.0)
    return r


def frame(part, path, prof, m):
    """A picture-frame moulding round an upright path in a z plane: prof (out from the opening, toward -Z)."""
    import bmesh
    from mathutils import Vector
    P = [Vector(p) for p in path]
    tmp = bmesh.new()
    rows = []
    for i, p in enumerate(P):
        d1 = (p - P[i - 1]) if i else (P[1] - p)
        d2 = (P[i + 1] - p) if i < len(P) - 1 else (p - P[i - 1])
        t = d1.normalized() + d2.normalized()
        t.normalize()
        n = Vector((-t.y, t.x, 0))   # left of the way round: out of the opening
        k = 1.0 / max(0.5, abs(n.dot(Vector((-d1.y, d1.x, 0)).normalized())))
        rows.append([tmp.verts.new(p + n * (o * k) + Vector((0, 0, -z))) for o, z in prof])
    for a, b in zip(rows, rows[1:]):
        for j in range(len(prof) - 1):
            tmp.faces.new((a[j], b[j], b[j + 1], a[j + 1]))
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    tmp.normal_update()
    if sum(f.normal.z * f.calc_area() for f in tmp.faces) > 0:
        bmesh.ops.reverse_faces(tmp, faces=tmp.faces)
    part.add(tmp, m, True)


def lamp(p, c, pitch, yaw):
    """A theatre spotlight on its yoke."""
    x, y, z = c
    W.torus(p, (x, y - 0.1, z), 0.17, 0.014, IRON, "z", segs=14, rsegs=4, arc=180.0)
    a, b = math.radians(pitch), math.radians(yaw)
    d = (math.sin(b) * math.cos(a), -math.sin(a) - 0.35, -math.cos(b) * math.cos(a))
    e = (x + d[0] * 0.34, y - 0.2 + d[1] * 0.34, z + d[2] * 0.34)
    W.tube(p, [(x - d[0] * 0.1, y - 0.2 - d[1] * 0.1, z - d[2] * 0.1), e], 0.13, IRON, 12)
    W.tube(p, [e, (e[0] + d[0] * 0.02, e[1] + d[1] * 0.02, e[2] + d[2] * 0.02)], 0.115, "th_lens", 12)


def props_stage(r):
    """What the last play left standing: a cardboard town, a moon, a throne, a thunder sheet."""
    p = r["Props"]
    # a crescent moon on wires, twice a man's height, its face worn off
    pts = [(math.cos(a) * 1.5, math.sin(a) * 1.5) for a in [math.radians(k) for k in range(70, 291, 11)]] + [(0.55 + math.cos(a) * 1.25, math.sin(a) * 1.25) for a in [math.radians(k) for k in range(270, 89, -11)]]
    W.prism(p, pts, -0.06, 0.06, GILT, (0, 12, 9), (-5.2, -8.1, 25.6))
    for dx in (-0.6, 0.3):
        W.strut(p, (-5.2 + dx, -6.9, 25.6), (-5.2 + dx, -3.7, 25.5), 0.014, STEEL)
    for k, (x, z, w, h, roof, yaw) in enumerate(((-12.6, 24.2, 2.4, 3.4, 1.1, 24), (-10.6, 26.4, 1.9, 2.7, 0.9, 10), (6.4, 26.8, 2.3, 3.1, 1.0, -8), (15.2, 24.8, 2.1, 3.0, 1.1, -32))):
        q = [(-w / 2, 0), (w / 2, 0), (w / 2, h), (0, h + roof), (-w / 2, h)]
        W.prism(p, q, -0.03, 0.03, ("paint_6d5a46", "paint_5b4a52", "paint_57614f", "paint_6a5840")[k], (0, yaw, 0), (x, FL, z))
        a = math.radians(yaw)
        for i in range(2):
            for j in range(2):
                u, v = (-0.28 + 0.56 * i) * w, h * (0.34 + 0.34 * j)
                W.obox(p, (x + math.cos(a) * u - math.sin(a) * 0.035, FL + v, z - math.sin(a) * u - math.cos(a) * 0.035), (w * 0.2, h * 0.17, 0.012), "glass_d9a441" if (i + j + k) % 3 else DARK, (0, yaw, 0), 0.0)
        W.strut(p, (x + math.sin(a) * 0.05, FL + h * 0.8, z + math.cos(a) * 0.05), (x + math.sin(a) * 0.9, FL, z + math.cos(a) * 0.9), 0.05, PLANKS, False)
        W.obox(r.col, (x, FL + h / 2, z), (w, h, 0.14), "col", (0, yaw, 0), 0.0)
    # the king's chair, on two steps, facing the house
    for k in range(2):
        block(r, "Props", (3.6 - 1.0 + 0.25 * k, FL + 0.2 * k, 24.0 - 0.9 + 0.25 * k), (3.6 + 1.0 - 0.25 * k, FL + 0.2 * (k + 1), 24.0 + 0.9), OAK, 0.02)
    b = FL + 0.4
    W.box(p, (3.15, b + 0.42, 23.75), (4.05, b + 0.56, 24.6), VELVET, 0.05)
    W.box(p, (3.1, b + 0.36, 23.7), (4.1, b + 0.43, 24.65), GILT, 0.02)
    W.box(p, (3.1, b + 0.5, 24.5), (4.1, b + 1.9, 24.62), GILT, 0.03)
    W.box(p, (3.22, b + 0.62, 24.44), (3.98, b + 1.75, 24.52), VELVET, 0.04)
    for k in range(5):
        W.sphere(p, (3.2 + 0.2 * k, b + 1.98 + (0.12 if k == 2 else 0.0), 24.56), (0.16, 0.24, 0.1), GILT, 8, 6)
    for x in (3.13, 4.07):
        for z in (23.76, 24.56):
            W.lathe(p, [(0.05, 0), (0.06, 0.1), (0.035, 0.2), (0.05, 0.38)], GILT, (x, b, z), 8)
        W.box(p, (x - 0.05, b + 0.78, 23.72), (x + 0.05, b + 0.86, 24.55), GILT, 0.02)
        W.strut(p, (x, b + 0.45, 23.78), (x, b + 0.8, 23.78), 0.06, GILT)
    solid(r, (3.1, b, 23.7), (4.1, b + 1.9, 24.65))
    # thunder sheet and wind machine in the wings
    surf(p, lambda u, v: (-16.9 + 1.5 * u, -8.9 - 3.0 * v, 25.0 + 0.07 * math.sin(v * 9 + u * 2)), 8, 14, STEEL)
    surf(p, lambda u, v: (-16.9 + 1.5 * u, -8.9 - 3.0 * v, 25.01 + 0.07 * math.sin(v * 9 + u * 2)), 8, 14, STEEL, flip=True)
    for k in range(14):
        a = math.tau * k / 14
        W.strut(p, (15.2, FL + 0.85 + math.sin(a) * 0.5, 27.6 + math.cos(a) * 0.5), (16.3, FL + 0.85 + math.sin(a) * 0.5, 27.6 + math.cos(a) * 0.5), 0.05, PLANKS, False)
    for x in (15.15, 16.35):
        W.torus(p, (x, FL + 0.85, 27.6), 0.5, 0.03, PLANKS, "x", segs=20, rsegs=5)
        W.strut(p, (x, FL, 27.1), (x, FL + 0.9, 27.6), 0.08, PLANKS, False)
        W.strut(p, (x, FL, 28.1), (x, FL + 0.9, 27.6), 0.08, PLANKS, False)
    solid(r, (15.0, FL, 27.0), (16.5, FL + 1.4, 28.2))
    for c, s, yaw in (((-15.6, FL, 28.6), (1.2, 0.8, 0.9), 8), ((-15.8, FL + 0.8, 28.7), (0.8, 0.6, 0.7), -12), ((-14.1, FL, 28.8), (0.9, 0.9, 0.9), 30), ((16.2, FL, 22.0), (1.1, 0.7, 0.8), 80), ((6.9, FL, 16.1), (0.7, 0.5, 0.5), 25)):
        crate(r, c, s, yaw)


# --------------------------------------------------------------------------------------------- west: gallery, workshop
def west():
    r = Room("West")
    y1 = -6.2
    block(r, "Floor", (-26, FL - G, -34), (-18, FL, 14), MARBLE, 0.0)
    for z0, z1 in ((-29, -2.5), (-1.2, 12.5)):
        W.box(r["Floor"], (-22.4, FL, z0), (-20.0, FL + 0.014, z1), CARPET, 0.0)
    shop = [(-23.6, -20.6, FL, -10.8)]
    side = [(-33.0, -29.6, FL, -10.4)]
    inner = [(-21.2, -18.8, FL, -10.9), (-3.2, -0.8, FL, -10.9), (-24.2, -21.8, UP, -6.7)]
    wall(r, "z", -26.0, -34, 14, FL, y1, (), pos=DAMASK)
    wall(r, "x", -34.0, -26, -18, FL, y1, (), pos=DAMASK)
    wall(r, "x", 14.0, -26.2, -18, FL, y1, shop, neg=DAMASK, pos=BRICK)
    dado(r, "z", -26.0, 1, -33.8, -21.0, FL)
    dado(r, "z", -26.0, 1, -12.6, 13.8, FL)
    dado(r, "z", -18.0, -1, -33.8, 13.8, FL, side + inner[:2])
    dado(r, "x", -34.0, 1, -25.8, -18.2, FL)
    dado(r, "x", 14.0, -1, -25.8, -18.2, FL, shop)
    casing(r, "x", 14.0, -1, *shop[0])
    casing(r, "z", -18.0, -1, *side[0])
    for h in inner:
        casing(r, "z", -18.0, -1, *h)
    crown(r, "z", -26.0, 1, -33.8, 13.8, y1)
    crown(r, "z", -18.0, -1, -33.8, 13.8, y1)
    crown(r, "x", -34.0, 1, -25.8, -18.2, y1)
    crown(r, "x", 14.0, -1, -25.8, -18.2, y1)
    coffers(r, -26, -18, -34, 14, y1, 2, 12, gone={(0, 2), (1, 7), (0, 10)})
    block(r, "Ceiling", (-26.2, y1, -34.2), (-17.8, y1 + 0.3, 14.2), ROCK, 0.0)
    for k, a in enumerate((-10.6, -7.4, 1.4, 4.6, 7.8, 11.0)):   # the players' gallery: faces watching from tall frames
        for c, s in ((-26.0, 1),) if k in (0, 1) else ((-26.0, 1), (-18.0, -1)):
            if s < 0 and -4 < a < 0:
                continue
            p = r["Frames"]
            f = c + s * T / 2
            for a0, a1, b0, b1 in ((a - 0.8, a + 0.8, 1.7, 1.84), (a - 0.8, a + 0.8, 4.3, 4.44), (a - 0.8, a - 0.66, 1.7, 4.44), (a + 0.66, a + 0.8, 1.7, 4.44)):
                wbox(p, "z", f, 0.0, s * 0.09, a0, a1, FL + b0, FL + b1, GILT, 0.03)
            picture(p, "z", f + s * 0.03, s, a - 0.68, a + 0.68, FL + 1.8, FL + 4.35, "th_portrait_%d" % ((k * 2 + (0 if s > 0 else 1)) % 6))
    # the stair to the balcony
    flight(r, (-24.5, FL, -13.0), (-24.5, UP, -20.5), 2.6, 22, MARBLE, runner=CARPET)
    balusters(r, (-23.15, FL, -13.1), (-23.15, UP, -20.5), m=GILT)
    block(r, "Landing", (-26, UP - G, -26.0), (-18, UP, -20.5), BOARDS, 0.0)
    W.box(r["Landing"], (-25.6, UP, -25.6), (-18.2, UP + 0.014, -20.7), CARPET, 0.0)
    balusters(r, (-23.15, UP, -20.55), (-18.25, UP, -20.55), m=GILT, piece="Landing")
    balusters(r, (-25.8, UP, -25.95), (-18.25, UP, -25.95), m=GILT, piece="Landing")
    for x in (-25.4, -18.7):
        column(r, x, -25.6, FL, UP - G, 0.22)
    for z in (-28.0, -12.0, -4.0, 4.0, 11.0):
        chandelier(r["Lights"], (-22, y1 - 0.05, z), 0.62, 8, 1.3, tiers=1, lost={(0, int(abs(z)) % 8)}, bulbs=r["Bulbs"])
    # sheeted busts on plinths along the wall, one without its sheet
    for k, z in enumerate((-31.2, -16.9, 3.0, 6.2, 9.4)):
        x = -25.2 if k != 1 else -18.9
        block(r, "Props", (x - 0.3, FL, z - 0.3), (x + 0.3, FL + 1.15, z + 0.3), MARBLE, 0.02)
        if k == 2:
            W.lathe(r["Props"], [(0.16, 0), (0.10, 0.1), (0.24, 0.22), (0.27, 0.34), (0.10, 0.46), (0.13, 0.56), (0.155, 0.7), (0.10, 0.84), (0.0, 0.88)], PLASTER, (x, FL + 1.15, z), 18)
        else:
            sheet(r["Props"], (x, FL, z), BUST, folds=11, depth=0.07, seed=k, wide=1.15, yaw=90)
    return r


def workshop():
    r = Room("Workshop")
    y1 = -8.6
    block(r, "Floor", (-30, FL - G, 14), (-18, FL, 30), BOARDS, 0.0)
    wall(r, "z", -30.0, 14, 30, FL, y1, (), pos=BRICK)
    wall(r, "x", 30.0, -30.2, -18, FL, y1, (), neg=BRICK)
    wall(r, "x", 14.0, -30.2, -26.2, FL, y1, (), pos=BRICK)
    block(r, "Ceiling", (-30.2, y1, 13.8), (-17.8, y1 + 0.3, 30.2), PLANKS, 0.0)
    for z in (16.5, 20.0, 23.5, 27.0):
        W.box(r["Ceiling"], (-30, y1 - 0.34, z - 0.14), (-18, y1, z + 0.14), "lib_beam", 0.02)
        for x in (-29.6, -18.4):
            W.strut(r["Ceiling"], (x, y1 - 1.1, z), (x + (1.0 if x < -24 else -1.0), y1 - 0.3, z), 0.14, "lib_beam", False)
    p = r["Props"]
    # the long bench under its tool board
    block(r, "Props", (-29.7, FL + 0.82, 16.4), (-28.8, FL + 0.92, 22.6), OAK, 0.02)
    solid(r, (-29.7, FL, 16.4), (-28.8, FL + 0.92, 22.6))
    for z in (16.7, 19.5, 22.3):
        for x in (-29.55, -28.95):
            W.box(p, (x - 0.06, FL, z - 0.06), (x + 0.06, FL + 0.82, z + 0.06), OAK, 0.01)
    W.box(p, (-29.6, FL + 0.25, 16.6), (-28.95, FL + 0.3, 22.4), PLANKS, 0.01)
    W.box(p, (-29.78, FL + 1.25, 16.6), (-29.72, FL + 2.7, 22.4), PLANKS, 0.01)
    for k in range(22):   # saws, hammers, squares, chisels
        z = 16.85 + k * 0.26
        h = 0.28 + 0.09 * ((k * 5) % 4)
        y = FL + 2.45 - 0.5 * (k % 2)
        if k % 5 == 0:
            W.prism(p, [(0, 0), (0.5, 0.05), (0.5, 0.16), (0, 0.15)], 0, 0.01, STEEL, (0, 90, 90), (-29.7, y - 0.5, z))
        elif k % 5 in (1, 3):
            W.strut(p, (-29.68, y, z), (-29.68, y - h, z), 0.03, OAK)
            W.obox(p, (-29.67, y, z), (0.06, 0.07, 0.17), STEEL, None, 0.01)
        else:
            W.strut(p, (-29.68, y, z), (-29.68, y - h * 0.5, z), 0.018, STEEL)
            W.strut(p, (-29.68, y - h * 0.5, z), (-29.68, y - h, z), 0.032, OAK)
    vise(p, (-28.95, FL + 0.92, 18.1))
    # a band saw and a belt lathe
    bandsaw(r, (-21.0, FL, 28.4))
    lathe_machine(r, (-25.6, FL, 28.7))
    # flats stacked against the wall, a half-made horse, paint
    for k in range(7):
        W.obox(p, (-26.6 + 0.09 * k, FL + 1.75, 14.75 + 0.06 * k), (2.4 - 0.16 * k, 3.5 - 0.2 * k, 0.045), (CANVAS, "paint_57614f", CANVAS + "__6d5a46", "paint_5b4a52")[k % 4], (-7, 0, 0), 0.0)
    solid(r, (-27.9, FL, 14.2), (-25.2, FL + 3.2, 15.4))
    horse(r, (-23.4, FL, 23.4), 35)
    for k in range(16):
        x, z = -18.6 - 0.34 * (k % 6), 15.2 + 0.36 * (k // 6)
        W.cyl(p, (x, FL + 0.13, z), 0.13, 0.26, STEEL, segs=14)
        W.cyl(p, (x, FL + 0.262, z), 0.115, 0.01, "paint_" + ("7a1f1c", "b08a3a", "2f4a55", "39502f", "1c1a18", "8a7a62")[k % 6], segs=14)
    solid(r, (-20.6, FL, 14.9), (-18.4, FL + 0.27, 16.2))
    for c, s, yaw in (((-29.1, FL, 26.0), (1.1, 1.0, 1.0), 4), ((-29.0, FL + 1.0, 26.1), (0.8, 0.7, 0.8), 20), ((-29.2, FL, 27.4), (0.9, 0.8, 0.9), -9), ((-19.1, FL, 24.2), (0.9, 0.9, 0.9), 12)):
        crate(r, c, s, yaw)
    for k in range(9):
        W.obox(p, (-19.0 - 0.2 * (k % 3), FL + 0.06 + 0.06 * k, 26.6), (0.24, 0.055, 3.4), PLANKS, (0, 1.5 * (k % 4) - 2, 0), 0.006)
    solid(r, (-19.6, FL, 24.9), (-18.8, FL + 0.55, 28.3))
    # a flat half painted on its trestles, a ladder, the moon they never hung, masks, rope
    for dz in (-0.9, 0.9):
        for dx in (-0.35, 0.35):
            for s in (-1, 1):
                W.strut(p, (-25.9 + dx * 1.5, FL, 21.3 + dz + 0.22 * s), (-25.9 + dx * 1.5, FL + 0.74, 21.3 + dz + 0.05 * s), 0.05, PLANKS, False)
        W.box(p, (-26.7, FL + 0.7, 21.3 + dz - 0.05), (-25.1, FL + 0.78, 21.3 + dz + 0.05), PLANKS, 0.006)
    W.box(p, (-26.75, FL + 0.78, 20.0), (-25.05, FL + 0.82, 22.6), CANVAS, 0.004)
    for k, (x0, x1, z0, z1, m) in enumerate(((-26.7, -25.9, 20.05, 21.4, "paint_2c4560"), (-25.9, -25.1, 20.05, 20.8, "paint_2c4560"), (-26.7, -26.2, 21.4, 22.0, "paint_6f7f8f"))):
        W.box(p, (x0, FL + 0.82, z0), (x1, FL + 0.823, z1), m, 0.0)
    for k, m in enumerate(("paint_2c4560", "paint_b08a3a", "paint_8a7a62")):
        W.cyl(p, (-25.35 + 0.02 * k, FL + 0.9, 21.2 + 0.32 * k), 0.085, 0.16, STEEL, segs=14)
        W.cyl(p, (-25.35 + 0.02 * k, FL + 0.975, 21.2 + 0.32 * k), 0.078, 0.008, m, segs=14)
        W.strut(p, (-25.35 + 0.02 * k, FL + 0.95, 21.2 + 0.32 * k), (-25.28 + 0.02 * k, FL + 1.2, 21.26 + 0.32 * k), 0.014, OAK)
    solid(r, (-26.75, FL, 20.0), (-25.05, FL + 0.85, 22.6))
    for s in (-0.22, 0.22):
        W.strut(p, (-22.6 + s, FL, 29.0), (-22.6 + s, FL + 3.9, 29.72), 0.06, PLANKS, False)
    for k in range(11):
        W.strut(p, (-22.82, FL + 0.35 + 0.33 * k, 29.06 + 0.061 * k), (-22.38, FL + 0.35 + 0.33 * k, 29.06 + 0.061 * k), 0.035, PLANKS)
    W.cyl(p, (-23.9, FL + 1.25, 29.62), 1.2, 0.05, "paint_b9a568", "z", segs=48, bevel=0.01)
    for a, rr, q in ((0.6, 0.6, 0.22), (2.3, 0.45, 0.16), (3.9, 0.7, 0.26), (5.1, 0.3, 0.12)):
        W.cyl(p, (-23.9 + math.cos(a) * rr, FL + 1.25 + math.sin(a) * rr, 29.592), q, 0.012, "paint_93814c", "z", segs=22)
    solid(r, (-25.0, FL, 29.3), (-22.3, FL + 2.4, 29.8))
    for k in range(5):   # papier mache faces on the wall over the flats
        x, y = -29.0 + 0.55 * k, FL + 3.1 + 0.12 * (k % 2)
        m = ("paint_b9ad8e", "paint_7a2a22", "paint_b9ad8e", "paint_39502f", "paint_c0a050")[k]
        surf(p, lambda u, v, x=x, y=y: (x + 0.17 * math.cos(u * math.tau) * math.sin(v * math.pi / 2), y + 0.23 * math.sin(u * math.tau) * math.sin(v * math.pi / 2), 14.22 + 0.15 * math.cos(v * math.pi / 2)), 22, 6, m, closed_u=True, flip=True)
        for s in (-1, 1):
            W.sphere(p, (x + s * 0.062, y + 0.04, 14.335), (0.066, 0.04, 0.03), DARK, 10, 6)
        W.obox(p, (x, y - 0.1, 14.325), (0.11, 0.022, 0.03), DARK, (0, 0, 6 - 4 * k), 0.004)
    for x, z, n in ((-19.2, 20.6, 7), (-28.2, 28.9, 6)):
        for k in range(n):
            W.torus(p, (x + 0.02 * (k % 2), FL + 0.05 + 0.055 * k, z), 0.26 - 0.008 * k, 0.032, "lib_burlap", "y", segs=26, rsegs=5)
    for x, z in ((-26.0, 20.4), (-22.0, 18.0), (-22.0, 26.0)):
        W.tube(p, [(x, y1, z), (x, y1 - 1.1, z)], 0.012, IRON, 4)
        W.lathe(p, [(0.05, 0.0), (0.09, -0.06), (0.36, -0.28), (0.37, -0.30)], "enamel_2f4438", (x, y1 - 1.05, z), 20, cap_lo=False, cap_hi=False)
        W.lathe(p, [(0.36, -0.29), (0.085, -0.07)], "enamel_d8d2c0", (x, y1 - 1.05, z), 20, cap_lo=False, cap_hi=False)
    return r


def vise(p, c):
    x, y, z = c
    W.box(p, (x - 0.12, y, z - 0.09), (x + 0.1, y + 0.16, z + 0.09), IRON, 0.02)
    W.box(p, (x + 0.16, y + 0.02, z - 0.09), (x + 0.22, y + 0.18, z + 0.09), IRON, 0.015)
    W.strut(p, (x, y + 0.08, z), (x + 0.36, y + 0.08, z), 0.035, STEEL)
    W.strut(p, (x + 0.34, y + 0.08, z - 0.13), (x + 0.34, y + 0.08, z + 0.13), 0.02, STEEL)


def bandsaw(r, c):
    p = r["Props"]
    x, y, z = c
    W.box(p, (x - 0.45, y, z - 0.3), (x + 0.45, y + 0.12, z + 0.3), IRON, 0.02)
    W.box(p, (x + 0.2, y + 0.1, z - 0.13), (x + 0.42, y + 2.1, z + 0.13), IRON, 0.06)
    W.box(p, (x - 0.5, y + 0.95, z - 0.36), (x + 0.3, y + 1.0, z + 0.36), STEEL, 0.01)
    for yy in (0.52, 1.78):
        W.torus(p, (x - 0.06, y + yy, z), 0.36, 0.035, IRON, "z", segs=28, rsegs=6)
        for k in range(6):
            a = math.tau * k / 6
            W.strut(p, (x - 0.06, y + yy, z), (x - 0.06 + math.cos(a) * 0.36, y + yy + math.sin(a) * 0.36, z), 0.035, IRON)
    W.box(p, (x - 0.435, y + 0.52, z - 0.008), (x - 0.425, y + 1.78, z + 0.008), STEEL, 0.0)
    solid(r, (x - 0.5, y, z - 0.36), (x + 0.45, y + 2.1, z + 0.36))


def lathe_machine(r, c):
    p = r["Props"]
    x, y, z = c
    for dx in (-0.85, 0.85):
        W.box(p, (x + dx - 0.16, y, z - 0.22), (x + dx + 0.16, y + 0.85, z + 0.22), IRON, 0.03)
    W.box(p, (x - 1.15, y + 0.85, z - 0.16), (x + 1.15, y + 0.97, z + 0.16), IRON, 0.02)
    W.box(p, (x - 1.1, y + 0.97, z - 0.17), (x - 0.62, y + 1.35, z + 0.17), IRON, 0.05)
    W.box(p, (x + 0.72, y + 0.97, z - 0.13), (x + 1.0, y + 1.28, z + 0.13), IRON, 0.04)
    W.lathe(p, [(0.03, -0.62), (0.07, -0.55), (0.05, -0.4), (0.085, -0.2), (0.045, 0.0), (0.08, 0.2), (0.05, 0.4), (0.07, 0.55), (0.03, 0.66)], OAK, (x + 0.05, y + 1.2, z), 14, rot=(0, 0, 90))
    for k, rr in enumerate((0.19, 0.15, 0.11)):
        W.cyl(p, (x - 1.16 - 0.06 * k, y + 1.2, z), rr, 0.055, IRON, "x", segs=20)
    solid(r, (x - 1.3, y, z - 0.25), (x + 1.15, y + 1.3, z + 0.25))


def horse(r, c, yaw):
    """A stage horse for two men, its skin half on."""
    p = r["Props"]
    import wo_lib
    x, y, z = c
    a = math.radians(yaw)
    def q(u, v, w=0.0):
        return (x + math.cos(a) * u + math.sin(a) * w, y + v, z - math.sin(a) * u + math.cos(a) * w)
    for u in (-0.6, 0.6):
        for w in (-0.2, 0.2):
            W.strut(p, q(u, 1.0, w), q(u * 1.12, 0.0, w * 1.3), 0.06, PLANKS, False)
    for k in range(7):
        u = -0.72 + 0.24 * k
        R = 0.36 + 0.05 * math.sin(k)
        for i in range(10):
            b0, b1 = math.pi * i / 10, math.pi * (i + 1) / 10
            W.strut(p, q(u, 1.02 + math.sin(b0) * R, math.cos(b0) * R), q(u, 1.02 + math.sin(b1) * R, math.cos(b1) * R), 0.025, OAK)
    W.tube(p, [q(0.72, 1.25), q(1.05, 1.75), q(1.2, 2.0), q(1.5, 1.9), q(1.72, 1.66)], 0.14, CANVAS + "__6b5a48", 10)
    for w in (-0.07, 0.07):
        W.strut(p, q(1.2, 2.08, w), q(1.16, 2.28, w * 1.4), 0.06, CANVAS + "__6b5a48")
        W.sphere(p, q(1.42, 1.98, w * 1.9), (0.05, 0.05, 0.05), DARK, 6, 5)
    surf(p, lambda u, v: q(-0.75 + 0.9 * u, 1.04 + math.sin(math.pi * v) * 0.44, math.cos(math.pi * v) * 0.44), 8, 10, CANVAS + "__6b5a48")
    W.obox(r.col, (x + math.cos(a) * 0.1, y + 0.8, z - math.sin(a) * 0.1), (1.8, 1.6, 0.7), "col", (0, yaw, 0), 0.0)


# --------------------------------------------------------------------------------------------- east: stair hall, dressing rooms, power
def east():
    r = Room("East")
    y1 = -5.6
    block(r, "Floor", (18, FL - G, -34), (30, FL, -18), "lib_m2_floor", 0.0)
    side = [(-33.0, -29.6, FL, -10.4)]
    south = [(19.0, 21.4, FL, -11.0)]
    wall(r, "z", 30.0, -34, -18, FL, y1, (), neg=PLASTER)
    wall(r, "x", -34.0, 18, 30.2, FL, y1, (), pos=PLASTER)
    wall(r, "x", -18.0, 18, 30.2, FL, y1, south, neg=PLASTER, pos=PLASTER)
    for axis, c, s, a0, a1, h in (("z", 30.0, -1, -33.8, -18.2, ()), ("x", -34.0, 1, 18.2, 29.8, ()), ("x", -18.0, -1, 18.2, 29.8, south), ("z", 18.0, 1, -33.8, -18.2, side + [(-21.2, -18.8, FL, -10.9)])):
        for lo, hi in runs(a0, a1, h, FL + 0.5, 0.15):   # glazed tile to shoulder height
            wbox(r["Trim"], axis, c + s * T / 2, 0, s * 0.03, lo, hi, FL, FL + 1.5, "enamel_54685c", 0.0)
            wbox(r["Trim"], axis, c + s * T / 2, 0, s * 0.05, lo, hi, FL + 1.5, FL + 1.58, "enamel_22302a", 0.01)
    casing(r, "x", -18.0, -1, *south[0], key=False, w=0.14)
    casing(r, "z", 18.0, 1, *side[0], key=False)
    casing(r, "z", 18.0, 1, -21.2, -18.8, FL, -10.9, key=False, w=0.14)
    casing(r, "z", 18.0, 1, -24.2, -21.8, UP, -6.7, key=False, w=0.14)
    block(r, "Ceiling", (17.8, y1, -34.2), (30.2, y1 + 0.3, -17.8), PLASTER, 0.0)
    for x in (21.0, 24.0, 27.0):
        W.box(r["Ceiling"], (x - 0.12, y1 - 0.25, -34), (x + 0.12, y1, -18), IRON, 0.01)
    flight(r, (27.5, FL, -24.1), (21.0, UP, -24.1), 2.6, 22, "lib_m2_tread", riser=BRICK, piece="Stair")
    block(r, "Stair", (18, UP - G, -26.0), (21, UP, -20.2), "lib_m2_tread", 0.0)
    for z in (-25.42, -22.78):
        balusters(r, (27.5, FL, z), (21.0, UP, z), m=IRON, rail=IRON, fat=0.022, step=0.24)
    balusters(r, (21.0, UP, -22.78), (21.0, UP, -20.25), m=IRON, rail=IRON, fat=0.022, step=0.24)
    balusters(r, (21.0, UP, -20.25), (18.25, UP, -20.25), m=IRON, rail=IRON, fat=0.022, step=0.24)
    balusters(r, (21.0, UP, -25.95), (18.25, UP, -25.95), m=IRON, rail=IRON, fat=0.022, step=0.24)
    p = r["Props"]
    # the stage door keeper's box: a hatch, hooks with keys, pigeonholes
    block(r, "Props", (26.6, FL, -33.7), (29.7, FL + 1.05, -31.2), OAK, 0.02)
    solid(r, (26.6, FL, -33.7), (29.7, FL + 2.6, -31.2))
    for x in (26.65, 28.15, 29.65):
        W.box(p, (x - 0.06, FL + 1.0, -31.3), (x + 0.06, FL + 2.5, -31.18), OAK, 0.01)
    W.box(p, (26.5, FL + 2.45, -33.75), (29.75, FL + 2.6, -31.1), OAK, 0.02)
    W.box(p, (26.7, FL + 1.05, -33.6), (29.6, FL + 2.45, -33.5), DARK, 0.0)
    for i in range(8):
        for j in range(4):
            W.box(p, (26.8 + 0.34 * i, FL + 1.2 + 0.28 * j, -33.5), (27.1 + 0.34 * i, FL + 1.22 + 0.28 * j, -33.3), OAK, 0.0)
            if (i * 3 + j) % 4 == 0:
                W.obox(p, (26.95 + 0.34 * i, FL + 1.3 + 0.28 * j, -33.38), (0.12, 0.15, 0.03), "paint_b9ad8e", (0, 0, 9), 0.0)
    for c, s, yaw in (((24.3, FL, -33.1), (1.3, 0.8, 0.8), 3), ((22.9, FL, -33.0), (0.9, 0.9, 0.9), -14), ((24.2, FL + 0.8, -33.1), (0.9, 0.5, 0.6), 16), ((29.2, FL, -19.2), (1.0, 1.1, 1.0), 9)):
        crate(r, c, s, yaw)
    # a rack of costumes on wheels
    rack(r, (25.4, FL, -28.6), 90)
    # the call board and its papers, a bench, coats nobody fetched, the fire buckets
    W.box(p, (18.22, FL + 1.55, -28.9), (18.27, FL + 2.75, -26.6), OAK, 0.01)
    W.box(p, (18.27, FL + 1.62, -28.83), (18.285, FL + 2.68, -26.67), "lib_burlap", 0.0)
    for k in range(13):
        a, b = -28.62 + 0.3 * (k % 7) + 0.05 * (k // 7), FL + 1.86 + 0.48 * (k // 7) + 0.05 * (k % 3)
        W.obox(p, (18.292, b, a), (0.004, 0.3 if k % 3 else 0.21, 0.2), ("paint_cfc5a6", "paint_b9ad8e", "paint_d8d2c0")[k % 3], (5 * (k % 5) - 10, 0, 0), 0.0)
    for z in (-28.6, -26.9):
        W.box(p, (18.3, FL, z - 0.05), (18.7, FL + 0.44, z + 0.05), IRON, 0.01)
    block(r, "Props", (18.26, FL + 0.44, -28.9), (18.74, FL + 0.5, -26.6), OAK, 0.01)
    W.box(p, (29.7, FL + 1.95, -29.9), (29.78, FL + 2.05, -26.1), OAK, 0.006)
    for k in range(9):
        z = -29.6 + 0.42 * k
        W.strut(p, (29.7, FL + 2.0, z), (29.58, FL + 1.97, z), 0.018, BRASS)
        if k in (1, 2, 5, 7):
            m = ("lib_wool__3c4a3a", "lib_wool__4a3f38", "lib_leather__3a2a20", "lib_wool__2e3440")[k % 4]
            surf(p, lambda u, v, z=z, k=k: (29.64 - 0.05 - (0.05 + 0.05 * v) * math.sin(u * math.pi), FL + 1.97 - (1.05 + 0.1 * (k % 3)) * v, z + (0.05 + 0.2 * min(1, v * 4) + 0.05 * v) * math.cos(u * math.pi) + 0.012 * math.sin(u * 20 + k) * v), 18, 8, m)
    for k in range(5):
        z = -25.3 + 0.44 * k
        W.lathe(p, [(0.02, 0.0), (0.11, 0.02), (0.15, 0.3), (0.16, 0.3), (0.13, 0.05)], "enamel_8a2018", (29.5, FL + 1.25, z), 18, cap_lo=True, cap_hi=False)
        W.tube(p, [(29.5, FL + 1.55, z - 0.15), (29.5, FL + 1.72, z), (29.5, FL + 1.55, z + 0.15)], 0.008, IRON, 5)
        W.strut(p, (29.5, FL + 1.72, z), (29.78, FL + 1.76, z), 0.02, IRON)
    return r


def rack(r, c, yaw, n=11, seed=0):
    p = r["Props"]
    x, y, z = c
    a = math.radians(yaw)
    def q(u, v, w=0.0):
        return (x + math.cos(a) * u + math.sin(a) * w, y + v, z - math.sin(a) * u + math.cos(a) * w)
    for u in (-1.1, 1.1):
        W.strut(p, q(u, 0.1), q(u, 1.8), 0.035, STEEL)
        W.strut(p, q(u, 0.1, -0.28), q(u, 0.1, 0.28), 0.035, STEEL)
    W.strut(p, q(-1.1, 1.8), q(1.1, 1.8), 0.035, STEEL)
    for k in range(n):
        if (k * 3 + seed) % 8 == 5:
            continue
        u = -0.98 + 1.96 * k / (n - 1)
        m = (VELVET, CANVAS + "__4a5560", CANVAS + "__7a6a3c", "lib_wool__3c4a3a", "lib_wool__6a5a6a")[(k + seed) % 5]
        ln = 0.9 + 0.3 * ((k * 7 + seed) % 3)
        def coat(s, t, u=u, ln=ln, k=k):
            w = 0.24 + 0.08 * t + 0.03 * math.sin(t * 9 + k)
            b = s * math.tau
            return q(u + math.cos(b) * (0.035 + 0.05 * t), 1.74 - ln * t, math.sin(b) * w * min(1.0, 0.35 + t * 5))
        surf(p, coat, 10, 7, m, closed_u=True)
    W.obox(r.col, (x, y + 0.95, z), (2.3, 1.9, 0.6), "col", (0, yaw, 0), 0.0)


def dressing():
    r = Room("Dressing")
    y1 = -10.2
    block(r, "Floor", (18, FL - G, -18), (30, FL, 4), BOARDS, 0.0)
    corr = [(-15.8, -13.9, FL, FL + 2.3), (-8.4, -6.5, FL, FL + 2.3), (0.4, 2.3, FL, FL + 2.3)]   # (wide enough for the walk mesh)
    south = [(18.7, 20.9, FL, -11.1), (26.9, 28.8, FL, FL + 2.3)]
    ab = [(27.0, 28.9, FL, FL + 2.3)]
    bc = [(22.7, 24.6, FL, FL + 2.3)]
    wall(r, "z", 30.0, -18, 4, FL, y1, (), neg="lib_plaster__8f8873")
    wall(r, "x", 4.0, 18, 30.2, FL, y1 + 1.4, south, neg="lib_plaster__8f8873", pos=BRICK)
    wall(r, "z", 21.2, -18, 4, FL, y1, corr, neg="lib_plaster__7a8070", pos="lib_plaster__9a866f", t=0.2)
    wall(r, "x", -11.0, 21.2, 30, FL, y1, ab, neg="lib_plaster__9a866f", pos="lib_plaster__8f8873", t=0.2)
    wall(r, "x", -4.0, 21.2, 30, FL, y1, bc, neg="lib_plaster__8f8873", pos="lib_plaster__86748a", t=0.2)
    block(r, "Ceiling", (17.8, y1, -18.2), (30.2, y1 + 0.3, 4.2), PLASTER, 0.0)
    for z in range(-16, 4, 3):
        W.box(r["Ceiling"], (18, y1 - 0.18, z - 0.09), (30, y1, z + 0.09), PLANKS, 0.01)
    for h in corr:
        for s in (-1, 1):
            for a, b in ((h[0] - 0.1, h[0]), (h[1], h[1] + 0.1)):
                wbox(r["Trim"], "z", 21.2 + s * 0.1, 0, s * 0.03, a, b, FL, h[3] + 0.1, OAK, 0.006)
            wbox(r["Trim"], "z", 21.2 + s * 0.1, 0, s * 0.03, h[0] - 0.1, h[1] + 0.1, h[3], h[3] + 0.1, OAK, 0.006)
    for h in south:
        casing(r, "x", 4.0, -1, *h, key=False, w=0.12)
    casing(r, "z", 18.0, 1, -3.2, -0.8, FL, -10.9, key=False, w=0.14)
    p = r["Props"]
    # mirrors ringed with bulbs, every one broken, a shelf of paint and glue under each
    for k, (x0, x1, z, s) in enumerate(((22.2, 26.6, -17.8, 1), (22.0, 26.8, -11.1, -1), (25.4, 29.6, -10.9, 1), (25.0, 29.4, -4.1, -1), (25.2, 29.6, -3.9, 1))):
        block(r, "Props", (x0, FL + 0.74, min(z, z + s * 0.55)), (x1, FL + 0.8, max(z, z + s * 0.55)), OAK, 0.01)
        solid(r, (x0, FL, min(z, z + s * 0.5)), (x1, FL + 0.8, max(z, z + s * 0.5)))
        for x in (x0 + 0.06, (x0 + x1) / 2, x1 - 0.06):
            W.box(p, (x - 0.04, FL, min(z, z + s * 0.5)), (x + 0.04, FL + 0.74, max(z, z + s * 0.5)), OAK, 0.006)
        n = int((x1 - x0) / 1.4)
        for i in range(n):
            mx = x0 + (i + 0.5) * (x1 - x0) / n
            zf = z + s * 0.02
            W.box(p, (mx - 0.56, FL + 1.0, min(zf, zf + s * 0.04)), (mx + 0.56, FL + 2.2, max(zf, zf + s * 0.04)), OAK, 0.01)
            crackmirror(p, mx, FL + 1.6, zf + s * 0.045, 0.46, 0.5, s, k * 7 + i)
            for b in range(12):
                t = b / 12 * math.tau
                bx, by = mx + 0.52 * math.copysign(min(1, abs(math.cos(t)) * 1.35), math.cos(t)), FL + 1.6 + 0.56 * math.copysign(min(1, abs(math.sin(t)) * 1.35), math.sin(t))
                if (b * 5 + k + i) % 4:
                    W.sphere(p, (bx, by, zf + s * 0.075), (0.06, 0.06, 0.06), "glass_d8cfae", 8, 6)
            for b in range(5):
                W.cyl(p, (mx - 0.4 + 0.19 * b, FL + 0.85 + 0.02 * (b % 2), z + s * (0.14 + 0.07 * (b % 3))), 0.028 + 0.01 * (b % 2), 0.10 + 0.04 * (b % 2), ("paint_7a1f1c", BRASS, "glass_5d6e66", "paint_c9b48a")[b % 4], segs=10)
            chair(r, (mx + 0.2 * ((i + k) % 2), FL, z + s * 1.15), 180 * (s < 0) + 30 * ((i * 3 + k) % 3 - 1), fallen=(i + k) % 4 == 2)
    for x, z, yaw, sd in ((28.9, -14.6, 0, 1), (22.1, -6.6, 90, 3), (29.1, 0.8, 0, 5)):
        rack(r, (x, FL, z), yaw + 90 if yaw == 0 else 0, 9, sd)
    for k in range(6):   # a run of tin lockers down the corridor, one standing open
        z = -12.9 + k * 0.62
        block(r, "Props", (20.55, FL, z), (21.08, FL + 1.95, z + 0.6), "enamel_3f4a44" if k != 2 else DARK, 0.012)
        if k == 2:
            W.obox(p, (20.3, FL + 0.98, z + 0.02), (0.5, 1.9, 0.02), "enamel_3f4a44", (0, 8, 0), 0.0)
            continue
        for j in range(4):
            W.box(p, (20.53, FL + 1.55 + 0.06 * j, z + 0.15), (20.55, FL + 1.575 + 0.06 * j, z + 0.45), DARK, 0.0)
        W.dot(p, (20.52, FL + 1.0, z + 0.5), 0.025, BRASS, 6)
    for c, s, yaw in (((22.3, FL, -12.2), (0.9, 0.7, 0.7), 12), ((29.2, FL, -5.0), (0.8, 0.6, 0.6), -8), ((22.1, FL, 3.1), (0.9, 0.8, 0.8), 5), ((18.7, FL, -17.0), (0.7, 0.9, 0.7), 4)):
        crate(r, c, s, yaw)
    return r


def crackmirror(p, x, y, z, hw, hh, s, seed):
    """A mirror in shards round an impact point, some gone to the black behind."""
    import random
    q = random.Random(seed)
    W.box(p, (x - hw, y - hh, z - 0.004), (x + hw, y + hh, z + 0.004), DARK, 0.0)
    cx, cy = x + q.uniform(-0.2, 0.2), y + q.uniform(-0.15, 0.25)
    n = 15
    rim = []
    for i in range(n):
        a = math.tau * (i + q.uniform(-0.25, 0.25)) / n
        k = min(hw / max(1e-3, abs(math.cos(a))), hh / max(1e-3, abs(math.sin(a))))
        rim.append((min(max(x + math.cos(a) * k * 1.2, x - hw), x + hw), min(max(y + math.sin(a) * k * 1.2, y - hh), y + hh), q.uniform(0.3, 0.6)))
    for i in range(n):
        a, b = rim[i], rim[(i + 1) % n]
        ma = (cx + (a[0] - cx) * a[2], cy + (a[1] - cy) * a[2]); mb = (cx + (b[0] - cx) * b[2], cy + (b[1] - cy) * b[2])
        for poly in (((cx, cy), ma, mb), (ma, a[:2], b[:2], mb)):
            if q.random() < 0.16:
                continue
            g = (sum(v[0] for v in poly) / len(poly), sum(v[1] for v in poly) / len(poly))
            t = [q.uniform(-0.012, 0.012) for _ in range(2)]
            pts = [(g[0] + (v[0] - g[0]) * 0.975, g[1] + (v[1] - g[1]) * 0.975, z + s * (0.012 + t[0] * (v[0] - g[0]) * 4 + t[1] * (v[1] - g[1]) * 4)) for v in poly]
            quad(p, pts if s > 0 else pts[::-1], "th_mirror")


def chair(r, c, yaw, fallen=False):
    p = r["Props"]
    from mathutils import Matrix, Vector
    M = Matrix.Translation(Vector(c)) @ W.rot_matrix((0, yaw, 0))
    if fallen:
        M = M @ Matrix.Translation(Vector((0, 0.22, 0))) @ W.rot_matrix((90, 0, 18))
    def q(x, y, z):
        v = M @ Vector((x, y, z))
        return (v.x, v.y, v.z)
    for x in (-0.19, 0.19):
        W.strut(p, q(x, 0, 0.19), q(x, 0.46, 0.17), 0.035, OAK)
        W.strut(p, q(x, 0, -0.2), q(x * 0.95, 0.98, -0.26), 0.035, OAK)
    for y in (0.62, 0.78, 0.94):
        W.strut(p, q(-0.18, y, -0.23), q(0.18, y, -0.23), 0.035, OAK)
    tmp = [q(-0.22, 0.46, -0.2), q(-0.22, 0.46, 0.22), q(0.22, 0.46, 0.22), q(0.22, 0.46, -0.2)]
    quad(p, tmp, VELVET)
    quad(p, [(a[0], a[1] - 0.04, a[2]) for a in tmp[::-1]], OAK)
    for a, b in zip(tmp, tmp[1:] + tmp[:1]):
        W.strut(p, (a[0], a[1] - 0.02, a[2]), (b[0], b[1] - 0.02, b[2]), 0.04, OAK, False)


def power():
    r = Room("Power")
    y1 = -8.8
    block(r, "Floor", (18, FL - G, 4), (30, FL, 20), "lib_m2_floor", 0.0)
    wall(r, "z", 30.0, 4, 20, FL, y1, (), neg=BRICK)
    wall(r, "x", 20.0, 18, 30.2, FL, y1, (), neg=BRICK)
    block(r, "Ceiling", (17.8, y1, 3.8), (30.2, y1 + 0.3, 20.2), "lib_m2_bunker", 0.0)
    for z in (7.5, 11.5, 15.5):
        W.box(r["Ceiling"], (18, y1 - 0.3, z - 0.1), (30, y1, z + 0.1), IRON, 0.01)
    p = r["Props"]
    # the switchboard: marble panels on an iron frame, dials, knife switches, bus bars
    for k in range(5):
        z = 6.2 + k * 1.5
        W.box(p, (29.15, FL + 0.35, z), (29.25, FL + 2.75, z + 1.42), "lib_th_marble__5a625c", 0.01)
        for dy in (2.35,):
            for dz in (0.38, 1.04):
                W.cyl(p, (29.12, FL + dy, z + dz), 0.2, 0.06, BRASS, "x", segs=24)
                W.cyl(p, (29.085, FL + dy, z + dz), 0.17, 0.01, "enamel_d8d2c0", "x", segs=24)
                W.strut(p, (29.075, FL + dy - 0.04, z + dz), (29.075, FL + dy + 0.11, z + dz + 0.06 * ((k + int(dz * 3)) % 3 - 1)), 0.012, DARK)
        for j in range(3):
            for i in range(3):
                zz, yy = z + 0.3 + 0.41 * i, FL + 0.75 + 0.45 * j
                W.box(p, (29.1, yy - 0.06, zz - 0.05), (29.15, yy + 0.16, zz + 0.05), DARK, 0.004)
                up = (i * 2 + j + k) % 3
                W.strut(p, (29.1, yy, zz), (28.98 if up else 28.88, yy + (0.16 if up else -0.02), zz), 0.02, "mats_copper")
                W.strut(p, (28.97 if up else 28.87, yy + (0.16 if up else -0.02), zz - 0.05), (28.97 if up else 28.87, yy + (0.16 if up else -0.02), zz + 0.05), 0.03, DARK)
    W.box(p, (29.1, FL, 6.1), (29.35, FL + 0.35, 13.75), IRON, 0.01)
    for yy in (2.9, 3.05):
        W.strut(p, (29.3, FL + yy, 6.1), (29.3, FL + yy, 13.75), 0.05, "mats_copper", False)
    solid(r, (28.95, FL, 6.0), (29.8, FL + 2.8, 13.8))
    # two dynamos on a plinth, belted to a dead engine
    for k, z in enumerate((9.0, 12.4)):
        block(r, "Props", (23.0, FL, z - 0.9), (25.8, FL + 0.28, z + 0.9), STONE, 0.02)
        W.cyl(p, (24.4, FL + 1.05, z), 0.72, 1.3, IRON, "x", segs=30, bevel=0.03)
        W.cyl(p, (24.4, FL + 1.05, z), 0.78, 0.34, "enamel_2c3d36", "x", segs=30, bevel=0.02)
        for i in range(8):
            a = math.tau * i / 8
            W.strut(p, (23.72, FL + 1.05 + math.sin(a) * 0.55, z + math.cos(a) * 0.55), (25.08, FL + 1.05 + math.sin(a) * 0.55, z + math.cos(a) * 0.55), 0.05, STEEL)
        W.cyl(p, (25.35, FL + 1.05, z), 0.3, 0.5, "mats_copper", "x", segs=22)
        W.cyl(p, (23.35, FL + 1.05, z), 0.46, 0.2, IRON, "x", segs=26)
        for q in (-0.55, 0.55):
            W.box(p, (23.9, FL + 0.28, z + q - 0.14), (24.9, FL + 0.62, z + q + 0.14), IRON, 0.02)
        solid(r, (23.1, FL, z - 0.75), (25.7, FL + 1.75, z + 0.75))
    block(r, "Props", (19.2, FL, 9.6), (21.3, FL + 1.1, 11.8), IRON, 0.05)
    W.cyl(p, (20.25, FL + 1.3, 10.7), 0.5, 1.7, IRON, "z", segs=26, bevel=0.03)
    for x in (19.6, 20.9):
        W.tube(p, [(x, FL + 1.5, 10.7), (x, FL + 2.6, 10.7), (x, y1, 10.7)], 0.09, "mats_copper", 10)
    W.torus(p, (21.5, FL + 1.1, 10.7), 0.85, 0.07, IRON, "x", segs=32, rsegs=8)
    for k in range(6):
        a = math.tau * k / 6
        W.strut(p, (21.5, FL + 1.1, 10.7), (21.5, FL + 1.1 + math.sin(a) * 0.85, 10.7 + math.cos(a) * 0.85), 0.07, IRON)
    solid(r, (19.1, FL, 9.5), (21.65, FL + 2.0, 11.9))
    for k in range(6):   # cable runs out of the board and through the wall
        y = y1 - 0.5 - 0.1 * k
        W.tube(p, [(29.3, FL + 2.9, 7.0 + k * 1.1), (29.4, y, 7.0 + k * 1.1), (29.6, y, 17.0), (26.0, y - 0.05, 19.7), (18.4, y - 0.1, 19.7)], 0.028, DARK, 5)
    for c, s, yaw in (((28.9, FL, 18.9), (1.1, 0.8, 0.9), 6), ((19.1, FL, 5.2), (0.9, 0.9, 0.9), -7), ((29.0, FL + 0.8, 18.8), (0.7, 0.5, 0.6), 21)):
        crate(r, c, s, yaw)
    for (x, z), rad in (((26.6, 18.7), 0.55), ((25.4, 19.1), 0.42)):   # cable on its reels
        for s in (-1, 1):
            W.cyl(p, (x + s * 0.26, FL + rad, z), rad, 0.05, PLANKS, "x", segs=28, bevel=0.008)
        for k in range(8):
            W.torus(p, (x - 0.2 + 0.057 * k, FL + rad, z), rad * 0.66, 0.034, DARK, "x", segs=26, rsegs=5)
        W.cyl(p, (x, FL + rad, z), rad * 0.62, 0.48, DARK, "x", segs=22)
        solid(r, (x - 0.32, FL, z - rad), (x + 0.32, FL + rad * 2, z + rad))
    for x, z, m in ((18.75, 8.1, "enamel_54685c"), (18.8, 8.8, "enamel_6b2f1c"), (18.7, 7.4, "enamel_54685c")):   # oil
        W.cyl(p, (x, FL + 0.44, z), 0.29, 0.88, m, segs=26, bevel=0.015)
        for y in (0.29, 0.59):
            W.torus(p, (x, FL + y, z), 0.292, 0.012, m, "y", segs=26, rsegs=5)
    solid(r, (18.4, FL, 7.1), (19.1, FL + 0.88, 9.1))
    block(r, "Props", (22.1, FL + 0.84, 19.0), (24.5, FL + 0.9, 19.72), OAK, 0.01)   # the electrician's bench
    solid(r, (22.1, FL, 19.0), (24.5, FL + 0.9, 19.72))
    for x in (22.2, 24.4):
        W.box(p, (x - 0.05, FL, 19.05), (x + 0.05, FL + 0.84, 19.68), OAK, 0.006)
    vise(p, (22.5, FL + 0.9, 19.2))
    for k in range(6):
        W.cyl(p, (23.1 + 0.2 * k, FL + 0.9 + 0.09, 19.5 - 0.05 * (k % 2)), 0.05, 0.18, "glass_9fb2ac" if k % 2 else "enamel_d8d2c0", segs=12)
    W.obox(p, (23.4, FL + 0.95, 19.2), (0.42, 0.1, 0.24), "enamel_6b2f1c", (0, 14, 0), 0.01)
    W.box(p, (22.1, FL + 1.3, 19.74), (24.5, FL + 2.3, 19.78), PLANKS, 0.006)
    for k in range(10):
        W.strut(p, (22.25 + 0.23 * k, FL + 2.15, 19.72), (22.25 + 0.23 * k, FL + 1.75 - 0.08 * (k % 3), 19.72), 0.026 if k % 3 else 0.045, STEEL if k % 2 else OAK)
    for z in (5.0, 14.6, 16.2, 17.8):   # the walls' own pipes and a riser
        W.tube(p, [(29.72, FL, z), (29.72, y1, z)], 0.045, IRON, 10)
        for y in (0.6, 2.4, 4.1):
            W.cyl(p, (29.72, FL + y, z), 0.07, 0.07, IRON, segs=12)
    for x, z in ((22.0, 7.0), (22.0, 15.5), (27.4, 11.0)):
        W.tube(p, [(x, y1, z), (x, y1 - 0.9, z)], 0.012, IRON, 4)
        W.lathe(p, [(0.05, 0.0), (0.09, -0.06), (0.36, -0.28), (0.37, -0.30)], "enamel_2f4438", (x, y1 - 0.85, z), 20, cap_lo=False, cap_hi=False)
        W.lathe(p, [(0.36, -0.29), (0.085, -0.07)], "enamel_d8d2c0", (x, y1 - 0.85, z), 20, cap_lo=False, cap_hi=False)
    return r


# --------------------------------------------------------------------------------------------- under the stage, and the two tunnels
def under():
    r = Room("Under")
    top = -14.1
    block(r, "Floor", (-16, UNDER - G, 14), (16, UNDER, 36), STONE, 0.0)
    ew = [(24.6, 27.4, UNDER, -15.0)]
    ww = [(22.0, 24.8, UNDER, -15.0)]
    wall(r, "z", 16.0, 14, 36, UNDER, top, ew, neg=BRICK)
    wall(r, "z", -16.0, 14, 36, UNDER, top, ww, pos=BRICK)
    wall(r, "x", 14.0, -16.2, 16.2, UNDER, top, (), pos=STONE)
    wall(r, "x", 36.0, -16.2, 16.2, UNDER, top, (), neg=BRICK)
    block(r, "Ceiling", (-16.2, top, 30.0), (16.2, top + 0.4, 36.2), BRICK, 0.0)
    # brick piers in a grid, groined arches between them, the boards of the stage above where they have fallen
    xs = (-12.0, -6.0, 0.0, 6.0, 13.8)
    zs = (17.0, 23.2, 29.4)
    p = r["Vault"]
    for i, x in enumerate(xs):
        for j, z in enumerate(zs):
            if (i == 2 and j == 0) or (i == 4 and j == 1):
                continue
            hw = 0.42
            block(r, "Vault", (x - hw, UNDER, z - hw), (x + hw, top - 0.05, z + hw), BRICK, 0.03)
            W.box(p, (x - hw - 0.1, UNDER, z - hw - 0.1), (x + hw + 0.1, UNDER + 0.35, z + hw + 0.1), STONE, 0.03)
            W.box(p, (x - hw - 0.09, top - 1.35, z - hw - 0.09), (x + hw + 0.09, top - 1.18, z + hw + 0.09), STONE, 0.02)
    def arch(a, b):
        ax, az = a; bx, bz = b
        d = math.hypot(bx - ax, bz - az) - 0.84
        ux, uz = (bx - ax) / (d + 0.84), (bz - az) / (d + 0.84)
        n = 12
        for k in range(n):
            t0, t1 = k / n, (k + 1) / n
            def q(t):
                h = math.sqrt(max(0.0, 1 - (2 * t - 1) ** 2))
                return (ax + ux * (0.42 + d * t), top - 1.2 + h * 1.0, az + uz * (0.42 + d * t))
            P0, P1 = q(t0), q(t1)
            px, pz = -uz * 0.32, ux * 0.32
            quad(p, [(P0[0] - px, P0[1], P0[2] - pz), (P1[0] - px, P1[1], P1[2] - pz), (P1[0] + px, P1[1], P1[2] + pz), (P0[0] + px, P0[1], P0[2] + pz)], BRICK, flip=True)
            for s in (-1, 1):
                v = [(P0[0] + s * px, P0[1], P0[2] + s * pz), (P1[0] + s * px, P1[1], P1[2] + s * pz), (P1[0] + s * px, top, P1[2] + s * pz), (P0[0] + s * px, top, P0[2] + s * pz)]
                quad(p, v, BRICK, flip=s < 0)
    for i, x in enumerate(xs):
        for j, z in enumerate(zs):
            if i < 4 and not ((i, j) in ((1, 0), (2, 0)) or (i, j) == (3, 1)):
                arch((x, z), (xs[i + 1], z))
            if j < 2 and not (i == 2 and j == 0) and not (i == 4):
                arch((x, z), (x, zs[j + 1]))
    for z in range(15, 30, 2):   # the joists of the stage
        if 17.6 < z < 20.8:
            for x0, x1 in ((-16, -1.5), (1.5, 16)):
                W.box(p, (x0, top - 0.02, z - 0.1), (x1, top + 0.1, z + 0.1), PLANKS, 0.01)
        elif z > 20.9:
            for x0, x1 in ((-16, 8.9), (12.1, 16)):
                W.box(p, (x0, top - 0.02, z - 0.1), (x1, top + 0.1, z + 0.1), PLANKS, 0.01)
        else:
            W.box(p, (-16, top - 0.02, z - 0.1), (16, top + 0.1, z + 0.1), PLANKS, 0.01)
    m = r["Props"]
    # the machinery: a drum winch, the trap's lift, gears as tall as a man
    block(r, "Props", (-10.2, UNDER, 18.6), (-7.6, UNDER + 0.35, 21.6), PLANKS, 0.02)
    W.cyl(m, (-8.9, UNDER + 1.25, 20.1), 0.55, 2.2, PLANKS, "z", segs=26)
    for z in (19.0, 21.2):
        W.cyl(m, (-8.9, UNDER + 1.25, z), 0.85, 0.09, IRON, "z", segs=30)
        for x in (-9.7, -8.1):
            W.strut(m, (x, UNDER + 0.35, z + (0.12 if z > 20 else -0.12)), (-8.9, UNDER + 1.3, z + (0.12 if z > 20 else -0.12)), 0.16, PLANKS, False)
    for k in range(13):
        W.torus(m, (-8.9, UNDER + 1.25, 19.25 + 0.14 * k), 0.58, 0.035, "lib_burlap", "z", segs=24, rsegs=5)
    gear(m, (-10.35, UNDER + 1.25, 18.35), 1.15, 28)
    gear(m, (-11.9, UNDER + 1.9, 18.35), 0.5, 12)
    solid(r, (-12.3, UNDER, 18.1), (-7.5, UNDER + 2.2, 21.7))
    for x in (-1.45, 1.45):   # the trap's four posts and its dropped platform
        for z in (17.8, 20.6):
            block(r, "Props", (x - 0.12, UNDER, z - 0.12), (x + 0.12, top, z + 0.12), PLANKS, 0.01)
    W.obox(m, (0.0, UNDER + 0.2, 19.2), (2.5, 0.09, 2.5), BOARDS, (7, 0, 4), 0.01)
    W.tube(m, [(-1.45, top - 0.2, 17.8), (-4.0, top - 0.25, 18.6), (-8.4, UNDER + 1.85, 19.6)], 0.022, "lib_burlap", 6)
    # conduits along the walls on iron hooks
    for s in (-1, 1):
        for k in range(5):
            y = top - 0.55 - 0.2 * k
            z0, z1 = (14.3, 35.8)
            pts = []
            for i in range(17):
                z = z0 + (z1 - z0) * i / 16
                pts.append((s * (15.62 - 0.02 * k), y - 0.09 * abs(math.sin(i * 1.57 + k)), z))
            gap = ew[0] if s > 0 else ww[0]
            W.tube(m, [q if not (gap[0] - 0.4 < q[2] < gap[1] + 0.4) else (q[0], max(q[1], -14.75 + 0.05 * k), q[2]) for q in pts], 0.035, DARK if k % 2 else "mats_copper", 5)
        for i in range(8):
            z = 15.2 + i * 2.8
            if (ew[0] if s > 0 else ww[0])[0] - 0.3 < z < (ew[0] if s > 0 else ww[0])[1] + 0.3:
                continue
            W.strut(m, (s * 15.72, top - 0.4, z), (s * 15.72, top - 1.5, z), 0.05, IRON)
    # old scenery, a heap of stage weights, barrels; and in the south the row of chairs that faces the wall
    for c, sz, yaw in (((-14.9, UNDER, 15.2), (1.2, 0.9, 0.9), 2), ((-14.8, UNDER + 0.9, 15.3), (0.8, 0.7, 0.8), 17), ((5.0, UNDER, 15.3), (1.4, 0.9, 0.9), -3), ((3.5, UNDER, 15.2), (0.9, 0.8, 0.8), 12), ((15.0, UNDER, 20.3), (0.9, 0.9, 0.9), 4), ((-3.2, UNDER, 35.1), (1.2, 0.8, 0.8), 0)):
        crate(r, c, sz, yaw)
    for k in range(7):
        chair(r, (-10.4 + 1.1 * k, UNDER, 31.3 + 0.1 * (k % 2)), 180 + 5 * (k % 3) - 5)
    solid(r, (-10.8, UNDER, 31.0), (-3.4, UNDER + 0.5, 31.7))
    for k, (x, z, yw) in enumerate(((4.5, 35.1, 10), (5.45, 35.35, -14), (6.5, 35.05, 4), (7.5, 35.3, 20), (8.55, 35.15, -8))):   # wardrobe figures, sheeted, in a row
        sheet(r["Props"], (x, UNDER, z), FIGURE, folds=9, depth=0.06, seed=20 + k, wide=1.35, yaw=yw)
    solid(r, (4.1, UNDER, 34.7), (8.95, UNDER + 1.8, 35.7))
    for x, z, h in ((-15.2, 27.6, 0.95), (-15.3, 28.4, 0.95), (-14.6, 28.1, 0.95), (15.2, 30.4, 0.95), (14.9, 31.1, 0.95)):
        W.lathe(m, [(0.25, 0.0), (0.31, h * 0.3), (0.325, h * 0.5), (0.31, h * 0.7), (0.25, h)], PLANKS, (x, UNDER, z), 20)
        for y in (0.07, 0.3, 0.68, 0.9):
            W.torus(m, (x, UNDER + y * h / 0.95, z), 0.262 + 0.06 * (1 - abs(2 * y - 1) ** 2), 0.014, IRON, "y", segs=22, rsegs=4)
    solid(r, (-15.6, UNDER, 27.3), (-14.3, UNDER + 0.95, 28.7))
    solid(r, (14.6, UNDER, 30.1), (15.5, UNDER + 0.95, 31.4))
    rack(r, (-1.0, UNDER, 15.0), 0, seed=3)
    for x, z, ln in ((-5.2, 16.2, 2.1), (-4.9, 16.5, 1.5), (4.2, 24.9, 2.4), (-11.4, 25.1, 1.9)):   # ropes with their sandbags, still hanging from the stage
        W.tube(m, [(x, top, z), (x + 0.02, top - ln * 0.5, z), (x, top - ln, z)], 0.016, "lib_burlap", 5)
        W.lathe(m, [(0.02, 0.0), (0.12, 0.03), (0.15, 0.16), (0.12, 0.3), (0.03, 0.38)], CANVAS + "__7a6a50", (x, top - ln - 0.38, z), 14)
    rubble(r, (13.0, UNDER, 33.6), 2.0, 1.3, 44, [BRICK, STONE, DIRT, BRICK], big=0.55)
    rubble(r, (1.2, UNDER, 21.9), 1.0, 0.45, 20, [BOARDS, PLANKS, BRICK], big=0.4, timber=3, col=False)
    for x in (8.95, 12.05):
        for k in range(18):
            z = 21.45 + k * 0.24
            W.strut(m, (x, UNDER, z), (x, top, z), 0.03, IRON)
        for y in (UNDER + 0.08, UNDER + 1.9, top - 0.1):
            W.strut(m, (x, y, 21.4), (x, y, 25.6), 0.05, IRON)
        solid(r, (x - 0.05, UNDER, 21.4), (x + 0.05, top, 25.6))
    for x0, x1 in ((8.9, 9.25), (11.75, 12.1)):
        block(r, "Props", (x0, UNDER, 21.25), (x1, UNDER + 2.75, 21.55), BRICK, 0.02)
    block(r, "Props", (8.9, UNDER + 2.6, 21.25), (12.1, top, 21.55), BRICK, 0.02)
    return r


def gear(p, c, rad, teeth):
    x, y, z = c
    W.torus(p, c, rad * 0.9, 0.07, IRON, "z", segs=36, rsegs=6)
    for k in range(teeth):
        a = math.tau * k / teeth
        W.obox(p, (x + math.cos(a) * rad, y + math.sin(a) * rad, z), (0.13, 0.11, 0.14), IRON, (0, 0, math.degrees(a)), 0.01)
    for k in range(6):
        a = math.tau * k / 6
        W.strut(p, c, (x + math.cos(a) * rad * 0.9, y + math.sin(a) * rad * 0.9, z), 0.09, IRON)
    W.cyl(p, c, 0.16, 0.24, IRON, "z", segs=16)


def tunnel(r, a, b, hw=1.6, h=3.2, steps=0, cap=(False, False), m=BRICK, lamps=True, side=1):
    """A brick barrel from a to b (floor points). With steps it climbs in treads, else the floor is level or sloped."""
    from mathutils import Vector
    A, B = Vector(a), Vector(b)
    d = B - A
    f = Vector((d.x, 0, d.z)).normalized()
    s = Vector((f.z, 0, -f.x))
    ln = Vector((d.x, 0, d.z)).length
    n = max(2, int(ln / 0.8))
    spring = h - hw * 0.72
    def ring(t, k):   # k 0..1 round the section: up one side, over, down the other
        o = A + d * t
        jitter = 0.03 * math.sin(t * 61 + k * 23) * (1 if 0.001 < t < 0.999 else 0)
        if k < 0.25:
            x, y = -hw, spring * (k / 0.25)
        elif k > 0.75:
            x, y = hw, spring * ((1 - k) / 0.25)
        else:
            g = math.pi * (k - 0.25) / 0.5
            x, y = -math.cos(g) * hw, spring + math.sin(g) * hw * 0.72
        v = o + s * (x + jitter * (1 if x < 0 else -1)) + Vector((0, y, 0))
        return (v.x, v.y, v.z)
    surf(r["Brick"], ring, n, 24, m, flip=True, smooth=False)
    def shell(t, k):   # the earth over it, never seen: one skin of brick let the moon through at its seams
        v, o = ring(0.02 + 0.96 * t, k), A + d * (0.02 + 0.96 * t) + Vector((0, h * 0.5, 0))
        return tuple(v[i] + (v[i] - o[i]) * 0.22 for i in range(3))
    surf(r["Brick"], shell, max(2, n // 4), 12, m, flip=True, smooth=False)
    def q(t, x, y):
        v = A + d * t + s * x
        return (v.x, v.y + y, v.z)
    if steps:
        flight(r, a, b, hw * 2, steps, STONE, riser=STONE, piece="Floor", nose=0.02)
    else:
        quad(r["Floor"], [q(0, -hw, 0), q(0, hw, 0), q(1, hw, 0), q(1, -hw, 0)], STONE)
        quad(r["Floor"], [q(0, -hw, 0.001), q(1, -hw, 0.001), q(1, hw, 0.001), q(0, hw, 0.001)], STONE)
        ramp(r, a, b, hw * 2 + 0.3)
    import bmesh
    for x0, x1, y0, y1 in ((-hw - 0.4, -hw, -0.3, h + 0.2), (hw, hw + 0.4, -0.3, h + 0.2), (-hw, hw, h - 0.06, h + 0.3)):
        tmp = bmesh.new()
        vs = [tmp.verts.new(q(t, x, y)) for t in (0, 1) for x, y in ((x0, y0), (x1, y0), (x1, y1), (x0, y1))]
        for fc in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
            tmp.faces.new([vs[i] for i in fc])
        bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
        r.col.add(tmp, "col")
    p = r["Pipes"]
    for w in (-1, 1):   # the cables of the house, sagging from hook to hook
        for k in range(5 if w < 0 else 3):
            y = spring - 0.5 + 0.1 * k
            m2 = max(4, int(ln / 0.4))
            pts = [q(i / m2, w * (hw - 0.085 - 0.012 * (k % 2)), y - 0.05 * abs(math.sin(i * math.pi / 4 + 0.25)) - 0.012 * math.sin(i * 1.3 + k)) for i in range(m2 + 1)]
            W.tube(p, pts, (0.013, 0.019, 0.011, 0.016, 0.012)[k], ("paint_1d1a17", "paint_2a241e", "paint_1d1a17", "paint_3a2a1e", "paint_1d1a17")[k], 5)
        for i in range(int(ln / 1.6) + 1):
            t = min(0.995, (i * 1.6 + 0.3) / ln)
            W.strut(p, q(t, w * (hw - 0.02), spring - 0.58), q(t, w * (hw - 0.02), spring - 0.02), 0.03, IRON)
            for k in range(5 if w < 0 else 3):
                W.strut(p, q(t, w * (hw - 0.02), spring - 0.52 + 0.1 * k), q(t, w * (hw - 0.13), spring - 0.505 + 0.1 * k), 0.014, IRON)
    for i in range(int(ln / 2.4)):   # fallen bricks along the foot of the wall
        t = (i + 0.5) * 2.4 / ln
        for k in range(4):
            c = q(t + 0.01 * k, (1 if (i + k) % 2 else -1) * (hw - 0.2 - 0.07 * (k % 2)), 0.06)
            W.obox(r["Floor"], c, (0.22, 0.09, 0.11), m, (8 * k, 37 * k + 20 * i, 5), 0.006)


def tunnels():
    r = Room("TunnelA")
    y0, y1 = UNDER, -10.0
    tunnel(r, (16.0, y0, 26.0), (18.0, y0, 26.0), hw=1.4, h=3.0)
    tunnel(r, (18.0, y0, 26.0), (33.2, y1, 26.0), hw=1.5, h=3.2, steps=40)
    # the corner: a square chamber where the old works' timber meets the theatre's brick
    block(r, "Floor", (33.2, y1 - G, 24.0), (38.2, y1, 28.0), STONE, 0.0)
    wall(r, "z", 33.0, 24.0, 28.0, y1, y1 + 3.4, [(24.5, 27.5, y1, y1 + 3.1)], pos=BRICK)
    wall(r, "z", 38.2, 24.0, 28.0, y1, y1 + 3.4, (), neg=BRICK)
    wall(r, "x", 28.0, 33.0, 38.2, y1, y1 + 3.4, (), neg=BRICK)
    wall(r, "x", 24.0, 33.0, 38.2, y1, y1 + 3.4, [(34.3, 37.3, y1, y1 + 3.1)], pos=BRICK)
    block(r, "Brick", (32.8, y1 + 3.4, 23.8), (38.4, y1 + 3.7, 28.2), ROCK, 0.0)
    tunnel(r, (35.8, y1, 24.0), (35.8, y1, 20.2), hw=1.5, h=3.1)
    # the last bay, in the mine's own rock and props, opening east into the Tally Room
    block(r, "Floor", (33.9, y1 - G, 15.6), (38.0, y1, 20.2), "lib_rock", 0.0)
    wall(r, "z", 33.9, 15.6, 20.2, y1, y1 + 3.15, (), pos=ROCK)
    wall(r, "x", 15.6, 33.9, 38.0, y1, y1 + 3.15, (), pos=ROCK)
    wall(r, "x", 20.2, 33.9, 38.0, y1, y1 + 3.15, [(34.3, 37.3, y1, y1 + 3.1)], neg=ROCK)
    block(r, "Brick", (33.7, y1 + 3.15, 15.4), (38.0, y1 + 3.4, 20.4), ROCK, 0.0)
    for z in (16.1, 19.7):
        for x in (34.25, 37.75):
            W.box(r["Props"], (x - 0.11, y1, z - 0.11), (x + 0.11, y1 + 3.0, z + 0.11), "lib_beam", 0.02)
        W.box(r["Props"], (34.1, y1 + 2.85, z - 0.13), (37.9, y1 + 3.1, z + 0.13), "lib_beam", 0.02)
    crate(r, (34.6, y1, 16.5), (0.8, 0.8, 0.8), 8)
    crate(r, (33.9, y1, 27.4), (0.9, 0.8, 0.8), -6)
    q = Room("TunnelB")
    tunnel(q, (-16.0, y0, 23.4), (-17.1, y0, 23.4), hw=1.4, h=3.0)
    block(q, "Floor", (-20.6, y0 - G, 21.4), (-17.1, y0, 26.0), STONE, 0.0)
    wall(q, "z", -20.6, 21.4, 26.0, y0, y0 + 3.2, (), pos=BRICK)
    wall(q, "x", 21.4, -20.6, -16.9, y0, y0 + 3.2, (), pos=BRICK)
    wall(q, "z", -17.0, 21.4, 26.0, y0, y0 + 3.2, [(22.0, 24.8, y0, y0 + 3.0)], neg=BRICK)
    wall(q, "x", 26.0, -20.6, -17.0, y0, y0 + 3.2, [(-20.0, -17.2, y0, y0 + 3.1)], neg=BRICK)
    block(q, "Brick", (-20.8, y0 + 3.2, 21.2), (-16.8, y0 + 3.5, 26.2), BRICK, 0.0)
    tunnel(q, (-18.6, y0, 26.0), (-18.6, y0, 30.0), hw=1.5, h=3.2)
    tunnel(q, (-18.6, y0, 30.0), (-18.6, y1, 44.4), hw=1.5, h=3.2, steps=40)
    tunnel(q, (-18.6, y1, 44.4), (-18.5, y1, 45.05), hw=1.5, h=3.1)
    for z, f in ((44.97, False), (45.03, True)):
        spandrel(q["Brick"], -18.5, z, 1.5, 3.1, y1, 3.7, 2.5, BRICK, f)
    return [r, q]


ROOMS = {"Lobby": lobby, "Foyer": foyer, "House": house, "Balcony": balcony, "Booth": booth, "Stage": stage, "West": west, "Workshop": workshop,
         "East": east, "Dressing": dressing, "Power": power, "Under": under, "Tunnels": tunnels}

if __name__ == "__main__":
    only = None
    for a in sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []:
        if a.startswith("--only="):
            only = a[7:].split(",")
    W.reset()
    total = 0
    for name, fn in ROOMS.items():
        if only and name not in only:
            continue
        rng.seed(1926 + len(name))
        made = fn()
        for room in made if isinstance(made, list) else [made]:
            total += room.build()
    print("[theater] total %d tris" % total)
    W.export("theater_house" if not only else "theater_part", "The Hollow Theater", "the whole house: lobby, foyer, auditorium, balcony, booth, stage, wings, catacombs and two tunnels, with collision parts", "theater_house.py")

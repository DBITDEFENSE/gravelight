"""The Lost Requisition Crate (the mystery box; UPDATE_05 section 5, DECISIONS T-094, redesigned in T-636).

    blender -b -P tools_src/blender/world/requisition_crate.py

Writes assets/ours/world/requisition_crate/model.glb. T-636 (the owner, 1 January: "the mystery box needs to be
improved, the design and animations"): it was a flat plank chest like any ammunition box in the yard. It is a
strongbox now, our own design: an iron frame with round corner posts and brass caps, polished walnut panels with a
porthole in each, a vaulted lid of walnut staves between iron ribs, four brass clamps over its front lip and, in the
middle, a combination dial with a glass eye. What moves is its own part.

Same frame and footprint as before (MysteryCrate reads it): origin = floor centre, front -Z, body 1.4 x 0.6 x 0.7
inside the unchanged collider.
  Body     the strongbox (pivot at the origin: it sinks when Herr Tamtam drums)
  Lid      pivot = the hinge pins (0, TOP + 0.1, HD). Its vault stands 0.08 over the pins, so it opens to 76 degrees
           and no further: at that angle nothing of it stands more than 2 cm behind the pins (crates stand at walls)
  Dial     turns about its own Z
  Clamp1 to Clamp4   left to right; each falls forward about its own X (negative)
  Eyes     the portholes' glass and the dial's eye (the script lights them)
  Cradle   the brass ring that lifts out of the straw under the gun
  Spot     always there: the chalk footprint, the iron stake and the lantern's cage (the glass and light are the script's)
"""
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wo_lib as W  # noqa: E402

HW, HD, TOP = 0.7, 0.35, 0.6
IRON = "lib_iron"
STEEL = "mats_steel@local"
BRASS = "mats_brass@local"
WOOD = "mats_walnut@local"
DARK = "mats_char@local"
DIAL_Y = 0.335
PORT_X = 0.405
CLAMPS = (-0.53, -0.26, 0.26, 0.53)


def panel(p, x0, x1, y0, y1, z, side):
    """A raised walnut panel in its recess, seen from -Z (side -1) or +Z (1), with a brass bead round it."""
    W.box(p, (x0, y0, z), (x1, y1, z - side * 0.03), WOOD, 0.004)
    m = 0.03
    W.box(p, (x0 + m, y0 + m, z + side * 0.012), (x1 - m, y1 - m, z - side * 0.01), WOOD, 0.011)
    zb = z + side * 0.004
    b = 0.012
    W.tube(p, [(x0 + b, y0 + b, zb), (x1 - b, y0 + b, zb), (x1 - b, y1 - b, zb), (x0 + b, y1 - b, zb), (x0 + b, y0 + b, zb)], 0.0055, BRASS, 6)


def body():
    p = W.Part("Body")
    # two iron-shod runners the box was dragged in on
    for sz in (-0.26, 0.26):
        W.box(p, (-HW - 0.03, 0.012, sz - 0.045), (HW + 0.03, 0.07, sz + 0.045), "lib_planks", 0.012)
        W.box(p, (-HW - 0.035, 0.0, sz - 0.05), (HW + 0.035, 0.014, sz + 0.05), IRON, 0.003)
    # the floor and a dark inner shell (hollow: the straw and the glow are seen when it is open)
    W.box(p, (-HW + 0.03, 0.065, -HD + 0.03), (HW - 0.03, 0.11, HD - 0.03), "lib_planks", 0.004)
    for s in (-1.0, 1.0):
        W.box(p, (-HW + 0.04, 0.1, s * (HD - 0.045)), (HW - 0.04, TOP - 0.01, s * (HD - 0.075)), DARK, 0.0)
        W.box(p, (s * (HW - 0.045), 0.1, -HD + 0.045), (s * (HW - 0.075), TOP - 0.01, HD - 0.045), DARK, 0.0)
    # iron rails round the foot and the mouth
    for (y0, y1) in ((0.07, 0.145), (0.53, TOP)):
        for s in (-1.0, 1.0):
            W.box(p, (-HW + 0.03, y0, s * (HD - 0.045)), (HW - 0.03, y1, s * (HD + 0.008)), IRON, 0.006)
            W.box(p, (s * (HW - 0.045), y0, -HD + 0.03), (s * (HW + 0.008), y1, HD - 0.03), IRON, 0.006)
    # round corner posts with brass caps
    for sx in (-1.0, 1.0):
        for sz in (-1.0, 1.0):
            c = (sx * (HW - 0.035), 0.0, sz * (HD - 0.035))
            W.lathe(p, [(0.05, 0.065), (0.05, 0.1), (0.043, 0.112), (0.043, 0.545), (0.05, 0.557), (0.05, 0.597)], IRON, c=c, segs=18)
            for (y0, y1) in ((0.108, 0.13), (0.527, 0.549)):
                W.lathe(p, [(0.044, y0), (0.054, y0 + 0.004), (0.054, y1 - 0.004), (0.044, y1)], BRASS, c=c, segs=18)
    # the front: a walnut panel either side of the lock plate, a porthole in each; the back: one long panel
    for s in (-1.0, 1.0):
        x0, x1 = sorted((s * 0.195, s * (HW - 0.075)))
        panel(p, x0, x1, 0.145, 0.53, -HD + 0.012, -1.0)
        W.torus(p, (s * PORT_X, DIAL_Y, -HD - 0.006), 0.088, 0.013, BRASS, axis="z", segs=28, rsegs=8)
        W.torus(p, (s * PORT_X, DIAL_Y, -HD - 0.002), 0.106, 0.006, IRON, axis="z", segs=28, rsegs=6)
        for k in range(8):
            a = math.tau * (k + 0.5) / 8.0
            W.dot(p, (s * PORT_X + math.cos(a) * 0.106, DIAL_Y + math.sin(a) * 0.106, -HD - 0.008), 0.0065, STEEL, 5)
    panel(p, -HW + 0.075, HW - 0.075, 0.145, 0.53, HD - 0.012, 1.0)
    # the ends: a panel and a drop ring on an iron rose
    for s in (-1.0, 1.0):
        x = s * (HW - 0.012)
        W.box(p, (x, 0.145, -HD + 0.075), (x - s * 0.03, 0.53, HD - 0.075), WOOD, 0.004)
        W.box(p, (x + s * 0.012, 0.175, -HD + 0.105), (x - s * 0.01, 0.5, HD - 0.105), WOOD, 0.011)
        W.lathe(p, [(0.0, 0.0), (0.05, 0.0), (0.046, 0.012), (0.02, 0.02), (0.0, 0.022)], IRON, c=(x + s * 0.008, 0.4, 0.0), rot=(0, 0, -90.0 * s), segs=16)
        W.torus(p, (x + s * 0.036, 0.335, 0.0), 0.066, 0.011, BRASS, rot=(0, 0, 90), segs=24, rsegs=8)
    # the lock plate: iron, stepped, a brass ring of marks for the dial to turn in
    W.box(p, (-0.195, 0.13, -HD - 0.006), (0.195, 0.545, -HD + 0.03), IRON, 0.008)
    W.torus(p, (0, DIAL_Y, -HD - 0.01), 0.163, 0.011, BRASS, axis="z", segs=40, rsegs=8)
    for k in range(24):
        a = math.tau * k / 24.0
        r = 0.151 if k % 6 else 0.147
        W.obox(p, (math.sin(a) * r, DIAL_Y + math.cos(a) * r, -HD - 0.009), (0.004 if k % 6 else 0.008, 0.012 if k % 6 else 0.02, 0.004), BRASS,
               (0, 0, -math.degrees(a)), 0.0)
    for sx in (-1.0, 1.0):
        for y in (0.158, 0.516):
            W.dot(p, (sx * 0.172, y, -HD - 0.008), 0.011, STEEL, 6)
    # rivets along the rails
    for y in (0.108, 0.565):
        for s in (-1.0, 1.0):
            n = 9
            for i in range(n):
                x = -0.56 + 1.12 * i / (n - 1)
                if y > 0.5 and s < 0 and min(abs(x - c) for c in CLAMPS) < 0.06:
                    continue
                W.dot(p, (x, y, s * (HD + 0.009)), 0.009, STEEL, 5)
        for s in (-1.0, 1.0):
            for z in (-0.17, 0.0, 0.17):
                W.dot(p, (s * (HW + 0.009), y, z), 0.009, STEEL, 5)
    # the clamps' pins
    for x in CLAMPS:
        for s in (-1.0, 1.0):
            W.box(p, (x + s * 0.028, 0.545, -HD - 0.005), (x + s * 0.038, 0.577, -HD - 0.045), IRON, 0.002)
        W.cyl(p, (x, 0.56, -HD - 0.032), 0.007, 0.09, STEEL, axis="x", segs=8)
    p.build()


# ------------------------------------------------------------------ the lid: a vault of staves between iron ribs

def vault(s, out=0.0):
    """The vault's outer line at s (0: the front lip, 1: the hinges) in the crate's frame: (y, z), `out` metres proud."""
    z = -HD - 0.02 + s * (2.0 * HD + 0.02)
    y = TOP + 0.052 + 0.048 * s + 0.105 * math.sin(math.pi * s)
    return (y + out, z)


def arc_band(p, x0, x1, s0, s1, out, thick, m, n=12, bevel=0.0):
    """A strip of the vault from s0 to s1, x0 to x1 wide, `thick` deep under its outer face."""
    top = [vault(s0 + (s1 - s0) * k / n, out) for k in range(n + 1)]
    low = [(y - thick, z) for (y, z) in top]
    pts = [(-z, y) for (y, z) in top] + [(-z, y) for (y, z) in reversed(low)]
    W.prism(p, pts, x0, x1, m, rot=(0, 90, 0), bevel=bevel)


def lid():
    p = W.Part("Lid", (0.0, TOP + 0.1, HD))
    # the iron frame it closes on
    y0, y1 = TOP + 0.002, TOP + 0.04
    zf = -HD - 0.02
    W.box(p, (-HW - 0.006, y0, zf), (HW + 0.006, y1, zf + 0.045), IRON, 0.006)
    W.box(p, (-HW - 0.006, y0, HD - 0.045), (HW + 0.006, y1, HD), IRON, 0.006)
    for s in (-1.0, 1.0):
        W.box(p, (s * (HW + 0.006), y0, zf), (s * (HW - 0.045), y1, HD), IRON, 0.006)
    # staves
    n = 7
    for i in range(n):
        a = i / n + 0.006
        b = (i + 1) / n - 0.006
        arc_band(p, -HW + 0.03, HW - 0.03, a, b, W.jit(i, 31, 0.002), 0.03, WOOD, 2, 0.004)
    # the ends, closed: a walnut lunette in an iron arch
    for s in (-1.0, 1.0):
        xs = sorted((s * (HW - 0.012), s * (HW - 0.045)))
        pts = [(-vault(k / 14.0, -0.006)[1], vault(k / 14.0, -0.006)[0]) for k in range(15)] + [(-HD, y0 + 0.02), (HD + 0.02, y0 + 0.02)]
        W.prism(p, pts, xs[0], xs[1], WOOD, rot=(0, 90, 0))
        xr = sorted((s * (HW + 0.006), s * (HW - 0.06)))
        arc_band(p, xr[0], xr[1], 0.0, 1.0, 0.012, 0.03, IRON, 14, 0.003)
    # ribs, riveted
    for x in (-0.395, 0.395):
        arc_band(p, x - 0.028, x + 0.028, 0.0, 1.0, 0.013, 0.02, IRON, 14, 0.003)
    for x in (-HW + 0.027, -0.395, 0.395, HW - 0.027):
        for s in (0.1, 0.26, 0.42, 0.58, 0.74, 0.9):
            (y, z) = vault(s, 0.014)
            W.dot(p, (x, y, z), 0.0095, STEEL, 5)
    # a brass bead along the lip and the crown
    (y, z) = vault(0.0, 0.0)
    W.tube(p, [(-HW - 0.002, y - 0.006, z - 0.004), (HW + 0.002, y - 0.006, z - 0.004)], 0.009, BRASS, 8)
    (y, z) = vault(0.5, 0.004)
    W.tube(p, [(-0.367, y, z), (0.367, y, z)], 0.007, BRASS, 8)
    # the house's tally on the crown, in brass (the mark every machine's Scrip slot carries)
    (y, z) = vault(0.24, 0.004)
    tilt = math.degrees(math.atan2(vault(0.27)[0] - vault(0.21)[0], vault(0.27)[1] - vault(0.21)[1]))
    W.obox(p, (0.0, y, z), (0.3, 0.008, 0.13), BRASS, (-tilt, 0, 0), 0.003)
    for dx in (-0.03, 0.03):
        W.obox(p, (dx, y + 0.006, z), (0.014, 0.006, 0.098), DARK, (-tilt, 0, 0), 0.0)
    for dz in (-0.02, 0.02):
        W.obox(p, (0.0, y + 0.006 + dz * math.tan(math.radians(tilt)), z + dz), (0.13, 0.006, 0.012), DARK, (-tilt, 0, 0), 0.0)
    # hinges
    for hx in (-0.5, 0.0, 0.5):
        W.cyl(p, (hx, TOP + 0.1, HD), 0.022, 0.14, IRON, axis="x", segs=12)
        for s in (-1.0, 1.0):
            W.cyl(p, (hx + s * 0.074, TOP + 0.1, HD), 0.014, 0.012, BRASS, axis="x", segs=10)
    # the lining the player sees when it stands open: dark, with Nachtglas grown through it from the lock
    yl = y0 + 0.022
    W.box(p, (-HW + 0.05, yl, zf + 0.05), (HW - 0.05, yl + 0.006, HD - 0.05), DARK, 0.0)
    for (a, b, k) in [((-0.06, -0.27), (-0.56, 0.17), 9), ((0.06, -0.27), (0.55, 0.13), 9), ((-0.27, -0.09), (-0.56, -0.22), 4), ((0.26, -0.11), (0.6, -0.2), 4),
                      ((0.0, -0.27), (0.03, 0.2), 6), ((0.02, -0.04), (0.24, 0.2), 4), ((-0.01, 0.02), (-0.2, 0.22), 4)]:
        pts = []
        for i in range(k + 1):
            t = i / float(k)
            x = a[0] + (b[0] - a[0]) * t + (W.jit(i, k + 3, 0.03) if 0 < i < k else 0.0)
            z = a[1] + (b[1] - a[1]) * t + (W.jit(i + 3, k, 0.03) if 0 < i < k else 0.0)
            pts.append((x, yl - 0.002, z))
        W.tube(p, pts, 0.007, "mats_nachtglas_vein@local", 5)
    p.build()


def dial():
    c = (0.0, DIAL_Y, -HD - 0.012)
    p = W.Part("Dial", c)
    face = (-90, 0, 0)   # a lathe standing out of the plate, toward the player
    W.lathe(p, [(0.0, 0.0), (0.138, 0.0), (0.142, 0.006), (0.142, 0.02), (0.132, 0.028), (0.1, 0.03), (0.094, 0.024), (0.058, 0.024), (0.055, 0.036), (0.0, 0.036)],
            BRASS, c=c, rot=face, segs=40)
    # knurled rim, the marks, and three arms to turn it by
    for k in range(36):
        a = math.tau * k / 36.0
        W.obox(p, (math.sin(a) * 0.142, DIAL_Y + math.cos(a) * 0.142, c[2] - 0.011), (0.008, 0.008, 0.018), BRASS, (0, 0, -math.degrees(a)), 0.0)
    for k in range(12):
        a = math.tau * k / 12.0
        W.obox(p, (math.sin(a) * 0.117, DIAL_Y + math.cos(a) * 0.117, c[2] - 0.03), (0.005, 0.02, 0.004), DARK, (0, 0, -math.degrees(a)), 0.0)
    for k in range(3):
        a = math.tau * k / 3.0
        d = (math.sin(a), math.cos(a))
        W.strut(p, (d[0] * 0.05, DIAL_Y + d[1] * 0.05, c[2] - 0.038), (d[0] * 0.118, DIAL_Y + d[1] * 0.118, c[2] - 0.05), 0.016, STEEL, True, 8)
        W.sphere(p, (d[0] * 0.122, DIAL_Y + d[1] * 0.122, c[2] - 0.051), 0.032, BRASS, 12, 8)
    W.torus(p, (0, DIAL_Y, c[2] - 0.036), 0.05, 0.008, IRON, axis="z", segs=24, rsegs=6)
    p.build()


def eyes():
    p = W.Part("Eyes")
    for s in (-1.0, 1.0):
        W.lathe(p, [(0.0, 0.016), (0.045, 0.012), (0.082, 0.0)], W.glass("7a3cff"), c=(s * PORT_X, DIAL_Y, -HD - 0.001), rot=(-90, 0, 0), segs=24, cap_lo=False, cap_hi=False)
    W.sphere(p, (0, DIAL_Y, -HD - 0.046), (0.084, 0.084, 0.05), W.glass("7a3cff"), 20, 12)
    p.build()


def clamp(i, x):
    piv = (x, 0.56, -HD - 0.032)
    p = W.Part("Clamp%d" % (i + 1), piv)
    W.cyl(p, piv, 0.015, 0.052, BRASS, axis="x", segs=14)
    W.box(p, (x - 0.02, 0.56, -HD - 0.04), (x + 0.02, 0.672, -HD - 0.027), BRASS, 0.004)
    W.box(p, (x - 0.02, 0.66, -HD - 0.04), (x + 0.02, 0.675, -HD + 0.022), BRASS, 0.004)
    W.tube(p, [(x, 0.56, -HD - 0.034), (x, 0.52, -HD - 0.05), (x, 0.478, -HD - 0.056)], 0.0075, STEEL, 8)
    W.sphere(p, (x, 0.47, -HD - 0.057), 0.028, BRASS, 12, 8)
    p.build()


def cradle():
    p = W.Part("Cradle", (0.0, 0.3, 0.0))
    W.torus(p, (0, 0.3, 0), 0.17, 0.011, BRASS, segs=36, rsegs=8)
    W.torus(p, (0, 0.3, 0), 0.1, 0.006, STEEL, segs=28, rsegs=6)
    for k in range(4):
        a = math.tau * (k + 0.5) / 4.0
        d = (math.cos(a), math.sin(a))
        W.strut(p, (d[0] * 0.03, 0.285, d[1] * 0.03), (d[0] * 0.17, 0.3, d[1] * 0.17), 0.012, BRASS, True, 6)
        W.tube(p, [(d[0] * 0.17, 0.3, d[1] * 0.17), (d[0] * 0.185, 0.335, d[1] * 0.185), (d[0] * 0.172, 0.365, d[1] * 0.172)], 0.007, BRASS, 6)
    for (r, y0, y1) in ((0.03, 0.18, 0.285), (0.022, -0.02, 0.18)):
        W.cyl(p, (0, (y0 + y1) * 0.5, 0), r, y1 - y0, STEEL, segs=14)
    p.build()


def spot():
    p = W.Part("Spot")
    w, d = HW + 0.06, HD + 0.06
    for (a, b) in [((-w, -d), (w, -d + 0.02)), ((-w, d - 0.02), (w, d)), ((-w, -d), (-w + 0.02, d)), ((w - 0.02, -d), (w, d))]:
        W.box(p, (a[0], 0.002, a[1]), (b[0], 0.006, b[1]), "chalk", 0.0)
    for r in (45, -45):
        W.obox(p, (0, 0.004, -d - 0.08), (0.09, 0.004, 0.012), "chalk", (0, r, 0), 0.0)
    sx, sz = -(HW + 0.14), -0.1
    W.cyl(p, (sx, 0.04, sz), 0.07, 0.08, "lib_iron", r2=0.02, segs=10)
    W.strut(p, (sx, 0.0, sz), (sx, 1.38, sz), 0.03, "lib_iron", True, 6)
    W.tube(p, [(sx, 1.38, sz), (sx + 0.07, 1.42, sz), (sx + 0.13, 1.37, sz), (sx + 0.14, 1.3, sz)], 0.014, "lib_iron", 6)
    lc = (sx + 0.14, 1.09, sz)
    W.torus(p, (lc[0], lc[1] + 0.19, lc[2]), 0.035, 0.007, "lib_iron", axis="z", segs=10, rsegs=4)
    W.cyl(p, (lc[0], lc[1] + 0.14, lc[2]), 0.05, 0.03, "lib_iron", segs=12)
    W.cyl(p, (lc[0], lc[1] + 0.12, lc[2]), 0.07, 0.05, "lib_iron", r2=0.035, segs=12)
    W.cyl(p, (lc[0], lc[1] - 0.11, lc[2]), 0.055, 0.04, "lib_iron", segs=12)
    for k in range(4):
        a = math.tau * k / 4.0 + math.pi / 4.0
        W.strut(p, (lc[0] + math.cos(a) * 0.052, lc[1] - 0.09, lc[2] + math.sin(a) * 0.052),
                (lc[0] + math.cos(a) * 0.052, lc[1] + 0.1, lc[2] + math.sin(a) * 0.052), 0.008, "lib_iron", True, 4)
    p.build()


if __name__ == "__main__":
    W.reset()
    body()
    lid()
    dial()
    eyes()
    for (i, x) in enumerate(CLAMPS):
        clamp(i, x)
    cradle()
    spot()
    W.export("requisition_crate", "The Lost Requisition Crate", "the mystery box: an iron-bound walnut strongbox, its vaulted lid, dial, clamps and cradle, the spot's chalk and lantern stake",
             "requisition_crate.py")

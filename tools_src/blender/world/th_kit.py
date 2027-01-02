"""Shared pieces of the Hollow Theater's architecture (T-639): walls with openings, mouldings swept round a path,
coffered and domed ceilings, stairs, balustrades, rubble. Used by theater_house.py; built on wo_lib.

Everything is written in Godot's frame, x from the house's axis (the node stands at world x -40), y and z in world
metres. A Room is one visible part per piece of the building plus one collision part: `Col_<room>`, plain boxes and
ramps, never seen, which HollowTheater turns into the static shape and the walk mesh is baked from.
"""
import math
import os
import random
import sys

import bmesh
from mathutils import Matrix, Vector

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import wo_lib as W  # noqa: E402

GILT = "lib_th_gilt"
DAMASK = "lib_th_damask"
MARBLE = "lib_th_marble"
CARPET = "lib_th_carpet"
VELVET = "lib_th_velvet"
FRESCO = "lib_th_fresco"
OAK = "lib_furniture"
BOARDS = "lib_floorboards"
PLANKS = "lib_planks"
IRON = "lib_iron"
BRICK = "lib_brick_cellar"
STONE = "lib_cellar_stone"
PLASTER = "lib_plaster_worn"
DIRT = "lib_dirt"
ROCK = "lib_rock"
CANVAS = "lib_canvas"
BRASS = "mats_brass"
DARK = "mats_char"
STEEL = "mats_steel"
GLASS = "glass_9fb2ac"
T = 0.4
rng = random.Random(1926)


class Room:
    def __init__(self, name):
        self.name = name
        self.parts = {}
        self.col = W.Part("Col_" + name)
        self.occ = W.Part("Occ_" + name)

    def __getitem__(self, piece):
        if piece not in self.parts:
            self.parts[piece] = W.Part(self.name + "_" + piece)
        return self.parts[piece]

    def build(self):
        n = 0
        for p in self.parts.values():
            n += p.tris()
            p.build(uv_seed=self.name)
        self.col.build()
        if self.occ.tris():
            self.occ.build()
        print("[theater] %-10s %7d tris" % (self.name, n))
        return n


def solid(r, a, b):
    W.box(r.col, a, b, "col", 0.0)


def block(r, piece, a, b, m, bevel=0.01, col=True):
    W.box(r[piece], a, b, m, bevel)
    if col:
        solid(r, a, b)


def quad(part, pts, m, flip=False):
    """One flat polygon (counter-clockwise seen from its front)."""
    tmp = bmesh.new()
    vs = [tmp.verts.new(p) for p in pts]
    tmp.faces.new(vs[::-1] if flip else vs)
    tmp.normal_update()
    part.add(tmp, m, False)


def picture(part, axis, c, side, a0, a1, y0, y1, m):
    """A canvas or a bill on a wall at c, `side` the way it faces: its texture covers it exactly once."""
    lo, hi = min(a0, a1), max(a0, a1)
    left = lo if (side > 0) == (axis == "x") else hi      # the viewer's left
    right = hi if left == lo else lo
    pts = [at(axis, c, left, y0), at(axis, c, right, y0), at(axis, c, right, y1), at(axis, c, left, y1)]
    quad(part, pts, m)
    o = Vector(pts[0])
    part.pics.setdefault(m, []).append((o, (Vector(pts[1]) - o).normalized(), Vector((0, 1, 0)), hi - lo, y1 - y0))


def surf(part, fn, nu, nv, m, flip=False, smooth=True, skip=None, closed_u=False):
    """A patch: fn(u, v) -> point for u, v in 0..1. skip(u, v) leaves a cell out (a hole)."""
    tmp = bmesh.new()
    cols = nu if closed_u else nu + 1
    g = [[tmp.verts.new(fn(i / nu, j / nv)) for j in range(nv + 1)] for i in range(cols)]
    for i in range(nu):
        for j in range(nv):
            if skip and skip((i + 0.5) / nu, (j + 0.5) / nv):
                continue
            f = [g[i][j], g[(i + 1) % cols][j], g[(i + 1) % cols][j + 1], g[i][j + 1]]
            if len({tuple(round(c, 5) for c in v.co) for v in f}) < 3:
                continue
            try:
                tmp.faces.new(f[::-1] if flip else f)
            except ValueError:
                pass
    bmesh.ops.remove_doubles(tmp, verts=tmp.verts, dist=0.0004)
    loose = [v for v in tmp.verts if not v.link_faces]
    bmesh.ops.delete(tmp, geom=loose, context="VERTS")
    tmp.normal_update()
    part.add(tmp, m, smooth)


def sweep(part, prof, path, m, closed=False, smooth=False, side=1.0):
    """A moulding: prof [(out, up)] carried along a horizontal path of (x, y, z); `out` is to the path's left times side."""
    P = [Vector(p) for p in path]
    n = len(P)
    tmp = bmesh.new()
    rows = []
    for i, p in enumerate(P):
        a = P[i - 1] if (i > 0 or closed) else None
        b = P[(i + 1) % n] if (i < n - 1 or closed) else None
        d1 = (p - a) if a is not None else (b - p)
        d2 = (b - p) if b is not None else (p - a)
        d1.y = d2.y = 0.0
        d1.normalize(); d2.normalize()
        n1 = Vector((d1.z, 0, -d1.x)); n2 = Vector((d2.z, 0, -d2.x))
        nn = n1 + n2
        nn = nn.normalized() if nn.length > 1e-5 else n1
        k = 1.0 / max(0.35, nn.dot(n1))
        rows.append([tmp.verts.new(p + nn * (o * k * side) + Vector((0, u, 0))) for o, u in prof])
    for i in range(n if closed else n - 1):
        for j in range(len(prof) - 1):
            f = [rows[i][j], rows[i][j + 1], rows[(i + 1) % n][j + 1], rows[(i + 1) % n][j]]
            tmp.faces.new(f if side > 0 else f[::-1])
    tmp.normal_update()
    part.add(tmp, m, smooth)


def at(axis, c, a, y):
    """A point of a wall: axis 'x' runs along x at z = c, axis 'z' along z at x = c."""
    return (a, y, c) if axis == "x" else (c, y, a)


def wbox(part, axis, c, d0, d1, a0, a1, y0, y1, m, bevel=0.006):
    """A box on a wall: d0..d1 out from the plane c, a0..a1 along it."""
    if axis == "x":
        W.box(part, (a0, y0, c + d0), (a1, y1, c + d1), m, bevel)
    else:
        W.box(part, (c + d0, y0, a0), (c + d1, y1, a1), m, bevel)


def rects(a0, a1, y0, y1, holes):
    """The wall's solid rectangles round its holes (h0, h1, bottom, top)."""
    cuts = sorted({a0, a1} | {min(max(h, a0), a1) for o in holes for h in o[:2]})
    out = []
    for p, q in zip(cuts, cuts[1:]):
        if q - p < 1e-4:
            continue
        mid = (p + q) / 2
        spans = sorted((max(o[2], y0), min(o[3], y1)) for o in holes if o[0] < mid < o[1])
        y = y0
        for lo, hi in spans:
            if lo > y + 1e-4:
                out.append((p, q, y, lo))
            y = max(y, hi)
        if y < y1 - 1e-4:
            out.append((p, q, y, y1))
    # join neighbours of one height
    merged = []
    for r in out:
        for k in merged:
            if abs(k[1] - r[0]) < 1e-4 and abs(k[2] - r[2]) < 1e-4 and abs(k[3] - r[3]) < 1e-4:
                k[1] = r[1]
                break
        else:
            merged.append(list(r))
    return merged


def wall(r, axis, c, a0, a1, y0, y1, holes=(), neg=None, pos=None, piece="Walls", t=T, col=True):
    """A wall with openings. neg / pos: the material of the face toward - and + (None: not drawn)."""
    for p, q, lo, hi in rects(a0, a1, y0, y1, holes):
        if neg:
            wbox(r[piece], axis, c, -t / 2, 0.0, p, q, lo, hi, neg, 0.0)
        if pos:
            wbox(r[piece], axis, c, 0.0, t / 2, p, q, lo, hi, pos, 0.0)
        if col and q - p > 1.9 and hi - lo > 1.9:
            e = 0.03
            quad(r.occ, [at(axis, c, p + e, lo), at(axis, c, q - e, lo), at(axis, c, q - e, hi - e), at(axis, c, p + e, hi - e)], "col")
        if col:
            if axis == "x":
                solid(r, (p, lo, c - t / 2), (q, hi, c + t / 2))
            else:
                solid(r, (c - t / 2, lo, p), (c + t / 2, hi, q))


CORNICE = [(0.0, -0.62), (0.05, -0.62), (0.05, -0.54), (0.09, -0.50), (0.09, -0.34), (0.16, -0.28), (0.20, -0.20), (0.33, -0.16), (0.36, -0.07), (0.44, -0.03), (0.44, 0.0)]
RAIL = [(0.0, -0.05), (0.05, -0.05), (0.075, -0.02), (0.075, 0.02), (0.05, 0.05), (0.0, 0.05)]
SKIRT = [(0.0, 0.0), (0.06, 0.0), (0.06, 0.20), (0.045, 0.24), (0.02, 0.27), (0.0, 0.27)]


def runs(a0, a1, holes, y, pad=0.0):
    """The stretches of a wall at height y that no hole cuts."""
    cut = sorted((o[0] - pad, o[1] + pad) for o in holes if o[2] <= y + 1e-3 < o[3] + pad)
    out, a = [], a0
    for lo, hi in cut:
        if lo > a + 0.05:
            out.append((a, lo))
        a = max(a, hi)
    if a < a1 - 0.05:
        out.append((a, a1))
    return out


def moulding(part, prof, axis, c, side, a0, a1, y, m):
    """A straight moulding on the face of a wall (side -1 or +1: which way it faces)."""
    p, q = at(axis, c, a0, y), at(axis, c, a1, y)
    d = Vector(q) - Vector(p)
    left = Vector((d.z, 0, -d.x)).normalized()
    want = Vector((0, 0, side)) if axis == "x" else Vector((side, 0, 0))
    sweep(part, prof, [p, q], m, side=1.0 if left.dot(want) > 0 else -1.0)


def dado(r, axis, c, side, a0, a1, y0, holes=(), h=1.15, m=OAK, piece="Trim", step=1.05, rail=GILT):
    """Skirting, raised panels and a rail along a wall's face."""
    p = r[piece]
    f = c + side * T / 2
    for lo, hi in runs(a0, a1, holes, y0 + 0.5, 0.2):
        moulding(p, SKIRT, axis, f, side, lo, hi, y0, m)
        wbox(p, axis, f, 0.0, side * 0.025, lo, hi, y0 + 0.2, y0 + h, m, 0.0)
        n = max(1, round((hi - lo) / step))
        w = (hi - lo) / n
        for i in range(n):
            if (i * 7 + int(abs(c) * 3)) % 11 == 5:
                continue   # a panel gone: the board behind shows
            a = lo + i * w
            wbox(p, axis, f, side * 0.02, side * 0.05, a + 0.10, a + w - 0.10, y0 + 0.36, y0 + h - 0.12, m, 0.018)
        moulding(p, RAIL, axis, f, side, lo, hi, y0 + h, rail)


def crown(r, axis, c, side, a0, a1, y, m=GILT, piece="Trim", dentils=True, prof=CORNICE):
    """A cornice under a ceiling at y, with its dentil course."""
    f = c + side * T / 2
    moulding(r[piece], prof, axis, f, side, a0, a1, y, m)
    if dentils:
        n = int((a1 - a0) / 0.22)
        for i in range(n):
            if (i * 13 + int(abs(a0 * 5))) % 17 == 3:
                continue
            a = a0 + (i + 0.5) * (a1 - a0) / n
            wbox(r[piece], axis, f, side * 0.09, side * 0.16, a - 0.05, a + 0.05, y - 0.46, y - 0.35, m, 0.0)


def casing(r, axis, c, side, h0, h1, y0, y1, m=OAK, w=0.2, piece="Trim", key=True):
    """An architrave round an opening, with plinth blocks and a keystone."""
    p = r[piece]
    f = c + side * T / 2
    for a, b in ((h0 - w, h0), (h1, h1 + w)):
        wbox(p, axis, f, 0.0, side * 0.07, a, b, y0 + 0.3, y1 + w, m, 0.012)
        wbox(p, axis, f, 0.0, side * 0.10, a - 0.02, b + 0.02, y0, y0 + 0.32, m, 0.012)
        mid = (a + b) / 2
        wbox(p, axis, f, side * 0.06, side * 0.095, mid - 0.035, mid + 0.035, y0 + 0.36, y1 + w * 0.5, m, 0.012)
    wbox(p, axis, f, 0.0, side * 0.08, h0 - w, h1 + w, y1, y1 + w, m, 0.012)
    wbox(p, axis, f, 0.0, side * 0.15, h0 - w - 0.07, h1 + w + 0.07, y1 + w, y1 + w + 0.09, m, 0.015)
    if key:
        mid = (h0 + h1) / 2
        wbox(p, axis, f, 0.0, side * 0.13, mid - 0.12, mid + 0.12, y1 - 0.04, y1 + w + 0.12, GILT, 0.02)
    # the reveal inside the opening
    for a, b in ((h0, h0 + 0.03), (h1 - 0.03, h1)):
        wbox(p, axis, c, -T / 2, T / 2, a, b, y0, y1, m, 0.0)
    wbox(p, axis, c, -T / 2, T / 2, h0, h1, y1 - 0.03, y1, m, 0.0)


def pilaster(r, axis, c, side, a, y0, y1, w=0.62, d=0.16, m=PLASTER, piece="Trim", flutes=5):
    p = r[piece]
    f = c + side * T / 2
    wbox(p, axis, f, 0.0, side * (d + 0.06), a - w / 2 - 0.06, a + w / 2 + 0.06, y0, y0 + 0.42, MARBLE, 0.02)
    wbox(p, axis, f, 0.0, side * (d + 0.03), a - w / 2 - 0.03, a + w / 2 + 0.03, y0 + 0.42, y0 + 0.56, GILT, 0.02)
    wbox(p, axis, f, 0.0, side * d, a - w / 2, a + w / 2, y0 + 0.5, y1 - 0.5, m, 0.02)
    for i in range(flutes):
        u = a - w / 2 + w * (i + 0.5) / flutes
        wbox(p, axis, f, side * (d - 0.01), side * (d + 0.022), u - w * 0.28 / flutes, u + w * 0.28 / flutes, y0 + 0.75, y1 - 0.78, m, 0.012)
    wbox(p, axis, f, 0.0, side * (d + 0.03), a - w / 2 - 0.02, a + w / 2 + 0.02, y1 - 0.66, y1 - 0.58, GILT, 0.02)
    # a leafed capital: two tiers of curled tongues and an abacus
    for tier, (yy, out) in enumerate(((y1 - 0.56, 0.05), (y1 - 0.38, 0.10))):
        n = 4 - tier
        for i in range(n):
            u = a - w / 2 + w * (i + 0.5) / n
            c0 = at(axis, f + side * (d + out * 0.5), u, yy + 0.10)
            W.sphere(p, c0, (w / n * 0.9, 0.22, 0.10) if axis == "x" else (0.10, 0.22, w / n * 0.9), GILT, 8, 5)
    wbox(p, axis, f, 0.0, side * (d + 0.13), a - w / 2 - 0.11, a + w / 2 + 0.11, y1 - 0.2, y1 - 0.1, GILT, 0.02)
    wbox(p, axis, f, 0.0, side * (d + 0.17), a - w / 2 - 0.15, a + w / 2 + 0.15, y1 - 0.1, y1, GILT, 0.02)


def column(r, x, z, y0, y1, rad=0.34, m=MARBLE, piece="Columns", col=True):
    p = r[piece]
    W.box(p, (x - rad * 1.5, y0, z - rad * 1.5), (x + rad * 1.5, y0 + 0.3, z + rad * 1.5), m, 0.02)
    W.lathe(p, [(rad * 1.42, 0.3), (rad * 1.46, 0.36), (rad * 1.40, 0.43), (rad * 1.15, 0.46), (rad * 1.15, 0.52), (rad * 1.25, 0.56), (rad * 1.1, 0.62)], GILT, (x, y0, z), 20)
    h = y1 - y0
    W.lathe(p, [(rad, 0.6), (rad * 1.015, h * 0.35), (rad * 0.9, h - 0.72)], m, (x, y0, z), 20, cap_lo=False, cap_hi=False)
    W.lathe(p, [(rad * 0.98, h - 0.74), (rad * 1.02, h - 0.68), (rad * 0.92, h - 0.64), (rad * 1.05, h - 0.4), (rad * 1.45, h - 0.22)], GILT, (x, y0, z), 20)
    for i in range(8):
        a = math.tau * i / 8
        for yy, k in ((h - 0.52, 1.02), (h - 0.34, 1.22)):
            b = a + (0.39 if k > 1.1 else 0)
            W.sphere(p, (x + math.cos(b) * rad * k, y0 + yy, z + math.sin(b) * rad * k), (0.17, 0.25, 0.17), GILT, 7, 5)
    W.box(p, (x - rad * 1.55, y1 - 0.22, z - rad * 1.55), (x + rad * 1.55, y1, z + rad * 1.55), GILT, 0.025)
    if col:
        solid(r, (x - rad * 1.2, y0, z - rad * 1.2), (x + rad * 1.2, y1, z + rad * 1.2))


def ramp(r, a, b, width, thick=0.5, floor=None):
    """The smooth shape under a flight: from a to b (centre line), `width` across; down to `floor` when it is closed."""
    a, b = Vector(a), Vector(b)
    d = b - a
    s = Vector((d.z, 0, -d.x)).normalized() * (width / 2)
    tmp = bmesh.new()
    top = [a - s, a + s, b + s, b - s]
    low = [p - Vector((0, thick, 0)) for p in top] if floor is None else [Vector((p.x, min(floor, p.y - 0.05) - 0.05, p.z)) for p in top]
    vs = [tmp.verts.new(p) for p in top] + [tmp.verts.new(p) for p in low]
    for f in ((0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)):
        tmp.faces.new([vs[i] for i in f])
    bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
    r.col.add(tmp, "col")


def flight(r, a, b, width, n, m=MARBLE, riser=None, runner=None, piece="Stair", under=True, nose=0.03, rw=0.66, base=None, col=True):
    """A flight of n steps from a (the floor in front of the first riser) up to b (the edge of the upper floor).
    under: closed to the ground (`base` y, else a's); otherwise thick treads only."""
    a, b = Vector(a), Vector(b)
    d = b - a
    rise = d.y / n
    flat = Vector((d.x, 0, d.z))
    run = flat.length / n
    f = flat.normalized()
    s = Vector((f.z, 0, -f.x))
    yaw = math.degrees(math.atan2(f.x, f.z))
    lo = base if base is not None else a.y
    p = r[piece]
    for i in range(n):
        top = a.y + rise * (i + 1)
        c = a + f * (run * (i + 0.5))
        bottom = lo if under else top - rise - 0.02
        W.obox(p, (c.x, (top - 0.05 + bottom) / 2, c.z), (width, top - 0.05 - bottom, run), riser or m, (0, yaw, 0), 0.0)
        W.obox(p, (c.x - f.x * nose / 2, top - 0.025, c.z - f.z * nose / 2), (width + 0.04, 0.05, run + nose), m, (0, yaw, 0), 0.012)
        if runner:
            W.obox(p, (c.x - f.x * nose / 2, top + 0.005, c.z - f.z * nose / 2), (width * rw, 0.016, run + nose + 0.012), runner, (0, yaw, 0), 0.0)
            cr = a + f * (run * i - nose - 0.004)
            W.obox(p, (cr.x, top - rise / 2, cr.z), (width * rw, rise, 0.014), runner, (0, yaw, 0), 0.0)
            for q in (-1, 1):
                e = cr + s * (q * width * rw * 0.52)
                W.dot(p, (e.x, top - rise + 0.02, e.z), 0.022, BRASS, 5)
    if col:
        ramp(r, a, b, width, floor=lo if under else None)


def balusters(r, a, b, h=0.95, m=GILT, rail=OAK, piece="Stair", step=0.3, posts=True, col=True, fat=0.05, skip=()):
    """Turned balusters with a handrail from a to b (the floor line; it may slope)."""
    a, b = Vector(a), Vector(b)
    d = b - a
    ln = Vector((d.x, 0, d.z)).length
    n = max(2, int(ln / step))
    p = r[piece]
    for i in range(n + 1):
        t = i / n
        if any(lo < t < hi for lo, hi in skip):
            continue
        q = a + d * t
        if posts and i in (0, n):
            W.box(p, (q.x - 0.09, q.y, q.z - 0.09), (q.x + 0.09, q.y + h + 0.1, q.z + 0.09), rail, 0.02)
            W.sphere(p, (q.x, q.y + h + 0.2, q.z), (0.2, 0.22, 0.2), GILT, 12, 8)
        elif i % 9 != 7:
            W.lathe(p, [(fat, 0.0), (fat, 0.07), (fat * 0.5, 0.11), (fat * 1.05, 0.28), (fat * 0.95, 0.40), (fat * 0.42, 0.62), (fat * 0.42, h - 0.16), (fat * 0.9, h - 0.12), (fat * 0.9, h - 0.06)], m, (q.x, q.y, q.z), 8)
    whole = [(0.0, 1.0)]
    for lo, hi in skip:
        whole = [x for s0, s1 in whole for x in ((s0, min(s1, lo)), (max(s0, hi), s1)) if x[1] > x[0]]
    for s0, s1 in whole:
        u, v = a + d * s0, a + d * s1
        W.strut(p, u + Vector((0, h, 0)), v + Vector((0, h, 0)), 0.11, rail, False)
        W.strut(p, u + Vector((0, 0.03, 0)), v + Vector((0, 0.03, 0)), 0.09, rail, False)
        if col:
            s = Vector((d.z, 0, -d.x)).normalized() * 0.06
            tmp = bmesh.new()
            vs = [tmp.verts.new(x + Vector((0, y, 0))) for y in (0.0, h + 0.05) for x in (u - s, u + s, v + s, v - s)]
            for fc in ((3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)):
                tmp.faces.new([vs[i] for i in fc])
            bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
            r.col.add(tmp, "col")


def rubble(r, c, rad, h, n, mats, piece="Rubble", big=0.5, col=True, timber=3):
    """A heap: broken lumps, thickest in the middle, a few splintered joists, and a low hump to walk over or round."""
    p = r[piece]
    for i in range(n):
        a = rng.uniform(0, math.tau)
        k = rng.random() ** 0.7
        s = big * rng.uniform(0.28, 1.0) * (1.05 - 0.55 * k)
        y = h * (1 - k) ** 1.2 * rng.uniform(0.35, 1.0)
        W.obox(p, (c[0] + math.cos(a) * rad * k, c[1] + y + s * 0.12, c[2] + math.sin(a) * rad * k),
               (s, s * rng.uniform(0.35, 0.75), s * rng.uniform(0.6, 1.1)), mats[i % len(mats)],
               (rng.uniform(-35, 35), rng.uniform(0, 360), rng.uniform(-35, 35)), 0.03 * s)
    for i in range(timber):
        a = rng.uniform(0, math.tau)
        q = Vector((c[0] + math.cos(a) * rad * 0.5, c[1] + h * 0.4, c[2] + math.sin(a) * rad * 0.5))
        e = q + Vector((math.cos(a + 2) * rad * 0.9, rng.uniform(0.3, 1.0) * h + 0.5, math.sin(a + 2) * rad * 0.9))
        W.strut(p, q, e, 0.15, PLANKS, False)
    if col:
        tmp = bmesh.new()
        seg = 10
        lo = [tmp.verts.new((c[0] + math.cos(math.tau * i / seg) * rad * 0.95, c[1], c[2] + math.sin(math.tau * i / seg) * rad * 0.95)) for i in range(seg)]
        hi = [tmp.verts.new((c[0] + math.cos(math.tau * i / seg) * rad * 0.35, c[1] + h * 0.8, c[2] + math.sin(math.tau * i / seg) * rad * 0.35)) for i in range(seg)]
        tmp.faces.new(hi)
        for i in range(seg):
            j = (i + 1) % seg
            tmp.faces.new((lo[i], lo[j], hi[j], hi[i]))
        bmesh.ops.recalc_face_normals(tmp, faces=tmp.faces)
        r.col.add(tmp, "col")


def coffers(r, x0, x1, z0, z1, y, nx, nz, m=FRESCO, rib=GILT, piece="Ceiling", d=0.22, gone=()):
    """A flat ceiling in ribbed panels, each with a boss."""
    p = r[piece]
    quad(p, [(x0, y, z0), (x1, y, z0), (x1, y, z1), (x0, y, z1)], m)
    wx, wz = (x1 - x0) / nx, (z1 - z0) / nz
    for i in range(nx + 1):
        x = x0 + i * wx
        W.box(p, (x - 0.11, y - d, z0), (x + 0.11, y, z1), rib, 0.03)
    for j in range(nz + 1):
        z = z0 + j * wz
        W.box(p, (x0, y - d * 0.92, z - 0.11), (x1, y, z + 0.11), rib, 0.03)
    for i in range(nx):
        for j in range(nz):
            if (i, j) in gone:
                continue
            cx, cz = x0 + (i + 0.5) * wx, z0 + (j + 0.5) * wz
            sweep(p, [(0.0, -0.10), (0.07, -0.10), (0.10, -0.05), (0.16, 0.0)], [(cx - wx / 2 + 0.11, y, cz - wz / 2 + 0.11), (cx + wx / 2 - 0.11, y, cz - wz / 2 + 0.11),
                  (cx + wx / 2 - 0.11, y, cz + wz / 2 - 0.11), (cx - wx / 2 + 0.11, y, cz + wz / 2 - 0.11)], rib, closed=True, side=-1.0)
            W.lathe(p, [(0.0, -0.17), (0.07, -0.15), (0.13, -0.08), (0.24, -0.05), (0.30, 0.0)], rib, (cx, y, cz), 14)


def chandelier(part, c, rad, arms, drop, tiers=2, m=BRASS, tilt=None, lost=(), bulbs=None):
    """A crystal chandelier hanging `drop` under c: stem, rings, arms with candle cups, and strings of drops."""
    x, y, z = c
    W.tube(part, [(x, y, z), (x, y - drop, z)], 0.025, IRON, 6)
    W.lathe(part, [(0.0, 0.0), (0.16, -0.02), (0.2, -0.09), (0.05, -0.16)], m, (x, y, z), 14)
    by = y - drop
    W.lathe(part, [(0.03, 0.5), (0.10, 0.42), (0.06, 0.3), (0.17, 0.12), (0.20, 0.0), (0.12, -0.16), (0.05, -0.26), (0.09, -0.34), (0.0, -0.42)], m, (x, by, z), 16)
    for t in range(tiers):
        R = rad * (1.0 - 0.38 * t)
        ty = by + 0.05 + 0.55 * t
        n = arms - 4 * t
        W.torus(part, (x, ty - 0.02, z), R * 0.72, 0.022, m, "y", segs=32, rsegs=6)
        for i in range(n):
            a = math.tau * i / n + 0.2 * t
            dx, dz = math.cos(a), math.sin(a)
            if (t, i) in lost:
                continue
            W.tube(part, [(x + dx * 0.12, ty, z + dz * 0.12), (x + dx * R * 0.4, ty - 0.16, z + dz * R * 0.4), (x + dx * R * 0.8, ty - 0.10, z + dz * R * 0.8), (x + dx * R, ty + 0.08, z + dz * R)], 0.017, m, 6)
            W.lathe(part, [(0.02, 0.0), (0.075, 0.03), (0.08, 0.045), (0.025, 0.05), (0.022, 0.16), (0.0, 0.17)], m, (x + dx * R, ty + 0.07, z + dz * R), 10)
            if bulbs is not None and (i * 5 + t) % 6:
                W.sphere(bulbs, (x + dx * R, ty + 0.285, z + dz * R), (0.055, 0.11, 0.055), "th_bulb", 8, 6)
            for k in range(4):
                W.sphere(part, (x + dx * R, ty + 0.02 - 0.055 * k, z + dz * R), (0.03, 0.05, 0.03), GLASS, 6, 4)
            b = a + math.pi / n
            for k in range(6):
                u = k / 5
                sag = 0.24 * 4 * u * (1 - u)
                aa = a + (math.tau / n) * u
                W.sphere(part, (x + math.cos(aa) * R * 0.86, ty - 0.02 - sag, z + math.sin(aa) * R * 0.86), (0.035, 0.05, 0.035), GLASS, 6, 4)


def sconce(part, axis, c, side, a, y, m=BRASS, bulbs=None):
    f = c + side * (T / 2)
    W.sphere(part, at(axis, f + side * 0.02, a, y), (0.16, 0.34, 0.06) if axis == "x" else (0.06, 0.34, 0.16), m, 10, 7)
    for k in (-1, 1):
        p0, p1, p2 = at(axis, f + side * 0.03, a, y - 0.05), at(axis, f + side * 0.16, a + k * 0.12, y - 0.12), at(axis, f + side * 0.17, a + k * 0.17, y + 0.04)
        W.tube(part, [p0, p1, p2], 0.012, m, 6)
        W.lathe(part if bulbs is None else bulbs, [(0.015, 0), (0.05, 0.02), (0.085, 0.10), (0.075, 0.16)], "th_shade", p2, 10, cap_lo=True, cap_hi=False)


def drape(part, x0, x1, z, y_top, y_bot, m=VELVET, folds=9, depth=0.16, torn=0.0, gather=0.0, seed=0, axis="x"):
    """A hanging curtain with folds; its hem ragged by `torn`, pulled in toward x0 by `gather`."""
    q = random.Random(seed)
    jag = [q.uniform(0, torn) * (2.0 if q.random() < 0.18 else 0.6) for _ in range(64)]

    def fn(u, v):
        x = x0 + (x1 - x0) * u
        if gather:
            k = math.exp(-((v - 0.62) / 0.16) ** 2) * gather
            x = x0 + (x1 - x0) * u * (1 - k)
        d = math.sin(u * folds * math.tau) * depth * (0.55 + 0.45 * v) + math.sin(u * folds * 2.3 * math.tau + 1) * depth * 0.25
        yb = y_bot + jag[int(u * 62)]
        y = y_top + (yb - y_top) * v
        return (x, y, z + d) if axis == "x" else (z + d, y, x)
    nu, nv = max(24, folds * 8), 10
    surf(part, fn, nu, nv, m)
    surf(part, lambda u, v: tuple(a + b for a, b in zip(fn(u, v), (0, 0, -0.012) if axis == "x" else (-0.012, 0, 0))), nu, nv, m, flip=True)


LINEN = "lib_th_linen__c8c0ae"
BUST = [(0.0, 2.05), (0.07, 2.045), (0.13, 2.01), (0.168, 1.93), (0.172, 1.83), (0.168, 1.74), (0.205, 1.66), (0.285, 1.58), (0.33, 1.49), (0.35, 1.33), (0.37, 1.12), (0.40, 0.88), (0.43, 0.62)]
FIGURE = [(0.0, 1.80), (0.06, 1.795), (0.10, 1.765), (0.122, 1.70), (0.125, 1.62), (0.13, 1.555), (0.18, 1.49), (0.24, 1.43), (0.265, 1.32), (0.27, 1.1), (0.285, 0.8), (0.31, 0.45), (0.345, 0.12), (0.37, 0.03)]


def sheet(part, c, prof, folds=9, depth=0.05, seed=0, wide=1.0, yaw=0.0, m=LINEN):
    """A dust sheet over something that stands: prof (radius, height) from the top down to the hem, the folds opening
    below the shoulders, where the cloth hangs free."""
    q = random.Random(seed)
    ph = [q.uniform(0, math.tau) for _ in range(4)]
    hang = next(i for i, (rr, _) in enumerate(prof) if i > 5 and rr > max(a for a, _ in prof[:6]) * 1.35) / (len(prof) - 1)
    ca, sa = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))

    def fn(u, v):
        t = v * (len(prof) - 1)
        i = min(int(t), len(prof) - 2)
        k = t - i
        rr = prof[i][0] * (1 - k) + prof[i + 1][0] * k
        y = prof[i][1] * (1 - k) + prof[i + 1][1] * k
        g = max(0.0, (v - hang) / (1 - hang))
        b = u * math.tau
        f = abs(math.sin(b * folds / 2 + ph[0] + 0.5 * math.sin(b * 2 + ph[1]))) ** 0.7 - 0.55
        rr += g ** 0.75 * depth * (f + 0.35 * math.sin(b * 3 + ph[2])) + 0.004 * math.sin(b * 7 + v * 20 + ph[3])
        y += 0.05 * g * math.sin(b * 2 + ph[1]) * (v > 0.97)
        x, z = math.cos(b) * rr * (1 + (wide - 1) * min(1.0, max(0.0, (v - hang * 0.7) * 6))), math.sin(b) * rr
        return (c[0] + x * ca + z * sa, c[1] + y, c[2] - x * sa + z * ca)
    surf(part, fn, max(40, folds * 8), 2 * (len(prof) - 1), m, closed_u=True)


def sofa(r, c, yaw, w=2.0, d=0.85, seed=0, piece="Props"):
    """A sofa under its dust sheet: back to -d/2, the seat, the arms, and the cloth down to the floor."""
    q = random.Random(seed)
    ph = [q.uniform(0, math.tau) for _ in range(4)]
    ca, sa = math.cos(math.radians(yaw)), math.sin(math.radians(yaw))
    ss = lambda a, b, x: (lambda t: t * t * (3 - 2 * t))(min(1.0, max(0.0, (x - a) / (b - a))))

    def top(x, z):
        back = 0.90 * (1 - ss(-d / 2 + 0.16, -d / 2 + 0.36, z))
        arm = 0.66 * ss(w / 2 - 0.34, w / 2 - 0.14, abs(x))
        seat = 0.47 - 0.03 * math.cos(x * 9) * ss(0, 1, 1 - abs(x) / (w / 2))
        return max(back, arm, seat) + 0.006 * math.sin(x * 23 + ph[0]) * math.sin(z * 19 + ph[1])

    def fn(u, v):
        b = u * math.tau
        cx, cz = math.cos(b), math.sin(b)
        e = (abs(cx) ** 7 + abs(cz) ** 7) ** (-1 / 7.0)      # a rounded rectangle
        ex, ez = cx * e, cz * e
        k = min(1.0, v / 0.62)
        x, z = ex * w / 2 * k, ez * d / 2 * k
        y = top(x, z)
        if v > 0.62:
            g = (v - 0.62) / 0.38
            edge = top(ex * w / 2 * 0.97, ez * d / 2 * 0.97)
            y = edge * (1 - g) + 0.015 * g
            f = abs(math.sin((ex * w + ez * d) * 7 + ph[2])) ** 0.7 - 0.4
            o = 0.03 + 0.07 * g * (1 + f) + 0.05 * g * g
            x += ex * o; z += ez * o
        return (c[0] + x * ca + z * sa, c[1] + y, c[2] - x * sa + z * ca)
    surf(r[piece], fn, 96, 26, LINEN, closed_u=True)
    W.obox(r.col, (c[0], c[1] + 0.42, c[2]), (w, 0.84, d), "col", (0, yaw, 0), 0.0)


def spandrel(part, cx, z, hw, h, y0, top, half, m, flip=False):
    """The flat wall over and beside a tunnel's round mouth (in the plane z): the sky must not show past the arch."""
    spring = h - hw * 0.72
    n = 20
    pts = [(-hw, 0.0), (-hw, spring)] + [(-math.cos(math.pi * k / n) * hw, spring + math.sin(math.pi * k / n) * hw * 0.72) for k in range(1, n)] + [(hw, spring), (hw, 0.0)]
    out = [(-half, 0.0), (-half, spring)] + [(-half + 2 * half * k / n, top) for k in range(1, n)] + [(half, spring), (half, 0.0)]
    for (a, b), (c, d) in zip(zip(pts, pts[1:]), zip(out, out[1:])):
        quad(part, [(cx + a[0], y0 + a[1], z), (cx + b[0], y0 + b[1], z), (cx + d[0], y0 + d[1], z), (cx + c[0], y0 + c[1], z)], m, flip)
    for s, f in ((-1, False), (1, True)):
        quad(part, [(cx + s * half, y0 + spring, z), (cx + s * half, y0 + top, z), (cx + s * (half - 2 * half / n), y0 + top, z)], m, f != flip)


def crate(r, c, s, yaw=0.0, piece="Props", m=PLANKS, col=True):
    p = r[piece]
    x, y, z = c
    W.obox(p, (x, y + s[1] / 2, z), s, m, (0, yaw, 0), 0.01)
    for k in (-1, 1):
        for q in (0.06, s[1] - 0.06):
            dx = math.cos(math.radians(yaw)); dz = -math.sin(math.radians(yaw))
            n = (math.sin(math.radians(yaw)), math.cos(math.radians(yaw)))
            W.obox(p, (x + n[0] * k * s[2] / 2, y + q, z + n[1] * k * s[2] / 2), (s[0] + 0.03, 0.11, 0.035), m, (0, yaw, 0), 0.006)
    if col:
        W.obox(r.col, (x, y + s[1] / 2, z), s, "col", (0, yaw, 0), 0.0)

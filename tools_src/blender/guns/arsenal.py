"""T-628 (the owner, 30 December: "Need more guns added to the game as well"): eight more guns, modelled in-house.

    blender -b --factory-startup -P tools_src/blender/guns/arsenal.py -- [--fast] [--sheets DIR] id [id ...]

schnellfeuer  C96 Schnellfeuer   the machine pistol: broom-handle grip, magazine ahead of the trigger
auto5         Auto-5             the long-recoil shotgun with the square hump at the back of its receiver
drilling      M30 Drilling       two shotgun barrels over a rifle barrel, silver action, walnut
owen          Owen Gun           magazine on top, two grips, field camouflage
grease_gun    M3 Grease Gun      a welded sheet-steel tube with a crank and a wire stock
svt40         SVT-40             perforated handguard, two-port brake, shellacked birch
dp28          DP-28              the pan on top, the cone at the muzzle, the bipod
bazooka       M1 Bazooka         an olive tube with a wire screen at the muzzle

On the wonder weapons' toolkit (../wonder/wonder_lib.py) like type100.py: lathes, lofts, bevelled prisms, real cuts,
one smart-UV atlas a gun with baked occlusion and curvature under procedural paint; then a world mesh of at most
6,000 triangles on the same atlas. Frame: metres, barrel along -Z, +Y up, the origin in the right hand. Every recipe
returns its FIT (muzzle, sights, hands, pivots); reports/arsenal_fit.json collects them for model_fit.json.
"""
import json
import math
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
sys.path.insert(0, str(HERE.parent / "wonder"))
import bmesh  # noqa: E402
import bpy  # noqa: E402
import wonder_lib as W  # noqa: E402
from mathutils import Matrix, Vector  # noqa: E402

W.REPORTS = str(HERE / "reports")
SIDES = (-1.0, 1.0)


def r_camo(nb, pm, p):
    """Brushed-on field camouflage over paint: three colours with hard edges, chipped to the metal on the edges."""
    col, rough, metal, h = W.r_paint(nb, pm, p)
    ao, cav, edge = W._masks(nb, pm, p)
    a = nb.sstep(nb.noise(pm.P, 13.0, 1.5, 0.45), 0.50, 0.515)
    b = nb.sstep(nb.noise(nb.vscale(pm.P, (1.0, 1.0, 0.7)), 19.0, 1.0, 0.4), 0.60, 0.615)
    c = nb.mix(a, nb.rgb(p["paint"]), nb.rgb(p["second"]))
    c = nb.mix(b, c, nb.rgb(p["third"]))
    chips = nb.noise(pm.P, 70.0, 5.0, 0.7)
    chip = nb.sstep(nb.add(nb.mul(edge, 0.8), nb.mul(chips, 0.5)), 0.64, 0.70)
    c = nb.mix(chip, c, nb.rgb((0.3, 0.3, 0.3)))
    c = nb.mix(nb.mul(cav, 0.55), c, nb.rgb((0.05, 0.04, 0.03)))
    return c, nb.lerp(chip, 0.62, 0.36), nb.lerp(chip, 0.0, 0.9), h


W.family("blued", W.r_metal, base=(0.045, 0.05, 0.058), tarnish=(0.03, 0.032, 0.037), polish=(0.3, 0.31, 0.33),
         patina=(0.14, 0.075, 0.04), rough=0.4, rough_tarnish=0.54, tarnish_amt=0.5, patina_cav=0.22, patina_patch=0.02,
         rough_patina=0.85, scratch_amt=0.22, polish_amt=0.55)
W.family("blued_worn", W.r_metal, base=(0.075, 0.078, 0.086), tarnish=(0.045, 0.047, 0.053), polish=(0.42, 0.42, 0.43),
         patina=(0.16, 0.09, 0.05), rough=0.34, rough_tarnish=0.5, tarnish_amt=0.6, patina_cav=0.3, patina_patch=0.03,
         rough_patina=0.86, scratch_amt=0.3, polish_amt=0.75)
W.family("bright", W.r_metal, base=(0.36, 0.355, 0.34), tarnish=(0.22, 0.215, 0.205), polish=(0.62, 0.61, 0.59),
         patina=(0.1, 0.08, 0.06), rough=0.3, rough_tarnish=0.44, tarnish_amt=0.55, patina_cav=0.85, patina_patch=0.02,
         rough_patina=0.8, scratch_amt=0.2, polish_amt=0.6)
W.family("park", W.r_metal, base=(0.075, 0.08, 0.074), tarnish=(0.05, 0.054, 0.05), polish=(0.32, 0.32, 0.31),
         patina=(0.13, 0.085, 0.05), rough=0.62, rough_tarnish=0.72, tarnish_amt=0.55, patina_cav=0.35, patina_patch=0.03,
         rough_patina=0.88, scratch_amt=0.2, polish_amt=0.6, rough_polish=0.34)
W.family("walnut", W.r_wood, dark=(0.06, 0.029, 0.014), light=(0.17, 0.084, 0.038), worn=(0.27, 0.155, 0.085), rough=0.36)
W.family("walnut_y", W.r_wood, dark=(0.06, 0.029, 0.014), light=(0.17, 0.084, 0.038), worn=(0.27, 0.155, 0.085), rough=0.36, grain="Y")
W.family("birch", W.r_wood, dark=(0.13, 0.047, 0.016), light=(0.31, 0.128, 0.045), worn=(0.42, 0.24, 0.12), rough=0.3)
W.family("us_wood", W.r_wood, dark=(0.075, 0.038, 0.019), light=(0.2, 0.108, 0.053), worn=(0.3, 0.19, 0.11), rough=0.5)
W.family("us_wood_y", W.r_wood, dark=(0.075, 0.038, 0.019), light=(0.2, 0.108, 0.053), worn=(0.3, 0.19, 0.11), rough=0.5, grain="Y")
W.family("olive", W.r_paint, paint=(0.062, 0.066, 0.036), paint_var=(0.05, 0.054, 0.031), rough=0.66, chip_amt=0.8, rust_amt=0.4)
W.family("camo", r_camo, paint=(0.052, 0.07, 0.03), paint_var=(0.052, 0.07, 0.03), second=(0.24, 0.175, 0.07), third=(0.05, 0.034, 0.02),
         rough=0.62, chip_amt=0.8, rust_amt=0.35)
W.family("dark", W.r_metal, base=(0.02, 0.02, 0.022), tarnish=(0.014, 0.014, 0.016), polish=(0.08, 0.08, 0.085),
         patina=(0.05, 0.035, 0.025), rough=0.6, rough_tarnish=0.7, tarnish_amt=0.5, patina_cav=0.3, scratch_amt=0.05, polish_amt=0.2)

m = None      # the gun being built


# ------------------------------------------------------------------ the bench

def box(size, at, mat="blued", part="Body", rot=(0, 0, 0), bevel=0.001):
    return m.box(part, mat, size, at, rot=rot, bevel=bevel)


def bar(r, length, at, mat="blued", part="Body", axis="z", segs=24, bevel=0.0005):
    return m.cyl(part, mat, r, r, length, at, axis=axis, segs=segs, bevel=min(bevel, r * 0.2))


def lathe(profile, center, mat="blued", part="Body", axis="z", segs=40, bevel=0.0, **k):
    return m.lathe(part, mat, profile, center=center, axis=axis, segs=segs, bevel=bevel, **k)


def plate(pts, half, mat="blued", part="Body", x=0.0, bevel=0.0012, segs=2):
    """An outline of (z, y) points, `half` metres each side of x."""
    return m.prism(part, mat, pts, x - half, x + half, bevel=bevel, segs=segs)


def screws(items, r=0.0032, mat="steel", part="Body", flat=0.3):
    return m.rivets(part, mat, items, r=r, flat=flat, segs=12)


def _dense(st, per):
    """Catmull-Rom through the stations' columns."""
    out = []
    n = len(st)
    for i in range(n - 1):
        p0, p1, p2, p3 = st[max(0, i - 1)], st[i], st[i + 1], st[min(n - 1, i + 2)]
        for k in range(per):
            t = k / per
            out.append(tuple(0.5 * ((2 * b) + (-a + c) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (-a + 3 * b - 3 * c + d) * t ** 3)
                             for a, b, c, d in zip(p0, p1, p2, p3)))
    out.append(tuple(st[-1]))
    return out


def loft(st, mat, part="Body", per=5, sec=28, ex=3.2, ey_top=4.0, ey_bot=2.8, x=0.0, bevel=0.0012):
    """A carved piece along the gun: stations (z, top y, bottom y, half width), rounder underneath than on top."""
    rows = _dense(st, per)
    bm = bmesh.new()
    rings = []
    for z, yt, yb, w in rows:
        yc, h = (yt + yb) * 0.5, max(0.0005, (yt - yb) * 0.5)
        ring = []
        for k in range(sec):
            a = math.tau * k / sec
            c, s = math.cos(a), math.sin(a)
            ey = ey_bot if s < 0 else ey_top
            ring.append(bm.verts.new((x + w * math.copysign(abs(c) ** (2 / ex), c), yc + h * math.copysign(abs(s) ** (2 / ey), s), z)))
        rings.append(ring)
    _skin(bm, rings)
    ob = m._obj("loft", bm, part, mat, bevel=bevel, bevel_segs=2, angle=50.0)
    ob["last"] = json.dumps([[p for p in row] for row in rows[-1:]])
    return ob


def _skin(bm, rings):
    for a, b in zip(rings, rings[1:]):
        n = len(a)
        for k in range(n):
            bm.faces.new([a[k], a[(k + 1) % n], b[(k + 1) % n], b[k]])
    bm.faces.new(list(reversed(rings[0])))
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])


def butt(st, mat, part="Body", thick=0.006, grow=1.02, ex=3.2, ey_top=4.0, ey_bot=2.8, sec=28):
    """The plate on the end of a loft."""
    z, yt, yb, w = st[-1]
    pts = [(z - 0.0006, yt + 0.0006, yb - 0.0006, w * grow), (z + thick, yt + 0.0002, yb - 0.0002, w * grow * 0.99)]
    return loft(pts, mat, part, per=1, sec=sec, ex=ex, ey_top=ey_top, ey_bot=ey_bot, bevel=0.0014)


def grip(rows, mat, part="Body", n=30, sup=2.5, grooves=None):
    """A hand grip: rows (y, z centre, half width, half depth) from the top down; grooves (y0, y1, pitch, depth)."""
    dense = _dense(rows, 8)
    if grooves:
        y0, y1, pitch, depth = grooves
        ys = [r[0] for r in dense]
        k = int((y0 - y1) / pitch)
        fine = []
        for i in range(k * 4 + 1):
            y = y0 - (y0 - y1) * i / (k * 4)
            for a, b in zip(dense, dense[1:]):
                if b[0] <= y <= a[0]:
                    t = (a[0] - y) / max(1e-9, a[0] - b[0])
                    r = [u + (v - u) * t for u, v in zip(a, b)]
                    d = depth * (0.5 - 0.5 * math.cos(math.tau * i / 4))
                    fine.append((y, r[1], r[2] - d, r[3] - d))
                    break
        dense = [r for r in dense if r[0] > y0 + 1e-5] + fine + [r for r in dense if r[0] < y1 - 1e-5]
        assert ys
    bm = bmesh.new()
    rings = []
    for y, zc, hx, hz in dense:
        ring = []
        for k in range(n):
            a = math.tau * k / n
            c, s = math.cos(a), math.sin(a)
            ring.append(bm.verts.new((hx * math.copysign(abs(c) ** (2 / sup), c), y, zc + hz * math.copysign(abs(s) ** (2 / sup), s))))
        rings.append(ring)
    _skin(bm, rings)
    return m._obj("grip", bm, part, mat, bevel=0.0012, bevel_segs=2, angle=50.0)


def _cutter(bm):
    me = bpy.data.meshes.new("cut")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new("cut", me)
    m.coll.objects.link(ob)
    return ob


def hole_box(size, at, rot=(0, 0, 0)):
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.transform(bm, matrix=Matrix.Translation(Vector(at)) @ Matrix.LocRotScale(None, W._euler(rot), Vector(size)), verts=bm.verts)
    return _cutter(bm)


def hole_round(r, a, b, segs=16):
    """A round punch from point a to point b."""
    a, b = Vector(a), Vector(b)
    d = (b - a).normalized()
    u = d.cross(Vector((0, 0, 1)) if abs(d.z) < 0.9 else Vector((1, 0, 0))).normalized()
    v = d.cross(u)
    bm = bmesh.new()
    lo = [bm.verts.new(a + (u * math.cos(t) + v * math.sin(t)) * r) for t in (math.tau * k / segs for k in range(segs))]
    hi = [bm.verts.new(b + (u * math.cos(t) + v * math.sin(t)) * r) for t in (math.tau * k / segs for k in range(segs))]
    bm.faces.new(lo)
    bm.faces.new(list(reversed(hi)))
    for k in range(segs):
        k1 = (k + 1) % segs
        bm.faces.new([lo[k], lo[k1], hi[k1], hi[k]])
    return _cutter(bm)


def hole_slot(deg, z, length, width, r0, r1, cy, segs=6):
    """An oblong punch through a tube round the bore at height cy."""
    a = math.radians(deg)
    rad, tan = Vector((math.cos(a), math.sin(a), 0)), Vector((-math.sin(a), math.cos(a), 0))
    hw, hl = width * 0.5, length * 0.5 - width * 0.5
    line = [(-hl - hw * math.sin(math.pi * k / segs), hw * math.cos(math.pi * k / segs)) for k in range(segs + 1)]
    line += [(hl + hw * math.sin(math.pi * k / segs), -hw * math.cos(math.pi * k / segs)) for k in range(segs + 1)]
    c = Vector((0, cy, z))
    bm = bmesh.new()
    lo = [bm.verts.new(c + rad * r0 + Vector((0, 0, u)) + tan * v) for u, v in line]
    hi = [bm.verts.new(c + rad * r1 + Vector((0, 0, u)) + tan * v) for u, v in line]
    bm.faces.new(lo)
    bm.faces.new(list(reversed(hi)))
    n = len(line)
    for k in range(n):
        k1 = (k + 1) % n
        bm.faces.new([lo[k], lo[k1], hi[k1], hi[k]])
    return _cutter(bm)


def cut(ob, cutters, angle=35.0):
    """Boolean difference (EXACT) with the object's bevel applied first, so a cut's edges stay crisp."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts[:], dist=1e-6)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces[:])
    bm.to_mesh(ob.data)
    bm.free()
    wn = ob.modifiers.get("WN")
    if wn is not None:
        ob.modifiers.remove(wn)
    coll = bpy.data.collections.new("cutters")
    m.coll.children.link(coll)
    for c in cutters:
        for uc in list(c.users_collection):
            uc.objects.unlink(c)
        coll.objects.link(c)
    b = ob.modifiers.new("cut", "BOOLEAN")
    b.operation, b.solver, b.operand_type, b.collection = "DIFFERENCE", "EXACT", "COLLECTION", coll
    dg = bpy.context.evaluated_depsgraph_get()
    me = bpy.data.meshes.new_from_object(ob.evaluated_get(dg), depsgraph=dg)
    ob.modifiers.clear()
    old, ob.data = ob.data, me
    bpy.data.meshes.remove(old)
    for c in cutters:
        bpy.data.objects.remove(c)
    bpy.data.collections.remove(coll)
    for p in me.polygons:
        p.use_smooth = True
    me.set_sharp_from_angle(angle=math.radians(angle))
    w = ob.modifiers.new("WN", "WEIGHTED_NORMAL")
    w.keep_sharp, w.weight = True, 50
    return ob


def knurl(ob, cy, z0, z1, r0, n=28, depth=0.045):
    def f(v):
        d = Vector((v.x, v.y - cy, 0.0))
        if d.length > r0 and z0 < v.z < z1:
            k = 1.0 + depth * (0.5 + 0.5 * math.cos(math.atan2(d.y, d.x) * n))
            return Vector((d.x * k, cy + d.y * k, v.z))
        return v
    m.deform(ob, f)


def trigger(z, y, scale=1.0, mat="steel", x=0.0, part="Trigger", wide=0.0032):
    m.sweep(part, mat, [(x, y + 0.004 * scale, z), (x, y - 0.006 * scale, z - 0.0018 * scale), (x, y - 0.0155 * scale, z + 0.0016 * scale),
                        (x, y - 0.0225 * scale, z + 0.0082 * scale)], (wide, 0.0015), segs=10, smooth_per=5, name="trigger")


def guard(z0, z1, y0, y1, drop, mat="blued", wide=0.0048, thick=0.0016, part="Body"):
    """The strap round the trigger from (z0, y0) in front to (z1, y1) behind, `drop` under y0 at its lowest."""
    lo = y0 - drop
    m.sweep(part, mat, [(0, y0, z0), (0, y0 - drop * 0.55, z0 + 0.0015), (0, lo + drop * 0.1, z0 + (z1 - z0) * 0.16), (0, lo, z0 + (z1 - z0) * 0.42),
                        (0, lo + drop * 0.06, z0 + (z1 - z0) * 0.7), (0, lo + drop * 0.42, z1 - 0.004), (0, y1, z1)], (wide, thick), segs=10, smooth_per=5, name="guard")


def swivel(at, axis="x", R=0.0085, mat="steel"):
    m.torus("Body", mat, R, 0.0014, at, axis=axis, segs=24, rsegs=8)


def notch(y, z, top_of, mat="blued", wide=0.0125, gap=0.0036, part="Body", x=0.0):
    """An open rear sight: two shoulders 2 mm over the line, a floor 3 mm under it, down to `top_of`."""
    sh = (wide - gap) * 0.5
    for s in SIDES:
        box((sh, 0.0055, 0.0032), (x + s * (gap + sh) * 0.5, y - 0.0007, z), mat, part, bevel=0.0003)
    box((wide, max(0.001, y - 0.0032 - top_of), 0.0032), (x, (y - 0.0032 + top_of) * 0.5, z), mat, part, bevel=0.0003)


def post(y, z, base, mat="blued", wide=0.0022, part="Body", x=0.0, ears=0.0):
    box((wide, y - base, 0.0042), (x, (y + base) * 0.5, z), mat, part, bevel=0.0003)
    if ears > 0.0:
        for s in SIDES:
            box((0.0018, y - base + 0.003, 0.012), (x + s * ears, (y + base) * 0.5 + 0.0015, z), mat, part, rot=(0, 0, -s * 8.0), bevel=0.0005)


def crown(z, y, r, bore, mat="blued", part="Body", x=0.0, deep=0.02):
    """A barrel's mouth with a real hole in it."""
    lathe([(bore, z + deep), (bore, z), (r - 0.0012, z), (r, z + 0.0014), (r, z + deep)], (x, y, 0), mat, part, cap0=False, cap1=False, segs=32)
    bar(bore, 0.001, (x, y, z + deep - 0.001), "dark", part, segs=20)


# ------------------------------------------------------------------ C96 Schnellfeuer

def schnellfeuer():
    by, sy = 0.0465, 0.0668
    st = "blued_worn"
    fr = plate([(-0.108, 0.0365), (0.036, 0.0365), (0.0445, 0.030), (0.0435, 0.017), (0.031, 0.007), (0.004, 0.005), (-0.005, 0.0115), (-0.050, 0.0125),
                (-0.0565, 0.006), (-0.0585, -0.0115), (-0.1045, -0.0135), (-0.108, -0.010)], 0.0108, st, bevel=0.0014)
    cuts = []
    for s in SIDES:     # the milled panels of its flanks
        cuts += [hole_box((0.0026, 0.0105, 0.046), (s * 0.0108, 0.0245, -0.018)), hole_box((0.0026, 0.0045, 0.030), (s * 0.0108, 0.0335, 0.012)),
                 hole_box((0.0026, 0.034, 0.032), (s * 0.0108, 0.0095, -0.082))]
    cut(fr, cuts)
    ext = plate([(-0.114, 0.0366), (0.0345, 0.0366), (0.0345, 0.0548), (0.022, 0.0572), (-0.104, 0.0572), (-0.114, 0.054)], 0.0098, st, bevel=0.0016, segs=3)
    cut(ext, [hole_box((0.0118, 0.019, 0.045), (0, 0.0585, -0.0535)), hole_box((0.0118, 0.012, 0.030), (0, 0.0498, 0.030))])
    # the bolt: seen through the opening, its two ears behind
    box((0.0108, 0.0108, 0.112), (0, 0.0490, -0.018), "bright", "Slide", bevel=0.0009)
    box((0.0022, 0.0012, 0.044), (0.0036, 0.0548, -0.056), "steel", "Slide", bevel=0.0003)     # the extractor
    box((0.0116, 0.0126, 0.012), (0, 0.0500, 0.0425), "bright", "Slide", bevel=0.0014)
    for s in SIDES:
        box((0.0092, 0.0098, 0.0098), (s * 0.0100, 0.0498, 0.0425), "bright", "Slide", bevel=0.0016)
        for i in range(5):
            box((0.0096, 0.0102, 0.0008), (s * 0.0101, 0.0498, 0.0389 + 0.0018 * i), "steel", "Slide", bevel=0.0002)
    # the barrel, its front sight on a ramp
    lathe([(0, -0.112), (0.0106, -0.112), (0.0106, -0.126), (0.0098, -0.128), (0.0086, -0.140), (0.0079, -0.205), (0.0076, -0.236)], (0, by, 0), st, segs=40, cap1=False)
    crown(-0.2445, by, 0.0076, 0.0041, st, deep=0.012)
    plate([(-0.241, by + 0.0066), (-0.238, sy - 0.0008), (-0.2335, sy), (-0.2305, sy - 0.0016), (-0.216, by + 0.0068)], 0.0013, st, bevel=0.0003)
    lathe([(0.0077, -0.2425), (0.0090, -0.2415), (0.0090, -0.2175), (0.0079, -0.2155)], (0, by, 0), st, cap0=False, cap1=False, segs=36)
    # the tangent sight on its bridge
    box((0.0132, 0.0035, 0.044), (0, 0.0585, -0.003), st, bevel=0.0009)
    box((0.0098, 0.0018, 0.036), (0, 0.0618, -0.002), st, rot=(3.0, 0, 0), bevel=0.0004)
    for i in range(7):
        box((0.0062 if i % 2 else 0.0084, 0.0004, 0.0006), (0, 0.0634 + 0.00018 * i, -0.016 + 0.0036 * i), "bright", rot=(3.0, 0, 0), bevel=0.0)
    box((0.0150, 0.0046, 0.0058), (0, 0.0628, 0.004), st, bevel=0.0008)
    notch(sy, 0.0165, 0.0590, st, 0.0116)
    # the magazine in its housing, out in front of the trigger
    box((0.0136, 0.074, 0.0385), (0, -0.0310, -0.0815), "blued", "Mag", bevel=0.0018)
    for s in SIDES:
        for dz in (-0.0115, 0.0, 0.0115):
            box((0.0012, 0.056, 0.0042), (s * 0.0069, -0.034, -0.0815 + dz), "blued", "Mag", bevel=0.0005)
    box((0.0162, 0.0052, 0.0415), (0, -0.0690, -0.0815), "blued", "Mag", bevel=0.0012)
    box((0.006, 0.003, 0.010), (0, -0.0722, -0.0815), "steel", "Mag", bevel=0.0008)
    m.cyl("Mag", "brass", 0.0036, 0.0048, 0.024, (0, 0.0085, -0.0815), segs=14)
    bar(0.0032, 0.0240, (0, -0.004, -0.0600), "steel", axis="x", segs=16)              # the catch
    # the broom handle: steel down the front and the back, grooved walnut between
    plate([(0.003, 0.008), (0.034, 0.0085), (0.0435, -0.016), (0.0545, -0.058), (0.0640, -0.0885), (0.0600, -0.0945), (0.0285, -0.0945), (0.0235, -0.0880),
           (0.0185, -0.055), (0.0110, -0.022)], 0.0076, st, bevel=0.0022, segs=3)
    grip([(0.0045, 0.0212, 0.0116, 0.0126), (-0.020, 0.0272, 0.0128, 0.0140), (-0.055, 0.0362, 0.0134, 0.0150), (-0.0885, 0.0445, 0.0150, 0.0172)], "walnut_y",
         grooves=(-0.004, -0.0845, 0.00335, 0.0009), n=36)
    screws([((s * 0.0128, -0.036, 0.0315), (s, 0, 0)) for s in SIDES], r=0.0034)
    m.torus("Body", "steel", 0.0062, 0.0013, (0, -0.0995, 0.0465), axis="x", segs=24, rsegs=8)
    bar(0.0036, 0.006, (0, -0.0950, 0.0465), "steel", axis="y", segs=14)
    # the ring hammer, the selector, the trigger in its small guard
    m.torus("Hammer", "steel", 0.0060, 0.0024, (0, 0.0465, 0.0600), axis="x", segs=26, rsegs=10)
    box((0.0050, 0.015, 0.0062), (0, 0.0345, 0.0510), "steel", "Hammer", rot=(-28, 0, 0), bevel=0.001)
    bar(0.0072, 0.0030, (-0.0118, 0.0262, -0.012), "steel", axis="x", segs=24)
    box((0.0026, 0.0042, 0.016), (-0.0138, 0.0262, -0.0060), "steel", rot=(18, 0, 0), bevel=0.0008)
    for t, z in (("N", 0.0035), ("R", -0.0250)):
        m.text("Body", "bright", t, 0.0052, lambda x, y, h, zz=z: (-0.0110 - h, 0.0262 + y, zz + x), depth=0.0003)
    guard(-0.0545, -0.0015, 0.012, 0.0065, 0.0285, st)
    trigger(-0.0275, 0.0100, 0.92, "bright")
    screws([((s * 0.0109, 0.0045, -0.0525), (s, 0, 0)) for s in SIDES] + [((s * 0.0109, 0.022, 0.0365), (s, 0, 0)) for s in SIDES], r=0.0024)
    return {"grip_native": [0, 0, 0], "muzzle": [0, by, -0.2445], "sight_rear": [0, sy, 0.0165], "sight_front": [0, sy, -0.2335], "sights_on": "root",
            "left_hand": [-0.006, -0.050, 0.044], "lh_axis": "y", "lh_radius": 0.03, "grip_r": [0, -0.038, 0.0325], "grip_lean": 15, "grip_r_radius": 0.0155,
            "pivots": {"Mag": [0, -0.002, -0.0815], "Slide": [0, 0.049, 0.0], "Trigger": [0, 0.012, -0.0275], "Hammer": [0, 0.028, 0.047]},
            "port": [0.004, 0.0600, -0.052], "bore": 0.0041, "no_bore": True, "mag_dir": [0, -1, 0]}


# ------------------------------------------------------------------ the Auto-5

STOCK_A5 = [(0.004, 0.0150, -0.0140, 0.0152), (0.028, 0.0105, -0.0205, 0.0142), (0.050, 0.0070, -0.0345, 0.0143), (0.072, 0.0062, -0.0405, 0.0147), (0.100, 0.0072, -0.0385, 0.0158),
            (0.150, 0.0092, -0.0490, 0.0184), (0.230, 0.0035, -0.0745, 0.0208), (0.322, -0.0050, -0.1040, 0.0216)]


def auto5():
    by, sy = 0.0345, 0.0560
    rc = plate([(-0.236, 0.0500), (-0.046, 0.0500), (-0.0375, 0.0480), (-0.0325, 0.0415), (-0.0290, 0.0260), (-0.0180, 0.0185), (0.012, 0.0155), (0.012, -0.0125),
                (-0.060, -0.0160), (-0.232, -0.0160), (-0.236, -0.0120)], 0.0172, "blued", bevel=0.0032, segs=3)
    cut(rc, [hole_box((0.016, 0.0215, 0.066), (0.0172, 0.0325, -0.128)), hole_box((0.0185, 0.010, 0.074), (0, -0.0165, -0.126)),
             hole_box((0.0034, 0.0050, 0.052), (0.0172, 0.0325, -0.080))])
    box((0.0110, 0.0205, 0.0655), (0.0086, 0.0325, -0.128), "bright", "Bolt", bevel=0.0012)
    box((0.0018, 0.0052, 0.030), (0.0148, 0.0385, -0.142), "steel", "Bolt", bevel=0.0006)      # its extractor
    bar(0.0032, 0.0190, (0.0225, 0.0325, -0.1010), "steel", "Bolt", axis="x", segs=16)
    lathe([(0, -0.0075), (0.0042, -0.0070), (0.0060, -0.0040), (0.0062, 0.0030), (0.0046, 0.0068), (0, 0.0075)], (0.0355, 0.0325, -0.1010), "steel", "Bolt", axis="x", segs=24)
    box((0.0165, 0.0020, 0.068), (0, -0.0128, -0.127), "bright", rot=(-2.0, 0, 0), bevel=0.0008)    # the shell lifter
    # its side plates' borders and the scroll work: shallow lines raised off the flats
    for s in SIDES:
        x = s * 0.01735
        for a, b in (((-0.224, -0.0095), (-0.224, 0.0430)), ((-0.224, -0.0095), (-0.066, -0.0095)), ((-0.066, -0.0095), (-0.044, 0.0060)), ((-0.044, 0.0060), (-0.044, 0.0430))):
            m.sweep("Body", "bright", [(x, a[1], a[0]), (x, b[1], b[0])], 0.00035, segs=6)
        for cz, cy, r0, turn in ((-0.205, 0.0050, 0.0095, 1), (-0.186, 0.0040, 0.0070, -1), (-0.066, 0.0130, 0.0085, 1), (-0.082, 0.0060, 0.0060, -1)):
            pts = [(x, cy + r0 * (1 - t / 26) * math.sin(turn * t * 0.52), cz + r0 * (1 - t / 26) * math.cos(t * 0.52)) for t in range(24)]
            m.sweep("Body", "bright", pts, 0.00038, segs=6)
    # barrel over the magazine tube, the ring that joins them, the cap
    lathe([(0, -0.232), (0.0150, -0.232), (0.0150, -0.262), (0.0128, -0.272), (0.0116, -0.420), (0.0108, -0.632)], (0, by, 0), "blued", segs=44, cap1=False)
    crown(-0.6500, by, 0.0108, 0.0091, "blued", deep=0.0185)
    bar(0.0128, 0.300, (0, 0.0055, -0.385), "blued", segs=36)
    lathe([(0, -0.5660), (0.0085, -0.5655), (0.0112, -0.5615), (0.0146, -0.5560), (0.0146, -0.5400), (0.0128, -0.5370), (0, -0.5370)], (0, 0.0055, 0), "blued", segs=48)
    for i in range(3):
        m.torus("Body", "steel", 0.0146, 0.0006, (0, 0.0055, -0.5440 - 0.0045 * i), segs=36, rsegs=6)
    plate([(-0.534, 0.0360), (-0.534, -0.0085), (-0.518, -0.0085), (-0.512, 0.0330)], 0.0118, "blued", bevel=0.003, segs=3)
    # the forend, grooved for the fingers
    fe = loft([(-0.240, 0.0305, -0.0170, 0.0205), (-0.270, 0.0300, -0.0185, 0.0220), (-0.350, 0.0285, -0.0180, 0.0222), (-0.420, 0.0265, -0.0150, 0.0205), (-0.452, 0.0230, -0.0100, 0.0178)],
              "walnut", per=10, sec=36, ex=2.7, ey_top=5.0, ey_bot=2.4)
    cut(fe, [hole_box((0.006, 0.0016, 0.128), (s * 0.0222, 0.0105 - 0.0052 * i, -0.342)) for s in SIDES for i in range(4)])
    # stock
    loft(STOCK_A5, "walnut", per=6, sec=36)
    butt(STOCK_A5, "rubber", thick=0.011)
    guard(-0.0800, -0.0010, -0.0155, -0.0135, 0.0265)
    trigger(-0.0420, -0.0125, 1.0)
    box((0.0120, 0.0040, 0.110), (0, -0.0158, -0.0360), "blued", bevel=0.001)
    bar(0.0032, 0.0240, (0, -0.0185, -0.0745), "steel", axis="x", segs=14)            # the safety
    screws([((s * 0.0173, y, z), (s, 0, 0)) for s in SIDES for z, y in ((-0.056, 0.0000), (-0.196, 0.0445), (-0.026, 0.0060))], r=0.0030)
    # a bead, and a groove along the hump
    for s in SIDES:
        box((0.0024, 0.0022, 0.150), (s * 0.0040, 0.0506, -0.1250), "blued", bevel=0.0004)
    notch(sy, -0.0560, 0.0498, "blued", 0.0128, 0.0040)
    box((0.0046, 0.0085, 0.0120), (0, by + 0.0135, -0.6380), "blued", bevel=0.0010)
    m.lathe("Body", "brass", [(0, -0.0024), (0.0017, -0.0017), (0.0024, 0), (0.0017, 0.0017), (0, 0.0024)], center=(0, sy - 0.0022, -0.6380), segs=16)
    swivel((0, -0.0145, -0.5260), "x", 0.0080)
    swivel((0, -0.1010, 0.2550), "x", 0.0085)
    return {"grip_native": [0, 0, 0], "muzzle": [0, by, -0.6500], "sight_rear": [0, sy, -0.0560], "sight_front": [0, sy, -0.6380], "sights_on": "root",
            "left_hand": [0, 0.0040, -0.3450], "lh_axis": "z", "lh_radius": 0.0225, "grip_r": [0, -0.0100, 0.0330], "grip_lean": 34, "grip_r_radius": 0.0175,
            "pivots": {"Bolt": [0.012, 0.0325, -0.1010], "Trigger": [0, -0.012, -0.0420]}, "port": [0.0190, 0.0340, -0.1300], "bore": 0.0091, "no_bore": True,
            "empty": {"Mag": [0, -0.0220, -0.1260]}}


# ------------------------------------------------------------------ the Drilling

STOCK_DR = [(0.010, 0.0215, -0.0110, 0.0172), (0.034, 0.0135, -0.0195, 0.0146), (0.056, 0.0075, -0.0360, 0.0143), (0.078, 0.0062, -0.0450, 0.0146), (0.104, 0.0080, -0.0410, 0.0157),
            (0.150, 0.0110, -0.0480, 0.0180), (0.230, 0.0060, -0.0730, 0.0205), (0.330, -0.0030, -0.1060, 0.0212)]


def drilling():
    sy = 0.0612          # over the breech's shoulder and the lever on it
    act = plate([(-0.1140, 0.0120), (-0.1140, -0.0040), (-0.0980, -0.0125), (-0.0250, -0.0165), (0.0140, -0.0125), (0.0240, 0.0020), (0.0225, 0.0190), (0.0080, 0.0290),
                 (-0.0130, 0.0470), (-0.0240, 0.0505), (-0.0460, 0.0505), (-0.0460, 0.0120)], 0.0212, "bright", bevel=0.0026, segs=3)
    cut(act, [hole_box((0.0022, 0.024, 0.052), (s * 0.0212, 0.0040, -0.0600)) for s in SIDES])
    for s in SIDES:     # oak leaves and a border on the side plates, cut by an engraver in Suhl
        x = s * 0.0206
        m.sweep("Body", "steel", [(x, 0.0150, -0.0835), (x, 0.0150, -0.0365), (x, -0.0070, -0.0365), (x, -0.0070, -0.0835), (x, 0.0150, -0.0835)], 0.0004, segs=6)
        for cz, cy, sc, tilt in ((-0.0705, 0.0045, 1.0, 25), (-0.0500, 0.0035, 0.9, -160)):
            leaf = []
            for t in range(41):
                u = t / 40 * 2 - 1
                w = (1 - u * u) * (0.0042 + 0.0016 * math.cos(u * 14))
                leaf.append((u * 0.0095, w))
            for side in (1, -1):
                pts = []
                for lz, ly in leaf:
                    a = math.radians(tilt)
                    pts.append((x, cy + sc * (lz * math.sin(a) + side * ly * math.cos(a)), cz + sc * (lz * math.cos(a) - side * ly * math.sin(a))))
                m.sweep("Body", "bright", pts, 0.00045, segs=6)
            a = math.radians(tilt)
            m.sweep("Body", "bright", [(x, cy - 0.0105 * math.sin(a), cz - 0.0105 * math.cos(a)), (x, cy + 0.0105 * math.sin(a), cz + 0.0105 * math.cos(a))], 0.0004, segs=6)
    # three barrels in one block: they break open together
    for s in SIDES:
        lathe([(0, -0.0465), (0.0128, -0.0465), (0.0128, -0.0900), (0.0119, -0.1300), (0.0110, -0.3000), (0.0107, -0.5830)], (s * 0.0109, 0.0362, 0), "blued", "Barrels", segs=40, cap1=False)
        crown(-0.6000, 0.0362, 0.0107, 0.0091, "blued", "Barrels", s * 0.0109, 0.0180)
        lathe([(0, -0.0458), (0.0104, -0.0458), (0.0108, -0.0464), (0, -0.0466)], (s * 0.0109, 0.0362, 0), "brass", "Barrels", segs=28)
        bar(0.0026, 0.0010, (s * 0.0109, 0.0362, -0.0456), "steel", "Barrels", segs=14)
    lathe([(0, -0.0465), (0.0100, -0.0465), (0.0094, -0.1000), (0.0082, -0.2500), (0.0078, -0.5820)], (0, 0.0178, 0), "blued", "Barrels", segs=36, cap1=False)
    crown(-0.5980, 0.0178, 0.0078, 0.0040, "blued", "Barrels", 0.0, 0.0170)
    lathe([(0, -0.0458), (0.0058, -0.0458), (0.0060, -0.0464), (0, -0.0466)], (0, 0.0178, 0), "brass", "Barrels", segs=24)
    box((0.0070, 0.0050, 0.5450), (0, 0.0468, -0.3200), "blued", "Barrels", bevel=0.0006)
    for i in range(54):     # the matted rib
        box((0.0062, 0.0006, 0.0022), (0, 0.0494, -0.0600 - 0.0100 * i), "steel", "Barrels", bevel=0.0)
    for s in SIDES:
        box((0.0050, 0.0060, 0.5300), (s * 0.0090, 0.0252, -0.3200), "blued", "Barrels", bevel=0.0010)
    plate([(-0.0480, 0.0120), (-0.0480, 0.0030), (-0.0900, 0.0030), (-0.1060, 0.0100), (-0.1060, 0.0200), (-0.0480, 0.0200)], 0.0070, "bright", "Barrels", bevel=0.0012)   # the lump
    # the leaf that comes up for the rifle barrel, the bead
    box((0.0120, 0.0030, 0.0200), (0, 0.0500, -0.1500), "blued", "Barrels", bevel=0.0007)
    notch(sy, -0.1480, 0.0505, "blued", 0.0134, 0.0044, "Barrels")
    plate([(-0.6000, 0.0490), (-0.5985, sy - 0.0034), (-0.5890, sy - 0.0034), (-0.5740, 0.0490)], 0.0016, "blued", "Barrels", bevel=0.0004)
    m.lathe("Barrels", "bright", [(0, -0.0027), (0.0019, -0.0019), (0.0027, 0), (0.0019, 0.0019), (0, 0.0027)], center=(0, sy - 0.0024, -0.5930), segs=18)
    fe = loft([(-0.1180, 0.0300, -0.0050, 0.0225), (-0.1500, 0.0300, -0.0085, 0.0240), (-0.2200, 0.0290, -0.0075, 0.0232), (-0.2750, 0.0280, -0.0020, 0.0215), (-0.2980, 0.0270, 0.0000, 0.0220),
               (-0.3080, 0.0255, 0.0040, 0.0200)], "walnut", "Barrels", per=8, sec=36, ex=2.8, ey_top=6.0, ey_bot=2.3)
    cut(fe, [hole_box((0.0060, 0.0014, 0.1050), (s * 0.0240, 0.0140 - 0.0046 * i, -0.2060)) for s in SIDES for i in range(4)])
    plate([(-0.1200, 0.0040), (-0.1200, -0.0095), (-0.1140, -0.0095), (-0.1140, 0.0040)], 0.0195, "bright", "Barrels", bevel=0.0016)
    # top lever, tang and safety
    m.sweep("Body", "bright", [(0, 0.0515, -0.0330), (0.0006, 0.0500, -0.0150), (0.0030, 0.0405, 0.0040), (0.0062, 0.0330, 0.0170)], None, segs=12, smooth_per=5,
            radii=[(0.0058, 0.0020), (0.0040, 0.0018), (0.0036, 0.0018), (0.0050, 0.0022)], ref=(1, 0, 0))
    bar(0.0074, 0.0028, (0, 0.0512, -0.0330), "bright", axis="y", segs=28)
    m.sweep("Body", "bright", [(0, 0.0290, 0.0060), (0, 0.0215, 0.0260), (0, 0.0150, 0.0440)], (0.0062, 0.0016), segs=12, smooth_per=4, ref=(1, 0, 0))
    box((0.0060, 0.0030, 0.0100), (0, 0.0232, 0.0270), "blued", rot=(-20, 0, 0), bevel=0.0009)
    # stock: a cheek piece on the left, a horn cap on the grip, the horn plate
    loft(STOCK_DR, "walnut", per=6, sec=36)
    butt(STOCK_DR, "rubber", thick=0.007)
    loft([(0.1300, -0.0060, -0.0200, 0.0100), (0.1550, 0.0020, -0.0420, 0.0125), (0.2050, 0.0010, -0.0530, 0.0140), (0.2500, -0.0020, -0.0480, 0.0128), (0.2700, -0.0120, -0.0330, 0.0100)],
         "walnut", per=5, sec=28, x=-0.0110, ex=2.3, ey_top=2.3, ey_bot=2.3)
    lathe([(0, -0.0024), (0.0128, -0.0020), (0.0140, 0.0010), (0.0130, 0.0040), (0, 0.0044)], (0, -0.0470, 0.0790), "rubber", axis="y", segs=32)
    # two triggers in one long guard
    guard(-0.0880, 0.0060, -0.0150, -0.0110, 0.0270, "blued")
    trigger(-0.0520, -0.0130, 0.95, "bright")
    trigger(-0.0290, -0.0135, 0.95, "bright", part="Body")
    screws([((s * 0.0213, y, z), (s, 0, 0)) for s in SIDES for z, y in ((-0.1000, 0.0020), (-0.0230, 0.0060), (0.0080, 0.0020))], r=0.0030, mat="blued")
    swivel((0, 0.0030, -0.3900), "x", 0.0082)
    box((0.0050, 0.0060, 0.0090), (0, 0.0115, -0.3900), "blued", "Barrels", bevel=0.0010)
    swivel((0, -0.1030, 0.2620), "x", 0.0085)
    return {"grip_native": [0, 0, 0], "muzzle": [0, 0.0330, -0.6000], "sight_rear": [0, sy, -0.1480], "sight_front": [0, sy, -0.5930], "sights_on": "Barrels",
            "left_hand": [0, 0.0090, -0.2150], "lh_axis": "z", "lh_radius": 0.0240, "grip_r": [0, -0.0110, 0.0400], "grip_lean": 36, "grip_r_radius": 0.0175,
            "pivots": {"Barrels": [0, 0.0040, -0.1050], "Trigger": [0, -0.013, -0.0520]}, "bore": 0.0091, "no_bore": True}


# ------------------------------------------------------------------ the Owen Gun

def owen():
    by, sx, sy = 0.0300, 0.0245, 0.0712   # (clear of the magazine housing's lip, 0.0700)
    c = "camo"
    rc = lathe([(0, 0.1000), (0.0120, 0.1000), (0.0172, 0.0960), (0.0188, 0.0900), (0.0188, -0.2020), (0.0176, -0.2060), (0, -0.2060)], (0, by, 0), c, segs=48)
    cut(rc, [hole_box((0.0140, 0.0062, 0.0820), (0.0188, by + 0.0010, 0.0380)), hole_box((0.0300, 0.0100, 0.0400), (0.0, by - 0.0188, -0.1450))])
    box((0.0090, 0.0050, 0.0800), (0.0085, by + 0.0010, 0.0380), "dark", bevel=0.0004)
    for z in (0.0830, -0.0600, -0.1960):
        m.torus("Body", c, 0.0188, 0.0011, (0, by, z), segs=44, rsegs=8)
    # barrel: the cooling fins, the slotted compensator, the plunger that lets it out
    lathe([(0, -0.2040), (0.0112, -0.2040), (0.0112, -0.2140), (0.0092, -0.2160), (0.0084, -0.3600), (0.0084, -0.3950)], (0, by, 0), "blued", segs=36, cap1=False)
    for i in range(8):
        lathe([(0.0085, -0.0011), (0.0148, -0.0009), (0.0148, 0.0009), (0.0085, 0.0011)], (0, by, -0.2220 - 0.0068 * i), "blued", segs=36, cap0=False, cap1=False)
    cp = lathe([(0, -0.3900), (0.0118, -0.3900), (0.0124, -0.3930), (0.0124, -0.4420), (0.0112, -0.4450), (0.0052, -0.4450), (0.0052, -0.4000), (0, -0.4000)], (0, by, 0), "blued", segs=36)
    cut(cp, [hole_box((0.0300, 0.0200, 0.0042), (0, by + 0.0125, -0.4060 - 0.0088 * i), (-24, 0, 0)) for i in range(4)])
    bar(0.0042, 0.0170, (0, by + 0.0200, -0.1900), "steel", axis="y", segs=16)
    lathe([(0, 0.0060), (0.0062, 0.0050), (0.0066, 0.0010), (0.0050, -0.0010), (0, -0.0010)], (0, by + 0.0280, -0.1900), "steel", axis="y", segs=20)
    # the housing on top and the magazine standing in it
    mz = -0.1330
    box((0.0320, 0.0260, 0.0480), (0, by + 0.0250, mz), c, bevel=0.0022)
    box((0.0345, 0.0040, 0.0505), (0, by + 0.0380, mz), c, bevel=0.0012)
    box((0.0215, 0.1980, 0.0350), (0, by + 0.1250, mz), "blued", "Mag", bevel=0.0022)
    for s in SIDES:
        for dz in (-0.0095, 0.0095):
            box((0.0012, 0.1500, 0.0044), (s * 0.0109, by + 0.1330, mz + dz), "blued", "Mag", bevel=0.0005)
    box((0.0060, 0.1500, 0.0012), (0, by + 0.1330, mz - 0.0177), "blued", "Mag", bevel=0.0005)
    box((0.0245, 0.0050, 0.0385), (0, by + 0.2260, mz), "blued", "Mag", bevel=0.0012)
    m.cyl("Mag", "brass", 0.0036, 0.0045, 0.0260, (0, by + 0.0240, mz), segs=12)
    m.sweep("Body", "steel", [(0, by + 0.0300, mz + 0.0260), (0, by + 0.0420, mz + 0.0290), (0, by + 0.0560, mz + 0.0275), (0, by + 0.0640, mz + 0.0310)], (0.0070, 0.0014), segs=10, smooth_per=4, ref=(1, 0, 0))
    # the trigger frame, a guard for two fingers and their long trigger
    fr = plate([(-0.0920, by - 0.0100), (0.0780, by - 0.0100), (0.0780, by - 0.0300), (0.0480, by - 0.0370), (-0.0100, by - 0.0370), (-0.0820, by - 0.0340), (-0.0920, by - 0.0260)], 0.0130, c, bevel=0.0020)
    cut(fr, [hole_box((0.0022, 0.0090, 0.0400), (s * 0.0130, by - 0.0240, 0.0300)) for s in SIDES])
    guard(-0.0800, -0.0010, by - 0.0340, by - 0.0360, 0.0400, c, 0.0056, 0.0018)
    trigger(-0.0400, by - 0.0330, 1.35, "steel", wide=0.0044)
    bar(0.0062, 0.0030, (-0.0140, by - 0.0200, 0.0080), "steel", axis="x", segs=20)
    box((0.0022, 0.0036, 0.0170), (-0.0158, by - 0.0205, 0.0140), "steel", rot=(12, 0, 0), bevel=0.0007)
    # two grips
    grip([(0.0010, 0.0140, 0.0130, 0.0150), (-0.0250, 0.0210, 0.0145, 0.0165), (-0.0560, 0.0310, 0.0142, 0.0160), (-0.0900, 0.0420, 0.0155, 0.0185)], "us_wood_y",
         grooves=(-0.0120, -0.0760, 0.0080, 0.0010))
    grip([(by - 0.0120, -0.1930, 0.0125, 0.0140), (by - 0.0350, -0.1940, 0.0142, 0.0155), (by - 0.0700, -0.1960, 0.0140, 0.0150), (by - 0.1050, -0.1985, 0.0158, 0.0175)], "us_wood_y",
         grooves=(by - 0.0290, by - 0.0930, 0.0080, 0.0010))
    box((0.0170, 0.0060, 0.0400), (0, by - 0.0160, -0.1910), c, bevel=0.0014)
    screws([((s * 0.0146, -0.0400, 0.0255), (s, 0, 0)) for s in SIDES] + [((s * 0.0142, by - 0.0560, -0.1950), (s, 0, 0)) for s in SIDES], r=0.0036)
    # the skeleton butt
    m.sweep("Body", c, [(0, by - 0.0120, 0.0700), (0, by - 0.0135, 0.1400), (0, by - 0.0185, 0.2600), (0, by - 0.0210, 0.3260)], 0.0062, segs=14, smooth_per=5)
    m.sweep("Body", c, [(0, by - 0.0280, 0.0700), (0, by - 0.0420, 0.1050), (0, by - 0.0680, 0.1700), (0, by - 0.1050, 0.2700), (0, by - 0.1200, 0.3260)], 0.0058, segs=14, smooth_per=5)
    m.sweep("Body", c, [(0, by - 0.0175, 0.2300), (0, by - 0.0900, 0.2300)], 0.0048, segs=12)
    box((0.0360, 0.1280, 0.0060), (0, by - 0.0690, 0.3280), c, rot=(-1.5, 0, 0), bevel=0.0026)
    for i in range(9):
        box((0.0290, 0.0016, 0.0010), (0, by - 0.0200 - 0.0125 * i, 0.3313 + 0.0003 * i), "dark", bevel=0.0)
    # the cocking knob
    bar(0.0034, 0.0150, (0.0230, by + 0.0010, 0.0600), "steel", "Bolt", axis="x", segs=16)
    lathe([(0, -0.0080), (0.0050, -0.0076), (0.0068, -0.0040), (0.0070, 0.0040), (0.0050, 0.0078), (0, 0.0082)], (0.0360, by + 0.0010, 0.0600), "steel", "Bolt", axis="x", segs=24)
    # sights out to the right, past the magazine
    box((0.0180, 0.0040, 0.0140), (0.0155, by + 0.0180, 0.0700), "blued", rot=(0, 0, 14), bevel=0.0009)
    pr = box((0.0150, 0.0270, 0.0022), (sx, sy - 0.0065, 0.0700), "blued", bevel=0.0007)
    cut(pr, [hole_round(0.0021, (sx, sy, 0.0600), (sx, sy, 0.0800))])
    box((0.0180, 0.0040, 0.0120), (0.0155, by + 0.0180, -0.1920), "blued", rot=(0, 0, 14), bevel=0.0009)
    post(sy, -0.1920, by + 0.0190, "blued", 0.0024, x=sx, ears=0.0060)
    swivel((-0.0205, by - 0.0060, -0.0700), "x", 0.0085)
    return {"grip_native": [0, 0, 0], "muzzle": [0, by, -0.4450], "sight_rear": [sx, sy, 0.0700], "sight_front": [sx, sy, -0.1920], "sights_on": "root",
            "left_hand": [0, by - 0.0620, -0.1955], "lh_axis": "y", "lh_radius": 0.0165, "grip_r": [0, -0.0400, 0.0255], "grip_lean": 17, "grip_r_radius": 0.0165,
            "pivots": {"Mag": [0, by + 0.0400, mz], "Bolt": [0.025, by, 0.0600], "Trigger": [0, by - 0.031, -0.0400]}, "port": [0.0, by - 0.0200, -0.1450],
            "bore": 0.0046, "no_bore": True, "mag_dir": [0, 1, 0]}


# ------------------------------------------------------------------ the M3

def grease_gun():
    by, sy = 0.0300, 0.0680
    p = "park"
    rc = lathe([(0, 0.0840), (0.0170, 0.0840), (0.0222, 0.0800), (0.0240, 0.0740), (0.0240, -0.1700), (0.0228, -0.1760), (0, -0.1760)], (0, by, 0), p, segs=52)
    cut(rc, [hole_box((0.0260, 0.0240, 0.0700), (0.0160, by + 0.0160, -0.0960), (0, 0, -20))])
    lathe([(0, 0.02), (0.0190, 0.02), (0.0190, -0.05), (0, -0.05)], (0, by, -0.0860), "bright", "Body", segs=32)       # the bolt lying behind the opening
    # the weld down the middle, top and bottom, and the pressed ribs
    box((0.0034, 0.0030, 0.2480), (0, by + 0.0242, -0.0480), p, bevel=0.0010)
    for z in (0.0580, -0.0350, -0.1560):
        m.torus("Body", p, 0.0238, 0.0014, (0, by, z), segs=48, rsegs=8)
    # the cover over the port, open; it is the safety too
    cv = m.lathe("Body", p, [(0.0246, -0.0380), (0.0262, -0.0380), (0.0262, 0.0380), (0.0246, 0.0380), (0.0246, -0.0380)], center=(0, by, -0.0960), segs=48, a0=math.radians(62), arc=math.radians(66),
                 cap0=False, cap1=False)
    assert cv
    m.cyl("Body", "steel", 0.0024, 0.0024, 0.0780, (-0.0130, by + 0.0225, -0.0960), segs=12)
    box((0.0060, 0.0090, 0.0100), (0.0010, by + 0.0200, -0.0960), "steel", bevel=0.0010)
    # barrel and its knurled nut
    nut = lathe([(0, -0.2140), (0.0130, -0.2140), (0.0184, -0.2110), (0.0206, -0.2060), (0.0206, -0.1820), (0.0190, -0.1755), (0, -0.1755)], (0, by, 0), p, segs=112)
    knurl(nut, by, -0.2070, -0.1810, 0.0204, 28, 0.035)
    lathe([(0, -0.2120), (0.0094, -0.2120), (0.0088, -0.2200), (0.0083, -0.3960)], (0, by, 0), p, segs=32, cap1=False)
    crown(-0.4100, by, 0.0083, 0.0060, p, deep=0.0145)
    # the lower half: grip, guard and magazine well out of the same sheet
    gp = plate([(-0.0040, by - 0.0180), (0.0440, by - 0.0180), (0.0500, -0.0160), (0.0590, -0.0500), (0.0700, -0.0900), (0.0660, -0.0960), (0.0270, -0.0960), (0.0215, -0.0900), (0.0120, -0.0400), (0.0020, -0.0050)],
               0.0145, p, bevel=0.0040, segs=3)
    cut(gp, [hole_box((0.0020, 0.0540, 0.0028), (s * 0.0145, -0.0500, 0.0310 + 0.0072 * i), (-15, 0, 0)) for s in SIDES for i in range(4)])
    box((0.0036, 0.0850, 0.0020), (0, -0.0480, 0.0125), p, rot=(-14, 0, 0), bevel=0.0006)
    plate([(-0.1520, by - 0.0120), (-0.0920, by - 0.0120), (-0.0920, -0.0190), (-0.0960, -0.0230), (-0.1480, -0.0230), (-0.1520, -0.0190)], 0.0178, p, bevel=0.0026, segs=3)
    for s in SIDES:
        box((0.0016, 0.0260, 0.0120), (s * 0.0178, -0.0060, -0.1220), p, bevel=0.0007)
    m.sweep("Body", "steel", [(0, by - 0.0210, -0.0900), (0, -0.0100, -0.0885), (0, -0.0250, -0.0800), (0, -0.0310, -0.0500), (0, -0.0290, -0.0150), (0, -0.0240, 0.0060)], (0.0058, 0.0014), segs=10, smooth_per=5, ref=(1, 0, 0))
    trigger(-0.0440, by - 0.0250, 1.05)
    box((0.0245, 0.0100, 0.1000), (0, by - 0.0230, -0.0480), p, bevel=0.0020)
    # the magazine: thirty of them, straight
    mz = -0.1220
    box((0.0255, 0.1880, 0.0370), (0, -0.1050, mz), "blued", "Mag", bevel=0.0026)
    for s in SIDES:
        box((0.0012, 0.1500, 0.0100), (s * 0.0129, -0.1090, mz), "blued", "Mag", bevel=0.0006)
    box((0.0100, 0.1500, 0.0012), (0, -0.1090, mz + 0.0187), "blued", "Mag", bevel=0.0005)
    box((0.0280, 0.0045, 0.0400), (0, -0.2000, mz), "blued", "Mag", bevel=0.0012)
    m.cyl("Mag", "brass", 0.0050, 0.0058, 0.0260, (0, -0.0070, mz), segs=14)
    box((0.0100, 0.0230, 0.0060), (0, -0.0140, -0.0885), "steel", bevel=0.0012)                  # the catch in its shroud
    # the crank on the right
    bar(0.0165, 0.0070, (0.0255, by - 0.0010, -0.0580), p, "Bolt", axis="x", segs=36)
    bar(0.0060, 0.0100, (0.0290, by - 0.0010, -0.0580), "steel", "Bolt", axis="x", segs=20)
    m.sweep("Bolt", "steel", [(0.0320, by - 0.0010, -0.0580), (0.0330, by + 0.0050, -0.0440), (0.0345, by + 0.0120, -0.0260)], (0.0050, 0.0022), segs=10, smooth_per=4, ref=(0, 1, 0))
    lathe([(0, -0.0100), (0.0040, -0.0095), (0.0055, -0.0040), (0.0055, 0.0060), (0.0038, 0.0100), (0, 0.0104)], (0.0420, by + 0.0125, -0.0250), "steel", "Bolt", axis="x", segs=22)
    # the wire stock
    half = [(0.0205, by - 0.0150, 0.0050), (0.0205, by - 0.0155, 0.1200), (0.0205, by - 0.0165, 0.2450), (0.0205, by - 0.0240, 0.2760), (0.0200, by - 0.0600, 0.2850), (0.0190, by - 0.1130, 0.2880), (0.0110, by - 0.1290, 0.2885)]
    m.sweep("Body", "steel", half + [(-x, y, z) for x, y, z in reversed(half)], 0.0040, segs=14, smooth_per=6)
    for s in SIDES:
        bar(0.0070, 0.0600, (s * 0.0205, by - 0.0152, 0.0400), p, segs=20)
        box((0.0100, 0.0150, 0.0560), (s * 0.0175, by - 0.0100, 0.0400), p, bevel=0.0020)
    # sights: a hole in a plate, a blade
    pr = box((0.0170, 0.0190, 0.0022), (0, sy - 0.0040, 0.0480), p, bevel=0.0009)
    cut(pr, [hole_round(0.0022, (0, sy, 0.0400), (0, sy, 0.0560))])
    box((0.0170, 0.0030, 0.0130), (0, by + 0.0246, 0.0430), p, bevel=0.0009)
    plate([(-0.1700, by + 0.0225), (-0.1680, sy), (-0.1640, sy), (-0.1520, by + 0.0225)], 0.0013, p, bevel=0.0003)
    swivel((-0.0260, by, 0.0580), "x", 0.0088)
    swivel((-0.0260, by, -0.1560), "x", 0.0088)
    return {"grip_native": [0, 0, 0], "muzzle": [0, by, -0.4100], "sight_rear": [0, sy, 0.0480], "sight_front": [0, sy, -0.1660], "sights_on": "root",
            "left_hand": [0, -0.0560, mz], "lh_axis": "y", "lh_radius": 0.0190, "grip_r": [0, -0.0420, 0.0330], "grip_lean": 15, "grip_r_radius": 0.0170,
            "pivots": {"Mag": [0, -0.0180, mz], "Bolt": [0.0260, by - 0.0010, -0.0580], "Trigger": [0, by - 0.024, -0.0440]}, "port": [0.0200, by + 0.0180, -0.0960],
            "bore": 0.0060, "no_bore": True}


# ------------------------------------------------------------------ the SVT-40

STOCK_SV = [(-0.4600, 0.0300, 0.0020, 0.0180), (-0.3600, 0.0310, -0.0060, 0.0200), (-0.2400, 0.0320, -0.0120, 0.0214), (-0.1000, 0.0320, -0.0160, 0.0214), (-0.0200, 0.0285, -0.0165, 0.0196),
            (0.0120, 0.0215, -0.0195, 0.0168), (0.0360, 0.0145, -0.0300, 0.0154), (0.0600, 0.0115, -0.0440, 0.0153), (0.0860, 0.0125, -0.0445, 0.0160), (0.1200, 0.0150, -0.0470, 0.0174),
            (0.2300, 0.0100, -0.0740, 0.0200), (0.3620, 0.0000, -0.1090, 0.0212)]


def svt40():
    by, sy = 0.0370, 0.0735
    w = loft(STOCK_SV, "birch", per=6, sec=36, ex=3.0, ey_top=6.0, ey_bot=2.6)
    holes = [hole_box((0.0440, 0.0052, 0.0340), (s * 0.0220, 0.0180, z)) for s in SIDES for z in (-0.4240, -0.3700, -0.3160)]
    cut(w, holes + [hole_box((0.0252, 0.0340, 0.2020), (0, 0.0280, -0.0970)), hole_box((0.0252, 0.0560, 0.0830), (0, -0.0100, -0.1220))])
    box((0.0320, 0.0070, 0.1640), (0, 0.0180, -0.3700), "blued", bevel=0.0008)              # the sheet lining behind the slots
    butt(STOCK_SV, "blued", thick=0.0045)
    # receiver, its rounded cover, the clip guides
    rc = plate([(-0.1960, 0.0220), (-0.1960, 0.0540), (-0.1500, 0.0560), (0.0060, 0.0560), (0.0180, 0.0500), (0.0200, 0.0220)], 0.0142, "blued", bevel=0.0052, segs=4)
    cut(rc, [hole_box((0.0200, 0.0150, 0.0800), (0.0110, 0.0480, -0.1000)), hole_box((0.0060, 0.0080, 0.0620), (0.0150, 0.0420, -0.0420))])
    box((0.0170, 0.0130, 0.0780), (0.0010, 0.0460, -0.1000), "bright", "Bolt", bevel=0.0018)
    m.sweep("Bolt", "steel", [(0.0100, 0.0420, -0.0720), (0.0240, 0.0415, -0.0720), (0.0330, 0.0430, -0.0700), (0.0400, 0.0480, -0.0660)], None, segs=14, smooth_per=5,
            radii=[(0.0046, 0.0046), (0.0038, 0.0038), (0.0042, 0.0042), (0.0062, 0.0062)])
    box((0.0200, 0.0050, 0.0140), (0, 0.0585, -0.0500), "blued", bevel=0.0012)
    for s in SIDES:
        box((0.0034, 0.0090, 0.0140), (s * 0.0084, 0.0600, -0.0500), "blued", bevel=0.0008)
    lathe([(0, -0.0060), (0.0060, -0.0055), (0.0070, 0.0000), (0.0060, 0.0050), (0, 0.0060)], (0, 0.0440, 0.0230), "steel", segs=24)
    # the wooden handguard, then the pressed steel one with its round holes
    loft([(-0.4560, 0.0570, 0.0280, 0.0172), (-0.3300, 0.0590, 0.0280, 0.0184), (-0.2140, 0.0590, 0.0280, 0.0184)], "birch", per=6, sec=32, ex=2.6, ey_top=2.3, ey_bot=8.0)
    jk = lathe([(0.0166, -0.6200), (0.0182, -0.6200), (0.0182, -0.4580), (0.0166, -0.4580), (0.0166, -0.6200)], (0, by - 0.0010, 0), "blued", segs=56, cap0=False, cap1=False)
    cut(jk, [hole_round(0.0046, (0, by - 0.0010, z), (0.03 * math.cos(math.radians(a)), by - 0.0010 + 0.03 * math.sin(math.radians(a)), z), 18)
             for a in (18, 62, 118, 162, 205, 335) for z in (-0.6020, -0.5800, -0.5580, -0.5360, -0.5140, -0.4920, -0.4720)])
    lathe([(0.0140, -0.6260), (0.0194, -0.6260), (0.0200, -0.6240), (0.0200, -0.6160), (0.0180, -0.6150)], (0, by - 0.0010, 0), "blued", segs=44, cap1=False)
    lathe([(0.0174, -0.4660), (0.0212, -0.4650), (0.0214, -0.4480), (0.0200, -0.4470)], (0, by - 0.0055, 0), "blued", segs=44, cap0=False, cap1=False)
    # barrel, gas block, hooded post, the brake
    lathe([(0, -0.1960), (0.0140, -0.1960), (0.0140, -0.2300), (0.0112, -0.2400), (0.0100, -0.4500), (0.0088, -0.7300)], (0, by, 0), "blued", segs=36)
    bar(0.0062, 0.1900, (0, by + 0.0170, -0.5300), "steel", segs=20)
    box((0.0240, 0.0360, 0.0300), (0, by + 0.0060, -0.6420), "blued", bevel=0.0030)
    bar(0.0056, 0.0120, (0, by + 0.0175, -0.6610), "steel", segs=6)
    box((0.0100, 0.0180, 0.0220), (0, by + 0.0160, -0.6960), "blued", bevel=0.0016)
    lathe([(0.0086, -0.7080), (0.0122, -0.7080), (0.0122, -0.6840), (0.0086, -0.6840)], (0, by, 0), "blued", segs=36, cap0=False, cap1=False)
    post(sy, -0.6960, by + 0.0240, "blued", 0.0022)
    lathe([(0.0088, -0.0080), (0.0100, -0.0080), (0.0100, 0.0080), (0.0088, 0.0080), (0.0088, -0.0080)], (0, sy - 0.0010, -0.6960), "blued", segs=32, cap0=False, cap1=False)
    br = lathe([(0, -0.7240), (0.0104, -0.7240), (0.0128, -0.7290), (0.0128, -0.7980), (0.0116, -0.8010), (0.0052, -0.8010), (0.0052, -0.7280), (0, -0.7280)], (0, by, 0), "blued", segs=44)
    cut(br, [hole_box((0.0400, 0.0126, 0.0150), (0, by, z)) for z in (-0.7520, -0.7780)] + [hole_box((0.0060, 0.0200, 0.0030), (0, by + 0.0120, -0.7380))])
    # the tangent sight on the barrel
    box((0.0150, 0.0080, 0.0560), (0, 0.0605, -0.1900), "blued", bevel=0.0012)
    box((0.0106, 0.0020, 0.0480), (0, 0.0668, -0.1900), "blued", rot=(3.5, 0, 0), bevel=0.0004)
    for i in range(8):
        box((0.0066, 0.0004, 0.0006), (0, 0.0668 + 0.0002 * i, -0.2080 + 0.0044 * i), "bright", rot=(3.5, 0, 0), bevel=0.0)
    box((0.0160, 0.0050, 0.0070), (0, 0.0680, -0.1850), "blued", bevel=0.0010)
    notch(sy, -0.1650, 0.0640, "blued", 0.0126)
    # magazine
    plate([(-0.1610, 0.0100), (-0.0830, 0.0100), (-0.0800, -0.0650), (-0.0840, -0.0700), (-0.1520, -0.0790), (-0.1560, -0.0750)], 0.0118, "blued", "Mag", bevel=0.0022, segs=3)
    for s in SIDES:
        for z in (-0.1380, -0.1180, -0.0980):
            box((0.0012, 0.0560, 0.0052), (s * 0.0119, -0.0370, z), "blued", "Mag", rot=(2.0, 0, 0), bevel=0.0005)
    plate([(-0.1580, -0.0750), (-0.0780, -0.0650), (-0.0780, -0.0700), (-0.1580, -0.0810)], 0.0136, "blued", "Mag", bevel=0.0010)
    m.cyl("Mag", "brass", 0.0044, 0.0062, 0.0700, (0, 0.0130, -0.1200), segs=14)
    # lower metal
    box((0.0160, 0.0036, 0.1300), (0, -0.0172, -0.0250), "blued", rot=(-1.0, 0, 0), bevel=0.0010)
    guard(-0.0740, 0.0060, -0.0170, -0.0190, 0.0265)
    trigger(-0.0360, -0.0140, 1.0)
    box((0.0100, 0.0160, 0.0060), (0, -0.0250, -0.0790), "steel", rot=(14, 0, 0), bevel=0.0014)     # the magazine catch
    screws([((s * 0.0215, 0.0080, -0.2100), (s, 0, 0)) for s in SIDES] + [((0, -0.0310, 0.3700), (0, 0, 1)), ((0, -0.0850, 0.3700), (0, 0, 1))], r=0.0036)
    bar(0.0026, 0.4200, (0.0120, 0.0040, -0.5650), "steel", segs=12)                               # the cleaning rod
    swivel((-0.0205, by - 0.0100, -0.4560), "x", 0.0088)
    swivel((0, -0.1000, 0.2700), "x", 0.0088)
    return {"grip_native": [0, 0, 0], "muzzle": [0, by, -0.8010], "sight_rear": [0, sy, -0.1650], "sight_front": [0, sy, -0.6960], "sights_on": "root",
            "left_hand": [0, 0.0080, -0.3000], "lh_axis": "z", "lh_radius": 0.0225, "grip_r": [0, -0.0100, 0.0380], "grip_lean": 36, "grip_r_radius": 0.0178,
            "pivots": {"Mag": [0, 0.0, -0.1200], "Bolt": [0.0150, 0.0430, -0.0720], "Trigger": [0, -0.013, -0.0360]}, "port": [0.0140, 0.0540, -0.1000],
            "bore": 0.0052, "no_bore": True}


# ------------------------------------------------------------------ the DP-28

STOCK_DP = [(-0.0100, 0.0380, -0.0060, 0.0178), (0.0140, 0.0300, -0.0170, 0.0166), (0.0360, 0.0215, -0.0330, 0.0162), (0.0600, 0.0190, -0.0450, 0.0166), (0.0860, 0.0240, -0.0450, 0.0178), (0.1250, 0.0310, -0.0480, 0.0198),
            (0.2000, 0.0330, -0.0650, 0.0218), (0.2900, 0.0280, -0.0950, 0.0228), (0.3560, 0.0220, -0.1120, 0.0228)]


def dp28():
    by, sy, pz = 0.0300, 0.1085, -0.1700
    rc = plate([(-0.3000, 0.0080), (-0.3000, 0.0500), (-0.2900, 0.0540), (-0.0300, 0.0540), (-0.0100, 0.0460), (-0.0060, 0.0380), (-0.0060, 0.0000), (-0.0700, -0.0060), (-0.2850, -0.0040)], 0.0195, "blued", bevel=0.0028, segs=3)
    cut(rc, [hole_box((0.0060, 0.0090, 0.1300), (0.0195, 0.0180, -0.1500)), hole_box((0.0200, 0.0120, 0.0560), (0, -0.0060, -0.1900))])
    lathe([(0, 0.0000), (0.0480, 0.0000), (0.0480, 0.0030), (0.0450, 0.0048), (0, 0.0048)], (0, 0.0530, pz), "blued", axis="y", segs=56)
    # the pan: forty-seven rounds, all lying nose in
    pan = [(0, 0.0000), (0.0560, 0.0000), (0.0600, 0.0035), (0.1270, 0.0035), (0.1318, 0.0060), (0.1335, 0.0100), (0.1335, 0.0200), (0.1318, 0.0245), (0.1270, 0.0270), (0.1000, 0.0290), (0.0660, 0.0320),
           (0.0640, 0.0345), (0.0420, 0.0350), (0.0400, 0.0330), (0.0180, 0.0330), (0.0165, 0.0365), (0, 0.0370)]
    lathe(pan, (0, 0.0580, pz), "blued", "Mag", axis="y", segs=96, angle=28.0)
    for i in range(24):
        a = math.tau * i / 24
        c, s = math.cos(a), math.sin(a)
        m.sweep("Mag", "blued", [(0.0720 * c, 0.0898, pz + 0.0720 * s), (0.1000 * c, 0.0872, pz + 0.1000 * s), (0.1230 * c, 0.0854, pz + 0.1230 * s)], (0.0030, 0.0011), segs=8, ref=(-s, 0, c))
        m.rivets("Mag", "steel", [((0.1336 * math.cos(a + 0.13), 0.0730, pz + 0.1336 * math.sin(a + 0.13)), (math.cos(a + 0.13), 0, math.sin(a + 0.13)))], r=0.0019, segs=8)
    m.sweep("Mag", "steel", [(-0.0280, 0.0930, pz + 0.0480), (-0.0270, 0.0985, pz + 0.0500), (0.0270, 0.0985, pz + 0.0500), (0.0280, 0.0930, pz + 0.0480)], 0.0024, segs=10, smooth_per=4)
    screws([((0.0290 * math.cos(math.tau * i / 6), 0.0912, pz + 0.0290 * math.sin(math.tau * i / 6)), (0, 1, 0)) for i in range(6)], r=0.0028, part="Mag")
    # barrel in its slotted jacket, the gas tube under it, the cone
    lathe([(0, -0.3000), (0.0175, -0.3000), (0.0175, -0.3200), (0.0130, -0.3280), (0.0112, -0.6900), (0.0112, -0.7120), (0, -0.7120)], (0, by, 0), "blued", segs=40)
    jk = lathe([(0.0212, -0.5900), (0.0230, -0.5900), (0.0230, -0.3000), (0.0212, -0.3000), (0.0212, -0.5900)], (0, by, 0), "blued", segs=56, cap0=False, cap1=False)
    cut(jk, [hole_slot(a, z, 0.0480, 0.0110, 0.012, 0.034, by) for a in (30, 90, 150) for z in (-0.3420, -0.4020, -0.4620, -0.5220)] + [hole_slot(a, -0.5650, 0.0280, 0.0110, 0.012, 0.034, by) for a in (30, 90, 150)])
    lathe([(0.0120, -0.6000), (0.0238, -0.6000), (0.0244, -0.5970), (0.0244, -0.5870), (0.0228, -0.5850)], (0, by, 0), "blued", segs=44, cap1=False)
    bar(0.0092, 0.2900, (0, by - 0.0290, -0.4380), "blued", segs=24)
    for z in (-0.3080, -0.5830):
        plate([(z - 0.0110, by - 0.0100), (z + 0.0110, by - 0.0100), (z + 0.0090, by - 0.0410), (z - 0.0090, by - 0.0410)], 0.0125, "blued", bevel=0.0030, segs=3)
    cone = lathe([(0.0106, -0.7100), (0.0130, -0.7080), (0.0128, -0.7180), (0.0150, -0.7300), (0.0225, -0.8050), (0.0225, -0.8090), (0.0208, -0.8090), (0.0208, -0.8050), (0.0120, -0.7250), (0.0106, -0.7220)],
                 (0, by, 0), "blued", segs=48, cap0=False, cap1=False)
    assert cone
    bar(0.0042, 0.0010, (0, by, -0.7124), "dark", segs=18)
    # sights that look over the pan
    plate([(-0.6700, by + 0.0100), (-0.6660, 0.0860), (-0.6400, 0.0860), (-0.6320, by + 0.0100)], 0.0052, "blued", bevel=0.0014)
    lathe([(0.0110, -0.6720), (0.0168, -0.6720), (0.0168, -0.6300), (0.0110, -0.6300)], (0, by, 0), "blued", segs=40, cap0=False, cap1=False)
    box((0.0190, 0.0050, 0.0200), (0, 0.0870, -0.6530), "blued", bevel=0.0012)
    post(sy, -0.6530, 0.0880, "blued", 0.0023, ears=0.0082)
    plate([(-0.0560, 0.0520), (-0.0500, 0.0930), (-0.0220, 0.0930), (-0.0120, 0.0480)], 0.0070, "blued", bevel=0.0016)
    box((0.0170, 0.0060, 0.0380), (0, 0.0945, -0.0360), "blued", bevel=0.0012)
    box((0.0108, 0.0020, 0.0320), (0, 0.0992, -0.0360), "blued", rot=(5.0, 0, 0), bevel=0.0004)
    box((0.0180, 0.0046, 0.0060), (0, 0.1005, -0.0360), "blued", bevel=0.0009)
    notch(sy, -0.0220, 0.0960, "blued", 0.0128)
    # bipod, folded back along the jacket
    bar(0.0110, 0.0300, (0, by - 0.0480, -0.5750), "blued", axis="x", segs=24)
    for s in SIDES:
        m.sweep("Body", "blued", [(s * 0.0130, by - 0.0490, -0.5750), (s * 0.0240, by - 0.0500, -0.5300), (s * 0.0255, by - 0.0510, -0.3000)], 0.0052, segs=14, smooth_per=4)
        box((0.0200, 0.0060, 0.0360), (s * 0.0262, by - 0.0540, -0.2900), "blued", rot=(8, 0, 0), bevel=0.0018)
        m.helix("Body", "steel", 0.0066, 0.0008, -0.5450, -0.4950, 9, center=(s * 0.0238, by - 0.0500, 0), per_turn=10, segs=5)
    # the cocking handle, the grip safety, the trigger
    bar(0.0052, 0.0190, (0.0260, 0.0180, -0.1000), "steel", "Bolt", axis="x", segs=18)
    lathe([(0, -0.0100), (0.0070, -0.0095), (0.0082, -0.0050), (0.0082, 0.0060), (0.0060, 0.0100), (0, 0.0104)], (0.0420, 0.0180, -0.1000), "steel", "Bolt", axis="x", segs=26)
    guard(-0.0900, -0.0110, -0.0040, -0.0050, 0.0300)
    trigger(-0.0440, -0.0020, 1.05)
    box((0.0080, 0.0220, 0.0060), (0, -0.0140, -0.0040), "steel", rot=(-12, 0, 0), bevel=0.0014)
    loft(STOCK_DP, "birch", per=6, sec=36, ex=2.9)
    butt(STOCK_DP, "blued", thick=0.0055)
    lathe([(0, -0.0040), (0.0080, -0.0040), (0.0080, 0.0010), (0, 0.0010)], (0, -0.0120, 0.3640), "steel", segs=24)      # the oil can's cap in the butt
    screws([((s * 0.0196, y, z), (s, 0, 0)) for s in SIDES for z, y in ((-0.2840, 0.0420), (-0.2840, 0.0080), (-0.0260, 0.0100), (-0.0260, 0.0360))], r=0.0034)
    screws([((s * 0.0180, 0.0060, 0.0050), (s, 0, 0)) for s in SIDES], r=0.0040)
    swivel((-0.0235, by - 0.0200, -0.5900), "x", 0.0090)
    swivel((-0.0230, -0.0550, 0.2300), "x", 0.0090)
    return {"grip_native": [0, 0, 0], "muzzle": [0, by, -0.8090], "sight_rear": [0, sy, -0.0220], "sight_front": [0, sy, -0.6530], "sights_on": "root",
            "left_hand": [0, by - 0.0290, -0.3700], "lh_axis": "z", "lh_radius": 0.0250, "grip_r": [0, -0.0020, 0.0300], "grip_lean": 32, "grip_r_radius": 0.0180,
            "pivots": {"Mag": [0, 0.0580, pz], "Bolt": [0.0280, 0.0180, -0.1000], "Trigger": [0, -0.001, -0.0440]}, "port": [0.0, -0.0080, -0.1900],
            "bore": 0.0052, "no_bore": True, "mag_dir": [0, 1, 0.1]}


# ------------------------------------------------------------------ the Bazooka

def bazooka():
    cy, R, sx, sy = 0.0720, 0.0335, -0.0560, 0.1270
    o = "olive"
    z0, z1 = -0.7600, 0.5800
    lathe([(0.0300, z0), (R, z0), (R, z1), (0.0300, z1), (0.0300, z0)], (0, cy, 0), o, segs=60, cap0=False, cap1=False)
    bar(0.0299, 0.0020, (0, cy, -0.1500), "dark", segs=40)
    # the wound wire round the back half, the bands, the flared rear with its latch
    ripple = []
    n = 46
    for i in range(n * 2 + 1):
        ripple.append((R + 0.0006 + (0.0015 if i % 2 else 0.0), 0.1100 + (0.4250 - 0.1100) * i / (n * 2)))
    lathe([(R, 0.1090)] + ripple + [(R, 0.4260)], (0, cy, 0), o, segs=48, cap0=False, cap1=False, angle=70.0)
    for z in (-0.6900, -0.4400, -0.1500, 0.0850, 0.4400):
        m.tube("Body", o, R - 0.0005, R + 0.0022, 0.0160, (0, cy, z), segs=52, bevel=0.0007)
        box((0.0100, 0.0070, 0.0130), (0.0, cy - R - 0.0050, z), o, bevel=0.0014)
    lathe([(0.0300, z1 - 0.0300), (R + 0.0010, z1 - 0.0300), (R + 0.0060, z1 - 0.0060), (R + 0.0105, z1), (R + 0.0080, z1 + 0.0010), (0.0310, z1 - 0.0060)], (0, cy, 0), o, segs=56, cap0=False, cap1=False)
    m.sweep("Body", "steel", [(0, cy + R + 0.0030, 0.5000), (0, cy + R + 0.0120, 0.5100), (0, cy + R + 0.0120, 0.5650), (0, cy + R - 0.0010, 0.5850)], (0.0050, 0.0016), segs=10, smooth_per=5, ref=(1, 0, 0))
    # the wire screen at the muzzle
    zs, RR = z0 + 0.0060, 0.0680
    m.torus("Body", o, RR, 0.0024, (0, cy, zs - 0.0200), segs=56, rsegs=10)
    m.torus("Body", o, R + 0.0020, 0.0026, (0, cy, zs), segs=48, rsegs=10)
    for i in range(36):
        for d in (0.30, -0.30):
            a = math.tau * i / 36
            m.sweep("Body", "steel", [(R * math.cos(a), cy + R * math.sin(a), zs), (RR * math.cos(a + d), cy + RR * math.sin(a + d), zs - 0.0200)], 0.0006, segs=4)
    # the contact box on top at the back (beside the cheek it would fill the aimed view), its spring clips and leads
    box((0.0300, 0.0200, 0.0800), (0, cy + R + 0.0090, 0.4350), o, bevel=0.0026)
    box((0.0320, 0.0030, 0.0840), (0, cy + R + 0.0200, 0.4350), o, bevel=0.0010)
    screws([((s * 0.0110, cy + R + 0.0216, z), (0, 1, 0)) for s in SIDES for z in (0.4020, 0.4680)], r=0.0030)
    for s in SIDES:
        m.sweep("Body", "rubber", [(s * 0.0100, cy + R + 0.0080, 0.4720), (s * 0.0150, cy + R + 0.0100, 0.4950), (s * 0.0150, cy + R + 0.0050, 0.5200), (s * 0.0100, cy + R + 0.0045, 0.5400)], 0.0021, segs=8, smooth_per=6)
        m.helix("Body", "copper", 0.0042, 0.0007, 0.5380, 0.5620, 6, center=(s * 0.0100, cy + R + 0.0060, 0), per_turn=10, segs=5)
    m.sweep("Body", "rubber", [(0.0120, cy + R + 0.0060, 0.3980), (0.0290, cy + R - 0.0120, 0.3500), (0.0362, cy - 0.0080, 0.2600), (0.0362, cy - 0.0080, 0.0900), (0.0220, cy - R + 0.0040, 0.0400), (0.0060, cy - R - 0.0100, 0.0150)], 0.0021, segs=8, smooth_per=6)
    # shoulder stock: a walnut frame under the tube, two batteries in it
    st = plate([(0.1150, cy - R - 0.0010), (0.3650, cy - R - 0.0010), (0.3700, 0.0180), (0.3450, -0.0350), (0.3150, -0.0680), (0.2850, -0.0760), (0.2500, -0.0620), (0.2150, -0.0300), (0.1700, 0.0020), (0.1250, 0.0180)],
               0.0170, "us_wood", bevel=0.0052, segs=4)
    cut(st, [hole_round(0.0190, (-0.03, 0.0060, 0.2550), (0.03, 0.0060, 0.2550), 28), hole_round(0.0130, (-0.03, 0.0130, 0.2080), (0.03, 0.0130, 0.2080), 24)])
    box((0.0350, 0.0046, 0.2540), (0, cy - R - 0.0010, 0.2400), o, bevel=0.0012)
    m.sweep("Body", o, [(0, 0.0200, 0.3745), (0, -0.0330, 0.3505), (0, -0.0700, 0.3180), (0, -0.0800, 0.2860), (0, -0.0660, 0.2470)], (0.0160, 0.0018), segs=12, smooth_per=5, ref=(1, 0, 0))
    screws([((s * 0.0171, 0.0240, z), (s, 0, 0)) for s in SIDES for z in (0.1450, 0.3300)], r=0.0042)
    # the trigger grip and the one in front
    for zc, top in ((0.0180, True), (-0.3700, False)):
        box((0.0240, 0.0160, 0.0560), (0, cy - R - 0.0070, zc), o, bevel=0.0026)
        y0 = cy - R - 0.0130
        grip([(y0, zc, 0.0135, 0.0165), (y0 - 0.0300, zc + 0.0040, 0.0152, 0.0178), (y0 - 0.0650, zc + 0.0110, 0.0146, 0.0170), (y0 - 0.1000, zc + 0.0180, 0.0156, 0.0185)], "us_wood_y",
             grooves=(y0 - 0.0180, y0 - 0.0820, 0.0080, 0.0010))
        screws([((s * 0.0152, y0 - 0.0480, zc + 0.0070), (s, 0, 0)) for s in SIDES], r=0.0036)
    guard(-0.0560, 0.0030, cy - R - 0.0100, cy - R - 0.0180, 0.0420, o, 0.0056, 0.0018)
    trigger(-0.0260, cy - R - 0.0110, 1.15)
    # sights on their arms, out on the left
    box((0.0260, 0.0050, 0.0140), (-0.0420, cy + 0.0290, -0.0900), o, "Sights", rot=(0, 0, -20), bevel=0.0010)
    box((0.0050, 0.0360, 0.0090), (sx, sy - 0.0230, -0.0900), o, "Sights", bevel=0.0010)
    pr = box((0.0190, 0.0190, 0.0026), (sx, sy, -0.0900), o, "Sights", bevel=0.0010)
    cut(pr, [hole_round(0.0030, (sx, sy, -0.1000), (sx, sy, -0.0800))])
    box((0.0260, 0.0050, 0.0140), (-0.0420, cy + 0.0290, -0.5600), o, "Sights", rot=(0, 0, -20), bevel=0.0010)
    box((0.0050, 0.0230, 0.0090), (sx, sy - 0.0310, -0.5600), o, "Sights", bevel=0.0010)
    for s in SIDES:
        box((0.0024, 0.0400, 0.0040), (sx + s * 0.0140, sy - 0.0010, -0.5600), o, "Sights", bevel=0.0006)
    for y in (sy - 0.0205, sy + 0.0185):
        box((0.0304, 0.0024, 0.0040), (sx, y, -0.5600), o, "Sights", bevel=0.0006)
    box((0.0020, 0.0196, 0.0034), (sx, sy - 0.0098, -0.5600), o, "Sights", bevel=0.0004)
    for k in (1, 2):
        box((0.0100, 0.0012, 0.0030), (sx, sy - 0.0065 * k, -0.5600), o, "Sights", bevel=0.0)
    # the rocket: out of sight in the tube until it is loaded
    rz = 0.4000
    lathe([(0, rz - 0.1950), (0.0060, rz - 0.1880), (0.0190, rz - 0.1500), (0.0272, rz - 0.1050), (0.0276, rz - 0.0300), (0.0160, rz - 0.0050), (0.0150, rz + 0.1100), (0, rz + 0.1100)], (0, cy, 0), "paint_fieldgrey", "Rocket", segs=36)
    lathe([(0.0246, rz + 0.0600), (0.0256, rz + 0.0600), (0.0256, rz + 0.1050), (0.0246, rz + 0.1050), (0.0246, rz + 0.0600)], (0, cy, 0), "steel", "Rocket", segs=36, cap0=False, cap1=False)
    for i in range(6):
        a = math.tau * i / 6
        box((0.0014, 0.0110, 0.0440), (0.0198 * math.sin(a), cy + 0.0198 * math.cos(a), rz + 0.0825), "steel", "Rocket", rot=(0, 0, -60 * i), bevel=0.0003)
    lathe([(0.0278, rz - 0.0800), (0.0281, rz - 0.0800), (0.0281, rz - 0.0700), (0.0278, rz - 0.0700)], (0, cy, 0), "brass", "Rocket", segs=36, cap0=False, cap1=False)
    # stencilled down its left side
    def side(tx, ty, h, z, deg):
        a = math.radians(deg) + ty / R
        return (-(R + 0.0002 + h) * math.cos(a), cy + (R + 0.0002 + h) * math.sin(a), z - tx)
    m.text("Body", "paint_white", "ROCKET LAUNCHER, A.T., M1", 0.0120, lambda x, y, h: side(-x, y, h, -0.3000, 4), depth=0.0003)
    m.text("Body", "paint_white", "DO NOT FIRE BELOW 0° F", 0.0080, lambda x, y, h: side(-x, y, h, -0.3000, -24), depth=0.0003)
    return {"grip_native": [0, 0, 0], "muzzle": [0, cy, z0], "sight_rear": [sx, sy, -0.0900], "sight_front": [sx, sy, -0.5600], "sights_on": "Sights",
            "left_hand": [0, cy - R - 0.0600, -0.3610], "lh_axis": "y", "lh_radius": 0.0165, "grip_r": [0, cy - R - 0.0560, 0.0250], "grip_lean": 11, "grip_r_radius": 0.0165,
            "pivots": {"Rocket": [0, cy, rz], "Trigger": [0, cy - R - 0.010, -0.0260], "Sights": [sx, sy - 0.03, -0.0900]}, "no_bore": True, "bore": 0.0299}


GUNS = {f.__name__: f for f in (schnellfeuer, auto5, drilling, owen, grease_gun, svt40, dp28, bazooka)}
ABOUT = {"schnellfeuer": "C96 Schnellfeuer machine pistol", "auto5": "Auto-5 long-recoil shotgun", "drilling": "M30 survival Drilling", "owen": "Owen machine carbine",
         "grease_gun": "M3 submachine gun", "svt40": "SVT-40 rifle", "dp28": "DP-28 light machine gun", "bazooka": "M1 rocket launcher"}


def build(wid, fast, sheets):
    global m
    m = W.Model(wid, tex=2048)
    m.ao_samples, m.curvature_samples = 24, 6
    fit = GUNS[wid]()
    lo = min(v.co.z for p in m.parts for v in p.obj.data.vertices)
    hi = max(v.co.z for p in m.parts for v in p.obj.data.vertices)
    fit["length"] = round(hi - lo, 4)
    out = ROOT / "assets/ours/weapons" / wid if not fast else Path(sheets) / wid
    report = m.finish(str(out), turntable=str(Path(sheets) / (wid + ".png")) if sheets else None, fast=fast, extra_report={"fit": fit})
    total = report["tris"]
    for p in m.parts:
        count = sum(len(f.vertices) - 2 for f in p.obj.data.polygons)
        if count > 80:
            mod = p.obj.modifiers.new("World", "DECIMATE")
            mod.ratio = max(48 / count, min(1.0, 5400 / total))
            mod.use_collapse_triangulate = True
    m._apply_modifiers()
    for p in m.parts:
        p.obj.data.validate()
        p.obj.data.update()
    small = m._report()
    assert small["tris"] <= 6000, small["tris"]
    m._export(str(out / "world.glb"), str(out))
    report["world_tris"] = small["tris"]
    if not fast:
        (Path(W.REPORTS) / (wid + ".json")).write_text(json.dumps(report, indent=1) + "\n", encoding="utf-8")
        for sub in (out, out / "textures"):
            (sub / "LICENSE.txt").write_text("Original GRAVELIGHT artwork. All rights reserved.\n", encoding="utf-8")
            (sub / "SOURCE.txt").write_text("License: Ours (original in-house work)\n%s | original Blender meshes and procedural material bakes of a historical %s.\n"
                                            "Generated with tools_src/blender/guns/arsenal.py and wonder/wonder_lib.py. No third party meshes or images.\n" % (wid, ABOUT[wid]), encoding="utf-8")
        (out / "import_preset.txt").write_text("weapon\n", encoding="utf-8")
    print("BUILT", wid, total, small["tris"], json.dumps(report.get("nodes")), "FIT", json.dumps(fit), flush=True)


if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:]
    fast = "--fast" in a
    sheets = a[a.index("--sheets") + 1] if "--sheets" in a else None
    ids = [k for k in a if k in GUNS] or list(GUNS)
    for wid in ids:
        build(wid, fast, sheets)
